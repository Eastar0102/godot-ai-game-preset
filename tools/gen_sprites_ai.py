"""Generate the game's sprites with a local ComfyUI (SDXL) and post-process them into game-ready PNGs.
Recipe: tools/sprite_ai_recipes.json. Output: assets/sets/sprites/ai/ (raw 1024px renders: assets/raw/sprites_ai/).

    python -I tools/gen_sprites_ai.py                     # all sprites
    python -I tools/gen_sprites_ai.py face_happy wall     # only these (name with or without .png)
    python -I tools/gen_sprites_ai.py --seed 7 wall       # try another seed (saved to the recipe when it's one sprite)
    python -I tools/gen_sprites_ai.py --post-only         # re-run the post-processing on the saved raw renders
    python -I tools/gen_sprites_ai.py --use               # ... and make the AI set active

Post-processing per mode: cutout keys out the flat background (flood fill from the border; key_tol, drop_gray for gray shadows, open N px to strip thin edges, hull_sat T: convex hull of the saturated pixels for a colored shape with a gray shadow), ink/glow turn
line art into transparent strokes (drop_frame removes an outline that encloses everything), tiles are centre-cropped. Then crop to content and fit the size the game expects.
"""
import argparse
import json
import pathlib
import shutil
import subprocess
import sys

import numpy as np
from PIL import Image, ImageFilter
from scipy import ndimage

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import comfy_client  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parent.parent
RECIPE = ROOT / "tools" / "sprite_ai_recipes.json"
OUT = ROOT / "assets" / "sets" / "sprites" / "ai"
RAW = ROOT / "assets" / "raw" / "sprites_ai"


def graph(m, prompt, negative, seed):
    s = m["size"]
    return {
        "1": {"class_type": "CheckpointLoaderSimple", "inputs": {"ckpt_name": m["ckpt"]}},
        "2": {"class_type": "CLIPTextEncode", "inputs": {"clip": ["1", 1], "text": prompt}},
        "3": {"class_type": "CLIPTextEncode", "inputs": {"clip": ["1", 1], "text": negative}},
        "4": {"class_type": "EmptyLatentImage", "inputs": {"width": s, "height": s, "batch_size": 1}},
        "5": {"class_type": "KSampler", "inputs": {
            "model": ["1", 0], "positive": ["2", 0], "negative": ["3", 0], "latent_image": ["4", 0], "seed": seed,
            "steps": m["steps"], "cfg": m["cfg"], "sampler_name": m["sampler"], "scheduler": m["scheduler"], "denoise": 1.0}},
        "6": {"class_type": "VAEDecode", "inputs": {"samples": ["5", 0], "vae": ["1", 2]}},
        "7": {"class_type": "SaveImage", "inputs": {"images": ["6", 0], "filename_prefix": "game_preset/sprite"}},
    }


# ------------------------------------------------------------------ post-processing

def background_plane(a, band=24):
    """Per-channel quadratic surface fitted to the border pixels: handles gradient / vignette backgrounds."""
    h, w, _ = a.shape
    ys, xs = np.mgrid[0:h, 0:w]
    m = np.zeros((h, w), bool)
    m[:band], m[-band:], m[:, :band], m[:, -band:] = True, True, True, True
    X = lambda y, x: np.stack([np.ones_like(x), x, y, x * x, y * y, x * y], -1)
    xn, yn = xs / w - 0.5, ys / h - 0.5
    A = X(yn[m], xn[m])
    coef, *_ = np.linalg.lstsq(A, a[m], rcond=None)
    return X(yn, xn) @ coef


def key_background(rgb, tol=0.12, drop_gray=False):
    """Alpha mask: pixels connected to the border whose color is close to the border's median color are background."""
    a = rgb.astype(np.float32) / 255.0
    bg = background_plane(a)
    dist = np.sqrt(((a - bg) ** 2).sum(axis=2))
    near = dist < tol
    if drop_gray:  # soft gray drop shadows on a light background: colorless + light counts as background
        sat = a.max(axis=2) - a.min(axis=2)
        near |= (sat < 0.12) & (a.mean(axis=2) > 0.55)
    lab, _ = ndimage.label(near)
    edge_labels = np.unique(np.concatenate([lab[0], lab[-1], lab[:, 0], lab[:, -1]]))
    bgmask = np.isin(lab, edge_labels[edge_labels > 0])
    alpha = (~bgmask).astype(np.float32)
    # soft edge: ramp alpha by color distance near the boundary
    ramp = np.clip((dist - tol * 0.5) / (tol * 0.8), 0, 1)
    band = ndimage.binary_dilation(~bgmask, iterations=3) & bgmask
    alpha[band] = ramp[band]
    alpha = ndimage.gaussian_filter(alpha, 0.8)
    # fill holes inside the object (e.g. a white highlight equal to the background)
    alpha = np.maximum(alpha, ndimage.binary_fill_holes(alpha > 0.5).astype(np.float32))
    return alpha


def drop_frame(alpha):
    """Remove strokes that enclose the whole drawing (a head outline / border the model added anyway):
    connected ink components whose bounding box spans most of the drawing's bounding box."""
    ink = alpha > 0.3
    lab, n = ndimage.label(ink)
    if n < 2:
        return alpha
    ys, xs = np.nonzero(ink)
    H, W = ys.max() - ys.min() + 1, xs.max() - xs.min() + 1
    for i, sl in enumerate(ndimage.find_objects(lab), start=1):
        h, w = sl[0].stop - sl[0].start, sl[1].stop - sl[1].start
        if h > 0.8 * H and w > 0.8 * W:
            alpha = np.where(ndimage.binary_dilation(lab == i, iterations=2), 0, alpha)
    return alpha


def hull_mask(rgb, t, symmetric=False):
    """Alpha = convex hull of the largest blob of saturated pixels (keeps white highlights on the edge, drops gray shadows)."""
    from scipy.spatial import ConvexHull
    from PIL import ImageDraw
    a = rgb.astype(np.float32) / 255.0
    m = ndimage.binary_opening((a.max(axis=2) - a.min(axis=2)) > t, iterations=2)
    lab, n = ndimage.label(m)
    if n == 0:
        return np.zeros(m.shape, np.float32)
    m = lab == (np.argmax(ndimage.sum(m, lab, range(1, n + 1))) + 1)
    ys, xs = np.nonzero(m)
    if symmetric:  # mirror around the bounding-box centre: restores a corner lost to a white highlight
        cx, cy = xs.min() + xs.max(), ys.min() + ys.max()
        xs, ys = np.concatenate([xs, cx - xs, xs, cx - xs]), np.concatenate([ys, ys, cy - ys, cy - ys])
    pts = np.stack([xs, ys], 1)
    hull = pts[ConvexHull(pts).vertices]
    im = Image.new("L", (rgb.shape[1] * 2, rgb.shape[0] * 2), 0)
    ImageDraw.Draw(im).polygon([(float(x) * 2, float(y) * 2) for x, y in hull], fill=255)
    im = im.resize((rgb.shape[1], rgb.shape[0]), Image.LANCZOS)
    return np.asarray(im).astype(np.float32) / 255.0


def to_rgba(rgb, alpha, color=None):
    out = np.zeros(rgb.shape[:2] + (4,), np.uint8)
    out[..., :3] = rgb if color is None else color
    out[..., 3] = np.clip(alpha * 255, 0, 255).astype(np.uint8)
    return Image.fromarray(out, "RGBA")


def crop_fit(im, w, h, margin=0.04):
    bbox = im.getchannel("A").point(lambda v: 255 if v > 20 else 0).getbbox()
    if bbox:
        im = im.crop(bbox)
    k = min(w * (1 - 2 * margin) / im.width, h * (1 - 2 * margin) / im.height)
    im = im.resize((max(1, round(im.width * k)), max(1, round(im.height * k))), Image.LANCZOS)
    canvas = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    canvas.alpha_composite(im, ((w - im.width) // 2, (h - im.height) // 2))
    return canvas


def hexrgb(h):
    h = h.lstrip("#")
    return [int(h[i:i + 2], 16) for i in (0, 2, 4)]


cfg_bold = [0]  # recipe-wide default for "bold" (set in main)


def post(raw_path, spec, ink):
    src = Image.open(raw_path).convert("RGB")
    rgb = np.asarray(src)
    w, h = spec["out"]
    mode = spec["mode"]
    if mode in ("cutout", "cutout_gray"):
        alpha = key_background(rgb, float(spec.get("key_tol", 0.12)), bool(spec.get("drop_gray")))
        if spec.get("open"):  # morphological opening: removes thin bands (shadow edges) around a solid shape
            r = int(spec["open"])
            solid = ndimage.binary_opening(alpha > 0.5, structure=np.ones((3, 3)), iterations=r)
            solid = ndimage.binary_dilation(solid, iterations=1)
            alpha = np.minimum(alpha, ndimage.gaussian_filter(solid.astype(np.float32), 1.0))
        if spec.get("hull_sat"):  # colored convex shape on white: its gray drop shadow has no saturation, so the shape is the hull of the saturated pixels
            alpha = hull_mask(rgb, float(spec["hull_sat"]), bool(spec.get("symmetric")))
        im = to_rgba(rgb, alpha)
        if mode == "cutout_gray":
            g = im.convert("LA")
            im = Image.merge("RGBA", (g.getchannel(0),) * 3 + (g.getchannel(1),))
        return crop_fit(im, w, h, float(spec.get("margin", 0.04)))
    if mode in ("ink", "glow"):
        lum = np.asarray(src.convert("L")).astype(np.float32) / 255.0
        alpha = (1 - lum) if mode == "ink" else lum
        alpha = np.clip((alpha - 0.25) / 0.5, 0, 1)  # drop paper texture / background haze
        if spec.get("drop_frame"):
            alpha = drop_frame(alpha)
        if spec.get("bold") or cfg_bold[0]:  # thicken strokes so they survive the downscale to sprite size
            alpha = ndimage.grey_dilation(alpha, size=2 * int(spec.get("bold", cfg_bold[0])) + 1)
        color = hexrgb(ink) if mode == "ink" else [255, 255, 255]
        return crop_fit(to_rgba(rgb, alpha, color), w, h, margin=0.02)
    if mode in ("tile", "tile_gray"):
        side = min(src.size)
        im = src.crop(((src.width - side) // 2, (src.height - side) // 2, (src.width + side) // 2, (src.height + side) // 2))
        im = im.resize((w, h), Image.LANCZOS)
        if mode == "tile_gray":
            g = np.asarray(im.convert("L")).astype(np.float32)
            g = g - g.mean() + float(spec.get("level", 150))  # keep the game's tint working
            im = Image.fromarray(np.clip(g, 0, 255).astype(np.uint8), "L")
        return im.convert("RGBA")
    raise ValueError("unknown mode " + mode)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("names", nargs="*")
    ap.add_argument("--url", default=comfy_client.DEFAULT_URL)
    ap.add_argument("--seed", type=int)
    ap.add_argument("--post-only", action="store_true")
    ap.add_argument("--use", action="store_true")
    a = ap.parse_args()
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    cfg = json.loads(RECIPE.read_text(encoding="utf-8"))
    sprites = cfg["sprites"]
    cfg_bold[0] = int(cfg.get("ink_bold", 0))
    names = [n if n.endswith(".png") else n + ".png" for n in a.names] or list(sprites)
    for n in names:
        if n not in sprites:
            sys.exit("unknown sprite %s (have %s)" % (n, ", ".join(sprites)))
    if not a.post_only and any(sprites[n]["mode"] != "code" for n in names):
        comfy_client.check(a.url)
    OUT.mkdir(parents=True, exist_ok=True)
    RAW.mkdir(parents=True, exist_ok=True)
    for n in names:
        spec = sprites[n]
        if spec["mode"] == "code":
            src = ROOT / "assets" / "sets" / "sprites" / "code" / n
            if not src.is_file():
                sys.exit("%s comes from the code set: run tools/gen_sprites.py first" % n)
            shutil.copyfile(src, OUT / n)
            print("copied   %-16s (from code set)" % n, flush=True)
            continue
        raw = RAW / n
        if not a.post_only:
            seed = a.seed if a.seed is not None else spec["seed"]
            prompt = spec["prompt"] + ", " + cfg["style"]
            negative = cfg["negative"] + (", " + spec["negative"] if spec.get("negative") else "")
            secs = comfy_client.run(a.url, graph(cfg["model"], prompt, negative, seed), str(raw), "images")
            print("rendered %-16s seed=%d in %.1fs" % (n, seed, secs), flush=True)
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
        im = post(raw, spec, cfg.get("ink", "#20243a"))
        im.save(OUT / n)
        print("saved    %-16s %dx%d" % (n, im.width, im.height), flush=True)
    if a.use:
        subprocess.run([sys.executable, "-I", str(ROOT / "tools" / "asset_sets.py"), "use", "sprites", "ai"], check=True)


if __name__ == "__main__":
    main()
