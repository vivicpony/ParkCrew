class_name InputBootstrap
extends RefCounted


const ACTION_INTERACT: StringName = &"interact"
const ACTION_ALTERNATE_INTERACT: StringName = &"alternate_interact"
const ACTION_TOOL_PRIMARY: StringName = &"tool_primary"
const ACTION_TOOL_SECONDARY: StringName = &"tool_secondary"
const INTERACTION_ACTIONS: Array[StringName] = [
	ACTION_INTERACT,
	ACTION_ALTERNATE_INTERACT,
	ACTION_TOOL_PRIMARY,
	ACTION_TOOL_SECONDARY,
]

const DEFAULT_KEYS: Dictionary[StringName, Key] = {
	&"move_forward": KEY_W,
	&"move_back": KEY_S,
	&"move_left": KEY_A,
	&"move_right": KEY_D,
	&"jump": KEY_SPACE,
	&"sprint": KEY_SHIFT,
	ACTION_INTERACT: KEY_E,
	ACTION_ALTERNATE_INTERACT: KEY_F,
	&"toggle_ride_camera": KEY_C,
	&"build_mode": KEY_B,
	&"build_cycle": KEY_TAB,
	&"build_rotate": KEY_R,
	&"upgrade_cycle": KEY_I,
	&"upgrade_purchase": KEY_U,
	&"start_next_day": KEY_N,
	&"task_claim": KEY_T,
	&"debug_advance_phase": KEY_F8,
	&"debug_quicksave": KEY_F5,
	&"debug_quickload": KEY_F9,
}

const DEFAULT_MOUSE_BUTTONS: Dictionary[StringName, MouseButton] = {
	ACTION_TOOL_PRIMARY: MOUSE_BUTTON_LEFT,
	ACTION_TOOL_SECONDARY: MOUSE_BUTTON_RIGHT,
}


static func install_defaults() -> void:
	for action: StringName in DEFAULT_KEYS:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		if InputMap.action_get_events(action).is_empty():
			var event := InputEventKey.new()
			event.physical_keycode = DEFAULT_KEYS[action]
			InputMap.action_add_event(action, event)
	for action: StringName in DEFAULT_MOUSE_BUTTONS:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		if InputMap.action_get_events(action).is_empty():
			var event := InputEventMouseButton.new()
			event.button_index = DEFAULT_MOUSE_BUTTONS[action]
			InputMap.action_add_event(action, event)


static func is_interaction_action(action: StringName) -> bool:
	return INTERACTION_ACTIONS.has(action)


static func interaction_actions() -> Array[StringName]:
	return INTERACTION_ACTIONS.duplicate()


static func action_label(action: StringName) -> String:
	if InputMap.has_action(action):
		for event: InputEvent in InputMap.action_get_events(action):
			if event is InputEventKey:
				var key_event := event as InputEventKey
				var key_label: String = key_event.as_text_physical_keycode()
				if not key_label.is_empty():
					return key_label
			elif event is InputEventMouseButton:
				var mouse_event := event as InputEventMouseButton
				match mouse_event.button_index:
					MOUSE_BUTTON_LEFT:
						return "LMB"
					MOUSE_BUTTON_RIGHT:
						return "RMB"
					MOUSE_BUTTON_MIDDLE:
						return "MMB"
				return mouse_event.as_text()
	return _default_action_label(action)


static func _default_action_label(action: StringName) -> String:
	match action:
		ACTION_INTERACT:
			return "E"
		ACTION_ALTERNATE_INTERACT:
			return "F"
		ACTION_TOOL_PRIMARY:
			return "LMB"
		ACTION_TOOL_SECONDARY:
			return "RMB"
	return String(action)
