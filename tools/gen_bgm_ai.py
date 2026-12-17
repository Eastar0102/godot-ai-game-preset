"""Generates the game's BGM with ACE-Step 1.5 running in a local ComfyUI, then makes seamless loops.

    python -I tools/gen_bgm_ai.py                 # every track in tools/bgm_prompts.json
    python -I tools/gen_bgm_ai.py chapter2        # one track
    python -I tools/gen_bgm_ai.py chapter2 --seed 77              # try another take
    python -I tools/gen_bgm_ai.py chapter3 --seed 4410 --takes 4  # 4 seeds, keep the steadiest loop (seed saved)
    python -I tools/gen_bgm_ai.py --loop-only     # redo only the loop cut from the saved raw takes

Needs ComfyUI at http://127.0.0.1:8188 (or --url) with the ACE-Step 1.5 models named in bgm_prompts.json.
Raw takes go to assets/raw/music_ai/<track>.flac (not in git), loops to assets/processed/music/bgm_<track>.ogg
via tools/make_loop.py. Uses only the standard library for the HTTP part.
"""
import argparse
import json
import os
import subprocess
import sys
import tempfile
import time
import urllib.parse
import urllib.request
import uuid

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW_DIR = os.path.join(ROOT, "assets", "raw", "music_ai")
OUT_DIR = os.path.join(ROOT, "assets", "processed", "music")


def graph(model, track, seed):
    """API-format ComfyUI workflow (ACE-Step 1.5 text-to-music, instrumental)."""
    secs = model["seconds"]
    return {
        "1": {"class_type": "UNETLoader", "inputs": {"unet_name": model["unet"], "weight_dtype": "default"}},
        "2": {"class_type": "DualCLIPLoader", "inputs": {"clip_name1": model["clip1"], "clip_name2": model["clip2"], "type": "ace"}},
        "3": {"class_type": "VAELoader", "inputs": {"vae_name": model["vae"]}},
        "4": {"class_type": "ModelSamplingAuraFlow", "inputs": {"model": ["1", 0], "shift": model["shift"]}},
        "5": {"class_type": "EmptyAceStep1.5LatentAudio", "inputs": {"seconds": secs, "batch_size": 1}},
        "6": {"class_type": "TextEncodeAceStepAudio1.5", "inputs": {
            "clip": ["2", 0], "tags": track["tags"], "lyrics": "[instrumental]", "seed": seed,
            "bpm": track["bpm"], "duration": secs, "timesignature": "4", "language": "en",
            "keyscale": track["key"], "generate_audio_codes": True, "cfg_scale": 2.0,
            "temperature": 0.85, "top_p": 0.9, "top_k": 0, "min_p": 0.0}},
        "7": {"class_type": "ConditioningZeroOut", "inputs": {"conditioning": ["6", 0]}},
        "8": {"class_type": "KSampler", "inputs": {
            "model": ["4", 0], "positive": ["6", 0], "negative": ["7", 0], "latent_image": ["5", 0],
            "seed": seed, "steps": model["steps"], "cfg": model["cfg"], "sampler_name": "euler",
            "scheduler": "simple", "denoise": 1.0}},
        "9": {"class_type": "VAEDecodeAudio", "inputs": {"samples": ["8", 0], "vae": ["3", 0]}},
        "10": {"class_type": "SaveAudio", "inputs": {"audio": ["9", 0], "filename_prefix": "game_preset/bgm"}},
    }


def http_json(url, data=None):
    req = urllib.request.Request(url, data=json.dumps(data).encode() if data is not None else None,
                                 headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.loads(r.read())


def generate(base, wf, dst):
    pid = http_json(base + "/prompt", {"prompt": wf, "client_id": str(uuid.uuid4())})["prompt_id"]
    t0 = time.time()
    while True:
        time.sleep(2)
        h = http_json(base + "/history/" + pid).get(pid)
        if not h:
            if time.time() - t0 > 900:
                sys.exit("gen_bgm_ai: timed out waiting for " + pid)
            continue
        st = h.get("status", {})
        if st.get("status_str") == "error":
            sys.exit("gen_bgm_ai: ComfyUI error: " + json.dumps(st.get("messages", []))[:2000])
        for out in h.get("outputs", {}).values():
            for f in out.get("audio", []):
                q = urllib.parse.urlencode({"filename": f["filename"], "subfolder": f.get("subfolder", ""), "type": f.get("type", "output")})
                with urllib.request.urlopen(base + "/view?" + q, timeout=60) as r:
                    os.makedirs(os.path.dirname(dst), exist_ok=True)
                    with open(dst, "wb") as fh:
                        fh.write(r.read())
                return time.time() - t0
        if st.get("completed"):
            sys.exit("gen_bgm_ai: finished without audio output")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("tracks", nargs="*")
    ap.add_argument("--url", default="http://127.0.0.1:8188")
    ap.add_argument("--seed", type=int, help="override the seed (only with one track)")
    ap.add_argument("--takes", type=int, default=1, help="try N seeds (seed, seed+1, ..), keep the steadiest loop, save its seed")
    ap.add_argument("--loop-only", action="store_true", help="skip generation, re-cut loops from saved raw takes")
    a = ap.parse_args()

    cfg = json.load(open(os.path.join(ROOT, "tools", "bgm_prompts.json"), encoding="utf-8"))
    names = a.tracks or list(cfg["tracks"])
    for n in names:
        if n not in cfg["tracks"]:
            sys.exit("gen_bgm_ai: unknown track %r (have %s)" % (n, ", ".join(cfg["tracks"])))

    changed = False
    for n in names:
        t = cfg["tracks"][n]
        raw = os.path.join(RAW_DIR, n + ".flac")
        dst = os.path.join(OUT_DIR, "bgm_%s.ogg" % n)
        if a.loop_only:
            print("loop      " + json.dumps(make_loop(raw, dst, t)), flush=True)
            continue
        first = a.seed if a.seed is not None and len(names) == 1 else t["seed"]
        best = None
        for k in range(a.takes):
            seed = first + k
            take = raw if a.takes == 1 else os.path.join(RAW_DIR, "%s.take%d.flac" % (n, k))
            secs = generate(a.url, graph(cfg["model"], t, seed), take)
            info = make_loop(take, os.path.join(tempfile.gettempdir(), "bgm_take.ogg"), t)  # outside the project: the editor would import it
            print("generated %-9s seed=%d in %.0fs steadiness=%.2f" % (n, seed, secs, info["steadiness"]), flush=True)
            if best is None or info["steadiness"] < best[1]:
                best = (seed, info["steadiness"], take)
        seed, _, take = best
        if take != raw:
            os.replace(take, raw)
            for k in range(a.takes):
                p = os.path.join(RAW_DIR, "%s.take%d.flac" % (n, k))
                if os.path.exists(p):
                    os.remove(p)
        print("loop      " + json.dumps(make_loop(raw, dst, t)), flush=True)
        if seed != t["seed"]:
            t["seed"] = seed  # keep the recipe reproducible
            changed = True
    if changed:
        save_prompts(cfg)


def make_loop(src, dst, t):
    r = subprocess.run([sys.executable, "-I", os.path.join(ROOT, "tools", "make_loop.py"), src, dst,
                        "--bpm", str(t["bpm"]), "--bars", str(t.get("loop_bars", 0)),
                        "--start", str(t.get("start_seconds", 0))], capture_output=True, text=True)
    if r.returncode != 0:
        sys.exit(r.stderr.strip() or r.stdout.strip())
    return json.loads(r.stdout)


def save_prompts(cfg):
    """Rewrites bgm_prompts.json keeping one line per track setting group (readable diffs)."""
    lines = ["{", '  "_comment": %s,' % json.dumps(cfg["_comment"]), '  "model": %s,' % json.dumps(cfg["model"]), '  "tracks": {']
    items = list(cfg["tracks"].items())
    for i, (name, t) in enumerate(items):
        rest = {k: v for k, v in t.items() if k != "tags"}
        lines.append('    %s: {' % json.dumps(name))
        lines.append('      "tags": %s,' % json.dumps(t["tags"]))
        lines.append('      %s' % json.dumps(rest)[1:-1])
        lines.append('    }' + ("," if i < len(items) - 1 else ""))
    lines += ["  }", "}", ""]
    with open(os.path.join(ROOT, "tools", "bgm_prompts.json"), "w", encoding="utf-8") as f:
        f.write("\n".join(lines))
    print("updated tools/bgm_prompts.json seeds", flush=True)


if __name__ == "__main__":
    main()
