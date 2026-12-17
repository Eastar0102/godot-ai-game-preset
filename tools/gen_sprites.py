"""Draw the game's sprites with code (no external art). Recipe: tools/sprite_recipes.json.

    python -I tools/gen_sprites.py                # all sprites -> assets/sets/sprites/code/
    python -I tools/gen_sprites.py --use          # ... and make it the active set (tools/asset_sets.py use sprites code)

Everything is drawn at `scale`x and downsampled, so edges are smooth. Same recipe -> same pixels.
"""
import argparse
import json
import math
import pathlib
import subprocess
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "sets" / "sprites" / "code"
R = json.loads((ROOT / "tools" / "sprite_recipes.json").read_text(encoding="utf-8"))
S = int(R.get("scale", 4))


def hexc(h, a=255):
    h = h.lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), a)


def canvas(w, h):
    return Image.new("RGBA", (w * S, h * S), (0, 0, 0, 0))


def finish(im, w, h):
    return im.resize((w, h), Image.LANCZOS)


def vgrad(w, h, top, bottom):
    """Vertical gradient image (full size)."""
    g = Image.new("RGBA", (w, h))
    px = g.load()
    for y in range(h):
        t = y / max(h - 1, 1)
        c = tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(4))
        for x in range(w):
            px[x, y] = c
    return g


def rounded_mask(w, h, box, radius):
    m = Image.new("L", (w, h), 0)
    ImageDraw.Draw(m).rounded_rectangle(box, radius=radius, fill=255)
    return m


def body(colors):
    b = R["body"]
    n = b["size"]
    W = n * S
    im = canvas(n, n)
    pad = W * b.get("pad", 0.06)
    h = (W - 2 * pad) * b["squish"]
    box = [pad, W - pad - h, W - pad, W - pad]
    rad = (W - 2 * pad) * b["radius"]
    mask = rounded_mask(W, W, box, rad)
    fill = vgrad(W, W, hexc(colors["top"]), hexc(colors["bottom"]))
    im.paste(fill, (0, 0), mask)
    # rim: darker band along the bottom edge
    inner = rounded_mask(W, W, [box[0] + W * 0.035, box[1], box[2] - W * 0.035, box[3] - W * 0.05], rad * 0.9)
    rim = ImageChops.subtract(mask, inner)
    im.paste(Image.new("RGBA", (W, W), hexc(colors["rim"], 150)), (0, 0), rim)
    # soft highlight on the upper left
    hl = Image.new("L", (W, W), 0)
    d = ImageDraw.Draw(hl)
    d.ellipse([box[0] + W * 0.1, box[1] + W * 0.06, box[0] + W * 0.46, box[1] + W * 0.26], fill=int(255 * b["highlight"]))
    hl = hl.filter(ImageFilter.GaussianBlur(W * 0.03))
    hl = ImageChops.multiply(hl, mask)
    im.paste(Image.new("RGBA", (W, W), (255, 255, 255, 255)), (0, 0), hl)
    return finish(im, n, n)


def face(kind):
    """50x29 canvas, like the original faces (the game assumes that aspect)."""
    f = R["face"]
    w, h = 50, 29
    im = canvas(w, h)
    d = ImageDraw.Draw(im)
    ink = hexc(f["ink"])
    W, H = w * S, h * S
    er = W * f["eye"] / 2
    cx = [W / 2 - W * f["gap"] / 2, W / 2 + W * f["gap"] / 2]
    ey = H * 0.36

    def eye_open(x, y, r):
        d.ellipse([x - r, y - r, x + r, y + r], fill=(255, 255, 255, 255))
        pr = r * 0.62
        d.ellipse([x - pr, y - pr + r * 0.1, x + pr, y + pr + r * 0.1], fill=ink)
        if f.get("shine"):
            sr = r * 0.22
            d.ellipse([x - pr * 0.2 - sr, y - pr * 0.35 - sr, x - pr * 0.2 + sr, y - pr * 0.35 + sr], fill=(255, 255, 255, 255))

    def arc_eye(x, y, r, up=True):
        bb = [x - r, y - r * 0.8, x + r, y + r * 0.8]
        d.arc(bb, 200 if up else 20, 340 if up else 160, fill=ink, width=int(S * 2.2))

    def x_eye(x, y, r):
        for a, b2 in (((-1, -1), (1, 1)), ((-1, 1), (1, -1))):
            d.line([x + a[0] * r * 0.75, y + a[1] * r * 0.75, x + b2[0] * r * 0.75, y + b2[1] * r * 0.75], fill=ink, width=int(S * 2.4))

    mx, my = W / 2, H * 0.78
    mw = W * 0.16
    if kind == "normal":
        for x in cx:
            eye_open(x, ey, er)
        d.arc([mx - mw, my - mw * 0.9, mx + mw, my + mw * 0.3], 20, 160, fill=ink, width=int(S * 2))
    elif kind == "happy":
        for x in cx:
            arc_eye(x, ey + er * 0.3, er, up=True)
        d.chord([mx - mw * 1.2, my - mw * 1.1, mx + mw * 1.2, my + mw * 0.6], 0, 180, fill=ink)
    elif kind == "bump":
        for i, x in enumerate(cx):
            eye_open(x, ey, er * (1.12 if i == 0 else 0.85))
        d.ellipse([mx - mw * 0.45, my - mw * 0.7, mx + mw * 0.45, my + mw * 0.2], fill=ink)
    elif kind == "dead":
        for x in cx:
            x_eye(x, ey, er)
        d.line([mx - mw, my - mw * 0.2, mx - mw * 0.33, my - mw * 0.5, mx + mw * 0.33, my - mw * 0.1, mx + mw, my - mw * 0.4],
               fill=ink, width=int(S * 2), joint="curve")
    elif kind == "sad":
        for x in cx:
            eye_open(x, ey + er * 0.15, er * 0.9)
            d.line([x - er, ey - er * 1.25 + (er * 0.35 if x < W / 2 else -er * 0.35) * -1, x + er, ey - er * 1.25 + (er * 0.35 if x < W / 2 else -er * 0.35)],
                   fill=ink, width=int(S * 1.8))
        d.arc([mx - mw, my - mw * 0.2, mx + mw, my + mw * 1.2], 200, 340, fill=ink, width=int(S * 2))
    return finish(im, w, h)


def shadow():
    w, h = 48, 20
    im = Image.new("L", (w * S, h * S), 0)
    ImageDraw.Draw(im).ellipse([w * S * 0.08, h * S * 0.2, w * S * 0.92, h * S * 0.8], fill=150)
    im = im.filter(ImageFilter.GaussianBlur(S * 2.5))
    out = Image.new("RGBA", im.size, (0, 0, 0, 255))
    out.putalpha(im)
    return finish(out, w, h)


def wall():
    c = R["wall"]
    n = c["size"]
    W = n * S
    im = canvas(n, n)
    m = rounded_mask(W, W, [S, S, W - S, W - S], W * 0.12)
    im.paste(vgrad(W, W, hexc(c["top"]), hexc(c["bottom"])), (0, 0), m)
    d = ImageDraw.Draw(im)
    # bevel: light top edge, dark bottom edge
    d.rounded_rectangle([S, S, W - S, W - S], radius=W * 0.12, outline=hexc(c["edge"]), width=int(S * 1.5))
    d.line([W * 0.16, S * 3, W * 0.84, S * 3], fill=(255, 255, 255, 200), width=int(S * 1.5))
    # mirror glint: two diagonal streaks
    g = Image.new("L", (W, W), 0)
    gd = ImageDraw.Draw(g)
    a = int(255 * c["glint"])
    gd.polygon([(W * 0.18, W * 0.70), (W * 0.30, W * 0.70), (W * 0.62, W * 0.22), (W * 0.50, W * 0.22)], fill=a)
    gd.polygon([(W * 0.36, W * 0.70), (W * 0.40, W * 0.70), (W * 0.72, W * 0.22), (W * 0.68, W * 0.22)], fill=a)
    g = ImageChops.multiply(g.filter(ImageFilter.GaussianBlur(S)), m)
    im.paste(Image.new("RGBA", (W, W), (255, 255, 255, 255)), (0, 0), g)
    return finish(im, n, n)


def floor():
    c = R["floor"]
    n = c["size"]
    W = n * S
    base = c["base"]
    im = Image.new("RGBA", (W, W), (base, base, base, 255))
    d = ImageDraw.Draw(im)
    # diamond lattice (grayscale: the game tints the floor)
    step = W / 2
    ln = c["line"]
    for i in range(-2, 5):
        d.line([i * step, 0, i * step + W, W], fill=(ln, ln, ln, 255), width=int(S * 1.2))
        d.line([i * step, W, i * step + W, 0], fill=(ln, ln, ln, 255), width=int(S * 1.2))
    dt = c["dots"]
    for x in (0, W / 2, W):
        for y in (0, W / 2, W):
            r = S * 1.6
            d.ellipse([x - r, y - r, x + r, y + r], fill=(dt, dt, dt, 255))
    return finish(im, n, n)


def pit():
    c = R["pit"]
    n = c["size"]
    W = n * S
    im = canvas(n, n)
    m = rounded_mask(W, W, [W * 0.08, W * 0.08, W * 0.92, W * 0.92], W * 0.22)
    im.paste(Image.new("RGBA", (W, W), hexc(c["rim"])), (0, 0), m)
    core = Image.new("L", (W, W), 0)
    ImageDraw.Draw(core).rounded_rectangle([W * 0.16, W * 0.22, W * 0.84, W * 0.86], radius=W * 0.18, fill=255)
    core = core.filter(ImageFilter.GaussianBlur(S * 3))
    im.paste(Image.new("RGBA", (W, W), hexc(c["core"])), (0, 0), ImageChops.multiply(core, m))
    # thin light lip on top so the hole reads as depth
    ImageDraw.Draw(im).arc([W * 0.08, W * 0.08, W * 0.92, W * 0.92], 200, 340, fill=(90, 100, 130, 200), width=int(S * 1.5))
    return finish(im, n, n)


def goal_frame():
    c = R["goal"]
    n = c["size"]
    W = n * S
    im = canvas(n, n)
    d = ImageDraw.Draw(im)
    L = W * c["bracket"]
    t = W * c["width"]
    p = W * 0.06
    white = (255, 255, 255, 255)
    for sx, sy in ((0, 0), (1, 0), (0, 1), (1, 1)):
        x0 = p if sx == 0 else W - p
        y0 = p if sy == 0 else W - p
        dx = 1 if sx == 0 else -1
        dy = 1 if sy == 0 else -1
        d.rounded_rectangle(sorted([x0, x0 + dx * L])[0:1] + sorted([y0, y0 + dy * t])[0:1] + sorted([x0, x0 + dx * L])[1:] + sorted([y0, y0 + dy * t])[1:], radius=t / 2, fill=white)
        d.rounded_rectangle(sorted([x0, x0 + dx * t])[0:1] + sorted([y0, y0 + dy * L])[0:1] + sorted([x0, x0 + dx * t])[1:] + sorted([y0, y0 + dy * L])[1:], radius=t / 2, fill=white)
    # faint inner fill so the goal reads as a place
    ImageDraw.Draw(im).rounded_rectangle([W * 0.2, W * 0.2, W * 0.8, W * 0.8], radius=W * 0.08, fill=(255, 255, 255, c.get("inner", 70)))
    return finish(im, n, n)


def gem():
    n = R["gem"]["size"]
    W = n * S
    im = canvas(n, n)
    d = ImageDraw.Draw(im)
    cx, cy = W / 2, W / 2
    top, mid, bot, hw = W * 0.18, W * 0.40, W * 0.84, W * 0.30
    # mirror shard: faceted diamond in grays (the game tints it)
    d.polygon([(cx - hw, mid), (cx - hw * 0.5, top), (cx + hw * 0.5, top), (cx + hw, mid), (cx, bot)], fill=(205, 205, 205, 255))
    d.polygon([(cx - hw * 0.5, top), (cx + hw * 0.5, top), (cx + hw * 0.3, mid), (cx - hw * 0.3, mid)], fill=(250, 250, 250, 255))
    d.polygon([(cx - hw, mid), (cx - hw * 0.3, mid), (cx, bot)], fill=(170, 170, 170, 255))
    d.polygon([(cx + hw * 0.3, mid), (cx + hw, mid), (cx, bot)], fill=(140, 140, 140, 255))
    d.line([(cx - hw, mid), (cx - hw * 0.5, top), (cx + hw * 0.5, top), (cx + hw, mid), (cx, bot), (cx - hw, mid)],
           fill=(255, 255, 255, 255), width=int(S * 1.2), joint="curve")
    return finish(im, n, n)


def build():
    return {
        "twin_a_body.png": body(R["twin_a"]),
        "twin_b_body.png": body(R["twin_b"]),
        "face_normal.png": face("normal"),
        "face_happy.png": face("happy"),
        "face_bump.png": face("bump"),
        "face_dead.png": face("dead"),
        "face_sad.png": face("sad"),
        "shadow.png": shadow(),
        "wall.png": wall(),
        "floor.png": floor(),
        "pit.png": pit(),
        "goal_frame.png": goal_frame(),
        "goal_gem.png": gem(),
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--use", action="store_true", help="make this the active sprite set")
    a = ap.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    for name, im in build().items():
        im.save(OUT / name)
        print("ok", name, im.size)
    if a.use:
        subprocess.run([sys.executable, "-I", str(ROOT / "tools" / "asset_sets.py"), "use", "sprites", "code"], check=True)


if __name__ == "__main__":
    main()
