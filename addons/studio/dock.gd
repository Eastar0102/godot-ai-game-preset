@tool
extends VBoxContainer
## Studio dock: game-flow scene tree (status dots, AI-request / todo badges) + inspector for the selected scene.
## Double-click a scene: the running game jumps there (or starts there).

const Store := preload("res://addons/studio/store.gd")
const Fields := preload("res://addons/studio/fields.gd")
const ICON := {"project": "◆", "group": "▤", "chapter": "📖", "story": "💬", "level": "🧩", "screen": "🖥", "music": "🎵",
	"data": "🎛", "sfx": "🔊", "sprites": "🖼", "portrait": "🧑", "background": "🖼"}

var plugin: EditorPlugin
var selected := ""

var _search: LineEdit
var _filter: OptionButton
var _follow: CheckBox
var _tree: Tree
var _insp: VBoxContainer
var _scroll: ScrollContainer
var _items := {}
var _tree_key := ""
var _player: AudioStreamPlayer
var _inputs := {}  # "node:name" -> value
var _fields := Fields.new()
var _rebuild_later := false


func _ready() -> void:
	custom_minimum_size = Vector2(280, 0)
	var top := HBoxContainer.new()
	add_child(top)
	_search = LineEdit.new()
	_search.placeholder_text = "장면 검색"
	_search.size_flags_horizontal = SIZE_EXPAND_FILL
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(_t): _build_tree())
	top.add_child(_search)
	_filter = OptionButton.new()
	for pair in [["", "모든 상태"], ["todo", "할 일"], ["wip", "작업 중"], ["review", "확인 필요"], ["done", "완료"], ["requests", "AI 요청"]]:
		_filter.add_item(pair[1])
		_filter.set_item_metadata(_filter.item_count - 1, pair[0])
	_filter.item_selected.connect(func(_i): _build_tree())
	top.add_child(_filter)
	var re := Button.new()
	re.text = "⟳"
	re.tooltip_text = "다시 읽기"
	re.pressed.connect(func(): refresh(true))
	top.add_child(re)

	var row2 := HBoxContainer.new()
	add_child(row2)
	_follow = CheckBox.new()
	_follow.text = "실행 중인 게임 따라가기"
	_follow.tooltip_text = "게임이 보여주는 장면을 트리에서 자동으로 선택"
	row2.add_child(_follow)

	var split := VSplitContainer.new()
	split.size_flags_vertical = SIZE_EXPAND_FILL
	add_child(split)
	_tree = Tree.new()
	_tree.columns = 2
	_tree.hide_root = true
	_tree.custom_minimum_size = Vector2(0, 220)
	_tree.set_column_expand(1, false)
	_tree.set_column_custom_minimum_width(1, 70)
	_tree.item_selected.connect(_on_tree_selected)
	_tree.item_activated.connect(_on_tree_activated)
	split.add_child(_tree)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.custom_minimum_size = Vector2(0, 260)
	split.add_child(_scroll)
	_insp = VBoxContainer.new()
	_insp.size_flags_horizontal = SIZE_EXPAND_FILL
	_scroll.add_child(_insp)

	_player = AudioStreamPlayer.new()
	add_child(_player)
	selected = "project"
	_fields.on_structure = func() -> void: refresh(true)
	refresh(true)


func _process(_d: float) -> void:
	if _rebuild_later and not _editing():
		_rebuild_later = false
		_build_inspector()


# ------------------------------------------------------------------ tree

func refresh(full := false) -> void:
	if plugin == null or not is_inside_tree():
		return
	_items = Store.all_items()
	_build_tree()
	if full:
		if _editing():
			_rebuild_later = true  # don't yank the control the person is using; rebuild once they let go
		else:
			_build_inspector()


func _match(n: Dictionary, q: String, f: String) -> bool:
	var it: Dictionary = _items.get(n["id"], {})
	var ok_q: bool = q == "" or str(n["label"]).to_lower().contains(q) or str(n["id"]).contains(q)
	var ok_f: bool = f == "" or (_open_count(it) > 0 if f == "requests" else it.get("status", "none") == f)
	return ok_q and ok_f


func _visible(n: Dictionary, q: String, f: String) -> bool:
	if _match(n, q, f):
		return true
	for c in n.get("children", []):
		if _visible(c, q, f):
			return true
	return false


func _open_count(it: Dictionary) -> int:
	var k := 0
	for r in it.get("requests", []):
		if r.get("status") == "open":
			k += 1
	return k


func _build_tree() -> void:
	var a: Object = plugin.adapter()
	if a == null:
		return
	var nodes: Array = a.tree()
	var q := _search.text.strip_edges().to_lower()
	var f := str(_filter.get_item_metadata(_filter.selected))
	var key := JSON.stringify([nodes, _items, q, f])
	if key == _tree_key:
		return
	_tree_key = key
	var collapsed := {}
	var it := _tree.get_root()
	if it:
		_collect_collapsed(it, collapsed)
	_tree.clear()
	var root := _tree.create_item()
	_add_items(root, nodes, q, f, collapsed)


func _collect_collapsed(item: TreeItem, out: Dictionary) -> void:
	var c := item.get_first_child()
	while c:
		out[c.get_metadata(0)] = c.collapsed
		_collect_collapsed(c, out)
		c = c.get_next()


func _add_items(parent: TreeItem, nodes: Array, q: String, f: String, collapsed: Dictionary) -> void:
	for n in nodes:
		if (q != "" or f != "") and not _visible(n, q, f):
			continue
		var item := _tree.create_item(parent)
		var id := str(n["id"])
		item.set_metadata(0, id)
		item.set_text(0, "%s %s" % [ICON.get(n["kind"], "•"), n["label"]])
		item.set_tooltip_text(0, id)
		var info: Dictionary = _items.get(id, {})
		var st := str(info.get("status", "none"))
		var badge := ""
		var open := _open_count(info)
		if open > 0:
			badge += "AI%d " % open
		var todo := 0
		for t in info.get("todos", []):
			if not t.get("done"):
				todo += 1
		if todo > 0:
			badge += "☐%d " % todo
		if st != "none":
			badge += "●"
		item.set_text(1, badge)
		item.set_text_alignment(1, HORIZONTAL_ALIGNMENT_RIGHT)
		item.set_custom_color(1, Store.STATUS_COLOR[st] if st != "none" else Color("f0b53c"))
		if st != "none":
			item.set_tooltip_text(1, Store.STATUS_LABEL[st])
		if n.has("children"):
			item.collapsed = bool(collapsed.get(id, id == "assets"))
			_add_items(item, n["children"], q, f, collapsed)
		if id == selected:
			item.select(0)


func _on_tree_selected() -> void:
	var it := _tree.get_selected()
	if it == null:
		return
	var id := str(it.get_metadata(0))
	if id != selected:
		selected = id
		_build_inspector()


func _on_tree_activated() -> void:
	var it := _tree.get_selected()
	if it == null:
		return
	if it.get_first_child():
		it.collapsed = not it.collapsed
	else:
		plugin.open_node(str(it.get_metadata(0)))


func select(id: String) -> void:
	selected = id
	var it := _find_item(_tree.get_root(), id)
	if it:
		var p := it.get_parent()
		while p:
			p.collapsed = false
			p = p.get_parent()
		it.select(0)
		_tree.scroll_to_item(it)
	_build_inspector()


func _find_item(item: TreeItem, id: String) -> TreeItem:
	if item == null:
		return null
	if str(item.get_metadata(0)) == id:
		return item
	var c := item.get_first_child()
	while c:
		var f := _find_item(c, id)
		if f:
			return f
		c = c.get_next()
	return null


func on_live_node(id: String) -> void:
	if _follow.button_pressed and id != "" and id != selected and not _editing():
		select(id)


# ------------------------------------------------------------------ inspector

func _editing() -> bool:
	var f := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if _fields.busy():
		return true
	return f != null and _insp.is_ancestor_of(f) and (f is TextEdit or f is LineEdit or f is SpinBox)


func _build_inspector() -> void:
	var a: Object = plugin.adapter()
	if a == null:
		return
	var scroll := _scroll.scroll_vertical
	for c in _insp.get_children():
		c.queue_free()
	var d: Dictionary = a.detail(selected)
	var item := Store.get_item(selected)
	if d.is_empty():
		_insp.add_child(_label("장면을 고르세요", true))
		return

	var title := _label(str(d.get("title", selected)))
	title.add_theme_font_size_override("font_size", 17)
	_insp.add_child(title)
	_insp.add_child(_label("%s · %s" % [d.get("subtitle", ""), selected], true))

	var acts := HFlowContainer.new()
	for act in d.get("actions", []):
		var b := Button.new()
		b.text = act["label"]
		if act.get("primary"):
			b.add_theme_color_override("font_color", Color("5aa9ff"))
		var aid: String = act["id"]
		b.pressed.connect(func(): plugin.run_action(selected, aid, _params(d)))
		acts.add_child(b)
	_insp.add_child(acts)

	if d.get("shot"):
		_section("스크린샷")
		var p := Store.shot_path(selected)
		if FileAccess.file_exists(p):
			var img := Image.load_from_file(p)
			var tex := TextureRect.new()
			tex.texture = ImageTexture.create_from_image(img)
			tex.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
			tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tex.custom_minimum_size = Vector2(0, 140)
			_insp.add_child(tex)
			_insp.add_child(_label(Time.get_datetime_string_from_unix_time(FileAccess.get_modified_time(p) + _tz(), true), true))
		else:
			_insp.add_child(_label("아직 없음 — 📷 스크린샷", true))

	# extra images the adapter points at (comparison sheets, previews); read from disk, no import needed
	for im in d.get("images", []):
		_section(str(im.get("label", "이미지")))
		var ip := Store.root() + "/" + str(im["file"])
		if not FileAccess.file_exists(ip):
			_insp.add_child(_label("아직 없음 — " + str(im.get("missing", "")), true))
			continue
		var tr := TextureRect.new()
		tr.texture = ImageTexture.create_from_image(Image.load_from_file(ip))
		tr.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.custom_minimum_size = Vector2(0, float(im.get("height", 120)))
		tr.tooltip_text = str(im["file"])
		_insp.add_child(tr)

	_section("작업 상태")
	var sb := HFlowContainer.new()
	for st in Store.STATUSES:
		var b := Button.new()
		b.text = Store.STATUS_LABEL[st]
		b.toggle_mode = true
		b.button_pressed = item["status"] == st
		if st != "none":
			b.add_theme_color_override("font_color", Store.STATUS_COLOR[st])
		b.pressed.connect(func(): _patch(func(it):
			if it["status"] != st:
				it["log"].append({"at": Store.now(), "who": "user", "text": "상태: %s → %s" % [it["status"], st]})
			it["status"] = st))
		sb.add_child(b)
	_insp.add_child(sb)

	if not d.get("props", []).is_empty() or str(d.get("code", "")) != "":
		_section("속성")
		var g := GridContainer.new()
		g.columns = 2
		for pr in d.get("props", []):
			var k := _label(str(pr[0]), true)
			k.custom_minimum_size = Vector2(90, 0)
			g.add_child(k)
			var v := _label(str(pr[1]))
			v.size_flags_horizontal = SIZE_EXPAND_FILL
			g.add_child(v)
		_insp.add_child(g)
		if str(d.get("code", "")) != "":
			var code := _label(str(d["code"]))
			code.add_theme_font_override("font", get_theme_font("source", "EditorFonts"))
			code.autowrap_mode = TextServer.AUTOWRAP_OFF
			_insp.add_child(code)
		if d.has("help"):
			_insp.add_child(_label(str(d["help"]), true))

	if not d.get("inputs", []).is_empty():
		_section("실행 설정")
		var row := HFlowContainer.new()
		for inp in d["inputs"]:
			var k := selected + ":" + str(inp["name"])
			if not _inputs.has(k):
				_inputs[k] = str(inp["value"])
			row.add_child(_label(str(inp["label"]), true))
			var le := LineEdit.new()
			le.text = _inputs[k]
			le.custom_minimum_size = Vector2(80, 0)
			le.text_changed.connect(func(t): _inputs[k] = t)
			row.add_child(le)
		_insp.add_child(row)

	var audio: Array = d.get("audio", [])
	if not audio.is_empty():
		_section("소리")
		for au in audio:
			_insp.add_child(_label(str(au["label"]), true))
			if str(au["file"]) == "":
				continue
			var row := HBoxContainer.new()
			var file := "res://" + str(au["file"])
			for spec in ([["▶ 재생", 0.0], ["⟲ 이음매", -4.0], ["■ 정지", -1.0]] if au.get("loop") else [["▶ 재생", 0.0], ["■ 정지", -1.0]]):
				var b := Button.new()
				b.text = spec[0]
				var at: float = spec[1]
				b.pressed.connect(func(): _play(file, at))
				row.add_child(b)
			_insp.add_child(row)

	# editable fields (generic types; legacy "texts" = text fields)
	var fields: Array = d.get("fields", []).duplicate()
	for t in d.get("texts", []):
		var tf: Dictionary = t.duplicate()
		tf["type"] = "text"
		tf["section"] = "텍스트"
		fields.append(tf)
	if not fields.is_empty():
		_fields.node_id = selected
		_fields.plugin = plugin
		_fields.build(_insp, fields, func(title: String) -> void: _section(title + "  (저장하면 실행 중인 게임에 바로 반영)"))

	_section("AI 요청  (Claude에게 \"스튜디오 요청 처리해줘\")")
	var reqs: Array = item["requests"].duplicate()
	reqs.reverse()
	for r in reqs:
		var box := PanelContainer.new()
		var v := VBoxContainer.new()
		box.add_child(v)
		var meta := HBoxContainer.new()
		var ml := _label("#%d · %s · %s" % [r["id"], str(r.get("at", "")).substr(5, 11), "대기 중" if r["status"] == "open" else "완료"], true)
		ml.size_flags_horizontal = SIZE_EXPAND_FILL
		if r["status"] == "open":
			ml.add_theme_color_override("font_color", Color("f0b53c"))
		meta.add_child(ml)
		var tb := Button.new()
		tb.text = "완료 처리" if r["status"] == "open" else "다시 열기"
		var rid: int = int(r["id"])
		tb.pressed.connect(func(): _patch(func(it):
			for x in it["requests"]:
				if int(x["id"]) == rid:
					x["status"] = "done" if x["status"] == "open" else "open"))
		meta.add_child(tb)
		v.add_child(meta)
		v.add_child(_label(str(r["text"])))
		if str(r.get("reply", "")) != "":
			var rep := _label("AI: " + str(r["reply"]))
			rep.add_theme_color_override("font_color", Color("5aa9ff"))
			v.add_child(rep)
		_insp.add_child(box)
	var req_te := TextEdit.new()
	req_te.placeholder_text = "이 장면에 대해 AI에게 부탁할 일 (예: 이 레벨이 너무 쉬워)"
	req_te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	req_te.custom_minimum_size = Vector2(0, 54)
	_insp.add_child(req_te)
	var send := Button.new()
	send.text = "요청 남기기"
	send.pressed.connect(func():
		var text := req_te.text.strip_edges()
		if text == "":
			return
		_patch(func(it):
			var rid := 1
			for x in it["requests"]:
				rid = maxi(rid, int(x["id"]) + 1)
			it["requests"].append({"id": rid, "text": text, "status": "open", "at": Store.now(), "reply": ""})
			it["log"].append({"at": Store.now(), "who": "user", "text": "AI 요청 #%d: %s" % [rid, text]})))
	_insp.add_child(send)

	_section("할 일")
	var todos: Array = item["todos"]
	for i in todos.size():
		var row := HBoxContainer.new()
		var cb := CheckBox.new()
		cb.text = str(todos[i]["text"])
		cb.button_pressed = bool(todos[i]["done"])
		cb.size_flags_horizontal = SIZE_EXPAND_FILL
		var idx := i
		cb.toggled.connect(func(on): _patch(func(it): it["todos"][idx]["done"] = on))
		row.add_child(cb)
		var x := Button.new()
		x.text = "✕"
		x.flat = true
		x.pressed.connect(func(): _patch(func(it): it["todos"].remove_at(idx)))
		row.add_child(x)
		_insp.add_child(row)
	var add := LineEdit.new()
	add.placeholder_text = "할 일 추가 (Enter)"
	add.text_submitted.connect(func(t):
		if t.strip_edges() != "":
			_patch(func(it): it["todos"].append({"text": t.strip_edges(), "done": false})))
	_insp.add_child(add)

	_section("메모")
	var notes := TextEdit.new()
	notes.text = str(item["notes"])
	notes.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	notes.custom_minimum_size = Vector2(0, 80)
	notes.focus_exited.connect(func():
		if notes.text != str(Store.get_item(selected)["notes"]):
			Store.update(selected, func(it): it["notes"] = notes.text))
	_insp.add_child(notes)

	_section("기록")
	var who := {"ai": "AI", "user": "나", "studio": "Studio"}
	var logs: Array = item["log"].slice(-30)
	logs.reverse()
	for l in logs:
		var ll := _label("%s  %s  %s" % [str(l.get("at", "")).substr(5, 11), who.get(l.get("who"), l.get("who")), l.get("text", "")], true)
		if l.get("who") == "ai":
			ll.add_theme_color_override("font_color", Color("5aa9ff"))
		_insp.add_child(ll)
	await get_tree().process_frame
	_scroll.scroll_vertical = scroll


func _params(d: Dictionary) -> Dictionary:
	var p := {}
	for inp in d.get("inputs", []):
		p[inp["name"]] = _inputs.get(selected + ":" + str(inp["name"]), inp["value"])
	return p


func _patch(fn: Callable) -> void:
	Store.update(selected, fn)
	refresh(true)


var _audio_cache := {}


## Imported resources load normally; files Godot doesn't import (e.g. folders with .gdignore) load straight from disk.
func _load_audio(file: String) -> AudioStream:
	if ResourceLoader.exists(file):
		return load(file)
	var p := ProjectSettings.globalize_path(file)
	var key := p + str(FileAccess.get_modified_time(p))
	if _audio_cache.has(key):
		return _audio_cache[key]
	var s: AudioStream = null
	match p.get_extension().to_lower():
		"ogg":
			s = AudioStreamOggVorbis.load_from_file(p)
		"wav":
			s = AudioStreamWAV.load_from_file(p)
		"mp3":
			s = AudioStreamMP3.load_from_file(p)
	_audio_cache[key] = s
	return s


func _play(file: String, at: float) -> void:
	if at < -0.5:
		_player.stop()
		return
	var s: AudioStream = _load_audio(file)
	if s == null:
		push_warning("Studio: can't play " + file)
		return
	if _player.stream != s:
		_player.stream = s
	var start := 0.0 if at == 0.0 else maxf(0.0, s.get_length() + at)
	_player.play(start)


func _section(text: String) -> void:
	var sep := HSeparator.new()
	_insp.add_child(sep)
	var l := _label(text)
	l.add_theme_color_override("font_color", Color("8b93a3"))
	_insp.add_child(l)


func _label(text: String, muted := false) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = SIZE_EXPAND_FILL
	if muted:
		l.add_theme_color_override("font_color", Color("8b93a3"))
	return l


func _tz() -> int:
	return int(Time.get_time_zone_from_system().get("bias", 0)) * 60
