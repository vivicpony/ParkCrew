class_name ParkPowerGrid
extends Node


signal grid_state_changed(previous: GridState, current: GridState)
signal load_updated(current_draw_kw: float, available_power_kw: float)
signal source_online_changed(is_online: bool)

enum GridState {
	NORMAL,
	CAPACITY_WARNING,
	OVERLOAD,
	BROWNOUT,
	TRIPPED,
	OFFLINE,
}

const SIMULATION_INTERVAL_S: float = 0.25

@export_range(1.0, 2000.0, 1.0) var source_capacity_kw: float = 120.0
@export var starts_online: bool = true
@export_range(0.0, 0.5, 0.001) var transmission_loss_ratio: float = 0.0
@export_range(0.0, 0.5, 0.01) var reserved_safety_margin_ratio: float = 0.10
@export_range(0.1, 10.0, 0.1) var brownout_delay_s: float = 5.0
@export_range(0.1, 5.0, 0.1) var breaker_trip_delay_s: float = 1.0

var state: GridState = GridState.NORMAL
var source_online: bool = true
var current_draw_kw: float = 0.0
var energy_used_kwh_equivalent: float = 0.0
var _consumers: Dictionary[StringName, Node] = {}
var _simulation_accumulator_s: float = 0.0
var _over_110_elapsed_s: float = 0.0
var _over_125_elapsed_s: float = 0.0


func _ready() -> void:
	source_online = starts_online
	if not source_online:
		_set_state(GridState.OFFLINE)
		_set_all_consumers_powered(false)


func _physics_process(delta: float) -> void:
	if multiplayer.has_multiplayer_peer() and not multiplayer.is_server():
		return
	_simulation_accumulator_s += delta
	while _simulation_accumulator_s >= SIMULATION_INTERVAL_S:
		_simulation_accumulator_s -= SIMULATION_INTERVAL_S
		_simulate_tick(SIMULATION_INTERVAL_S)


func register_consumer(consumer_id: StringName, consumer: Node) -> bool:
	assert(not consumer_id.is_empty(), "Power consumers require an ID")
	assert(consumer != null, "Power consumer must be a valid Node")
	assert(consumer.has_method(&"current_power_draw_kw"), "Power consumer must expose current_power_draw_kw")
	assert(consumer.has_method(&"set_power_available"), "Power consumer must expose set_power_available")
	var existing: Node = _consumers.get(consumer_id)
	if existing != null and is_instance_valid(existing) and existing != consumer:
		push_error("Power consumer ID is already registered: %s" % consumer_id)
		return false
	_consumers[consumer_id] = consumer
	consumer.call(&"set_power_available", source_online and state != GridState.TRIPPED)
	_recalculate_draw()
	load_updated.emit(current_draw_kw, available_power_kw())
	return true


func unregister_consumer(consumer_id: StringName, consumer: Node = null) -> void:
	if consumer != null and _consumers.get(consumer_id) != consumer:
		return
	_consumers.erase(consumer_id)
	_recalculate_draw()


func has_consumer(consumer_id: StringName) -> bool:
	var consumer: Node = _consumers.get(consumer_id)
	return consumer != null and is_instance_valid(consumer)


func registered_consumer_count() -> int:
	var count: int = 0
	for consumer: Node in _consumers.values():
		if consumer != null and is_instance_valid(consumer):
			count += 1
	return count


func available_power_kw() -> float:
	if not source_online:
		return 0.0
	return maxf(
		source_capacity_kw
			* (1.0 - transmission_loss_ratio - reserved_safety_margin_ratio),
		0.0
	)


func load_ratio() -> float:
	return current_draw_kw / maxf(available_power_kw(), 0.001)


func state_name() -> String:
	return GridState.keys()[state].capitalize()


func set_source_online(value: bool) -> bool:
	if source_online == value:
		return false
	source_online = value
	_over_110_elapsed_s = 0.0
	_over_125_elapsed_s = 0.0
	_recalculate_draw()
	if source_online:
		_set_state(_state_for_ratio(load_ratio()))
		_set_all_consumers_powered(state != GridState.TRIPPED)
	else:
		_set_state(GridState.OFFLINE)
		_set_all_consumers_powered(false)
	source_online_changed.emit(source_online)
	load_updated.emit(current_draw_kw, available_power_kw())
	return true


func reset_breaker() -> bool:
	if not source_online or state != GridState.TRIPPED:
		return false
	_recalculate_draw()
	if current_draw_kw > available_power_kw():
		return false
	_over_110_elapsed_s = 0.0
	_over_125_elapsed_s = 0.0
	_set_state(_state_for_ratio(load_ratio()))
	_set_all_consumers_powered(true)
	return true


func capture_persistent_state() -> Dictionary:
	return {
		"source_capacity_kw": source_capacity_kw,
		"source_online": source_online,
		"transmission_loss_ratio": transmission_loss_ratio,
		"reserved_safety_margin_ratio": reserved_safety_margin_ratio,
		"grid_state": state,
		"energy_used_kwh_equivalent": energy_used_kwh_equivalent,
	}


func restore_persistent_state(value: Dictionary) -> Error:
	var state_value: int = value.get("grid_state", -1)
	var energy_value: float = value.get("energy_used_kwh_equivalent", -1.0)
	if state_value < 0 or state_value >= GridState.size() or energy_value < 0.0:
		return ERR_INVALID_DATA
	source_capacity_kw = maxf(float(value.get("source_capacity_kw", source_capacity_kw)), 1.0)
	transmission_loss_ratio = clampf(
		float(value.get("transmission_loss_ratio", transmission_loss_ratio)),
		0.0,
		0.5
	)
	reserved_safety_margin_ratio = clampf(
		float(value.get("reserved_safety_margin_ratio", reserved_safety_margin_ratio)),
		0.0,
		0.5
	)
	energy_used_kwh_equivalent = energy_value
	source_online = bool(value.get("source_online", true))
	var restored_state: GridState = state_value as GridState
	if not source_online:
		restored_state = GridState.OFFLINE
	_set_state(restored_state)
	_set_all_consumers_powered(source_online and state != GridState.TRIPPED)
	source_online_changed.emit(source_online)
	load_updated.emit(current_draw_kw, available_power_kw())
	return OK


func apply_authoritative_snapshot(
	is_online: bool,
	state_value: int,
	draw_kw: float,
	energy_kwh: float
) -> Error:
	if (
		state_value < 0
		or state_value >= GridState.size()
		or not is_finite(draw_kw)
		or draw_kw < 0.0
		or not is_finite(energy_kwh)
		or energy_kwh < 0.0
	):
		return ERR_INVALID_DATA
	var previous_online: bool = source_online
	source_online = is_online
	current_draw_kw = draw_kw
	energy_used_kwh_equivalent = energy_kwh
	var next_state: GridState = state_value as GridState
	if not source_online:
		next_state = GridState.OFFLINE
	_set_state(next_state)
	_set_all_consumers_powered(source_online and state != GridState.TRIPPED)
	if previous_online != source_online:
		source_online_changed.emit(source_online)
	load_updated.emit(current_draw_kw, available_power_kw())
	return OK


func _simulate_tick(delta: float) -> void:
	_recalculate_draw()
	if not source_online:
		_set_state(GridState.OFFLINE)
		_set_all_consumers_powered(false)
		load_updated.emit(current_draw_kw, available_power_kw())
		return
	# The GDD scales real-time integration by 3.0 for the compressed game day.
	energy_used_kwh_equivalent += current_draw_kw * delta * 3.0 / 3600.0
	if state == GridState.TRIPPED:
		_set_all_consumers_powered(false)
		load_updated.emit(current_draw_kw, available_power_kw())
		return
	var ratio: float = load_ratio()
	_over_110_elapsed_s = _over_110_elapsed_s + delta if ratio > 1.10 else 0.0
	_over_125_elapsed_s = _over_125_elapsed_s + delta if ratio > 1.25 else 0.0
	var next_state: GridState = _state_for_ratio(ratio)
	if ratio > 1.25 and _over_125_elapsed_s >= breaker_trip_delay_s:
		next_state = GridState.TRIPPED
	elif ratio > 1.10 and _over_110_elapsed_s >= brownout_delay_s:
		next_state = GridState.BROWNOUT
	_set_state(next_state)
	_set_all_consumers_powered(state != GridState.TRIPPED)
	load_updated.emit(current_draw_kw, available_power_kw())


func _recalculate_draw() -> void:
	current_draw_kw = 0.0
	var invalid_ids: Array[StringName] = []
	for consumer_id: StringName in _consumers:
		var consumer: Node = _consumers[consumer_id]
		if not is_instance_valid(consumer):
			invalid_ids.append(consumer_id)
			continue
		current_draw_kw += maxf(float(consumer.call(&"current_power_draw_kw")), 0.0)
	for consumer_id: StringName in invalid_ids:
		_consumers.erase(consumer_id)


func _set_all_consumers_powered(powered: bool) -> void:
	for consumer_id: StringName in _consumers:
		var consumer: Node = _consumers[consumer_id]
		if is_instance_valid(consumer):
			consumer.call(&"set_power_available", powered)


func _state_for_ratio(ratio: float) -> GridState:
	if ratio < 0.75:
		return GridState.NORMAL
	if ratio <= 1.0:
		return GridState.CAPACITY_WARNING
	return GridState.OVERLOAD


func _set_state(next_state: GridState) -> void:
	if state == next_state:
		return
	var previous: GridState = state
	state = next_state
	grid_state_changed.emit(previous, state)
