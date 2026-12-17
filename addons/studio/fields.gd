@tool
extends RefCounted
## Generic edit fields for the Studio inspector (game-agnostic). The adapter declares them in detail(id)["fields"];
## each one points at a value in a project JSON file and is written back with JsonEdit (formatting kept).
## The running game hot-reloads data files, so edits show up live.
##
## Field: {type, label, file, path, value, section?, help?}
##   text    multiline? (default true), row_action? {id, label, params}
##   number  min?, max?, step? (default 1; integer steps write integers), suffix?
##   choice  options: [value] or [[value, label]]
##   bool
##   grid    value: [row strings], palette: [{char, label, color, unique?}], erase: char, fill?: char
##   list    value: [items], item_fields: [{key, label, type, ...}] (key "" = the item itself, "a.b" = nested),
##           new_item?: value for "+ 추가" (default: copy of the last item), item_label?: "{n}. ..." ({n} = 1-based),
##           item_action?: {id, label, param}  -> run_action(node, id, {param: index})
##           item_label may name item values: "{n}. {who}: {text.ko}" (cut to 48 chars).
##           An item field with only_if: "<key>" shows only on items that have that key (mixed-shape lists like
##           dialogue lines); a field whose key the item lacks still shows and adds the key when edited.

const JsonEdit := preload("res://addons/studio/json_edit.gd")
const Store := preload("res://addons/studio/store.gd")
const GridEdit := preload("res://addons/studio/grid_edit.gd")
const MUTED := Color("8b93a3")

var node_id := ""
var plugin: EditorPlugin
var on_structure: Callable  # called after list add/move/remove so the inspector rebuilds
var _busy := 0  # sliders being dragged
var _grids: Array = []
var _ver := {}


## True while the person is mid-gesture (dragging a slider, painting a grid): don't rebuild the inspector.
func busy() -> bool:
	for g in _grids:
		if is_instance_valid(g) and g.is_painting():
			return true
	return _busy > 0


## Adds the controls for fields to box, grouped under their section headings.
func build(box: VBoxContainer, fields: Array, section_fn: Callable) -> void:
	var sections: Array = []
	var by := {}
	for f in fields:
		var s := str(f.get("section", "편집"))
		if not by.has(s):
			by[s] = []
			sections.append(s)
		by[s].append(f)
	for s in sections:
		section_fn.call(s)
		for f in by[s]:
			box.add_child(field(f))


func field(f: Dictionary) -> Control:
	var v := VBoxContainer.new()
	var head := HBoxContainer.new()
	var lab := _label(str(f.get("label", "")), true)
	lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if f.has("help"):
		lab.tooltip_text = str(f["help"])
		lab.mouse_filter = Control.MOUSE_FILTER_STOP
	head.add_child(lab)
	var status := _label("", true)
	status.autowrap_mode = TextServer.AUTOWRAP_OFF
	head.add_child(status)
	v.add_child(head)
	var save := func(value: Variant) -> void: _write(f, value, status)
	match str(f.get("type", "text")):
		"text":
			if f.has("row_action"):
				var ra: Dictionary = f["row_action"]
				head.add_child(_action_button(str(ra["label"]), str(ra["id"]), ra.get("params", {})))
			v.add_child(_text(f, save))
		"number":
			v.get_child(0).add_child(_number(f, save))
		"choice":
			v.get_child(0).add_child(_choice(f, save))
		"bool":
			var cb := CheckBox.new()
			cb.button_pressed = bool(f.get("value"))
			cb.toggled.connect(func(on: bool) -> void: save.call(on))
			head.add_child(cb)
		"grid":
			_grid(v, f, save)
		"list":
			_list(v, f, status)
		_:
			v.add_child(_label("알 수 없는 칸 종류: " + str(f.get("type")), true))
	return v


# ------------------------------------------------------------------ simple fields

func _text(f: Dictionary, save: Callable) -> Control:
	var entry := f
	if not f.get("multiline", true):
		var le := LineEdit.new()
		le.text = str(f.get("value", ""))
		var commit := func(_t := "") -> void:
			if le.text != str(entry.get("value", "")):
				save.call(le.text)
		le.text_submitted.connect(commit)
		le.focus_exited.connect(commit)
		return le
	var te := TextEdit.new()
	te.text = str(f.get("value", ""))
	te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	te.scroll_fit_content_height = true
	te.custom_minimum_size = Vector2(0, 34)
	te.focus_exited.connect(func() -> void:
		if te.text != str(entry.get("value", "")):
			save.call(te.text))
	return te


func _number(f: Dictionary, save: Callable) -> Control:
	var s := EditorSpinSlider.new()
	var step := float(f.get("step", 1.0))
	s.step = step
	s.min_value = float(f.get("min", -1e9))
	s.max_value = float(f.get("max", 1e9))
	s.allow_lesser = not f.has("min")
	s.allow_greater = not f.has("max")
	s.hide_slider = not (f.has("min") and f.has("max"))
	s.value = float(f.get("value", 0))
	s.suffix = str(f.get("suffix", ""))
	s.custom_minimum_size = Vector2(130, 0)
	var key := str(f["file"]) + str(f["path"])
	s.grabbed.connect(func() -> void: _busy += 1)
	s.ungrabbed.connect(func() -> void: _busy = maxi(0, _busy - 1))
	s.value_changed.connect(func(x: float) -> void:
		# debounce: the game hot-reloads on every write, so write once the value settles
		_ver[key] = int(_ver.get(key, 0)) + 1
		var mine: int = _ver[key]
		await (Engine.get_main_loop() as SceneTree).create_timer(0.3).timeout
		if _ver.get(key) == mine:
			save.call(int(round(x)) if is_equal_approx(step, roundf(step)) else x))
	return s


func _choice(f: Dictionary, save: Callable) -> Control:
	var ob := OptionButton.new()
	var cur: Variant = f.get("value")
	for o in f.get("options", []):
		var val: Variant = o[0] if o is Array else o
		ob.add_item(str(o[1]) if o is Array else str(o))
		ob.set_item_metadata(ob.item_count - 1, val)
		if str(val) == str(cur):
			ob.select(ob.item_count - 1)
	ob.item_selected.connect(func(i: int) -> void: save.call(ob.get_item_metadata(i)))
	return ob


# ------------------------------------------------------------------ grid

func _grid(v: VBoxContainer, f: Dictionary, save: Callable) -> void:
	var g := GridEdit.new()
	var erase := str(f.get("erase", "."))
	var fill := str(f.get("fill", erase))
	var palette: Array = f.get("palette", [])
	g.setup(f.get("value", []), palette, erase)
	if not palette.is_empty():
		g.brush = str(palette[0]["char"])
	_grids.append(g)
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var bar := HFlowContainer.new()
	var group := ButtonGroup.new()
	for p in palette:
		var b := Button.new()
		b.text = "■ " + str(p.get("label", p["char"]))
		b.add_theme_color_override("font_color", Color(str(p.get("color", "#888"))))
		b.add_theme_color_override("font_pressed_color", Color(str(p.get("color", "#888"))))
		b.toggle_mode = true
		b.button_group = group
		b.tooltip_text = "왼쪽 클릭/드래그로 칠하기 (오른쪽 클릭 = 지우기)"
		var ch := str(p["char"])
		b.button_pressed = ch == g.brush
		b.pressed.connect(func() -> void: g.brush = ch)
		bar.add_child(b)
	v.add_child(bar)
	v.add_child(g)
	var sz := HBoxContainer.new()
	var size_l := _label("", true)
	var upd := func() -> void:
		var gs := g.grid_size()
		size_l.text = "%d × %d" % [gs.x, gs.y]
	upd.call()
	sz.add_child(size_l)
	for spec in [["+열", 1, 0], ["−열", -1, 0], ["+행", 0, 1], ["−행", 0, -1]]:
		var b := Button.new()
		b.text = spec[0]
		b.flat = true
		var dw: int = spec[1]
		var dh: int = spec[2]
		b.pressed.connect(func() -> void: g.resize_grid(dw, dh, fill))
		sz.add_child(b)
	v.add_child(sz)
	g.edited.connect(func(rows: Array) -> void:
		upd.call()
		save.call(rows))


# ------------------------------------------------------------------ list

func _list(v: VBoxContainer, f: Dictionary, status: Label) -> void:
	var items: Array = f.get("value", [])
	var file := str(f["file"])
	var path: Array = f["path"]
	var sub_fields: Array = f.get("item_fields", [])
	for i in items.size():
		var panel := PanelContainer.new()
		var box := VBoxContainer.new()
		panel.add_child(box)
		var head := HBoxContainer.new()
		var t := _item_label(str(f.get("item_label", "{n}")), i, items[i])
		var hl := _label(t, true)
		hl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(hl)
		if f.has("item_action"):
			var ia: Dictionary = f["item_action"]
			head.add_child(_action_button(str(ia["label"]), str(ia["id"]), {str(ia.get("param", "index")): i}))
		var idx := i
		for spec in [["↑", -1], ["↓", 1]]:
			var b := Button.new()
			b.text = spec[0]
			b.flat = true
			var to: int = idx + int(spec[1])
			b.disabled = to < 0 or to >= items.size()
			b.pressed.connect(func() -> void: _structure(JsonEdit.list_move(file, path, idx, to), "순서 변경", f, status))
			head.add_child(b)
		var x := Button.new()
		x.text = "✕"
		x.flat = true
		x.tooltip_text = "이 항목 삭제"
		x.pressed.connect(func() -> void: _structure(JsonEdit.list_remove(file, path, idx), "%d번 삭제" % (idx + 1), f, status))
		head.add_child(x)
		box.add_child(head)
		for sf in sub_fields:
			if sf.has("only_if") and JsonEdit.get_at(items[i], Array(str(sf["only_if"]).split("."))) == null:
				continue
			var s: Dictionary = sf.duplicate()
			var k := str(sf.get("key", ""))
			s["file"] = file
			var sub: Array = Array(k.split(".")) if k != "" else []  # "title.ko" -> ["title", "ko"]
			s["path"] = path + [i] + sub
			s["value"] = JsonEdit.get_at(items[i], sub)
			s["label"] = str(sf.get("label", k))
			box.add_child(field(s))
		v.add_child(panel)
	var add := Button.new()
	add.text = "+ 추가"
	add.pressed.connect(func() -> void:
		var val: Variant = f["new_item"] if f.has("new_item") else "@dup:%d" % (items.size() - 1)
		_structure(JsonEdit.list_insert(file, path, items.size(), val), "항목 추가", f, status))
	v.add_child(add)


## "{n}. {who}: {text.ko}" -> "3. rumi: 안녕" ({n} = 1-based index, other names = values in the item).
func _item_label(tpl: String, i: int, item: Variant) -> String:
	var out := tpl.replace("{n}", str(i + 1))
	var rx := RegEx.create_from_string("[{]([A-Za-z0-9_.]+)[}]")
	for m in rx.search_all(tpl):
		var v: Variant = JsonEdit.get_at(item, Array(m.get_string(1).split(".")))
		var s := "" if v == null else (str(v) if not (v is Dictionary or v is Array) else JsonEdit.compact(v))
		if s.length() > 48:
			s = s.left(47) + "…"
		out = out.replace(m.get_string(), s)
	return out


func _structure(err: String, what: String, f: Dictionary, status: Label) -> void:
	_report(err, "%s: %s" % [f.get("label", ""), what], status)
	if err == "" and on_structure.is_valid():
		on_structure.call()


# ------------------------------------------------------------------ helpers

func _write(f: Dictionary, value: Variant, status: Label) -> void:
	var err := JsonEdit.set_value(str(f["file"]), f["path"], value)
	if err == "":
		f["value"] = value
	_report(err, "수정: " + str(f.get("label", "")), status)


func _report(err: String, what: String, status: Label) -> void:
	if err == "":
		status.text = "저장됨"
		status.remove_theme_color_override("font_color")
		Store.add_log(node_id, what)
	else:
		status.text = "실패"
		status.tooltip_text = err
		status.add_theme_color_override("font_color", Color("ff6b6b"))
		push_warning("Studio: " + err)


func _action_button(text: String, id: String, params: Dictionary) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = "실행 중인 게임에서 보기"
	var nid := node_id
	b.pressed.connect(func() -> void: plugin.run_action(nid, id, params))
	return b


func _label(text: String, muted := false) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if muted:
		l.add_theme_color_override("font_color", MUTED)
	return l
