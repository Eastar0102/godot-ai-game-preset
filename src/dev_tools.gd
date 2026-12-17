extends Node
## Command-line hooks for automated checks. Pass options after `--`:
##   --screenshot=<abs path.png>   save a PNG after N frames, then quit
##   --frames=<N>                  frames to wait before the screenshot (default 60)
##   --hold=<action>[,<action>]    keep input actions pressed (e.g. ui_right) to simulate play
##   --hide-debug                  hide the debug overlay
##   --level=<N>  --moves=<LRUD..> read by the game scene: open level N (1-based) and apply moves
##   --screen=title|story:<i>|ending|pause|settings|levels|credits  --line=<i>  --lang=ko|en   (game scene)
##   --press=<action>[,<action>]   tap input actions in order after ~20 frames (e.g. ui_down,ui_accept)
##   --quit-after=<N>              run N frames, then quit cleanly via Settings.quit() (smoke test)
##   --autoplay[=<report.json>]    play-test the whole game (game scene adds its autoplay node)
## Run from the editor, the Studio plugin (addons/studio) links in via src/core/studio_link.gd.

var args := {}


func get_arg(name: String, default: Variant = null) -> Variant:
	return args.get(name, default)


## Replace the scene-selection args (used by the Studio live link before reloading the main scene).
func set_args(raw: Array) -> void:
	args = _parse(PackedStringArray(raw))


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # keep working while the tree is paused (pause menu)
	args = _parse(OS.get_cmdline_user_args())
	if args.has("hide-debug"):
		DebugOverlay.set_visible_panel(false)
	if args.has("hold"):
		for action in str(args["hold"]).split(","):
			if InputMap.has_action(action):
				Input.action_press(action)
			else:
				push_error("DevTools: unknown action %s" % action)
	if args.has("press"):
		_press(str(args["press"]).split(","))
	if EngineDebugger.is_active():  # run from the Godot editor: link to the Studio plugin
		add_child(preload("res://src/core/studio_link.gd").new())
	if args.has("screenshot"):
		_screenshot(str(args["screenshot"]), int(args.get("frames", "60")))
	elif args.has("quit-after"):
		_quit_after(int(args["quit-after"]))


## Taps each action once (press + release), a few frames apart, after the scene has settled.
func _press(actions: PackedStringArray) -> void:
	for i in 20:
		await get_tree().process_frame
	for action in actions:
		if not InputMap.has_action(action):
			push_error("DevTools: unknown action %s" % action)
			continue
		for pressed in [true, false]:
			var ev := InputEventAction.new()
			ev.action = action
			ev.pressed = pressed
			Input.parse_input_event(ev)
			for i in 4:
				await get_tree().process_frame


func _screenshot(path: String, frames: int) -> void:
	for i in frames:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err := img.save_png(path)
	print("DevTools: screenshot ", path, " -> ", error_string(err))
	Settings.quit(0 if err == OK else 1)


func _quit_after(frames: int) -> void:
	for i in frames:
		await get_tree().process_frame
	Settings.quit(0)


func _parse(raw: PackedStringArray) -> Dictionary:
	var out := {}
	for a in raw:
		if not a.begins_with("--"):
			continue
		var kv := a.substr(2).split("=", true, 1)
		out[kv[0]] = kv[1] if kv.size() > 1 else true
	return out
