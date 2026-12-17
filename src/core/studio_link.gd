extends Node
## Game side of the Studio editor plugin (addons/studio). Active when the game runs from the Godot
## editor (EngineDebugger.is_active()); talks over Godot's debugger channel, so no ports or setup.
##   game -> editor  "studio:state" [dict]: the current scene's `studio_state()` + fps/paused, 4x per second
##   editor -> game  "studio:goto" [args]  replace the DevTools args and reload the main scene (jump to any scene)
##                   "studio:seek" [cmd]   scrub bar -> the current scene's `studio_seek(cmd)`
##                   "studio:shot" [path]  save the current frame as PNG
## Game-specific contract (in the main scene script): studio_state() -> Dictionary, optionally with
## "timeline": {kind, label, pos, max, ...}; studio_seek(cmd: Dictionary).
## Never touches player progress/settings (the game skips saving when launched with user args).

const STATE_INTERVAL := 0.25

var _next := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	EngineDebugger.register_message_capture("studio", _on_message)


func _exit_tree() -> void:
	if EngineDebugger.has_capture("studio"):
		EngineDebugger.unregister_message_capture("studio")


func _process(_delta: float) -> void:
	var t := Time.get_ticks_msec() / 1000.0
	if t < _next:
		return
	_next = t + STATE_INTERVAL
	EngineDebugger.send_message("studio:state", [_state()])


func _state() -> Dictionary:
	var s := {"fps": Engine.get_frames_per_second(), "paused": get_tree().paused}
	var scene := get_tree().current_scene
	if scene and scene.has_method("studio_state"):
		s.merge(scene.studio_state(), true)
	return s


func _on_message(message: String, data: Array) -> bool:
	var m := message.trim_prefix("studio:")
	match m:
		"goto":
			DevTools.set_args(data[0] if not data.is_empty() else [])
			get_tree().paused = false
			Menus.close_all()
			get_tree().reload_current_scene()
		"seek":
			var scene := get_tree().current_scene
			if scene and scene.has_method("studio_seek") and not data.is_empty():
				scene.studio_seek(data[0])
		"shot":
			var img := get_viewport().get_texture().get_image()
			var path := str(data[0])
			DirAccess.make_dir_recursive_absolute(path.get_base_dir())
			img.save_png(path)
		_:
			return false
	_next = 0.0  # report the new state right away
	return true
