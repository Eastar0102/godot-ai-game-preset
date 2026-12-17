extends Node
## Player settings (volume, fullscreen, language, mute), saved to user://settings.json.
## Creates the "Music" and "SFX" audio buses and installs input actions on startup.

signal changed

const PATH := "user://settings.json"
const InputActions := preload("res://src/core/input_actions.gd")

var music := 0.8
var sfx := 0.8
var fullscreen := false
var muted := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	InputActions.install()
	_ensure_bus("Music")
	_ensure_bus("SFX")
	_load()
	apply()


## Quit cleanly: stop music/sounds, let the audio server release them, then quit.
## (Quitting mid-track otherwise reports "resources still in use at exit".) Use this instead of get_tree().quit().
func quit(code := 0) -> void:
	get_tree().paused = true  # freeze game logic so nothing starts new sounds while we wait
	for n in ["/root/Music", "/root/Sfx"]:
		var node := get_node_or_null(n)
		if node and node.has_method("stop_all"):
			node.stop_all()
	# Real time, not frames: headless runs spin frames far faster than the audio thread mixes.
	await get_tree().create_timer(0.15, true, false, true).timeout
	get_tree().quit(code)


func set_value(key: String, value: Variant) -> void:
	set(key, value)
	apply()
	save()
	changed.emit()


func apply() -> void:
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Music"), linear_to_db(maxf(music, 0.0001)))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("SFX"), linear_to_db(maxf(sfx, 0.0001)))
	AudioServer.set_bus_mute(0, muted)
	# Automated runs (screenshots, headless) keep the default window.
	if DisplayServer.get_name() == "headless" or "--screenshot" in " ".join(OS.get_cmdline_user_args()):
		return
	var want := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
	if DisplayServer.window_get_mode() != want:
		DisplayServer.window_set_mode(want)


func save() -> void:
	if not OS.get_cmdline_user_args().is_empty():
		return  # automated runs never overwrite the player's settings
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({
			"music": music, "sfx": sfx, "fullscreen": fullscreen, "muted": muted, "lang": Loc.lang,
		}))


func _load() -> void:
	if not FileAccess.file_exists(PATH):
		return
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if typeof(d) != TYPE_DICTIONARY:
		return
	music = clampf(float(d.get("music", music)), 0.0, 1.0)
	sfx = clampf(float(d.get("sfx", sfx)), 0.0, 1.0)
	fullscreen = bool(d.get("fullscreen", fullscreen))
	muted = bool(d.get("muted", muted))
	if d.has("lang"):
		Loc.set_lang(str(d["lang"]))


## Buses should come from res://default_bus_layout.tres. Adding them at runtime is only a fallback:
## on the web (sample playback) runtime-added buses got wired into a loop and every sound went silent.
func _ensure_bus(bus: String) -> void:
	if AudioServer.get_bus_index(bus) != -1:
		return
	push_warning("Settings: bus '%s' missing from default_bus_layout.tres; adding at runtime" % bus)
	AudioServer.add_bus()
	var i := AudioServer.bus_count - 1
	AudioServer.set_bus_name(i, bus)
	AudioServer.set_bus_send(i, "Master")
