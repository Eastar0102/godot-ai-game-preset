extends CanvasLayer
## In-game debug panel (debug builds only).
## F1 = show/hide (hidden at start). Sliders edit data values live; "Save to JSON" writes them to data/.

const Ranges := preload("res://src/data_ranges.gd")

var _panel: PanelContainer
var _fps: Label
var _info_label: Label
var _info := {}
var _sliders := {}  # "file/key" -> [HSlider, Label]
var _syncing := false


func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not OS.is_debug_build():
		# Stay alive but empty: other scripts call set_info() every frame, and calling a freed
		# autoload crashes release builds (no safety checks there).
		set_process(false)
		set_process_unhandled_input(false)
		return
	_build()
	DataStore.changed.connect(func(_n: String) -> void: _sync_from_data())


func set_info(key: String, text: String) -> void:
	_info[key] = text
	if _info_label:
		var lines: PackedStringArray = []
		for k in _info:
			lines.append("%s: %s" % [k, _info[k]])
		_info_label.text = "\n".join(lines)


func set_visible_panel(v: bool) -> void:
	if _panel:
		_panel.visible = v


func _process(_delta: float) -> void:
	if _fps:
		_fps.text = "FPS %d" % Engine.get_frames_per_second()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F1:
			_panel.visible = not _panel.visible
			get_viewport().set_input_as_handled()


func _build() -> void:
	_panel = PanelContainer.new()
	_panel.position = Vector2(12, 12)
	_panel.modulate = Color(1, 1, 1, 0.92)
	add_child(_panel)
	var box := VBoxContainer.new()
	_panel.add_child(box)

	var title := Label.new()
	title.text = "DEBUG  [F1 hide]"
	box.add_child(title)
	_fps = Label.new()
	box.add_child(_fps)
	_info_label = Label.new()
	box.add_child(_info_label)

	for file in Ranges.RANGES:
		for key in Ranges.RANGES[file]:
			var r: Array = Ranges.RANGES[file][key]
			var row := HBoxContainer.new()
			var name_l := Label.new()
			name_l.text = "%s.%s" % [file, key]
			name_l.custom_minimum_size.x = 150
			var s := HSlider.new()
			s.min_value = r[0]
			s.max_value = r[1]
			s.step = r[2]
			s.custom_minimum_size.x = 180
			s.focus_mode = Control.FOCUS_NONE  # keep arrow keys for the game
			var val_l := Label.new()
			val_l.custom_minimum_size.x = 60
			s.value_changed.connect(func(v: float) -> void:
				val_l.text = str(v)
				if not _syncing:
					DataStore.set_value(file, key, v))
			row.add_child(name_l)
			row.add_child(s)
			row.add_child(val_l)
			box.add_child(row)
			_sliders["%s/%s" % [file, key]] = [s, val_l]

	var save := Button.new()
	save.text = "Save to JSON"
	save.focus_mode = Control.FOCUS_NONE
	save.pressed.connect(func() -> void:
		for file in Ranges.RANGES:
			DataStore.save(file))
	box.add_child(save)
	_sync_from_data()
	set_info("build", "debug")
	_panel.visible = false


func _sync_from_data() -> void:
	_syncing = true
	for id in _sliders:
		var parts: PackedStringArray = id.split("/")
		var v: Variant = DataStore.get_value(parts[0], parts[1])
		if v != null:
			_sliders[id][0].value = float(v)
			_sliders[id][1].text = str(float(v))
	_syncing = false
