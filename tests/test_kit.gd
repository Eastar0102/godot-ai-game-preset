extends "res://tests/test_case.gd"
## Preset (kit) tests: the game-agnostic Studio helpers, the template game's adapter.

const Adapter := preload("res://src/game/studio_adapter.gd")
const Store := preload("res://addons/studio/store.gd")
const JsonEdit := preload("res://addons/studio/json_edit.gd")


func test_template_adapter_nodes_have_details() -> void:
	var a = Adapter.new()
	for n in a.tree():
		assert_true(a.detail(n["id"]).has("title"), "no title for " + n["id"])
		assert_true(a.game_args(n["id"]) != null, "can't open " + n["id"])
	assert_true(not a.run("project", "test", {}).get("cmds", []).is_empty())


const SRC := '{
  "a": { "ko": "안녕", "en": "hi", "n": 3 },
  "b": [ "hi", "x" ],
  "map": [
    "##",
    "#."
  ],
  "lines": [
    { "t": 1 },
    { "t": 2 },
    { "t": 3 }
  ]
}
'


func _with_file(fn: Callable) -> String:
	var rel := "shots/test_studio_edit.json"
	var full := Store.root() + "/" + rel
	DirAccess.make_dir_recursive_absolute(full.get_base_dir())
	var f := FileAccess.open(full, FileAccess.WRITE)
	f.store_string(SRC)
	f.close()
	fn.call(rel)
	var out := FileAccess.get_file_as_string(full)
	DirAccess.remove_absolute(full)
	return out


func test_json_edit_scalars_keep_formatting() -> void:
	var out := _with_file(func(rel: String) -> void:
		assert_eq(JsonEdit.set_value(rel, ["a", "ko"], "반가워 \"따옴표\""), "")
		assert_eq(JsonEdit.set_value(rel, ["b", 0], "hello"), "")  # same text twice in the file: still exact
		assert_eq(JsonEdit.set_value(rel, ["a", "n"], 4.0), "")  # integral floats are written as ints
		assert_eq(JsonEdit.set_value(rel, ["a", "zz"], 1), "")  # a missing key is added to its object
		assert_true(JsonEdit.set_value(rel, ["nope", "zz"], 1) != ""))
	var want := SRC.replace("\"안녕\"", "\"반가워 \\\"따옴표\\\"\"").replace('[ "hi"', '[ "hello"').replace('"n": 3', '"n": 4, "zz": 1')
	assert_eq(out, want)


func test_json_edit_grid_keeps_layout() -> void:
	var out := _with_file(func(rel: String) -> void:
		assert_eq(JsonEdit.set_value(rel, ["map"], ["###", "#.#", "###"]), ""))
	var want := '"map": [\n    "###",\n    "#.#",\n    "###"\n  ],'
	assert_true(out.contains(want), JSON.stringify(out) + " vs " + JSON.stringify(want))


func test_json_edit_lists() -> void:
	var out := _with_file(func(rel: String) -> void:
		assert_eq(JsonEdit.list_move(rel, ["lines"], 0, 2), "")
		assert_eq(JsonEdit.list_remove(rel, ["lines"], 0), "")
		assert_eq(JsonEdit.list_insert(rel, ["lines"], 2, {"t": 9}), "")
		assert_eq(JsonEdit.list_insert(rel, ["lines"], 0, "@dup:2"), ""))
	assert_true(out.contains('"lines": [
    { "t": 9 },
    { "t": 3 },
    { "t": 1 },
    { "t": 9 }
  ]'), out)
	assert_true(out.contains('"b": [ "hi", "x" ]'))
