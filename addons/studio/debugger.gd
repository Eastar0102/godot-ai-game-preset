@tool
extends EditorDebuggerPlugin
## Editor side of the live link: the running game (src/core/studio_link.gd) sends "studio:state";
## the Studio sends "studio:goto" / "studio:seek" / "studio:shot" back over Godot's own debugger channel.

signal state_changed(state: Dictionary)
signal connected_changed(on: bool)

var state := {}
var _session_id := -1


func _has_capture(prefix: String) -> bool:
	return prefix == "studio"


func _capture(message: String, data: Array, session_id: int) -> bool:
	if message == "studio:state" and not data.is_empty():
		_session_id = session_id
		state = data[0]
		state_changed.emit(state)
		return true
	return false


func _setup_session(session_id: int) -> void:
	var s := get_session(session_id)
	s.started.connect(func():
		_session_id = session_id
		connected_changed.emit(true))
	s.stopped.connect(func():
		if _session_id == session_id:
			_session_id = -1
			state = {}
			connected_changed.emit(false)
			state_changed.emit(state))


func is_live() -> bool:
	if _session_id < 0:
		return false
	var s := get_session(_session_id)
	return s != null and s.is_active()


func send(message: String, data: Array) -> bool:
	if not is_live():
		return false
	get_session(_session_id).send_message("studio:" + message, data)
	return true
