extends Node
## Loads data/*.json, hands out dictionaries, and hot-reloads files that change on disk
## (debug builds only). Emits `changed(name)` after a reload or a runtime override.

signal changed(name: String)

const DATA_DIR := "res://data/"
const POLL_SECONDS := 0.5

var _cache := {}
var _mtimes := {}
var _poll := 0.0


func get_data(name: String) -> Dictionary:
	if not _cache.has(name):
		_load(name)
	return _cache.get(name, {})


func get_value(name: String, key: String, default: Variant = null) -> Variant:
	return get_data(name).get(key, default)


## Runtime override (e.g. from a debug slider). Not written to disk until save().
func set_value(name: String, key: String, value: Variant) -> void:
	get_data(name)[key] = value
	changed.emit(name)


## Writes the current values back to data/<name>.json. Works when running from the editor/project folder.
func save(name: String) -> Error:
	var path := _path(name)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("DataStore: cannot write %s (%s)" % [path, error_string(FileAccess.get_open_error())])
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(_tidy(get_data(name)), "  ") + "\n")
	f.close()
	_mtimes[name] = FileAccess.get_modified_time(path)
	print("DataStore: saved ", path)
	return OK


func _process(delta: float) -> void:
	if not OS.is_debug_build():
		return
	_poll += delta
	if _poll < POLL_SECONDS:
		return
	_poll = 0.0
	for name in _cache.keys():
		var m := FileAccess.get_modified_time(_path(name))
		if m != _mtimes.get(name, 0):
			if _load(name):
				print("DataStore: reloaded ", name)
				changed.emit(name)


func _load(name: String) -> bool:
	var path := _path(name)
	_mtimes[name] = FileAccess.get_modified_time(path)
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("DataStore: missing %s" % path)
		if not _cache.has(name):
			_cache[name] = {}
		return false
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		# Keep the last good values so a half-saved file doesn't crash the running game.
		push_error("DataStore: %s is not a valid JSON object" % path)
		if not _cache.has(name):
			_cache[name] = {}
		return false
	_cache[name] = parsed
	return true


func _path(name: String) -> String:
	return DATA_DIR + name + ".json"


## JSON parses every number as float; write whole numbers back as ints so files stay clean.
func _tidy(d: Dictionary) -> Dictionary:
	var out := {}
	for k in d:
		var v: Variant = d[k]
		if typeof(v) == TYPE_FLOAT and is_equal_approx(v, roundf(v)):
			v = int(roundf(v))
		out[k] = v
	return out
