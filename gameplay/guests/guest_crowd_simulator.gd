class_name GuestCrowdSimulator
extends Node3D


const BENCH_GROUP: StringName = &"park_bench"
const TRASH_BIN_GROUP: StringName = &"park_trash_bin"
const YAW_ONLY_ORIENTATION := preload(
	"res://core/world/yaw_only_orientation.gd"
)


signal guest_state_changed(guest_id: int, previous: GuestState, current: GuestState)
signal guest_destination_changed(
	guest_id: int,
	previous: Destination,
	current: Destination
)
signal active_count_changed(count: int)

enum GuestState {
	INACTIVE,
	WALKING,
	QUEUEING,
	CONSUMING,
	VISITING_RIDE,
	LEAVING,
}

enum Destination {
	ENTRANCE,
	CAROUSEL,
	PIRATE_SHIP,
	DRINK_KIOSK,
	TOILET,
	EXIT,
}

enum CarouselReaction {
	NONE,
	LOOK,
	FIDGET,
	CHEER,
}

@export var definition: GuestCrowdDefinition
@export_range(1, 300, 1) var guest_count: int = 15
@export var route: PackedVector3Array = PackedVector3Array([
	Vector3(-26, 0, 28),
	Vector3(-26, 0, -18),
	Vector3(24, 0, -18),
	Vector3(24, 0, 28),
])
@export var route_connections: PackedInt32Array = PackedInt32Array()
@export var route_is_loop: bool = true
@export var phase_manager_path: NodePath
@export var drink_kiosk_path: NodePath
@export var toilet_block_path: NodePath
@export var utility_cart_path: NodePath
@export var carousel_ride_path: NodePath = NodePath("../Carousel")
@export var pirate_ship_ride_path: NodePath = NodePath("../PirateShip")
@export var carousel_controller_path: NodePath = NodePath(
	"../Carousel/MaintenanceController"
)
@export_range(1.0, 20.0, 0.5) var cart_crowd_radius_m: float = 6.0
@export_group("Carousel Reaction Budget")
@export_range(2.0, 30.0, 0.5) var carousel_reaction_radius_m: float = 13.0
@export_range(1, 16, 1) var carousel_reaction_max_guests: int = 7
@export_range(0.1, 10.0, 0.1) var carousel_reaction_event_cooldown_s: float = 1.2
@export_range(1.0, 30.0, 0.5) var carousel_reaction_guest_cooldown_s: float = 8.0
@export_range(0.2, 5.0, 0.1) var carousel_look_duration_s: float = 1.4
@export_range(0.2, 5.0, 0.1) var carousel_fidget_duration_s: float = 1.1
@export_range(0.2, 5.0, 0.1) var carousel_cheer_duration_s: float = 1.6
@export_group("")
@export var entrance_position: Vector3 = Vector3(0, 0, 38)
@export var exit_position: Vector3 = Vector3(0, 0, 41)
@export var carousel_visit_position: Vector3 = Vector3(-18, 0, 6.5)
@export var pirate_ship_visit_position: Vector3 = Vector3(22, 0, 1.5)

var active_guest_count: int = 0
var completed_drink_visits: int = 0
var completed_toilet_visits: int = 0
var completed_ride_visits: int = 0
var _litter_units: int = 0

var _visuals: Array[MeshInstance3D] = []
var _positions: PackedVector3Array = PackedVector3Array()
var _targets: PackedVector3Array = PackedVector3Array()
var _states: PackedInt32Array = PackedInt32Array()
var _destinations: PackedInt32Array = PackedInt32Array()
var _fun: PackedFloat32Array = PackedFloat32Array()
var _thirst: PackedFloat32Array = PackedFloat32Array()
var _toilet_need: PackedFloat32Array = PackedFloat32Array()
var _rest: PackedFloat32Array = PackedFloat32Array()
var _decision_remaining_s: PackedFloat32Array = PackedFloat32Array()
var _target_lock_remaining_s: PackedFloat32Array = PackedFloat32Array()
var _action_remaining_s: PackedFloat32Array = PackedFloat32Array()
var _drink_cooldown_remaining_s: PackedFloat32Array = PackedFloat32Array()
var _toilet_cooldown_remaining_s: PackedFloat32Array = PackedFloat32Array()
var _personal_speed_factor: PackedFloat32Array = PackedFloat32Array()
var _visit_sequence: PackedInt32Array = PackedInt32Array()
var _route_graph: AStar3D = AStar3D.new()
var _guest_route_paths: Array[PackedVector3Array] = []
var _guest_route_indices: PackedInt32Array = PackedInt32Array()
var _carousel_reactions: PackedInt32Array = PackedInt32Array()
var _carousel_reaction_priorities: PackedInt32Array = PackedInt32Array()
var _carousel_reaction_remaining_s: PackedFloat32Array = PackedFloat32Array()
var _carousel_reaction_durations_s: PackedFloat32Array = PackedFloat32Array()
var _carousel_reaction_cooldowns_s: PackedFloat32Array = PackedFloat32Array()
var _carousel_reaction_phases: PackedFloat32Array = PackedFloat32Array()
var _carousel_reaction_targets: PackedVector3Array = PackedVector3Array()
var _visual_base_positions: PackedVector3Array = PackedVector3Array()
var _visual_base_scales: PackedVector3Array = PackedVector3Array()
var _visual_base_yaws: PackedFloat32Array = PackedFloat32Array()

var _simulation_accumulator_s: float = 0.0
var _runtime_replica_mode: bool = false
var _replica_from_positions: PackedVector3Array = PackedVector3Array()
var _replica_to_positions: PackedVector3Array = PackedVector3Array()
var _replica_interpolation_elapsed_s: float = 0.0
var _replica_interpolation_duration_s: float = 0.0
var _day_number: int = 1
var _park_is_closing: bool = false
var _restoring_persistent_state: bool = false
var _phase_manager: GamePhaseManager = null
var _drink_kiosk: DrinkKiosk = null
var _toilet_block: ToiletBlock = null
var _utility_cart: UtilityCart = null
var _carousel_ride: RideStateMachine = null
var _pirate_ship_ride: RideStateMachine = null
var _carousel_controller: CarouselMaintenanceController = null
var _carousel_reaction_event_cooldown_remaining_s: float = 0.0
var _carousel_success_reaction_played: bool = false


func _ready() -> void:
	assert(definition != null, "GuestCrowdSimulator requires a GuestCrowdDefinition")
	assert(route.size() >= 2, "GuestCrowdSimulator requires at least two route points")
	assert(
		definition.decision_interval_min_s <= definition.decision_interval_max_s,
		"Guest decision interval range is invalid"
	)
	_phase_manager = get_node_or_null(phase_manager_path) as GamePhaseManager
	_drink_kiosk = get_node_or_null(drink_kiosk_path) as DrinkKiosk
	_toilet_block = get_node_or_null(toilet_block_path) as ToiletBlock
	_utility_cart = get_node_or_null(utility_cart_path) as UtilityCart
	_carousel_ride = get_node_or_null(carousel_ride_path) as RideStateMachine
	_pirate_ship_ride = get_node_or_null(pirate_ship_ride_path) as RideStateMachine
	_carousel_controller = get_node_or_null(
		carousel_controller_path
	) as CarouselMaintenanceController
	if _carousel_controller == null and _carousel_ride != null:
		_carousel_controller = _carousel_ride.find_child(
			"MaintenanceController",
			true,
			false
		) as CarouselMaintenanceController
	_connect_dependencies()
	_rebuild_route_graph()
	_rebuild_visuals()
	if _phase_manager != null:
		_day_number = _phase_manager.day_number
		_park_is_closing = _phase_manager.current_phase in [
			GamePhaseManager.Phase.PREPARATION,
			GamePhaseManager.Phase.CLOSING,
			GamePhaseManager.Phase.SUMMARY,
		]


func _exit_tree() -> void:
	if (
		_carousel_controller != null
		and _carousel_controller.guest_reaction_requested.is_connected(
			_on_carousel_guest_reaction_requested
		)
	):
		_carousel_controller.guest_reaction_requested.disconnect(
			_on_carousel_guest_reaction_requested
		)


func _physics_process(delta: float) -> void:
	if _runtime_replica_mode:
		return
	_simulation_accumulator_s += minf(delta, 0.25)
	while _simulation_accumulator_s >= definition.simulation_step_s:
		_simulation_accumulator_s -= definition.simulation_step_s
		_simulate_semantics(definition.simulation_step_s)
	_update_movement(delta)


func _process(delta: float) -> void:
	_update_carousel_reactions(delta)
	if not _runtime_replica_mode or _replica_interpolation_duration_s <= 0.0:
		return
	_replica_interpolation_elapsed_s = minf(
		_replica_interpolation_elapsed_s + delta,
		_replica_interpolation_duration_s
	)
	var interpolation_weight: float = (
		_replica_interpolation_elapsed_s / _replica_interpolation_duration_s
	)
	for index: int in guest_count:
		var interpolated_position: Vector3 = _replica_from_positions[index].lerp(
			_replica_to_positions[index],
			interpolation_weight
		)
		_apply_replica_visual_position(index, interpolated_position)
	if interpolation_weight >= 1.0:
		_replica_interpolation_duration_s = 0.0


func set_runtime_replica_mode(enabled: bool) -> void:
	_runtime_replica_mode = enabled
	if not enabled:
		_replica_interpolation_duration_s = 0.0
		_replica_interpolation_elapsed_s = 0.0
		for index: int in guest_count:
			_apply_replica_visual_position(index, _positions[index])
			_set_destination(index, _destinations[index] as Destination)


func capture_runtime_snapshot() -> Dictionary:
	var packed_states := PackedByteArray()
	var packed_destinations := PackedByteArray()
	packed_states.resize(guest_count)
	packed_destinations.resize(guest_count)
	for index: int in guest_count:
		packed_states[index] = _states[index]
		packed_destinations[index] = _destinations[index]
	return {
		"guest_count": guest_count,
		"active_count": active_guest_count,
		"positions": _positions.duplicate(),
		"states": packed_states,
		"destinations": packed_destinations,
	}


func is_runtime_snapshot_valid(snapshot: Dictionary) -> bool:
	var positions_value: Variant = snapshot.get("positions")
	var states_value: Variant = snapshot.get("states")
	var destinations_value: Variant = snapshot.get("destinations")
	if (
		typeof(snapshot.get("guest_count")) != TYPE_INT
		or typeof(snapshot.get("active_count")) != TYPE_INT
		or typeof(positions_value) != TYPE_PACKED_VECTOR3_ARRAY
		or typeof(states_value) != TYPE_PACKED_BYTE_ARRAY
		or typeof(destinations_value) != TYPE_PACKED_BYTE_ARRAY
	):
		return false
	var snapshot_guest_count: int = int(snapshot["guest_count"])
	var snapshot_active_count: int = int(snapshot["active_count"])
	var positions: PackedVector3Array = positions_value as PackedVector3Array
	var states: PackedByteArray = states_value as PackedByteArray
	var destinations: PackedByteArray = destinations_value as PackedByteArray
	if (
		snapshot_guest_count != guest_count
		or snapshot_active_count < 0
		or snapshot_active_count > guest_count
		or positions.size() != guest_count
		or states.size() != guest_count
		or destinations.size() != guest_count
	):
		return false
	for index: int in guest_count:
		if (
			not positions[index].is_finite()
			or states[index] < 0
			or states[index] >= GuestState.size()
			or destinations[index] < 0
			or destinations[index] >= Destination.size()
		):
			return false
	return true


func apply_runtime_snapshot(
	snapshot: Dictionary,
	interpolation_duration_s: float = 0.1
) -> Error:
	if (
		not is_runtime_snapshot_valid(snapshot)
		or not is_finite(interpolation_duration_s)
		or interpolation_duration_s < 0.0
	):
		return ERR_INVALID_DATA
	var positions: PackedVector3Array = snapshot["positions"] as PackedVector3Array
	var states: PackedByteArray = snapshot["states"] as PackedByteArray
	var destinations: PackedByteArray = snapshot["destinations"] as PackedByteArray
	_replica_from_positions.resize(guest_count)
	_replica_to_positions = positions.duplicate()
	for index: int in guest_count:
		_replica_from_positions[index] = guest_visual_position(index)
		var previous_state: GuestState = _states[index] as GuestState
		var next_state: GuestState = states[index] as GuestState
		var previous_destination: Destination = _destinations[index] as Destination
		var next_destination: Destination = destinations[index] as Destination
		if previous_state != next_state:
			guest_state_changed.emit(index, previous_state, next_state)
		if previous_destination != next_destination:
			guest_destination_changed.emit(index, previous_destination, next_destination)
	var previous_active_count: int = active_guest_count
	active_guest_count = int(snapshot["active_count"])
	_positions = positions.duplicate()
	for index: int in guest_count:
		_states[index] = states[index]
		_destinations[index] = destinations[index]
	for index: int in guest_count:
		_visuals[index].visible = (
			index < active_guest_count and _states[index] != GuestState.INACTIVE
		)
	if previous_active_count != active_guest_count:
		active_count_changed.emit(active_guest_count)
	_replica_interpolation_elapsed_s = 0.0
	_replica_interpolation_duration_s = interpolation_duration_s
	if is_zero_approx(interpolation_duration_s):
		for index: int in guest_count:
			_apply_replica_visual_position(index, _replica_to_positions[index])
		_replica_interpolation_duration_s = 0.0
	return OK


func guest_visual_position(guest_id: int) -> Vector3:
	if guest_id < 0 or guest_id >= _visuals.size():
		return Vector3.ZERO
	return _visuals[guest_id].position - Vector3.UP * 0.75


func set_active_guest_count(value: int) -> void:
	if _runtime_replica_mode:
		return
	var next_count: int = clampi(value, 0, guest_count)
	if next_count == active_guest_count:
		return
	var previous_count: int = active_guest_count
	if next_count < previous_count:
		for index: int in range(next_count, previous_count):
			_deactivate_guest(index)
	active_guest_count = next_count
	if next_count > previous_count:
		for index: int in range(previous_count, next_count):
			_activate_guest(index)
	active_count_changed.emit(active_guest_count)


func set_day_context(day_number: int, park_open: bool, closing: bool = false) -> void:
	if _runtime_replica_mode:
		return
	_day_number = maxi(day_number, 1)
	_park_is_closing = closing or not park_open
	if closing:
		_send_all_guests_to_exit()


func visible_guest_count() -> int:
	var count: int = 0
	for index: int in active_guest_count:
		if _states[index] != GuestState.INACTIVE:
			count += 1
	return count


func guest_state(guest_id: int) -> GuestState:
	if guest_id < 0 or guest_id >= guest_count:
		return GuestState.INACTIVE
	return _states[guest_id] as GuestState


func guest_destination(guest_id: int) -> Destination:
	if guest_id < 0 or guest_id >= guest_count:
		return Destination.EXIT
	return _destinations[guest_id] as Destination


func guest_needs(guest_id: int) -> Dictionary:
	if guest_id < 0 or guest_id >= guest_count:
		return {}
	return {
		"fun": _fun[guest_id],
		"thirst": _thirst[guest_id],
		"toilet": _toilet_need[guest_id],
		"rest": _rest[guest_id],
	}


func nearest_available_bench(from_world_position: Vector3) -> ParkBench:
	if not from_world_position.is_finite():
		return null
	var nearest: ParkBench = null
	var nearest_distance_m: float = definition.bench_coverage_m
	for node: Node in get_tree().get_nodes_in_group(BENCH_GROUP):
		var bench := node as ParkBench
		if bench == null or not bench.has_available_seat():
			continue
		var distance_m: float = bench.global_position.distance_to(from_world_position)
		if distance_m <= nearest_distance_m:
			nearest = bench
			nearest_distance_m = distance_m
	return nearest


func begin_bench_rest(guest_id: int, bench: ParkBench) -> bool:
	return (
		_is_active_guest(guest_id)
		and bench != null
		and bench.is_in_group(BENCH_GROUP)
		and bench.global_position.distance_to(to_global(_positions[guest_id]))
		<= definition.bench_coverage_m
		and bench.try_seat_guest(guest_id)
	)


func apply_bench_rest(guest_id: int, delta: float) -> bool:
	if not _is_active_guest(guest_id) or not is_finite(delta) or delta <= 0.0:
		return false
	_rest[guest_id] = minf(
		_rest[guest_id] + definition.bench_rest_gain_per_s * delta,
		100.0
	)
	return true


func end_bench_rest(guest_id: int, bench: ParkBench) -> bool:
	return bench != null and bench.release_guest(guest_id)


func record_drink_litter(guest_id: int) -> bool:
	if not _is_active_guest(guest_id) or not _is_host_authority():
		return false
	var guest_world_position: Vector3 = to_global(_positions[guest_id])
	for node: Node in get_tree().get_nodes_in_group(TRASH_BIN_GROUP):
		var trash_bin := node as ParkTrashBin
		if trash_bin != null and trash_bin.try_dispose_litter(guest_world_position):
			return false
	_litter_units += 1
	return true


func litter_count() -> int:
	return _litter_units


func average_satisfaction() -> float:
	var visible_count: int = 0
	var satisfaction_total: float = 0.0
	for guest_id: int in active_guest_count:
		if _states[guest_id] == GuestState.INACTIVE:
			continue
		visible_count += 1
		satisfaction_total += (
			_fun[guest_id]
			+ _thirst[guest_id]
			+ _toilet_need[guest_id]
			+ _rest[guest_id]
		) * 0.25
	return satisfaction_total / maxf(float(visible_count), 1.0)


func destination_counts() -> Dictionary:
	var counts: Dictionary = {}
	for destination_name: String in Destination.keys():
		counts[destination_name] = 0
	for index: int in active_guest_count:
		if _states[index] == GuestState.INACTIVE:
			continue
		var destination_name: String = Destination.keys()[_destinations[index]]
		counts[destination_name] = int(counts[destination_name]) + 1
	return counts


func capture_persistent_state() -> Dictionary:
	var active_visible_count: int = visible_guest_count()
	var denominator: float = maxf(float(active_visible_count), 1.0)
	var fun_total: float = 0.0
	var thirst_total: float = 0.0
	var toilet_total: float = 0.0
	var rest_total: float = 0.0
	var runtime_guests: Array[Dictionary] = []
	for index: int in guest_count:
		runtime_guests.append({
			"id": index,
			"position": _vector3_to_array(_positions[index]),
			"target": _vector3_to_array(_targets[index]),
			"state": _states[index],
			"destination": _destinations[index],
			"fun": _fun[index],
			"thirst": _thirst[index],
			"toilet": _toilet_need[index],
			"rest": _rest[index],
			"decision_remaining_s": _decision_remaining_s[index],
			"target_lock_remaining_s": _target_lock_remaining_s[index],
			"action_remaining_s": _action_remaining_s[index],
			"drink_cooldown_remaining_s": _drink_cooldown_remaining_s[index],
			"toilet_cooldown_remaining_s": _toilet_cooldown_remaining_s[index],
			"personal_speed_factor": _personal_speed_factor[index],
			"visit_sequence": _visit_sequence[index],
		})
	for index: int in active_guest_count:
		if _states[index] == GuestState.INACTIVE:
			continue
		fun_total += _fun[index]
		thirst_total += _thirst[index]
		toilet_total += _toilet_need[index]
		rest_total += _rest[index]
	return {
		"total_count": guest_count,
		"full_tier_count": active_visible_count,
		"reduced_tier_count": 0,
		"aggregate_tier_count": 0,
		"active_count": active_guest_count,
		"visible_count": active_visible_count,
		"day_number": _day_number,
		"park_is_closing": _park_is_closing,
		"average_fun": fun_total / denominator,
		"average_thirst": thirst_total / denominator,
		"average_toilet": toilet_total / denominator,
		"average_rest": rest_total / denominator,
		"average_satisfaction": average_satisfaction(),
		"destination_counts": destination_counts(),
		"completed_drink_visits": completed_drink_visits,
		"completed_toilet_visits": completed_toilet_visits,
		"completed_ride_visits": completed_ride_visits,
		"litter_units": _litter_units,
		"runtime_guests": runtime_guests,
	}


func restore_persistent_state(value: Dictionary) -> Error:
	var count_value: Variant = value.get("total_count")
	if not _is_integer_number(count_value):
		return ERR_INVALID_DATA
	var next_count: int = int(count_value)
	var active_count_value: Variant = value.get("active_count", next_count)
	if not _is_integer_number(active_count_value):
		return ERR_INVALID_DATA
	var next_active_count: int = int(active_count_value)
	if (
		next_count < 1
		or next_count > 300
		or next_active_count < 0
		or next_active_count > next_count
	):
		return ERR_INVALID_DATA
	var day_number_value: Variant = value.get("day_number", 1)
	if not _is_integer_number(day_number_value):
		return ERR_INVALID_DATA
	var next_day_number: int = int(day_number_value)
	if next_day_number < 1:
		return ERR_INVALID_DATA
	var runtime_guests_value: Variant = value.get("runtime_guests")
	if runtime_guests_value != null:
		if not _is_exact_guest_state_valid(
			runtime_guests_value,
			next_count,
			next_active_count
		):
			return ERR_INVALID_DATA
		return _restore_exact_guest_state(
			value,
			runtime_guests_value as Array,
			next_count,
			next_active_count,
			next_day_number
		)
	# Compatibility path for pre-exact saves. These saves only carried aggregate
	# counts, so guests are deterministically respawned instead of inventing
	# queue ownership that was never persisted.
	_restoring_persistent_state = true
	_cancel_all_service_reservations()
	if guest_count != next_count:
		active_guest_count = 0
		guest_count = next_count
		_rebuild_visuals()
	else:
		set_active_guest_count(0)
	_day_number = next_day_number
	completed_drink_visits = maxi(int(value.get("completed_drink_visits", 0)), 0)
	completed_toilet_visits = maxi(int(value.get("completed_toilet_visits", 0)), 0)
	completed_ride_visits = maxi(int(value.get("completed_ride_visits", 0)), 0)
	_litter_units = maxi(int(value.get("litter_units", 0)), 0)
	_restoring_persistent_state = false
	set_active_guest_count(next_active_count)
	return OK


func _is_exact_guest_state_valid(
	value: Variant,
	expected_count: int,
	expected_active_count: int
) -> bool:
	if typeof(value) != TYPE_ARRAY or (value as Array).size() != expected_count:
		return false
	for index: int in expected_count:
		var guest_value: Variant = (value as Array)[index]
		if typeof(guest_value) != TYPE_DICTIONARY:
			return false
		var guest: Dictionary = guest_value as Dictionary
		if not _is_integer_number(guest.get("id")) or int(guest["id"]) != index:
			return false
		if (
			not _is_persistent_vector3(guest.get("position"))
			or not _is_persistent_vector3(guest.get("target"))
			or not _is_integer_number(guest.get("state"))
			or not _is_integer_number(guest.get("destination"))
		):
			return false
		var state_value: int = int(guest["state"])
		var destination_value: int = int(guest["destination"])
		if (
			state_value < 0
			or state_value >= GuestState.size()
			or destination_value < 0
			or destination_value >= Destination.size()
			or (index >= expected_active_count and state_value != GuestState.INACTIVE)
		):
			return false
		for need_key: String in ["fun", "thirst", "toilet", "rest"]:
			var need_value: Variant = guest.get(need_key)
			if (
				not _is_finite_number(need_value)
				or float(need_value) < 0.0
				or float(need_value) > 100.0
			):
				return false
		if not _is_finite_number(guest.get("decision_remaining_s")):
			return false
		for timer_key: String in [
			"target_lock_remaining_s",
			"action_remaining_s",
			"drink_cooldown_remaining_s",
			"toilet_cooldown_remaining_s",
		]:
			var timer_value: Variant = guest.get(timer_key)
			if not _is_finite_number(timer_value) or float(timer_value) < 0.0:
				return false
		var speed_value: Variant = guest.get("personal_speed_factor")
		if (
			not _is_finite_number(speed_value)
			or float(speed_value) < 0.0
			or (state_value != GuestState.INACTIVE and float(speed_value) <= 0.0)
		):
			return false
		var visit_sequence_value: Variant = guest.get("visit_sequence")
		if not _is_integer_number(visit_sequence_value) or int(visit_sequence_value) < 0:
			return false
	return true


func _restore_exact_guest_state(
	value: Dictionary,
	runtime_guests: Array,
	next_count: int,
	next_active_count: int,
	next_day_number: int
) -> Error:
	_restoring_persistent_state = true
	_cancel_all_service_reservations()
	var previous_active_count: int = active_guest_count
	if guest_count != next_count:
		active_guest_count = 0
		guest_count = next_count
		_rebuild_visuals()
	else:
		for visual: MeshInstance3D in _visuals:
			visual.visible = false
	_resize_runtime_arrays(next_count)
	for index: int in next_count:
		var guest: Dictionary = runtime_guests[index] as Dictionary
		_positions[index] = _persistent_array_to_vector3(guest["position"] as Array)
		_targets[index] = _persistent_array_to_vector3(guest["target"] as Array)
		_states[index] = int(guest["state"])
		_destinations[index] = int(guest["destination"])
		_fun[index] = float(guest["fun"])
		_thirst[index] = float(guest["thirst"])
		_toilet_need[index] = float(guest["toilet"])
		_rest[index] = float(guest["rest"])
		_decision_remaining_s[index] = float(guest["decision_remaining_s"])
		_target_lock_remaining_s[index] = float(guest["target_lock_remaining_s"])
		_action_remaining_s[index] = float(guest["action_remaining_s"])
		_drink_cooldown_remaining_s[index] = float(guest["drink_cooldown_remaining_s"])
		_toilet_cooldown_remaining_s[index] = float(guest["toilet_cooldown_remaining_s"])
		_personal_speed_factor[index] = float(guest["personal_speed_factor"])
		_visit_sequence[index] = int(guest["visit_sequence"])
	active_guest_count = next_active_count
	_day_number = next_day_number
	_park_is_closing = bool(value.get("park_is_closing", false))
	completed_drink_visits = maxi(int(value.get("completed_drink_visits", 0)), 0)
	completed_toilet_visits = maxi(int(value.get("completed_toilet_visits", 0)), 0)
	completed_ride_visits = maxi(int(value.get("completed_ride_visits", 0)), 0)
	_litter_units = maxi(int(value.get("litter_units", 0)), 0)
	_simulation_accumulator_s = 0.0
	for index: int in guest_count:
		_visuals[index].visible = (
			index < active_guest_count and _states[index] != GuestState.INACTIVE
		)
		if _states[index] in [GuestState.WALKING, GuestState.LEAVING]:
			_rebuild_guest_route(index)
		else:
			_clear_guest_route(index)
		_update_visual_transform(index, false)
	_restoring_persistent_state = false
	if previous_active_count != active_guest_count:
		active_count_changed.emit(active_guest_count)
	return OK


func _is_finite_number(value: Variant) -> bool:
	return typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(value))


func _is_integer_number(value: Variant) -> bool:
	return _is_finite_number(value) and is_equal_approx(float(value), float(int(value)))


func _is_persistent_vector3(value: Variant) -> bool:
	if typeof(value) != TYPE_ARRAY or (value as Array).size() != 3:
		return false
	for component: Variant in value as Array:
		if not _is_finite_number(component):
			return false
	return true


func _vector3_to_array(value: Vector3) -> Array[float]:
	return [value.x, value.y, value.z]


func _persistent_array_to_vector3(value: Array) -> Vector3:
	return Vector3(float(value[0]), float(value[1]), float(value[2]))


func _connect_dependencies() -> void:
	if _phase_manager != null:
		_phase_manager.phase_changed.connect(_on_phase_changed)
	if _drink_kiosk != null:
		_drink_kiosk.guest_service_started.connect(_on_drink_service_started)
		_drink_kiosk.guest_served.connect(_on_drink_served)
		_drink_kiosk.guest_service_cancelled.connect(_on_drink_service_cancelled)
	if _toilet_block != null:
		_toilet_block.guest_service_started.connect(_on_toilet_service_started)
		_toilet_block.guest_served.connect(_on_toilet_served)
		_toilet_block.guest_service_cancelled.connect(_on_toilet_service_cancelled)
	if _carousel_controller != null:
		_carousel_controller.guest_reaction_requested.connect(
			_on_carousel_guest_reaction_requested
		)
	_connect_ride(_carousel_ride, Destination.CAROUSEL)
	_connect_ride(_pirate_ship_ride, Destination.PIRATE_SHIP)


func _connect_ride(ride: RideStateMachine, destination: Destination) -> void:
	if ride == null:
		return
	ride.npc_guests_boarded.connect(_on_ride_npc_guests_boarded.bind(destination, ride))
	ride.npc_guests_released.connect(_on_ride_npc_guests_released.bind(destination, ride))


func _rebuild_visuals() -> void:
	var requested_active_count: int = mini(active_guest_count, guest_count)
	active_guest_count = 0
	for visual: MeshInstance3D in _visuals:
		visual.free()
	_visuals.clear()
	_resize_runtime_arrays(guest_count)
	var shared_mesh := CapsuleMesh.new()
	shared_mesh.radius = 0.24
	shared_mesh.height = 1.5
	var shared_materials: Array[StandardMaterial3D] = []
	for palette_index: int in 8:
		var material := StandardMaterial3D.new()
		material.albedo_color = Color.from_hsv(
			fmod(float(palette_index) * 0.137, 1.0),
			0.58,
			0.88
		)
		shared_materials.append(material)
	for index: int in guest_count:
		var visual := MeshInstance3D.new()
		visual.name = "Guest%03d" % index
		visual.mesh = shared_mesh
		visual.material_override = shared_materials[index % shared_materials.size()]
		visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		visual.visible = false
		add_child(visual)
		_visuals.append(visual)
		_states[index] = GuestState.INACTIVE
		_destinations[index] = Destination.ENTRANCE
		_positions[index] = _spawn_position(index)
		_targets[index] = entrance_position
		_update_visual_transform(index, false)
	set_active_guest_count(requested_active_count)


func _resize_runtime_arrays(size: int) -> void:
	_positions.resize(size)
	_targets.resize(size)
	_states.resize(size)
	_destinations.resize(size)
	_fun.resize(size)
	_thirst.resize(size)
	_toilet_need.resize(size)
	_rest.resize(size)
	_decision_remaining_s.resize(size)
	_target_lock_remaining_s.resize(size)
	_action_remaining_s.resize(size)
	_drink_cooldown_remaining_s.resize(size)
	_toilet_cooldown_remaining_s.resize(size)
	_personal_speed_factor.resize(size)
	_visit_sequence.resize(size)
	_guest_route_paths.resize(size)
	_guest_route_indices.resize(size)
	_carousel_reactions.resize(size)
	_carousel_reaction_priorities.resize(size)
	_carousel_reaction_remaining_s.resize(size)
	_carousel_reaction_durations_s.resize(size)
	_carousel_reaction_cooldowns_s.resize(size)
	_carousel_reaction_phases.resize(size)
	_carousel_reaction_targets.resize(size)
	_visual_base_positions.resize(size)
	_visual_base_scales.resize(size)
	_visual_base_yaws.resize(size)
	for index: int in size:
		_guest_route_paths[index] = PackedVector3Array()
		_guest_route_indices[index] = 0
		_carousel_reactions[index] = CarouselReaction.NONE
		_carousel_reaction_priorities[index] = 0
		_carousel_reaction_remaining_s[index] = 0.0
		_carousel_reaction_durations_s[index] = 0.0
		_carousel_reaction_cooldowns_s[index] = 0.0
		_carousel_reaction_phases[index] = 0.0
		_carousel_reaction_targets[index] = Vector3.ZERO
		_visual_base_positions[index] = Vector3.ZERO
		_visual_base_scales[index] = Vector3.ONE
		_visual_base_yaws[index] = 0.0
	_carousel_reaction_event_cooldown_remaining_s = 0.0


func _activate_guest(index: int) -> void:
	_positions[index] = _spawn_position(index)
	_targets[index] = entrance_position
	_fun[index] = lerpf(
		definition.fun_start_min,
		definition.fun_start_max,
		_deterministic_fraction(index, 11)
	)
	_thirst[index] = lerpf(
		definition.thirst_start_min,
		definition.thirst_start_max,
		_deterministic_fraction(index, 23)
	)
	_toilet_need[index] = lerpf(
		definition.toilet_start_min,
		definition.toilet_start_max,
		_deterministic_fraction(index, 37)
	)
	_rest[index] = lerpf(
		definition.rest_start_min,
		definition.rest_start_max,
		_deterministic_fraction(index, 41)
	)
	_personal_speed_factor[index] = lerpf(
		1.2 / definition.walking_speed_mps,
		1.75 / definition.walking_speed_mps,
		_deterministic_fraction(index, 47)
	)
	_decision_remaining_s[index] = _decision_interval_for(index)
	_target_lock_remaining_s[index] = 0.0
	_action_remaining_s[index] = 0.0
	_drink_cooldown_remaining_s[index] = 0.0
	_toilet_cooldown_remaining_s[index] = 0.0
	_visit_sequence[index] = 0
	_visuals[index].visible = true
	_set_state(index, GuestState.WALKING)
	if _park_is_closing:
		_set_destination(index, Destination.EXIT)
		_set_state(index, GuestState.LEAVING)
	else:
		_choose_destination(index)
	_update_visual_transform(index, false)


func _deactivate_guest(index: int) -> void:
	_cancel_ride_reservation(index, &"guest_inactive")
	_clear_carousel_reaction(index)
	_set_state(index, GuestState.INACTIVE)
	if _drink_kiosk != null:
		_drink_kiosk.cancel_guest(index, &"guest_inactive")
	if _toilet_block != null:
		_toilet_block.cancel_guest(index, &"guest_inactive")
	_visuals[index].visible = false


func _simulate_semantics(delta: float) -> void:
	for index: int in active_guest_count:
		var state: GuestState = _states[index] as GuestState
		if state == GuestState.INACTIVE:
			continue
		_fun[index] = maxf(_fun[index] - definition.fun_decay_per_s * delta, 0.0)
		_thirst[index] = maxf(
			_thirst[index] - definition.thirst_decay_per_s * delta,
			0.0
		)
		_toilet_need[index] = maxf(
			_toilet_need[index] - definition.toilet_decay_per_s * delta,
			0.0
		)
		_rest[index] = maxf(_rest[index] - definition.rest_decay_per_s * delta, 0.0)
		_drink_cooldown_remaining_s[index] = maxf(
			_drink_cooldown_remaining_s[index] - delta,
			0.0
		)
		_toilet_cooldown_remaining_s[index] = maxf(
			_toilet_cooldown_remaining_s[index] - delta,
			0.0
		)
		_target_lock_remaining_s[index] = maxf(
			_target_lock_remaining_s[index] - delta,
			0.0
		)
		_decision_remaining_s[index] -= delta
		if (
			state == GuestState.WALKING
			and _decision_remaining_s[index] <= 0.0
			and is_zero_approx(_target_lock_remaining_s[index])
		):
			_choose_destination(index)
	_update_cart_crowd_proximity()


func _update_movement(delta: float) -> void:
	for index: int in active_guest_count:
		var state: GuestState = _states[index] as GuestState
		if state == GuestState.INACTIVE:
			continue
		if state in [GuestState.QUEUEING, GuestState.CONSUMING, GuestState.VISITING_RIDE]:
			_update_service_target(index)
		if state in [
			GuestState.WALKING,
			GuestState.QUEUEING,
			GuestState.CONSUMING,
			GuestState.LEAVING,
		]:
			var target: Vector3 = _movement_target(index, state)
			var offset: Vector3 = target - _positions[index]
			offset.y = 0.0
			if offset.length_squared() <= 0.04:
				_positions[index] = Vector3(target.x, 0.0, target.z)
				if state in [GuestState.WALKING, GuestState.LEAVING]:
					if not _advance_guest_route(index):
						_handle_arrival(index)
			else:
				var speed: float = (
					definition.walking_speed_mps * _personal_speed_factor[index]
				)
				_positions[index] += offset.normalized() * minf(speed * delta, offset.length())
				_update_visual_transform(index, true)
		elif state == GuestState.VISITING_RIDE:
			var ride: RideStateMachine = _ride_for_destination(
				_destinations[index] as Destination
			)
			if ride != null and ride.is_npc_guest_boarded(index):
				var seat_transform: Transform3D = ride.npc_guest_world_transform(index)
				_positions[index] = to_local(seat_transform.origin)
				_targets[index] = _positions[index]
				_update_seated_visual_transform(index, seat_transform)
			else:
				_positions[index] = _targets[index]
				_update_visual_transform(index, false)


func _update_service_target(index: int) -> void:
	match _destinations[index] as Destination:
		Destination.DRINK_KIOSK:
			if _drink_kiosk != null and _drink_kiosk.has_guest(index):
				_targets[index] = to_local(_drink_kiosk.get_guest_world_position(index))
		Destination.TOILET:
			if _toilet_block != null and _toilet_block.has_guest(index):
				_targets[index] = to_local(_toilet_block.get_guest_world_position(index))
		Destination.CAROUSEL, Destination.PIRATE_SHIP:
			var ride: RideStateMachine = _ride_for_destination(
				_destinations[index] as Destination
			)
			if ride != null and ride.has_npc_guest(index):
				_targets[index] = to_local(ride.npc_guest_world_position(index))


func _handle_arrival(index: int) -> void:
	match _destinations[index] as Destination:
		Destination.ENTRANCE:
			_choose_destination(index)
		Destination.CAROUSEL, Destination.PIRATE_SHIP:
			var ride_destination: Destination = _destinations[index] as Destination
			var ride: RideStateMachine = _ride_for_destination(ride_destination)
			if ride != null and ride.try_join_npc_queue(index):
				_set_state(index, GuestState.QUEUEING)
				_update_service_target(index)
			else:
				_choose_destination(index, ride_destination)
		Destination.DRINK_KIOSK:
			if _drink_kiosk != null and _drink_kiosk.try_join_queue(index):
				_set_state(index, GuestState.QUEUEING)
				_update_service_target(index)
			else:
				_choose_destination(index, Destination.DRINK_KIOSK)
		Destination.TOILET:
			if _toilet_block != null and _toilet_block.try_join_queue(index):
				_set_state(index, GuestState.QUEUEING)
				_update_service_target(index)
			else:
				_choose_destination(index, Destination.TOILET)
		Destination.EXIT:
			_set_state(index, GuestState.INACTIVE)
			_visuals[index].visible = false


func _choose_destination(
	index: int,
	excluded: Destination = Destination.ENTRANCE
) -> void:
	if _park_is_closing:
		_set_destination(index, Destination.EXIT)
		_set_state(index, GuestState.LEAVING)
		return
	var ride_preference: Destination = (
		Destination.CAROUSEL
		if (index + _visit_sequence[index]) % 2 == 0
		else Destination.PIRATE_SHIP
	)
	var carousel_score: float = (100.0 - _fun[index]) / 50.0
	var pirate_score: float = carousel_score
	if ride_preference == Destination.CAROUSEL:
		carousel_score += 0.38
	else:
		pirate_score += 0.38
	if _carousel_ride == null or not _carousel_ride.can_accept_npc_guest():
		carousel_score = -999.0
	else:
		carousel_score -= _carousel_ride.expected_wait_seconds_for_npc() / 180.0
	if _pirate_ship_ride == null or not _pirate_ship_ride.can_accept_npc_guest():
		pirate_score = -999.0
	else:
		pirate_score -= _pirate_ship_ride.expected_wait_seconds_for_npc() / 180.0
	var drink_score: float = -999.0
	if (
		_drink_kiosk != null
		and _drink_kiosk.is_available()
		and is_zero_approx(_drink_cooldown_remaining_s[index])
	):
		drink_score = (100.0 - _thirst[index]) / 45.0
		drink_score -= _drink_kiosk.expected_wait_seconds_for() / 45.0
		if _thirst[index] <= definition.thirst_need_fit_threshold:
			drink_score += 0.75
		if _thirst[index] <= definition.thirst_critical:
			drink_score += 2.0
	var toilet_score: float = -999.0
	if (
		_toilet_block != null
		and _toilet_block.is_available()
		and is_zero_approx(_toilet_cooldown_remaining_s[index])
	):
		toilet_score = (100.0 - _toilet_need[index]) / 38.0
		toilet_score -= _toilet_block.expected_wait_seconds_for() / 70.0
		if _toilet_need[index] <= definition.toilet_need_fit_threshold:
			toilet_score += 0.9
		if _toilet_need[index] <= definition.toilet_critical:
			toilet_score += 2.5
	var segment_bucket: int = index % 10
	if segment_bucket in [0, 1, 2]:
		drink_score += definition.segment_preference_bonus
	elif segment_bucket in [3, 4, 5]:
		toilet_score += definition.segment_preference_bonus
	var candidates: Array[Destination] = [
		Destination.CAROUSEL,
		Destination.PIRATE_SHIP,
		Destination.DRINK_KIOSK,
		Destination.TOILET,
	]
	var scores: PackedFloat32Array = PackedFloat32Array([
		carousel_score,
		pirate_score,
		drink_score,
		toilet_score,
	])
	var best_destination: Destination = Destination.ENTRANCE
	var best_score: float = -1000.0
	var found_available_destination: bool = false
	for candidate_index: int in candidates.size():
		if candidates[candidate_index] == excluded:
			continue
		var tie_breaker: float = _deterministic_fraction(
			index,
			_visit_sequence[index] * 17 + candidate_index * 7
		) * 0.12
		var candidate_score: float = scores[candidate_index] + tie_breaker
		if candidate_score <= -998.0:
			continue
		if candidate_score > best_score:
			best_score = candidate_score
			best_destination = candidates[candidate_index]
			found_available_destination = true
	if not found_available_destination:
		_set_destination(index, Destination.EXIT)
		_set_state(index, GuestState.LEAVING)
		return
	_set_destination(index, best_destination)
	_set_state(index, GuestState.WALKING)
	_target_lock_remaining_s[index] = definition.target_lock_s
	_decision_remaining_s[index] = _decision_interval_for(index)


func _set_destination(index: int, destination: Destination) -> void:
	var previous: Destination = _destinations[index] as Destination
	_destinations[index] = destination
	match destination:
		Destination.ENTRANCE:
			_targets[index] = entrance_position
		Destination.CAROUSEL:
			_targets[index] = carousel_visit_position + _destination_offset(index)
		Destination.PIRATE_SHIP:
			_targets[index] = pirate_ship_visit_position + _destination_offset(index)
		Destination.DRINK_KIOSK:
			_targets[index] = (
				to_local(_drink_kiosk.get_approach_world_position())
				if _drink_kiosk != null
				else entrance_position
			)
		Destination.TOILET:
			_targets[index] = (
				to_local(_toilet_block.get_approach_world_position())
				if _toilet_block != null
				else entrance_position
			)
		Destination.EXIT:
			_targets[index] = exit_position + Vector3(
				(float(index % 7) - 3.0) * 0.38,
				0.0,
				float(index % 3) * 0.22
			)
	if previous != destination:
		guest_destination_changed.emit(index, previous, destination)
	_rebuild_guest_route(index)


func _set_state(index: int, state: GuestState) -> void:
	var previous: GuestState = _states[index] as GuestState
	if previous == state:
		return
	if state in [GuestState.INACTIVE, GuestState.CONSUMING, GuestState.VISITING_RIDE]:
		_clear_carousel_reaction(index)
	_states[index] = state
	guest_state_changed.emit(index, previous, state)


func _complete_ride_visit(index: int) -> void:
	_fun[index] = minf(_fun[index] + definition.ride_fun_gain, 100.0)
	_visit_sequence[index] += 1
	completed_ride_visits += 1
	_choose_destination(index)


func _send_all_guests_to_exit() -> void:
	for index: int in active_guest_count:
		if _states[index] == GuestState.INACTIVE:
			continue
		if _drink_kiosk != null:
			_drink_kiosk.cancel_guest(index, &"park_closing")
		if _toilet_block != null:
			_toilet_block.cancel_guest(index, &"park_closing")
		var ride: RideStateMachine = _ride_for_destination(
			_destinations[index] as Destination
		)
		if ride != null and ride.has_npc_guest(index):
			if not ride.cancel_npc_guest(index, &"park_closing"):
				# Running riders finish their already-dispatched cycle, then the
				# completion callback sends them straight to the exit.
				continue
		_set_destination(index, Destination.EXIT)
		_set_state(index, GuestState.LEAVING)


func _cancel_all_service_reservations() -> void:
	if _drink_kiosk != null:
		for index: int in guest_count:
			_drink_kiosk.cancel_guest(index, &"restore")
	if _toilet_block != null:
		for index: int in guest_count:
			_toilet_block.cancel_guest(index, &"restore")


func _cancel_ride_reservation(guest_id: int, reason: StringName) -> bool:
	var cancelled: bool = false
	if _carousel_ride != null and _carousel_ride.has_npc_guest(guest_id):
		cancelled = _carousel_ride.cancel_npc_guest(guest_id, reason) or cancelled
	if _pirate_ship_ride != null and _pirate_ship_ride.has_npc_guest(guest_id):
		cancelled = _pirate_ship_ride.cancel_npc_guest(guest_id, reason) or cancelled
	return cancelled


func _ride_for_destination(destination: Destination) -> RideStateMachine:
	match destination:
		Destination.CAROUSEL:
			return _carousel_ride
		Destination.PIRATE_SHIP:
			return _pirate_ship_ride
		_:
			return null


func _on_ride_npc_guests_boarded(
	guest_ids: Array[int],
	destination: Destination,
	ride: RideStateMachine
) -> void:
	if _runtime_replica_mode or _restoring_persistent_state:
		return
	for guest_id: int in guest_ids:
		if (
			not _is_active_guest(guest_id)
			or _destinations[guest_id] != destination
			or not ride.is_npc_guest_boarded(guest_id)
		):
			continue
		_set_state(guest_id, GuestState.VISITING_RIDE)
		var seat_transform: Transform3D = ride.npc_guest_world_transform(guest_id)
		_positions[guest_id] = to_local(seat_transform.origin)
		_targets[guest_id] = _positions[guest_id]
		_update_seated_visual_transform(guest_id, seat_transform)


func _on_ride_npc_guests_released(
	guest_ids: Array[int],
	completed: bool,
	destination: Destination,
	ride: RideStateMachine
) -> void:
	if _runtime_replica_mode or _restoring_persistent_state:
		return
	for guest_id: int in guest_ids:
		if not _is_active_guest(guest_id) or _destinations[guest_id] != destination:
			continue
		_positions[guest_id] = to_local(ride.npc_exit_world_position())
		if completed:
			_complete_ride_visit(guest_id)
		else:
			_choose_destination(guest_id, destination)


func _on_phase_changed(
	_previous: GamePhaseManager.Phase,
	current: GamePhaseManager.Phase
) -> void:
	if _runtime_replica_mode:
		return
	if _phase_manager != null:
		_day_number = _phase_manager.day_number
	_park_is_closing = current in [
		GamePhaseManager.Phase.PREPARATION,
		GamePhaseManager.Phase.CLOSING,
		GamePhaseManager.Phase.SUMMARY,
	]
	if current == GamePhaseManager.Phase.CLOSING:
		_send_all_guests_to_exit()


func _on_drink_service_started(guest_id: int) -> void:
	if _runtime_replica_mode or _restoring_persistent_state:
		return
	if not _is_active_guest(guest_id):
		return
	_set_state(guest_id, GuestState.CONSUMING)
	_update_service_target(guest_id)


func _on_drink_served(guest_id: int) -> void:
	if _runtime_replica_mode or _restoring_persistent_state:
		return
	if not _is_active_guest(guest_id):
		return
	_thirst[guest_id] = minf(
		_thirst[guest_id] + definition.drink_thirst_gain,
		100.0
	)
	_drink_cooldown_remaining_s[guest_id] = definition.drink_cooldown_s
	completed_drink_visits += 1
	if _drink_kiosk != null:
		_positions[guest_id] = to_local(_drink_kiosk.get_exit_world_position())
	record_drink_litter(guest_id)
	_visit_sequence[guest_id] += 1
	_choose_destination(guest_id)


func _on_drink_service_cancelled(guest_id: int, _reason: StringName) -> void:
	if _runtime_replica_mode or _restoring_persistent_state:
		return
	if not _is_active_guest(guest_id):
		return
	_choose_destination(guest_id, Destination.DRINK_KIOSK)


func _on_toilet_service_started(guest_id: int) -> void:
	if _runtime_replica_mode or _restoring_persistent_state:
		return
	if not _is_active_guest(guest_id):
		return
	_set_state(guest_id, GuestState.CONSUMING)
	_update_service_target(guest_id)


func _on_toilet_served(guest_id: int) -> void:
	if _runtime_replica_mode or _restoring_persistent_state:
		return
	if not _is_active_guest(guest_id):
		return
	_toilet_need[guest_id] = 100.0
	_toilet_cooldown_remaining_s[guest_id] = definition.toilet_cooldown_s
	completed_toilet_visits += 1
	if _toilet_block != null:
		_positions[guest_id] = to_local(_toilet_block.get_exit_world_position())
	_visit_sequence[guest_id] += 1
	_choose_destination(guest_id)


func _on_toilet_service_cancelled(guest_id: int, _reason: StringName) -> void:
	if _runtime_replica_mode or _restoring_persistent_state:
		return
	if not _is_active_guest(guest_id):
		return
	_choose_destination(guest_id, Destination.TOILET)


func _on_carousel_guest_reaction_requested(
	reaction_id: StringName,
	world_position: Vector3,
	deterministic_seed: int
) -> void:
	if not world_position.is_finite():
		return
	var event_priority: int = _carousel_reaction_priority(reaction_id)
	if event_priority <= 0:
		return
	if (
		_carousel_reaction_event_cooldown_remaining_s > 0.0
		and event_priority < 2
	):
		return
	_carousel_reaction_event_cooldown_remaining_s = (
		carousel_reaction_event_cooldown_s
	)
	var desired_count: int = carousel_reaction_max_guests
	if reaction_id == &"carousel_repair_ready_for_test":
		desired_count = mini(desired_count, 3)
	elif reaction_id == &"carousel_alignment_pin_miss":
		desired_count = mini(desired_count, 4)
	elif reaction_id == &"carousel_ratchet_slip":
		desired_count = mini(desired_count, 3)
	elif reaction_id == &"carousel_temporary_belt_warning":
		desired_count = mini(desired_count, 4)
	elif reaction_id == &"carousel_temporary_belt_fault":
		desired_count = mini(desired_count, 5)
	elif reaction_id == &"carousel_test_success":
		desired_count = mini(
			desired_count,
			7 if not _carousel_success_reaction_played else 4
		)
	if desired_count <= 0:
		return
	var candidates: Array[int] = []
	var scores: Dictionary[int, float] = {}
	var radius_squared: float = carousel_reaction_radius_m * carousel_reaction_radius_m
	for guest_id: int in active_guest_count:
		if not _guest_can_react_to_carousel(guest_id, event_priority):
			continue
		var guest_world_position: Vector3 = to_global(_positions[guest_id])
		var distance_squared: float = guest_world_position.distance_squared_to(
			world_position
		)
		if distance_squared > radius_squared:
			continue
		var carousel_attention_bonus: float = (
			-radius_squared * 0.18
			if _destinations[guest_id] == Destination.CAROUSEL
			else 0.0
		)
		var deterministic_jitter: float = _reaction_fraction(
			guest_id,
			deterministic_seed
		) * radius_squared * 0.08
		candidates.append(guest_id)
		scores[guest_id] = (
			distance_squared + carousel_attention_bonus + deterministic_jitter
		)
	var selected_count: int = 0
	while selected_count < desired_count and not candidates.is_empty():
		var best_candidate_index: int = 0
		var best_score: float = scores[candidates[0]]
		for candidate_index: int in range(1, candidates.size()):
			var candidate_score: float = scores[candidates[candidate_index]]
			if candidate_score < best_score:
				best_score = candidate_score
				best_candidate_index = candidate_index
		var guest_id: int = candidates[best_candidate_index]
		candidates.remove_at(best_candidate_index)
		if (
			_carousel_reactions[guest_id] == CarouselReaction.NONE
			and _active_carousel_reaction_count() >= carousel_reaction_max_guests
		):
			continue
		_start_carousel_reaction(
			guest_id,
			_reaction_kind_for(reaction_id, selected_count, deterministic_seed),
			event_priority,
			to_local(world_position),
			deterministic_seed
		)
		selected_count += 1
	if reaction_id == &"carousel_test_success" and selected_count > 0:
		_carousel_success_reaction_played = true
	elif reaction_id == &"carousel_repair_ready_for_test":
		_carousel_success_reaction_played = false


func _carousel_reaction_priority(reaction_id: StringName) -> int:
	match reaction_id:
		&"carousel_repair_ready_for_test":
			return 1
		&"carousel_ratchet_slip", &"carousel_temporary_belt_warning":
			return 1
		&"carousel_alignment_pin_miss", &"carousel_temporary_belt_fault":
			return 2
		&"carousel_test_success":
			return 3
	return 0


func _guest_can_react_to_carousel(guest_id: int, event_priority: int) -> bool:
	if not _is_active_guest(guest_id):
		return false
	if _states[guest_id] in [GuestState.VISITING_RIDE, GuestState.CONSUMING]:
		return false
	var current_reaction: CarouselReaction = (
		_carousel_reactions[guest_id] as CarouselReaction
	)
	if (
		current_reaction != CarouselReaction.NONE
		and _carousel_reaction_priorities[guest_id] >= event_priority
	):
		return false
	return (
		current_reaction != CarouselReaction.NONE
		or is_zero_approx(_carousel_reaction_cooldowns_s[guest_id])
	)


func _active_carousel_reaction_count() -> int:
	var count: int = 0
	for guest_id: int in active_guest_count:
		if _carousel_reactions[guest_id] != CarouselReaction.NONE:
			count += 1
	return count


func _reaction_kind_for(
	reaction_id: StringName,
	selection_index: int,
	deterministic_seed: int
) -> CarouselReaction:
	match reaction_id:
		&"carousel_test_success":
			return (
				CarouselReaction.CHEER
				if selection_index < (5 if not _carousel_success_reaction_played else 2)
				else CarouselReaction.LOOK
			)
		&"carousel_temporary_belt_fault":
			return (
				CarouselReaction.FIDGET
				if posmod(selection_index + deterministic_seed, 3) == 0
				else CarouselReaction.LOOK
			)
		&"carousel_temporary_belt_warning":
			return (
				CarouselReaction.FIDGET
				if selection_index == 0
				else CarouselReaction.LOOK
			)
		&"carousel_alignment_pin_miss":
			return (
				CarouselReaction.FIDGET
				if selection_index < 2
				else CarouselReaction.LOOK
			)
		&"carousel_ratchet_slip":
			return (
				CarouselReaction.FIDGET
				if posmod(selection_index + deterministic_seed, 2) == 0
				else CarouselReaction.LOOK
			)
		&"carousel_repair_ready_for_test":
			return CarouselReaction.LOOK
	return CarouselReaction.NONE


func _start_carousel_reaction(
	guest_id: int,
	reaction: CarouselReaction,
	priority: int,
	local_target: Vector3,
	deterministic_seed: int
) -> void:
	if reaction == CarouselReaction.NONE:
		return
	var duration_s: float = carousel_look_duration_s
	if reaction == CarouselReaction.FIDGET:
		duration_s = carousel_fidget_duration_s
	elif reaction == CarouselReaction.CHEER:
		duration_s = carousel_cheer_duration_s
	_carousel_reactions[guest_id] = reaction
	_carousel_reaction_priorities[guest_id] = priority
	_carousel_reaction_remaining_s[guest_id] = duration_s
	_carousel_reaction_durations_s[guest_id] = duration_s
	_carousel_reaction_cooldowns_s[guest_id] = carousel_reaction_guest_cooldown_s
	_carousel_reaction_phases[guest_id] = _reaction_fraction(
		guest_id,
		deterministic_seed + 41
	) * TAU
	_carousel_reaction_targets[guest_id] = local_target


func _update_carousel_reactions(delta: float) -> void:
	var safe_delta: float = maxf(delta, 0.0)
	_carousel_reaction_event_cooldown_remaining_s = maxf(
		_carousel_reaction_event_cooldown_remaining_s - safe_delta,
		0.0
	)
	for guest_id: int in guest_count:
		_carousel_reaction_cooldowns_s[guest_id] = maxf(
			_carousel_reaction_cooldowns_s[guest_id] - safe_delta,
			0.0
		)
		if _carousel_reactions[guest_id] == CarouselReaction.NONE:
			continue
		_carousel_reaction_remaining_s[guest_id] = maxf(
			_carousel_reaction_remaining_s[guest_id] - safe_delta,
			0.0
		)
		if (
			is_zero_approx(_carousel_reaction_remaining_s[guest_id])
			or not _is_active_guest(guest_id)
		):
			_clear_carousel_reaction(guest_id)
			continue
		_apply_carousel_reaction_visual(guest_id)


func _apply_carousel_reaction_visual(guest_id: int) -> void:
	if guest_id < 0 or guest_id >= _visuals.size():
		return
	var visual: MeshInstance3D = _visuals[guest_id]
	if not visual.visible:
		return
	_restore_visual_base(guest_id)
	var duration_s: float = maxf(_carousel_reaction_durations_s[guest_id], 0.001)
	var progress: float = clampf(
		1.0 - _carousel_reaction_remaining_s[guest_id] / duration_s,
		0.0,
		1.0
	)
	var phase: float = (
		_carousel_reaction_phases[guest_id] + progress * TAU * 2.0
	)
	var target_direction: Vector3 = (
		_carousel_reaction_targets[guest_id] - _positions[guest_id]
	)
	YAW_ONLY_ORIENTATION.apply_local_direction(visual, target_direction)
	match _carousel_reactions[guest_id] as CarouselReaction:
		CarouselReaction.LOOK:
			var attentive_breath: float = sin(phase) * 0.018
			visual.scale = _visual_base_scales[guest_id] * Vector3(
				1.0 - attentive_breath,
				1.0 + attentive_breath,
				1.0 - attentive_breath
			)
		CarouselReaction.FIDGET:
			var right_direction := Vector3(
				cos(_visual_base_yaws[guest_id]),
				0.0,
				-sin(_visual_base_yaws[guest_id])
			)
			visual.position += right_direction * sin(phase) * 0.07
			visual.position.y += absf(sin(phase * 0.5)) * 0.025
		CarouselReaction.CHEER:
			var cheer_arc: float = absf(sin(progress * PI * 3.0))
			visual.position.y += cheer_arc * 0.17
			visual.scale = _visual_base_scales[guest_id] * Vector3(
				1.0 + cheer_arc * 0.05,
				1.0 + cheer_arc * 0.12,
				1.0 + cheer_arc * 0.05
			)


func _clear_carousel_reaction(guest_id: int) -> void:
	if guest_id < 0 or guest_id >= _carousel_reactions.size():
		return
	_carousel_reactions[guest_id] = CarouselReaction.NONE
	_carousel_reaction_priorities[guest_id] = 0
	_carousel_reaction_remaining_s[guest_id] = 0.0
	_carousel_reaction_durations_s[guest_id] = 0.0
	if guest_id < _visuals.size():
		_restore_visual_base(guest_id)


func _reaction_fraction(guest_id: int, deterministic_seed: int) -> float:
	var mixed: int = posmod(
		(guest_id + 1) * 3571 + (deterministic_seed + 101) * 1879,
		65521
	)
	return float(mixed) / 65520.0


func _is_active_guest(guest_id: int) -> bool:
	return (
		guest_id >= 0
		and guest_id < active_guest_count
		and _states[guest_id] != GuestState.INACTIVE
	)


func _update_cart_crowd_proximity() -> void:
	if _utility_cart == null or not _is_host_authority():
		return
	var cart_position: Vector3 = _utility_cart.global_position
	var radius_squared: float = cart_crowd_radius_m * cart_crowd_radius_m
	var has_nearby_guest: bool = false
	for index: int in active_guest_count:
		if _states[index] == GuestState.INACTIVE:
			continue
		var guest_world_position: Vector3 = to_global(_positions[index])
		var horizontal_offset: Vector2 = Vector2(
			guest_world_position.x - cart_position.x,
			guest_world_position.z - cart_position.z
		)
		if horizontal_offset.length_squared() <= radius_squared:
			has_nearby_guest = true
			break
	_utility_cart.set_crowd_proximity_active(has_nearby_guest)


func _is_host_authority() -> bool:
	return not multiplayer.has_multiplayer_peer() or multiplayer.is_server()


func _spawn_position(index: int) -> Vector3:
	return entrance_position + Vector3(
		(float(index % 8) - 3.5) * 0.46,
		0.0,
		1.2 + float((index / 8) % 4) * 0.34
	)


func _destination_offset(index: int) -> Vector3:
	return Vector3(
		(float(index % 6) - 2.5) * 0.55,
		0.0,
		float((index / 6) % 3) * 0.48
	)


func _rebuild_route_graph() -> void:
	_route_graph.clear()
	for point_index: int in route.size():
		_route_graph.add_point(point_index, route[point_index])
	if route_connections.size() >= 2 and route_connections.size() % 2 == 0:
		for connection_index: int in range(0, route_connections.size(), 2):
			var from_id: int = route_connections[connection_index]
			var to_id: int = route_connections[connection_index + 1]
			if (
				_route_graph.has_point(from_id)
				and _route_graph.has_point(to_id)
				and not _route_graph.are_points_connected(from_id, to_id)
			):
				_route_graph.connect_points(from_id, to_id)
		return
	for point_index: int in maxi(route.size() - 1, 0):
		_route_graph.connect_points(point_index, point_index + 1)
	if route_is_loop and route.size() > 2:
		_route_graph.connect_points(route.size() - 1, 0)


func _rebuild_guest_route(index: int) -> void:
	if (
		index < 0
		or index >= _guest_route_paths.size()
		or _route_graph.get_point_count() == 0
	):
		return
	var start_id: int = _route_graph.get_closest_point(_positions[index])
	var destination_id: int = _route_graph.get_closest_point(_targets[index])
	var graph_path: PackedVector3Array = _route_graph.get_point_path(
		start_id,
		destination_id
	)
	var resolved_path := PackedVector3Array()
	for point: Vector3 in graph_path:
		if (
			resolved_path.is_empty()
			and _positions[index].distance_squared_to(point) <= 0.04
		):
			continue
		resolved_path.append(point)
	if (
		resolved_path.is_empty()
		or resolved_path[resolved_path.size() - 1].distance_squared_to(_targets[index]) > 0.04
	):
		resolved_path.append(_targets[index])
	_guest_route_paths[index] = resolved_path
	_guest_route_indices[index] = 0


func _clear_guest_route(index: int) -> void:
	if index < 0 or index >= _guest_route_paths.size():
		return
	_guest_route_paths[index] = PackedVector3Array()
	_guest_route_indices[index] = 0


func _movement_target(index: int, state: GuestState) -> Vector3:
	if state not in [GuestState.WALKING, GuestState.LEAVING]:
		return _targets[index]
	var path: PackedVector3Array = _guest_route_paths[index]
	var path_index: int = _guest_route_indices[index]
	if path_index >= 0 and path_index < path.size():
		return path[path_index]
	return _targets[index]


func _advance_guest_route(index: int) -> bool:
	var path: PackedVector3Array = _guest_route_paths[index]
	var path_index: int = _guest_route_indices[index]
	if path_index + 1 >= path.size():
		return false
	_guest_route_indices[index] = path_index + 1
	return true


func _decision_interval_for(index: int) -> float:
	return lerpf(
		definition.decision_interval_min_s,
		definition.decision_interval_max_s,
		_deterministic_fraction(index, _visit_sequence[index] + 83)
	)


func _deterministic_fraction(index: int, salt: int) -> float:
	var mixed: int = posmod(
		(index + 1) * 1103 + (salt + 17) * 613 + _day_number * 197,
		10007
	)
	return float(mixed) / 10006.0


func _update_visual_transform(index: int, face_target: bool) -> void:
	var visual: MeshInstance3D = _visuals[index]
	var is_seated: bool = _states[index] == GuestState.VISITING_RIDE
	visual.scale = Vector3(1.12, 0.68, 1.12) if is_seated else Vector3.ONE
	visual.position = _positions[index] + Vector3.UP * (0.51 if is_seated else 0.75)
	visual.rotation = Vector3(0.0, _visual_base_yaws[index], 0.0)
	var facing_direction := Vector3.ZERO
	if face_target:
		facing_direction = _targets[index] - _positions[index]
	YAW_ONLY_ORIENTATION.apply_local_direction(visual, facing_direction)
	_store_visual_base(index)
	if _carousel_reactions[index] != CarouselReaction.NONE:
		_apply_carousel_reaction_visual(index)


func _update_seated_visual_transform(
	index: int,
	seat_world_transform: Transform3D
) -> void:
	if index < 0 or index >= _visuals.size():
		return
	var visual: MeshInstance3D = _visuals[index]
	visual.scale = Vector3(1.12, 0.68, 1.12)
	visual.position = to_local(seat_world_transform.origin) + Vector3.UP * 0.51
	var local_facing_direction: Vector3 = (
		global_transform.basis.inverse() * seat_world_transform.basis.z
	)
	YAW_ONLY_ORIENTATION.apply_local_direction(visual, local_facing_direction)
	_store_visual_base(index)


func _apply_replica_visual_position(index: int, next_position: Vector3) -> void:
	var visual: MeshInstance3D = _visuals[index]
	var is_seated: bool = _states[index] == GuestState.VISITING_RIDE
	var vertical_offset_m: float = 0.51 if is_seated else 0.75
	var previous_position: Vector3 = (
		_visual_base_positions[index] - Vector3.UP * vertical_offset_m
	)
	visual.scale = Vector3(1.12, 0.68, 1.12) if is_seated else Vector3.ONE
	visual.position = next_position + Vector3.UP * vertical_offset_m
	visual.rotation = Vector3(0.0, _visual_base_yaws[index], 0.0)
	var movement: Vector3 = next_position - previous_position
	YAW_ONLY_ORIENTATION.apply_local_direction(visual, movement)
	_store_visual_base(index)
	if _carousel_reactions[index] != CarouselReaction.NONE:
		_apply_carousel_reaction_visual(index)


func _store_visual_base(index: int) -> void:
	if index < 0 or index >= _visuals.size():
		return
	var visual: MeshInstance3D = _visuals[index]
	_visual_base_positions[index] = visual.position
	_visual_base_scales[index] = visual.scale
	_visual_base_yaws[index] = visual.rotation.y


func _restore_visual_base(index: int) -> void:
	if index < 0 or index >= _visuals.size():
		return
	var visual: MeshInstance3D = _visuals[index]
	visual.position = _visual_base_positions[index]
	visual.scale = _visual_base_scales[index]
	visual.rotation = Vector3(0.0, _visual_base_yaws[index], 0.0)
