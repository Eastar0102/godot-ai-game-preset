@tool
extends RefCounted
## Format-preserving edits of hand-written JSON files (game-agnostic).
## Only the text of the edited value changes; comments-in-strings, spacing, key order and line layout
## everywhere else stay exactly as the person (or Claude) wrote them.
##
##   set_value(file, path, value)          replace the value at path ([] = whole file is not allowed);
##                                         a missing last key is added to its parent object
##   list_move(file, path, from, to)       reorder one element of the array at path
##   list_remove(file, path, index)
##   list_insert(file, path, index, value) value: Variant, or a String starting with "@dup:<i>" to copy element i's text
## All return "" on success or an error message (Korean, shown in the dock). `file` is relative to the project root.

const Store := preload("res://addons/studio/store.gd")


static func set_value(file: String, path: Array, value: Variant) -> String:
	if path.is_empty():
		return "경로가 비어 있어요"
	var r := _load(file)
	if r.has("err"):
		return r["err"]
	var text: String = r["text"]
	var span := locate(text, path)
	if span.x < 0:
		# a key the object doesn't have yet (optional fields): add it at the end of its parent object
		var parent := locate(text, path.slice(0, -1))
		if parent.x < 0 or text[parent.x] != "{" or typeof(path[-1]) != TYPE_STRING:
			return "%s에서 %s 위치를 찾지 못했어요" % [file, str(path)]
		var j := parent.y - 2  # just before the closing brace
		while j > parent.x and text[j] in " \t\r\n":
			j -= 1
		var entry := JSON.stringify(str(path[-1])) + ": " + compact(value)
		var ins := (" " + entry + " ") if j == parent.x else (", " + entry)
		var new_text := text.substr(0, j + 1) + ins + text.substr(j + 1)
		return _save(file, new_text, path, value)
	var old_text := text.substr(span.x, span.y - span.x)
	var new_val := encode(value, old_text, _line_indent(text, span.x))
	return _save(file, text.substr(0, span.x) + new_val + text.substr(span.y), path, value)


static func list_move(file: String, path: Array, from: int, to: int) -> String:
	return _list_edit(file, path, func(elems: Array) -> Variant:
		if from < 0 or from >= elems.size() or to < 0 or to >= elems.size():
			return "범위를 벗어났어요"
		var e: String = elems[from]
		elems.remove_at(from)
		elems.insert(to, e)
		return elems)


static func list_remove(file: String, path: Array, index: int) -> String:
	return _list_edit(file, path, func(elems: Array) -> Variant:
		if index < 0 or index >= elems.size():
			return "범위를 벗어났어요"
		elems.remove_at(index)
		return elems)


static func list_insert(file: String, path: Array, index: int, value: Variant) -> String:
	return _list_edit(file, path, func(elems: Array) -> Variant:
		var t: String
		if value is String and str(value).begins_with("@dup:"):
			var src := int(str(value).substr(5))
			if src < 0 or src >= elems.size():
				return "복사할 항목이 없어요"
			t = elems[src]
		else:
			t = encode(value, "", "")
		elems.insert(clampi(index, 0, elems.size()), t)
		return elems)


# ------------------------------------------------------------------ internals

static func _load(file: String) -> Dictionary:
	var full := Store.root() + "/" + file
	if not FileAccess.file_exists(full):
		return {"err": "%s 파일이 없어요" % file}
	var text := FileAccess.get_file_as_string(full)
	if JSON.parse_string(text) == null:
		return {"err": "%s: JSON을 읽을 수 없어요" % file}
	return {"text": text}


static func _save(file: String, new_text: String, path: Array, expect: Variant, check := true) -> String:
	var parsed: Variant = JSON.parse_string(new_text)
	if parsed == null:
		return "수정 결과가 올바른 JSON이 아니에요 (저장 안 함)"
	if check and not _same(get_at(parsed, path), expect):
		return "수정 위치 확인 실패 (저장 안 함)"
	var f := FileAccess.open(Store.root() + "/" + file, FileAccess.WRITE)
	if f == null:
		return "%s 파일을 쓸 수 없어요" % file
	f.store_string(new_text)
	f.close()
	return ""


static func _same(a: Variant, b: Variant) -> bool:
	if (typeof(a) == TYPE_INT or typeof(a) == TYPE_FLOAT) and (typeof(b) == TYPE_INT or typeof(b) == TYPE_FLOAT):
		return is_equal_approx(float(a), float(b))
	return JSON.stringify(a) == JSON.stringify(b)


static func get_at(data: Variant, path: Array) -> Variant:
	var node: Variant = data
	for k in path:
		if node is Dictionary and node.has(k):
			node = node[k]
		elif node is Array and (typeof(k) == TYPE_INT or typeof(k) == TYPE_FLOAT) and int(k) >= 0 and int(k) < node.size():
			node = node[int(k)]
		else:
			return null
	return node


static func _list_edit(file: String, path: Array, fn: Callable) -> String:
	var r := _load(file)
	if r.has("err"):
		return r["err"]
	var text: String = r["text"]
	var span := locate(text, path)
	if span.x < 0 or text[span.x] != "[":
		return "%s에서 %s 목록을 찾지 못했어요" % [file, str(path)]
	var parts := _elements(text, span)
	var elems: Array = []
	for e in parts["elems"]:
		elems.append(text.substr(e.x, e.y - e.x))
	var out: Variant = fn.call(elems.duplicate())
	if out is String:
		return out
	var new_elems: Array = out
	var seps: Array = parts["seps"]
	var sep: String = seps[0] if not seps.is_empty() else (", " if not parts["multiline"] else ",\n" + parts["indent"])
	var body := ""
	if new_elems.is_empty():
		body = ""
	else:
		body = parts["head"] if not elems.is_empty() else ("\n" + parts["indent"] if parts["multiline"] else "")
		for i in new_elems.size():
			if i > 0:
				body += seps[i - 1] if i - 1 < seps.size() else sep
			body += new_elems[i]
		body += parts["tail"] if not elems.is_empty() else ""
	var new_text := text.substr(0, span.x + 1) + body + text.substr(span.y - 1)
	return _save(file, new_text, path, null, false)


## Element spans inside the array at span: {elems: [Vector2i], seps: [String], head, tail, multiline, indent}.
static func _elements(text: String, span: Vector2i) -> Dictionary:
	var elems: Array = []
	var seps: Array = []
	var i := _ws(text, span.x + 1)
	var head := text.substr(span.x + 1, i - span.x - 1)
	var tail := ""
	while i < span.y - 1 and text[i] != "]":
		var e := _skip(text, i)
		elems.append(Vector2i(i, e))
		var j := _ws(text, e)
		if text[j] == ",":
			var k := _ws(text, j + 1)
			seps.append(text.substr(e, k - e))
			i = k
		else:
			tail = text.substr(e, j - e)
			i = j
	var inner := text.substr(span.x, span.y - span.x)
	var indent := ""
	if not elems.is_empty():
		indent = _line_indent(text, elems[0].x)
	return {"elems": elems, "seps": seps, "head": head, "tail": tail, "multiline": inner.contains("\n"), "indent": indent}


## [start, end) of the value at path, or (-1, -1).
static func locate(text: String, path: Array) -> Vector2i:
	var i := _ws(text, 0)
	for key in path:
		if i >= text.length():
			return Vector2i(-1, -1)
		var c := text[i]
		if c == "{":
			i = _ws(text, i + 1)
			var found := false
			while i < text.length() and text[i] != "}":
				var ke := _skip(text, i)
				var k: Variant = JSON.parse_string(text.substr(i, ke - i))
				i = _ws(text, ke)
				if i >= text.length() or text[i] != ":":
					return Vector2i(-1, -1)
				i = _ws(text, i + 1)
				if typeof(key) == TYPE_STRING and k == key:
					found = true
					break
				i = _ws(text, _skip(text, i))
				if i < text.length() and text[i] == ",":
					i = _ws(text, i + 1)
			if not found:
				return Vector2i(-1, -1)
		elif c == "[":
			if typeof(key) != TYPE_INT and typeof(key) != TYPE_FLOAT:
				return Vector2i(-1, -1)
			i = _ws(text, i + 1)
			var n := 0
			while i < text.length() and text[i] != "]" and n < int(key):
				i = _ws(text, _skip(text, i))
				if i < text.length() and text[i] == ",":
					i = _ws(text, i + 1)
				n += 1
			if i >= text.length() or text[i] == "]":
				return Vector2i(-1, -1)
		else:
			return Vector2i(-1, -1)
	return Vector2i(i, _skip(text, i))


static func _ws(text: String, i: int) -> int:
	while i < text.length() and text[i] in " \t\r\n":
		i += 1
	return i


## End (exclusive) of the JSON value starting at i.
static func _skip(text: String, i: int) -> int:
	var c := text[i]
	if c == "\"":
		i += 1
		while i < text.length():
			if text[i] == "\\":
				i += 2
				continue
			if text[i] == "\"":
				return i + 1
			i += 1
		return i
	if c == "{" or c == "[":
		var depth := 0
		while i < text.length():
			var ch := text[i]
			if ch == "\"":
				i = _skip(text, i)
				continue
			if ch == "{" or ch == "[":
				depth += 1
			elif ch == "}" or ch == "]":
				depth -= 1
				if depth == 0:
					return i + 1
			i += 1
		return i
	while i < text.length() and not (text[i] in ",}] \t\r\n"):
		i += 1
	return i


static func _line_indent(text: String, pos: int) -> String:
	var ls := text.rfind("\n", pos - 1) + 1
	var e := ls
	while e < pos and text[e] in " \t":
		e += 1
	return text.substr(ls, e - ls)


## JSON text for value, laid out like old_text (the value it replaces): multi-line arrays keep one element per
## line at the old indentation, everything else is written compactly in the hand style `{ "k": v }`.
static func encode(value: Variant, old_text: String, line_indent: String) -> String:
	if value is Array and old_text.contains("\n") and old_text.begins_with("["):
		var j := _ws(old_text, 1)
		var el_indent := _line_indent(old_text, j) if j < old_text.length() and old_text[j] != "]" else line_indent + "  "
		var close_indent := _line_indent(old_text, old_text.length() - 1)
		if value.is_empty():
			return "[]"
		var items := PackedStringArray()
		for v in value:
			items.append(el_indent + compact(v))
		return "[\n" + ",\n".join(items) + "\n" + close_indent + "]"
	return compact(value)


static func compact(v: Variant) -> String:
	match typeof(v):
		TYPE_DICTIONARY:
			if v.is_empty():
				return "{}"
			var parts := PackedStringArray()
			for k in v:
				parts.append(JSON.stringify(str(k)) + ": " + compact(v[k]))
			return "{ " + ", ".join(parts) + " }"
		TYPE_ARRAY:
			var parts := PackedStringArray()
			for x in v:
				parts.append(compact(x))
			return "[" + ", ".join(parts) + "]"
		TYPE_FLOAT:
			if is_finite(v) and v == floorf(v) and absf(v) < 1e15:
				return str(int(v))
			return JSON.stringify(v)
		_:
			return JSON.stringify(v)
