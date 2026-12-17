extends Node
## Background music by track name (data/music.json -> assets/processed/<file>), on the "Music" bus.
##   Music.play("title")        crossfades to that track (no-op if already playing); "" = fade out
##   Music.set_duck("pause", -8) / Music.set_duck("pause", 0)   lower the music while something is true
##   Music.duck_for(seconds)    lower it for a while (Sfx calls this for events with "duck": true, e.g. jingles)
## Tracks loop automatically (WAV or OGG). Editing data/music.json while the game runs re-applies it.

const BASE := "res://assets/processed/"

var current := ""
var _players: Array[AudioStreamPlayer] = []
var _gain := [0.0, 0.0]  # 0..1 fade level per player
var _base_db := [0.0, 0.0]
var _active := 0
var _ducks := {}  # key -> dB (<= 0)
var _duck_timer := 0.0
var _duck_now := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # keeps fading while the game is paused
	for i in 2:
		var p := AudioStreamPlayer.new()
		p.bus = "Music"
		add_child(p)
		_players.append(p)
	DataStore.changed.connect(func(n: String) -> void:
		if n == "music" and current != "":
			var c := current
			current = ""
			play(c))


func play(track: String) -> void:
	if track == current:
		return
	current = track
	var cfg: Dictionary = DataStore.get_value("music", "tracks", {}).get(track, {})
	if track != "" and cfg.is_empty():
		push_error("Music: unknown track '%s' (data/music.json)" % track)
	_active = 1 - _active
	var p := _players[_active]
	p.stop()
	p.stream = null
	_gain[_active] = 0.0
	if cfg.is_empty():
		return
	var stream := _load(BASE + str(cfg.get("file", "")))
	if stream == null:
		return
	p.stream = stream
	_base_db[_active] = float(cfg.get("volume_db", 0.0))
	p.volume_db = -80.0
	p.play()


func set_duck(key: String, db: float) -> void:
	if db >= 0.0:
		_ducks.erase(key)
	else:
		_ducks[key] = db


func duck_for(seconds: float) -> void:
	_duck_timer = maxf(_duck_timer, seconds)


## Name of the track that is audible right now ("" when silent). Used by play-tests.
func playing_track() -> String:
	return current if _players[_active].playing else ""


func stop_all() -> void:
	current = ""
	for p in _players:
		p.stop()
		p.stream = null


func _exit_tree() -> void:
	stop_all()


func _process(delta: float) -> void:
	var cfg: Dictionary = DataStore.get_data("music")
	var fade := maxf(float(cfg.get("fade_seconds", 1.0)), 0.01)
	if _duck_timer > 0.0:
		_duck_timer -= delta
	var target := 0.0
	for k in _ducks:
		target += float(_ducks[k])
	if _duck_timer > 0.0:
		target += float(cfg.get("duck_db", -12.0))
	_duck_now = move_toward(_duck_now, maxf(target, -40.0), delta * 40.0)  # 40 dB/s: quick but no click
	for i in 2:
		var p := _players[i]
		var want := 1.0 if (i == _active and current != "") else 0.0
		_gain[i] = move_toward(_gain[i], want, delta / fade)
		if _gain[i] <= 0.0 and want == 0.0:
			if p.playing:
				p.stop()
			continue
		p.volume_db = _base_db[i] + linear_to_db(maxf(_gain[i], 0.0001)) + _duck_now


func _load(path: String) -> AudioStream:
	if not ResourceLoader.exists(path):
		push_error("Music: missing %s" % path)
		return null
	var s: AudioStream = load(path)
	if s is AudioStreamWAV:
		var w := s as AudioStreamWAV
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = int(w.get_length() * w.mix_rate)
	elif "loop" in s:
		s.set("loop", true)  # Ogg Vorbis / MP3
	return s
