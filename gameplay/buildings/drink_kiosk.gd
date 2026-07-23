class_name DrinkKiosk
extends Node3D


signal state_changed(previous: State, current: State)
signal queue_changed(count: int)
signal stock_changed(current: int, capacity: int)
signal supplies_changed(ice_available: bool, co2_available: bool)
signal low_stock(current: int)
signal guest_service_started(guest_id: int)
signal guest_served(guest_id: int)
signal guest_service_cancelled(guest_id: int, reason: StringName)
signal powered_state_changed(has_power: bool)

enum State {
	CLOSED,
	IDLE,
	SERVING,
	STOCKOUT,
}

enum ManualAction {
	NONE,
	SERVE_ORDER,
	RESTOCK_CRATE,
	REFILL_ICE,
	REPLACE_CO2,
}

const MANUAL_RPC_CHANNEL: int = 16

const DRINK_WATER: StringName = &"WATER"
const DRINK_JUICE: StringName = &"JUICE"
const DRINK_SODA: StringName = &"SODA"

@export var definition: DrinkKioskDefinition
@export var starts_open: bool = true
@export var has_ice: bool = true
@export var has_co2: bool = true
@export var power_grid_path: NodePath
@export var local_player_path: NodePath
@export_range(1.0, 6.0, 0.1) var manual_interaction_radius_m: float = 3.0

@onready var _queue_origin: Marker3D = %QueueOrigin
@onready var _service_point: Marker3D = %ServicePoint
@onready var _guest_exit: Marker3D = %GuestExit
@onready var _vendor_work_point: Marker3D = %VendorWorkPoint
@onready var _status_label: Label3D = %StatusLabel
@onready var _manual_counter: Node3D = %ManualCounter
@onready var _power_grid := get_node_or_null(power_grid_path) as ParkPowerGrid
@onready var _local_player := get_node_or_null(local_player_path) as Node3D

var current_state: State = State.CLOSED
var stock_units: int = 0
var completed_orders: int = 0
var has_power: bool = true

var _is_open: bool = true
var _queue: Array[int] = []
var _active_guest_id: int = -1
var _service_remaining_s: float = 0.0
var _assigned_vendor: Node = null
var _vendor_on_duty: bool = false
var _was_low_stock: bool = false
var _next_manual_transaction_id: int = 1
var _last_manual_transaction_by_peer: Dictionary[int, int] = {}


func _ready() -> void:
	assert(definition != null, "DrinkKiosk requires a DrinkKioskDefinition")
	assert(
		definition.stock_capacity == definition.crate_size * definition.crate_count,
		"DrinkKiosk stock capacity must match crate count and size"
	)
	_is_open = starts_open
	stock_units = definition.stock_capacity
	if _power_grid != null:
		_power_grid.register_consumer(definition.object_id, self)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	_update_state()
	_update_status_label()


func _exit_tree() -> void:
	if _power_grid != null:
		_power_grid.unregister_consumer(definition.object_id, self)


func _physics_process(delta: float) -> void:
	if _assigned_vendor != null and not is_instance_valid(_assigned_vendor):
		_assigned_vendor = null
		_vendor_on_duty = false
	if not has_power:
		_update_state()
		return
	if not _can_serve():
		_update_state()
		return
	if _active_guest_id < 0:
		_start_next_order()
		return
	_service_remaining_s = maxf(_service_remaining_s - delta, 0.0)
	if is_zero_approx(_service_remaining_s):
		_complete_active_order()


func assign_staff(staff: Node) -> bool:
	if staff == null or not is_instance_valid(staff):
		return false
	_assigned_vendor = staff
	_vendor_on_duty = false
	_update_state()
	return true


func unassign_staff(staff: Node) -> void:
	if staff != _assigned_vendor:
		return
	_assigned_vendor = null
	_vendor_on_duty = false
	_update_state()


func set_staff_on_duty(staff: Node, on_duty: bool) -> bool:
	if staff != _assigned_vendor:
		return false
	_vendor_on_duty = on_duty
	_update_state()
	return true


func assigned_vendor() -> Node:
	return _assigned_vendor


func has_vendor_on_duty() -> bool:
	return _assigned_vendor != null and _vendor_on_duty


func current_power_draw_kw() -> float:
	return definition.power_kw


func set_power_available(value: bool) -> void:
	if has_power == value:
		return
	has_power = value
	powered_state_changed.emit(has_power)
	_update_state()


func set_open(value: bool) -> void:
	if _is_open == value:
		return
	_is_open = value
	if not _is_open:
		_cancel_all_guests(&"closed")
	_update_state()


func is_available() -> bool:
	return (
		_is_open
		and has_power
		and stock_units > 0
		and has_vendor_on_duty()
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
	if _active_guest_id == guest_id:
		_active_guest_id = -1
		_service_remaining_s = 0.0
		guest_service_cancelled.emit(guest_id, reason)
		_update_state()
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
	return _active_guest_id == guest_id or _queue.has(guest_id)


func queue_count() -> int:
	return _queue.size()


func active_guest_id() -> int:
	return _active_guest_id


func expected_wait_seconds_for(guest_id: int = -1) -> float:
	var orders_ahead: int = _queue.size()
	if guest_id >= 0:
		var queue_index: int = _queue.find(guest_id)
		if queue_index >= 0:
			orders_ahead = queue_index
	if _active_guest_id >= 0:
		orders_ahead += 1
	return float(orders_ahead) * _effective_service_time_s()


func get_guest_world_position(guest_id: int) -> Vector3:
	if guest_id == _active_guest_id:
		return _service_point.global_position
	var queue_index: int = _queue.find(guest_id)
	if queue_index < 0:
		return _queue_origin.global_position
	return _queue_origin.to_global(
		Vector3(0.0, 0.0, -definition.queue_spacing_m * float(queue_index))
	)


func get_approach_world_position() -> Vector3:
	return _queue_origin.global_position


func get_exit_world_position() -> Vector3:
	return _guest_exit.global_position


func get_staff_work_world_position(_staff_role: int = -1) -> Vector3:
	return _vendor_work_point.global_position


func restock(amount: int) -> int:
	if amount <= 0:
		return 0
	var accepted: int = mini(amount, definition.stock_capacity - stock_units)
	if accepted <= 0:
		return 0
	stock_units += accepted
	_emit_stock_changed()
	_update_state()
	return accepted


func restock_crate(crate_count: int = 1) -> int:
	return restock(maxi(crate_count, 0) * definition.crate_size)


func suggested_manual_action() -> ManualAction:
	if not has_power:
		return ManualAction.NONE
	if stock_units > 0 and (_active_guest_id >= 0 or not _queue.is_empty()):
		return ManualAction.SERVE_ORDER
	if stock_units < definition.stock_capacity:
		return ManualAction.RESTOCK_CRATE
	if not has_ice:
		return ManualAction.REFILL_ICE
	if not has_co2:
		return ManualAction.REPLACE_CO2
	return ManualAction.NONE


func can_request_manual_action_local() -> bool:
	return suggested_manual_action() != ManualAction.NONE


func manual_action_prompt() -> String:
	if not has_power:
		return "Drink Kiosk - no power"
	match suggested_manual_action():
		ManualAction.SERVE_ORDER:
			return "[E] Serve next drink order"
		ManualAction.RESTOCK_CRATE:
			return "[E] Restock drink crate (+%d)" % definition.crate_size
		ManualAction.REFILL_ICE:
			return "[E] Refill kiosk ice"
		ManualAction.REPLACE_CO2:
			return "[E] Replace kiosk CO2"
		_:
			return "Drink Kiosk - counter ready"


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


func set_ice_available(value: bool) -> void:
	if has_ice == value:
		return
	has_ice = value
	supplies_changed.emit(has_ice, has_co2)
	_update_status_label()


func set_co2_available(value: bool) -> void:
	if has_co2 == value:
		return
	has_co2 = value
	supplies_changed.emit(has_ice, has_co2)
	_update_status_label()


func available_drink_types() -> Array[StringName]:
	var result: Array[StringName] = [DRINK_WATER, DRINK_JUICE]
	if has_co2:
		result.append(DRINK_SODA)
	return result


func capture_persistent_state() -> Dictionary:
	return {
		"is_open": _is_open,
		"has_power": has_power,
		"stock_units": stock_units,
		"has_ice": has_ice,
		"has_co2": has_co2,
		"completed_orders": completed_orders,
		"queue": _queue.duplicate(),
		"active_guest_id": _active_guest_id,
		"service_remaining_s": _service_remaining_s,
	}


func restore_persistent_state(value: Dictionary) -> Error:
	var stock_value: Variant = value.get("stock_units")
	var queue_value: Variant = value.get("queue", [])
	var powered_value: Variant = value.get("has_power", true)
	if (
		typeof(stock_value) != TYPE_INT
		or typeof(queue_value) != TYPE_ARRAY
		or typeof(powered_value) != TYPE_BOOL
	):
		return ERR_INVALID_DATA
	var next_stock: int = stock_value as int
	if next_stock < 0 or next_stock > definition.stock_capacity:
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
	var next_active_guest: int = int(value.get("active_guest_id", -1))
	var next_service_remaining: float = float(value.get("service_remaining_s", 0.0))
	if next_active_guest < -1 or next_service_remaining < 0.0:
		return ERR_INVALID_DATA
	if next_active_guest >= 0 and next_queue.has(next_active_guest):
		return ERR_INVALID_DATA
	_is_open = bool(value.get("is_open", true))
	has_power = powered_value as bool
	stock_units = next_stock
	has_ice = bool(value.get("has_ice", true))
	has_co2 = bool(value.get("has_co2", true))
	completed_orders = maxi(int(value.get("completed_orders", 0)), 0)
	_queue = next_queue
	_active_guest_id = next_active_guest
	_service_remaining_s = next_service_remaining
	_emit_stock_changed()
	supplies_changed.emit(has_ice, has_co2)
	queue_changed.emit(_queue.size())
	powered_state_changed.emit(has_power)
	_update_state()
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
		or not _is_peer_near_manual_counter(peer_id, local_interactor)
	):
		return false
	_last_manual_transaction_by_peer[peer_id] = transaction_id
	return _perform_manual_action(action)


func _perform_manual_action(action: ManualAction) -> bool:
	if not has_power:
		return false
	match action:
		ManualAction.SERVE_ORDER:
			if stock_units <= 0:
				return false
			if _active_guest_id < 0:
				if _queue.is_empty():
					return false
				_start_next_order()
			_complete_active_order()
			return true
		ManualAction.RESTOCK_CRATE:
			return restock_crate() > 0
		ManualAction.REFILL_ICE:
			if has_ice:
				return false
			set_ice_available(true)
			return true
		ManualAction.REPLACE_CO2:
			if has_co2:
				return false
			set_co2_available(true)
			return true
		_:
			return false


func _is_peer_near_manual_counter(peer_id: int, local_interactor: Node = null) -> bool:
	if not multiplayer.has_multiplayer_peer():
		var offline_actor := local_interactor as Node3D
		if offline_actor == null:
			offline_actor = _local_player
		return (
			offline_actor == null
			or offline_actor.global_position.distance_to(_manual_counter.global_position)
				<= manual_interaction_radius_m
		)
	if peer_id == multiplayer.get_unique_id():
		var local_actor := local_interactor as Node3D
		if local_actor == null:
			local_actor = _local_player
		return (
			local_actor != null
			and local_actor.global_position.distance_to(_manual_counter.global_position)
				<= manual_interaction_radius_m
		)
	var replicator := get_tree().get_first_node_in_group(
		&"remote_player_replicator"
	) as RemotePlayerReplicator
	return (
		replicator != null
		and replicator.is_peer_within(
			peer_id,
			_manual_counter.global_position,
			manual_interaction_radius_m
		)
	)


func _can_serve() -> bool:
	return _is_open and has_power and stock_units > 0 and has_vendor_on_duty()


func _start_next_order() -> void:
	if _queue.is_empty():
		_update_state()
		return
	_active_guest_id = _queue.pop_front()
	_service_remaining_s = _effective_service_time_s()
	queue_changed.emit(_queue.size())
	guest_service_started.emit(_active_guest_id)
	_update_state()


func _complete_active_order() -> void:
	var served_guest_id: int = _active_guest_id
	_active_guest_id = -1
	_service_remaining_s = 0.0
	stock_units = maxi(stock_units - 1, 0)
	completed_orders += 1
	_emit_stock_changed()
	guest_served.emit(served_guest_id)
	_update_state()


func _effective_service_time_s() -> float:
	var service_time: float = definition.service_time_s
	if not has_ice:
		service_time += definition.no_ice_service_penalty_s
	if _assigned_vendor != null and _assigned_vendor.has_method("service_speed_factor"):
		var staff_factor: float = maxf(
			float(_assigned_vendor.call("service_speed_factor")),
			0.1
		)
		service_time /= staff_factor
	return service_time


func _emit_stock_changed() -> void:
	stock_changed.emit(stock_units, definition.stock_capacity)
	var is_low: bool = stock_units <= definition.low_stock_threshold
	if is_low and not _was_low_stock:
		low_stock.emit(stock_units)
	_was_low_stock = is_low
	_update_status_label()


func _cancel_all_guests(reason: StringName) -> void:
	if _active_guest_id >= 0:
		var active_id: int = _active_guest_id
		_active_guest_id = -1
		_service_remaining_s = 0.0
		guest_service_cancelled.emit(active_id, reason)
	var queued_guests: Array[int] = _queue.duplicate()
	_queue.clear()
	for guest_id: int in queued_guests:
		guest_service_cancelled.emit(guest_id, reason)
	queue_changed.emit(0)


func _update_state() -> void:
	var next_state: State = State.CLOSED
	if _is_open and has_power and stock_units <= 0:
		next_state = State.STOCKOUT
	elif _can_serve():
		next_state = State.SERVING if _active_guest_id >= 0 else State.IDLE
	if current_state != next_state:
		var previous: State = current_state
		current_state = next_state
		state_changed.emit(previous, current_state)
	_update_status_label()


func _update_status_label() -> void:
	if _status_label == null or definition == null:
		return
	var state_text: String = (
		State.keys()[current_state].capitalize() if has_power else "POWER OFF"
	)
	_status_label.text = "%s\nDrinks %d/%d  Queue %d\nIce %s  CO₂ %s" % [
		state_text,
		stock_units,
		definition.stock_capacity,
		_queue.size(),
		"OK" if has_ice else "OUT",
		"OK" if has_co2 else "OUT",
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
