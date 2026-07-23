class_name ParkTrashBin
extends Node3D


signal fill_changed(previous: int, current: int)

const CAPACITY_UNITS: int = 30
const COVERAGE_DISTANCE_M: float = 20.0

var fill_units: int = 0
var _next_transaction_id: int = 1
var _last_transaction_by_peer: Dictionary[int, int] = {}


func _ready() -> void:
	add_to_group(&"park_trash_bin")
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	_update_label()


func can_accept_litter(from_world_position: Vector3) -> bool:
	return (
		fill_units < CAPACITY_UNITS
		and from_world_position.is_finite()
		and global_position.distance_to(from_world_position) <= COVERAGE_DISTANCE_M
	)


func try_dispose_litter(from_world_position: Vector3, units: int = 1) -> bool:
	if (
		units <= 0
		or not _is_authority()
		or not can_accept_litter(from_world_position)
		or fill_units + units > CAPACITY_UNITS
	):
		return false
	_set_fill_authoritative(fill_units + units)
	return true


func needs_emptying() -> bool:
	return fill_units >= ceili(float(CAPACITY_UNITS) * 0.8)


func request_empty() -> bool:
	if fill_units <= 0:
		return false
	if _is_authority():
		return empty_authoritative()
	var transaction_id: int = _next_transaction_id
	_next_transaction_id += 1
	_request_empty.rpc_id(1, transaction_id)
	return true


func empty_authoritative() -> bool:
	if not _is_authority() or fill_units <= 0:
		return false
	_set_fill_authoritative(0)
	return true


func capture_persistent_state() -> Dictionary:
	return {"fill_units": fill_units}


func restore_persistent_state(value: Dictionary) -> Error:
	var fill_value: Variant = value.get("fill_units")
	if typeof(fill_value) != TYPE_INT:
		return ERR_INVALID_DATA
	var next_fill: int = fill_value as int
	if next_fill < 0 or next_fill > CAPACITY_UNITS:
		return ERR_INVALID_DATA
	var previous: int = fill_units
	fill_units = next_fill
	_update_label()
	if previous != fill_units:
		fill_changed.emit(previous, fill_units)
	return OK


func _set_fill_authoritative(next_fill: int) -> void:
	var previous: int = fill_units
	fill_units = clampi(next_fill, 0, CAPACITY_UNITS)
	_update_label()
	if previous == fill_units:
		return
	fill_changed.emit(previous, fill_units)
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		_apply_fill.rpc(fill_units)


func _update_label() -> void:
	var label := get_node_or_null("StatusLabel") as Label3D
	if label != null:
		label.text = "BIN %d/%d" % [fill_units, CAPACITY_UNITS]
		label.modulate = (
			Color(1.0, 0.38, 0.18)
			if fill_units >= CAPACITY_UNITS
			else Color(0.45, 0.95, 0.68)
		)


func _is_authority() -> bool:
	return not multiplayer.has_multiplayer_peer() or multiplayer.is_server()


func _is_remote_peer_near(peer_id: int) -> bool:
	var replicator := get_tree().get_first_node_in_group(
		&"remote_player_replicator"
	) as RemotePlayerReplicator
	return replicator != null and replicator.is_peer_within(peer_id, global_position, 3.0)


func _on_peer_disconnected(peer_id: int) -> void:
	_last_transaction_by_peer.erase(peer_id)


@rpc("any_peer", "call_remote", "reliable", 19)
func _request_empty(transaction_id: int) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	var previous_transaction: int = _last_transaction_by_peer.get(sender_id, 0)
	if sender_id <= 1 or transaction_id <= previous_transaction:
		return
	_last_transaction_by_peer[sender_id] = transaction_id
	if _is_remote_peer_near(sender_id):
		empty_authoritative()


@rpc("authority", "call_remote", "reliable", 19)
func _apply_fill(next_fill: int) -> void:
	if multiplayer.is_server() or next_fill < 0 or next_fill > CAPACITY_UNITS:
		return
	var previous: int = fill_units
	fill_units = next_fill
	_update_label()
	if previous != fill_units:
		fill_changed.emit(previous, fill_units)
