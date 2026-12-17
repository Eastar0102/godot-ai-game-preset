@tool
extends Node
## Runs pipeline commands one at a time on a worker thread and streams their output.
## A job: {id, node, label, cmds: [[exe, args...], ...], on_done: Callable(ok, output) -> String}

signal changed

var jobs: Array = []  # newest last; each: {id, node, label, status, log: PackedStringArray, started, ended}
var _queue: Array = []
var _thread: Thread
var _running: Dictionary = {}
var _next_id := 1
var _lock := Mutex.new()
var _pending_lines: Array = []


func add(node_id: String, spec: Dictionary) -> int:
	var job := {"id": _next_id, "node": node_id, "label": str(spec.get("label", "작업")), "status": "queued",
		"log": PackedStringArray(), "started": "", "ended": "", "spec": spec}
	_next_id += 1
	jobs.append(job)
	if jobs.size() > 50:
		jobs = jobs.slice(-50)
	_queue.append(job)
	changed.emit()
	return job["id"]


func busy() -> bool:
	return not _running.is_empty() or not _queue.is_empty()


func _process(_delta: float) -> void:
	_lock.lock()
	var lines := _pending_lines
	_pending_lines = []
	_lock.unlock()
	if not lines.is_empty():
		for l in lines:
			_running["log"].append(l)
		changed.emit()
	if _running.is_empty() and not _queue.is_empty():
		_running = _queue.pop_front()
		_running["status"] = "running"
		_running["started"] = Time.get_time_string_from_system()
		_thread = Thread.new()
		_thread.start(_work.bind(_running["spec"]["cmds"]))
		changed.emit()
	elif not _running.is_empty() and _thread and not _thread.is_alive():
		var ok: bool = _thread.wait_to_finish()
		_thread = null
		var job := _running
		_running = {}
		var on_done: Variant = job["spec"].get("on_done")
		if on_done is Callable and (on_done as Callable).is_valid():
			var msg: Variant = on_done.call(ok, "\n".join(job["log"]))
			if msg:
				job["log"].append(str(msg))
		job["status"] = "ok" if ok else "fail"
		job["ended"] = Time.get_time_string_from_system()
		Store.add_log(job["node"], "%s: %s" % [job["label"], "성공" if ok else "실패"], "studio")
		changed.emit()


const Store := preload("res://addons/studio/store.gd")


func _emit_line(s: String) -> void:
	_lock.lock()
	_pending_lines.append(s)
	_lock.unlock()


static var _ansi: RegEx


func _work(cmds: Array) -> bool:
	if _ansi == null:
		_ansi = RegEx.create_from_string("\\x1b\\[[0-9;?]*[A-Za-z]|\\r")
	for argv in cmds:
		var exe: String = argv[0]
		var args := PackedStringArray(argv.slice(1))
		_emit_line("$ %s %s" % [exe.get_file(), " ".join(args)])
		var p := OS.execute_with_pipe(exe, args)
		if p.is_empty():
			_emit_line("실행할 수 없어요: " + exe)
			return false
		var out: FileAccess = p["stdio"]
		var err: FileAccess = p["stderr"]
		while true:
			var line := out.get_line()
			if out.get_error() != OK and line == "":
				break
			if line != "":
				_emit_line(_ansi.sub(line, "", true))
		while true:
			var line2 := err.get_line()
			if err.get_error() != OK and line2 == "":
				break
			if line2 != "":
				_emit_line(_ansi.sub(line2, "", true))
		var pid: int = p["pid"]
		while OS.is_process_running(pid):
			OS.delay_msec(20)
		var code := OS.get_process_exit_code(pid)
		if code != 0:
			_emit_line("(exit %d)" % code)
			return false
	return true


func _exit_tree() -> void:
	if _thread and _thread.is_started():
		_thread.wait_to_finish()
