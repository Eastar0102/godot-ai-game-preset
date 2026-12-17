@tool
extends RefCounted
## Studio adapter (game-specific half of addons/studio). Fill in tree/detail/run/game_args/node_from_state for your game.

func tree() -> Array:
	return [{"id": "screen/title", "label": "타이틀", "kind": "screen"}]


func detail(id: String) -> Dictionary:
	if id == "project":
		return {"title": "Game Preset", "subtitle": "프로젝트", "actions": [{"id": "test", "label": "🧪 테스트"}]}
	if id == "screen/title":
		return {"title": "타이틀", "subtitle": "화면", "shot": true}
	return {}


func game_args(id: String) -> Variant:
	return PackedStringArray() if id in ["project", "screen/title"] else null


func node_from_state(_st: Dictionary) -> String:
	return "screen/title"


func run(_id: String, action: String, _params: Dictionary) -> Dictionary:
	if action == "test":
		var root := ProjectSettings.globalize_path("res://").trim_suffix("/")
		return {"label": "테스트", "cmds": [["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", root + "/tools/test.ps1"]]}
	return {}
