class_name ParkOperationsReplicator
extends Node


const CROWD_RPC_CHANNEL: int = 12
const SEMANTIC_RPC_CHANNEL: int = 13
const RELIABLE_RPC_CHANNEL: int = 14

@export var crowd_path: NodePath
@export var drink_kiosk_path: NodePath
@export var toilet_block_path: NodePath
@export var staff_paths: Array[NodePath] = []
@export_range(1.0, 30.0, 1.0) var crowd_snapshot_rate_hz: float = 10.0
@export_range(0.5, 10.0, 0.5) var semantic_snapshot_rate_hz: float = 2.0

@onready var _crowd: GuestCrowdSimulator = get_node(crowd_path) as GuestCrowdSimulator
@onready var _drink_kiosk: DrinkKiosk = get_node(drink_kiosk_path) as DrinkKiosk
@onready var _toilet_block: ToiletBlock = get_node(toilet_block_path) as ToiletBlock

var _staff: Array[StaffMember] = []
var _crowd_send_accumulator_s: float = 0.0
var _semantic_send_accumulator_s: float = 0.0
var _crowd_sequence: int = 0
var _semantic_sequence: int = 0
var _full_snapshot_revision: int = 0
var _last_applied_crowd_sequence: int = -1
var _last_applied_semantic_sequence: int = -1
var _last_applied_full_revision: int = -1
var _received_crowd_snapshot_count: int = 0
var _client_replica_mode: bool = false


func _ready() -> void:
	assert(_crowd != null, "ParkOperationsReplicator requires GuestCrowdSimulator")
	assert(_drink_kiosk != null, "ParkOperationsReplicator requires DrinkKiosk")
	assert(_toilet_block != null, "ParkOperationsReplicator requires ToiletBlock")
	for staff_path: NodePath in staff_paths:
		var staff_member := get_node(staff_path) as StaffMember
		assert(staff_member != null, "Operations staff path must resolve to StaffMember")
		_staff.append(staff_member)
	assert(_staff.size() == 3, "Gate 1 operations replication requires three staff members")
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func _process(delta: float) -> void:
	_set_client_replica_mode(_should_run_as_client_replica())
	if (
		not multiplayer.has_multiplayer_peer()
		or not multiplayer.is_server()
		or multiplayer.get_peers().is_empty()
	):
		_crowd_send_accumulator_s = 0.0
		_semantic_send_accumulator_s = 0.0
		return
	_crowd_send_accumulator_s += minf(delta, 0.25)
	_semantic_send_accumulator_s += minf(delta, 0.25)
	var crowd_interval_s: float = 1.0 / crowd_snapshot_rate_hz
	if _crowd_send_accumulator_s >= crowd_interval_s:
		_crowd_send_accumulator_s = fmod(_crowd_send_accumulator_s, crowd_interval_s)
		_crowd_sequence += 1
		_apply_crowd_snapshot.rpc(_crowd_sequence, _crowd.capture_runtime_snapshot())
	var semantic_interval_s: float = 1.0 / semantic_snapshot_rate_hz
	if _semantic_send_accumulator_s >= semantic_interval_s:
		_semantic_send_accumulator_s = fmod(
			_semantic_send_accumulator_s,
			semantic_interval_s
		)
		_semantic_sequence += 1
		_apply_semantic_snapshot.rpc(_semantic_sequence, _capture_semantic_snapshot())


func is_client_replica() -> bool:
	return _client_replica_mode


func received_crowd_snapshot_count() -> int:
	return _received_crowd_snapshot_count


func convergence_signature() -> Dictionary:
	var destination_checksum: int = 0
	for guest_id: int in _crowd.guest_count:
		destination_checksum += (
			(guest_id + 1) * (int(_crowd.guest_destination(guest_id)) + 1)
		)
	var duty_mask: int = 0
	var activity_checksum: int = 0
	var completed_staff_tasks: int = 0
	for index: int in _staff.size():
		var staff_member: StaffMember = _staff[index]
		if staff_member.is_on_duty():
			duty_mask |= 1 << index
		activity_checksum += (index + 1) * (int(staff_member.current_activity) + 1)
		completed_staff_tasks += staff_member.completed_task_count
	return {
		"active_guests": _crowd.active_guest_count,
		"visible_guests": _crowd.visible_guest_count(),
		"destination_checksum": destination_checksum,
		"drink_state": int(_drink_kiosk.current_state),
		"drink_stock": _drink_kiosk.stock_units,
		"drink_orders": _drink_kiosk.completed_orders,
		"drink_queue": _drink_kiosk.queue_count(),
		"drink_active_guest": _drink_kiosk.active_guest_id(),
		"drink_ice": _drink_kiosk.has_ice,
		"drink_co2": _drink_kiosk.has_co2,
		"toilet_open_stalls": _toilet_block.open_stall_count,
		"toilet_occupied": _toilet_block.occupied_stall_count(),
		"toilet_queue": _toilet_block.queue_count(),
		"toilet_completed": _toilet_block.completed_visits,
		"toilet_soap": _toilet_block.soap_units,
		"toilet_paper": _toilet_block.paper_units,
		"staff_duty_mask": duty_mask,
		"staff_activity_checksum": activity_checksum,
		"staff_completed_tasks": completed_staff_tasks,
	}


func semantic_snapshot_is_valid(snapshot: Dictionary) -> bool:
	var crowd_counters_value: Variant = snapshot.get("crowd_counters")
	var drink_value: Variant = snapshot.get("drink_kiosk")
	var toilet_value: Variant = snapshot.get("toilet_block")
	var staff_value: Variant = snapshot.get("staff")
	if (
		typeof(crowd_counters_value) != TYPE_DICTIONARY
		or typeof(drink_value) != TYPE_DICTIONARY
		or typeof(toilet_value) != TYPE_DICTIONARY
		or typeof(staff_value) != TYPE_ARRAY
		or (staff_value as Array).size() != _staff.size()
	):
		return false
	for counter_name: String in [
		"completed_drink_visits",
		"completed_toilet_visits",
		"completed_ride_visits",
	]:
		if (
			typeof((crowd_counters_value as Dictionary).get(counter_name)) != TYPE_INT
			or int((crowd_counters_value as Dictionary)[counter_name]) < 0
		):
			return false
	if not _drink_snapshot_is_valid(drink_value as Dictionary):
		return false
	if not _toilet_snapshot_is_valid(toilet_value as Dictionary):
		return false
	var staff_entries: Array = staff_value as Array
	for index: int in staff_entries.size():
		var entry_value: Variant = staff_entries[index]
		if typeof(entry_value) != TYPE_DICTIONARY:
			return false
		var entry: Dictionary = entry_value as Dictionary
		var state_value: Variant = entry.get("state")
		var rotation_value: Variant = entry.get("rotation_y")
		if (
			typeof(state_value) != TYPE_DICTIONARY
			or typeof(entry.get("on_duty")) != TYPE_BOOL
			or (typeof(rotation_value) != TYPE_FLOAT and typeof(rotation_value) != TYPE_INT)
			or not is_finite(float(rotation_value))
			or not _staff_snapshot_is_valid(state_value as Dictionary, _staff[index])
		):
			return false
	return true


func _capture_semantic_snapshot() -> Dictionary:
	var staff_snapshots: Array[Dictionary] = []
	for index: int in _staff.size():
		var staff_member: StaffMember = _staff[index]
		staff_snapshots.append({
			"state": staff_member.capture_persistent_state("STAFF_%d" % index),
			"on_duty": staff_member.is_on_duty(),
			"rotation_y": staff_member.rotation.y,
		})
	return {
		"crowd_counters": {
			"completed_drink_visits": _crowd.completed_drink_visits,
			"completed_toilet_visits": _crowd.completed_toilet_visits,
			"completed_ride_visits": _crowd.completed_ride_visits,
		},
		"drink_kiosk": _drink_kiosk.capture_persistent_state(),
		"toilet_block": _toilet_block.capture_persistent_state(),
		"staff": staff_snapshots,
	}


func _apply_semantic_state(snapshot: Dictionary) -> Error:
	if not semantic_snapshot_is_valid(snapshot):
		return ERR_INVALID_DATA
	var crowd_counters: Dictionary = snapshot["crowd_counters"] as Dictionary
	_crowd.completed_drink_visits = int(crowd_counters["completed_drink_visits"])
	_crowd.completed_toilet_visits = int(crowd_counters["completed_toilet_visits"])
	_crowd.completed_ride_visits = int(crowd_counters["completed_ride_visits"])
	var staff_entries: Array = snapshot["staff"] as Array
	for index: int in _staff.size():
		var staff_member: StaffMember = _staff[index]
		var entry: Dictionary = staff_entries[index] as Dictionary
		var staff_state: Dictionary = entry["state"] as Dictionary
		var restore_error: Error = staff_member.restore_persistent_state(staff_state)
		if restore_error != OK:
			return restore_error
		staff_member.rotation.y = float(entry["rotation_y"])
		staff_member.call(&"_set_on_duty", bool(entry["on_duty"]))
	var drink_error: Error = _drink_kiosk.restore_persistent_state(
		snapshot["drink_kiosk"] as Dictionary
	)
	if drink_error != OK:
		return drink_error
	return _toilet_block.restore_persistent_state(snapshot["toilet_block"] as Dictionary)


func _set_client_replica_mode(enabled: bool) -> void:
	if _client_replica_mode == enabled:
		return
	_client_replica_mode = enabled
	_crowd.set_runtime_replica_mode(enabled)
	_crowd.set_physics_process(not enabled)
	_drink_kiosk.set_physics_process(not enabled)
	_toilet_block.set_physics_process(not enabled)
	for staff_member: StaffMember in _staff:
		staff_member.set_physics_process(not enabled)
		_set_staff_external_semantics_enabled(staff_member, not enabled)
	if enabled:
		_last_applied_crowd_sequence = -1
		_last_applied_semantic_sequence = -1
		_last_applied_full_revision = -1
		_received_crowd_snapshot_count = 0


func _set_staff_external_semantics_enabled(staff_member: StaffMember, enabled: bool) -> void:
	if staff_member.role != StaffMember.Role.RIDE_OPERATOR:
		return
	var assignment: Node = staff_member.assigned_target()
	if not assignment is RideStateMachine:
		return
	var ride := assignment as RideStateMachine
	var callback := Callable(staff_member, &"_on_assigned_ride_state_changed")
	if enabled and not ride.state_changed.is_connected(callback):
		ride.state_changed.connect(callback)
	elif not enabled and ride.state_changed.is_connected(callback):
		ride.state_changed.disconnect(callback)


func _should_run_as_client_replica() -> bool:
	return multiplayer.has_multiplayer_peer() and not multiplayer.is_server()


func _send_full_snapshot_to_peer(peer_id: int) -> void:
	if not multiplayer.is_server() or peer_id <= 1:
		return
	_full_snapshot_revision += 1
	_crowd_sequence += 1
	_semantic_sequence += 1
	_apply_full_snapshot.rpc_id(
		peer_id,
		_full_snapshot_revision,
		_crowd_sequence,
		_semantic_sequence,
		_crowd.capture_runtime_snapshot(),
		_capture_semantic_snapshot()
	)


func _on_peer_connected(peer_id: int) -> void:
	if multiplayer.is_server():
		_send_full_snapshot_to_peer(peer_id)


func _on_connected_to_server() -> void:
	_set_client_replica_mode(true)
	_request_full_snapshot.rpc_id(1)


func _on_server_disconnected() -> void:
	_set_client_replica_mode(false)


@rpc("any_peer", "call_remote", "reliable", RELIABLE_RPC_CHANNEL)
func _request_full_snapshot() -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id > 1 and multiplayer.get_peers().has(sender_id):
		_send_full_snapshot_to_peer(sender_id)


@rpc("authority", "call_remote", "unreliable_ordered", CROWD_RPC_CHANNEL)
func _apply_crowd_snapshot(sequence: int, snapshot: Dictionary) -> void:
	if (
		not _client_replica_mode
		or sequence <= _last_applied_crowd_sequence
		or not _crowd.is_runtime_snapshot_valid(snapshot)
	):
		return
	if _crowd.apply_runtime_snapshot(snapshot, 1.0 / crowd_snapshot_rate_hz) != OK:
		return
	_last_applied_crowd_sequence = sequence
	_received_crowd_snapshot_count += 1


@rpc("authority", "call_remote", "reliable", SEMANTIC_RPC_CHANNEL)
func _apply_semantic_snapshot(sequence: int, snapshot: Dictionary) -> void:
	if (
		not _client_replica_mode
		or sequence <= _last_applied_semantic_sequence
		or not semantic_snapshot_is_valid(snapshot)
	):
		return
	if _apply_semantic_state(snapshot) != OK:
		return
	_last_applied_semantic_sequence = sequence


@rpc("authority", "call_remote", "reliable", RELIABLE_RPC_CHANNEL)
func _apply_full_snapshot(
	revision: int,
	crowd_sequence: int,
	semantic_sequence: int,
	crowd_snapshot: Dictionary,
	semantic_snapshot: Dictionary
) -> void:
	if (
		not _client_replica_mode
		or revision <= _last_applied_full_revision
		or crowd_sequence < 0
		or semantic_sequence < 0
		or not _crowd.is_runtime_snapshot_valid(crowd_snapshot)
		or not semantic_snapshot_is_valid(semantic_snapshot)
	):
		return
	if _crowd.apply_runtime_snapshot(crowd_snapshot, 0.0) != OK:
		return
	if _apply_semantic_state(semantic_snapshot) != OK:
		return
	_last_applied_full_revision = revision
	_last_applied_crowd_sequence = maxi(_last_applied_crowd_sequence, crowd_sequence)
	_last_applied_semantic_sequence = maxi(_last_applied_semantic_sequence, semantic_sequence)
	_received_crowd_snapshot_count += 1


func _drink_snapshot_is_valid(snapshot: Dictionary) -> bool:
	var queue_value: Variant = snapshot.get("queue")
	var service_value: Variant = snapshot.get("service_remaining_s")
	if (
		typeof(snapshot.get("is_open")) != TYPE_BOOL
		or typeof(snapshot.get("stock_units")) != TYPE_INT
		or typeof(snapshot.get("has_ice")) != TYPE_BOOL
		or typeof(snapshot.get("has_co2")) != TYPE_BOOL
		or typeof(snapshot.get("completed_orders")) != TYPE_INT
		or typeof(queue_value) != TYPE_ARRAY
		or typeof(snapshot.get("active_guest_id")) != TYPE_INT
		or (typeof(service_value) != TYPE_FLOAT and typeof(service_value) != TYPE_INT)
	):
		return false
	if (
		int(snapshot["stock_units"]) < 0
		or int(snapshot["stock_units"]) > _drink_kiosk.definition.stock_capacity
		or int(snapshot["completed_orders"]) < 0
		or not is_finite(float(service_value))
		or float(service_value) < 0.0
		or (queue_value as Array).size() > _drink_kiosk.definition.queue_capacity
	):
		return false
	return _guest_id_collection_is_valid(
		queue_value as Array,
		int(snapshot["active_guest_id"])
	)


func _toilet_snapshot_is_valid(snapshot: Dictionary) -> bool:
	var queue_value: Variant = snapshot.get("queue")
	var active_visits_value: Variant = snapshot.get("active_visits")
	var cleanliness_value: Variant = snapshot.get("cleanliness")
	if (
		typeof(snapshot.get("is_open")) != TYPE_BOOL
		or (typeof(cleanliness_value) != TYPE_FLOAT and typeof(cleanliness_value) != TYPE_INT)
		or typeof(snapshot.get("soap_units")) != TYPE_INT
		or typeof(snapshot.get("paper_units")) != TYPE_INT
		or typeof(snapshot.get("open_stall_count")) != TYPE_INT
		or typeof(snapshot.get("completed_visits")) != TYPE_INT
		or typeof(queue_value) != TYPE_ARRAY
		or typeof(active_visits_value) != TYPE_ARRAY
	):
		return false
	var open_stalls: int = int(snapshot["open_stall_count"])
	if (
		not is_finite(float(cleanliness_value))
		or float(cleanliness_value) < 0.0
		or float(cleanliness_value) > 100.0
		or int(snapshot["soap_units"]) < 0
		or int(snapshot["soap_units"]) > _toilet_block.definition.soap_capacity
		or int(snapshot["paper_units"]) < 0
		or int(snapshot["paper_units"]) > _toilet_block.definition.paper_capacity
		or open_stalls < 0
		or open_stalls > _toilet_block.definition.stall_count
		or int(snapshot["completed_visits"]) < 0
		or (queue_value as Array).size() > _toilet_block.definition.queue_capacity
		or (active_visits_value as Array).size() > open_stalls
	):
		return false
	var occupied_ids: Array[int] = []
	for visit_value: Variant in active_visits_value as Array:
		if typeof(visit_value) != TYPE_DICTIONARY:
			return false
		var visit: Dictionary = visit_value as Dictionary
		var guest_id_value: Variant = visit.get("guest_id")
		var remaining_value: Variant = visit.get("remaining_s")
		if (
			typeof(guest_id_value) != TYPE_INT
			or (typeof(remaining_value) != TYPE_FLOAT and typeof(remaining_value) != TYPE_INT)
			or int(guest_id_value) < 0
			or int(guest_id_value) >= _crowd.guest_count
			or not is_finite(float(remaining_value))
			or float(remaining_value) < 0.0
			or occupied_ids.has(int(guest_id_value))
		):
			return false
		occupied_ids.append(int(guest_id_value))
	if not _guest_id_collection_is_valid(queue_value as Array):
		return false
	for guest_id: int in occupied_ids:
		if (queue_value as Array).has(guest_id):
			return false
	return true


func _staff_snapshot_is_valid(snapshot: Dictionary, staff_member: StaffMember) -> bool:
	var position_value: Variant = snapshot.get("position")
	var energy_value: Variant = snapshot.get("energy")
	var morale_value: Variant = snapshot.get("morale")
	if (
		typeof(snapshot.get("role")) != TYPE_INT
		or int(snapshot["role"]) != int(staff_member.role)
		or typeof(snapshot.get("skill")) != TYPE_INT
		or (typeof(energy_value) != TYPE_FLOAT and typeof(energy_value) != TYPE_INT)
		or (typeof(morale_value) != TYPE_FLOAT and typeof(morale_value) != TYPE_INT)
		or typeof(snapshot.get("route_index")) != TYPE_INT
		or typeof(snapshot.get("activity")) != TYPE_INT
		or typeof(snapshot.get("completed_task_count")) != TYPE_INT
		or typeof(position_value) != TYPE_ARRAY
		or (position_value as Array).size() != 3
	):
		return false
	if (
		int(snapshot["skill"]) < 1
		or int(snapshot["skill"]) > 5
		or not is_finite(float(energy_value))
		or float(energy_value) < 0.0
		or float(energy_value) > 100.0
		or not is_finite(float(morale_value))
		or float(morale_value) < 0.0
		or float(morale_value) > 100.0
		or int(snapshot["route_index"]) < 0
		or int(snapshot["route_index"]) >= staff_member.route.size()
		or int(snapshot["activity"]) < 0
		or int(snapshot["activity"]) >= StaffMember.Activity.size()
		or int(snapshot["completed_task_count"]) < 0
	):
		return false
	for component: Variant in position_value as Array:
		if (
			(typeof(component) != TYPE_FLOAT and typeof(component) != TYPE_INT)
			or not is_finite(float(component))
		):
			return false
	return true


func _guest_id_collection_is_valid(ids: Array, additional_guest_id: int = -1) -> bool:
	var seen_ids: Dictionary[int, bool] = {}
	for guest_value: Variant in ids:
		if (
			typeof(guest_value) != TYPE_INT
			or int(guest_value) < 0
			or int(guest_value) >= _crowd.guest_count
			or seen_ids.has(int(guest_value))
		):
			return false
		seen_ids[int(guest_value)] = true
	if additional_guest_id < -1 or additional_guest_id >= _crowd.guest_count:
		return false
	return additional_guest_id < 0 or not seen_ids.has(additional_guest_id)
