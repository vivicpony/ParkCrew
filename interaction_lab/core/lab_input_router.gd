class_name InteractionLabInputRouter
extends Node

const ACTION_MOUSE_PRIMARY: StringName = &"lab_mouse_primary"
const ACTION_MOUSE_SECONDARY: StringName = &"lab_mouse_secondary"
const ACTION_MOUSE_TERTIARY: StringName = &"lab_mouse_tertiary"
const ACTION_P2_LEFT: StringName = &"lab_p2_left"
const ACTION_P2_RIGHT: StringName = &"lab_p2_right"
const ACTION_P2_FORWARD: StringName = &"lab_p2_forward"
const ACTION_P2_BACK: StringName = &"lab_p2_back"
const ACTION_P2_PRIMARY: StringName = &"lab_p2_primary"
const ACTION_P2_SECONDARY: StringName = &"lab_p2_secondary"
const ACTION_P2_AUX_LEFT: StringName = &"lab_p2_aux_left"
const ACTION_P2_AUX_RIGHT: StringName = &"lab_p2_aux_right"
const ACTION_FIXTURE: StringName = &"lab_fixture"

var _mouse_delta: Vector2 = Vector2.ZERO
var _world_input_enabled: bool = false
var _awaiting_neutral_input: bool = false


func _ready() -> void:
	_install_actions()


func _unhandled_input(event: InputEvent) -> void:
	var mouse_motion: InputEventMouseMotion = event as InputEventMouseMotion
	if mouse_motion != null and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var captured_delta: Vector2 = mouse_motion.screen_relative
		if captured_delta.is_zero_approx():
			captured_delta = mouse_motion.relative
		_mouse_delta += captured_delta


func consume_frame() -> InteractionLabInputFrame:
	var frame: InteractionLabInputFrame = InteractionLabInputFrame.new()
	if not _world_input_enabled:
		_mouse_delta = Vector2.ZERO
		return frame
	if _awaiting_neutral_input:
		_mouse_delta = Vector2.ZERO
		if not _has_held_lab_input():
			_awaiting_neutral_input = false
		return frame
	frame.mouse_delta = _mouse_delta
	_mouse_delta = Vector2.ZERO

	frame.mouse_primary_held = Input.is_action_pressed(ACTION_MOUSE_PRIMARY)
	frame.mouse_primary_pressed = Input.is_action_just_pressed(ACTION_MOUSE_PRIMARY)
	frame.mouse_primary_released = Input.is_action_just_released(ACTION_MOUSE_PRIMARY)
	frame.mouse_secondary_held = Input.is_action_pressed(ACTION_MOUSE_SECONDARY)
	frame.mouse_secondary_pressed = Input.is_action_just_pressed(ACTION_MOUSE_SECONDARY)
	frame.mouse_secondary_released = Input.is_action_just_released(ACTION_MOUSE_SECONDARY)
	frame.mouse_tertiary_held = Input.is_action_pressed(ACTION_MOUSE_TERTIARY)
	frame.mouse_tertiary_pressed = Input.is_action_just_pressed(ACTION_MOUSE_TERTIARY)
	frame.mouse_tertiary_released = Input.is_action_just_released(ACTION_MOUSE_TERTIARY)

	frame.p2_axis = Input.get_vector(
		ACTION_P2_LEFT,
		ACTION_P2_RIGHT,
		ACTION_P2_FORWARD,
		ACTION_P2_BACK
	)
	frame.p2_primary_held = Input.is_action_pressed(ACTION_P2_PRIMARY)
	frame.p2_primary_pressed = Input.is_action_just_pressed(ACTION_P2_PRIMARY)
	frame.p2_primary_released = Input.is_action_just_released(ACTION_P2_PRIMARY)
	frame.p2_secondary_held = Input.is_action_pressed(ACTION_P2_SECONDARY)
	frame.p2_secondary_pressed = Input.is_action_just_pressed(ACTION_P2_SECONDARY)
	frame.p2_secondary_released = Input.is_action_just_released(ACTION_P2_SECONDARY)
	frame.p2_aux_left_held = Input.is_action_pressed(ACTION_P2_AUX_LEFT)
	frame.p2_aux_left_pressed = Input.is_action_just_pressed(ACTION_P2_AUX_LEFT)
	frame.p2_aux_right_held = Input.is_action_pressed(ACTION_P2_AUX_RIGHT)
	frame.p2_aux_right_pressed = Input.is_action_just_pressed(ACTION_P2_AUX_RIGHT)
	frame.fixture_held = Input.is_action_pressed(ACTION_FIXTURE)
	frame.fixture_pressed = Input.is_action_just_pressed(ACTION_FIXTURE)
	frame.fixture_released = Input.is_action_just_released(ACTION_FIXTURE)
	return frame


func set_world_input_enabled(enabled: bool) -> void:
	_world_input_enabled = enabled
	_mouse_delta = Vector2.ZERO
	_awaiting_neutral_input = enabled


func is_world_input_enabled() -> bool:
	return _world_input_enabled


func _install_actions() -> void:
	_add_mouse_action(ACTION_MOUSE_PRIMARY, MOUSE_BUTTON_LEFT)
	_add_mouse_action(ACTION_MOUSE_SECONDARY, MOUSE_BUTTON_RIGHT)
	_add_mouse_action(ACTION_MOUSE_TERTIARY, MOUSE_BUTTON_MIDDLE)
	_add_key_action(ACTION_P2_LEFT, KEY_A)
	_add_key_action(ACTION_P2_RIGHT, KEY_D)
	_add_key_action(ACTION_P2_FORWARD, KEY_W)
	_add_key_action(ACTION_P2_BACK, KEY_S)
	_add_key_action(ACTION_P2_PRIMARY, KEY_SPACE)
	_add_key_action(ACTION_P2_SECONDARY, KEY_SHIFT)
	_add_key_action(ACTION_P2_AUX_LEFT, KEY_Q)
	_add_key_action(ACTION_P2_AUX_RIGHT, KEY_E)
	_add_key_action(ACTION_FIXTURE, KEY_F)


func _add_key_action(action: StringName, physical_keycode: Key) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	if not InputMap.action_get_events(action).is_empty():
		return
	var event: InputEventKey = InputEventKey.new()
	event.physical_keycode = physical_keycode
	InputMap.action_add_event(action, event)


func _add_mouse_action(action: StringName, button_index: MouseButton) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	if not InputMap.action_get_events(action).is_empty():
		return
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = button_index
	InputMap.action_add_event(action, event)


func _has_held_lab_input() -> bool:
	var actions: Array[StringName] = [
		ACTION_MOUSE_PRIMARY,
		ACTION_MOUSE_SECONDARY,
		ACTION_MOUSE_TERTIARY,
		ACTION_P2_LEFT,
		ACTION_P2_RIGHT,
		ACTION_P2_FORWARD,
		ACTION_P2_BACK,
		ACTION_P2_PRIMARY,
		ACTION_P2_SECONDARY,
		ACTION_P2_AUX_LEFT,
		ACTION_P2_AUX_RIGHT,
		ACTION_FIXTURE,
	]
	for action: StringName in actions:
		if Input.is_action_pressed(action):
			return true
	return false
