"""Generate sound effects and jingles with a local ComfyUI (ACE-Step 1.5), then cut them to game length.
Recipe: tools/sfx_ai_recipes.json. Output: assets/sets/sfx/ai/ (raw renders: assets/raw/sfx_ai/).

    python -I tools/gen_sfx_ai.py                  # all
    python -I tools/gen_sfx_ai.py shard clear      # only files whose name contains these words
    python -I tools/gen_sfx_ai.py --seed 30 shard  # another seed (saved to the recipe when it's one sound)
    python -I tools/gen_sfx_ai.py --post-only      # re-cut from the saved raw renders
    python -I tools/gen_sfx_ai.py --use            # ... and make the AI set active

Cutting: start at the first onset louder than -30 dB, keep `take` seconds, fade the last 30 %, peak-normalise.
"""
import argparse
import json
import pathlib
import shutil
import subprocess
import sys

import numpy as np
import soundfile as sf

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import comfy_client  # noqa: E402
from gen_bgm_ai import graph  # noqa: E402  (ACE-Step text-to-music workflow)

ROOT = pathlib.Path(__file__).resolve().parent.parent
RECIPE = ROOT / "tools" / "sfx_ai_recipes.json"
OUT = ROOT / "assets" / "sets" / "sfx" / "ai"
RAW = ROOT / "assets" / "raw" / "sfx_ai"


def cut(src, dst, spec):
    x, sr = sf.read(str(src), always_2d=True)
    mono = np.abs(x).max(axis=1)
    thr = mono.max() * 10 ** (-30 / 20)
    on = int(np.argmax(mono > thr))
    on = max(0, on - int(0.005 * sr))
    n = int(float(spec["take"]) * sr)
    y = x[on:on + n].copy()
    f = max(1, int(len(y) * 0.3))
    y[-f:] *= np.linspace(1, 0, f)[:, None] ** 2
    y[: int(0.003 * sr)] *= np.linspace(0, 1, int(0.003 * sr))[:, None]
    peak = np.abs(y).max()
    if peak > 0:
        y = y / peak * float(spec.get("peak", 0.75))
    dst.parent.mkdir(parents=True, exist_ok=True)
    sf.write(str(dst), y.astype(np.float32), sr, format="OGG", subtype="VORBIS")
    return len(y) / sr, on / sr


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("only", nargs="*")
    ap.add_argument("--url", default=comfy_client.DEFAULT_URL)
    ap.add_argument("--seed", type=int)
    ap.add_argument("--post-only", action="store_true")
    ap.add_argument("--use", action="store_true")
    a = ap.parse_args()
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    cfg = json.loads(RECIPE.read_text(encoding="utf-8"))
    model = json.loads((ROOT / "tools" / "bgm_prompts.json").read_text(encoding="utf-8"))["model"]
    names = [n for n in cfg["sounds"] if not a.only or any(w in n for w in a.only)]
    if not a.post_only and any(not cfg["sounds"][n].get("from_code") for n in names):
        comfy_client.check(a.url)
    for n in names:
        spec = cfg["sounds"][n]
        dst = OUT / n
        if spec.get("from_code"):
            src = ROOT / "assets" / "sets" / "sfx" / "code" / n
            if not src.is_file():
                sys.exit("%s comes from the code set: run tools/gen_sfx.py first" % n)
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(src, dst)
            print("copied    %-20s (from code set)" % n, flush=True)
            continue
        raw = RAW / (n.replace("/", "__").replace(".ogg", ".flac"))
        if not a.post_only:
            seed = a.seed if a.seed is not None else spec["seed"]
            m = dict(model, seconds=spec["gen"])
            secs = comfy_client.run(a.url, graph(m, spec, seed), str(raw), "audio")
            print("generated %-20s seed=%d in %.0fs" % (n, seed, secs), flush=True)
            if a.seed is not None and len(names) == 1 and seed != spec["seed"]:
                text = RECIPE.read_text(encoding="utf-8")
                i = text.index('"%s"' % n)
                j = text.index('"seed": ', i) + len('"seed": ')
                k = j
                while text[k].isdigit():
                    k += 1
                RECIPE.write_text(text[:j] + str(seed) + text[k:], encoding="utf-8", newline="\n")
        if not raw.is_file():
            sys.exit("no raw render for %s (run without --post-only)" % n)
        length, onset = cut(raw, dst, spec)
        print("cut       %-20s %.2fs (onset %.2fs)" % (n, length, onset), flush=True)
    if a.use:
        subprocess.run([sys.executable, "-I", str(ROOT / "tools" / "asset_sets.py"), "use", "sfx", "ai"], check=True)


if __name__ == "__main__":
    main()
