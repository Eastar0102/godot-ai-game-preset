extends RefCounted
## Shared menu theme built in code (font, buttons, panels, sliders, toggles).
## Change colours/font here to re-skin every menu of a new game.

const FONT := preload("res://assets/fonts/Pretendard-SemiBold.otf")

const C_TEXT := Color("#eef1f8")
const C_DIM := Color("#97a0b8")
const C_ACCENT := Color("#ffd166")
const C_PANEL := Color(0.06, 0.07, 0.13, 0.94)
const C_BUTTON := Color(0.13, 0.15, 0.26, 0.95)
const C_BUTTON_HOVER := Color(0.2, 0.24, 0.4, 0.98)
const C_GOOD := Color("#7ee0a1")

static var _shared: Theme


static func shared() -> Theme:
	if _shared == null:
		_shared = make()
	return _shared


static func make() -> Theme:
	var t := Theme.new()
	t.default_font = FONT
	t.default_font_size = 22

	var normal := _box(C_BUTTON, Color(1, 1, 1, 0.07), 2)
	var hover := _box(C_BUTTON_HOVER, Color(1, 1, 1, 0.18), 2)
	var pressed := _box(C_BUTTON_HOVER.lightened(0.1), C_ACCENT, 2)
	var disabled := _box(Color(0.09, 0.1, 0.15, 0.7), Color(1, 1, 1, 0.03), 2)
	var focus := _box(Color(0, 0, 0, 0), C_ACCENT, 3)
	focus.draw_center = false
	focus.set_expand_margin_all(2)
	for type in ["Button", "CheckButton"]:
		t.set_stylebox("normal", type, normal)
		t.set_stylebox("hover", type, hover)
		t.set_stylebox("pressed", type, pressed)
		t.set_stylebox("hover_pressed", type, pressed)
		t.set_stylebox("disabled", type, disabled)
		t.set_stylebox("focus", type, focus)
		t.set_color("font_color", type, C_TEXT)
		t.set_color("font_hover_color", type, Color.WHITE)
		t.set_color("font_focus_color", type, C_ACCENT)
		t.set_color("font_pressed_color", type, C_ACCENT)
		t.set_color("font_hover_pressed_color", type, C_ACCENT)
		t.set_color("font_disabled_color", type, Color(1, 1, 1, 0.25))

	var panel := _box(C_PANEL, Color(1, 1, 1, 0.1), 2)
	panel.set_corner_radius_all(18)
	panel.set_content_margin_all(28)
	t.set_stylebox("panel", "PanelContainer", panel)
	t.set_color("font_color", "Label", C_TEXT)

	var track := StyleBoxFlat.new()
	track.bg_color = Color(1, 1, 1, 0.12)
	track.set_corner_radius_all(4)
	track.content_margin_top = 4
	track.content_margin_bottom = 4
	var fill := track.duplicate()
	fill.bg_color = C_ACCENT.darkened(0.15)
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)
	t.set_stylebox("focus", "HSlider", focus)
	return t


static func _box(bg: Color, border: Color, width: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(width)
	s.set_corner_radius_all(12)
	s.content_margin_left = 20
	s.content_margin_right = 20
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	s.anti_aliasing = true
	return s
