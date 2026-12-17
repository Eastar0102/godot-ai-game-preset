@tool
extends EditorPlugin
## Studio editor plugin (game-agnostic). Wires together:
##   - the game adapter (project setting `studio/adapter`, default res://studio_adapter.gd): scene tree + details + actions
##   - dock.gd    right dock: game-flow scene tree, per-scene inspector (status, props, edit fields, audio, AI requests, todos, notes, log)
##   - bottom.gd  bottom panel "Studio": scrub bar, live game state, job console
##   - debugger.gd  link to the running game over Godot's debugger channel (src/core/studio_link.gd on the game side)
##   - jobs.gd    runs pipeline tools (screenshots, tests, music generation...) one at a time
## Work state lives in res://studio/items/*.json; Claude edits the same files with tools/studio.py.

const Store := preload("res://addons/studio/store.gd")
const SETTING := "studio/adapter"

var dock: Control
var bottom: Control
var jobs: Node
var dbg: EditorDebuggerPlugin
var live_node := ""  # node the running game shows

var _adapter: Object
var _adapter_path := ""
var _adapter_mtime := 0
var _pending_seek := {}  # {node, cmd}: send once the game shows node
var _stamp := ""
var _poll := 0.0


func _enter_tree() -> void:
	if not ProjectSettings.has_setting(SETTING):
		ProjectSettings.set_setting(SETTING, "res://studio_adapter.gd")
	ProjectSettings.set_initial_value(SETTING, "res://studio_adapter.gd")
	ProjectSettings.add_property_info({"name": SETTING, "type": TYPE_STRING, "hint": PROPERTY_HINT_FILE, "hint_string": "*.gd"})

	_embed_game_in_editor()
	jobs = preload("res://addons/studio/jobs.gd").new()
	add_child(jobs)
	dbg = preload("res://addons/studio/debugger.gd").new()
	add_debugger_plugin(dbg)
	dbg.state_changed.connect(_on_state)

	dock = preload("res://addons/studio/dock.gd").new()
	dock.name = "Studio"
	dock.plugin = self
	add_control_to_dock(DOCK_SLOT_RIGHT_UL, dock)

	bottom = preload("res://addons/studio/bottom.gd").new()
	bottom.name = "StudioBottom"
	bottom.plugin = self
	add_control_to_bottom_panel(bottom, "Studio")
	jobs.changed.connect(bottom.render_jobs)
	set_process(true)


func _exit_tree() -> void:
	if dock:
		remove_control_from_docks(dock)
		dock.queue_free()
	if bottom:
		remove_control_from_bottom_panel(bottom)
		bottom.queue_free()
	if dbg:
		remove_debugger_plugin(dbg)
	if jobs:
		jobs.queue_free()


## The game adapter, reloaded when its file changes (so Claude can extend it while the editor runs).
func adapter() -> Object:
	var path := str(ProjectSettings.get_setting(SETTING, "res://studio_adapter.gd"))
	var mt := FileAccess.get_modified_time(path)
	if _adapter == null or path != _adapter_path or mt != _adapter_mtime:
		var scr: Script = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE)
		if scr == null:
			push_error("Studio: adapter not found: " + path)
			return null
		_adapter = scr.new()
		_adapter_path = path
		_adapter_mtime = mt
	return _adapter


func _process(delta: float) -> void:
	if dock == null:
		return
	_poll -= delta
	if _poll > 0.0:
		return
	_poll = 1.5
	# items edited by Claude's CLI, data edited anywhere -> refresh the dock
	var s := Store.items_stamp()
	var files := [_adapter_path]
	for f in DirAccess.get_files_at("res://data"):
		if f.ends_with(".json"):
			files.append("res://data/" + f)
	for f in files:
		if f != "" and FileAccess.file_exists(f):
			s += str(FileAccess.get_modified_time(f))
	if s != _stamp:
		_stamp = s
		dock.refresh(true)


# ------------------------------------------------------------------ running game

func is_live() -> bool:
	return EditorInterface.is_playing_scene() and dbg.is_live()


## Show node in the game: jump the running game there, or start the game at that scene.
func open_node(id: String) -> bool:
	var a := adapter()
	if a == null:
		return false
	var args: Variant = a.game_args(id)
	if args == null:
		return false
	if is_live():
		dbg.send("goto", [Array(args)])
		EditorInterface.set_main_screen_editor("Game")
	else:
		_play_with_args(args)
	return true


func _play_with_args(args: PackedStringArray) -> void:
	if EditorInterface.is_playing_scene():
		EditorInterface.stop_playing_scene()
	_embed_game_in_editor()
	EditorInterface.set_main_screen_editor("Game")
	var key := "editor/run/main_run_args"
	var old: Variant = ProjectSettings.get_setting(key, "")
	ProjectSettings.set_setting(key, ("-- " + " ".join(args)) if not args.is_empty() else "")
	EditorInterface.play_main_scene()
	ProjectSettings.set_setting(key, old)  # the run already read it; don't leave it in project.godot


## Run the game inside the editor's Game tab instead of a separate floating window.
func _embed_game_in_editor() -> void:
	var es := EditorInterface.get_editor_settings()
	es.set_project_metadata("game_view", "embed_on_play", true)
	es.set_project_metadata("game_view", "make_floating_on_play", false)


func seek(cmd: Dictionary) -> void:
	dbg.send("seek", [cmd])


func run_action(id: String, action: String, params := {}) -> void:
	if action == "open":
		open_node(id)
		return
	var a := adapter()
	if a == null:
		return
	var spec: Dictionary = a.run(id, action, params)
	if spec.has("seek"):
		if is_live() and live_node == id:
			seek(spec["seek"])
		else:
			_pending_seek = {"node": id, "cmd": spec["seek"]}
			open_node(id)
	elif spec.has("cmds"):
		jobs.add(id, spec)
		make_bottom_panel_item_visible(bottom)


func save_live_shot() -> String:
	if not is_live() or live_node == "":
		return ""
	dbg.send("shot", [Store.shot_path(live_node)])
	Store.add_log(live_node, "실행 중인 게임 화면을 스크린샷으로 저장")
	return live_node


func _on_state(st: Dictionary) -> void:
	var a := adapter()
	live_node = a.node_from_state(st) if a and not st.is_empty() else ""
	if not _pending_seek.is_empty() and live_node == _pending_seek["node"]:
		seek(_pending_seek["cmd"])
		_pending_seek = {}
	bottom.render_state(st)
	dock.on_live_node(live_node)
