"""Interchangeable asset sets (game-agnostic): make several versions of the same assets, compare, switch.

    python -I tools/asset_sets.py list                      # kinds, sets, which is active, missing files
    python -I tools/asset_sets.py use <kind> <set>          # copy assets/sets/<kind>/<set>/* to where the game loads them
    python -I tools/asset_sets.py snapshot <kind> <set>     # save what the game uses now as a set (e.g. the original pack)
    python -I tools/asset_sets.py sheet <kind> [--out f]    # sprites: side-by-side comparison PNG of every set

Config: tools/asset_sets.json (kinds -> dest folder, file list, active set, credit line per set).
Sets live in assets/sets/<kind>/<set>/ (not imported by Godot: assets/sets/.gdignore). Generators write there:
tools/gen_sprites.py (code), tools/gen_sprites_ai.py (ComfyUI), tools/gen_sfx.py (synth), tools/gen_sfx_ai.py (ACE-Step).
"""
import argparse
import json
import pathlib
import shutil
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
CONFIG = ROOT / "tools" / "asset_sets.json"
SETS = ROOT / "assets" / "sets"


def load():
    return json.loads(CONFIG.read_text(encoding="utf-8"))


def save(cfg):
    text = CONFIG.read_text(encoding="utf-8")
    # keep the hand layout: only the "active" values change
    for kind, k in cfg["kinds"].items():
        start = text.index('"%s": {' % kind)
        a = text.index('"active": "', start) + len('"active": "')
        b = text.index('"', a)
        text = text[:a] + k["active"] + text[b:]
    CONFIG.write_text(text, encoding="utf-8", newline="\n")


def sets_of(kind):
    d = SETS / kind
    return sorted(p.name for p in d.iterdir() if p.is_dir()) if d.is_dir() else []


def missing(kind, name, k):
    return [f for f in k["files"] if not (SETS / kind / name / f).is_file()]


def cmd_list(cfg):
    for kind, k in cfg["kinds"].items():
        print("%s (active: %s)" % (kind, k["active"]))
        for s in sets_of(kind):
            m = missing(kind, s, k)
            print("  %s %-8s %s" % ("*" if s == k["active"] else " ", s, "complete" if not m else "missing %d: %s" % (len(m), ", ".join(m[:4]))))


def cmd_use(cfg, kind, name):
    k = cfg["kinds"][kind]
    m = missing(kind, name, k)
    if m:
        sys.exit("set %s/%s is missing %d files: %s" % (kind, name, len(m), ", ".join(m)))
    for f in k["files"]:
        d = ROOT / k["dest"] / f
        d.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(SETS / kind / name / f, d)
    k["active"] = name
    save(cfg)
    print("using %s/%s (%d files). Credit: %s" % (kind, name, len(k["files"]), k.get("credits", {}).get(name, "?")))
    print("Godot re-imports on the next editor focus / tools\\test.ps1 / shot.ps1 run.")


def cmd_snapshot(cfg, kind, name):
    k = cfg["kinds"][kind]
    for f in k["files"]:
        s = ROOT / k["dest"] / f
        d = SETS / kind / name / f
        d.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(s, d)
    print("saved %d files to assets/sets/%s/%s" % (len(k["files"]), kind, name))


def cmd_sheet(cfg, kind, out):
    from PIL import Image, ImageDraw, ImageFont
    k = cfg["kinds"][kind]
    names = sets_of(kind)
    imgs = [f for f in k["files"] if f.endswith(".png")]
    cell, pad, label_w = 96, 8, 90
    W = label_w + len(imgs) * (cell + pad)
    H = len(names) * (cell + pad) + 24
    sheet = Image.new("RGBA", (W, H), (22, 26, 40, 255))
    dr = ImageDraw.Draw(sheet)
    try:
        font = ImageFont.truetype(str(ROOT / "assets" / "fonts" / "Pretendard-SemiBold.otf"), 14)
    except OSError:
        font = ImageFont.load_default()
    for x, f in enumerate(imgs):
        dr.text((label_w + x * (cell + pad), 4), f.replace(".png", "")[:12], fill=(150, 160, 180), font=font)
    for y, s in enumerate(names):
        top = 24 + y * (cell + pad)
        dr.text((6, top + cell // 2 - 8), s + (" *" if s == k["active"] else ""), fill=(255, 209, 102) if s == k["active"] else (230, 233, 240), font=font)
        for x, f in enumerate(imgs):
            left = label_w + x * (cell + pad)
            # checkerboard so transparency is visible
            for cy in range(0, cell, 12):
                for cx in range(0, cell, 12):
                    c = (128, 134, 150) if (cx // 12 + cy // 12) % 2 else (104, 110, 128)
                    dr.rectangle([left + cx, top + cy, left + cx + 11, top + cy + 11], fill=c)
            p = SETS / kind / s / f
            if p.is_file():
                im = Image.open(p).convert("RGBA")
                k2 = min(cell / im.width, cell / im.height)
                im = im.resize((max(1, int(im.width * k2)), max(1, int(im.height * k2))), Image.LANCZOS)
                sheet.alpha_composite(im, (left + (cell - im.width) // 2, top + (cell - im.height) // 2))
            else:
                dr.text((left + 30, top + 40), "없음", fill=(255, 107, 107), font=font)
    out = pathlib.Path(out) if out else ROOT / "shots" / ("sets_%s.png" % kind)
    out.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(out)
    print("saved", out)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("cmd", choices=["list", "use", "snapshot", "sheet"])
    ap.add_argument("kind", nargs="?")
    ap.add_argument("set", nargs="?")
    ap.add_argument("--out")
    a = ap.parse_args()
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    cfg = load()
    if a.cmd == "list":
        return cmd_list(cfg)
    if a.kind not in cfg["kinds"]:
        sys.exit("kind must be one of: " + ", ".join(cfg["kinds"]))
    if a.cmd == "sheet":
        return cmd_sheet(cfg, a.kind, a.out)
    if not a.set:
        sys.exit("set name required")
    if a.cmd == "use":
        return cmd_use(cfg, a.kind, a.set)
    if a.cmd == "snapshot":
        return cmd_snapshot(cfg, a.kind, a.set)


if __name__ == "__main__":
    main()
