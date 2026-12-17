@tool
extends RefCounted
## Studio work state: one JSON file per scene node in res://studio/items/ (versioned with the game).
## Same format as tools/studio.py (the CLI Claude uses), so both sides read and write the same files.
## Also: in-place edits of one string inside a hand-formatted JSON data file.

const STATUSES := ["none", "todo", "wip", "review", "done"]
const STATUS_LABEL := {"none": "없음", "todo": "할 일", "wip": "작업 중", "review": "확인 필요", "done": "완료"}
const STATUS_COLOR := {"none": Color(0, 0, 0, 0), "todo": Color("8b93a3"), "wip": Color("b08cff"),
	"review": Color("f0b53c"), "done": Color("4cc38a")}


static func root() -> String:
	return ProjectSettings.globalize_path("res://").trim_suffix("/")


static func items_dir() -> String:
	return root() + "/studio/items"


static func safe(id: String) -> String:
	var out := ""
	for c in id:
		if c == "/":
			out += "__"
		elif (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or (c >= "0" and c <= "9") or c in "-_.":
			out += c
		else:
			out += "_"
	return out


static func now() -> String:
	return Time.get_datetime_string_from_system(false, true)


static func shot_path(id: String) -> String:
	return root() + "/shots/studio/%s.png" % safe(id)


static func get_item(id: String) -> Dictionary:
	var d := {}
	var p := items_dir() + "/" + safe(id) + ".json"
	if FileAccess.file_exists(p):
		var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
		if typeof(v) == TYPE_DICTIONARY:
			d = v
	d["id"] = id
	for k in ["status", "notes"]:
		if not d.has(k):
			d[k] = "none" if k == "status" else ""
	for k in ["todos", "requests", "log"]:
		if not d.has(k):
			d[k] = []
	return d


static func put_item(d: Dictionary) -> void:
	var p := items_dir() + "/" + safe(str(d["id"])) + ".json"
	var empty: bool = d["status"] == "none" and str(d["notes"]) == "" and d["todos"].is_empty() \
		and d["requests"].is_empty() and d["log"].is_empty()
	if empty:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
		return
	DirAccess.make_dir_recursive_absolute(items_dir())
	var f := FileAccess.open(p, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(d, " ", false) + "\n")


## Load, change with fn(d), save. Returns the saved item.
static func update(id: String, fn: Callable) -> Dictionary:
	var d := get_item(id)
	fn.call(d)
	put_item(d)
	return d


static func add_log(id: String, text: String, who := "user") -> void:
	update(id, func(d):
		d["log"].append({"at": now(), "who": who, "text": text})
		if d["log"].size() > 200:
			d["log"] = d["log"].slice(-200))


## id -> item for every node that has one.
static func all_items() -> Dictionary:
	var out := {}
	var dir := DirAccess.open(items_dir())
	if dir == null:
		return out
	for n in dir.get_files():
		if n.ends_with(".json"):
			var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(items_dir() + "/" + n))
			if typeof(v) == TYPE_DICTIONARY and v.has("id"):
				out[v["id"]] = v
	return out


## Newest modification time in the items folder (cheap change detection for Claude's CLI edits).
static func items_stamp() -> String:
	var dir := DirAccess.open(items_dir())
	if dir == null:
		return ""
	var s := ""
	for n in dir.get_files():
		s += "%s:%d;" % [n, FileAccess.get_modified_time(items_dir() + "/" + n)]
	return s
