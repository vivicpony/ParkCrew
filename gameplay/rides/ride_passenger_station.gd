class_name RidePassengerStation
extends Interactable3D


@export var ride_path: NodePath
@export var motion_anchor_path: NodePath
@export var exit_marker_path: NodePath
@export var seat_offset: Vector3
@export var seat_yaw_degrees: float = 0.0
@export_range(0.1, 4.0, 0.05) var player_seat_spacing_m: float = 0.65
@export_range(0.5, 8.0, 0.5) var request_timeout_s: float = 3.0

@onready var _ride: RideStateMachine = get_node(ride_path) as RideStateMachine
@onready var _motion_anchor: Node3D = get_node(motion_anchor_path) as Node3D
@onready var _exit_marker: Node3D = get_node(exit_marker_path) as Node3D

var _pending_player: PlayerController
var _pending_deadline_msec: int = 0


func _ready() -> void:
	_ride.player_boarding_result.connect(_on_player_boarding_result)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func _process(_delta: float) -> void:
	if _pending_player == null:
		return
	if (
		not is_instance_valid(_pending_player)
		or Time.get_ticks_msec() >= _pending_deadline_msec
	):
		_ride.request_cancel_player_boarding()
		_clear_pending_request()


func _exit_tree() -> void:
	if _ride != null and _ride.player_boarding_result.is_connected(_on_player_boarding_result):
		_ride.player_boarding_result.disconnect(_on_player_boarding_result)
	if multiplayer.server_disconnected.is_connected(_on_server_disconnected):
		multiplayer.server_disconnected.disconnect(_on_server_disconnected)
	_clear_pending_request()


func can_interact(interactor: Node) -> bool:
	return (
		interactor is PlayerController
		and _pending_player == null
		and is_instance_valid(_ride)
		and is_instance_valid(_motion_anchor)
		and is_instance_valid(_exit_marker)
		and not (interactor as PlayerController).is_ride_passenger()
		and _ride.current_state == RideStateMachine.State.LOADING
	)


func interaction_prompt(_interactor: Node) -> String:
	return "[E] Ride as passenger"


func interact(interactor: Node) -> bool:
	if not can_interact(interactor):
		return false
	var player := interactor as PlayerController
	if multiplayer.has_multiplayer_peer() and not multiplayer.is_server():
		_pending_player = player
		_pending_deadline_msec = (
			Time.get_ticks_msec() + int(request_timeout_s * 1000.0)
		)
		if not _ride.request_player_boarding():
			_clear_pending_request()
			return false
		return true
	if not _ride.request_player_boarding():
		return false
	var boarded: bool = _board_player(
		player,
		_ride.seat_index_for_peer(multiplayer.get_unique_id())
	)
	if not boarded:
		_ride.request_cancel_player_boarding()
	return boarded


func _board_player(player: PlayerController, seat_index: int) -> bool:
	var authored_seat_anchor: Node3D = _ride.seat_anchor_for_index(seat_index)
	var boarded: bool = player.board_ride(
		_ride,
		authored_seat_anchor if authored_seat_anchor != null else _motion_anchor,
		Transform3D.IDENTITY if authored_seat_anchor != null else seat_local_transform(seat_index),
		_exit_marker.global_transform
	)
	if not boarded:
		return false
	interaction_completed.emit(player)
	return true


func ride() -> RideStateMachine:
	return _ride


func seat_local_transform(seat_index: int) -> Transform3D:
	var resolved_offset: Vector3 = seat_offset
	resolved_offset.x += _lateral_offset_for_seat(seat_index)
	return Transform3D(
		Basis.from_euler(Vector3(0.0, deg_to_rad(seat_yaw_degrees), 0.0)),
		resolved_offset
	)


func seat_global_transform(seat_index: int) -> Transform3D:
	var authored_seat_anchor: Node3D = _ride.seat_anchor_for_index(seat_index)
	if authored_seat_anchor != null:
		return authored_seat_anchor.global_transform
	if not is_instance_valid(_motion_anchor):
		return global_transform
	return _motion_anchor.global_transform * seat_local_transform(seat_index)


func exit_global_transform() -> Transform3D:
	if not is_instance_valid(_exit_marker):
		return global_transform
	return _exit_marker.global_transform


func _lateral_offset_for_seat(seat_index: int) -> float:
	if seat_index <= 0:
		return 0.0
	if seat_index == 1:
		return -player_seat_spacing_m
	return float(seat_index - 1) * player_seat_spacing_m


func _on_player_boarding_result(peer_id: int, accepted: bool, seat_index: int) -> void:
	if peer_id != multiplayer.get_unique_id() or _pending_player == null:
		return
	var player: PlayerController = _pending_player
	_clear_pending_request()
	if accepted and is_instance_valid(player):
		if not _board_player(player, seat_index):
			_ride.request_cancel_player_boarding()
	elif accepted:
		_ride.request_cancel_player_boarding()


func _clear_pending_request() -> void:
	_pending_player = null
	_pending_deadline_msec = 0


func _on_server_disconnected() -> void:
	_clear_pending_request()
