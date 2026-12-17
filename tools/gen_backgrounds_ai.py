"""Scene backgrounds (visual novels, menus, title screens) with a local ComfyUI (SDXL).

Each background is one text-to-image render at a wide SDXL size, then center-cropped and scaled to `out_size`.
Recipe: tools/background_ai_recipes.json (model, shared style/quality/negative, backgrounds: name -> {prompt, seed}).
Output: <out_dir>/<name>.png (default assets/backgrounds). Raw renders: assets/raw/backgrounds_ai/ (not in git).

    python -I tools/gen_backgrounds_ai.py                  # every background
    python -I tools/gen_backgrounds_ai.py room attic       # some
    python -I tools/gen_backgrounds_ai.py room --takes 4   # 4 seeds (seed..seed+3) -> contact sheet shots/backgrounds_room.png
    python -I tools/gen_backgrounds_ai.py room --pick 12   # use the take with seed 12 (seed saved in the recipe)
    python -I tools/gen_backgrounds_ai.py --seed 5 room    # one render with seed 5 (saved)
    python -I tools/gen_backgrounds_ai.py --post-only      # re-crop from the raw renders
"""
import argparse
import json
import pathlib
import re
import sys

from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import comfy_client  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parent.parent
RECIPE = ROOT / "tools" / "background_ai_recipes.json"
RAW = ROOT / "assets" / "raw" / "backgrounds_ai"
SHOTS = ROOT / "shots"


def workflow(cfg, prompt, seed, prefix):
    m = cfg["model"]
    text = ", ".join(x for x in [prompt, cfg.get("style", ""), cfg.get("quality", "")] if x)
    return {
        "1": {"class_type": "CheckpointLoaderSimple", "inputs": {"ckpt_name": m["ckpt"]}},
        "2": {"class_type": "CLIPTextEncode", "inputs": {"clip": ["1", 1], "text": text}},
        "3": {"class_type": "CLIPTextEncode", "inputs": {"clip": ["1", 1], "text": cfg.get("negative", "")}},
        "4": {"class_type": "EmptyLatentImage", "inputs": {"width": m["width"], "height": m["height"], "batch_size": 1}},
        "5": {"class_type": "KSampler", "inputs": {"model": ["1", 0], "positive": ["2", 0], "negative": ["3", 0],
                                                   "latent_image": ["4", 0], "seed": seed, "steps": m["steps"], "cfg": m["cfg"],
                                                   "sampler_name": m["sampler"], "scheduler": m["scheduler"], "denoise": 1.0}},
        "6": {"class_type": "VAEDecode", "inputs": {"samples": ["5", 0], "vae": ["1", 2]}},
        "7": {"class_type": "SaveImage", "inputs": {"images": ["6", 0], "filename_prefix": prefix}},
    }


def raw_path(name, seed):
    return RAW / ("%s_s%d.png" % (name, seed))


def post(cfg, name, seed):
    """Center-crop the raw render to the output aspect, scale to out_size."""
    src = raw_path(name, seed)
    if not src.exists():
        sys.exit("no raw render %s (render it first)" % src.relative_to(ROOT))
    W, H = cfg.get("out_size", [1280, 720])
    im = Image.open(src).convert("RGB")
    s = max(W / im.width, H / im.height)
    im = im.resize((round(im.width * s), round(im.height * s)), Image.LANCZOS)
    x, y = (im.width - W) // 2, (im.height - H) // 2
    im = im.crop((x, y, x + W, y + H))
    out = ROOT / cfg.get("out_dir", "assets/backgrounds") / (name + ".png")
    out.parent.mkdir(parents=True, exist_ok=True)
    im.save(out, optimize=True)
    return out


def sheet(name, seeds):
    thumbs = [(s, Image.open(raw_path(name, s)).convert("RGB")) for s in seeds if raw_path(name, s).exists()]
    if not thumbs:
        return None
    tw = 448
    th = round(tw * thumbs[0][1].height / thumbs[0][1].width)
    cols = min(len(thumbs), 3)
    rows = (len(thumbs) + cols - 1) // cols
    out = Image.new("RGB", (cols * tw, rows * (th + 28)), (24, 26, 34))
    d = ImageDraw.Draw(out)
    try:
        font = ImageFont.truetype(str(ROOT / "assets" / "fonts" / "Pretendard-Bold.otf"), 18)
    except OSError:
        font = ImageFont.load_default()
    for i, (s, im) in enumerate(thumbs):
        x, y = (i % cols) * tw, (i // cols) * (th + 28)
        out.paste(im.resize((tw, th), Image.LANCZOS), (x, y + 28))
        d.text((x + 8, y + 4), "%s  seed %d   (--pick %d)" % (name, s, s), fill=(230, 230, 240), font=font)
    SHOTS.mkdir(exist_ok=True)
    p = SHOTS / ("backgrounds_%s.png" % name)
    out.save(p)
    return p


def save_seed(name, seed):
    text = RECIPE.read_text(encoding="utf-8")
    # "name": { ... "seed": N ... } inside "backgrounds" (hand-formatted file: change only that number)
    m = re.search(r'("%s"\s*:\s*\{[^{}]*?"seed"\s*:\s*)(\d+)' % re.escape(name), text)
    if not m:
        print("note: could not save seed %d for %s (no \"seed\" key)" % (seed, name))
        return
    RECIPE.write_text(text[:m.start(2)] + str(seed) + text[m.end(2):], encoding="utf-8", newline="\n")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("names", nargs="*")
    ap.add_argument("--seed", type=int)
    ap.add_argument("--takes", type=int, default=1)
    ap.add_argument("--pick", type=int, help="use the existing raw take with this seed")
    ap.add_argument("--post-only", action="store_true")
    ap.add_argument("--url", default=comfy_client.DEFAULT_URL)
    a = ap.parse_args()
    cfg = json.loads(RECIPE.read_text(encoding="utf-8"))
    bgs = cfg["backgrounds"]
    names = a.names or list(bgs)
    for n in names:
        if n not in bgs:
            sys.exit("unknown background %s (have %s)" % (n, ", ".join(bgs)))
    if not (a.post_only or a.pick is not None):
        comfy_client.check(a.url)
    for n in names:
        b = bgs[n]
        seed0 = a.pick if a.pick is not None else (a.seed if a.seed is not None else int(b.get("seed", 1)))
        if a.pick is None and not a.post_only:
            seeds = [seed0 + k for k in range(max(1, a.takes))]
            for s in seeds:
                secs = comfy_client.run(a.url, workflow(cfg, b["prompt"], s, "bg/" + n), str(raw_path(n, s)))
                print("rendered %-12s seed=%d in %.0fs" % (n, s, secs), flush=True)
            if len(seeds) > 1:
                print("sheet    %s   (pick one: --pick <seed>; using seed %d for now)" % (sheet(n, seeds).relative_to(ROOT), seed0))
        out = post(cfg, n, seed0)
        if seed0 != int(b.get("seed", -1)):
            save_seed(n, seed0)
        print("saved    %-12s %s (seed %d)" % (n, out.relative_to(ROOT), seed0), flush=True)


if __name__ == "__main__":
    main()
