class_name RemotePlayerReplicator
extends Node


@export var local_player_path: NodePath
@export var avatar_parent_path: NodePath
@export var avatar_scene: PackedScene
@export_range(5.0, 30.0, 1.0) var send_rate_hz: float = 30.0
@export_range(5.0, 30.0, 0.5) var max_valid_speed_mps: float = 12.0
@export var map_half_extents: Vector2 = Vector2(62.0, 47.0)
@export var ride_paths: Array[NodePath] = []
@export_range(0.5, 3.0, 0.1) var passenger_transfer_grace_s: float = 1.5

@onready var _local_player: PlayerController = get_node(local_player_path) as PlayerController
@onready var _avatar_parent: Node3D = get_node(avatar_parent_path) as Node3D

var _send_elapsed_s: float = 0.0
var _avatars: Dictionary[int, RemotePlayerAvatar] = {}
var _authoritative_transforms: Dictionary[int, Dictionary] = {}
var _rides: Array[RideStateMachine] = []
var _passenger_transfer_grants: Dictionary[int, Dictionary] = {}


func _ready() -> void:
	assert(avatar_scene != null, "RemotePlayerReplicator requires an avatar scene")
	add_to_group(&"remote_player_replicator")
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	for ride_path: NodePath in ride_paths:
		var ride := get_node(ride_path) as RideStateMachine
		_rides.append(ride)
		ride.player_boarded.connect(_on_ride_player_boarded.bind(ride))
		ride.passengers_released.connect(_on_ride_passengers_released.bind(ride))


func _exit_tree() -> void:
	for ride: RideStateMachine in _rides:
		if ride == null:
			continue
		var boarded_callback: Callable = _on_ride_player_boarded.bind(ride)
		if ride.player_boarded.is_connected(boarded_callback):
			ride.player_boarded.disconnect(boarded_callback)
		var released_callback: Callable = _on_ride_passengers_released.bind(ride)
		if ride.passengers_released.is_connected(released_callback):
			ride.passengers_released.disconnect(released_callback)


func _physics_process(delta: float) -> void:
	if (
		not multiplayer.has_multiplayer_peer()
		or multiplayer.multiplayer_peer.get_connection_status()
		!= MultiplayerPeer.CONNECTION_CONNECTED
	):
		return
	_send_elapsed_s += delta
	if _send_elapsed_s < 1.0 / send_rate_hz:
		return
	_send_elapsed_s = 0.0
	var local_position: Vector3 = _local_player.global_position
	var local_yaw: float = _local_player.global_rotation.y
	if multiplayer.is_server():
		_accept_authoritative_transform(1, local_position, local_yaw)
		if not multiplayer.get_peers().is_empty():
			_apply_remote_transform.rpc(1, local_position, local_yaw)
	else:
		_submit_local_transform.rpc_id(1, local_position, local_yaw)


func remote_avatar_count() -> int:
	return _avatars.size()


func has_remote_peer(peer_id: int) -> bool:
	return _avatars.has(peer_id)


func authoritative_peer_count_near(position_value: Vector3, radius_m: float) -> int:
	var count: int = 0
	for peer_id: int in _authoritative_transforms:
		if peer_id == multiplayer.get_unique_id():
			continue
		var state: Dictionary = _authoritative_transforms[peer_id]
		if (state["position"] as Vector3).distance_to(position_value) <= radius_m:
			count += 1
	return count


func authoritative_position_for_peer(peer_id: int) -> Vector3:
	var state: Dictionary = _authoritative_transforms.get(peer_id, {})
	return state.get("position", Vector3.INF) as Vector3


func is_peer_within(peer_id: int, position_value: Vector3, radius_m: float) -> bool:
	var peer_position: Vector3 = authoritative_position_for_peer(peer_id)
	return peer_position.is_finite() and peer_position.distance_to(position_value) <= radius_m


func place_peer_authoritatively(
	peer_id: int,
	position_value: Vector3,
	yaw: float = 0.0
) -> bool:
	if (
		not multiplayer.is_server()
		or peer_id <= 1
		or not multiplayer.get_peers().has(peer_id)
		or not position_value.is_finite()
		or not is_finite(yaw)
		or absf(position_value.x) > map_half_extents.x
		or absf(position_value.z) > map_half_extents.y
		or position_value.y < -2.0
		or position_value.y > 20.0
	):
		return false
	_accept_authoritative_transform(peer_id, position_value, yaw)
	_apply_remote_transform.rpc(peer_id, position_value, yaw)
	_apply_authoritative_correction.rpc_id(peer_id, position_value, yaw)
	return true


func _accept_authoritative_transform(peer_id: int, position_value: Vector3, yaw: float) -> void:
	_authoritative_transforms[peer_id] = {
		"position": position_value,
		"yaw": yaw,
		"received_msec": Time.get_ticks_msec(),
	}
	_apply_avatar_transform(peer_id, position_value, yaw)


func _validate_client_transform(peer_id: int, position_value: Vector3, yaw: float) -> bool:
	if (
		not position_value.is_finite()
		or not is_finite(yaw)
		or absf(position_value.x) > map_half_extents.x
		or absf(position_value.z) > map_half_extents.y
		or position_value.y < -2.0
		or position_value.y > 20.0
	):
		return false
	var now_msec: int = Time.get_ticks_msec()
	if _consume_transfer_grant_if_matched(peer_id, position_value, now_msec):
		return true
	if not _authoritative_transforms.has(peer_id):
		return true
	var previous: Dictionary = _authoritative_transforms[peer_id]
	var elapsed_s: float = maxf(
		float(now_msec - int(previous["received_msec"])) / 1000.0,
		0.001
	)
	var allowed_distance: float = max_valid_speed_mps * elapsed_s + 1.25
	if (previous["position"] as Vector3).distance_to(position_value) <= allowed_distance:
		return true
	return false


func _consume_transfer_grant_if_matched(
	peer_id: int,
	position_value: Vector3,
	now_msec: int
) -> bool:
	var grant: Dictionary = _passenger_transfer_grants.get(peer_id, {})
	if grant.is_empty():
		return false
	if int(grant.get("expires_msec", 0)) < now_msec:
		_passenger_transfer_grants.erase(peer_id)
		return false
	var target_position: Vector3 = grant.get("target_position", Vector3.INF) as Vector3
	var radius_m: float = maxf(float(grant.get("radius_m", 0.0)), 0.0)
	if not target_position.is_finite() or position_value.distance_to(target_position) > radius_m:
		return false
	_passenger_transfer_grants.erase(peer_id)
	return true


func _apply_avatar_transform(peer_id: int, position_value: Vector3, yaw: float) -> void:
	if peer_id == multiplayer.get_unique_id():
		return
	var avatar: RemotePlayerAvatar = _avatars.get(peer_id)
	if avatar == null:
		avatar = avatar_scene.instantiate() as RemotePlayerAvatar
		avatar.name = "Peer%d" % peer_id
		avatar.peer_id = peer_id
		_avatar_parent.add_child(avatar)
		_avatars[peer_id] = avatar
		avatar.set_target(position_value, yaw, true)
		return
	avatar.set_target(position_value, yaw)


func _on_peer_connected(peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	for known_peer_value: Variant in _authoritative_transforms:
		var known_peer: int = int(known_peer_value)
		var state: Dictionary = _authoritative_transforms[known_peer]
		_apply_remote_transform.rpc_id(
			peer_id,
			known_peer,
			state["position"] as Vector3,
			float(state["yaw"])
		)


func _on_peer_disconnected(peer_id: int) -> void:
	_authoritative_transforms.erase(peer_id)
	_passenger_transfer_grants.erase(peer_id)
	var avatar: RemotePlayerAvatar = _avatars.get(peer_id)
	if avatar != null:
		avatar.queue_free()
	_avatars.erase(peer_id)
	if multiplayer.is_server() and not multiplayer.get_peers().is_empty():
		_remove_remote_avatar.rpc(peer_id)


func _on_ride_player_boarded(peer_id: int, ride: RideStateMachine) -> void:
	if multiplayer.is_server() and peer_id > 1:
		var station: RidePassengerStation = _passenger_station_for_ride(ride)
		if station != null:
			_authorize_passenger_transfer(
				peer_id,
				station.seat_global_transform(ride.seat_index_for_peer(peer_id)).origin,
				1.75
			)


func _on_ride_passengers_released(
	peer_ids: Array[int],
	ride: RideStateMachine
) -> void:
	if not multiplayer.is_server():
		return
	var station: RidePassengerStation = _passenger_station_for_ride(ride)
	if station == null:
		return
	for peer_id: int in peer_ids:
		if peer_id > 1:
			_authorize_passenger_transfer(
				peer_id,
				station.exit_global_transform().origin,
				1.75
			)


func _authorize_passenger_transfer(
	peer_id: int,
	target_position: Vector3,
	radius_m: float
) -> void:
	if not target_position.is_finite():
		return
	_passenger_transfer_grants[peer_id] = {
		"target_position": target_position,
		"radius_m": maxf(radius_m, 0.25),
		"expires_msec": (
			Time.get_ticks_msec() + int(passenger_transfer_grace_s * 1000.0)
		),
	}


func _passenger_station_for_ride(ride: RideStateMachine) -> RidePassengerStation:
	if ride == null or not is_instance_valid(ride):
		return null
	return ride.get_node_or_null("PassengerStation") as RidePassengerStation


@rpc("any_peer", "call_remote", "unreliable_ordered", 5)
func _submit_local_transform(position_value: Vector3, yaw: float) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id <= 1:
		return
	if not _validate_client_transform(sender_id, position_value, yaw):
		_send_authoritative_correction(sender_id)
		return
	_accept_authoritative_transform(sender_id, position_value, yaw)
	_apply_remote_transform.rpc(sender_id, position_value, yaw)


func _send_authoritative_correction(peer_id: int) -> void:
	var state: Dictionary = _authoritative_transforms.get(peer_id, {})
	if state.is_empty():
		return
	_apply_authoritative_correction.rpc_id(
		peer_id,
		state["position"] as Vector3,
		float(state["yaw"])
	)


@rpc("authority", "call_remote", "unreliable_ordered", 5)
func _apply_remote_transform(peer_id: int, position_value: Vector3, yaw: float) -> void:
	if not position_value.is_finite() or not is_finite(yaw):
		return
	_authoritative_transforms[peer_id] = {
		"position": position_value,
		"yaw": yaw,
		"received_msec": Time.get_ticks_msec(),
	}
	_apply_avatar_transform(peer_id, position_value, yaw)


@rpc("authority", "call_remote", "reliable", 5)
func _apply_authoritative_correction(position_value: Vector3, yaw: float) -> void:
	if not position_value.is_finite() or not is_finite(yaw):
		return
	_authoritative_transforms[multiplayer.get_unique_id()] = {
		"position": position_value,
		"yaw": yaw,
		"received_msec": Time.get_ticks_msec(),
	}
	if not _local_player.is_ride_passenger():
		_local_player.global_position = position_value
		_local_player.global_rotation.y = yaw


@rpc("authority", "call_remote", "reliable", 5)
func _remove_remote_avatar(peer_id: int) -> void:
	_authoritative_transforms.erase(peer_id)
	var avatar: RemotePlayerAvatar = _avatars.get(peer_id)
	if avatar != null:
		avatar.queue_free()
	_avatars.erase(peer_id)
