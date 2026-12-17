extends CanvasLayer
## Menu stack (autoload "Menus"). Pages are built by callables so they can be rebuilt when the language changes.
##   Menus.open(build_settings)          push a page (Esc / gamepad B goes back)
##   Menus.open(build_title, false)      a root page that Esc cannot close
##   Menus.back() / Menus.close_all() / Menus.is_open()
## `changed` fires after every push/pop so the game can pause/unpause.

signal changed

var _stack: Array[Dictionary] = []  # {builder, node, closable}


func _ready() -> void:
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS
	Loc.changed.connect(_rebuild_all)
	DataStore.changed.connect(func(_name: String) -> void: _rebuild_all())  # live data edits (Studio, hot reload)


func open(builder: Callable, closable := true) -> Control:
	if not _stack.is_empty():
		_stack.back()["node"].visible = false
	var node: Control = builder.call()
	add_child(node)
	_stack.append({"builder": builder, "node": node, "closable": closable})
	node.call_deferred("focus_first")
	changed.emit()
	return node


func back() -> void:
	if _stack.is_empty() or not _stack.back()["closable"]:
		return
	_sfx("ui_back")
	_pop()


func close_all() -> void:
	while not _stack.is_empty():
		_stack.pop_back()["node"].queue_free()
	changed.emit()


func is_open() -> bool:
	return not _stack.is_empty()


func depth() -> int:
	return _stack.size()


func _pop() -> void:
	_stack.pop_back()["node"].queue_free()
	if not _stack.is_empty():
		var top: Control = _stack.back()["node"]
		top.visible = true
		top.call_deferred("focus_first")
	changed.emit()


func _rebuild_all() -> void:
	for i in _stack.size():
		var e: Dictionary = _stack[i]
		var old: Control = e["node"]
		var was_top := i == _stack.size() - 1
		var focus: int = old.focused_index() if was_top else 0
		var node: Control = e["builder"].call()
		node.visible = old.visible
		add_child(node)
		e["node"] = node
		old.queue_free()
		if was_top:
			node.call_deferred("focus_index", maxi(focus, 0))


func _unhandled_input(event: InputEvent) -> void:
	if is_open() and event.is_action_pressed("ui_cancel"):
		back()
		get_viewport().set_input_as_handled()


func _sfx(event: String) -> void:
	var s := get_node_or_null("/root/Sfx")
	if s:
		s.play(event)
