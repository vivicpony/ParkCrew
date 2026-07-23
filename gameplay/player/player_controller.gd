class_name PlayerController
extends CharacterBody3D


signal interaction_target_changed(prompt_text: String)

@export var movement_settings: PlayerMovementSettings
@export var gravity_mps2: float = 18.0

@onready var camera_pivot: Node3D = %CameraPivot
@onready var interaction_ray: RayCast3D = %InteractionRay
@onready var _body_collision: CollisionShape3D = $CollisionShape3D

var _current_interactable: Interactable3D
var _held_interactable: Interactable3D
var _held_activation_action: StringName = &""
var _last_prompt: String = ""
var _passenger_ride: RideStateMachine
var _passenger_anchor: Node3D
var _passenger_offset: Transform3D = Transform3D.IDENTITY
var _ride_exit_transform: Transform3D = Transform3D.IDENTITY
var _look_pitch_rad: float = 0.0
var _ride_look_yaw_rad: float = 0.0
var _comfort_world_yaw_rad: float = 0.0
var _ride_comfort_camera: bool = false
var _utility_cart: UtilityCart
var _utility_cart_anchor: Node3D
var _utility_cart_exit_transform: Transform3D = Transform3D.IDENTITY
var _world_tool_input_enabled: bool = true


func _ready() -> void:
	assert(movement_settings != null, "PlayerController requires movement settings")
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	_look_pitch_rad = camera_pivot.rotation.x
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _exit_tree() -> void:
	if multiplayer.server_disconnected.is_connected(_on_server_disconnected):
		multiplayer.server_disconnected.disconnect(_on_server_disconnected)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var mouse_motion := event as InputEventMouseMotion
		var yaw_delta_rad: float = deg_to_rad(
			-mouse_motion.relative.x * movement_settings.mouse_sensitivity
		)
		if is_ride_passenger():
			if _ride_comfort_camera:
				_comfort_world_yaw_rad = wrapf(
					_comfort_world_yaw_rad + yaw_delta_rad,
					-PI,
					PI
				)
			else:
				_ride_look_yaw_rad = wrapf(_ride_look_yaw_rad + yaw_delta_rad, -PI, PI)
		else:
			rotate_y(yaw_delta_rad)
		_look_pitch_rad = clampf(
			_look_pitch_rad
				+ deg_to_rad(-mouse_motion.relative.y * movement_settings.mouse_sensitivity),
			deg_to_rad(-movement_settings.max_look_pitch_deg),
			deg_to_rad(movement_settings.max_look_pitch_deg)
		)
		_apply_camera_orientation()
	else:
		var pressed_activation: StringName = _activation_action_for_event(event, true)
		if not pressed_activation.is_empty():
			_handle_activation_pressed(pressed_activation)
			return
		var released_activation: StringName = _activation_action_for_event(event, false)
		if not released_activation.is_empty():
			_cancel_held_interaction(released_activation)
			return
	if event.is_action_pressed(&"toggle_ride_camera") and is_ride_passenger():
		_toggle_ride_camera_mode()
	elif event is InputEventKey and event.is_pressed() and event.keycode == KEY_ESCAPE:
		Input.mouse_mode = (
			Input.MOUSE_MODE_VISIBLE
			if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
			else Input.MOUSE_MODE_CAPTURED
		)


func _physics_process(delta: float) -> void:
	if (
		_held_interactable != null
		and (
			not is_instance_valid(_held_interactable)
			or _held_activation_action.is_empty()
			or not Input.is_action_pressed(_held_activation_action)
			or not _held_interactable.can_activate(self, _held_activation_action)
			or not _held_interactable.remains_in_activation_range(
				self,
				_held_activation_action
			)
		)
	):
		_cancel_held_interaction()
	if _has_passenger_references() and not is_ride_passenger():
		leave_ride()
	if _has_utility_cart_references() and not is_utility_cart_driver():
		unmount_utility_cart()
	if is_utility_cart_driver():
		global_transform = _utility_cart_anchor.global_transform
		velocity = Vector3.ZERO
		_apply_camera_orientation()
		return
	if is_ride_passenger():
		global_transform = _passenger_anchor.global_transform * _passenger_offset
		velocity = Vector3.ZERO
		_apply_camera_orientation()
		return
	_update_movement(delta)
	_apply_camera_orientation()
	_update_interaction_target()


func is_ride_passenger() -> bool:
	return (
		_passenger_ride != null
		and is_instance_valid(_passenger_ride)
		and _passenger_anchor != null
		and is_instance_valid(_passenger_anchor)
		and _passenger_ride.is_inside_tree()
		and _passenger_anchor.is_inside_tree()
	)


func is_ride_comfort_camera_active() -> bool:
	return is_ride_passenger() and _ride_comfort_camera


func is_utility_cart_driver() -> bool:
	return (
		_utility_cart != null
		and is_instance_valid(_utility_cart)
		and _utility_cart_anchor != null
		and is_instance_valid(_utility_cart_anchor)
		and _utility_cart.is_inside_tree()
		and _utility_cart_anchor.is_inside_tree()
		and _utility_cart.is_local_driver()
	)


func board_ride(
	ride: RideStateMachine,
	motion_anchor: Node3D,
	seat_offset: Transform3D,
	exit_transform: Transform3D
) -> bool:
	if (
		is_ride_passenger()
		or _has_utility_cart_references()
		or ride == null
		or motion_anchor == null
	):
		return false
	_passenger_ride = ride
	_passenger_anchor = motion_anchor
	_passenger_offset = seat_offset
	_ride_exit_transform = exit_transform
	_ride_look_yaw_rad = 0.0
	_ride_comfort_camera = false
	_passenger_ride.passengers_released.connect(_on_passengers_released)
	_passenger_ride.player_disembark_result.connect(_on_player_disembark_result)
	_passenger_ride.state_changed.connect(_on_passenger_ride_state_changed)
	_passenger_ride.tree_exiting.connect(_on_passenger_node_exiting)
	_passenger_anchor.tree_exiting.connect(_on_passenger_node_exiting)
	_set_body_collision_disabled(true)
	_current_interactable = null
	_update_passenger_prompt()
	return true


func leave_ride() -> void:
	if not _has_passenger_references():
		return
	if _passenger_ride != null and is_instance_valid(_passenger_ride):
		if _passenger_ride.passengers_released.is_connected(_on_passengers_released):
			_passenger_ride.passengers_released.disconnect(_on_passengers_released)
		if _passenger_ride.player_disembark_result.is_connected(
			_on_player_disembark_result
		):
			_passenger_ride.player_disembark_result.disconnect(
				_on_player_disembark_result
			)
		if _passenger_ride.state_changed.is_connected(_on_passenger_ride_state_changed):
			_passenger_ride.state_changed.disconnect(_on_passenger_ride_state_changed)
		if _passenger_ride.tree_exiting.is_connected(_on_passenger_node_exiting):
			_passenger_ride.tree_exiting.disconnect(_on_passenger_node_exiting)
	if _passenger_anchor != null and is_instance_valid(_passenger_anchor):
		if _passenger_anchor.tree_exiting.is_connected(_on_passenger_node_exiting):
			_passenger_anchor.tree_exiting.disconnect(_on_passenger_node_exiting)
	_passenger_ride = null
	_passenger_anchor = null
	_set_body_collision_disabled(false)
	if _ride_exit_transform.origin.is_finite():
		global_transform = _ride_exit_transform
	velocity = Vector3.ZERO
	_ride_look_yaw_rad = 0.0
	_ride_comfort_camera = false
	camera_pivot.rotation = Vector3(_look_pitch_rad, 0.0, 0.0)
	_last_prompt = ""
	interaction_target_changed.emit("")


func _on_passengers_released(peer_ids: Array[int]) -> void:
	if peer_ids.has(multiplayer.get_unique_id()):
		leave_ride()


func _on_passenger_ride_state_changed(
	_previous: RideStateMachine.State,
	_current: RideStateMachine.State
) -> void:
	_update_passenger_prompt()


func _on_player_disembark_result(
	peer_id: int,
	_transaction_id: int,
	accepted: bool,
	reason_id: StringName,
	_occupancy_revision: int
) -> void:
	if accepted or peer_id != multiplayer.get_unique_id() or not is_ride_passenger():
		return
	_last_prompt = (
		"Cannot leave - dispatch already committed"
		if reason_id == &"dispatch_committed"
		else "Cannot leave this seat now"
	)
	interaction_target_changed.emit(_last_prompt)


func _update_passenger_prompt() -> void:
	if not is_ride_passenger():
		return
	_last_prompt = (
		"Seated · [E] leave before dispatch · [C] comfort camera"
		if _passenger_ride.current_state == RideStateMachine.State.LOADING
		else "Riding · [C] comfort camera · disembark after unloading"
	)
	interaction_target_changed.emit(_last_prompt)


func _on_passenger_node_exiting() -> void:
	leave_ride.call_deferred()


func _on_server_disconnected() -> void:
	leave_ride()


func _has_passenger_references() -> bool:
	return _passenger_ride != null or _passenger_anchor != null


func mount_utility_cart(
	cart: UtilityCart,
	driver_anchor: Node3D,
	exit_transform: Transform3D
) -> bool:
	if (
		is_ride_passenger()
		or _has_utility_cart_references()
		or cart == null
		or not is_instance_valid(cart)
		or driver_anchor == null
		or not is_instance_valid(driver_anchor)
	):
		return false
	_utility_cart = cart
	_utility_cart_anchor = driver_anchor
	_utility_cart_exit_transform = exit_transform
	_utility_cart.tree_exiting.connect(_on_utility_cart_node_exiting)
	_utility_cart_anchor.tree_exiting.connect(_on_utility_cart_node_exiting)
	_set_body_collision_disabled(true)
	_current_interactable = null
	_last_prompt = "Driving utility cart · [W/S] throttle · [A/D] steer · [Space] brake · [E] exit"
	interaction_target_changed.emit(_last_prompt)
	return true


func unmount_utility_cart() -> void:
	if not _has_utility_cart_references():
		return
	if _utility_cart != null and is_instance_valid(_utility_cart):
		if _utility_cart.tree_exiting.is_connected(_on_utility_cart_node_exiting):
			_utility_cart.tree_exiting.disconnect(_on_utility_cart_node_exiting)
	if _utility_cart_anchor != null and is_instance_valid(_utility_cart_anchor):
		if _utility_cart_anchor.tree_exiting.is_connected(_on_utility_cart_node_exiting):
			_utility_cart_anchor.tree_exiting.disconnect(_on_utility_cart_node_exiting)
	_utility_cart = null
	_utility_cart_anchor = null
	if _utility_cart_exit_transform.origin.is_finite():
		global_transform = _utility_cart_exit_transform
	velocity = Vector3.ZERO
	_set_body_collision_disabled(false)
	_last_prompt = ""
	interaction_target_changed.emit("")


func _on_utility_cart_node_exiting() -> void:
	unmount_utility_cart.call_deferred()


func _has_utility_cart_references() -> bool:
	return _utility_cart != null or _utility_cart_anchor != null


func _set_body_collision_disabled(value: bool) -> void:
	if _body_collision != null:
		_body_collision.set_deferred(&"disabled", value)


func _toggle_ride_camera_mode() -> void:
	if _ride_comfort_camera:
		_ride_comfort_camera = false
		_ride_look_yaw_rad = wrapf(
			_comfort_world_yaw_rad - global_rotation.y,
			-PI,
			PI
		)
	else:
		_comfort_world_yaw_rad = camera_pivot.global_rotation.y
		_ride_comfort_camera = true
	_apply_camera_orientation()


func _apply_camera_orientation() -> void:
	if is_ride_passenger():
		if _ride_comfort_camera:
			camera_pivot.global_rotation = Vector3(
				_look_pitch_rad,
				_comfort_world_yaw_rad,
				0.0
			)
		else:
			camera_pivot.rotation = Vector3(
				_look_pitch_rad,
				_ride_look_yaw_rad,
				0.0
			)
		return
	camera_pivot.rotation = Vector3(_look_pitch_rad, 0.0, 0.0)


func _update_movement(delta: float) -> void:
	var input_vector := Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")
	var direction := (transform.basis * Vector3(input_vector.x, 0.0, input_vector.y)).normalized()
	var speed: float = (
		movement_settings.sprint_speed_mps
		if Input.is_action_pressed(&"sprint")
		else movement_settings.walk_speed_mps
	)
	velocity.x = direction.x * speed
	velocity.z = direction.z * speed
	if not is_on_floor():
		velocity.y -= gravity_mps2 * delta
	elif Input.is_action_just_pressed(&"jump"):
		velocity.y = sqrt(2.0 * gravity_mps2 * movement_settings.jump_height_m)
	move_and_slide()


func _update_interaction_target() -> void:
	interaction_ray.force_raycast_update()
	var collider: Object = interaction_ray.get_collider()
	_current_interactable = collider as Interactable3D
	var next_prompt: String = ""
	if _current_interactable != null:
		next_prompt = _current_interactable.interaction_prompt(self)
	if next_prompt != _last_prompt:
		_last_prompt = next_prompt
		interaction_target_changed.emit(next_prompt)


func active_hold_input_action() -> StringName:
	return _held_activation_action


func set_world_tool_input_enabled(value: bool) -> void:
	_world_tool_input_enabled = value
	if (
		not value
		and _held_activation_action in [
			InputBootstrap.ACTION_TOOL_PRIMARY,
			InputBootstrap.ACTION_TOOL_SECONDARY,
		]
	):
		_cancel_held_interaction()


func _activation_action_for_event(event: InputEvent, pressed: bool) -> StringName:
	for action: StringName in InputBootstrap.INTERACTION_ACTIONS:
		if (
			action in [
				InputBootstrap.ACTION_TOOL_PRIMARY,
				InputBootstrap.ACTION_TOOL_SECONDARY,
			]
			and not _world_tool_input_enabled
		):
			continue
		if (
			event.is_action_pressed(action)
			if pressed
			else event.is_action_released(action)
		):
			return action
	return &""


func _handle_activation_pressed(input_action: StringName) -> void:
	if input_action == InputBootstrap.ACTION_INTERACT:
		if is_utility_cart_driver():
			_utility_cart.request_exit_driver(_utility_cart.local_peer_id())
			return
		if is_ride_passenger():
			_passenger_ride.request_cancel_player_boarding()
			return
	if _current_interactable == null or not is_instance_valid(_current_interactable):
		return
	if _held_interactable != null:
		if _held_activation_action == input_action:
			return
		_cancel_held_interaction()
	var target: Interactable3D = _current_interactable
	var hold_required: bool = target.activation_requires_hold(self, input_action)
	if not target.activate(self, input_action):
		return
	if hold_required and is_instance_valid(target):
		_held_interactable = target
		_held_activation_action = input_action


func _cancel_held_interaction(released_action: StringName = &"") -> void:
	if _held_interactable == null:
		return
	if not released_action.is_empty() and released_action != _held_activation_action:
		return
	var held: Interactable3D = _held_interactable
	var held_action: StringName = _held_activation_action
	_held_interactable = null
	_held_activation_action = &""
	if is_instance_valid(held):
		held.cancel_activation(self, held_action)


func capture_persistent_state(peer_id: int) -> Dictionary:
	var saved_position: Vector3 = position
	var saved_rotation_degrees: Vector3 = rotation_degrees
	if is_ride_passenger():
		saved_position = _ride_exit_transform.origin
		var exit_rotation_rad: Vector3 = _ride_exit_transform.basis.get_euler()
		saved_rotation_degrees = Vector3(
			rad_to_deg(exit_rotation_rad.x),
			rad_to_deg(exit_rotation_rad.y),
			rad_to_deg(exit_rotation_rad.z)
		)
	elif is_utility_cart_driver():
		saved_position = _utility_cart_exit_transform.origin
		var cart_exit_rotation_rad: Vector3 = _utility_cart_exit_transform.basis.get_euler()
		saved_rotation_degrees = Vector3(
			rad_to_deg(cart_exit_rotation_rad.x),
			rad_to_deg(cart_exit_rotation_rad.y),
			rad_to_deg(cart_exit_rotation_rad.z)
		)
	return {
		"peer_id": peer_id,
		"position": [saved_position.x, saved_position.y, saved_position.z],
		"rotation_degrees": [
			saved_rotation_degrees.x,
			saved_rotation_degrees.y,
			saved_rotation_degrees.z,
		],
		"camera_pitch_degrees": rad_to_deg(_look_pitch_rad),
	}


func restore_persistent_state(value: Dictionary) -> Error:
	if is_ride_passenger():
		leave_ride()
	if _has_utility_cart_references():
		unmount_utility_cart()
	var position_value: Variant = value.get("position")
	var rotation_value: Variant = value.get("rotation_degrees")
	if not _is_vector3_array(position_value) or not _is_vector3_array(rotation_value):
		return ERR_INVALID_DATA
	position = _array_to_vector3(position_value as Array)
	rotation_degrees = _array_to_vector3(rotation_value as Array)
	var pitch_degrees: float = value.get("camera_pitch_degrees", 0.0)
	_look_pitch_rad = deg_to_rad(pitch_degrees)
	_apply_camera_orientation()
	velocity = Vector3.ZERO
	return OK


func _is_vector3_array(value: Variant) -> bool:
	return typeof(value) == TYPE_ARRAY and (value as Array).size() == 3


func _array_to_vector3(value: Array) -> Vector3:
	return Vector3(float(value[0]), float(value[1]), float(value[2]))
