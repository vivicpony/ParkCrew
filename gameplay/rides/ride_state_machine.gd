class_name RideStateMachine
extends Node3D


signal state_changed(previous: State, current: State)
signal fault_changed(has_fault: bool)
signal repair_stage_changed(previous: RepairStage, current: RepairStage)
signal player_boarded(peer_id: int)
signal player_boarding_result(peer_id: int, accepted: bool, seat_index: int)
signal player_disembark_result(
	peer_id: int,
	transaction_id: int,
	accepted: bool,
	reason_id: StringName,
	occupancy_revision: int
)
signal passengers_released(peer_ids: Array[int])
signal npc_guests_boarded(guest_ids: Array[int])
signal npc_ride_completed(guest_ids: Array[int])
signal npc_guests_released(guest_ids: Array[int], completed: bool)
signal npc_queue_changed(waiting_count: int, boarded_count: int)

enum State {
	CLOSED,
	INSPECTION,
	TESTING,
	READY,
	LOADING,
	RUNNING,
	UNLOADING,
	EMERGENCY_STOP,
	FAULTED,
}

enum MotionMode {
	ROTATE_Y,
	SWING_Z,
}

enum RepairStage {
	NONE,
	UNIDENTIFIED,
	SCANNING,
	IDENTIFIED,
	INSTALLING,
	PART_INSTALLED,
}

@export var definition: RideDefinition
@export var starts_with_fault: bool = true
@export_range(0.1, 10.0, 0.1) var prototype_time_scale: float = 1.0
@export var rotating_assembly_path: NodePath
@export var queue_sockets_path: NodePath
@export var seat_sockets_path: NodePath
@export var state_extension_path: NodePath
@export var power_grid_path: NodePath
@export var npc_operator_assigned: bool = true
@export var automatic_operation_enabled: bool = true
@export var motion_mode: MotionMode = MotionMode.ROTATE_Y
@export_range(0.1, 3.0, 0.05) var motion_speed: float = 1.35
@export_range(1.0, 80.0, 1.0) var swing_amplitude_degrees: float = 52.0
@export_range(5.0, 30.0, 1.0) var semantic_tick_rate_hz: float = 20.0
@export_range(1.0, 20.0, 1.0) var motion_replication_rate_hz: float = 10.0
@export_range(1.0, 10.0, 0.5) var emergency_safe_stop_s: float = 3.0
@export var required_repair_part: StringName = WorkshopInventory.DRIVE_BELT
@export_range(0.5, 8.0, 0.5) var fault_scan_duration_s: float = 2.0
@export_range(1.0, 20.0, 0.5) var repair_install_duration_s: float = 3.0

var current_state: State = State.CLOSED
var has_fault: bool = false
var state_elapsed_s: float = 0.0
var has_power: bool = true
var _next_transaction_id: int = 1
var _last_transaction_by_peer: Dictionary[int, int] = {}
var _power_loss_elapsed_s: float = 0.0
var _motion_phase_s: float = 0.0
var installed_upgrades: Array[StringName] = []
var _auto_dispatch_pending: bool = false
var _passenger_seats_by_peer: Dictionary[int, int] = {}
var _npc_queue: Array[int] = []
var _npc_seats_by_guest: Dictionary[int, int] = {}
var _npc_boarding_elapsed_s: float = 0.0
var _occupancy_revision: int = 0
var _motion_replication_elapsed_s: float = 0.0
var _semantic_accumulator_s: float = 0.0
var repair_stage: RepairStage = RepairStage.NONE
var repair_action_elapsed_s: float = 0.0
var operation_motion_multiplier: float = 1.0

static var _ride_claims_by_peer: Dictionary[int, WeakRef] = {}

@onready var _rotating_assembly: Node3D = get_node_or_null(rotating_assembly_path) as Node3D
@onready var _queue_sockets: Node3D = get_node_or_null(queue_sockets_path) as Node3D
@onready var _seat_sockets: Node3D = get_node_or_null(seat_sockets_path) as Node3D
@onready var _state_extension: RideStateExtension = (
	get_node_or_null(state_extension_path) as RideStateExtension
)
@onready var _power_grid: ParkPowerGrid = get_node_or_null(power_grid_path) as ParkPowerGrid


func _ready() -> void:
	assert(definition != null, "RideStateMachine requires a RideDefinition")
	if _queue_sockets != null:
		assert(
			_queue_sockets.get_child_count() == definition.queue_capacity,
			"%s requires exactly %d authored queue sockets"
			% [definition.display_name, definition.queue_capacity]
		)
	if _seat_sockets != null:
		assert(
			_seat_sockets.get_child_count() == definition.capacity,
			"%s requires exactly %d authored seat sockets"
			% [definition.display_name, definition.capacity]
		)
	has_fault = starts_with_fault
	repair_stage = RepairStage.UNIDENTIFIED if has_fault else RepairStage.NONE
	multiplayer.peer_connected.connect(_on_network_peer_connected)
	multiplayer.peer_disconnected.connect(_on_network_peer_disconnected)
	if _power_grid != null:
		_power_grid.register_consumer(definition.object_id, self)


func _exit_tree() -> void:
	_clear_all_passenger_claims()
	if _power_grid != null:
		_power_grid.unregister_consumer(definition.object_id)


func _process(delta: float) -> void:
	var is_authority: bool = not multiplayer.has_multiplayer_peer() or multiplayer.is_server()
	if is_authority:
		if is_zero_approx(delta):
			_process_authoritative_state(0.0)
		else:
			var semantic_step_s: float = 1.0 / semantic_tick_rate_hz
			_semantic_accumulator_s += minf(delta, 0.25)
			while _semantic_accumulator_s >= semantic_step_s:
				_semantic_accumulator_s -= semantic_step_s
				_process_authoritative_state(semantic_step_s)
	else:
		state_elapsed_s += delta * prototype_time_scale
	_process_motion(delta)


func _process_authoritative_state(delta: float) -> void:
	_process_repair_action(delta)
	_maintain_npc_queue_availability()
	if not has_power and current_state in [State.TESTING, State.RUNNING]:
		_power_loss_elapsed_s += delta
		if _power_loss_elapsed_s >= 3.0:
			if current_state == State.TESTING:
				has_fault = true
				_set_repair_stage(RepairStage.UNIDENTIFIED)
				_transition_to(State.FAULTED)
			else:
				_transition_to(State.EMERGENCY_STOP)
		return
	if has_power:
		_power_loss_elapsed_s = 0.0
	state_elapsed_s += delta * prototype_time_scale
	if (
		current_state == State.READY
		and npc_operator_assigned
		and automatic_operation_enabled
		and not _npc_queue.is_empty()
		and is_available_for_npc_guests()
	):
		if _transition_to(State.LOADING):
			_auto_dispatch_pending = total_rider_count() > 0
		return
	if current_state == State.LOADING:
		_process_npc_boarding(delta)
		if npc_operator_assigned and automatic_operation_enabled and total_rider_count() > 0:
			_auto_dispatch_pending = true
	if current_state == State.TESTING and state_elapsed_s >= definition.cycle_time_s:
		_transition_to(State.READY)
	elif (
		current_state == State.LOADING
		and _auto_dispatch_pending
		and total_rider_count() > 0
		and state_elapsed_s >= effective_load_time_s()
	):
		_transition_to(State.RUNNING)
	elif current_state == State.RUNNING:
		if state_elapsed_s >= definition.cycle_time_s:
			_transition_to(State.UNLOADING)
	elif current_state == State.UNLOADING and state_elapsed_s >= definition.unload_time_s:
		_transition_to(State.READY)
	elif (
		current_state == State.EMERGENCY_STOP
		and total_rider_count() > 0
		and state_elapsed_s >= emergency_safe_stop_s
	):
		_release_passengers()
		_release_npc_passengers(false)
		_broadcast_occupancy()


func _process_repair_action(delta: float) -> void:
	if _state_extension != null and _state_extension.manages_repair_timing():
		return
	if current_state != State.FAULTED:
		return
	if repair_stage not in [RepairStage.SCANNING, RepairStage.INSTALLING]:
		return
	repair_action_elapsed_s += maxf(delta, 0.0)
	if (
		repair_stage == RepairStage.SCANNING
		and repair_action_elapsed_s >= fault_scan_duration_s
	):
		repair_action_elapsed_s = 0.0
		_set_repair_stage(RepairStage.IDENTIFIED)
	elif (
		repair_stage == RepairStage.INSTALLING
		and repair_action_elapsed_s >= repair_install_duration_s
	):
		repair_action_elapsed_s = 0.0
		_set_repair_stage(RepairStage.PART_INSTALLED)


func _process_motion(delta: float) -> void:
	if current_state in [State.TESTING, State.RUNNING] and has_power:
		_motion_phase_s = fposmod(
			_motion_phase_s
			+ delta * motion_speed * operation_motion_multiplier,
			TAU
		)
		_apply_motion_transform()
		if (
			multiplayer.has_multiplayer_peer()
			and multiplayer.is_server()
			and not multiplayer.get_peers().is_empty()
		):
			_motion_replication_elapsed_s += delta
			if _motion_replication_elapsed_s >= 1.0 / motion_replication_rate_hz:
				_motion_replication_elapsed_s = 0.0
				_apply_motion_phase.rpc(_motion_phase_s)
	elif motion_mode == MotionMode.SWING_Z and _rotating_assembly != null:
		_rotating_assembly.rotation.z = lerp_angle(
			_rotating_assembly.rotation.z,
			0.0,
			minf(delta * 2.5, 1.0)
		)


func _apply_motion_transform() -> void:
	if _rotating_assembly == null:
		return
	if motion_mode == MotionMode.ROTATE_Y:
		_rotating_assembly.rotation.y = _motion_phase_s
	else:
		_rotating_assembly.rotation.z = (
			sin(_motion_phase_s) * deg_to_rad(swing_amplitude_degrees)
		)


func perform_context_action() -> bool:
	match current_state:
		State.CLOSED:
			return _transition_to(State.INSPECTION)
		State.INSPECTION:
			if has_fault:
				return _transition_to(State.FAULTED)
			return _transition_to(State.TESTING)
		State.TESTING:
			return false
		State.READY:
			var opened_loading: bool = _transition_to(State.LOADING)
			if opened_loading:
				_auto_dispatch_pending = npc_operator_assigned and automatic_operation_enabled
			return opened_loading
		State.LOADING:
			if state_elapsed_s < effective_load_time_s():
				return false
			if total_rider_count() == 0:
				return false
			return _transition_to(State.RUNNING)
		State.FAULTED:
			if repair_stage != RepairStage.PART_INSTALLED:
				return false
			has_fault = false
			_set_repair_stage(RepairStage.NONE)
			fault_changed.emit(false)
			return _transition_to(State.INSPECTION)
		State.EMERGENCY_STOP:
			if total_rider_count() > 0:
				return false
			return _transition_to(State.FAULTED)
		_:
			return false


func request_context_action() -> bool:
	if not multiplayer.has_multiplayer_peer() or multiplayer.is_server():
		return perform_context_action()
	if (
		multiplayer.multiplayer_peer.get_connection_status()
		!= MultiplayerPeer.CONNECTION_CONNECTED
	):
		return false
	var transaction_id: int = _next_transaction_id
	_next_transaction_id += 1
	_request_context_action.rpc_id(1, transaction_id)
	return true


func request_player_boarding() -> bool:
	if not multiplayer.has_multiplayer_peer() or multiplayer.is_server():
		return perform_player_boarding(multiplayer.get_unique_id())
	if (
		multiplayer.multiplayer_peer.get_connection_status()
		!= MultiplayerPeer.CONNECTION_CONNECTED
	):
		return false
	var transaction_id: int = _next_transaction_id
	_next_transaction_id += 1
	_request_player_boarding.rpc_id(1, transaction_id)
	return true


func request_fault_scan() -> bool:
	if not multiplayer.has_multiplayer_peer() or multiplayer.is_server():
		return perform_fault_scan()
	if (
		multiplayer.multiplayer_peer.get_connection_status()
		!= MultiplayerPeer.CONNECTION_CONNECTED
	):
		return false
	var transaction_id: int = _next_transaction_id
	_next_transaction_id += 1
	_request_fault_scan.rpc_id(1, transaction_id)
	return true


func request_fault_part_install(part_id: StringName) -> bool:
	var peer_id: int = multiplayer.get_unique_id()
	if not multiplayer.has_multiplayer_peer() or multiplayer.is_server():
		return perform_fault_part_install(peer_id, part_id)
	if (
		multiplayer.multiplayer_peer.get_connection_status()
		!= MultiplayerPeer.CONNECTION_CONNECTED
	):
		return false
	var transaction_id: int = _next_transaction_id
	_next_transaction_id += 1
	_request_fault_part_install.rpc_id(1, transaction_id, part_id)
	return true


func perform_fault_scan() -> bool:
	if (
		current_state != State.FAULTED
		or not has_fault
		or repair_stage != RepairStage.UNIDENTIFIED
	):
		return false
	repair_action_elapsed_s = 0.0
	_set_repair_stage(RepairStage.SCANNING)
	return true


func perform_fault_part_install(peer_id: int, part_id: StringName) -> bool:
	if (
		peer_id <= 0
		or current_state != State.FAULTED
		or repair_stage != RepairStage.IDENTIFIED
		or part_id != required_repair_part
		or not WorkshopInventory.consume_peer_part(peer_id, part_id)
	):
		return false
	repair_action_elapsed_s = 0.0
	_set_repair_stage(RepairStage.INSTALLING)
	return true


func perform_explicit_inspection_start() -> bool:
	return current_state == State.CLOSED and _transition_to(State.INSPECTION)


func perform_explicit_fault_scan_start() -> bool:
	if current_state == State.INSPECTION and has_fault:
		if not _transition_to(State.FAULTED):
			return false
	if (
		current_state != State.FAULTED
		or not has_fault
		or repair_stage != RepairStage.UNIDENTIFIED
	):
		return false
	repair_action_elapsed_s = 0.0
	_set_repair_stage(RepairStage.SCANNING)
	return true


func perform_explicit_fault_scan_complete() -> bool:
	if current_state != State.FAULTED or repair_stage != RepairStage.SCANNING:
		return false
	repair_action_elapsed_s = 0.0
	_set_repair_stage(RepairStage.IDENTIFIED)
	return true


func perform_explicit_repair_install_complete() -> bool:
	if current_state != State.FAULTED or repair_stage != RepairStage.IDENTIFIED:
		return false
	repair_action_elapsed_s = 0.0
	_set_repair_stage(RepairStage.PART_INSTALLED)
	return true


func perform_explicit_reassembly_complete() -> bool:
	if current_state != State.FAULTED or repair_stage != RepairStage.PART_INSTALLED:
		return false
	has_fault = false
	_set_repair_stage(RepairStage.NONE)
	fault_changed.emit(false)
	return _transition_to(State.INSPECTION)


func perform_explicit_empty_test_start() -> bool:
	return (
		current_state == State.INSPECTION
		and not has_fault
		and has_power
		and _transition_to(State.TESTING)
	)


func perform_explicit_loading_open() -> bool:
	if current_state != State.READY or not has_power:
		return false
	var opened: bool = _transition_to(State.LOADING)
	if opened:
		_auto_dispatch_pending = false
	return opened


func perform_explicit_dispatch() -> bool:
	return (
		current_state == State.LOADING
		and has_power
		and total_rider_count() > 0
		and _transition_to(State.RUNNING)
	)


func perform_explicit_emergency_stop() -> bool:
	if current_state not in [
		State.TESTING,
		State.READY,
		State.LOADING,
		State.RUNNING,
		State.UNLOADING,
	]:
		return false
	return _transition_to(State.EMERGENCY_STOP)


func perform_explicit_emergency_acknowledge() -> bool:
	return (
		current_state == State.EMERGENCY_STOP
		and total_rider_count() == 0
		and _transition_to(State.FAULTED)
	)


func trigger_authoritative_fault() -> bool:
	if not _is_authority() or current_state == State.FAULTED:
		return false
	if current_state in [State.RUNNING, State.LOADING, State.TESTING]:
		return perform_explicit_emergency_stop()
	has_fault = true
	repair_action_elapsed_s = 0.0
	_set_repair_stage(RepairStage.UNIDENTIFIED, false)
	fault_changed.emit(true)
	return _transition_to(State.FAULTED)


func set_operation_motion_multiplier(value: float) -> bool:
	if not is_finite(value) or value <= 0.0:
		return false
	operation_motion_multiplier = value
	return true


func set_authoritative_maintenance_motion_phase(phase_radians: float) -> bool:
	if not _is_authority() or not _can_apply_maintenance_motion_phase(phase_radians):
		return false
	_motion_phase_s = fposmod(phase_radians, TAU)
	_apply_motion_transform()
	if (
		multiplayer.has_multiplayer_peer()
		and multiplayer.is_server()
		and not multiplayer.get_peers().is_empty()
	):
		_apply_motion_phase.rpc(_motion_phase_s)
	return true


func apply_replicated_maintenance_motion_phase(phase_radians: float) -> bool:
	if _is_authority() or not _can_apply_maintenance_motion_phase(phase_radians):
		return false
	_motion_phase_s = fposmod(phase_radians, TAU)
	_apply_motion_transform()
	return true


func _can_apply_maintenance_motion_phase(phase_radians: float) -> bool:
	return (
		is_finite(phase_radians)
		and motion_mode == MotionMode.ROTATE_Y
		and current_state in [State.CLOSED, State.INSPECTION, State.FAULTED]
	)


func request_cancel_player_boarding() -> bool:
	var peer_id: int = multiplayer.get_unique_id()
	var transaction_id: int = _next_transaction_id
	_next_transaction_id += 1
	if not multiplayer.has_multiplayer_peer() or multiplayer.is_server():
		return cancel_player_boarding(peer_id, transaction_id)
	if (
		multiplayer.multiplayer_peer.get_connection_status()
		== MultiplayerPeer.CONNECTION_CONNECTED
	):
		_request_cancel_player_boarding.rpc_id(1, transaction_id)
		return true
	return false


func perform_player_boarding(peer_id: int = 1) -> bool:
	if (
		peer_id <= 0
		or current_state != State.LOADING
		or _passenger_seats_by_peer.has(peer_id)
		or total_rider_count() >= definition.capacity
		or _peer_is_claimed_by_another_ride(peer_id)
	):
		return false
	_passenger_seats_by_peer[peer_id] = _next_available_seat_index()
	_ride_claims_by_peer[peer_id] = weakref(self)
	_mark_occupancy_changed()
	player_boarded.emit(peer_id)
	_broadcast_occupancy()
	return true


func cancel_player_boarding(peer_id: int, transaction_id: int = 0) -> bool:
	var reason_id: StringName = _player_disembark_rejection_reason(peer_id)
	if reason_id != &"":
		player_disembark_result.emit(
			peer_id,
			transaction_id,
			false,
			reason_id,
			_occupancy_revision
		)
		return false
	_passenger_seats_by_peer.erase(peer_id)
	_clear_passenger_claim(peer_id)
	_mark_occupancy_changed()
	var released_peer_ids: Array[int] = [peer_id]
	passengers_released.emit(released_peer_ids)
	if (
		multiplayer.has_multiplayer_peer()
		and multiplayer.is_server()
		and peer_id > 1
		and multiplayer.get_peers().has(peer_id)
	):
		_apply_passenger_release.rpc_id(peer_id, released_peer_ids)
	player_disembark_result.emit(
		peer_id,
		transaction_id,
		true,
		&"accepted",
		_occupancy_revision
	)
	_broadcast_occupancy()
	return true


func occupancy_revision() -> int:
	return _occupancy_revision


func passenger_count() -> int:
	return _passenger_seats_by_peer.size()


func npc_queue_count() -> int:
	return _npc_queue.size()


func npc_boarded_count() -> int:
	return _npc_seats_by_guest.size()


func total_rider_count() -> int:
	return passenger_count() + npc_boarded_count()


func is_available_for_npc_guests() -> bool:
	return (
		has_power
		and not has_fault
		and npc_operator_assigned
		and current_state in [State.READY, State.LOADING, State.RUNNING, State.UNLOADING]
	)


func can_accept_npc_guest() -> bool:
	return (
		is_available_for_npc_guests()
		and definition.queue_capacity > 0
		and _npc_queue.size() < definition.queue_capacity
	)


func try_join_npc_queue(guest_id: int) -> bool:
	if (
		not _is_authority()
		or guest_id < 0
		or guest_id >= 300
		or not can_accept_npc_guest()
		or has_npc_guest(guest_id)
	):
		return false
	_npc_queue.append(guest_id)
	_mark_occupancy_changed()
	npc_queue_changed.emit(npc_queue_count(), npc_boarded_count())
	_broadcast_occupancy()
	return true


func cancel_npc_guest(guest_id: int, _reason: StringName = &"reroute") -> bool:
	if not _is_authority():
		return false
	var queue_index: int = _npc_queue.find(guest_id)
	if queue_index >= 0:
		_npc_queue.remove_at(queue_index)
		_mark_occupancy_changed()
		var released_queue_guest: Array[int] = [guest_id]
		npc_guests_released.emit(released_queue_guest, false)
		npc_queue_changed.emit(npc_queue_count(), npc_boarded_count())
		_broadcast_occupancy()
		return true
	if current_state == State.LOADING and _npc_seats_by_guest.erase(guest_id):
		_mark_occupancy_changed()
		var released_loading_guest: Array[int] = [guest_id]
		npc_guests_released.emit(released_loading_guest, false)
		npc_queue_changed.emit(npc_queue_count(), npc_boarded_count())
		if total_rider_count() == 0:
			_auto_dispatch_pending = false
		_broadcast_occupancy()
		return true
	# A running passenger remains restrained until the normal unload or the
	# emergency safe-stop path.
	return false


func has_npc_guest(guest_id: int) -> bool:
	return _npc_queue.has(guest_id) or _npc_seats_by_guest.has(guest_id)


func is_npc_guest_boarded(guest_id: int) -> bool:
	return _npc_seats_by_guest.has(guest_id)


func npc_guest_world_position(guest_id: int) -> Vector3:
	if _npc_seats_by_guest.has(guest_id):
		return npc_guest_world_transform(guest_id).origin
	var queue_index: int = _npc_queue.find(guest_id)
	if queue_index < 0:
		return npc_exit_world_position()
	return npc_queue_world_position(queue_index)


func npc_guest_world_transform(guest_id: int) -> Transform3D:
	if _npc_seats_by_guest.has(guest_id):
		return seat_world_transform(int(_npc_seats_by_guest[guest_id]))
	var waiting_position: Vector3 = npc_guest_world_position(guest_id)
	return Transform3D(
		YawOnlyOrientation.basis_facing_direction(
			global_position - waiting_position,
			global_transform.basis
		),
		waiting_position
	)


func npc_queue_world_position(queue_index: int) -> Vector3:
	if (
		_queue_sockets != null
		and queue_index >= 0
		and queue_index < _queue_sockets.get_child_count()
	):
		var socket := _queue_sockets.get_child(queue_index) as Node3D
		if socket != null:
			return socket.global_position
	var station := get_node_or_null("PassengerStation") as Node3D
	var queue_origin: Vector3 = station.global_position if station != null else global_position
	return (
		queue_origin
		+ global_transform.basis.z
		* float(queue_index + 1)
		* definition.queue_spacing_m
	)


func npc_exit_world_position() -> Vector3:
	var passenger_exit := get_node_or_null("PassengerExit") as Node3D
	return passenger_exit.global_position if passenger_exit != null else global_position


func expected_wait_seconds_for_npc() -> float:
	var full_cycle_s: float = (
		effective_load_time_s() + definition.cycle_time_s + definition.unload_time_s
	)
	var remaining_current_cycle_s: float = 0.0
	match current_state:
		State.LOADING:
			remaining_current_cycle_s = maxf(effective_load_time_s() - state_elapsed_s, 0.0)
			remaining_current_cycle_s += definition.cycle_time_s + definition.unload_time_s
		State.RUNNING:
			remaining_current_cycle_s = maxf(definition.cycle_time_s - state_elapsed_s, 0.0)
			remaining_current_cycle_s += definition.unload_time_s
		State.UNLOADING:
			remaining_current_cycle_s = maxf(definition.unload_time_s - state_elapsed_s, 0.0)
	var batches_ahead: int = _npc_queue.size() / maxi(definition.capacity, 1)
	return remaining_current_cycle_s + float(batches_ahead) * full_cycle_s


func seat_index_for_peer(peer_id: int) -> int:
	return _passenger_seats_by_peer.get(peer_id, -1)


func seat_anchor_for_index(seat_index: int) -> Node3D:
	if (
		_seat_sockets == null
		or seat_index < 0
		or seat_index >= _seat_sockets.get_child_count()
	):
		return null
	return _seat_sockets.get_child(seat_index) as Node3D


func seat_world_transform(seat_index: int) -> Transform3D:
	var anchor: Node3D = seat_anchor_for_index(seat_index)
	if anchor != null:
		return anchor.global_transform
	var seat_angle: float = TAU * float(seat_index) / maxf(float(definition.capacity), 1.0)
	return global_transform * Transform3D(
		Basis.from_euler(Vector3(0.0, -seat_angle + PI * 0.5, 0.0)),
		Vector3(cos(seat_angle) * 3.0, 0.0, sin(seat_angle) * 3.0)
	)


func seat_index_for_npc_guest(guest_id: int) -> int:
	return _npc_seats_by_guest.get(guest_id, -1)


func _next_available_seat_index() -> int:
	var seat_index: int = 0
	while (
		_passenger_seats_by_peer.values().has(seat_index)
		or _npc_seats_by_guest.values().has(seat_index)
	):
		seat_index += 1
	return seat_index


func context_action_name() -> String:
	if not has_power and current_state in [State.INSPECTION, State.TESTING, State.READY, State.LOADING]:
		return "No power · check generator"
	match current_state:
		State.CLOSED:
			return "Turn inspection key"
		State.INSPECTION:
			return "Inspect drive" if has_fault else "Start empty test"
		State.TESTING:
			return "Empty test running · %d s" % ceili(
				maxf(definition.cycle_time_s - state_elapsed_s, 0.0)
			)
		State.READY:
			return "Open loading gate"
		State.LOADING:
			var remaining_s: float = maxf(effective_load_time_s() - state_elapsed_s, 0.0)
			return (
				"Loading guests · %d s" % ceili(remaining_s)
				if remaining_s > 0.0
				else "Lock restraints and dispatch"
			)
		State.RUNNING:
			return "Ride cycle running"
		State.UNLOADING:
			return "Guests unloading"
		State.EMERGENCY_STOP:
			return "Acknowledge emergency stop"
		State.FAULTED:
			match repair_stage:
				RepairStage.UNIDENTIFIED:
					return "Scan drive fault · 2 s"
				RepairStage.SCANNING:
					return "Scanning drive · %d s" % ceili(
						maxf(fault_scan_duration_s - repair_action_elapsed_s, 0.0)
					)
				RepairStage.IDENTIFIED:
					if not WorkshopInventory.peer_has_part(
						multiplayer.get_unique_id(),
						required_repair_part
					):
						return "Drive Belt required · collect it at the Workshop"
					return "Install carried Drive Belt · 3 s"
				RepairStage.INSTALLING:
					return "Replacing drive belt · %d s" % ceili(
						maxf(repair_install_duration_s - repair_action_elapsed_s, 0.0)
					)
				RepairStage.PART_INSTALLED:
					return "Close drive cover"
				_:
					return "Repair main drive"
		_:
			return "Unavailable"


func state_name() -> String:
	return State.keys()[current_state].capitalize()


func current_power_draw_kw() -> float:
	if current_state in [State.RUNNING, State.LOADING, State.UNLOADING, State.TESTING]:
		return definition.power_kw
	return definition.power_kw * 0.15


func set_power_available(value: bool) -> void:
	if has_power == value:
		return
	has_power = value
	if _is_authority() and not has_power:
		_cancel_waiting_npc_guests()
		if current_state == State.LOADING:
			_release_npc_passengers(false)
			_auto_dispatch_pending = false
	_broadcast_authoritative_state()


func install_upgrade(upgrade_id: StringName) -> bool:
	if installed_upgrades.has(upgrade_id):
		return false
	installed_upgrades.append(upgrade_id)
	return true


func has_upgrade(upgrade_id: StringName) -> bool:
	return installed_upgrades.has(upgrade_id)


func effective_load_time_s() -> float:
	return maxf(definition.load_time_s - (4.0 if has_upgrade(&"FAST_GATES") else 0.0), 1.0)


func effective_outdoor_demand_multiplier(base_multiplier: float) -> float:
	if has_upgrade(&"WEATHER_CANOPY"):
		return maxf(base_multiplier, 0.95)
	return base_multiplier


func capture_persistent_state(runtime_id: String) -> Dictionary:
	return {
		"runtime_id": runtime_id,
		"category": "RIDE",
		"asset_id": String(definition.object_id),
		"variant": "default",
		"transform": {
			"position": [position.x, position.y, position.z],
			"rotation_degrees": [rotation_degrees.x, rotation_degrees.y, rotation_degrees.z],
			"scale": [scale.x, scale.y, scale.z],
		},
		"semantic_state": current_state,
		"state_elapsed_s": state_elapsed_s,
		"has_fault": has_fault,
		"repair_stage": repair_stage,
		"repair_action_elapsed_s": repair_action_elapsed_s,
		"has_power": has_power,
		"condition": 1.0,
		"inventory": {},
		"queue_configuration": {
			"npc_queue": _npc_queue.duplicate(),
			"npc_seats_by_guest": _npc_seats_by_guest.duplicate(true),
			"npc_boarding_elapsed_s": _npc_boarding_elapsed_s,
			"occupancy_revision": _occupancy_revision,
		},
		"price": definition.ticket_price,
		"assignments": {},
		"installed_upgrades": installed_upgrades.duplicate(),
		"extension_state": (
			_state_extension.capture_ride_extension_state()
			if _state_extension != null
			else {}
		),
	}


func restore_persistent_state(value: Dictionary) -> Error:
	if value.get("asset_id", "") != String(definition.object_id):
		return ERR_INVALID_DATA
	var state_value: int = value.get("semantic_state", -1)
	var elapsed_value: float = value.get("state_elapsed_s", -1.0)
	var transform_value: Variant = value.get("transform")
	if (
		state_value < 0
		or state_value >= State.size()
		or elapsed_value < 0.0
		or typeof(transform_value) != TYPE_DICTIONARY
	):
		return ERR_INVALID_DATA
	var saved_transform: Dictionary = transform_value as Dictionary
	var position_value: Variant = saved_transform.get("position")
	var rotation_value: Variant = saved_transform.get("rotation_degrees")
	var scale_value: Variant = saved_transform.get("scale")
	if (
		not _is_vector3_array(position_value)
		or not _is_vector3_array(rotation_value)
		or not _is_vector3_array(scale_value)
	):
		return ERR_INVALID_DATA
	var upgrades_value: Variant = value.get("installed_upgrades", [])
	if typeof(upgrades_value) != TYPE_ARRAY:
		return ERR_INVALID_DATA
	var extension_value: Variant = value.get("extension_state", {})
	if typeof(extension_value) != TYPE_DICTIONARY:
		return ERR_INVALID_DATA
	if (
		_state_extension != null
		and not (extension_value as Dictionary).is_empty()
		and _state_extension.validate_ride_extension_state(
			extension_value as Dictionary
		) != OK
	):
		return ERR_INVALID_DATA
	var restored_npc_occupancy: Dictionary = _validated_persistent_npc_occupancy(
		value.get("queue_configuration", {})
	)
	if not restored_npc_occupancy.get("ok", false):
		return ERR_INVALID_DATA
	var restored_repair_stage: int = int(value.get(
		"repair_stage",
		RepairStage.UNIDENTIFIED if bool(value.get("has_fault", false)) else RepairStage.NONE
	))
	var restored_repair_elapsed_s: float = float(value.get("repair_action_elapsed_s", 0.0))
	if (
		restored_repair_stage < 0
		or restored_repair_stage >= RepairStage.size()
		or restored_repair_elapsed_s < 0.0
	):
		return ERR_INVALID_DATA
	var restored_upgrades: Array[StringName] = []
	for upgrade_value: Variant in upgrades_value as Array:
		restored_upgrades.append(StringName(upgrade_value))
	var restored_position: Vector3 = _array_to_vector3(position_value as Array)
	var restored_rotation_degrees: Vector3 = _array_to_vector3(rotation_value as Array)
	var restored_scale: Vector3 = _array_to_vector3(scale_value as Array)
	if (
		not restored_position.is_finite()
		or not restored_rotation_degrees.is_finite()
		or not restored_scale.is_finite()
		or is_zero_approx(restored_scale.x)
		or is_zero_approx(restored_scale.y)
		or is_zero_approx(restored_scale.z)
	):
		return ERR_INVALID_DATA
	var previous: State = current_state
	_clear_all_passenger_claims()
	current_state = state_value as State
	state_elapsed_s = elapsed_value
	has_fault = value.get("has_fault", false)
	has_power = value.get("has_power", true)
	repair_stage = restored_repair_stage as RepairStage
	repair_action_elapsed_s = restored_repair_elapsed_s
	_passenger_seats_by_peer.clear()
	_npc_queue.assign(restored_npc_occupancy["queue"] as Array)
	_npc_seats_by_guest.assign(restored_npc_occupancy["seats"] as Dictionary)
	_npc_boarding_elapsed_s = float(restored_npc_occupancy["boarding_elapsed_s"])
	_occupancy_revision = int(restored_npc_occupancy["occupancy_revision"])
	_normalize_restored_occupancy_state()
	_motion_phase_s = 0.0
	_apply_motion_transform()
	installed_upgrades = restored_upgrades
	position = restored_position
	rotation_degrees = restored_rotation_degrees
	scale = restored_scale
	if (
		_state_extension != null
		and not (extension_value as Dictionary).is_empty()
	):
		var extension_error: Error = _state_extension.restore_ride_extension_state(
			extension_value as Dictionary
		)
		if extension_error != OK:
			return extension_error
	if previous != current_state:
		state_changed.emit(previous, current_state)
	fault_changed.emit(has_fault)
	npc_queue_changed.emit(npc_queue_count(), npc_boarded_count())
	_broadcast_authoritative_state()
	return OK


func _transition_to(next_state: State) -> bool:
	if not _is_transition_allowed(current_state, next_state):
		return false
	var previous: State = current_state
	current_state = next_state
	if next_state == State.FAULTED:
		has_fault = true
		repair_action_elapsed_s = 0.0
		if repair_stage == RepairStage.NONE:
			_set_repair_stage(RepairStage.UNIDENTIFIED, false)
		fault_changed.emit(true)
	if next_state != State.LOADING:
		_auto_dispatch_pending = false
		_npc_boarding_elapsed_s = 0.0
	if next_state in [State.CLOSED, State.INSPECTION, State.TESTING, State.FAULTED]:
		_cancel_waiting_npc_guests()
		if previous == State.LOADING:
			_release_npc_passengers(false)
	if next_state == State.LOADING:
		_npc_boarding_elapsed_s = 0.0
		_board_next_waiting_npc_guest()
	if next_state == State.UNLOADING:
		var completed_cycle: bool = previous == State.RUNNING
		if completed_cycle:
			_complete_npc_cycle()
		_release_npc_passengers(completed_cycle)
		_release_passengers()
	state_elapsed_s = 0.0
	state_changed.emit(previous, current_state)
	_broadcast_authoritative_state()
	return true


func _broadcast_authoritative_state() -> void:
	if (
		multiplayer.has_multiplayer_peer()
		and multiplayer.is_server()
		and not multiplayer.get_peers().is_empty()
	):
		_apply_authoritative_state.rpc(
			current_state,
			has_fault,
			has_power,
			repair_stage,
			repair_action_elapsed_s,
			state_elapsed_s,
			_motion_phase_s,
			_passenger_seats_by_peer,
			_npc_queue,
			_npc_seats_by_guest,
			_occupancy_revision
		)


func _on_network_peer_connected(peer_id: int) -> void:
	if multiplayer.is_server():
		_apply_authoritative_state.rpc_id(
			peer_id,
			current_state,
			has_fault,
			has_power,
			repair_stage,
			repair_action_elapsed_s,
			state_elapsed_s,
			_motion_phase_s,
			_passenger_seats_by_peer,
			_npc_queue,
			_npc_seats_by_guest,
			_occupancy_revision
		)


func _on_network_peer_disconnected(peer_id: int) -> void:
	_last_transaction_by_peer.erase(peer_id)
	var was_passenger: bool = _passenger_seats_by_peer.erase(peer_id)
	if was_passenger:
		_clear_passenger_claim(peer_id)
		_mark_occupancy_changed()
	if (
		was_passenger and
		total_rider_count() == 0
		and current_state == State.LOADING
		and _is_authority()
	):
		_auto_dispatch_pending = false
		_transition_to(State.UNLOADING)
	elif was_passenger:
		_broadcast_occupancy()


func _release_passengers() -> void:
	if _passenger_seats_by_peer.is_empty():
		return
	var released_peer_ids: Array[int] = []
	for peer_id: int in _passenger_seats_by_peer:
		released_peer_ids.append(peer_id)
		_clear_passenger_claim(peer_id)
	_passenger_seats_by_peer.clear()
	_mark_occupancy_changed()
	passengers_released.emit(released_peer_ids)
	if (
		multiplayer.has_multiplayer_peer()
		and multiplayer.is_server()
		and not multiplayer.get_peers().is_empty()
	):
		_apply_passenger_release.rpc(released_peer_ids)


func _maintain_npc_queue_availability() -> void:
	if not _npc_queue.is_empty() and not is_available_for_npc_guests():
		_cancel_waiting_npc_guests()


func _process_npc_boarding(delta: float) -> void:
	if current_state != State.LOADING:
		return
	var interval_s: float = npc_boarding_interval_s()
	_npc_boarding_elapsed_s += maxf(delta * prototype_time_scale, 0.0)
	while (
		_npc_boarding_elapsed_s >= interval_s
		and not _npc_queue.is_empty()
		and total_rider_count() < definition.capacity
	):
		_npc_boarding_elapsed_s -= interval_s
		if not _board_next_waiting_npc_guest():
			break


func npc_boarding_interval_s() -> float:
	return maxf(effective_load_time_s() / maxf(float(definition.capacity), 1.0), 0.05)


func _board_next_waiting_npc_guest() -> bool:
	if (
		current_state != State.LOADING
		or not has_power
		or has_fault
		or not npc_operator_assigned
		or _npc_queue.is_empty()
		or total_rider_count() >= definition.capacity
	):
		return false
	var guest_id: int = _npc_queue.pop_front()
	_npc_seats_by_guest[guest_id] = _next_available_seat_index()
	var boarded_guest_ids: Array[int] = [guest_id]
	_mark_occupancy_changed()
	npc_guests_boarded.emit(boarded_guest_ids)
	npc_queue_changed.emit(npc_queue_count(), npc_boarded_count())
	_broadcast_occupancy()
	return true


func _complete_npc_cycle() -> void:
	if _npc_seats_by_guest.is_empty():
		return
	var completed_guest_ids: Array[int] = []
	for guest_id: int in _npc_seats_by_guest:
		completed_guest_ids.append(guest_id)
	completed_guest_ids.sort()
	npc_ride_completed.emit(completed_guest_ids)


func _release_npc_passengers(completed: bool) -> void:
	if _npc_seats_by_guest.is_empty():
		return
	var released_guest_ids: Array[int] = []
	for guest_id: int in _npc_seats_by_guest:
		released_guest_ids.append(guest_id)
	released_guest_ids.sort()
	_npc_seats_by_guest.clear()
	_mark_occupancy_changed()
	npc_guests_released.emit(released_guest_ids, completed)
	npc_queue_changed.emit(npc_queue_count(), npc_boarded_count())


func _cancel_waiting_npc_guests() -> void:
	if _npc_queue.is_empty():
		return
	var released_guest_ids: Array[int] = _npc_queue.duplicate()
	_npc_queue.clear()
	_mark_occupancy_changed()
	npc_guests_released.emit(released_guest_ids, false)
	npc_queue_changed.emit(npc_queue_count(), npc_boarded_count())
	_broadcast_occupancy()


func _broadcast_occupancy() -> void:
	if (
		multiplayer.has_multiplayer_peer()
		and multiplayer.is_server()
		and not multiplayer.get_peers().is_empty()
	):
		_apply_authoritative_occupancy.rpc(
			_passenger_seats_by_peer,
			_npc_queue,
			_npc_seats_by_guest,
			_occupancy_revision
		)


@rpc("any_peer", "call_remote", "reliable", 1)
func _request_context_action(transaction_id: int) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if (
		sender_id <= 0
		or transaction_id <= 0
		or not _is_peer_near_interaction(sender_id, "ControlPanel")
	):
		return
	var last_transaction: int = _last_transaction_by_peer.get(sender_id, 0)
	if transaction_id <= last_transaction:
		return
	_last_transaction_by_peer[sender_id] = transaction_id
	perform_context_action()


@rpc("any_peer", "call_remote", "reliable", 1)
func _request_fault_scan(transaction_id: int) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if (
		not _is_peer_near_interaction(sender_id, "ControlPanel")
		or not _accept_peer_transaction(sender_id, transaction_id)
	):
		return
	perform_fault_scan()


@rpc("any_peer", "call_remote", "reliable", 1)
func _request_fault_part_install(transaction_id: int, part_id: StringName) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if (
		not _is_peer_near_interaction(sender_id, "ControlPanel")
		or not _accept_peer_transaction(sender_id, transaction_id)
	):
		return
	perform_fault_part_install(sender_id, part_id)


@rpc("any_peer", "call_remote", "reliable", 1)
func _request_player_boarding(transaction_id: int) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if (
		sender_id <= 0
		or transaction_id <= 0
		or not _is_peer_near_interaction(sender_id, "PassengerStation")
	):
		return
	var last_transaction: int = _last_transaction_by_peer.get(sender_id, 0)
	if transaction_id <= last_transaction:
		return
	_last_transaction_by_peer[sender_id] = transaction_id
	var accepted: bool = perform_player_boarding(sender_id)
	_apply_player_boarding_result.rpc_id(
		sender_id,
		sender_id,
		accepted,
		seat_index_for_peer(sender_id) if accepted else -1
	)


@rpc("any_peer", "call_remote", "reliable", 1)
func _request_cancel_player_boarding(transaction_id: int) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id <= 1:
		return
	if not _accept_peer_transaction(sender_id, transaction_id):
		_send_player_disembark_result(
			sender_id,
			transaction_id,
			false,
			&"stale_transaction"
		)
		return
	var accepted: bool = cancel_player_boarding(sender_id, transaction_id)
	var reason_id: StringName = &"accepted" if accepted else _player_disembark_rejection_reason(
		sender_id
	)
	_send_player_disembark_result(
		sender_id,
		transaction_id,
		accepted,
		reason_id
	)


@rpc("authority", "call_remote", "reliable", 1)
func _apply_player_boarding_result(peer_id: int, accepted: bool, seat_index: int) -> void:
	player_boarding_result.emit(peer_id, accepted, seat_index)


func _send_player_disembark_result(
	peer_id: int,
	transaction_id: int,
	accepted: bool,
	reason_id: StringName
) -> void:
	if (
		multiplayer.has_multiplayer_peer()
		and multiplayer.is_server()
		and peer_id > 1
		and multiplayer.get_peers().has(peer_id)
	):
		_apply_player_disembark_result.rpc_id(
			peer_id,
			peer_id,
			transaction_id,
			accepted,
			String(reason_id),
			_occupancy_revision
		)


@rpc("authority", "call_remote", "reliable", 1)
func _apply_player_disembark_result(
	peer_id: int,
	transaction_id: int,
	accepted: bool,
	reason_id_value: String,
	occupancy_revision_value: int
) -> void:
	_occupancy_revision = maxi(_occupancy_revision, occupancy_revision_value)
	player_disembark_result.emit(
		peer_id,
		transaction_id,
		accepted,
		StringName(reason_id_value),
		_occupancy_revision
	)


@rpc("authority", "call_remote", "reliable", 1)
func _apply_authoritative_state(
	state_value: int,
	fault_value: bool,
	power_value: bool,
	repair_stage_value: int,
	repair_elapsed_value: float,
	elapsed_value: float,
	motion_phase_value: float,
	passenger_seats: Dictionary,
	npc_queue: Array,
	npc_seats: Dictionary,
	occupancy_revision_value: int
) -> void:
	if (
		state_value < 0
		or state_value >= State.size()
		or repair_stage_value < 0
		or repair_stage_value >= RepairStage.size()
	):
		return
	var previous: State = current_state
	var previous_repair_stage: RepairStage = repair_stage
	current_state = state_value as State
	has_fault = fault_value
	has_power = power_value
	repair_stage = repair_stage_value as RepairStage
	repair_action_elapsed_s = maxf(repair_elapsed_value, 0.0)
	state_elapsed_s = maxf(elapsed_value, 0.0)
	_motion_phase_s = fposmod(motion_phase_value, TAU)
	_assign_passenger_seat_snapshot(passenger_seats)
	_assign_npc_occupancy_snapshot(npc_queue, npc_seats)
	_occupancy_revision = maxi(occupancy_revision_value, 0)
	_apply_motion_transform()
	if previous != current_state:
		state_changed.emit(previous, current_state)
	if previous_repair_stage != repair_stage:
		repair_stage_changed.emit(previous_repair_stage, repair_stage)
	fault_changed.emit(has_fault)


@rpc("authority", "call_remote", "reliable", 1)
func _apply_authoritative_occupancy(
	passenger_seats: Dictionary,
	npc_queue: Array,
	npc_seats: Dictionary,
	occupancy_revision_value: int
) -> void:
	_assign_passenger_seat_snapshot(passenger_seats)
	_assign_npc_occupancy_snapshot(npc_queue, npc_seats)
	_occupancy_revision = maxi(occupancy_revision_value, 0)


@rpc("authority", "call_remote", "reliable", 1)
func _apply_passenger_release(peer_ids: Array[int]) -> void:
	for peer_id: int in peer_ids:
		_passenger_seats_by_peer.erase(peer_id)
	passengers_released.emit(peer_ids)


@rpc("authority", "call_remote", "unreliable_ordered", 7)
func _apply_motion_phase(motion_phase_value: float) -> void:
	_motion_phase_s = fposmod(motion_phase_value, TAU)
	_apply_motion_transform()


func _assign_passenger_seat_snapshot(passenger_seats: Dictionary) -> void:
	var next_seats: Dictionary[int, int] = {}
	for peer_value: Variant in passenger_seats:
		var peer_id: int = int(peer_value)
		var seat_index: int = int(passenger_seats[peer_value])
		if peer_id > 0 and seat_index >= 0 and seat_index < definition.capacity:
			next_seats[peer_id] = seat_index
	_passenger_seats_by_peer = next_seats


func _assign_npc_occupancy_snapshot(npc_queue: Array, npc_seats: Dictionary) -> void:
	var next_queue: Array[int] = []
	var seen_guest_ids: Dictionary[int, bool] = {}
	for guest_value: Variant in npc_queue:
		var guest_id: int = int(guest_value)
		if (
			guest_id >= 0
			and guest_id < 300
			and not seen_guest_ids.has(guest_id)
			and next_queue.size() < definition.queue_capacity
		):
			next_queue.append(guest_id)
			seen_guest_ids[guest_id] = true
	var next_seats: Dictionary[int, int] = {}
	var occupied_seats: Array[int] = []
	for player_seat: Variant in _passenger_seats_by_peer.values():
		occupied_seats.append(int(player_seat))
	for guest_value: Variant in npc_seats:
		var guest_id: int = int(guest_value)
		var seat_index: int = int(npc_seats[guest_value])
		if (
			guest_id >= 0
			and guest_id < 300
			and not seen_guest_ids.has(guest_id)
			and seat_index >= 0
			and seat_index < definition.capacity
			and not occupied_seats.has(seat_index)
		):
			next_seats[guest_id] = seat_index
			seen_guest_ids[guest_id] = true
			occupied_seats.append(seat_index)
	_npc_queue = next_queue
	_npc_seats_by_guest = next_seats


func _peer_is_claimed_by_another_ride(peer_id: int) -> bool:
	var claim: WeakRef = _ride_claims_by_peer.get(peer_id)
	if claim == null:
		return false
	var claimed_ride: Variant = claim.get_ref()
	if claimed_ride == null:
		_ride_claims_by_peer.erase(peer_id)
		return false
	return claimed_ride != self


func _clear_passenger_claim(peer_id: int) -> void:
	var claim: WeakRef = _ride_claims_by_peer.get(peer_id)
	if claim == null:
		return
	if claim.get_ref() == self or claim.get_ref() == null:
		_ride_claims_by_peer.erase(peer_id)


func _clear_all_passenger_claims() -> void:
	for peer_id: int in _passenger_seats_by_peer:
		_clear_passenger_claim(peer_id)


func _player_disembark_rejection_reason(peer_id: int) -> StringName:
	if not _passenger_seats_by_peer.has(peer_id):
		return &"not_seated"
	if current_state != State.LOADING:
		return &"dispatch_committed"
	return &""


func _mark_occupancy_changed() -> void:
	_occupancy_revision += 1


func _set_repair_stage(next_stage: RepairStage, broadcast: bool = true) -> void:
	if repair_stage == next_stage:
		return
	var previous: RepairStage = repair_stage
	repair_stage = next_stage
	repair_stage_changed.emit(previous, repair_stage)
	if broadcast:
		_broadcast_authoritative_state()


func _accept_peer_transaction(peer_id: int, transaction_id: int) -> bool:
	if peer_id <= 0 or transaction_id <= 0:
		return false
	var last_transaction: int = _last_transaction_by_peer.get(peer_id, 0)
	if transaction_id <= last_transaction:
		return false
	_last_transaction_by_peer[peer_id] = transaction_id
	return true


func _is_peer_near_interaction(
	peer_id: int,
	target_node_name: StringName,
	radius_m: float = 4.5
) -> bool:
	if peer_id == 1:
		return true
	var target := get_node_or_null(NodePath(String(target_node_name))) as Node3D
	if target == null:
		return false
	var replicator := get_tree().get_first_node_in_group(
		&"remote_player_replicator"
	) as RemotePlayerReplicator
	return (
		replicator != null
		and replicator.is_peer_within(peer_id, target.global_position, radius_m)
	)


func _is_transition_allowed(from: State, to: State) -> bool:
	match from:
		State.CLOSED:
			return to == State.INSPECTION
		State.INSPECTION:
			return to == State.FAULTED or (to == State.TESTING and not has_fault and has_power)
		State.TESTING:
			return to in [State.READY, State.FAULTED, State.EMERGENCY_STOP]
		State.READY:
			return (
				(to == State.LOADING and has_power)
				or to in [State.CLOSED, State.FAULTED, State.EMERGENCY_STOP]
			)
		State.LOADING:
			return (
				(to == State.RUNNING and has_power and total_rider_count() > 0)
				or to == State.UNLOADING
				or to == State.EMERGENCY_STOP
			)
		State.RUNNING:
			return to == State.UNLOADING or to == State.EMERGENCY_STOP
		State.UNLOADING:
			return to in [State.READY, State.EMERGENCY_STOP]
		State.EMERGENCY_STOP:
			return to == State.FAULTED
		State.FAULTED:
			return to == State.INSPECTION
		_:
			return false


func _validated_persistent_npc_occupancy(value: Variant) -> Dictionary:
	if typeof(value) != TYPE_DICTIONARY:
		return {"ok": false}
	var configuration: Dictionary = value as Dictionary
	var queue_value: Variant = configuration.get("npc_queue", [])
	var seats_value: Variant = configuration.get("npc_seats_by_guest", {})
	var boarding_elapsed_value: float = float(
		configuration.get("npc_boarding_elapsed_s", 0.0)
	)
	var occupancy_revision_value: int = int(
		configuration.get("occupancy_revision", 0)
	)
	if (
		typeof(queue_value) != TYPE_ARRAY
		or typeof(seats_value) != TYPE_DICTIONARY
		or not is_finite(boarding_elapsed_value)
		or boarding_elapsed_value < 0.0
		or occupancy_revision_value < 0
	):
		return {"ok": false}
	var restored_queue: Array[int] = []
	var restored_seats: Dictionary[int, int] = {}
	var seen_guests: Dictionary[int, bool] = {}
	for guest_value: Variant in queue_value as Array:
		if typeof(guest_value) != TYPE_INT and typeof(guest_value) != TYPE_FLOAT:
			return {"ok": false}
		if not is_equal_approx(float(guest_value), float(int(guest_value))):
			return {"ok": false}
		var guest_id: int = int(guest_value)
		if guest_id < 0 or guest_id >= 300 or seen_guests.has(guest_id):
			return {"ok": false}
		restored_queue.append(guest_id)
		seen_guests[guest_id] = true
	if restored_queue.size() > definition.queue_capacity:
		return {"ok": false}
	var occupied_seats: Array[int] = []
	for guest_key: Variant in seats_value as Dictionary:
		var guest_id: int = -1
		if typeof(guest_key) in [TYPE_INT, TYPE_FLOAT]:
			if not is_equal_approx(float(guest_key), float(int(guest_key))):
				return {"ok": false}
			guest_id = int(guest_key)
		elif typeof(guest_key) in [TYPE_STRING, TYPE_STRING_NAME]:
			var guest_key_text: String = String(guest_key)
			if not guest_key_text.is_valid_int():
				return {"ok": false}
			guest_id = guest_key_text.to_int()
		else:
			return {"ok": false}
		var seat_value: Variant = (seats_value as Dictionary)[guest_key]
		if typeof(seat_value) != TYPE_INT and typeof(seat_value) != TYPE_FLOAT:
			return {"ok": false}
		var seat_index: int = int(seat_value)
		if (
			guest_id < 0
			or guest_id >= 300
			or seen_guests.has(guest_id)
			or seat_index < 0
			or seat_index >= definition.capacity
			or occupied_seats.has(seat_index)
		):
			return {"ok": false}
		restored_seats[guest_id] = seat_index
		seen_guests[guest_id] = true
		occupied_seats.append(seat_index)
	if restored_seats.size() > definition.capacity:
		return {"ok": false}
	return {
		"ok": true,
		"queue": restored_queue,
		"seats": restored_seats,
		"boarding_elapsed_s": boarding_elapsed_value,
		"occupancy_revision": occupancy_revision_value,
	}


func _normalize_restored_occupancy_state() -> void:
	if current_state not in [
		State.READY,
		State.LOADING,
		State.RUNNING,
		State.UNLOADING,
	]:
		_npc_queue.clear()
	if current_state not in [State.LOADING, State.RUNNING, State.EMERGENCY_STOP]:
		_npc_seats_by_guest.clear()
	if current_state == State.LOADING and total_rider_count() == 0 and _npc_queue.is_empty():
		current_state = State.FAULTED if has_fault else State.READY
		state_elapsed_s = 0.0
	elif current_state == State.RUNNING and total_rider_count() == 0:
		current_state = State.UNLOADING
		state_elapsed_s = 0.0
	elif current_state == State.EMERGENCY_STOP and total_rider_count() == 0:
		current_state = State.FAULTED
		state_elapsed_s = 0.0
	_auto_dispatch_pending = (
		current_state == State.LOADING
		and npc_operator_assigned
		and automatic_operation_enabled
		and (total_rider_count() > 0 or not _npc_queue.is_empty())
	)


func _is_authority() -> bool:
	return not multiplayer.has_multiplayer_peer() or multiplayer.is_server()


func _is_vector3_array(value: Variant) -> bool:
	return typeof(value) == TYPE_ARRAY and (value as Array).size() == 3


func _array_to_vector3(value: Array) -> Vector3:
	return Vector3(float(value[0]), float(value[1]), float(value[2]))
