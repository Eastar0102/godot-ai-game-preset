extends Control
## One menu page: a panel with an optional title and a vertical list of widgets.
## Works with mouse, keyboard and gamepad (ui_* actions). Build it in a function and
## open it with Menus.open(func() -> Control: return page) so it can be rebuilt on language change.
##
##   var page := MenuScreen.new("Settings")
##   page.add_slider("Music", 0.8, func(v): ...)
##   page.add_button("Back", Menus.back)

const UiTheme := preload("res://src/ui/ui_theme.gd")

var panel: PanelContainer
var list: VBoxContainer
var anchor_y := 0.5
var _inner_width := 0.0


func _init(title := "", width := 480.0, p_anchor_y := 0.5) -> void:
	anchor_y = p_anchor_y
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = UiTheme.shared()
	panel = PanelContainer.new()
	panel.custom_minimum_size = Vector2(width, 0)
	_inner_width = width - 56.0  # panel content margins (ui_theme: 28 each side)
	add_child(panel)
	list = VBoxContainer.new()
	list.add_theme_constant_override("separation", 10)
	panel.add_child(list)
	if title != "":
		add_label(title, 32)
		add_spacer(4)
	resized.connect(_layout)
	panel.resized.connect(_layout)


## Removes the panel background (e.g. for a title screen drawn by the game).
func set_transparent() -> void:
	panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())


func add_label(text: String, font_size := 22, color := UiTheme.C_TEXT, align := HORIZONTAL_ALIGNMENT_CENTER, parent: Control = null) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = align
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if parent == null:
		# A wrapped label with no width yet reports a huge height and stretches the panel; give it the width up front.
		l.custom_minimum_size.x = _inner_width
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	_add(l, parent)
	return l


func add_spacer(height: float) -> void:
	var c := Control.new()
	c.custom_minimum_size.y = height
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	list.add_child(c)


func add_button(text: String, on_press: Callable, disabled := false, parent: Control = null) -> Button:
	var b := Button.new()
	b.text = text
	b.disabled = disabled
	b.custom_minimum_size.y = 48
	b.pressed.connect(func() -> void:
		_sfx("ui_select")
		on_press.call())
	b.focus_entered.connect(_sfx.bind("ui_focus"))
	_add(b, parent)
	return b


## 0..1 slider with a percentage readout. Left/right (or stick) changes it when focused.
func add_slider(text: String, value: float, on_change: Callable) -> HSlider:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	var l := Label.new()
	l.text = text
	l.custom_minimum_size.x = 160
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.value = value
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.custom_minimum_size.y = 28
	s.focus_mode = Control.FOCUS_ALL
	var v := Label.new()
	v.custom_minimum_size.x = 64
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.text = "%d%%" % roundi(value * 100)
	s.value_changed.connect(func(x: float) -> void:
		v.text = "%d%%" % roundi(x * 100)
		on_change.call(x))
	s.focus_entered.connect(_sfx.bind("ui_focus"))
	# Highlight the row's label while the slider has focus (the thin track alone is easy to miss).
	s.focus_entered.connect(func() -> void: l.add_theme_color_override("font_color", UiTheme.C_ACCENT))
	s.focus_exited.connect(func() -> void: l.remove_theme_color_override("font_color"))
	row.add_child(l)
	row.add_child(s)
	row.add_child(v)
	list.add_child(row)
	return s


func add_toggle(text: String, on: bool, on_toggle: Callable) -> CheckButton:
	var c := CheckButton.new()
	c.text = text
	c.button_pressed = on
	c.custom_minimum_size.y = 48
	c.toggled.connect(func(v: bool) -> void:
		_sfx("ui_select")
		on_toggle.call(v))
	c.focus_entered.connect(_sfx.bind("ui_focus"))
	list.add_child(c)
	return c


## A button that cycles through options: press, or left/right while focused.
func add_choice(text: String, options: Array, index: int, on_change: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size.y = 48
	var state := {"i": clampi(index, 0, options.size() - 1)}
	var refresh := func() -> void:
		b.text = "%s   ◀  %s  ▶" % [text, options[state["i"]]]
	var shift := func(d: int) -> void:
		state["i"] = posmod(state["i"] + d, options.size())
		refresh.call()
		_sfx("ui_select")
		on_change.call(state["i"])
	refresh.call()
	b.pressed.connect(shift.bind(1))
	b.gui_input.connect(func(e: InputEvent) -> void:
		if e.is_action_pressed("ui_left"):
			shift.call(-1)
			b.accept_event()
		elif e.is_action_pressed("ui_right"):
			shift.call(1)
			b.accept_event())
	b.focus_entered.connect(_sfx.bind("ui_focus"))
	list.add_child(b)
	return b


func add_grid(columns: int) -> GridContainer:
	var g := GridContainer.new()
	g.columns = columns
	g.add_theme_constant_override("h_separation", 10)
	g.add_theme_constant_override("v_separation", 10)
	list.add_child(g)
	return g


func add_row() -> HBoxContainer:
	var r := HBoxContainer.new()
	r.alignment = BoxContainer.ALIGNMENT_CENTER
	r.add_theme_constant_override("separation", 12)
	list.add_child(r)
	return r


# ---------------------------------------------------------------- focus

func focusables() -> Array[Control]:
	var out: Array[Control] = []
	_collect(self, out)
	return out


func focus_first() -> void:
	focus_index(0)


func focus_index(i: int) -> void:
	var f := focusables()
	if f.is_empty():
		return
	i = clampi(i, 0, f.size() - 1)
	# skip disabled buttons
	for k in f.size():
		var c: Control = f[(i + k) % f.size()]
		if not (c is BaseButton and c.disabled):
			c.grab_focus()
			return


func focused_index() -> int:
	var owner_focus := get_viewport().gui_get_focus_owner()
	return focusables().find(owner_focus)


func _collect(node: Node, out: Array[Control]) -> void:
	for c in node.get_children():
		if c is Control and c.visible:
			if c.focus_mode != Control.FOCUS_NONE:
				out.append(c)
			_collect(c, out)


# ---------------------------------------------------------------- internals

func _add(c: Control, parent: Control) -> void:
	(parent if parent != null else list).add_child(c)


func _layout() -> void:
	var y := clampf(size.y * anchor_y - panel.size.y / 2.0, 8.0, maxf(8.0, size.y - panel.size.y - 8.0))
	panel.position = Vector2((size.x - panel.size.x) / 2.0, y).round()


func _sfx(event: String) -> void:
	var s := get_node_or_null("/root/Sfx")
	if s:
		s.play(event)
