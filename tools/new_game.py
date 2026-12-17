"""Start a new game from this preset (the repository root), or refresh a game's kit files.

The root is the preset: the kit files listed in tools/kit.json live here as originals, next to a small template
game (src/game/, data/) that runs and passes tools/test.ps1. Games live in games/<name>/, each its own Godot project.

    python -I tools/new_game.py create games/<dir> --name "My Game" [--module vn] [--exe MyGame]
        Copies the kit (Studio plugin, core autoloads, menus, test/shot/playtest/build tools, AI asset tools) and the
        starter files (UI strings, credits, audio/music config, data ranges, UI sounds) from here, writes
        project.godot / export_presets.cfg / .gitignore / CLAUDE.md and a runnable stub game in src/<module>/.
    python -I tools/new_game.py sync <dir> [--dry-run]
        Copies this project's kit files over the game's (after improving the kit here). Starter and game files are
        never touched. Prints what changed.
    python -I tools/new_game.py diff <dir>
        Lists kit files that differ between here and the game.

Godot skips sub-folders that contain their own project.godot, so games/ never leaks into the preset project.
"""
import argparse
import filecmp
import json
import pathlib
import re
import shutil
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
KIT = json.loads((ROOT / "tools" / "kit.json").read_text(encoding="utf-8"))


def kit_files(src_root):
    """Every kit file under src_root (folders expanded; .uid companions included)."""
    out = []
    for entry in KIT["files"]:
        p = src_root / entry
        if entry.endswith("/"):
            if p.is_dir():
                out += sorted(f.relative_to(src_root) for f in p.rglob("*") if f.is_file() and "__pycache__" not in f.parts)
        elif p.is_file():
            out.append(p.relative_to(src_root))
            uid = p.with_name(p.name + ".uid")
            if uid.is_file():
                out.append(uid.relative_to(src_root))
    return out


def copy_kit(dst, dry=False):
    changed = []
    for rel in kit_files(ROOT):
        a, b = ROOT / rel, dst / rel
        if b.exists() and filecmp.cmp(a, b, shallow=False):
            continue
        changed.append(("new " if not b.exists() else "upd ") + rel.as_posix())
        if not dry:
            b.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(a, b)
    return changed


PROJECT = """; Engine configuration file.
; It's best edited using the editor UI and not directly,
; since the parameters that go here are not all obvious.
;
; Format:
;   [section] ; section goes between []
;   param=value ; assign values to parameters

config_version=5

[application]

config/name="{name}"
config/version="0.1.0"
run/main_scene="res://src/main.tscn"
config/features=PackedStringArray("4.7", "GL Compatibility")
config/icon="res://icon.svg"

[autoload]

DataStore="*res://src/data_store.gd"
Loc="*res://src/loc.gd"
Settings="*res://src/core/settings.gd"
Sfx="*res://src/sfx.gd"
Music="*res://src/core/music.gd"
Menus="*res://src/ui/menus.gd"
DebugOverlay="*res://src/debug_overlay.gd"
DevTools="*res://src/dev_tools.gd"

[display]

window/size/viewport_width=1280
window/size/viewport_height=720
window/stretch/mode="canvas_items"

[editor_plugins]

enabled=PackedStringArray("res://addons/studio/plugin.cfg")

[gui]

theme/custom_font="res://assets/fonts/Pretendard-SemiBold.otf"

[rendering]

renderer/rendering_method="gl_compatibility"
renderer/rendering_method.mobile="gl_compatibility"

[studio]

adapter="res://src/{module}/studio_adapter.gd"
"""

GITIGNORE = """.godot/
shots/
builds/
*.tmp
assets/raw/
tools/bin/
__pycache__/
# bought/downloaded asset packs: their licences forbid redistributing the raw files
assets/packs/
"""

CLAUDE_MD = """# {name} (Godot 4.7, GDScript)

프리셋(저장소 루트)에서 `tools/new_game.py`로 만든 게임. 공통 부분(Studio, 공통 명령, AI 에셋 도구, 규칙, 키트)은 **루트 `CLAUDE.md`**.
키트 파일은 여기서 고치지 말고 루트에서 고친 뒤 `python -I tools/new_game.py sync games/<이 폴더>`(루트에서; sync가 덮어씀).
게임 코드는 `src/{module}/`, 내용은 `data/*.json`, 테스트는 `tests/test_*.gd`. 명령은 이 폴더에서 돌린다.

## 이 게임의 명령
- 테스트 `tools\\test.ps1` · 자동 플레이 `tools\\playtest.ps1` · 스크린샷 `tools\\shot.ps1 -Screen title -Out shots\\x.png` · 빌드 `tools\\build.ps1`
- (장르별 검증 도구를 만들면 여기에 적는다: 퍼즐 = 솔버, VN = 분기 검사 ...)

## 이 게임의 규칙
- 규칙 로직은 `src/{module}/`의 순수 함수 파일에만 두고 테스트부터 쓴다.
"""

DATA_RANGES = """extends RefCounted
## Allowed ranges for numeric data fields: [min, max, step].
## Used by the debug overlay (slider limits) and by tests (validation).
## When you add a tunable field to data/*.json, add its range here too.

const RANGES := {
\t"music": {
\t\t"fade_seconds": [0.0, 5.0, 0.1],
\t\t"duck_db": [-30.0, 0.0, 1.0],
\t\t"pause_duck_db": [-30.0, 0.0, 1.0],
\t},
}
"""

MUSIC = """{
  "_comment": "Background music. tracks: name -> file under assets/processed/ (wav/ogg, loops automatically) + volume_db. AI tracks: tools/gen_bgm_ai.py + tools/bgm_prompts.json.",
  "fade_seconds": 1.2,
  "duck_db": -12,
  "pause_duck_db": -8,
  "tracks": {}
}
"""

AUDIO = """{
  "_comment": "event -> sound files under assets/processed/ (one picked at random), volume in dB, bus (SFX default, Music for jingles), duck: true lowers the BGM while it plays.",
  "text":      { "files": ["sfx/text.ogg"], "volume_db": -12 },
  "ui_focus":  { "files": ["sfx/ui_focus.ogg"], "volume_db": -14 },
  "ui_select": { "files": ["sfx/ui_select.ogg"], "volume_db": -8 },
  "ui_back":   { "files": ["sfx/ui_back.ogg"], "volume_db": -10 }
}
"""

MAIN_TSCN = """[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://src/{module}/game.gd" id="1"]

[node name="Main" type="Node2D"]
script = ExtResource("1")
"""

STUB_GAME = """extends Node2D
## Stub game made by tools/new_game.py: a title screen with the kit's menus. Replace with the real game.

const MenuScreen := preload("res://src/ui/menu_screen.gd")
const CommonMenus := preload("res://src/ui/common_menus.gd")


func _ready() -> void:
\tLoc.changed.connect(queue_redraw)
\tMenus.open(_title)


func _title() -> Control:
\tvar page := MenuScreen.new(Loc.t("game_title"), 380)
\tpage.add_button(Loc.t("menu_settings"), func() -> void: Menus.open(func() -> Control: return CommonMenus.settings(Callable())))
\tpage.add_button(Loc.t("menu_credits"), func() -> void: Menus.open(CommonMenus.credits))
\tif not OS.has_feature("web"):
\t\tpage.add_button(Loc.t("menu_quit"), func() -> void: Settings.quit())
\treturn page


func studio_state() -> Dictionary:
\treturn {"mode": "title", "menus": Menus.depth()}
"""

STUB_ADAPTER = """@tool
extends RefCounted
## Studio adapter (game-specific half of addons/studio). Fill in tree/detail/run/game_args/node_from_state for your game.

func tree() -> Array:
\treturn [{"id": "screen/title", "label": "타이틀", "kind": "screen"}]


func detail(id: String) -> Dictionary:
\tif id == "project":
\t\treturn {"title": "{name}", "subtitle": "프로젝트", "actions": [{"id": "test", "label": "🧪 테스트"}]}
\tif id == "screen/title":
\t\treturn {"title": "타이틀", "subtitle": "화면", "shot": true}
\treturn {}


func game_args(id: String) -> Variant:
\treturn PackedStringArray() if id in ["project", "screen/title"] else null


func node_from_state(_st: Dictionary) -> String:
\treturn "screen/title"


func run(_id: String, action: String, _params: Dictionary) -> Dictionary:
\tif action == "test":
\t\tvar root := ProjectSettings.globalize_path("res://").trim_suffix("/")
\t\treturn {"label": "테스트", "cmds": [["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", root + "/tools/test.ps1"]]}
\treturn {}
"""


def write(path, text, overwrite=False):
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.exists() and not overwrite:
        return False
    path.write_text(text, encoding="utf-8", newline="\n")
    return True


def export_presets(name, exe, module):
    s = (ROOT / "export_presets.cfg").read_text(encoding="utf-8")
    s = re.sub(r'export_path="builds/windows/[^"]+\.exe"', 'export_path="builds/windows/%s.exe"' % exe, s)
    s = re.sub(r'application/product_name="[^"]*"', 'application/product_name="%s"' % name, s)
    s = re.sub(r'application/file_description="[^"]*"', 'application/file_description="%s"' % name, s)
    s = re.sub(r'src/[a-z0-9_]+/studio_adapter\.gd', 'src/%s/studio_adapter.gd' % module, s)
    return s


def create(a):
    dst = pathlib.Path(a.dir).resolve()
    if (dst / "project.godot").exists():
        sys.exit("%s already has a project.godot (use sync to refresh kit files)" % dst)
    exe = a.exe or re.sub(r"[^A-Za-z0-9]", "", a.name.title()) or "Game"
    fmt = {"name": a.name, "module": a.module}
    n = len(copy_kit(dst))
    write(dst / "project.godot", PROJECT.format(**fmt))
    write(dst / "export_presets.cfg", export_presets(a.name, exe, a.module))
    write(dst / ".gitignore", GITIGNORE)
    write(dst / "CLAUDE.md", CLAUDE_MD.format(**fmt))
    write(dst / "src" / "main.tscn", MAIN_TSCN.format(**fmt))
    write(dst / "src" / a.module / "game.gd", STUB_GAME)
    write(dst / "src" / a.module / "studio_adapter.gd", STUB_ADAPTER.replace("{name}", a.name))
    for rel in KIT["starter"]:  # from the preset's own template game
        b = dst / rel
        if not b.exists() and (ROOT / rel).exists():
            b.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(ROOT / rel, b)
    # fallbacks while the preset itself is being set up (no starter files yet)
    write(dst / "src" / "data_ranges.gd", DATA_RANGES)
    write(dst / "data" / "music.json", MUSIC)
    write(dst / "data" / "audio.json", AUDIO)
    sp = dst / "data" / "strings.json"
    if not sp.exists():
        sys.exit("no data/strings.json in the preset to start from")
    strings = json.loads(sp.read_text(encoding="utf-8"))
    for lang in strings:
        strings[lang]["game_title"] = a.name
        strings[lang]["game_subtitle"] = ""
    sp.write_text(json.dumps(strings, ensure_ascii=False, indent=2) + "\n", encoding="utf-8", newline="\n")
    (dst / "studio").mkdir(exist_ok=True)
    write(dst / "studio" / ".gdignore", "")
    print("created %s: %d kit files + project files, stub game in src/%s/" % (dst, n, a.module))
    print("next: tools\\test.ps1 there, then write src/%s/game.gd and studio_adapter.gd" % a.module)


def sync(a):
    dst = pathlib.Path(a.dir).resolve()
    if not (dst / "project.godot").exists():
        sys.exit("%s is not a Godot project" % dst)
    changed = copy_kit(dst, a.dry_run)
    for c in changed:
        print(c)
    print("%d kit file(s) %s" % (len(changed), "would change" if a.dry_run else "updated"))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    c = sub.add_parser("create")
    c.add_argument("dir")
    c.add_argument("--name", required=True)
    c.add_argument("--module", default="game")
    c.add_argument("--exe")
    s = sub.add_parser("sync")
    s.add_argument("dir")
    s.add_argument("--dry-run", action="store_true")
    d = sub.add_parser("diff")
    d.add_argument("dir")
    a = ap.parse_args()
    if a.cmd == "create":
        create(a)
    elif a.cmd == "sync":
        sync(a)
    else:
        a.dry_run = True
        sync(a)


if __name__ == "__main__":
    main()
