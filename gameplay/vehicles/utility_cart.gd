class_name UtilityCart
extends CharacterBody3D


signal driver_changed(previous_peer_id: int, current_peer_id: int)
signal driver_request_resolved(
	peer_id: int,
	transaction_id: int,
	accepted: bool,
	entering: bool
)
signal safety_brake_changed(is_active: bool)

enum OperatingContext {
	SERVICE_ROAD,
	PUBLIC_ZONE,
}

@export var definition: UtilityCartDefinition
@export var driver_anchor_path: NodePath = NodePath("DriverAnchor")
@export var exit_marker_path: NodePath = NodePath("ExitMarker")
@export var safety_brake_sensor_path: NodePath = NodePath("SafetyBrakeSensor")
@export var operating_context: OperatingContext = OperatingContext.SERVICE_ROAD
@export var automatic_input_sampling: bool = true

var driver_peer_id: int = 0

var _motion_model: UtilityCartMotionModel = UtilityCartMotionModel.new()
var _next_transaction_id: int = 1
var _last_transaction_by_peer: Dictionary[int, int] = {}
var _pending_local_transaction_id: int = 0
var _pending_local_entering: bool = false
var _pending_local_player: Node
var _local_driver_player: Node
var _state_revision: int = 0
var _last_applied_state_revision: int = -1

var _local_throttle: float = 0.0
var _local_steering: float = 0.0
var _local_brake: bool = true
var _authoritative_throttle: float = 0.0
var _authoritative_steering: float = 0.0
var _authoritative_brake: bool = true
var _authoritative_input_age_s: float = 0.0
var _next_input_sequence: int = 1
var _last_input_sequence_by_peer: Dictionary[int, int] = {}
var _input_send_elapsed_s: float = 0.0
var _simulation_accumulator_s: float = 0.0

var _crowd_proximity_active: bool = false
var _safety_brake_active: bool = false
var _gravity_mps2: float = 9.8

var _transform_replication_elapsed_s: float = 0.0
var _next_transform_sequence: int = 1
var _last_transform_sequence: int = 0
var _replicated_target_transform: Transform3D = Transform3D.IDENTITY
var _has_received_transform: bool = false

@onready var driver_anchor: Node3D = get_node_or_null(driver_anchor_path) as Node3D
@onready var exit_marker: Node3D = get_node_or_null(exit_marker_path) as Node3D
@onready var _safety_brake_sensor: Area3D = (
	get_node_or_null(safety_brake_sensor_path) as Area3D
)


func _ready() -> void:
	assert(definition != null, "UtilityCart requires a UtilityCartDefinition")
	assert(driver_anchor != null, "UtilityCart requires an authored DriverAnchor")
	assert(exit_marker != null, "UtilityCart requires an authored ExitMarker")
	assert(
		definition.authoritative_tick_rate_hz > 0.0,
		"UtilityCart authoritative tick rate must be positive"
	)
	assert(
		definition.transform_replication_rate_hz > 0.0,
		"UtilityCart transform replication rate must be positive"
	)
	_motion_model.configure(definition)
	_replicated_target_transform = global_transform
	var gravity_setting: Variant = ProjectSettings.get_setting(
		"physics/3d/default_gravity",
		9.8
	)
	_gravity_mps2 = float(gravity_setting)
	if not multiplayer.peer_connected.is_connected(_on_network_peer_connected):
		multiplayer.peer_connected.connect(_on_network_peer_connected)
	if not multiplayer.peer_disconnected.is_connected(_on_network_peer_disconnected):
		multiplayer.peer_disconnected.connect(_on_network_peer_disconnected)
	if not multiplayer.server_disconnected.is_connected(_on_server_disconnected):
		multiplayer.server_disconnected.connect(_on_server_disconnected)


func _exit_tree() -> void:
	if multiplayer.peer_connected.is_connected(_on_network_peer_connected):
		multiplayer.peer_connected.disconnect(_on_network_peer_connected)
	if multiplayer.peer_disconnected.is_connected(_on_network_peer_disconnected):
		multiplayer.peer_disconnected.disconnect(_on_network_peer_disconnected)
	if multiplayer.server_disconnected.is_connected(_on_server_disconnected):
		multiplayer.server_disconnected.disconnect(_on_server_disconnected)
	_unmount_local_player()


func _physics_process(delta: float) -> void:
	if definition == null:
		return
	_update_local_driver_input(delta)
	if is_host_authority():
		_authoritative_input_age_s += delta
		_simulation_accumulator_s = minf(_simulation_accumulator_s + delta, 0.25)
		var simulation_step_s: float = 1.0 / definition.authoritative_tick_rate_hz
		while _simulation_accumulator_s >= simulation_step_s:
			_simulation_accumulator_s -= simulation_step_s
			_simulate_authoritative_command(simulation_step_s)
		_move_authoritative_body(delta)
		_replicate_authoritative_transform(delta)
	else:
		_interpolate_replicated_transform(delta)


func request_driver(player: Node) -> bool:
	if (
		player == null
		or not is_instance_valid(player)
		or not player.has_method(&"mount_utility_cart")
		or has_driver()
		or has_pending_local_driver_intent()
	):
		return false
	var player_3d: Node3D = player as Node3D
	if player_3d == null:
		return false
	var peer_id: int = local_peer_id()
	var transaction_id: int = _allocate_transaction_id()
	if is_host_authority():
		var accepted: bool = _can_assign_driver(peer_id, player_3d.global_position)
		if accepted:
			_assign_driver_authoritative(peer_id)
			accepted = _mount_local_player(player)
			if not accepted:
				_release_driver_authoritative(peer_id)
		driver_request_resolved.emit(peer_id, transaction_id, accepted, true)
		return accepted
	if not _has_connected_multiplayer_peer():
		return false
	_pending_local_transaction_id = transaction_id
	_pending_local_entering = true
	_pending_local_player = player
	_request_driver_intent.rpc_id(1, transaction_id, player_3d.global_position)
	return true


func request_exit_driver(peer_id: int) -> bool:
	if (
		peer_id <= 0
		or driver_peer_id != peer_id
		or has_pending_local_driver_intent()
	):
		return false
	var transaction_id: int = _allocate_transaction_id()
	if is_host_authority():
		var accepted: bool = _release_driver_authoritative(peer_id)
		driver_request_resolved.emit(peer_id, transaction_id, accepted, false)
		return accepted
	if peer_id != local_peer_id() or not _has_connected_multiplayer_peer():
		return false
	_pending_local_transaction_id = transaction_id
	_pending_local_entering = false
	_pending_local_player = _local_driver_player
	_request_exit_driver_intent.rpc_id(1, transaction_id)
	return true


func submit_local_driver_input(
	throttle: float,
	steering: float,
	brake: bool
) -> bool:
	if (
		not is_local_driver()
		or not is_finite(throttle)
		or not is_finite(steering)
	):
		return false
	_local_throttle = clampf(throttle, -1.0, 1.0)
	_local_steering = clampf(steering, -1.0, 1.0)
	_local_brake = brake
	if is_host_authority():
		_apply_authoritative_driver_input(
			local_peer_id(),
			_local_throttle,
			_local_steering,
			_local_brake
		)
	return true


func set_automatic_input_sampling_enabled(value: bool) -> void:
	automatic_input_sampling = value


func set_operating_context(value: OperatingContext) -> bool:
	if not is_host_authority() or operating_context == value:
		return false
	operating_context = value
	_broadcast_driver_state()
	return true


func set_crowd_proximity_active(value: bool) -> bool:
	if not is_host_authority() or _crowd_proximity_active == value:
		return false
	_crowd_proximity_active = value
	_broadcast_driver_state()
	return true


func has_driver() -> bool:
	return driver_peer_id > 0


func is_driver(peer_id: int) -> bool:
	return peer_id > 0 and driver_peer_id == peer_id


func is_local_driver() -> bool:
	return is_driver(local_peer_id())


func has_pending_local_driver_intent() -> bool:
	return _pending_local_transaction_id > 0


func local_peer_id() -> int:
	if not multiplayer.has_multiplayer_peer():
		return 1
	var peer: MultiplayerPeer = multiplayer.multiplayer_peer
	if (
		peer == null
		or peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED
	):
		return 0
	return multiplayer.get_unique_id()


func is_host_authority() -> bool:
	if not multiplayer.has_multiplayer_peer():
		return true
	if not _has_connected_multiplayer_peer():
		return false
	return multiplayer.is_server()


func current_speed_mps() -> float:
	return _motion_model.speed_mps


func current_forward_speed_limit_mps() -> float:
	return _forward_speed_limit_mps(
		_crowd_proximity_active or _has_safety_brake_obstacle()
	)


func is_safety_brake_active() -> bool:
	return _safety_brake_active


func capture_persistent_state() -> Dictionary:
	return {
		"asset_id": String(definition.object_id),
		"position": [global_position.x, global_position.y, global_position.z],
		"rotation_degrees": [
			global_rotation_degrees.x,
			global_rotation_degrees.y,
			global_rotation_degrees.z,
		],
		"operating_context": operating_context,
		"crowd_proximity_active": _crowd_proximity_active,
	}


func restore_persistent_state(value: Dictionary) -> Error:
	if not is_host_authority() or value.get("asset_id", "") != String(definition.object_id):
		return ERR_UNAUTHORIZED if not is_host_authority() else ERR_INVALID_DATA
	var position_value: Variant = value.get("position")
	var rotation_value: Variant = value.get("rotation_degrees")
	var context_value: int = int(value.get("operating_context", -1))
	if (
		not _is_vector3_array(position_value)
		or not _is_vector3_array(rotation_value)
		or context_value < OperatingContext.SERVICE_ROAD
		or context_value > OperatingContext.PUBLIC_ZONE
	):
		return ERR_INVALID_DATA
	var restored_position: Vector3 = _array_to_vector3(position_value as Array)
	var restored_rotation_degrees: Vector3 = _array_to_vector3(rotation_value as Array)
	if not restored_position.is_finite() or not restored_rotation_degrees.is_finite():
		return ERR_INVALID_DATA
	if has_driver():
		_release_driver_authoritative(driver_peer_id)
	global_position = restored_position
	global_rotation_degrees = restored_rotation_degrees
	operating_context = context_value as OperatingContext
	_crowd_proximity_active = bool(value.get("crowd_proximity_active", false))
	_motion_model.reset()
	velocity = Vector3.ZERO
	_replicated_target_transform = global_transform
	_has_received_transform = true
	_broadcast_driver_state()
	return OK


func _allocate_transaction_id() -> int:
	var transaction_id: int = _next_transaction_id
	_next_transaction_id += 1
	return transaction_id


func _has_connected_multiplayer_peer() -> bool:
	if not multiplayer.has_multiplayer_peer():
		return false
	var peer: MultiplayerPeer = multiplayer.multiplayer_peer
	return (
		peer != null
		and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED
	)


func _can_assign_driver(peer_id: int, request_position: Vector3) -> bool:
	if (
		peer_id <= 0
		or has_driver()
		or not request_position.is_finite()
		or driver_anchor == null
	):
		return false
	if (
		multiplayer.has_multiplayer_peer()
		and multiplayer.is_server()
		and peer_id != 1
		and not multiplayer.get_peers().has(peer_id)
	):
		return false
	return (
		request_position.distance_to(driver_anchor.global_position)
		<= definition.driver_interaction_distance_m
	)


func _assign_driver_authoritative(peer_id: int) -> void:
	var previous_peer_id: int = driver_peer_id
	driver_peer_id = peer_id
	_state_revision += 1
	_last_applied_state_revision = _state_revision
	_authoritative_throttle = 0.0
	_authoritative_steering = 0.0
	_authoritative_brake = true
	_authoritative_input_age_s = definition.input_timeout_s + 1.0
	_last_input_sequence_by_peer.erase(peer_id)
	driver_changed.emit(previous_peer_id, driver_peer_id)
	_broadcast_driver_state()


func _release_driver_authoritative(peer_id: int) -> bool:
	if driver_peer_id != peer_id:
		return false
	var previous_peer_id: int = driver_peer_id
	driver_peer_id = 0
	_state_revision += 1
	_last_applied_state_revision = _state_revision
	_authoritative_throttle = 0.0
	_authoritative_steering = 0.0
	_authoritative_brake = true
	_authoritative_input_age_s = definition.input_timeout_s + 1.0
	_last_input_sequence_by_peer.erase(peer_id)
	if peer_id == local_peer_id():
		_unmount_local_player()
	driver_changed.emit(previous_peer_id, driver_peer_id)
	_broadcast_driver_state()
	return true


func _mount_local_player(player: Node) -> bool:
	if (
		player == null
		or not is_instance_valid(player)
		or not player.has_method(&"mount_utility_cart")
		or driver_anchor == null
		or exit_marker == null
	):
		return false
	var mount_result: Variant = player.call(
		&"mount_utility_cart",
		self,
		driver_anchor,
		exit_marker.global_transform
	)
	if typeof(mount_result) == TYPE_BOOL and not bool(mount_result):
		return false
	_local_driver_player = player
	_input_send_elapsed_s = 1.0 / definition.input_send_rate_hz
	return true


func _unmount_local_player() -> void:
	var player: Node = _local_driver_player
	_local_driver_player = null
	_local_throttle = 0.0
	_local_steering = 0.0
	_local_brake = true
	if (
		player != null
		and is_instance_valid(player)
		and player.has_method(&"unmount_utility_cart")
	):
		player.call(&"unmount_utility_cart")


func _update_local_driver_input(delta: float) -> void:
	if not is_local_driver():
		return
	if automatic_input_sampling:
		_local_throttle = (
			_input_action_strength(&"move_forward")
			- _input_action_strength(&"move_back")
		)
		_local_steering = (
			_input_action_strength(&"move_right")
			- _input_action_strength(&"move_left")
		)
		_local_brake = (
			InputMap.has_action(&"jump")
			and Input.is_action_pressed(&"jump")
		)
	if is_host_authority():
		_apply_authoritative_driver_input(
			local_peer_id(),
			_local_throttle,
			_local_steering,
			_local_brake
		)
		return
	if not _has_connected_multiplayer_peer():
		return
	_input_send_elapsed_s += delta
	var send_interval_s: float = 1.0 / definition.input_send_rate_hz
	if _input_send_elapsed_s < send_interval_s:
		return
	_input_send_elapsed_s = fmod(_input_send_elapsed_s, send_interval_s)
	var sequence: int = _next_input_sequence
	_next_input_sequence += 1
	_submit_driver_input.rpc_id(
		1,
		sequence,
		_local_throttle,
		_local_steering,
		_local_brake
	)


func _input_action_strength(action: StringName) -> float:
	return Input.get_action_strength(action) if InputMap.has_action(action) else 0.0


func _apply_authoritative_driver_input(
	peer_id: int,
	throttle: float,
	steering: float,
	brake: bool
) -> void:
	if driver_peer_id != peer_id:
		return
	_authoritative_throttle = clampf(throttle, -1.0, 1.0)
	_authoritative_steering = clampf(steering, -1.0, 1.0)
	_authoritative_brake = brake
	_authoritative_input_age_s = 0.0


func _simulate_authoritative_command(delta: float) -> void:
	var obstacle_detected: bool = _has_safety_brake_obstacle()
	if obstacle_detected != _safety_brake_active:
		_safety_brake_active = obstacle_detected
		safety_brake_changed.emit(_safety_brake_active)
	var input_timed_out: bool = _authoritative_input_age_s > definition.input_timeout_s
	var service_brake: bool = (
		_authoritative_brake
		or input_timed_out
		or not has_driver()
	)
	var crowd_limited: bool = _crowd_proximity_active or obstacle_detected
	var forward_limit_mps: float = _forward_speed_limit_mps(crowd_limited)
	_motion_model.step(
		_authoritative_throttle if has_driver() else 0.0,
		service_brake,
		obstacle_detected,
		forward_limit_mps,
		delta
	)
	var steering_delta: float = _motion_model.steering_delta_rad(
		_authoritative_steering if has_driver() else 0.0,
		delta
	)
	if not is_zero_approx(steering_delta):
		rotate_y(steering_delta)


func _move_authoritative_body(delta: float) -> void:
	var forward: Vector3 = -global_transform.basis.x
	forward.y = 0.0
	forward = forward.normalized()
	velocity.x = forward.x * _motion_model.speed_mps
	velocity.z = forward.z * _motion_model.speed_mps
	if not is_on_floor():
		velocity.y -= _gravity_mps2 * delta
	elif velocity.y < 0.0:
		velocity.y = 0.0
	move_and_slide()
	_motion_model.synchronize_speed(
		velocity.dot(forward),
		_forward_speed_limit_mps(_crowd_proximity_active or _safety_brake_active)
	)


func _forward_speed_limit_mps(crowd_limited: bool) -> float:
	if crowd_limited:
		return definition.crowd_max_speed_mps
	if operating_context == OperatingContext.PUBLIC_ZONE:
		return definition.public_zone_max_speed_mps
	return definition.service_road_max_speed_mps


func _has_safety_brake_obstacle() -> bool:
	if _safety_brake_sensor == null or not _safety_brake_sensor.monitoring:
		return false
	for body: Node3D in _safety_brake_sensor.get_overlapping_bodies():
		if body == self or body.is_in_group(&"utility_cart_safety_ignore"):
			continue
		if _local_driver_player != null and body == _local_driver_player:
			continue
		if body is CharacterBody3D:
			return true
	return false


func _replicate_authoritative_transform(delta: float) -> void:
	if (
		not _has_connected_multiplayer_peer()
		or not multiplayer.is_server()
		or multiplayer.get_peers().is_empty()
	):
		return
	_transform_replication_elapsed_s += delta
	var replication_interval_s: float = 1.0 / definition.transform_replication_rate_hz
	if _transform_replication_elapsed_s < replication_interval_s:
		return
	_transform_replication_elapsed_s = fmod(
		_transform_replication_elapsed_s,
		replication_interval_s
	)
	var sequence: int = _next_transform_sequence
	_next_transform_sequence += 1
	_apply_replicated_transform.rpc(global_transform, _motion_model.speed_mps, sequence)


func _interpolate_replicated_transform(delta: float) -> void:
	if not _has_received_transform:
		return
	var weight: float = 1.0 - exp(-definition.interpolation_speed * maxf(delta, 0.0))
	global_transform = global_transform.interpolate_with(
		_replicated_target_transform,
		clampf(weight, 0.0, 1.0)
	)


func _broadcast_driver_state() -> void:
	if (
		_has_connected_multiplayer_peer()
		and multiplayer.is_server()
		and not multiplayer.get_peers().is_empty()
	):
		_apply_driver_state.rpc(
			driver_peer_id,
			_state_revision,
			operating_context,
			_crowd_proximity_active
		)


func _apply_driver_state_values(
	peer_id: int,
	revision: int,
	context_value: int,
	crowd_proximity_value: bool
) -> void:
	if revision < _last_applied_state_revision:
		return
	var previous_peer_id: int = driver_peer_id
	_last_applied_state_revision = revision
	driver_peer_id = max(peer_id, 0)
	operating_context = clampi(
		context_value,
		OperatingContext.SERVICE_ROAD,
		OperatingContext.PUBLIC_ZONE
	) as OperatingContext
	_crowd_proximity_active = crowd_proximity_value
	if previous_peer_id == local_peer_id() and driver_peer_id != local_peer_id():
		_unmount_local_player()
	if previous_peer_id != driver_peer_id:
		driver_changed.emit(previous_peer_id, driver_peer_id)


func _clear_pending_local_intent() -> void:
	_pending_local_transaction_id = 0
	_pending_local_entering = false
	_pending_local_player = null


func _is_transform_finite(value: Transform3D) -> bool:
	return (
		value.origin.is_finite()
		and value.basis.x.is_finite()
		and value.basis.y.is_finite()
		and value.basis.z.is_finite()
	)


func _is_vector3_array(value: Variant) -> bool:
	return typeof(value) == TYPE_ARRAY and (value as Array).size() == 3


func _array_to_vector3(value: Array) -> Vector3:
	return Vector3(float(value[0]), float(value[1]), float(value[2]))


func _accept_transaction(peer_id: int, transaction_id: int) -> bool:
	if peer_id <= 0 or transaction_id <= 0:
		return false
	var previous_transaction_id: int = _last_transaction_by_peer.get(peer_id, 0)
	if transaction_id <= previous_transaction_id:
		return false
	_last_transaction_by_peer[peer_id] = transaction_id
	return true


func _send_driver_intent_ack(
	peer_id: int,
	transaction_id: int,
	accepted: bool,
	entering: bool
) -> void:
	if (
		peer_id <= 1
		or not _has_connected_multiplayer_peer()
		or not multiplayer.is_server()
		or not multiplayer.get_peers().has(peer_id)
	):
		return
	_apply_driver_intent_ack.rpc_id(
		peer_id,
		peer_id,
		transaction_id,
		accepted,
		entering,
		driver_peer_id,
		_state_revision,
		operating_context,
		_crowd_proximity_active
	)


func _on_network_peer_connected(peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	_apply_authoritative_snapshot.rpc_id(
		peer_id,
		driver_peer_id,
		_state_revision,
		operating_context,
		_crowd_proximity_active,
		global_transform,
		_motion_model.speed_mps
	)


func _on_network_peer_disconnected(peer_id: int) -> void:
	_last_transaction_by_peer.erase(peer_id)
	_last_input_sequence_by_peer.erase(peer_id)
	if is_host_authority() and driver_peer_id == peer_id:
		_release_driver_authoritative(peer_id)


func _on_server_disconnected() -> void:
	var previous_peer_id: int = driver_peer_id
	driver_peer_id = 0
	_last_applied_state_revision = -1
	_clear_pending_local_intent()
	_unmount_local_player()
	_motion_model.reset()
	velocity = Vector3.ZERO
	if previous_peer_id != 0:
		driver_changed.emit(previous_peer_id, 0)


@rpc("any_peer", "call_remote", "reliable", 8)
func _request_driver_intent(transaction_id: int, request_position: Vector3) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	var accepted: bool = _accept_transaction(sender_id, transaction_id)
	if accepted:
		accepted = _can_assign_driver(sender_id, request_position)
	if accepted:
		_assign_driver_authoritative(sender_id)
	_send_driver_intent_ack(sender_id, transaction_id, accepted, true)


@rpc("any_peer", "call_remote", "reliable", 8)
func _request_exit_driver_intent(transaction_id: int) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	var accepted: bool = _accept_transaction(sender_id, transaction_id)
	if accepted:
		accepted = _release_driver_authoritative(sender_id)
	_send_driver_intent_ack(sender_id, transaction_id, accepted, false)


@rpc("authority", "call_remote", "reliable", 8)
func _apply_driver_intent_ack(
	peer_id: int,
	transaction_id: int,
	accepted: bool,
	entering: bool,
	authoritative_driver_peer_id: int,
	revision: int,
	context_value: int,
	crowd_proximity_value: bool
) -> void:
	_apply_driver_state_values(
		authoritative_driver_peer_id,
		revision,
		context_value,
		crowd_proximity_value
	)
	if (
		peer_id != local_peer_id()
		or transaction_id != _pending_local_transaction_id
		or entering != _pending_local_entering
	):
		return
	var pending_player: Node = _pending_local_player
	_clear_pending_local_intent()
	var local_mount_succeeded: bool = true
	if accepted and entering:
		local_mount_succeeded = (
			driver_peer_id == local_peer_id()
			and _mount_local_player(pending_player)
		)
	elif accepted:
		_unmount_local_player()
	driver_request_resolved.emit(peer_id, transaction_id, accepted, entering)
	if accepted and entering and not local_mount_succeeded:
		request_exit_driver(local_peer_id())


@rpc("authority", "call_remote", "reliable", 8)
func _apply_driver_state(
	peer_id: int,
	revision: int,
	context_value: int,
	crowd_proximity_value: bool
) -> void:
	_apply_driver_state_values(
		peer_id,
		revision,
		context_value,
		crowd_proximity_value
	)


@rpc("authority", "call_remote", "reliable", 8)
func _apply_authoritative_snapshot(
	peer_id: int,
	revision: int,
	context_value: int,
	crowd_proximity_value: bool,
	transform_value: Transform3D,
	speed_value: float
) -> void:
	_apply_driver_state_values(
		peer_id,
		revision,
		context_value,
		crowd_proximity_value
	)
	if not _is_transform_finite(transform_value) or not is_finite(speed_value):
		return
	_replicated_target_transform = transform_value
	global_transform = transform_value
	_has_received_transform = true
	_motion_model.synchronize_speed(speed_value, definition.service_road_max_speed_mps)


@rpc("any_peer", "call_remote", "unreliable_ordered", 9)
func _submit_driver_input(
	sequence: int,
	throttle: float,
	steering: float,
	brake: bool
) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if (
		sender_id != driver_peer_id
		or sequence <= 0
		or not is_finite(throttle)
		or not is_finite(steering)
		or absf(throttle) > 1.001
		or absf(steering) > 1.001
	):
		return
	var previous_sequence: int = _last_input_sequence_by_peer.get(sender_id, 0)
	if sequence <= previous_sequence:
		return
	_last_input_sequence_by_peer[sender_id] = sequence
	_apply_authoritative_driver_input(sender_id, throttle, steering, brake)


@rpc("authority", "call_remote", "unreliable_ordered", 10)
func _apply_replicated_transform(
	transform_value: Transform3D,
	speed_value: float,
	sequence: int
) -> void:
	if (
		sequence <= _last_transform_sequence
		or not _is_transform_finite(transform_value)
		or not is_finite(speed_value)
	):
		return
	_last_transform_sequence = sequence
	_replicated_target_transform = transform_value
	if (
		not _has_received_transform
		or global_position.distance_to(transform_value.origin)
		> definition.network_snap_distance_m
	):
		global_transform = transform_value
	_has_received_transform = true
	_motion_model.synchronize_speed(speed_value, definition.service_road_max_speed_mps)
