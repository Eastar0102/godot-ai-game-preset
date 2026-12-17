@tool
extends Control
## Paintable character grid (game-agnostic): rows of equal-length strings, one char per cell.
## Left mouse paints `brush`, right mouse paints `erase`. Palette entries with "unique": true exist at most once
## (painting one elsewhere clears the old cell). Emits `edited(rows)` once per stroke (on mouse release).

signal edited(rows: Array)

var rows: Array = []
var palette: Array = []  # [{char, label, color, unique?}]
var brush := "#"
var erase := "."
var cell := 22.0

var _painting := false
var _dirty := false
var _colors := {}
var _unique := {}


func setup(p_rows: Array, p_palette: Array, p_erase: String) -> void:
	palette = p_palette
	erase = p_erase
	_colors.clear()
	_unique.clear()
	for p in palette:
		_colors[str(p["char"])] = Color(str(p.get("color", "#888888")))
		if p.get("unique"):
			_unique[str(p["char"])] = true
	set_rows(p_rows)
	mouse_default_cursor_shape = Control.CURSOR_CROSS
	resized.connect(_fit)


func set_rows(p_rows: Array) -> void:
	var w := 0
	for r in p_rows:
		w = maxi(w, str(r).length())
	rows = []
	for r in p_rows:
		rows.append(str(r).rpad(w, erase))
	_fit()
	queue_redraw()


func grid_size() -> Vector2i:
	return Vector2i(str(rows[0]).length() if not rows.is_empty() else 0, rows.size())


func _fit() -> void:
	var gs := grid_size()
	var avail := maxf(size.x, 120.0)
	cell = clampf(floorf(avail / maxf(gs.x, 1)), 10.0, 30.0)
	custom_minimum_size = Vector2(0, cell * gs.y)
	queue_redraw()


func _draw() -> void:
	var gs := grid_size()
	var font := get_theme_default_font()
	var fs := int(cell * 0.6)
	for y in gs.y:
		var r: String = rows[y]
		for x in gs.x:
			var ch := r[x]
			var rect := Rect2(x * cell, y * cell, cell - 1, cell - 1)
			draw_rect(rect, _colors.get(ch, Color(0.5, 0.1, 0.5)))
			if _unique.has(ch) or not _colors.has(ch):
				var c := _colors.get(ch, Color.WHITE) as Color
				var fg := Color.BLACK if c.get_luminance() > 0.5 else Color.WHITE
				draw_string(font, Vector2(x * cell, y * cell + cell * 0.72), ch, HORIZONTAL_ALIGNMENT_CENTER, cell, fs, fg)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		if event.pressed:
			_painting = true
			_paint(event.position, brush if event.button_index == MOUSE_BUTTON_LEFT else erase)
		else:
			_painting = false
			if _dirty:
				_dirty = false
				edited.emit(rows.duplicate())
		accept_event()
	elif event is InputEventMouseMotion and _painting:
		_paint(event.position, brush if event.button_mask & MOUSE_BUTTON_MASK_LEFT else erase)
		accept_event()
	elif event is InputEventMouseMotion:
		var c := _cell_at(event.position)
		var ch := str(rows[c.y])[c.x] if c.x >= 0 else ""
		var lab := ""
		for p in palette:
			if str(p["char"]) == ch:
				lab = str(p.get("label", ch))
		tooltip_text = "(%d, %d) %s" % [c.x, c.y, lab] if c.x >= 0 else ""


func is_painting() -> bool:
	return _painting


func _cell_at(pos: Vector2) -> Vector2i:
	var gs := grid_size()
	var x := int(pos.x / cell)
	var y := int(pos.y / cell)
	if x < 0 or y < 0 or x >= gs.x or y >= gs.y:
		return Vector2i(-1, -1)
	return Vector2i(x, y)


func _paint(pos: Vector2, ch: String) -> void:
	var c := _cell_at(pos)
	if c.x < 0 or str(rows[c.y])[c.x] == ch:
		return
	if _unique.has(ch):
		for y in rows.size():
			rows[y] = str(rows[y]).replace(ch, erase)
	var r: String = rows[c.y]
	rows[c.y] = r.substr(0, c.x) + ch + r.substr(c.x + 1)
	_dirty = true
	queue_redraw()


## Grow/shrink at the right/bottom edge; new cells get `fill`.
func resize_grid(dw: int, dh: int, fill: String) -> void:
	var gs := grid_size()
	var w := maxi(1, gs.x + dw)
	var h := maxi(1, gs.y + dh)
	var out: Array = []
	for y in h:
		var r: String = rows[y] if y < rows.size() else ""
		out.append(r.substr(0, w).rpad(w, fill))
	set_rows(out)
	edited.emit(rows.duplicate())
