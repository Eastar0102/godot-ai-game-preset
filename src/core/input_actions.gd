extends RefCounted
## Game input actions (keyboard + gamepad), installed at startup by the Settings autoload.
## Menus use Godot's built-in ui_* actions (arrows/Enter/Esc, D-pad/stick/A/B work out of the box).
## Edit ACTIONS to change default bindings for a new game.

const ACTIONS := {
	"move_left":  {"keys": [KEY_LEFT, KEY_A],  "buttons": [JOY_BUTTON_DPAD_LEFT],  "axis": [JOY_AXIS_LEFT_X, -1.0]},
	"move_right": {"keys": [KEY_RIGHT, KEY_D], "buttons": [JOY_BUTTON_DPAD_RIGHT], "axis": [JOY_AXIS_LEFT_X, 1.0]},
	"move_up":    {"keys": [KEY_UP, KEY_W],    "buttons": [JOY_BUTTON_DPAD_UP],    "axis": [JOY_AXIS_LEFT_Y, -1.0]},
	"move_down":  {"keys": [KEY_DOWN, KEY_S],  "buttons": [JOY_BUTTON_DPAD_DOWN],  "axis": [JOY_AXIS_LEFT_Y, 1.0]},
	"undo":       {"keys": [KEY_Z, KEY_BACKSPACE], "buttons": [JOY_BUTTON_X]},
	"restart":    {"keys": [KEY_R],            "buttons": [JOY_BUTTON_Y]},
	"pause":      {"keys": [KEY_ESCAPE],       "buttons": [JOY_BUTTON_START]},
}


static func install() -> void:
	for action in ACTIONS:
		if InputMap.has_action(action):
			InputMap.erase_action(action)
		InputMap.add_action(action, 0.5)
		var spec: Dictionary = ACTIONS[action]
		for k in spec.get("keys", []):
			var e := InputEventKey.new()
			e.physical_keycode = k
			InputMap.action_add_event(action, e)
		for btn in spec.get("buttons", []):
			var j := InputEventJoypadButton.new()
			j.button_index = btn
			InputMap.action_add_event(action, j)
		if spec.has("axis"):
			var m := InputEventJoypadMotion.new()
			m.axis = spec["axis"][0]
			m.axis_value = spec["axis"][1]
			InputMap.action_add_event(action, m)
