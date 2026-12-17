"""Visual-novel character portraits with a local ComfyUI (SDXL anime model).

One base drawing per character (identity `prompt` + default `look`). Then, all from the base latent:
  - expressions repaint only the head box, so outfit, body and pose stay identical;
  - variants (another outfit / pose) keep the head box and repaint everything else, so the face stays identical.
    A variant whose backdrop didn't come out green is retried with the next seed (the seed that worked is saved).
    Each variant gets every expression by pasting the expression heads onto it (no extra generation).
Drawn on a green background and chroma-keyed to transparent PNGs that all share one crop box (they line up when swapped).
Recipe: tools/portrait_ai_recipes.json. Output (recipe out_dir, default assets/sets/portraits/ai): <character>/<expression>.png and
<character>/<variant>/<expression>.png (raw renders: assets/raw/portraits_ai/, not in git). Sheet: shots/portraits_<character>.png.

    python -I tools/gen_portraits_ai.py                   # every character: base, expressions, variants
    python -I tools/gen_portraits_ai.py rumi              # one character
    python -I tools/gen_portraits_ai.py rumi/smile        # one expression (the base is re-rendered too, same seed = same drawing)
    python -I tools/gen_portraits_ai.py rumi/pajamas      # one variant
    python -I tools/gen_portraits_ai.py --seed 9 rumi     # another base drawing (seed saved; re-render everything of rumi)
    python -I tools/gen_portraits_ai.py --post-only       # re-key / re-crop from the saved raw renders
    python -I tools/gen_portraits_ai.py --sheet           # only rebuild the contact sheets
"""
import argparse
import json
import pathlib
import re
import sys
import time
import urllib.parse
import urllib.request
import uuid

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import comfy_client  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parent.parent
RECIPE = ROOT / "tools" / "portrait_ai_recipes.json"
OUT = ROOT / "assets" / "sets" / "portraits" / "ai"
RAW = ROOT / "assets" / "raw" / "portraits_ai"
SHOTS = ROOT / "shots"


# ------------------------------------------------------------------ workflow

class Graph(dict):
    def add(self, cls, **inputs):
        k = str(len(self) + 1)
        self[k] = {"class_type": cls, "inputs": inputs}
        return [k, 0]


def head_box_px(cfg, ch):
    m = cfg["model"]
    x, y, w, h = ch.get("head_box", cfg["head_box"])
    return int(m["width"] * x), int(m["height"] * y), int(m["width"] * w), int(m["height"] * h)


FEATHER = (48, 48, 48, 32)  # left, top, right, bottom (px, inward)


def head_mask_px(cfg, ch):
    """The feathered head mask as a float array, same ramp as ComfyUI's FeatherMask (for pasting heads onto variants)."""
    W, H = cfg["model"]["width"], cfg["model"]["height"]
    x, y, w, h = head_box_px(cfg, ch)
    l, t, r, b = FEATHER
    xs = np.arange(w, dtype=np.float32)
    ys = np.arange(h, dtype=np.float32)
    fx = np.minimum(np.minimum((xs + 1) / l, (w - xs) / r), 1)
    fy = np.minimum(np.minimum((ys + 1) / t, (h - ys) / b), 1)
    m = np.zeros((H, W), np.float32)
    m[y:y + h, x:x + w] = np.outer(fy, fx)
    return m


def build(cfg, ch, seed, exprs, variants):
    """One graph: base drawing + the requested expressions + the requested variants ({name: seed}).
    Returns (graph, {save node id: raw file stem})."""
    m = cfg["model"]
    W, H = m["width"], m["height"]
    g = Graph()
    ck = g.add("CheckpointLoaderSimple", ckpt_name=m["ckpt"])
    model, clip, vae = ck, [ck[0], 1], [ck[0], 2]
    neg = g.add("CLIPTextEncode", clip=clip, text=cfg["negative"])
    names = list(ch["expressions"])

    def pos(look, expr_tags):
        parts = [ch["prompt"], look, expr_tags, cfg["background"], cfg["quality"]]
        return g.add("CLIPTextEncode", clip=clip, text=", ".join(p for p in parts if p))

    def sample(p, latent, denoise, s):
        return g.add("KSampler", model=model, positive=p, negative=neg, latent_image=latent, seed=s, steps=m["steps"], cfg=m["cfg"],
                     sampler_name=m["sampler"], scheduler=m["scheduler"], denoise=denoise)

    saves = {}

    def save(latent, stem):
        img = g.add("VAEDecode", samples=latent, vae=vae)
        node = g.add("SaveImage", images=img, filename_prefix="portraits/%s" % stem)
        saves[node[0]] = stem

    look = ch.get("look", "")
    base = sample(pos(look, ch["expressions"][names[0]]), g.add("EmptyLatentImage", width=W, height=H, batch_size=1), 1.0, seed)
    if names[0] in exprs:
        save(base, names[0])
    x, y, w, h = head_box_px(cfg, ch)
    canvas = g.add("SolidMask", value=0.0, width=W, height=H)
    box = g.add("SolidMask", value=1.0, width=w, height=h)
    head = g.add("MaskComposite", destination=canvas, source=box, x=x, y=y, operation="add")
    head = g.add("FeatherMask", mask=head, left=FEATHER[0], top=FEATHER[1], right=FEATHER[2], bottom=FEATHER[3])
    rest = [e for e in names[1:] if e in exprs]
    if rest:
        masked = g.add("SetLatentNoiseMask", samples=base, mask=head)
        for e in rest:
            save(sample(pos(look, ch["expressions"][e]), masked, float(ch.get("denoise", cfg["denoise"])), seed), e)
    if variants:
        body = g.add("SetLatentNoiseMask", samples=base, mask=g.add("InvertMask", mask=head))
        for v, vseed in variants.items():
            save(sample(pos(ch["variants"][v]["look"], ch["expressions"][names[0]]), body, 1.0, vseed), "var_" + v)
    return dict(g), saves


def backdrop_ok(path, threshold, band=8):
    """Did the model keep a green backdrop strong enough to key? A repainted body often comes back on a pale, almost
    cream green that the key can't separate. Measured on the left/right edges (the head can touch the top and the body
    the bottom): their weakest-fifth greenness must reach 1.25 x the key threshold."""
    rgb = np.asarray(Image.open(path).convert("RGB")).astype(np.float32) / 255.0
    green = rgb[..., 1] - np.maximum(rgb[..., 0], rgb[..., 2])
    level = float(np.percentile(np.concatenate([green[:, :band].ravel(), green[:, -band:].ravel()]), 20))
    return level >= 1.25 * threshold, level


def save_seed(cid, variant, seed):
    """Write a seed back into the recipe text (keeps the hand formatting): the character's own seed, or a variant's."""
    text = RECIPE.read_text(encoding="utf-8")
    i = text.index('"%s": {' % cid)
    if variant:
        i = text.index('"%s": {' % variant, text.index('"variants"', i))
    text = text[:i] + re.sub(r'"seed": \d+', '"seed": %d' % seed, text[i:], count=1)
    RECIPE.write_text(text, encoding="utf-8", newline="\n")


def render(base_url, graph, saves, dst_dir, timeout=1800):
    try:
        pid = comfy_client.http_json(base_url + "/prompt", {"prompt": graph, "client_id": str(uuid.uuid4())})["prompt_id"]
    except urllib.error.HTTPError as e:
        sys.exit("ComfyUI rejected the workflow: " + e.read().decode("utf-8", "replace")[:2000])
    t0 = time.time()
    while True:
        time.sleep(1)
        h = comfy_client.http_json(base_url + "/history/" + pid).get(pid)
        st = (h or {}).get("status", {})
        if st.get("status_str") == "error":
            sys.exit("ComfyUI error: " + json.dumps(st.get("messages", []))[:2000])
        if st.get("completed"):
            break
        if time.time() - t0 > timeout:
            sys.exit("timed out waiting for ComfyUI prompt " + pid)
    dst_dir.mkdir(parents=True, exist_ok=True)
    for node, out in h["outputs"].items():
        for f in out.get("images", [])[:1]:
            q = urllib.parse.urlencode({"filename": f["filename"], "subfolder": f.get("subfolder", ""), "type": f.get("type", "output")})
            with urllib.request.urlopen(base_url + "/view?" + q, timeout=60) as r:
                (dst_dir / (saves[node] + ".png")).write_bytes(r.read())
    return time.time() - t0


# ------------------------------------------------------------------ post-processing

def chroma_key(path, threshold, despill, hue=(90, 200), soft_range=0.25):
    """Green-screen key. The backdrop = green pixels connected to the border; alpha from each pixel's color distance to the
    fitted backdrop color (soft edges, gaps between hair strands too),
    colors un-mixed from the backdrop at semi-transparent pixels, small stray islands dropped."""
    src = path if isinstance(path, np.ndarray) else np.asarray(Image.open(path).convert("RGB"))
    rgb = src.astype(np.float32) / 255.0
    green = rgb[..., 1] - np.maximum(rgb[..., 0], rgb[..., 2])
    lab, _ = ndimage.label(green > threshold)
    edge = np.unique(np.concatenate([lab[0], lab[-1], lab[:, 0], lab[:, -1]]))
    backdrop = np.isin(lab, edge[edge > 0])
    if not backdrop.any():
        return np.dstack([rgb, np.ones(rgb.shape[:2], np.float32)])
    # backdrop color per pixel: quadratic surface fitted to the backdrop (it is rarely one flat green: shading, vignette)
    h, w = green.shape
    ys, xs = np.nonzero(backdrop)
    pick = np.random.default_rng(0).choice(len(ys), min(len(ys), 20000), replace=False)
    terms = lambda y, x: np.stack([np.ones_like(x), x, y, x * x, y * y, x * y], -1)
    coef, *_ = np.linalg.lstsq(terms(ys[pick] / h, xs[pick] / w), rgb[ys[pick], xs[pick]], rcond=None)
    gy, gx = np.mgrid[0:h, 0:w]
    bg_color = (terms(gy / h, gx / w) @ coef).astype(np.float32)
    # alpha from distance to the backdrop color: near it = transparent, `soft` or further = opaque
    dist = np.sqrt(((rgb - bg_color) ** 2).sum(-1))
    near = float(np.percentile(dist[backdrop], 98))
    alpha = np.clip((dist - near) / soft_range, 0, 1)
    # backdrop showing through enclosed gaps (between an arm and the body, inside a hair loop): backdrop-colored blobs
    # compared by chroma (color minus its brightness) so the shaded backdrop in a narrow gap still matches
    chroma = rgb - rgb.mean(-1, keepdims=True)
    bg_chroma = bg_color - bg_color.mean(-1, keepdims=True)
    cdist = np.sqrt(((chroma - bg_chroma) ** 2).sum(-1))
    # ...or any green-to-cyan color: a repainted head box often comes back with a slightly different (cyan) backdrop
    hsv = np.asarray(Image.fromarray((rgb * 255).astype(np.uint8)).convert("HSV")).astype(np.float32)
    h, sat = hsv[..., 0] * 360 / 255, rgb.max(-1) - rgb.min(-1)
    screen = (h > hue[0]) & (h < hue[1]) & (sat > 0.08)
    lab, n = ndimage.label(((cdist < 1.5 * float(np.percentile(cdist[backdrop], 98))) & (green > threshold * 0.5)) | screen)
    if n:
        sizes = ndimage.sum(np.ones_like(dist), lab, range(1, n + 1))
        backdrop |= np.isin(lab, 1 + np.nonzero(sizes >= 150)[0])
    alpha[backdrop] = 0
    alpha[~ndimage.binary_dilation(backdrop, iterations=12)] = 1  # deep inside the figure: never keyed
    # keep the figure: the biggest solid blob and anything sizeable attached to it, drop specks in the backdrop
    solid = alpha > 0.5
    lab, n = ndimage.label(ndimage.binary_closing(solid, iterations=2))
    if n > 1:
        sizes = ndimage.sum(solid, lab, range(1, n + 1))
        keep = np.isin(lab, 1 + np.nonzero(sizes >= 0.02 * sizes.max())[0])
        alpha *= ndimage.binary_dilation(keep, iterations=4)
    alpha = ndimage.gaussian_filter(alpha, 0.6)
    a = np.clip(alpha, 1e-3, 1)[..., None]
    soft = (alpha > 0.02) & (alpha < 0.98)
    rgb[soft] = np.clip((rgb[soft] - (1 - a[soft]) * bg_color[soft]) / a[soft], 0, 1)  # un-mix the backdrop
    if despill:  # green light bounced onto edges: clamp green to the brighter of red/blue
        rgb[..., 1] = np.minimum(rgb[..., 1], np.maximum(rgb[..., 0], rgb[..., 2]))
    return np.dstack([rgb, alpha])


def looks(ch):
    """Output groups: the default look ("") and each variant."""
    return [""] + list(ch.get("variants", {}))


def raw_layers(cfg, cid, ch):
    """{(look, expression): raw RGB (path or uint8 array)}. A variant's expressions = the variant drawing with that
    expression's head pasted in through the same feathered mask the repaint used."""
    raw = RAW / cid
    names = list(ch["expressions"])
    out = {}
    for e in names:
        if (raw / (e + ".png")).is_file():
            out[("", e)] = raw / (e + ".png")
    mask = None
    for v in looks(ch)[1:]:
        vp = raw / ("var_%s.png" % v)
        if not vp.is_file():
            continue
        out[(v, names[0])] = vp
        vimg = np.asarray(Image.open(vp).convert("RGB")).astype(np.float32)
        for e in names[1:]:
            if not (raw / (e + ".png")).is_file():
                continue
            if mask is None:
                mask = head_mask_px(cfg, ch)[..., None]
            eimg = np.asarray(Image.open(raw / (e + ".png")).convert("RGB")).astype(np.float32)
            out[(v, e)] = np.clip(vimg * (1 - mask) + eimg * mask, 0, 255).astype(np.uint8)
    return out


def post(cfg, cid, ch):
    """Key every look x expression, crop all to their union box (so they stay aligned) and scale to out_height."""
    k = cfg["key"]
    layers = {key: chroma_key(src, float(k["threshold"]), bool(k.get("despill", True)), tuple(k.get("hue", (90, 200))))
              for key, src in raw_layers(cfg, cid, ch).items()}
    if not layers:
        return []
    union = np.zeros(next(iter(layers.values())).shape[:2], bool)
    for a in layers.values():
        union |= a[..., 3] > 0.1
    ys, xs = np.nonzero(union)
    box = (xs.min(), ys.min(), xs.max() + 1, ys.max() + 1)
    oh = int(cfg.get("out_height", 0))
    saved = []
    for (v, e), a in layers.items():
        im = Image.fromarray(np.clip(a * 255, 0, 255).astype(np.uint8), "RGBA").crop(box)
        if oh and im.height != oh:
            im = im.resize((round(im.width * oh / im.height), oh), Image.LANCZOS)
        d = OUT / cid / v if v else OUT / cid
        d.mkdir(parents=True, exist_ok=True)
        im.save(d / (e + ".png"))
        saved.append(("%s/%s" % (v, e) if v else e, im.size))
    return saved


def sheet(cfg, cid):
    """Contact sheet: one row per look (default + variants), one column per expression."""
    ch = cfg["characters"][cid]
    th, pad, label_w = 300, 10, 120
    rows = []
    for v in looks(ch):
        d = OUT / cid / v if v else OUT / cid
        row = [(e, Image.open(d / (e + ".png"))) for e in ch["expressions"] if (d / (e + ".png")).is_file()]
        if row:
            rows.append((v or "default", [(e, im.resize((round(im.width * th / im.height), th), Image.LANCZOS)) for e, im in row]))
    if not rows:
        return None
    W = label_w + max(sum(im.width + pad for _, im in r) for _, r in rows) + pad
    S = Image.new("RGBA", (W, 34 + len(rows) * (th + pad) + pad), (40, 44, 60, 255))
    d = ImageDraw.Draw(S)
    try:
        font = ImageFont.truetype(str(ROOT / "assets" / "fonts" / "Pretendard-Bold.otf"), 20)
    except OSError:
        font = None
    x = label_w
    for e, im in rows[0][1]:
        d.text((x, 6), e, fill=(240, 220, 120), font=font)
        x += im.width + pad
    for r, (name, row) in enumerate(rows):
        y = 34 + r * (th + pad)
        d.text((10, y + th // 2 - 10), name, fill=(240, 240, 250), font=font)
        x = label_w
        for _, im in row:
            S.alpha_composite(im, (x, y))
            x += im.width + pad
    SHOTS.mkdir(exist_ok=True)
    p = SHOTS / ("portraits_%s.png" % cid)
    S.convert("RGB").save(p)
    return p


# ------------------------------------------------------------------ main

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("targets", nargs="*", help="character, character/expression or character/variant")
    ap.add_argument("--url", default=comfy_client.DEFAULT_URL)
    ap.add_argument("--seed", type=int, help="base drawing seed (saved to the recipe)")
    ap.add_argument("--post-only", action="store_true")
    ap.add_argument("--sheet", action="store_true", help="only rebuild contact sheets")
    a = ap.parse_args()
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    cfg = json.loads(RECIPE.read_text(encoding="utf-8"))
    global OUT
    OUT = ROOT / cfg.get("out_dir", "assets/sets/portraits/ai")  # a game that uses the portraits directly sets e.g. "assets/portraits"
    chars = cfg["characters"]
    jobs = {}  # cid -> (expressions, variants)
    for t in a.targets or list(chars):
        cid, _, part = t.partition("/")
        if cid not in chars:
            sys.exit("unknown character %s (have %s)" % (cid, ", ".join(chars)))
        ch = chars[cid]
        clash = set(ch["expressions"]) & set(ch.get("variants", {}))
        if clash:
            sys.exit("%s: a variant and an expression share a name: %s" % (cid, ", ".join(clash)))
        ex, va = jobs.setdefault(cid, (set(), set()))
        if not part:
            ex.update(ch["expressions"])
            va.update(ch.get("variants", {}))
        elif part in ch["expressions"]:
            ex.add(part)
        elif part in ch.get("variants", {}):
            va.add(part)
        else:
            sys.exit("unknown %s/%s (expressions: %s; variants: %s)"
                     % (cid, part, ", ".join(ch["expressions"]), ", ".join(ch.get("variants", {})) or "-"))
    if not (a.post_only or a.sheet):
        comfy_client.check(a.url)
    thr = float(cfg["key"]["threshold"])
    retries = int(cfg.get("variant_retries", 3))
    for cid, (exprs, variants) in jobs.items():
        ch = chars[cid]
        if not (a.post_only or a.sheet):
            seed = a.seed if a.seed is not None else int(ch["seed"])
            vseeds = {v: int(ch["variants"][v].get("seed", 1)) for v in variants}
            graph, saves = build(cfg, ch, seed, exprs, vseeds)
            secs = render(a.url, graph, saves, RAW / cid)
            what = sorted(exprs) + ["@" + v for v in sorted(variants)]
            print("rendered %-10s %s  seed=%d in %.0fs" % (cid, ", ".join(what), seed, secs), flush=True)
            if a.seed is not None and seed != ch["seed"]:
                save_seed(cid, None, seed)
                if len(exprs) < len(ch["expressions"]) or len(variants) < len(ch.get("variants", {})):
                    print("note: new base seed, re-render the rest too:  gen_portraits_ai.py " + cid)
            for v in sorted(variants):
                s0 = vseeds[v]
                for attempt in range(retries + 1):
                    ok, share = backdrop_ok(RAW / cid / ("var_%s.png" % v), thr)
                    if ok:
                        break
                    if attempt == retries:
                        print("warning  %-10s @%s: backdrop still too pale (green %.3f) after %d tries; reword the look or pick a seed"
                              % (cid, v, share, retries + 1), flush=True)
                        break
                    vseeds[v] += 1
                    print("retry    %-10s @%s: backdrop too pale (green %.3f), seed %d" % (cid, v, share, vseeds[v]), flush=True)
                    graph, saves = build(cfg, ch, seed, set(), {v: vseeds[v]})
                    render(a.url, graph, saves, RAW / cid)
                if vseeds[v] != s0:
                    save_seed(cid, v, vseeds[v])
        if not a.sheet:
            # re-key every look x expression together so the shared crop box stays consistent
            for n, size in post(cfg, cid, ch):
                print("saved    %-10s %-18s %dx%d" % (cid, n, size[0], size[1]), flush=True)
        p = sheet(cfg, cid)
        if p:
            print("sheet    " + str(p.relative_to(ROOT)))


if __name__ == "__main__":
    main()
