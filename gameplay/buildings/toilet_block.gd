class_name ToiletBlock
extends Node3D


signal queue_changed(count: int)
signal occupancy_changed(occupied: int, capacity: int)
signal supplies_changed(soap: int, paper: int)
signal cleanliness_changed(value: float)
signal guest_service_started(guest_id: int)
signal guest_served(guest_id: int)
signal guest_service_cancelled(guest_id: int, reason: StringName)
signal staff_service_started()
signal staff_service_completed(cleanliness: float, soap: int, paper: int)
signal powered_state_changed(has_power: bool)

enum ManualAction {
	NONE,
	CLEAN_STALL,
	RESTOCK_SUPPLIES,
	OPEN_STALL,
}

const MANUAL_RPC_CHANNEL: int = 17

@export var definition: ToiletBlockDefinition
@export var starts_open: bool = true
@export var power_grid_path: NodePath
@export var local_player_path: NodePath
@export_range(1.0, 6.0, 0.1) var manual_interaction_radius_m: float = 3.0

@onready var _queue_origin: Marker3D = %QueueOrigin
@onready var _inside_anchor: Marker3D = %InsideAnchor
@onready var _guest_exit: Marker3D = %GuestExit
@onready var _cleaner_work_point: Marker3D = %CleanerWorkPoint
@onready var _status_label: Label3D = %StatusLabel
@onready var _service_panel: Node3D = %ServicePanel
@onready var _power_grid := get_node_or_null(power_grid_path) as ParkPowerGrid
@onready var _local_player := get_node_or_null(local_player_path) as Node3D

var cleanliness: float = 100.0
var soap_units: int = 0
var paper_units: int = 0
var open_stall_count: int = 0
var completed_visits: int = 0
var has_power: bool = true

var _is_open: bool = true
var _queue: Array[int] = []
var _active_users: Dictionary = {}
var _assigned_cleaner: Node = null
var _cleaner_on_duty: bool = false
var _staff_service_elapsed_s: float = 0.0
var _staff_service_active: bool = false
var _next_manual_transaction_id: int = 1
var _last_manual_transaction_by_peer: Dictionary[int, int] = {}


func _ready() -> void:
	assert(definition != null, "ToiletBlock requires a ToiletBlockDefinition")
	assert(
		definition.starting_open_stall_count <= definition.stall_count,
		"ToiletBlock open stall count cannot exceed total stalls"
	)
	_is_open = starts_open
	open_stall_count = definition.starting_open_stall_count
	soap_units = definition.soap_capacity
	paper_units = definition.paper_capacity
	if _power_grid != null:
		_power_grid.register_consumer(definition.object_id, self)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	_update_status_label()


func _exit_tree() -> void:
	if _power_grid != null:
		_power_grid.unregister_consumer(definition.object_id, self)


func _physics_process(delta: float) -> void:
	if _assigned_cleaner != null and not is_instance_valid(_assigned_cleaner):
		_assigned_cleaner = null
		_cleaner_on_duty = false
	if not has_power:
		return
	_update_active_visits(delta)
	_admit_waiting_guests()


func assign_staff(staff: Node) -> bool:
	if staff == null or not is_instance_valid(staff):
		return false
	_assigned_cleaner = staff
	_cleaner_on_duty = false
	return true


func unassign_staff(staff: Node) -> void:
	if staff != _assigned_cleaner:
		return
	_assigned_cleaner = null
	_cleaner_on_duty = false
	_staff_service_active = false
	_staff_service_elapsed_s = 0.0


func set_staff_on_duty(staff: Node, on_duty: bool) -> bool:
	if staff != _assigned_cleaner:
		return false
	_cleaner_on_duty = on_duty
	if not on_duty:
		_staff_service_active = false
		_staff_service_elapsed_s = 0.0
	return true


func assigned_cleaner() -> Node:
	return _assigned_cleaner


func current_power_draw_kw() -> float:
	return definition.power_kw


func set_power_available(value: bool) -> void:
	if has_power == value:
		return
	has_power = value
	if not has_power:
		_staff_service_active = false
		_staff_service_elapsed_s = 0.0
	powered_state_changed.emit(has_power)
	_update_status_label()


func set_open(value: bool) -> void:
	if _is_open == value:
		return
	_is_open = value
	if not _is_open:
		_cancel_all_guests(&"closed")
	_update_status_label()


func is_available() -> bool:
	return (
		_is_open
		and has_power
		and open_stall_count > 0
		and cleanliness >= definition.refusal_cleanliness
		and _available_supply_uses() > 0
		and _queue.size() < definition.queue_capacity
	)


func try_join_queue(guest_id: int) -> bool:
	if guest_id < 0 or not is_available() or has_guest(guest_id):
		return false
	_queue.append(guest_id)
	queue_changed.emit(_queue.size())
	_update_status_label()
	return true


func cancel_guest(guest_id: int, reason: StringName = &"cancelled") -> bool:
	if _active_users.has(guest_id):
		_active_users.erase(guest_id)
		occupancy_changed.emit(_active_users.size(), open_stall_count)
		guest_service_cancelled.emit(guest_id, reason)
		_update_status_label()
		return true
	var queue_index: int = _queue.find(guest_id)
	if queue_index < 0:
		return false
	_queue.remove_at(queue_index)
	queue_changed.emit(_queue.size())
	guest_service_cancelled.emit(guest_id, reason)
	_update_status_label()
	return true


func has_guest(guest_id: int) -> bool:
	return _active_users.has(guest_id) or _queue.has(guest_id)


func queue_count() -> int:
	return _queue.size()


func occupied_stall_count() -> int:
	return _active_users.size()


func set_open_stall_count(value: int) -> bool:
	var next_count: int = clampi(value, 0, definition.stall_count)
	if next_count < _active_users.size() or next_count == open_stall_count:
		return false
	open_stall_count = next_count
	occupancy_changed.emit(_active_users.size(), open_stall_count)
	_update_status_label()
	return true


func suggested_manual_action() -> ManualAction:
	if not has_power:
		return ManualAction.NONE
	if (
		cleanliness < definition.cleaning_trigger
		and _active_users.size() < open_stall_count
	):
		return ManualAction.CLEAN_STALL
	if (
		float(soap_units) / float(definition.soap_capacity)
			<= definition.restock_trigger_ratio
		or float(paper_units) / float(definition.paper_capacity)
			<= definition.restock_trigger_ratio
	):
		return ManualAction.RESTOCK_SUPPLIES
	if open_stall_count < definition.stall_count:
		return ManualAction.OPEN_STALL
	if cleanliness < 100.0 and _active_users.size() < open_stall_count:
		return ManualAction.CLEAN_STALL
	if soap_units < definition.soap_capacity or paper_units < definition.paper_capacity:
		return ManualAction.RESTOCK_SUPPLIES
	return ManualAction.NONE


func can_request_manual_action_local() -> bool:
	return suggested_manual_action() != ManualAction.NONE


func manual_action_prompt() -> String:
	if not has_power:
		return "Toilet service panel - no power"
	match suggested_manual_action():
		ManualAction.CLEAN_STALL:
			return "[E] Clean available stall (+%d%%)" % roundi(definition.cleaning_gain)
		ManualAction.RESTOCK_SUPPLIES:
			return "[E] Restock soap and paper"
		ManualAction.OPEN_STALL:
			return "[E] Open next stall (%d/%d)" % [
				open_stall_count,
				definition.stall_count,
			]
		_:
			return "Toilet service panel - ready"


func request_manual_context_action(local_interactor: Node = null) -> bool:
	return request_manual_action(suggested_manual_action(), local_interactor)


func request_manual_action(
	action: ManualAction,
	local_interactor: Node = null
) -> bool:
	if action == ManualAction.NONE:
		return false
	var transaction_id: int = _next_manual_transaction_id
	_next_manual_transaction_id += 1
	if not multiplayer.has_multiplayer_peer() or multiplayer.is_server():
		var local_peer_id: int = (
			multiplayer.get_unique_id() if multiplayer.has_multiplayer_peer() else 1
		)
		return _handle_manual_action_request(
			local_peer_id,
			action,
			transaction_id,
			local_interactor
		)
	if (
		multiplayer.multiplayer_peer.get_connection_status()
		!= MultiplayerPeer.CONNECTION_CONNECTED
	):
		return false
	_request_manual_action.rpc_id(1, transaction_id, action)
	return true


func expected_wait_seconds_for(guest_id: int = -1) -> float:
	var people_ahead: int = _queue.size()
	if guest_id >= 0:
		var queue_index: int = _queue.find(guest_id)
		if queue_index >= 0:
			people_ahead = queue_index
	var batches_ahead: int = ceili(
		float(people_ahead + _active_users.size()) / float(maxi(open_stall_count, 1))
	)
	return float(batches_ahead) * definition.average_use_time_s


func get_guest_world_position(guest_id: int) -> Vector3:
	if _active_users.has(guest_id):
		var active_ids: Array = _active_users.keys()
		active_ids.sort()
		var active_index: int = active_ids.find(guest_id)
		var row: int = active_index / 4
		var column: int = active_index % 4
		return _inside_anchor.to_global(
			Vector3((float(column) - 1.5) * 0.65, 0.0, float(row) * 0.7)
		)
	var queue_index: int = _queue.find(guest_id)
	if queue_index < 0:
		return _queue_origin.global_position
	return _queue_origin.to_global(
		Vector3(0.0, 0.0, definition.queue_spacing_m * float(queue_index))
	)


func get_approach_world_position() -> Vector3:
	return _queue_origin.global_position


func get_exit_world_position() -> Vector3:
	return _guest_exit.global_position


func get_staff_work_world_position(_staff_role: int = -1) -> Vector3:
	return _cleaner_work_point.global_position


func needs_staff_service() -> bool:
	return (
		cleanliness < definition.cleaning_trigger
		or float(soap_units) / float(definition.soap_capacity)
			<= definition.restock_trigger_ratio
		or float(paper_units) / float(definition.paper_capacity)
			<= definition.restock_trigger_ratio
	)


func perform_staff_service(delta: float, staff: Node) -> bool:
	if (
		staff != _assigned_cleaner
		or not _cleaner_on_duty
		or not has_power
		or delta <= 0.0
		or not needs_staff_service()
	):
		return false
	if not _staff_service_active:
		_staff_service_active = true
		_staff_service_elapsed_s = 0.0
		staff_service_started.emit()
	var service_factor: float = 1.0
	if staff.has_method("service_speed_factor"):
		service_factor = maxf(float(staff.call("service_speed_factor")), 0.1)
	_staff_service_elapsed_s += delta * service_factor
	if _staff_service_elapsed_s < definition.cleaning_time_s:
		return false
	_staff_service_elapsed_s = 0.0
	_staff_service_active = false
	cleanliness = minf(cleanliness + definition.cleaning_gain, 100.0)
	if (
		float(soap_units) / float(definition.soap_capacity)
		<= definition.restock_trigger_ratio
	):
		soap_units = definition.soap_capacity
	if (
		float(paper_units) / float(definition.paper_capacity)
		<= definition.restock_trigger_ratio
	):
		paper_units = definition.paper_capacity
	cleanliness_changed.emit(cleanliness)
	supplies_changed.emit(soap_units, paper_units)
	staff_service_completed.emit(cleanliness, soap_units, paper_units)
	_update_status_label()
	return true


func staff_service_progress_ratio() -> float:
	if not _staff_service_active:
		return 0.0
	return clampf(_staff_service_elapsed_s / definition.cleaning_time_s, 0.0, 1.0)


func restock_supplies(soap_amount: int, paper_amount: int) -> Vector2i:
	var accepted_soap: int = mini(maxi(soap_amount, 0), definition.soap_capacity - soap_units)
	var accepted_paper: int = mini(
		maxi(paper_amount, 0),
		definition.paper_capacity - paper_units
	)
	soap_units += accepted_soap
	paper_units += accepted_paper
	if accepted_soap > 0 or accepted_paper > 0:
		supplies_changed.emit(soap_units, paper_units)
		_update_status_label()
	return Vector2i(accepted_soap, accepted_paper)


func capture_persistent_state() -> Dictionary:
	var active_visits: Array[Dictionary] = []
	for guest_key: Variant in _active_users.keys():
		active_visits.append({
			"guest_id": int(guest_key),
			"remaining_s": float(_active_users[guest_key]),
		})
	return {
		"is_open": _is_open,
		"has_power": has_power,
		"cleanliness": cleanliness,
		"soap_units": soap_units,
		"paper_units": paper_units,
		"open_stall_count": open_stall_count,
		"completed_visits": completed_visits,
		"queue": _queue.duplicate(),
		"active_visits": active_visits,
	}


func restore_persistent_state(value: Dictionary) -> Error:
	var queue_value: Variant = value.get("queue", [])
	var visits_value: Variant = value.get("active_visits", [])
	var powered_value: Variant = value.get("has_power", true)
	if (
		typeof(queue_value) != TYPE_ARRAY
		or typeof(visits_value) != TYPE_ARRAY
		or typeof(powered_value) != TYPE_BOOL
	):
		return ERR_INVALID_DATA
	var next_cleanliness: float = float(value.get("cleanliness", -1.0))
	var next_soap: int = int(value.get("soap_units", -1))
	var next_paper: int = int(value.get("paper_units", -1))
	var next_open_stalls: int = int(
		value.get("open_stall_count", definition.starting_open_stall_count)
	)
	if (
		next_cleanliness < 0.0
		or next_cleanliness > 100.0
		or next_soap < 0
		or next_soap > definition.soap_capacity
		or next_paper < 0
		or next_paper > definition.paper_capacity
		or next_open_stalls < 0
		or next_open_stalls > definition.stall_count
	):
		return ERR_INVALID_DATA
	var next_queue: Array[int] = []
	for guest_value: Variant in queue_value as Array:
		if typeof(guest_value) != TYPE_INT or int(guest_value) < 0:
			return ERR_INVALID_DATA
		var guest_id: int = int(guest_value)
		if next_queue.has(guest_id):
			return ERR_INVALID_DATA
		next_queue.append(guest_id)
	if next_queue.size() > definition.queue_capacity:
		return ERR_INVALID_DATA
	var next_active_users: Dictionary = {}
	for visit_value: Variant in visits_value as Array:
		if typeof(visit_value) != TYPE_DICTIONARY:
			return ERR_INVALID_DATA
		var visit: Dictionary = visit_value as Dictionary
		var guest_id: int = int(visit.get("guest_id", -1))
		var remaining_s: float = float(visit.get("remaining_s", -1.0))
		if (
			guest_id < 0
			or remaining_s < 0.0
			or next_queue.has(guest_id)
			or next_active_users.has(guest_id)
		):
			return ERR_INVALID_DATA
		next_active_users[guest_id] = remaining_s
	if next_active_users.size() > next_open_stalls:
		return ERR_INVALID_DATA
	_is_open = bool(value.get("is_open", true))
	has_power = powered_value as bool
	cleanliness = next_cleanliness
	soap_units = next_soap
	paper_units = next_paper
	open_stall_count = next_open_stalls
	completed_visits = maxi(int(value.get("completed_visits", 0)), 0)
	_queue = next_queue
	_active_users = next_active_users
	queue_changed.emit(_queue.size())
	occupancy_changed.emit(_active_users.size(), open_stall_count)
	cleanliness_changed.emit(cleanliness)
	supplies_changed.emit(soap_units, paper_units)
	powered_state_changed.emit(has_power)
	_update_status_label()
	return OK


func _handle_manual_action_request(
	peer_id: int,
	action: ManualAction,
	transaction_id: int,
	local_interactor: Node = null
) -> bool:
	var last_transaction: int = _last_manual_transaction_by_peer.get(peer_id, 0)
	if (
		peer_id <= 0
		or transaction_id <= last_transaction
		or action <= ManualAction.NONE
		or action >= ManualAction.size()
		or not _is_peer_near_service_panel(peer_id, local_interactor)
	):
		return false
	_last_manual_transaction_by_peer[peer_id] = transaction_id
	return _perform_manual_action(action)


func _perform_manual_action(action: ManualAction) -> bool:
	if not has_power:
		return false
	match action:
		ManualAction.CLEAN_STALL:
			if cleanliness >= 100.0 or _active_users.size() >= open_stall_count:
				return false
			cleanliness = minf(cleanliness + definition.cleaning_gain, 100.0)
			cleanliness_changed.emit(cleanliness)
			_update_status_label()
			return true
		ManualAction.RESTOCK_SUPPLIES:
			var accepted := restock_supplies(
				definition.soap_capacity,
				definition.paper_capacity
			)
			return accepted.x > 0 or accepted.y > 0
		ManualAction.OPEN_STALL:
			return set_open_stall_count(open_stall_count + 1)
		_:
			return false


func _is_peer_near_service_panel(peer_id: int, local_interactor: Node = null) -> bool:
	if not multiplayer.has_multiplayer_peer():
		var offline_actor := local_interactor as Node3D
		if offline_actor == null:
			offline_actor = _local_player
		return (
			offline_actor == null
			or offline_actor.global_position.distance_to(_service_panel.global_position)
				<= manual_interaction_radius_m
		)
	if peer_id == multiplayer.get_unique_id():
		var local_actor := local_interactor as Node3D
		if local_actor == null:
			local_actor = _local_player
		return (
			local_actor != null
			and local_actor.global_position.distance_to(_service_panel.global_position)
				<= manual_interaction_radius_m
		)
	var replicator := get_tree().get_first_node_in_group(
		&"remote_player_replicator"
	) as RemotePlayerReplicator
	return (
		replicator != null
		and replicator.is_peer_within(
			peer_id,
			_service_panel.global_position,
			manual_interaction_radius_m
		)
	)


func _update_active_visits(delta: float) -> void:
	if _active_users.is_empty():
		return
	var completed_guest_ids: Array[int] = []
	for guest_key: Variant in _active_users.keys():
		var guest_id: int = int(guest_key)
		var remaining_s: float = maxf(float(_active_users[guest_key]) - delta, 0.0)
		_active_users[guest_id] = remaining_s
		if is_zero_approx(remaining_s):
			completed_guest_ids.append(guest_id)
	for guest_id: int in completed_guest_ids:
		_active_users.erase(guest_id)
		completed_visits += 1
		cleanliness = maxf(
			cleanliness - definition.cleanliness_cost_per_guest,
			0.0
		)
		guest_served.emit(guest_id)
	if not completed_guest_ids.is_empty():
		occupancy_changed.emit(_active_users.size(), open_stall_count)
		cleanliness_changed.emit(cleanliness)
		_update_status_label()


func _admit_waiting_guests() -> void:
	var admitted_count: int = 0
	while (
		not _queue.is_empty()
		and _active_users.size() < open_stall_count
		and _is_open
		and has_power
		and cleanliness >= definition.refusal_cleanliness
		and _available_supply_uses() > 0
	):
		var guest_id: int = _queue.pop_front()
		var duration_scale: float = 0.85 + float(guest_id % 7) * 0.05
		_active_users[guest_id] = definition.average_use_time_s * duration_scale
		soap_units -= 1
		paper_units -= 1
		admitted_count += 1
		guest_service_started.emit(guest_id)
	if admitted_count > 0:
		occupancy_changed.emit(_active_users.size(), open_stall_count)
		supplies_changed.emit(soap_units, paper_units)
		queue_changed.emit(_queue.size())
		_update_status_label()


func _available_supply_uses() -> int:
	return mini(soap_units, paper_units)


func _cancel_all_guests(reason: StringName) -> void:
	var active_ids: Array = _active_users.keys()
	_active_users.clear()
	for guest_value: Variant in active_ids:
		guest_service_cancelled.emit(int(guest_value), reason)
	var queued_ids: Array[int] = _queue.duplicate()
	_queue.clear()
	for guest_id: int in queued_ids:
		guest_service_cancelled.emit(guest_id, reason)
	occupancy_changed.emit(0, open_stall_count)
	queue_changed.emit(0)


func _update_status_label() -> void:
	if _status_label == null or definition == null:
		return
	var state_text: String = "OPEN" if _is_open else "CLOSED"
	if not has_power:
		state_text = "POWER OFF"
	elif cleanliness < definition.refusal_cleanliness:
		state_text = "NEEDS CLEANING"
	elif _available_supply_uses() <= 0:
		state_text = "OUT OF SUPPLIES"
	_status_label.text = "%s\nStalls %d/%d open (%d total)  Queue %d\nClean %d%%  Soap %d  Paper %d" % [
		state_text,
		_active_users.size(),
		open_stall_count,
		definition.stall_count,
		_queue.size(),
		roundi(cleanliness),
		soap_units,
		paper_units,
	]


func _on_peer_disconnected(peer_id: int) -> void:
	_last_manual_transaction_by_peer.erase(peer_id)


@rpc("any_peer", "call_remote", "reliable", MANUAL_RPC_CHANNEL)
func _request_manual_action(transaction_id: int, action_value: int) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id <= 1 or action_value <= ManualAction.NONE or action_value >= ManualAction.size():
		return
	_handle_manual_action_request(
		sender_id,
		action_value as ManualAction,
		transaction_id
	)
