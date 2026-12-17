extends Node
## Generic automated play-test harness (reusable across games).
## Drives the REAL game through input actions (same path as a keyboard/gamepad), records checks,
## engine errors and frame times, writes a JSON report and quits with exit code 0 (pass) / 1 (fail).
##
## A game subclasses this and implements `_run()` (an async function using tap/wait_until/check).
## Started by DevTools with `--autoplay=<report.json>`; see tools/playtest.ps1.

var report_path := ""
var checks: Array = []  # {name, ok, detail}
var errors: Array = []  # engine errors/warnings captured while running
var _frame_ms: Array = []  # real time per frame
var _last_us := 0
var _logger: RefCounted


class ErrorCatcher extends Logger:
	var sink: Array
	var mutex := Mutex.new()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		mutex.lock()
		var kind := "warning" if error_type == ERROR_TYPE_WARNING else "error"
		sink.append({"kind": kind, "msg": rationale if rationale != "" else code, "where": "%s:%d %s" % [file, line, function]})
		mutex.unlock()

	func _log_message(_message: String, _error: bool) -> void:
		pass


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_logger = ErrorCatcher.new()
	_logger.sink = errors
	OS.add_logger(_logger)
	_last_us = Time.get_ticks_usec()
	_start.call_deferred()


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	_frame_ms.append((now - _last_us) / 1000.0)
	_last_us = now


func _start() -> void:
	await frames(10)  # let the scene settle
	var t0 := Time.get_ticks_msec()
	await _run()
	_finish(Time.get_ticks_msec() - t0)


## Override in the game-specific subclass.
func _run() -> void:
	pass


# ---------------------------------------------------------------- helpers for _run()

func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## Press and release an input action, like a player tapping a key / button.
func tap(action: String, hold_frames := 2) -> void:
	if not InputMap.has_action(action):
		check("action exists: " + action, false)
		return
	_send(action, true)
	await frames(hold_frames)
	_send(action, false)
	await frames(1)


## Waits until `cond` returns true (checked every frame). Returns false on timeout.
func wait_until(cond: Callable, max_frames := 300) -> bool:
	for i in max_frames:
		if cond.call():
			return true
		await get_tree().process_frame
	return bool(cond.call())


func check(name: String, ok: bool, detail: Variant = "") -> bool:
	checks.append({"name": name, "ok": ok, "detail": detail})
	print("%s  %s%s" % ["ok  " if ok else "FAIL", name, "" if str(detail) == "" else "  (" + str(detail) + ")"])
	return ok


# ---------------------------------------------------------------- internals

func _send(action: String, pressed: bool) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = pressed
	Input.parse_input_event(ev)


func _finish(ms: int) -> void:
	OS.remove_logger(_logger)
	var real_errors := errors.filter(func(e: Dictionary) -> bool: return e["kind"] == "error")
	var failed := checks.filter(func(c: Dictionary) -> bool: return not c["ok"])
	var sorted := _frame_ms.slice(10)  # skip startup frames
	sorted.sort()
	var perf := {}
	if not sorted.is_empty():
		perf = {
			"frames": sorted.size(),
			"avg_ms": snappedf(sorted.reduce(func(s: float, x: float) -> float: return s + x, 0.0) / sorted.size(), 0.01),
			"p99_ms": snappedf(sorted[int(sorted.size() * 0.99)], 0.01),
			"max_ms": snappedf(sorted[-1], 0.01),
		}
	var passed := failed.is_empty() and real_errors.is_empty()
	var out := {"passed": passed, "seconds": ms / 1000.0, "checks": checks, "errors": errors, "perf": perf,
		"renderer": DisplayServer.get_name()}
	if report_path != "":
		DirAccess.make_dir_recursive_absolute(report_path.get_base_dir())
		var f := FileAccess.open(report_path, FileAccess.WRITE)
		if f:
			f.store_string(JSON.stringify(out, "  "))
	print("AUTOPLAY: %s  checks %d/%d  errors %d  warnings %d  frame avg %s ms p99 %s ms max %s ms  (%.1fs)" % [
		"PASS" if passed else "FAIL", checks.size() - failed.size(), checks.size(), real_errors.size(),
		errors.size() - real_errors.size(), perf.get("avg_ms", "-"), perf.get("p99_ms", "-"), perf.get("max_ms", "-"), ms / 1000.0])
	get_tree().paused = false
	Settings.quit(0 if passed else 1)  # stops audio first, so no "resources still in use" at exit
