class_name CarouselMaintenanceController
extends RideStateExtension


signal semantic_snapshot_changed(snapshot: Dictionary)
signal component_state_changed(
	component_id: StringName,
	state_id: StringName,
	revision: int
)
signal interaction_outcome_received(outcome: InteractionIntentOutcome)
signal guest_reaction_requested(
	reaction_id: StringName,
	world_position: Vector3,
	deterministic_seed: int
)

enum RepairChoice {
	NONE,
	TENSION,
	REPLACE,
}

enum RideProgram {
	FAMILY,
	STANDARD,
}

const POINT_DIAGNOSTICS: StringName = &"carousel_diagnostics"
const POINT_DISCONNECT: StringName = &"carousel_disconnect"
const POINT_JOG_WHEEL: StringName = &"carousel_jog_wheel"
const POINT_ALIGNMENT_PIN: StringName = &"carousel_alignment_pin"
const POINT_HATCH: StringName = &"carousel_hatch"
const POINT_TENSIONER: StringName = &"carousel_tensioner"
const POINT_BELT_SOCKET: StringName = &"carousel_belt_socket"
const POINT_TEST: StringName = &"carousel_test"
const POINT_GATE: StringName = &"carousel_entry_gate"
const POINT_RESTRAINTS: StringName = &"carousel_restraints"
const POINT_DISPATCH: StringName = &"carousel_dispatch"
const POINT_PROGRAM: StringName = &"carousel_program"
const POINT_EMERGENCY: StringName = &"carousel_emergency_stop"

# Transitional aliases keep older smoke-test callers parseable while the
# player-facing scene no longer exposes key or individual latch sockets.
const POINT_KEY: StringName = POINT_DIAGNOSTICS
const POINT_SCANNER: StringName = POINT_DIAGNOSTICS
const POINT_LATCH_LEFT: StringName = POINT_HATCH
const POINT_LATCH_RIGHT: StringName = POINT_HATCH

const ACTION_SCAN: StringName = &"scan_drive"
const ACTION_KNOCK_DIAGNOSE: StringName = &"knock_diagnose_drive"
const ACTION_DISCONNECT: StringName = &"disconnect_service_power"
const ACTION_JOG_FORWARD: StringName = &"jog_carousel_forward"
const ACTION_JOG_REVERSE: StringName = &"jog_carousel_reverse"
const ACTION_ALIGNMENT_PIN: StringName = &"try_alignment_pin"
const ACTION_OPEN_HATCH: StringName = &"open_service_hatch"
const ACTION_RATCHET_PUSH: StringName = &"ratchet_tension_push"
const ACTION_RATCHET_PULL: StringName = &"ratchet_tension_pull"
const ACTION_REPLACE: StringName = &"replace_drive_belt"
const ACTION_CLOSE_HATCH: StringName = &"close_service_hatch"
const ACTION_RECONNECT: StringName = &"reconnect_service_power"
const ACTION_TEST: StringName = &"empty_test"
const ACTION_GATE: StringName = &"toggle_entry_gate"
const ACTION_RESTRAINTS: StringName = &"toggle_restraints"
const ACTION_DISPATCH: StringName = &"dispatch_carousel"
const ACTION_PROGRAM: StringName = &"select_program"
const ACTION_EMERGENCY: StringName = &"emergency_stop_or_reset"

const TOOL_SCANNER: StringName = &"SCANNER"
const TOOL_WRENCH: StringName = &"UNIVERSAL_WRENCH"
const RPC_CHANNEL: int = 18

@export var definition: CarouselMaintenanceDefinition
@export var ride_path: NodePath = NodePath("..")
@export var interaction_points_path: NodePath = NodePath("InteractionPoints")

@onready var ride: RideStateMachine = get_node(ride_path) as RideStateMachine
@onready var lifecycle: InteractionLifecycle = %InteractionLifecycle
@onready var _interaction_points: Node3D = get_node(interaction_points_path) as Node3D

var inspection_key_on: bool = false
var diagnostic_complete: bool = false
var diagnostic_knock_count: int = 0
var service_power_isolated: bool = false
var left_latch_open: bool = false
var right_latch_open: bool = false
var hatch_open: bool = false
var manual_alignment_detent: int = 0
var last_jog_direction: int = 0
var alignment_locked: bool = false
var alignment_pin_miss_count: int = 0
var ratchet_stroke_count: int = 0
var last_ratchet_direction: int = 0
var ratchet_slip_count: int = 0
var repair_choice: RepairChoice = RepairChoice.NONE
var belt_condition: float = 0.0
var test_required: bool = true
var entry_gate_open: bool = false
var restraints_locked: bool = false
var selected_program: RideProgram = RideProgram.FAMILY
var temporary_repair_cycle_count: int = 0
var temporary_repair_warning_active: bool = false

var _points_by_id: Dictionary[StringName, CarouselInteractionPoint] = {}
var _point_revisions: Dictionary[StringName, InteractionRevision] = {}
var _claims := InteractionPointClaimRegistry.new()
var _ledger := InteractionTransactionLedger.new()
var _active_action: CarouselActiveInteraction
var _next_local_transaction_id: int = 1
var _temporary_fault_pending: bool = false


func _ready() -> void:
	assert(definition != null, "CarouselMaintenanceController requires typed data")
	assert(definition.validation_errors().is_empty(), "; ".join(definition.validation_errors()))
	assert(ride != null, "CarouselMaintenanceController requires its RideStateMachine owner")
	_collect_interaction_points()
	manual_alignment_detent = (
		definition.initial_fault_detent
		if ride.has_fault or ride.starts_with_fault
		else definition.service_alignment_detent
	)
	belt_condition = (
		definition.faulted_belt_condition
		if ride.has_fault or ride.starts_with_fault
		else definition.replacement_belt_condition
	)
	ride.state_changed.connect(_on_ride_state_changed)
	_apply_selected_program()
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	_sync_manual_motion_phase.call_deferred()
	_emit_full_snapshot()


func _exit_tree() -> void:
	if ride != null and ride.state_changed.is_connected(_on_ride_state_changed):
		ride.state_changed.disconnect(_on_ride_state_changed)
	if multiplayer.peer_connected.is_connected(_on_peer_connected):
		multiplayer.peer_connected.disconnect(_on_peer_connected)
	if multiplayer.peer_disconnected.is_connected(_on_peer_disconnected):
		multiplayer.peer_disconnected.disconnect(_on_peer_disconnected)


func _process(delta: float) -> void:
	if not _is_authority() or _active_action == null:
		return
	var active_point: CarouselInteractionPoint = _points_by_id.get(
		_active_action.intent.point_id
	)
	if (
		active_point == null
		or not _actor_is_near_point(_active_action.intent, active_point)
	):
		_cancel_active_action(
			_active_action.intent.actor_peer_id,
			_active_action.intent.transaction_id,
			_active_action.intent.point_id
		)
		return
	var now_tick: int = _claim_tick()
	_claims.renew(
		_active_action.intent.point_id,
		_active_action.intent.actor_peer_id,
		_active_action.intent.transaction_id,
		now_tick,
		definition.claim_lease_ticks
	)
	_active_action.elapsed_s += maxf(delta, 0.0)
	var progress: float = _active_action.normalized_progress()
	if (
		progress >= 1.0
		or progress - _active_action.last_published_progress
		>= definition.progress_publish_step
	):
		_active_action.last_published_progress = progress
		_publish_progress(_active_action.intent, progress)
	if progress >= 1.0:
		_commit_active_action()


func manages_repair_timing() -> bool:
	return true


func local_actor_peer_id() -> int:
	return multiplayer.get_unique_id() if multiplayer.has_multiplayer_peer() else 1


func take_local_transaction_id() -> int:
	var transaction_id: int = _next_local_transaction_id
	_next_local_transaction_id += 1
	return transaction_id


func point_revision(point_id: StringName) -> int:
	return _revision_for(point_id).current()


func contextual_component_action(
	point_id: StringName,
	candidate_action_ids: Array[StringName]
) -> StringName:
	if candidate_action_ids.is_empty():
		return &""
	if candidate_action_ids.size() == 1:
		return candidate_action_ids[0]
	if (
		point_id == POINT_DISCONNECT
		and candidate_action_ids.has(ACTION_DISCONNECT)
		and candidate_action_ids.has(ACTION_RECONNECT)
	):
		return ACTION_RECONNECT if service_power_isolated else ACTION_DISCONNECT
	if (
		point_id == POINT_HATCH
		and candidate_action_ids.has(ACTION_OPEN_HATCH)
		and candidate_action_ids.has(ACTION_CLOSE_HATCH)
	):
		return ACTION_CLOSE_HATCH if hatch_open else ACTION_OPEN_HATCH
	return &""


func equipped_tool_for(action_id: StringName) -> StringName:
	match action_id:
		ACTION_SCAN:
			return TOOL_SCANNER
		ACTION_RATCHET_PUSH, ACTION_RATCHET_PULL:
			return TOOL_WRENCH
	return &""


func carried_item_for(action_id: StringName) -> StringName:
	return WorkshopInventory.DRIVE_BELT if action_id == ACTION_REPLACE else &""


func action_requires_hold(action_id: StringName) -> bool:
	if definition == null or definition.procedure == null:
		return false
	var action: InteractionActionDefinition = definition.procedure.action_definition(action_id)
	return (
		action != null
		and action.duration_s > 0.0
		and action.kind in [
			InteractionActionDefinition.Kind.HOLD,
			InteractionActionDefinition.Kind.COOPERATIVE,
		]
	)


func submit_local_intent(intent: InteractionIntent) -> bool:
	if intent == null or not intent.is_structurally_valid():
		return false
	if _is_authority():
		return _handle_intent(intent)
	if not _is_connected_client():
		return false
	_request_action.rpc_id(
		1,
		String(intent.point_id),
		String(intent.component_id),
		String(intent.action_id),
		intent.expected_revision,
		intent.transaction_id
	)
	return true


func cancel_local_action(
	point_id: StringName,
	actor_peer_id: int,
	transaction_id: int
) -> bool:
	if point_id.is_empty() or actor_peer_id <= 0 or transaction_id <= 0:
		return false
	if _is_authority():
		return _cancel_active_action(actor_peer_id, transaction_id, point_id)
	if not _is_connected_client():
		return false
	_request_action_cancel.rpc_id(1, String(point_id), transaction_id)
	return true


func prompt_for(
	point_id: StringName,
	action_id: StringName,
	player: PlayerController
) -> String:
	if (
		_active_action != null
		and _active_action.intent.point_id == point_id
	):
		return "%s · %d%%" % [
			_action_label(action_id),
			roundi(_active_action.normalized_progress() * 100.0),
		]
	var preview_intent := InteractionIntent.create(
		local_actor_peer_id(),
		1,
		point_revision(point_id),
		point_id,
		_component_for_point(point_id),
		action_id,
		player.global_position,
		equipped_tool_for(action_id),
		carried_item_for(action_id)
	)
	var point: CarouselInteractionPoint = _points_by_id.get(point_id)
	var action: InteractionActionDefinition = definition.procedure.action_definition(action_id)
	var reason: InteractionIntentOutcome.RejectReason = _semantic_reject_reason(
		preview_intent,
		point,
		action
	)
	var label: String = _action_label(action_id)
	if reason == InteractionIntentOutcome.RejectReason.NONE:
		return label
	return "%s · %s" % [label, _reason_label(reason, action_id)]


func capture_ride_extension_state() -> Dictionary:
	var revisions: Dictionary = {}
	for point_id: StringName in _point_revisions:
		revisions[String(point_id)] = _point_revisions[point_id].current()
	return {
		"schema_version": 1,
		"inspection_key_on": inspection_key_on,
		"diagnostic_complete": diagnostic_complete,
		"diagnostic_knock_count": diagnostic_knock_count,
		"service_power_isolated": service_power_isolated,
		"left_latch_open": left_latch_open,
		"right_latch_open": right_latch_open,
		"hatch_open": hatch_open,
		"manual_alignment_detent": manual_alignment_detent,
		"last_jog_direction": last_jog_direction,
		"alignment_locked": alignment_locked,
		"alignment_pin_miss_count": alignment_pin_miss_count,
		"ratchet_stroke_count": ratchet_stroke_count,
		"last_ratchet_direction": last_ratchet_direction,
		"ratchet_slip_count": ratchet_slip_count,
		"repair_choice": repair_choice,
		"belt_condition": belt_condition,
		"test_required": test_required,
		"entry_gate_open": entry_gate_open,
		"restraints_locked": restraints_locked,
		"selected_program": selected_program,
		"temporary_repair_cycle_count": temporary_repair_cycle_count,
		"temporary_repair_warning_active": temporary_repair_warning_active,
		"temporary_fault_pending": _temporary_fault_pending,
		"point_revisions": revisions,
	}


func validate_ride_extension_state(value: Dictionary) -> Error:
	return _validate_snapshot(value)


func restore_ride_extension_state(value: Dictionary) -> Error:
	var validation_error: Error = _validate_snapshot(value)
	if validation_error != OK:
		return validation_error
	_apply_snapshot(value)
	_claims = InteractionPointClaimRegistry.new()
	_active_action = null
	_emit_full_snapshot()
	if (
		_temporary_fault_pending
		and ride.current_state == RideStateMachine.State.READY
	):
		_trigger_temporary_fault.call_deferred()
	return OK


func semantic_snapshot() -> Dictionary:
	return capture_ride_extension_state().duplicate(true)


func _collect_interaction_points() -> void:
	_points_by_id.clear()
	_collect_interaction_points_below(_interaction_points)


func _collect_interaction_points_below(parent: Node) -> void:
	for child: Node in parent.get_children():
		var point := child as CarouselInteractionPoint
		if point != null:
			assert(not _points_by_id.has(point.point_id), "Duplicate Carousel point_id")
			_points_by_id[point.point_id] = point
			_revision_for(point.point_id)
		_collect_interaction_points_below(child)


func _handle_intent(intent: InteractionIntent) -> bool:
	if (
		_active_action != null
		and _active_action.intent.actor_peer_id == intent.actor_peer_id
		and _active_action.intent.key() != intent.key()
	):
		return _reject_intent(
			intent,
			InteractionIntentOutcome.RejectReason.POINT_BUSY,
			false
		)
	var classification: InteractionTransactionLedger.Classification = _ledger.classify(
		intent.actor_peer_id,
		intent.transaction_id
	)
	if classification == InteractionTransactionLedger.Classification.DUPLICATE:
		var cached: InteractionIntentOutcome = _ledger.outcome_for(
			intent.actor_peer_id,
			intent.transaction_id
		)
		_send_outcome(cached)
		return cached != null and cached.accepted
	if (
		_active_action != null
		and _active_action.intent.key() == intent.key()
	):
		return true
	if classification != InteractionTransactionLedger.Classification.NEW:
		return _reject_intent(
			intent,
			InteractionIntentOutcome.RejectReason.INVALID_INTENT,
			false
		)
	var point: CarouselInteractionPoint = _points_by_id.get(intent.point_id)
	if point == null:
		return _reject_intent(
			intent,
			InteractionIntentOutcome.RejectReason.UNKNOWN_POINT
		)
	var action: InteractionActionDefinition = definition.procedure.action_definition(
		intent.action_id
	)
	if action == null:
		return _reject_intent(
			intent,
			InteractionIntentOutcome.RejectReason.UNKNOWN_ACTION
		)
	if (
		not point.accepts_intent_shape(intent)
		or action.target_component_id != intent.component_id
	):
		return _reject_intent(
			intent,
			InteractionIntentOutcome.RejectReason.INVALID_INTENT
		)
	if not _actor_is_near_point(intent, point):
		return _reject_intent(
			intent,
			InteractionIntentOutcome.RejectReason.OUT_OF_RANGE
		)
	if not _revision_for(intent.point_id).matches(intent.expected_revision):
		return _reject_intent(
			intent,
			InteractionIntentOutcome.RejectReason.STALE_REVISION
		)
	var semantic_reason: InteractionIntentOutcome.RejectReason = _semantic_reject_reason(
		intent,
		point,
		action
	)
	if semantic_reason != InteractionIntentOutcome.RejectReason.NONE:
		return _reject_intent(intent, semantic_reason)
	var claim_result: InteractionPointClaimRegistry.ClaimResult = _claims.try_claim(
		intent.point_id,
		intent.actor_peer_id,
		intent.transaction_id,
		intent.expected_revision,
		_claim_tick(),
		definition.claim_lease_ticks
	)
	if claim_result not in [
		InteractionPointClaimRegistry.ClaimResult.ACQUIRED,
		InteractionPointClaimRegistry.ClaimResult.ALREADY_OWNED,
	]:
		return _reject_intent(
			intent,
			InteractionIntentOutcome.RejectReason.POINT_BUSY
		)
	_publish_started(intent)
	if action.duration_s > 0.0:
		_active_action = CarouselActiveInteraction.create(intent, action)
		return true
	return _commit_intent(intent, action)


func _semantic_reject_reason(
	intent: InteractionIntent,
	point: CarouselInteractionPoint,
	action: InteractionActionDefinition
) -> InteractionIntentOutcome.RejectReason:
	if point == null or action == null:
		return InteractionIntentOutcome.RejectReason.INVALID_INTENT
	if (
		_active_action != null
		and _active_action.intent.actor_peer_id == intent.actor_peer_id
		and _active_action.intent.key() != intent.key()
	):
		return InteractionIntentOutcome.RejectReason.POINT_BUSY
	if (
		_active_action != null
		and intent.action_id in [
			ACTION_RATCHET_PUSH,
			ACTION_RATCHET_PULL,
			ACTION_REPLACE,
		]
		and _active_action.intent.key() != intent.key()
	):
		return InteractionIntentOutcome.RejectReason.POINT_BUSY
	if not action.required_tool_id.is_empty() and not _actor_has_tool(
		intent.actor_peer_id,
		action.required_tool_id
	):
		return InteractionIntentOutcome.RejectReason.MISSING_TOOL
	if (
		action.required_item_id == WorkshopInventory.DRIVE_BELT
		and not WorkshopInventory.peer_has_part(
			intent.actor_peer_id,
			WorkshopInventory.DRIVE_BELT
		)
	):
		return InteractionIntentOutcome.RejectReason.MISSING_ITEM
	match intent.action_id:
		ACTION_SCAN, ACTION_KNOCK_DIAGNOSE:
			if (
				not ride.has_fault
				or diagnostic_complete
				or ride.current_state not in [
					RideStateMachine.State.CLOSED,
					RideStateMachine.State.INSPECTION,
					RideStateMachine.State.FAULTED,
				]
				or (
					ride.current_state == RideStateMachine.State.FAULTED
					and ride.repair_stage not in [
						RideStateMachine.RepairStage.UNIDENTIFIED,
						RideStateMachine.RepairStage.SCANNING,
					]
				)
			):
				return InteractionIntentOutcome.RejectReason.MISSING_PREREQUISITE
		ACTION_DISCONNECT:
			if (
				not diagnostic_complete
				or ride.current_state != RideStateMachine.State.FAULTED
				or service_power_isolated
				or hatch_open
			):
				return InteractionIntentOutcome.RejectReason.MISSING_PREREQUISITE
		ACTION_JOG_FORWARD, ACTION_JOG_REVERSE:
			if (
				ride.current_state != RideStateMachine.State.FAULTED
				or not diagnostic_complete
				or not service_power_isolated
				or hatch_open
				or alignment_locked
				or repair_choice != RepairChoice.NONE
				or ride.repair_stage != RideStateMachine.RepairStage.IDENTIFIED
			):
				return InteractionIntentOutcome.RejectReason.MISSING_PREREQUISITE
		ACTION_ALIGNMENT_PIN:
			if (
				ride.current_state != RideStateMachine.State.FAULTED
				or not diagnostic_complete
				or not service_power_isolated
				or hatch_open
				or alignment_locked
				or repair_choice != RepairChoice.NONE
				or ride.repair_stage != RideStateMachine.RepairStage.IDENTIFIED
			):
				return InteractionIntentOutcome.RejectReason.MISSING_PREREQUISITE
		ACTION_OPEN_HATCH:
			if (
				ride.current_state != RideStateMachine.State.FAULTED
				or not diagnostic_complete
				or not service_power_isolated
				or not alignment_locked
				or hatch_open
				or repair_choice != RepairChoice.NONE
				or ride.repair_stage != RideStateMachine.RepairStage.IDENTIFIED
			):
				return InteractionIntentOutcome.RejectReason.SAFETY_INTERLOCK
		ACTION_RATCHET_PUSH, ACTION_RATCHET_PULL, ACTION_REPLACE:
			if (
				ride.current_state != RideStateMachine.State.FAULTED
				or not diagnostic_complete
				or not service_power_isolated
				or not left_latch_open
				or not right_latch_open
				or not hatch_open
				or not alignment_locked
				or repair_choice != RepairChoice.NONE
				or ride.repair_stage != RideStateMachine.RepairStage.IDENTIFIED
			):
				return InteractionIntentOutcome.RejectReason.MISSING_PREREQUISITE
		ACTION_CLOSE_HATCH:
			if (
				ride.current_state != RideStateMachine.State.FAULTED
				or not service_power_isolated
				or not hatch_open
				or repair_choice == RepairChoice.NONE
				or ride.repair_stage != RideStateMachine.RepairStage.PART_INSTALLED
			):
				return InteractionIntentOutcome.RejectReason.SAFETY_INTERLOCK
		ACTION_RECONNECT:
			if (
				ride.current_state != RideStateMachine.State.FAULTED
				or not service_power_isolated
				or hatch_open
				or left_latch_open
				or right_latch_open
				or repair_choice == RepairChoice.NONE
				or ride.repair_stage != RideStateMachine.RepairStage.PART_INSTALLED
			):
				return InteractionIntentOutcome.RejectReason.SAFETY_INTERLOCK
		ACTION_TEST:
			if (
				ride.current_state != RideStateMachine.State.INSPECTION
				or ride.has_fault
				or not test_required
				or not _service_bay_safe()
				or not ride.has_power
			):
				return InteractionIntentOutcome.RejectReason.SAFETY_INTERLOCK
		ACTION_GATE:
			if (
				ride.current_state not in [
					RideStateMachine.State.READY,
					RideStateMachine.State.LOADING,
				]
				or test_required
				or not _service_bay_safe()
			):
				return InteractionIntentOutcome.RejectReason.SAFETY_INTERLOCK
		ACTION_RESTRAINTS:
			if ride.current_state != RideStateMachine.State.LOADING or entry_gate_open:
				return InteractionIntentOutcome.RejectReason.SAFETY_INTERLOCK
		ACTION_DISPATCH:
			if (
				ride.current_state != RideStateMachine.State.LOADING
				or entry_gate_open
				or not restraints_locked
				or ride.total_rider_count() <= 0
				or not ride.has_power
				or not _service_bay_safe()
			):
				return InteractionIntentOutcome.RejectReason.SAFETY_INTERLOCK
		ACTION_PROGRAM:
			if ride.current_state not in [
				RideStateMachine.State.READY,
				RideStateMachine.State.LOADING,
			]:
				return InteractionIntentOutcome.RejectReason.SAFETY_INTERLOCK
		ACTION_EMERGENCY:
			if ride.current_state not in [
				RideStateMachine.State.TESTING,
				RideStateMachine.State.READY,
				RideStateMachine.State.LOADING,
				RideStateMachine.State.RUNNING,
				RideStateMachine.State.UNLOADING,
				RideStateMachine.State.EMERGENCY_STOP,
			]:
				return InteractionIntentOutcome.RejectReason.MISSING_PREREQUISITE
	return InteractionIntentOutcome.RejectReason.NONE


func _commit_active_action() -> void:
	var active: CarouselActiveInteraction = _active_action
	_active_action = null
	_commit_intent(active.intent, active.action)


func _cancel_active_action(
	actor_peer_id: int,
	transaction_id: int,
	point_id: StringName
) -> bool:
	if (
		_active_action == null
		or _active_action.intent.actor_peer_id != actor_peer_id
		or _active_action.intent.transaction_id != transaction_id
		or _active_action.intent.point_id != point_id
	):
		return false
	var intent: InteractionIntent = _active_action.intent
	_active_action = null
	_claims.release(intent.point_id, intent.actor_peer_id, intent.transaction_id)
	_reject_intent(intent, InteractionIntentOutcome.RejectReason.CANCELLED)
	_publish_recovery(intent)
	return true


func _commit_intent(
	intent: InteractionIntent,
	action: InteractionActionDefinition
) -> bool:
	var semantic_reason: InteractionIntentOutcome.RejectReason = _semantic_reject_reason(
		intent,
		_points_by_id.get(intent.point_id),
		action
	)
	if semantic_reason != InteractionIntentOutcome.RejectReason.NONE:
		_claims.release(intent.point_id, intent.actor_peer_id, intent.transaction_id)
		return _reject_intent(intent, semantic_reason)
	var semantic_event_id: StringName = _apply_semantic_action(
		intent,
		action.semantic_effect_id
	)
	if semantic_event_id.is_empty():
		_claims.release(intent.point_id, intent.actor_peer_id, intent.transaction_id)
		return _reject_intent(
			intent,
			InteractionIntentOutcome.RejectReason.SAFETY_INTERLOCK
		)
	var resulting_revision: int = _revision_for(intent.point_id).commit(
		intent.expected_revision
	)
	if resulting_revision < 0:
		_claims.release(intent.point_id, intent.actor_peer_id, intent.transaction_id)
		return _reject_intent(
			intent,
			InteractionIntentOutcome.RejectReason.STALE_REVISION
		)
	var seed: int = _seed_for(intent, resulting_revision)
	var outcome := InteractionIntentOutcome.accept(
		intent,
		resulting_revision,
		semantic_event_id,
		seed
	)
	_ledger.record(outcome)
	_claims.release(intent.point_id, intent.actor_peer_id, intent.transaction_id)
	_publish_commit(intent, outcome)
	_emit_component_state(intent.component_id, resulting_revision)
	_try_complete_reassembly()
	_emit_full_snapshot()
	_broadcast_snapshot()
	_send_outcome(outcome)
	return true


func _apply_semantic_action(
	intent: InteractionIntent,
	default_semantic_event_id: StringName
) -> StringName:
	match intent.action_id:
		ACTION_SCAN:
			if not _begin_fault_diagnosis():
				return &""
			if not ride.perform_explicit_fault_scan_complete():
				return &""
			diagnostic_complete = true
		ACTION_KNOCK_DIAGNOSE:
			if not _begin_fault_diagnosis():
				return &""
			diagnostic_knock_count += 1
			if diagnostic_knock_count >= definition.knock_diagnosis_hits_required:
				if not ride.perform_explicit_fault_scan_complete():
					return &""
				diagnostic_complete = true
				return &"carousel_drive_diagnosed_by_knock"
			return &"carousel_drive_knocked"
		ACTION_DISCONNECT:
			service_power_isolated = true
		ACTION_JOG_FORWARD:
			if not _jog_manual_alignment(1):
				return &""
		ACTION_JOG_REVERSE:
			if not _jog_manual_alignment(-1):
				return &""
		ACTION_ALIGNMENT_PIN:
			if manual_alignment_detent == definition.service_alignment_detent:
				alignment_locked = true
				return &"carousel_alignment_locked"
			alignment_pin_miss_count += 1
			var miss_direction: int = last_jog_direction if last_jog_direction != 0 else 1
			if not _set_manual_alignment_detent(
				manual_alignment_detent
				+ miss_direction * definition.pin_miss_extra_detents
			):
				alignment_pin_miss_count -= 1
				return &""
			guest_reaction_requested.emit(
				&"carousel_alignment_pin_miss",
				global_position,
				_seed_from_values(alignment_pin_miss_count, manual_alignment_detent)
			)
			return &"carousel_alignment_pin_missed"
		ACTION_OPEN_HATCH:
			left_latch_open = true
			right_latch_open = true
			hatch_open = true
		ACTION_RATCHET_PUSH:
			return _apply_ratchet_stroke(1)
		ACTION_RATCHET_PULL:
			return _apply_ratchet_stroke(-1)
		ACTION_REPLACE:
			if not WorkshopInventory.consume_peer_part(
				intent.actor_peer_id,
				WorkshopInventory.DRIVE_BELT
			):
				return &""
			if not ride.perform_explicit_repair_install_complete():
				return &""
			repair_choice = RepairChoice.REPLACE
			belt_condition = definition.replacement_belt_condition
			temporary_repair_cycle_count = 0
			temporary_repair_warning_active = false
			_temporary_fault_pending = false
		ACTION_CLOSE_HATCH:
			hatch_open = false
			left_latch_open = false
			right_latch_open = false
			alignment_locked = false
		ACTION_RECONNECT:
			service_power_isolated = false
		ACTION_TEST:
			if not ride.perform_explicit_empty_test_start():
				return &""
		ACTION_GATE:
			if ride.current_state == RideStateMachine.State.READY:
				if not ride.perform_explicit_loading_open():
					return &""
				entry_gate_open = true
				restraints_locked = false
			else:
				entry_gate_open = not entry_gate_open
				if entry_gate_open:
					restraints_locked = false
		ACTION_RESTRAINTS:
			restraints_locked = not restraints_locked
		ACTION_DISPATCH:
			if not ride.perform_explicit_dispatch():
				return &""
		ACTION_PROGRAM:
			selected_program = (
				RideProgram.STANDARD
				if selected_program == RideProgram.FAMILY
				else RideProgram.FAMILY
			)
			_apply_selected_program()
		ACTION_EMERGENCY:
			if ride.current_state == RideStateMachine.State.EMERGENCY_STOP:
				if not ride.perform_explicit_emergency_acknowledge():
					return &""
			elif not ride.perform_explicit_emergency_stop():
				return &""
		_:
			return &""
	return default_semantic_event_id


func _begin_fault_diagnosis() -> bool:
	if ride.current_state == RideStateMachine.State.CLOSED:
		if not ride.perform_explicit_inspection_start():
			return false
		inspection_key_on = true
	if (
		ride.current_state == RideStateMachine.State.INSPECTION
		or (
			ride.current_state == RideStateMachine.State.FAULTED
			and ride.repair_stage == RideStateMachine.RepairStage.UNIDENTIFIED
		)
	):
		return ride.perform_explicit_fault_scan_start()
	return (
		ride.current_state == RideStateMachine.State.FAULTED
		and ride.repair_stage == RideStateMachine.RepairStage.SCANNING
	)


func _jog_manual_alignment(direction: int) -> bool:
	if direction not in [-1, 1]:
		return false
	if not _set_manual_alignment_detent(manual_alignment_detent + direction):
		return false
	last_jog_direction = direction
	return true


func _set_manual_alignment_detent(value: int) -> bool:
	var previous_detent: int = manual_alignment_detent
	manual_alignment_detent = posmod(value, definition.jog_detent_count)
	if _sync_manual_motion_phase():
		return true
	manual_alignment_detent = previous_detent
	return false


func _sync_manual_motion_phase() -> bool:
	if ride == null or definition == null or definition.jog_detent_count <= 0:
		return false
	var phase_radians: float = (
		float(manual_alignment_detent)
		* TAU
		/ float(definition.jog_detent_count)
	)
	if _is_authority():
		return ride.set_authoritative_maintenance_motion_phase(phase_radians)
	return ride.apply_replicated_maintenance_motion_phase(phase_radians)


func _apply_ratchet_stroke(direction: int) -> StringName:
	if direction not in [-1, 1]:
		return &""
	if last_ratchet_direction == direction:
		ratchet_slip_count += 1
		guest_reaction_requested.emit(
			&"carousel_ratchet_slip",
			global_position,
			_seed_from_values(ratchet_slip_count, direction)
		)
		return &"carousel_ratchet_slipped"
	last_ratchet_direction = direction
	ratchet_stroke_count += 1
	if ratchet_stroke_count < definition.ratchet_strokes_required:
		return &"carousel_ratchet_stroke"
	ratchet_stroke_count = definition.ratchet_strokes_required
	if not ride.perform_explicit_repair_install_complete():
		return &""
	repair_choice = RepairChoice.TENSION
	belt_condition = definition.tensioned_belt_condition
	temporary_repair_cycle_count = 0
	temporary_repair_warning_active = false
	_temporary_fault_pending = false
	return &"carousel_belt_tensioned"


func _try_complete_reassembly() -> void:
	if (
		repair_choice == RepairChoice.NONE
		or hatch_open
		or left_latch_open
		or right_latch_open
		or service_power_isolated
		or ride.current_state != RideStateMachine.State.FAULTED
		or ride.repair_stage != RideStateMachine.RepairStage.PART_INSTALLED
	):
		return
	if ride.perform_explicit_reassembly_complete():
		test_required = true
		guest_reaction_requested.emit(
			&"carousel_repair_ready_for_test",
			global_position,
			_seed_from_values(temporary_repair_cycle_count, RepairChoice.size())
		)


func _reject_intent(
	intent: InteractionIntent,
	reason: InteractionIntentOutcome.RejectReason,
	record_outcome: bool = true
) -> bool:
	var outcome := InteractionIntentOutcome.reject(
		intent,
		reason,
		point_revision(intent.point_id)
	)
	if record_outcome:
		_ledger.record(outcome)
	_publish_rejection(intent, reason)
	_send_outcome(outcome)
	return false


func _publish_started(intent: InteractionIntent) -> void:
	var event := InteractionLifecycleEvent.from_intent(
		intent,
		InteractionLifecycleEvent.Stage.STARTED,
		intent.expected_revision
	)
	lifecycle.publish_started(event)
	_broadcast_lifecycle(event)


func _publish_progress(intent: InteractionIntent, progress: float) -> void:
	var event := InteractionLifecycleEvent.from_intent(
		intent,
		InteractionLifecycleEvent.Stage.PROGRESS,
		intent.expected_revision
	)
	event.normalized_progress = progress
	lifecycle.publish_progress(event)
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		_apply_remote_progress.rpc(
			intent.actor_peer_id,
			intent.transaction_id,
			String(intent.point_id),
			String(intent.component_id),
			String(intent.action_id),
			intent.expected_revision,
			progress
		)


func _publish_commit(
	intent: InteractionIntent,
	outcome: InteractionIntentOutcome
) -> void:
	var event := InteractionLifecycleEvent.from_intent(
		intent,
		InteractionLifecycleEvent.Stage.COMMIT,
		outcome.resulting_revision,
		outcome.semantic_event_id,
		outcome.deterministic_seed
	)
	event.normalized_progress = 1.0
	lifecycle.publish_commit(event)
	_broadcast_lifecycle(event)
	var aftermath := InteractionLifecycleEvent.from_intent(
		intent,
		InteractionLifecycleEvent.Stage.AFTERMATH,
		outcome.resulting_revision,
		outcome.semantic_event_id,
		outcome.deterministic_seed
	)
	aftermath.normalized_progress = 1.0
	lifecycle.publish_aftermath(aftermath)
	_broadcast_lifecycle(aftermath)


func _publish_rejection(
	intent: InteractionIntent,
	reason: InteractionIntentOutcome.RejectReason
) -> void:
	var event := InteractionLifecycleEvent.from_intent(
		intent,
		InteractionLifecycleEvent.Stage.REJECTION,
		point_revision(intent.point_id)
	)
	event.rejection_reason = reason
	lifecycle.publish_rejection(event)
	_broadcast_lifecycle(event)


func _publish_recovery(intent: InteractionIntent) -> void:
	var event := InteractionLifecycleEvent.from_intent(
		intent,
		InteractionLifecycleEvent.Stage.RECOVERY,
		point_revision(intent.point_id)
	)
	lifecycle.publish_recovery(event)
	_broadcast_lifecycle(event)


func _broadcast_lifecycle(event: InteractionLifecycleEvent) -> void:
	if not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return
	_apply_remote_lifecycle.rpc(
		event.stage,
		event.actor_peer_id,
		event.transaction_id,
		String(event.point_id),
		String(event.component_id),
		String(event.action_id),
		String(event.semantic_event_id),
		event.state_revision,
		event.deterministic_seed,
		event.normalized_progress,
		event.rejection_reason
	)


func _send_outcome(outcome: InteractionIntentOutcome) -> void:
	if outcome == null:
		return
	if (
		multiplayer.has_multiplayer_peer()
		and multiplayer.is_server()
		and outcome.actor_peer_id > 1
		and multiplayer.get_peers().has(outcome.actor_peer_id)
	):
		_apply_interaction_outcome.rpc_id(
			outcome.actor_peer_id,
			outcome.actor_peer_id,
			outcome.transaction_id,
			outcome.accepted,
			outcome.reject_reason,
			outcome.resulting_revision,
			String(outcome.semantic_event_id),
			outcome.deterministic_seed
		)
	else:
		interaction_outcome_received.emit(outcome.copy())


func _emit_component_state(component_id: StringName, revision: int) -> void:
	component_state_changed.emit(
		component_id,
		_component_state_id(component_id),
		revision
	)


func _emit_full_snapshot() -> void:
	semantic_snapshot_changed.emit(semantic_snapshot())


func _broadcast_snapshot() -> void:
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		_apply_semantic_snapshot.rpc(semantic_snapshot())


func _actor_is_near_point(
	intent: InteractionIntent,
	point: CarouselInteractionPoint
) -> bool:
	if intent.actor_peer_id == 1:
		return point.is_within_authoritative_range(intent.actor_position)
	var replicator := get_tree().get_first_node_in_group(
		&"remote_player_replicator"
	) as RemotePlayerReplicator
	return (
		replicator != null
		and replicator.is_peer_within(
			intent.actor_peer_id,
			point.global_position,
			point.interaction_range_m
		)
	)


func _actor_has_tool(_actor_peer_id: int, tool_id: StringName) -> bool:
	return tool_id in [TOOL_SCANNER, TOOL_WRENCH]


func _service_bay_safe() -> bool:
	return (
		not service_power_isolated
		and not left_latch_open
		and not right_latch_open
		and not hatch_open
		and not alignment_locked
	)


func _revision_for(point_id: StringName) -> InteractionRevision:
	var revision: InteractionRevision = _point_revisions.get(point_id)
	if revision == null:
		revision = InteractionRevision.new()
		_point_revisions[point_id] = revision
	return revision


func _component_for_point(point_id: StringName) -> StringName:
	var point: CarouselInteractionPoint = _points_by_id.get(point_id)
	return point.component_id if point != null else &"unknown"


func _component_state_id(component_id: StringName) -> StringName:
	match component_id:
		&"inspection_key":
			return &"on" if inspection_key_on else &"off"
		&"drive_diagnostics":
			return &"identified" if diagnostic_complete else &"unknown"
		&"service_disconnect":
			return &"isolated" if service_power_isolated else &"energized"
		&"left_latch":
			return &"open" if left_latch_open else &"closed"
		&"right_latch":
			return &"open" if right_latch_open else &"closed"
		&"service_hatch":
			return &"open" if hatch_open else &"closed"
		&"jog_wheel":
			return StringName("detent_%d" % manual_alignment_detent)
		&"alignment_pin":
			return &"locked" if alignment_locked else &"released"
		&"belt_ratchet":
			return StringName(
				"stroke_%d_of_%d"
				% [ratchet_stroke_count, definition.ratchet_strokes_required]
			)
		&"drive_belt":
			return RepairChoice.keys()[repair_choice].to_lower()
		&"entry_gate":
			return &"open" if entry_gate_open else &"closed"
		&"restraints":
			return &"locked" if restraints_locked else &"released"
		&"ride_program":
			return &"standard" if selected_program == RideProgram.STANDARD else &"family"
	return &"changed"


func _action_label(action_id: StringName) -> String:
	match action_id:
		ACTION_SCAN:
			return "Scan drive"
		ACTION_KNOCK_DIAGNOSE:
			return "Knock and listen · %d/%d" % [
				diagnostic_knock_count,
				definition.knock_diagnosis_hits_required,
			]
		ACTION_DISCONNECT:
			return "Pull service power plug"
		ACTION_JOG_FORWARD:
			return "Jog forward · detent %d/%d" % [
				manual_alignment_detent,
				definition.jog_detent_count - 1,
			]
		ACTION_JOG_REVERSE:
			return "Jog reverse · detent %d/%d" % [
				manual_alignment_detent,
				definition.jog_detent_count - 1,
			]
		ACTION_ALIGNMENT_PIN:
			return "Drop alignment pin"
		ACTION_OPEN_HATCH:
			return "Open linked hatch"
		ACTION_RATCHET_PUSH:
			return "Push ratchet · %d/%d" % [
				ratchet_stroke_count,
				definition.ratchet_strokes_required,
			]
		ACTION_RATCHET_PULL:
			return "Pull ratchet · %d/%d" % [
				ratchet_stroke_count,
				definition.ratchet_strokes_required,
			]
		ACTION_REPLACE:
			return "Install Drive Belt · slower, reliable"
		ACTION_CLOSE_HATCH:
			return "Close linked hatch"
		ACTION_RECONNECT:
			return "Reconnect service power"
		ACTION_TEST:
			return "Start empty test"
		ACTION_GATE:
			return "Close entry gate" if entry_gate_open else "Open entry gate"
		ACTION_RESTRAINTS:
			return "Release restraints" if restraints_locked else "Lock restraints"
		ACTION_DISPATCH:
			return "Dispatch current riders"
		ACTION_PROGRAM:
			return (
				"Select Standard program"
				if selected_program == RideProgram.FAMILY
				else "Select Family program"
			)
		ACTION_EMERGENCY:
			return (
				"Acknowledge emergency stop"
				if ride.current_state == RideStateMachine.State.EMERGENCY_STOP
				else "EMERGENCY STOP"
			)
	var action: InteractionActionDefinition = definition.procedure.action_definition(action_id)
	return action.display_name if action != null else "Unavailable"


func _reason_label(
	reason: InteractionIntentOutcome.RejectReason,
	action_id: StringName
) -> String:
	match reason:
		InteractionIntentOutcome.RejectReason.MISSING_ITEM:
			return "Drive Belt required from Workshop"
		InteractionIntentOutcome.RejectReason.MISSING_TOOL:
			return "required tool unavailable"
		InteractionIntentOutcome.RejectReason.POINT_BUSY:
			return "station occupied"
		InteractionIntentOutcome.RejectReason.OUT_OF_RANGE:
			return "move closer"
		InteractionIntentOutcome.RejectReason.STALE_REVISION:
			return "state changed; try again"
		InteractionIntentOutcome.RejectReason.SAFETY_INTERLOCK:
			return _interlock_hint(action_id)
		InteractionIntentOutcome.RejectReason.MISSING_PREREQUISITE:
			return _prerequisite_hint(action_id)
	return "unavailable"


func _interlock_hint(action_id: StringName) -> String:
	match action_id:
		ACTION_OPEN_HATCH:
			return "isolate power, align the tag, then catch it with the pin"
		ACTION_CLOSE_HATCH:
			return "finish the belt repair first"
		ACTION_RECONNECT:
			return "close the hatch first"
		ACTION_TEST:
			return "close hatch/latches and restore power"
		ACTION_RESTRAINTS:
			return "close entry gate first"
		ACTION_DISPATCH:
			return "gate closed, restraints locked, rider and power required"
	return "safety interlock blocked"


func _prerequisite_hint(action_id: StringName) -> String:
	match action_id:
		ACTION_DISCONNECT:
			return "scan the drive first"
		ACTION_JOG_FORWARD, ACTION_JOG_REVERSE, ACTION_ALIGNMENT_PIN:
			return "diagnose and disconnect service power first"
		ACTION_RATCHET_PUSH, ACTION_RATCHET_PULL, ACTION_REPLACE:
			return "lock alignment and open the hatch"
	return "not available in current ride state"


func _on_ride_state_changed(
	previous: RideStateMachine.State,
	current: RideStateMachine.State
) -> void:
	if previous == RideStateMachine.State.TESTING and current == RideStateMachine.State.READY:
		test_required = false
		guest_reaction_requested.emit(
			&"carousel_test_success",
			global_position,
			_seed_from_values(temporary_repair_cycle_count, current)
		)
	if previous == RideStateMachine.State.RUNNING and current == RideStateMachine.State.UNLOADING:
		entry_gate_open = false
		restraints_locked = false
		if repair_choice == RepairChoice.TENSION:
			temporary_repair_cycle_count += 1
			if (
				not temporary_repair_warning_active
				and temporary_repair_cycle_count
				>= definition.temporary_repair_warning_cycle
			):
				temporary_repair_warning_active = true
				guest_reaction_requested.emit(
					&"carousel_temporary_belt_warning",
					global_position,
					_seed_from_values(temporary_repair_cycle_count, 71)
				)
			_temporary_fault_pending = (
				temporary_repair_cycle_count
				>= definition.temporary_repair_fault_cycle
			)
	if current == RideStateMachine.State.READY and _temporary_fault_pending:
		_trigger_temporary_fault.call_deferred()
	if current == RideStateMachine.State.FAULTED and previous != RideStateMachine.State.INSPECTION:
		_prepare_new_fault()
	_emit_full_snapshot()
	_broadcast_snapshot()


func _prepare_new_fault() -> void:
	inspection_key_on = false
	diagnostic_complete = false
	diagnostic_knock_count = 0
	service_power_isolated = false
	left_latch_open = false
	right_latch_open = false
	hatch_open = false
	manual_alignment_detent = definition.initial_fault_detent
	last_jog_direction = 0
	alignment_locked = false
	alignment_pin_miss_count = 0
	ratchet_stroke_count = 0
	last_ratchet_direction = 0
	ratchet_slip_count = 0
	repair_choice = RepairChoice.NONE
	belt_condition = definition.faulted_belt_condition
	test_required = true
	entry_gate_open = false
	restraints_locked = false
	temporary_repair_warning_active = false
	_temporary_fault_pending = false
	_sync_manual_motion_phase()


func _trigger_temporary_fault() -> void:
	if not _temporary_fault_pending or ride.current_state != RideStateMachine.State.READY:
		return
	_temporary_fault_pending = false
	if ride.trigger_authoritative_fault():
		guest_reaction_requested.emit(
			&"carousel_temporary_belt_fault",
			global_position,
			_seed_from_values(temporary_repair_cycle_count, 97)
		)
		_emit_full_snapshot()
		_broadcast_snapshot()


func _on_peer_connected(peer_id: int) -> void:
	if not multiplayer.is_server() or peer_id <= 1:
		return
	_apply_semantic_snapshot.rpc_id(peer_id, semantic_snapshot())


func _on_peer_disconnected(peer_id: int) -> void:
	_claims.release_peer(peer_id)
	_ledger.clear_peer(peer_id)
	lifecycle.forget_peer(peer_id)
	if _active_action != null and _active_action.intent.actor_peer_id == peer_id:
		var intent: InteractionIntent = _active_action.intent
		_active_action = null
		_reject_intent(
			intent,
			InteractionIntentOutcome.RejectReason.CANCELLED
		)


func _validate_snapshot(value: Dictionary) -> Error:
	for integer_key: String in [
		"schema_version",
		"repair_choice",
		"selected_program",
		"temporary_repair_cycle_count",
	]:
		if typeof(value.get(integer_key)) != TYPE_INT:
			return ERR_INVALID_DATA
	if typeof(value.get("belt_condition")) not in [TYPE_FLOAT, TYPE_INT]:
		return ERR_INVALID_DATA
	var choice_value: int = int(value["repair_choice"])
	var program_value: int = int(value["selected_program"])
	var condition_value: float = float(value["belt_condition"])
	var cycle_value: int = int(value["temporary_repair_cycle_count"])
	var revisions_value: Variant = value.get("point_revisions", {})
	var knock_count: int = int(value.get("diagnostic_knock_count", 0))
	var restored_hatch_open: bool = bool(value["hatch_open"])
	var detent_value: int = int(value.get(
		"manual_alignment_detent",
		definition.service_alignment_detent
		if restored_hatch_open
		else definition.initial_fault_detent
	))
	var jog_direction: int = int(value.get("last_jog_direction", 0))
	var alignment_is_locked: bool = bool(value.get(
		"alignment_locked",
		restored_hatch_open
	))
	var pin_miss_count: int = int(value.get("alignment_pin_miss_count", 0))
	var stroke_count: int = int(value.get(
		"ratchet_stroke_count",
		definition.ratchet_strokes_required
		if choice_value == RepairChoice.TENSION
		else 0
	))
	var ratchet_direction: int = int(value.get("last_ratchet_direction", 0))
	var slip_count: int = int(value.get("ratchet_slip_count", 0))
	if (
		int(value["schema_version"]) != 1
		or choice_value < 0
		or choice_value >= RepairChoice.size()
		or program_value < 0
		or program_value >= RideProgram.size()
		or not is_finite(condition_value)
		or condition_value < 0.0
		or condition_value > 1.0
		or cycle_value < 0
		or knock_count < 0
		or knock_count > definition.knock_diagnosis_hits_required
		or detent_value < 0
		or detent_value >= definition.jog_detent_count
		or jog_direction not in [-1, 0, 1]
		or pin_miss_count < 0
		or stroke_count < 0
		or stroke_count > definition.ratchet_strokes_required
		or ratchet_direction not in [-1, 0, 1]
		or slip_count < 0
		or typeof(revisions_value) != TYPE_DICTIONARY
	):
		return ERR_INVALID_DATA
	for key: String in [
		"inspection_key_on",
		"diagnostic_complete",
		"service_power_isolated",
		"left_latch_open",
		"right_latch_open",
		"hatch_open",
		"test_required",
		"entry_gate_open",
		"restraints_locked",
		"temporary_fault_pending",
	]:
		if typeof(value.get(key)) != TYPE_BOOL:
			return ERR_INVALID_DATA
	for optional_integer_key: String in [
		"diagnostic_knock_count",
		"manual_alignment_detent",
		"last_jog_direction",
		"alignment_pin_miss_count",
		"ratchet_stroke_count",
		"last_ratchet_direction",
		"ratchet_slip_count",
	]:
		if (
			value.has(optional_integer_key)
			and typeof(value[optional_integer_key]) != TYPE_INT
		):
			return ERR_INVALID_DATA
	for optional_boolean_key: String in [
		"alignment_locked",
		"temporary_repair_warning_active",
	]:
		if (
			value.has(optional_boolean_key)
			and typeof(value[optional_boolean_key]) != TYPE_BOOL
		):
			return ERR_INVALID_DATA
	var revisions: Dictionary = revisions_value as Dictionary
	for point_key: Variant in revisions:
		if typeof(point_key) not in [TYPE_STRING, TYPE_STRING_NAME]:
			return ERR_INVALID_DATA
		if typeof(revisions[point_key]) != TYPE_INT or int(revisions[point_key]) < 0:
			return ERR_INVALID_DATA
	var isolated: bool = bool(value["service_power_isolated"])
	var left_open: bool = bool(value["left_latch_open"])
	var right_open: bool = bool(value["right_latch_open"])
	var restored_gate_open: bool = bool(value["entry_gate_open"])
	var restored_restraints_locked: bool = bool(value["restraints_locked"])
	if (left_open or right_open or restored_hatch_open) and not isolated:
		return ERR_INVALID_DATA
	if restored_hatch_open and (not left_open or not right_open):
		return ERR_INVALID_DATA
	if restored_hatch_open and not alignment_is_locked:
		return ERR_INVALID_DATA
	if (
		alignment_is_locked
		and (
			not isolated
			or detent_value != definition.service_alignment_detent
		)
	):
		return ERR_INVALID_DATA
	if restored_gate_open and restored_restraints_locked:
		return ERR_INVALID_DATA
	match choice_value as RepairChoice:
		RepairChoice.NONE:
			if (
				not is_equal_approx(
					condition_value,
					definition.faulted_belt_condition
				)
				and not is_equal_approx(
					condition_value,
					definition.replacement_belt_condition
				)
			):
				return ERR_INVALID_DATA
		RepairChoice.TENSION:
			if not is_equal_approx(condition_value, definition.tensioned_belt_condition):
				return ERR_INVALID_DATA
			if stroke_count != definition.ratchet_strokes_required:
				return ERR_INVALID_DATA
		RepairChoice.REPLACE:
			if not is_equal_approx(condition_value, definition.replacement_belt_condition):
				return ERR_INVALID_DATA
	return OK


func _apply_snapshot(value: Dictionary) -> void:
	inspection_key_on = bool(value["inspection_key_on"])
	diagnostic_complete = bool(value["diagnostic_complete"])
	diagnostic_knock_count = int(value.get("diagnostic_knock_count", 0))
	service_power_isolated = bool(value["service_power_isolated"])
	left_latch_open = bool(value["left_latch_open"])
	right_latch_open = bool(value["right_latch_open"])
	hatch_open = bool(value["hatch_open"])
	manual_alignment_detent = int(value.get(
		"manual_alignment_detent",
		definition.service_alignment_detent
		if hatch_open
		else definition.initial_fault_detent
	))
	last_jog_direction = int(value.get("last_jog_direction", 0))
	alignment_locked = bool(value.get("alignment_locked", hatch_open))
	alignment_pin_miss_count = int(value.get("alignment_pin_miss_count", 0))
	repair_choice = int(value["repair_choice"]) as RepairChoice
	ratchet_stroke_count = int(value.get(
		"ratchet_stroke_count",
		definition.ratchet_strokes_required
		if repair_choice == RepairChoice.TENSION
		else 0
	))
	last_ratchet_direction = int(value.get("last_ratchet_direction", 0))
	ratchet_slip_count = int(value.get("ratchet_slip_count", 0))
	belt_condition = float(value["belt_condition"])
	test_required = bool(value["test_required"])
	entry_gate_open = bool(value["entry_gate_open"])
	restraints_locked = bool(value["restraints_locked"])
	selected_program = int(value["selected_program"]) as RideProgram
	_apply_selected_program()
	temporary_repair_cycle_count = int(value["temporary_repair_cycle_count"])
	temporary_repair_warning_active = bool(value.get(
		"temporary_repair_warning_active",
		temporary_repair_cycle_count >= definition.temporary_repair_warning_cycle
	))
	_temporary_fault_pending = bool(value["temporary_fault_pending"])
	var revisions: Dictionary = value["point_revisions"]
	_point_revisions.clear()
	for point_id: StringName in _points_by_id:
		_revision_for(point_id)
	for point_key: Variant in revisions:
		var point_id := StringName(point_key)
		if _points_by_id.has(point_id):
			_revision_for(point_id).restore(int(revisions[point_key]))
	_sync_manual_motion_phase()


func _seed_for(intent: InteractionIntent, resulting_revision: int) -> int:
	return _seed_from_values(
		intent.actor_peer_id * 101 + intent.transaction_id,
		resulting_revision * 31 + int(hash(String(intent.action_id)))
	)


func _apply_selected_program() -> void:
	if ride == null or definition == null:
		return
	ride.set_operation_motion_multiplier(
		definition.standard_program_motion_multiplier
		if selected_program == RideProgram.STANDARD
		else definition.family_program_motion_multiplier
	)


func _seed_from_values(first: int, second: int) -> int:
	return posmod(
		int(hash("%s:%d:%d" % [String(ride.definition.object_id), first, second])),
		2147483647
	)


func _claim_tick() -> int:
	return int(Time.get_ticks_msec() / 50)


func _is_authority() -> bool:
	return not multiplayer.has_multiplayer_peer() or multiplayer.is_server()


func _is_connected_client() -> bool:
	return (
		multiplayer.has_multiplayer_peer()
		and not multiplayer.is_server()
		and multiplayer.multiplayer_peer.get_connection_status()
		== MultiplayerPeer.CONNECTION_CONNECTED
	)


@rpc("any_peer", "call_remote", "reliable", RPC_CHANNEL)
func _request_action(
	point_id_value: String,
	component_id_value: String,
	action_id_value: String,
	expected_revision: int,
	transaction_id: int
) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	var action_id := StringName(action_id_value)
	var intent := InteractionIntent.create(
		sender_id,
		transaction_id,
		expected_revision,
		StringName(point_id_value),
		StringName(component_id_value),
		action_id,
		Vector3.ZERO,
		equipped_tool_for(action_id),
		carried_item_for(action_id)
	)
	_handle_intent(intent)


@rpc("any_peer", "call_remote", "reliable", RPC_CHANNEL)
func _request_action_cancel(
	point_id_value: String,
	transaction_id: int
) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	_cancel_active_action(
		sender_id,
		transaction_id,
		StringName(point_id_value)
	)


@rpc("authority", "call_remote", "reliable", RPC_CHANNEL)
func _apply_remote_lifecycle(
	stage_value: int,
	actor_peer_id: int,
	transaction_id: int,
	point_id_value: String,
	component_id_value: String,
	action_id_value: String,
	semantic_event_id_value: String,
	state_revision: int,
	deterministic_seed: int,
	normalized_progress: float,
	rejection_reason_value: int
) -> void:
	if stage_value < 0 or stage_value >= InteractionLifecycleEvent.Stage.size():
		return
	var intent := InteractionIntent.create(
		actor_peer_id,
		transaction_id,
		state_revision,
		StringName(point_id_value),
		StringName(component_id_value),
		StringName(action_id_value),
		Vector3.ZERO
	)
	var event := InteractionLifecycleEvent.from_intent(
		intent,
		stage_value as InteractionLifecycleEvent.Stage,
		state_revision,
		StringName(semantic_event_id_value),
		deterministic_seed
	)
	event.normalized_progress = clampf(normalized_progress, 0.0, 1.0)
	event.rejection_reason = (
		rejection_reason_value as InteractionIntentOutcome.RejectReason
	)
	match event.stage:
		InteractionLifecycleEvent.Stage.STARTED:
			lifecycle.publish_started(event)
		InteractionLifecycleEvent.Stage.COMMIT:
			lifecycle.publish_commit(event)
		InteractionLifecycleEvent.Stage.REJECTION:
			lifecycle.publish_rejection(event)
		InteractionLifecycleEvent.Stage.RECOVERY:
			lifecycle.publish_recovery(event)
		InteractionLifecycleEvent.Stage.AFTERMATH:
			lifecycle.publish_aftermath(event)


@rpc("authority", "call_remote", "unreliable_ordered", RPC_CHANNEL)
func _apply_remote_progress(
	actor_peer_id: int,
	transaction_id: int,
	point_id_value: String,
	component_id_value: String,
	action_id_value: String,
	state_revision: int,
	progress: float
) -> void:
	var intent := InteractionIntent.create(
		actor_peer_id,
		transaction_id,
		state_revision,
		StringName(point_id_value),
		StringName(component_id_value),
		StringName(action_id_value),
		Vector3.ZERO
	)
	var event := InteractionLifecycleEvent.from_intent(
		intent,
		InteractionLifecycleEvent.Stage.PROGRESS,
		state_revision
	)
	event.normalized_progress = clampf(progress, 0.0, 1.0)
	lifecycle.publish_progress(event)


@rpc("authority", "call_remote", "reliable", RPC_CHANNEL)
func _apply_interaction_outcome(
	actor_peer_id: int,
	transaction_id: int,
	accepted: bool,
	rejection_reason_value: int,
	resulting_revision: int,
	semantic_event_id_value: String,
	deterministic_seed: int
) -> void:
	var intent := InteractionIntent.create(
		actor_peer_id,
		transaction_id,
		maxi(resulting_revision, 0),
		&"outcome",
		&"outcome",
		&"outcome",
		Vector3.ZERO
	)
	var outcome: InteractionIntentOutcome
	if accepted:
		outcome = InteractionIntentOutcome.accept(
			intent,
			resulting_revision,
			StringName(semantic_event_id_value),
			deterministic_seed
		)
	else:
		outcome = InteractionIntentOutcome.reject(
			intent,
			rejection_reason_value as InteractionIntentOutcome.RejectReason,
			resulting_revision
		)
	interaction_outcome_received.emit(outcome)


@rpc("authority", "call_remote", "reliable", RPC_CHANNEL)
func _apply_semantic_snapshot(snapshot: Dictionary) -> void:
	if _validate_snapshot(snapshot) != OK:
		return
	_apply_snapshot(snapshot)
	_emit_full_snapshot()
