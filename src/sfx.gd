extends Node
## Sound effects by event name (data/audio.json -> assets/processed/<file>).
## Each event may set "bus": "Music" (jingles) — default is "SFX"; "pitch_var": 0.08 (random pitch +-8%, so repeats do
## not sound like a machine gun); "gap": 0.05 (seconds before the same event can play again: twenty hits in one frame
## make one sound). Volumes/mute live in Settings.

const BASE := "res://assets/processed/"
const VOICES := 16

var _players: Array[AudioStreamPlayer] = []
var _next := 0
var _cache := {}
var _last := {}  # event -> msec it last played (for "gap")


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # menus play sounds while the game is paused
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)
	DataStore.changed.connect(func(n: String) -> void:
		if n == "audio":
			_cache.clear())


func _exit_tree() -> void:
	stop_all()


## Quitting while a jingle plays leaks its playback ("resources still in use at exit"):
## call this and let the audio thread run a few frames before quitting.
func stop_all() -> void:
	for p in _players:
		p.stop()
		p.stream = null
	_cache.clear()


## volume_db is added to the event's own (quieter for far away / not yours); pitch multiplies.
func play(event: String, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	var cfg: Dictionary = DataStore.get_value("audio", event, {})
	var files: Array = cfg.get("files", [])
	if files.is_empty():
		return
	var now := Time.get_ticks_msec()
	if cfg.has("gap") and now - int(_last.get(event, -100000)) < int(float(cfg["gap"]) * 1000.0):
		return
	_last[event] = now
	var path: String = BASE + str(files[randi() % files.size()])
	if not _cache.has(path):
		_cache[path] = load(path) if ResourceLoader.exists(path) else null
		if _cache[path] == null:
			push_error("Sfx: missing %s for event '%s'" % [path, event])
	var stream: AudioStream = _cache[path]
	if stream == null:
		return
	var p := _players[_next]
	_next = (_next + 1) % VOICES
	p.stream = stream
	p.bus = str(cfg.get("bus", "SFX"))
	p.volume_db = float(cfg.get("volume_db", 0)) + volume_db
	var pv := float(cfg.get("pitch_var", 0.0))
	p.pitch_scale = maxf(0.05, pitch * (1.0 + randf_range(-pv, pv)))
	p.play()
	if cfg.get("duck", false):
		var music := get_node_or_null("/root/Music")
		if music:
			music.duck_for(stream.get_length())  # lower the BGM while this jingle plays
