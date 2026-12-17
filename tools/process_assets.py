"""Copy the asset files the game uses from assets/raw (downloaded packs) into the project.

Usage (from the project root):  python -I tools/process_assets.py
The list lives in tools/assets_manifest.json. assets/raw is not in git; see assets/CREDITS.md for sources.
"""
import json
import pathlib
import shutil
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
RAW = ROOT / "assets" / "raw"


def main() -> int:
    manifest = json.loads((ROOT / "tools" / "assets_manifest.json").read_text(encoding="utf-8"))
    missing = 0
    for dest, src in manifest["copy"].items():
        s = RAW / src
        d = ROOT / dest
        if not s.is_file():
            print(f"MISSING  {src}")
            missing += 1
            continue
        d.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(s, d)
        print(f"ok       {dest}")
    print(f"\n{len(manifest['copy']) - missing} copied, {missing} missing")
    return 1 if missing else 0


if __name__ == "__main__":
    sys.exit(main())
