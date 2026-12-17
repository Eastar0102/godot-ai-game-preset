@tool
extends HSplitContainer
## Studio bottom panel: scrub bar + live state of the running game (left), job console (right).
## The scrub bar follows the scene's studio_state().timeline = {kind, label, pos, max, track?, solution?}
## and sends studio_seek({pos}) while dragging.

const ARROW := {"L": "←", "R": "→", "U": "↑", "D": "↓"}

var plugin: EditorPlugin

var _status: Label
var _bar: HBoxContainer
var _tl_label: Label
var _slider: HSlider
var _pos: Label
var _solution: Button
var _track: HFlowContainer
var _state_grid: GridContainer
var _jobs: ItemList
var _log: TextEdit
var _tl := {}
var _dragging := false
var _last_sent := 0
var _track_key := ""
var _selected_job := -1
var _setting := false


func _ready() -> void:
	custom_minimum_size = Vector2(0, 210)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.4
	add_child(left)

	var head := HBoxContainer.new()
	left.add_child(head)
	_status = Label.new()
	_status.size_flags_horizontal = SIZE_EXPAND_FILL
	head.add_child(_status)
	var shot := Button.new()
	shot.text = "📸 이 화면 저장"
	shot.tooltip_text = "실행 중인 게임 화면을, 게임이 보여주는 장면의 스크린샷으로 저장"
	shot.pressed.connect(func():
		var n: String = plugin.save_live_shot()
		_status.text = ("저장: " + n) if n != "" else "게임이 실행 중이 아니에요")
	head.add_child(shot)

	_bar = HBoxContainer.new()
	left.add_child(_bar)
	_tl_label = Label.new()
	_tl_label.custom_minimum_size = Vector2(36, 0)
	_bar.add_child(_tl_label)
	for spec in [["⏮", "first"], ["◀", "prev"]]:
		_bar.add_child(_step_button(spec[0], spec[1]))
	_slider = HSlider.new()
	_slider.size_flags_horizontal = SIZE_EXPAND_FILL
	_slider.size_flags_vertical = SIZE_SHRINK_CENTER
	_slider.step = 1
	_slider.tick_count = 0
	_slider.value_changed.connect(_on_slide)
	_slider.drag_started.connect(func(): _dragging = true)
	_slider.drag_ended.connect(func(_c):
		_dragging = false
		plugin.seek({"pos": int(_slider.value)}))
	_bar.add_child(_slider)
	for spec in [["▶", "next"], ["⏭", "last"]]:
		_bar.add_child(_step_button(spec[0], spec[1]))
	_pos = Label.new()
	_pos.custom_minimum_size = Vector2(56, 0)
	_pos.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_bar.add_child(_pos)
	_solution = Button.new()
	_solution.text = "🧩 해답 불러오기"
	_solution.tooltip_text = "솔버의 최단 해답을 진행 바에 올려요"
	_solution.pressed.connect(func(): plugin.seek({"pos": 0, "track": "solution"}))
	_bar.add_child(_solution)

	_track = HFlowContainer.new()
	left.add_child(_track)

	var sc := ScrollContainer.new()
	sc.size_flags_vertical = SIZE_EXPAND_FILL
	left.add_child(sc)
	_state_grid = GridContainer.new()
	_state_grid.columns = 4
	_state_grid.size_flags_horizontal = SIZE_EXPAND_FILL
	sc.add_child(_state_grid)

	var right := VSplitContainer.new()
	right.size_flags_horizontal = SIZE_EXPAND_FILL
	add_child(right)
	_jobs = ItemList.new()
	_jobs.custom_minimum_size = Vector2(0, 70)
	_jobs.item_selected.connect(func(i):
		_selected_job = int(_jobs.get_item_metadata(i))
		render_jobs())
	right.add_child(_jobs)
	_log = TextEdit.new()
	_log.editable = false
	_log.size_flags_vertical = SIZE_EXPAND_FILL
	_log.add_theme_font_override("font", get_theme_font("source", "EditorFonts"))
	right.add_child(_log)
	render_state({})
	render_jobs()


func _step_button(text: String, which: String) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(func():
		if _tl.is_empty():
			return
		var pos := int(_tl["pos"])
		var to: int = {"first": 0, "prev": pos - 1, "next": pos + 1, "last": int(_tl["max"])}[which]
		plugin.seek({"pos": clampi(to, 0, int(_tl["max"]))}))
	return b


func _on_slide(v: float) -> void:
	if _setting:
		return
	_pos.text = "%d / %d" % [int(v), int(_tl.get("max", 0))]
	if Time.get_ticks_msec() - _last_sent > 60:  # throttle while dragging
		_last_sent = Time.get_ticks_msec()
		plugin.seek({"pos": int(v)})


func render_state(st: Dictionary) -> void:
	if _status == null:
		return
	var live: bool = not st.is_empty()
	_status.text = ("● 게임 실행 중 · 장면: %s" % (plugin.live_node if plugin.live_node != "" else "?")) if live \
		else "게임이 실행 중이 아니에요 — 트리에서 장면을 더블클릭하면 거기서 시작해요"
	_status.add_theme_color_override("font_color", Color("4cc38a") if live else Color("8b93a3"))
	_tl = st.get("timeline", {})
	_bar.visible = not _tl.is_empty()
	if not _tl.is_empty():
		_tl_label.text = str(_tl.get("label", "진행"))
		_setting = true
		_slider.max_value = int(_tl["max"])
		_slider.editable = int(_tl["max"]) > 0
		if not _dragging:
			_slider.value = int(_tl["pos"])
		_setting = false
		if not _dragging:
			_pos.text = "%d / %d" % [int(_tl["pos"]), int(_tl["max"])]
		_solution.visible = _tl.get("kind") == "moves"
	_render_track()
	for c in _state_grid.get_children():
		c.queue_free()
	for k in st:
		if k == "timeline":
			continue
		var kl := Label.new()
		kl.text = str(k)
		kl.add_theme_color_override("font_color", Color("8b93a3"))
		_state_grid.add_child(kl)
		var vl := Label.new()
		vl.text = JSON.stringify(st[k]) if typeof(st[k]) in [TYPE_ARRAY, TYPE_DICTIONARY] else str(st[k])
		_state_grid.add_child(vl)


func _render_track() -> void:
	var key := JSON.stringify(_tl) if _tl.get("kind") == "moves" else ""
	if key == _track_key:
		return
	_track_key = key
	for c in _track.get_children():
		c.queue_free()
	if _tl.get("kind") != "moves":
		return
	var track := str(_tl.get("track", ""))
	var tag := Label.new()
	tag.text = "해답" if _tl.get("solution") else ("플레이 기록" if track != "" else "아직 이동 없음")
	tag.add_theme_color_override("font_color", Color("4cc38a"))
	_track.add_child(tag)
	var pos := int(_tl["pos"])
	for i in track.length():
		var b := Button.new()
		b.text = ARROW.get(track[i], track[i])
		b.flat = i >= pos
		b.tooltip_text = "%d수째로" % (i + 1)
		if i == pos - 1:
			b.add_theme_color_override("font_color", Color("5aa9ff"))
		var to := i + 1
		b.pressed.connect(func(): plugin.seek({"pos": to}))
		_track.add_child(b)


func render_jobs() -> void:
	if _jobs == null or plugin == null:
		return
	var list: Array = plugin.jobs.jobs
	_jobs.clear()
	var mark := {"queued": "…", "running": "⟳", "ok": "✔", "fail": "✖"}
	if _selected_job < 0 and not list.is_empty():
		_selected_job = list[-1]["id"]
	for k in range(list.size() - 1, -1, -1):
		var j: Dictionary = list[k]
		var i := _jobs.add_item("%s %s · %s  %s" % [mark[j["status"]], j["label"], j["node"], j["ended"] if j["ended"] != "" else j["started"]])
		_jobs.set_item_metadata(i, j["id"])
		if j["status"] == "fail":
			_jobs.set_item_custom_fg_color(i, Color("ef5d5d"))
		if j["id"] == _selected_job:
			_jobs.select(i)
	for j in list:
		if j["id"] == _selected_job:
			var at_end := _log.scroll_vertical >= _log.get_v_scroll_bar().max_value - _log.size.y - 30
			_log.text = "\n".join(j["log"])
			if at_end:
				_log.scroll_vertical = int(_log.get_v_scroll_bar().max_value)
