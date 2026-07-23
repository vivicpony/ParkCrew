extends SceneTree


const CAROUSEL_SCENE_PATH: String = "res://gameplay/rides/carousel/carousel.tscn"
const WORKSHOP_SCENE_PATH: String = "res://gameplay/buildings/workshop.tscn"
const POSITION_EPSILON_M: float = 0.02
const COMPACT_MACHINE_BAY_RADIUS_M: float = 3.25
const SEAT_VISUAL_MATCH_DISTANCE_M: float = 0.85

const ACTION_SCAN: StringName = &"scan_drive"
const ACTION_KNOCK: StringName = &"knock_diagnose_drive"
const ACTION_DISCONNECT: StringName = &"disconnect_service_power"
const ACTION_RECONNECT: StringName = &"reconnect_service_power"
const ACTION_HATCH_OPEN: StringName = &"open_service_hatch"
const ACTION_HATCH_CLOSE: StringName = &"close_service_hatch"
const ACTION_JOG_FORWARD: StringName = &"jog_carousel_forward"
const ACTION_JOG_REVERSE: StringName = &"jog_carousel_reverse"
const ACTION_TRY_PIN: StringName = &"try_alignment_pin"
const ACTION_RATCHET_PUSH: StringName = &"ratchet_tension_push"
const ACTION_RATCHET_PULL: StringName = &"ratchet_tension_pull"
const ACTION_REPLACE: StringName = &"replace_drive_belt"
const ACTION_TEST: StringName = &"empty_test"
const ACTION_GATE: StringName = &"toggle_entry_gate"
const ACTION_RESTRAINTS: StringName = &"toggle_restraints"
const ACTION_PROGRAM: StringName = &"select_program"
const ACTION_DISPATCH: StringName = &"dispatch_carousel"
const ACTION_EMERGENCY: StringName = &"emergency_stop_or_reset"

const POINT_DIAGNOSTICS: StringName = &"carousel_diagnostics"
const POINT_DISCONNECT: StringName = &"carousel_disconnect"
const POINT_HATCH: StringName = &"carousel_hatch"
const POINT_JOG_WHEEL: StringName = &"carousel_jog_wheel"
const POINT_ALIGNMENT_PIN: StringName = &"carousel_alignment_pin"
const POINT_BELT_RATCHET: StringName = &"carousel_tensioner"
const POINT_BELT_FEED: StringName = &"carousel_belt_socket"
const POINT_TEST: StringName = &"carousel_test"
const POINT_GATE: StringName = &"carousel_entry_gate"
const POINT_RESTRAINTS: StringName = &"carousel_restraints"
const POINT_PROGRAM: StringName = &"carousel_program"
const POINT_DISPATCH: StringName = &"carousel_dispatch"
const POINT_EMERGENCY: StringName = &"carousel_emergency_stop"

const PROP_DETENT: StringName = &"manual_alignment_detent"
const PROP_ALIGNMENT_LOCKED: StringName = &"alignment_locked"
const PROP_TENSION_STROKES: StringName = &"ratchet_stroke_count"
const PROP_LAST_RATCHET_DIRECTION: StringName = &"last_ratchet_direction"
const PROP_LAST_JOG_DIRECTION: StringName = &"last_jog_direction"
const PROP_ALIGNMENT_MISSES: StringName = &"alignment_pin_miss_count"
const PROP_RATCHET_SLIPS: StringName = &"ratchet_slip_count"
const PROP_DIAGNOSTIC_KNOCKS: StringName = &"diagnostic_knock_count"
const PROP_TEMPORARY_WARNING: StringName = &"temporary_repair_warning_active"

const DEF_DETENT_COUNT: StringName = &"jog_detent_count"
const DEF_INITIAL_DETENT: StringName = &"initial_fault_detent"
const DEF_TARGET_DETENT: StringName = &"service_alignment_detent"
const DEF_REQUIRED_STROKES: StringName = &"ratchet_strokes_required"
const DEF_PIN_MISS_DETENTS: StringName = &"pin_miss_extra_detents"

var _failure_count: int = 0
var _workshop: WorkshopInventory


func _initialize() -> void:
	call_deferred(&"_run")


func _run() -> void:
	await _spawn_workshop()
	await _test_input_and_scene_action_grammar()
	await _test_typed_maintenance_definition()
	await _test_direct_diagnosis_and_single_hatch()
	await _test_bidirectional_jog_and_pin_recovery()
	await _test_ratchet_rhythm_and_temporary_commit()
	await _test_replacement_consumes_once_and_can_cancel()
	await _test_extension_persistence_and_legacy_defaults()
	await _test_operation_remains_separate()
	await _test_authored_queue_seats_and_loading_cancel()
	if is_instance_valid(_workshop):
		_workshop.queue_free()
		await process_frame
	if _failure_count == 0:
		print("Carousel Incident 3.0 contract tests: PASS")
	else:
		push_error("Carousel Incident 3.0 contract tests failed: %d" % _failure_count)
	quit(_failure_count)


func _spawn_workshop() -> void:
	var packed := load(WORKSHOP_SCENE_PATH) as PackedScene
	if not _check(packed != null, "Workshop fixture scene loads"):
		return
	_workshop = packed.instantiate() as WorkshopInventory
	if not _check(_workshop != null, "Workshop fixture has typed inventory root"):
		return
	root.add_child(_workshop)
	await process_frame


func _test_input_and_scene_action_grammar() -> void:
	InputBootstrap.install_defaults()
	_check(
		_has_physical_key(InputBootstrap.ACTION_INTERACT, KEY_E),
		"primary world interaction uses mapped physical E"
	)
	_check(
		_has_physical_key(InputBootstrap.ACTION_ALTERNATE_INTERACT, KEY_F),
		"alternate world interaction uses mapped physical F"
	)
	_check(
		_has_mouse_button(InputBootstrap.ACTION_TOOL_PRIMARY, MOUSE_BUTTON_LEFT),
		"primary embodied tool action uses mapped LMB"
	)
	_check(
		_has_mouse_button(InputBootstrap.ACTION_TOOL_SECONDARY, MOUSE_BUTTON_RIGHT),
		"secondary embodied tool action uses mapped RMB"
	)

	var ride: RideStateMachine = await _spawn_carousel()
	if ride == null:
		return
	var controller: CarouselMaintenanceController = _controller_for(ride)
	if not _check(controller != null, "Carousel owns its maintenance controller"):
		await _dispose(ride)
		return
	_check(
		ride.state_extension_path != NodePath()
		and ride.get_node_or_null(ride.state_extension_path) == controller,
		"Carousel state, save, and authority stay owned by its feature extension"
	)
	_check(
		not ride.automatic_operation_enabled,
		"Carousel still requires explicit gate, restraint, and dispatch operation"
	)

	for forbidden_node_name: StringName in [
		&"OperatorCabinetBody",
		&"ServiceHousingBody",
		&"InspectionKey",
	]:
		_check(
			ride.find_child(String(forbidden_node_name), true, false) == null,
			"rejected control-wall node '%s' is absent" % forbidden_node_name
		)

	var legacy_panels: Array[RideControlPanel] = []
	var points: Dictionary[StringName, CarouselInteractionPoint] = {}
	for descendant: Node in _descendants(ride):
		if descendant is RideControlPanel:
			legacy_panels.append(descendant as RideControlPanel)
		var point := descendant as CarouselInteractionPoint
		if point == null:
			continue
		_check(
			not points.has(point.point_id),
			"physical point_id '%s' is unique" % point.point_id
		)
		points[point.point_id] = point
		_check(
			point.configuration_errors().is_empty(),
			"point '%s' has valid collision/action configuration: %s"
			% [point.point_id, "; ".join(point.configuration_errors())]
		)
		_check(
			(point.collision_layer & 2) != 0,
			"point '%s' is reachable by the player interaction ray" % point.point_id
		)
		var collision := _first_collision_shape(point)
		_check(
			collision != null and collision.shape != null,
			"point '%s' owns ray-target collision geometry" % point.point_id
		)
		for semantic_action: StringName in point.supported_action_ids:
			var normalized: String = String(semantic_action).to_lower()
			_check(
				not normalized.contains("context")
				and not normalized.contains("suggest")
				and not normalized.contains("next_action"),
				"point '%s' exposes a chosen verb, not suggested-next logic"
				% point.point_id
			)
			var action_definition: InteractionActionDefinition = (
				controller.definition.procedure.action_definition(semantic_action)
			)
			_check(
				action_definition != null
				and action_definition.target_component_id == point.component_id,
				"point '%s' and '%s' address the same physical component"
				% [point.point_id, semantic_action]
			)
	_check(
		legacy_panels.is_empty(),
		"Carousel exposes no universal RideControlPanel"
	)

	var required_points: Array[StringName] = [
		POINT_DIAGNOSTICS,
		POINT_DISCONNECT,
		POINT_HATCH,
		POINT_JOG_WHEEL,
		POINT_ALIGNMENT_PIN,
		POINT_BELT_RATCHET,
		POINT_BELT_FEED,
		POINT_TEST,
		POINT_GATE,
		POINT_RESTRAINTS,
		POINT_PROGRAM,
		POINT_DISPATCH,
		POINT_EMERGENCY,
	]
	for point_id: StringName in required_points:
		_check(points.has(point_id), "required physical point '%s' exists" % point_id)

	_assert_point_bindings(
		points.get(POINT_DIAGNOSTICS),
		{
			InputBootstrap.ACTION_TOOL_PRIMARY: ACTION_SCAN,
			InputBootstrap.ACTION_TOOL_SECONDARY: ACTION_KNOCK,
		},
		"diagnostic housing"
	)
	_assert_point_bindings(
		points.get(POINT_JOG_WHEEL),
		{
			InputBootstrap.ACTION_TOOL_PRIMARY: ACTION_JOG_FORWARD,
			InputBootstrap.ACTION_TOOL_SECONDARY: ACTION_JOG_REVERSE,
		},
		"shared jog wheel"
	)
	_assert_point_bindings(
		points.get(POINT_BELT_RATCHET),
		{
			InputBootstrap.ACTION_TOOL_PRIMARY: ACTION_RATCHET_PUSH,
			InputBootstrap.ACTION_TOOL_SECONDARY: ACTION_RATCHET_PULL,
		},
		"shared belt ratchet"
	)
	_assert_point_bindings(
		points.get(POINT_ALIGNMENT_PIN),
		{InputBootstrap.ACTION_ALTERNATE_INTERACT: ACTION_TRY_PIN},
		"alignment pin"
	)
	_assert_point_bindings(
		points.get(POINT_BELT_FEED),
		{InputBootstrap.ACTION_ALTERNATE_INTERACT: ACTION_REPLACE},
		"replacement belt feed"
	)
	_assert_contextual_point_binding(
		points.get(POINT_DISCONNECT),
		InputBootstrap.ACTION_INTERACT,
		[ACTION_DISCONNECT, ACTION_RECONNECT],
		"service power plug"
	)
	_assert_contextual_point_binding(
		points.get(POINT_HATCH),
		InputBootstrap.ACTION_INTERACT,
		[ACTION_HATCH_OPEN, ACTION_HATCH_CLOSE],
		"service hatch crossbar"
	)

	var compact_ids: Array[StringName] = [
		POINT_DIAGNOSTICS,
		POINT_DISCONNECT,
		POINT_HATCH,
		POINT_JOG_WHEEL,
		POINT_ALIGNMENT_PIN,
		POINT_BELT_RATCHET,
		POINT_BELT_FEED,
		POINT_TEST,
	]
	var jog_point: CarouselInteractionPoint = points.get(POINT_JOG_WHEEL)
	if jog_point != null:
		for compact_id: StringName in compact_ids:
			var compact_point: CarouselInteractionPoint = points.get(compact_id)
			if compact_point == null:
				continue
			_check(
				compact_point.global_position.distance_to(jog_point.global_position)
				<= COMPACT_MACHINE_BAY_RADIUS_M,
				"machine-bay point '%s' stays in the shared work area" % compact_id
			)

	for obsolete_point_id: StringName in [
		&"carousel_key",
		&"carousel_scanner",
		&"carousel_latch_left",
		&"carousel_latch_right",
	]:
		_check(
			not points.has(obsolete_point_id),
			"obsolete checklist point '%s' is not player-facing" % obsolete_point_id
		)

	var repair_actions: Dictionary[StringName, bool] = {}
	for repair_action: StringName in [
		ACTION_SCAN,
		ACTION_KNOCK,
		ACTION_DISCONNECT,
		ACTION_RECONNECT,
		ACTION_HATCH_OPEN,
		ACTION_HATCH_CLOSE,
		ACTION_JOG_FORWARD,
		ACTION_JOG_REVERSE,
		ACTION_TRY_PIN,
		ACTION_RATCHET_PUSH,
		ACTION_RATCHET_PULL,
		ACTION_REPLACE,
		ACTION_TEST,
	]:
		repair_actions[repair_action] = true
	var operation_actions: Dictionary[StringName, bool] = {}
	for operation_action: StringName in [
		ACTION_GATE,
		ACTION_RESTRAINTS,
		ACTION_PROGRAM,
		ACTION_DISPATCH,
		ACTION_EMERGENCY,
	]:
		operation_actions[operation_action] = true
	for point: CarouselInteractionPoint in points.values():
		var has_repair: bool = false
		var has_operation: bool = false
		for action_id: StringName in point.supported_action_ids:
			has_repair = has_repair or repair_actions.has(action_id)
			has_operation = has_operation or operation_actions.has(action_id)
		_check(
			not (has_repair and has_operation),
			"point '%s' does not mix repair work with passenger operation"
			% point.point_id
		)

	var queue_sockets := ride.get_node_or_null(ride.queue_sockets_path) as Node3D
	var seat_sockets := ride.get_node_or_null(ride.seat_sockets_path) as Node3D
	_check(
		queue_sockets != null
		and queue_sockets.get_child_count() == ride.definition.queue_capacity
		and queue_sockets.get_child_count() == 48,
		"Carousel retains 48 authored queue sockets"
	)
	_check(
		seat_sockets != null
		and seat_sockets.get_child_count() == ride.definition.capacity
		and seat_sockets.get_child_count() == 24,
		"Carousel retains 24 authored seat anchors"
	)
	if seat_sockets != null:
		_check_visible_seats(ride, seat_sockets)
	await _dispose(ride)


func _test_typed_maintenance_definition() -> void:
	var ride: RideStateMachine = await _spawn_carousel()
	if ride == null:
		return
	var controller: CarouselMaintenanceController = _controller_for(ride)
	if controller == null:
		_check(false, "typed definition test requires Carousel controller")
		await _dispose(ride)
		return
	var definition: CarouselMaintenanceDefinition = controller.definition
	if not _check(definition != null, "Carousel incident uses typed Resource data"):
		await _dispose(ride)
		return
	_check(
		definition.validation_errors().is_empty(),
		"Carousel maintenance definition validates: %s"
		% "; ".join(definition.validation_errors())
	)
	for property_name: StringName in [
		DEF_DETENT_COUNT,
		DEF_INITIAL_DETENT,
		DEF_TARGET_DETENT,
		DEF_REQUIRED_STROKES,
		DEF_PIN_MISS_DETENTS,
	]:
		_check(
			_has_property(definition, property_name),
			"embodied action balance is typed as '%s'" % property_name
		)
	var detent_count: int = _int_property(definition, DEF_DETENT_COUNT)
	var initial_detent: int = _int_property(definition, DEF_INITIAL_DETENT)
	var target_detent: int = _int_property(definition, DEF_TARGET_DETENT)
	var required_strokes: int = _int_property(definition, DEF_REQUIRED_STROKES)
	_check(detent_count >= 4, "jog wheel has a meaningful detent ring")
	_check(
		initial_detent >= 0
		and initial_detent < detent_count
		and target_detent >= 0
		and target_detent < detent_count,
		"initial and target alignment detents fit the typed ring"
	)
	_check(required_strokes >= 4, "temporary repair requires a readable rhythm")
	_check(
		_int_property(definition, DEF_PIN_MISS_DETENTS) == 1,
		"safe pin miss is bounded to exactly one detent"
	)

	var procedure: InteractionProcedureDefinition = definition.procedure
	if not _check(procedure != null, "typed Carousel action procedure exists"):
		await _dispose(ride)
		return
	for action_id: StringName in _all_required_actions():
		var action: InteractionActionDefinition = procedure.action_definition(action_id)
		if not _check(action != null, "procedure defines '%s'" % action_id):
			continue
		_check(
			action.validation_errors().is_empty(),
			"action '%s' has valid feedback/lifecycle data: %s"
			% [action_id, "; ".join(action.validation_errors())]
		)
	for obsolete_action: StringName in [
		&"turn_inspection_key",
		&"toggle_left_latch",
		&"toggle_right_latch",
		&"tension_existing_belt",
	]:
		_check(
			procedure.action_definition(obsolete_action) == null,
			"procedure removes rejected checklist action '%s'" % obsolete_action
		)

	var scan: InteractionActionDefinition = procedure.action_definition(ACTION_SCAN)
	var knock: InteractionActionDefinition = procedure.action_definition(ACTION_KNOCK)
	var push: InteractionActionDefinition = procedure.action_definition(ACTION_RATCHET_PUSH)
	var pull: InteractionActionDefinition = procedure.action_definition(ACTION_RATCHET_PULL)
	var replacement: InteractionActionDefinition = procedure.action_definition(ACTION_REPLACE)
	if scan != null:
		_check(scan.duration_s > 0.0, "scanner has active readable duration")
		_check(
			not scan.required_tool_id.is_empty(),
			"scanner path requires its visible diagnostic tool"
		)
	if knock != null:
		_check(
			knock.required_tool_id.is_empty(),
			"noisy knock diagnosis is a distinct tool-free approach"
		)
	if push != null and pull != null and replacement != null:
		_check(
			push.required_item_id.is_empty()
			and pull.required_item_id.is_empty()
			and not push.consume_item_on_commit
			and not pull.consume_item_on_commit,
			"rhythm route consumes no hidden replacement item"
		)
		_check(
			replacement.required_item_id == WorkshopInventory.DRIVE_BELT
			and replacement.consume_item_on_commit,
			"reliable route consumes one declared Drive Belt at commit"
		)
		_check(
			replacement.duration_s > 0.0,
			"reliable belt installation remains interruptible work"
		)
	else:
		_check(false, "both ratchet strokes and replacement action exist")
	_check(
		definition.faulted_belt_condition < definition.tensioned_belt_condition
		and definition.tensioned_belt_condition < definition.replacement_belt_condition,
		"typed consequences distinguish fault, temporary repair, and new belt"
	)
	await _dispose(ride)


func _test_direct_diagnosis_and_single_hatch() -> void:
	var ride: RideStateMachine = await _spawn_carousel()
	if ride == null:
		return
	var controller: CarouselMaintenanceController = _controller_for(ride)
	if controller == null:
		_check(false, "diagnosis test requires Carousel controller")
		await _dispose(ride)
		return
	_check(
		ride.current_state == RideStateMachine.State.CLOSED
		and ride.has_fault
		and ride.repair_stage == RideStateMachine.RepairStage.UNIDENTIFIED,
		"faulted Carousel begins closed without a mandatory operator-panel step"
	)
	_check(
		_commit_action(controller, ACTION_SCAN, 100),
		"scanner starts directly at the faulted machine from CLOSED"
	)
	_check(
		controller.diagnostic_complete
		and ride.current_state == RideStateMachine.State.FAULTED
		and ride.repair_stage == RideStateMachine.RepairStage.IDENTIFIED,
		"direct scan completes authoritative diagnosis"
	)

	var unsafe_hatch_intent: InteractionIntent = _intent_for(
		controller,
		ACTION_HATCH_OPEN,
		101
	)
	var unsafe_hatch_revision: int = controller.point_revision(POINT_HATCH)
	_check(
		unsafe_hatch_intent != null
		and not controller.submit_local_intent(unsafe_hatch_intent),
		"hatch safety still rejects energized access"
	)
	_check(
		not controller.hatch_open
		and not controller.left_latch_open
		and not controller.right_latch_open
		and controller.point_revision(POINT_HATCH) == unsafe_hatch_revision,
		"unsafe hatch attempt mutates neither latches nor revision"
	)
	_check(
		_commit_action(controller, ACTION_DISCONNECT, 102),
		"service disconnect isolates the diagnosed machine"
	)
	_check(
		_align_and_lock(controller, 110),
		"jog and pin secure the shared machine before access"
	)
	_check(
		_commit_action(controller, ACTION_HATCH_OPEN, 119),
		"one physical hatch crossbar opens the service bay"
	)
	_check(
		controller.hatch_open
		and controller.left_latch_open
		and controller.right_latch_open,
		"single hatch action visibly and semantically moves both safety latches"
	)
	await _dispose(ride)

	var knock_ride: RideStateMachine = await _spawn_carousel()
	if knock_ride == null:
		return
	var knock_controller: CarouselMaintenanceController = _controller_for(knock_ride)
	if knock_controller == null:
		_check(false, "knock diagnosis test requires Carousel controller")
		await _dispose(knock_ride)
		return
	var knock_count: int = 0
	while not knock_controller.diagnostic_complete and knock_count < 16:
		_check(
			_commit_action(knock_controller, ACTION_KNOCK, 120 + knock_count),
			"knock diagnosis hit %d is accepted at the machine" % (knock_count + 1)
		)
		knock_count += 1
	_check(
		knock_controller.diagnostic_complete
		and knock_ride.current_state == RideStateMachine.State.FAULTED
		and knock_count > 0
		and knock_count < 16,
		"noisy knock route independently diagnoses CLOSED Carousel"
	)
	await _dispose(knock_ride)


func _test_bidirectional_jog_and_pin_recovery() -> void:
	var ride: RideStateMachine = await _spawn_carousel()
	if ride == null:
		return
	var controller: CarouselMaintenanceController = _controller_for(ride)
	if controller == null or not _prepare_isolated_machine(ride, controller, 200):
		_check(false, "alignment test reaches a diagnosed, isolated machine")
		await _dispose(ride)
		return
	if not _require_embodied_properties(controller):
		await _dispose(ride)
		return
	var detent_count: int = _int_property(controller.definition, DEF_DETENT_COUNT)
	var before_forward: int = _int_property(controller, PROP_DETENT)
	_check(
		_commit_action(controller, ACTION_JOG_FORWARD, 210),
		"LMB jog advances the shared Carousel"
	)
	var after_forward: int = _int_property(controller, PROP_DETENT)
	_check(
		after_forward == posmod(before_forward + 1, detent_count),
		"forward jog advances exactly one visible detent"
	)
	_check(
		_commit_action(controller, ACTION_JOG_REVERSE, 211),
		"RMB jog reverses the shared Carousel"
	)
	_check(
		_int_property(controller, PROP_DETENT) == before_forward,
		"reverse jog returns exactly one detent without resetting repair"
	)

	var reactions: Array[StringName] = []
	controller.guest_reaction_requested.connect(
		func(
			reaction_id: StringName,
			_world_position: Vector3,
			_seed: int
		) -> void:
			reactions.append(reaction_id)
	)
	var target: int = _int_property(controller.definition, DEF_TARGET_DETENT)
	while _int_property(controller, PROP_DETENT) == target:
		_check(
			_commit_action(controller, ACTION_JOG_FORWARD, 212),
			"test moves away from target before intentional pin miss"
		)
	var before_miss: int = _int_property(controller, PROP_DETENT)
	_check(
		_commit_action(controller, ACTION_TRY_PIN, 213),
		"early alignment-pin attempt is accepted as a playable mistake"
	)
	var after_miss: int = _int_property(controller, PROP_DETENT)
	var miss_delta: int = posmod(after_miss - before_miss, detent_count)
	_check(
		miss_delta == 1 or miss_delta == detent_count - 1,
		"pin miss moves the machine by one and only one detent"
	)
	_check(
		not _bool_property(controller, PROP_ALIGNMENT_LOCKED)
		and controller.diagnostic_complete
		and not controller.hatch_open
		and controller.repair_choice
		== CarouselMaintenanceController.RepairChoice.NONE,
		"pin miss preserves diagnosis, isolated access, and repair choice"
	)
	_check(
		_contains_reaction_fragment(reactions, "miss"),
		"pin miss emits a visible witness/presentation beat"
	)
	var recovery_action: StringName = (
		ACTION_JOG_REVERSE if miss_delta == 1 else ACTION_JOG_FORWARD
	)
	_check(
		_commit_action(controller, recovery_action, 214),
		"one opposite jog actively recovers the bounded pin miss"
	)
	_check(
		_int_property(controller, PROP_DETENT) == before_miss,
		"pin-miss recovery returns to the pre-miss detent in one input"
	)

	var transaction_id: int = 220
	while _int_property(controller, PROP_DETENT) != target and transaction_id < 240:
		_check(
			_commit_action(controller, ACTION_JOG_FORWARD, transaction_id),
			"player can keep choosing jog direction toward target"
		)
		transaction_id += 1
	_check(
		_int_property(controller, PROP_DETENT) == target,
		"fault tag reaches the authored service fork"
	)
	var target_before_pin: int = _int_property(controller, PROP_DETENT)
	_check(
		_commit_action(controller, ACTION_TRY_PIN, transaction_id),
		"F catches the correct alignment detent"
	)
	_check(
		_bool_property(controller, PROP_ALIGNMENT_LOCKED)
		and _int_property(controller, PROP_DETENT) == target_before_pin,
		"correct pin locks without an extra machine jump"
	)

	var claims: InteractionPointClaimRegistry = controller._claims
	var jog_claim: InteractionPointClaimRegistry.ClaimResult = claims.try_claim(
		POINT_JOG_WHEEL,
		2,
		290,
		controller.point_revision(POINT_JOG_WHEEL),
		100,
		20
	)
	var pin_claim: InteractionPointClaimRegistry.ClaimResult = claims.try_claim(
		POINT_ALIGNMENT_PIN,
		3,
		291,
		controller.point_revision(POINT_ALIGNMENT_PIN),
		100,
		20
	)
	_check(
		jog_claim == InteractionPointClaimRegistry.ClaimResult.ACQUIRED
		and pin_claim == InteractionPointClaimRegistry.ClaimResult.ACQUIRED
		and claims.active_claim_count() == 2,
		"teammates can claim jog and pin sockets as complementary roles"
	)
	_check(
		claims.try_claim(
			POINT_JOG_WHEEL,
			3,
			292,
			controller.point_revision(POINT_JOG_WHEEL),
			100,
			20
		) == InteractionPointClaimRegistry.ClaimResult.BUSY,
		"one physical wheel cannot be stolen from its active teammate"
	)
	claims.release(POINT_JOG_WHEEL, 2, 290)
	claims.release(POINT_ALIGNMENT_PIN, 3, 291)
	await _dispose(ride)


func _test_ratchet_rhythm_and_temporary_commit() -> void:
	var ride: RideStateMachine = await _spawn_carousel()
	if ride == null:
		return
	var controller: CarouselMaintenanceController = _controller_for(ride)
	if (
		controller == null
		or not _open_service_bay(ride, controller, 300)
	):
		_check(false, "ratchet test reaches a safely aligned belt")
		await _dispose(ride)
		return
	var reactions: Array[StringName] = []
	controller.guest_reaction_requested.connect(
		func(
			reaction_id: StringName,
			_world_position: Vector3,
			_seed: int
		) -> void:
			reactions.append(reaction_id)
	)
	var strokes_before: int = _int_property(controller, PROP_TENSION_STROKES)
	_check(
		_commit_action(controller, ACTION_RATCHET_PUSH, 330),
		"first LMB ratchet stroke is accepted"
	)
	var strokes_after_push: int = _int_property(controller, PROP_TENSION_STROKES)
	_check(
		strokes_after_push == strokes_before + 1,
		"first ratchet side advances rhythm progress once"
	)
	_check(
		_commit_action(controller, ACTION_RATCHET_PUSH, 331),
		"repeating the same ratchet side remains a playable accepted action"
	)
	_check(
		_int_property(controller, PROP_TENSION_STROKES) == strokes_after_push
		and _bool_property(controller, PROP_ALIGNMENT_LOCKED)
		and controller.repair_choice
		== CarouselMaintenanceController.RepairChoice.NONE,
		"same-side slip loses no learned progress and resets no procedure state"
	)
	_check(
		_contains_reaction_fragment(reactions, "slip"),
		"same-side ratchet mistake emits a causal slip/clang beat"
	)
	_check(
		_commit_action(controller, ACTION_RATCHET_PULL, 332),
		"opposite RMB stroke immediately recovers the rhythm"
	)
	_check(
		_int_property(controller, PROP_TENSION_STROKES) == strokes_after_push + 1,
		"opposite stroke resumes progress without replaying prior work"
	)

	var next_action: StringName = ACTION_RATCHET_PUSH
	var transaction_id: int = 333
	var required_strokes: int = _int_property(
		controller.definition,
		DEF_REQUIRED_STROKES
	)
	while (
		controller.repair_choice == CarouselMaintenanceController.RepairChoice.NONE
		and transaction_id < 333 + required_strokes + 4
	):
		_check(
			_commit_action(controller, next_action, transaction_id),
			"alternating ratchet stroke commits"
		)
		next_action = (
			ACTION_RATCHET_PULL
			if next_action == ACTION_RATCHET_PUSH
			else ACTION_RATCHET_PUSH
		)
		transaction_id += 1
	_check(
		controller.repair_choice
		== CarouselMaintenanceController.RepairChoice.TENSION
		and is_equal_approx(
			controller.belt_condition,
			controller.definition.tensioned_belt_condition
		)
		and ride.repair_stage == RideStateMachine.RepairStage.PART_INSTALLED,
		"alternating rhythm commits the typed temporary repair"
	)
	await _dispose(ride)


func _test_replacement_consumes_once_and_can_cancel() -> void:
	if not _check(
		is_instance_valid(_workshop),
		"replacement test has authoritative Workshop inventory"
	):
		return
	var ride: RideStateMachine = await _spawn_carousel()
	if ride == null:
		return
	var controller: CarouselMaintenanceController = _controller_for(ride)
	if (
		controller == null
		or not _open_service_bay(ride, controller, 400)
	):
		_check(false, "replacement test reaches safely aligned belt feed")
		await _dispose(ride)
		return
	var carried_before_pickup: int = _workshop.local_carried_part_count(
		WorkshopInventory.DRIVE_BELT
	)
	_check(
		_workshop.request_part_for_peer(1, WorkshopInventory.DRIVE_BELT),
		"player obtains one authoritative replacement belt"
	)
	var carried_before_work: int = _workshop.local_carried_part_count(
		WorkshopInventory.DRIVE_BELT
	)
	_check(
		carried_before_work == carried_before_pickup + 1,
		"pickup grants exactly one carried Drive Belt"
	)
	var action: InteractionActionDefinition = (
		controller.definition.procedure.action_definition(ACTION_REPLACE)
	)
	var point: CarouselInteractionPoint = _point_for_action(controller, ACTION_REPLACE)
	var intent: InteractionIntent = _intent_for(controller, ACTION_REPLACE, 430)
	if action == null or point == null or intent == null:
		_check(false, "replacement has typed work and a physical belt feed")
		await _dispose(ride)
		return
	var revision_before: int = controller.point_revision(point.point_id)
	if not _check(
		controller.submit_local_intent(intent),
		"reliable replacement starts at the belt feed"
	):
		await _dispose(ride)
		return
	var active := controller.get("_active_action") as CarouselActiveInteraction
	_check(active != null, "replacement has an interruptible active work phase")
	if active != null:
		controller._process(action.duration_s * 0.49)
	_check(
		_workshop.local_carried_part_count(WorkshopInventory.DRIVE_BELT)
		== carried_before_work
		and controller.point_revision(point.point_id) == revision_before
		and controller.repair_choice
		== CarouselMaintenanceController.RepairChoice.NONE,
		"partial replacement consumes and commits nothing"
	)
	_check(
		controller.cancel_local_action(
			point.point_id,
			intent.actor_peer_id,
			intent.transaction_id
		),
		"releasing F cancels replacement work"
	)
	_check(
		controller.get("_active_action") == null
		and _workshop.local_carried_part_count(WorkshopInventory.DRIVE_BELT)
		== carried_before_work
		and _bool_property(controller, PROP_ALIGNMENT_LOCKED),
		"cancel releases work without item loss or alignment reset"
	)

	var retry_intent: InteractionIntent = _intent_for(controller, ACTION_REPLACE, 431)
	_check(
		retry_intent != null and controller.submit_local_intent(retry_intent),
		"cancelled reliable route can restart immediately"
	)
	active = controller.get("_active_action") as CarouselActiveInteraction
	if active != null:
		controller._process(action.duration_s + 0.01)
	var carried_after_commit: int = _workshop.local_carried_part_count(
		WorkshopInventory.DRIVE_BELT
	)
	_check(
		carried_after_commit == carried_before_work - 1,
		"replacement consumes exactly one Drive Belt at semantic commit"
	)
	_check(
		controller.repair_choice
		== CarouselMaintenanceController.RepairChoice.REPLACE
		and is_equal_approx(
			controller.belt_condition,
			controller.definition.replacement_belt_condition
		)
		and controller.point_revision(point.point_id) == revision_before + 1,
		"replacement installs the reliable typed consequence once"
	)
	_check(
		controller.submit_local_intent(retry_intent),
		"duplicate committed transaction returns cached success"
	)
	_check(
		_workshop.local_carried_part_count(WorkshopInventory.DRIVE_BELT)
		== carried_after_commit
		and controller.point_revision(point.point_id) == revision_before + 1,
		"duplicate intent cannot consume another belt or revision"
	)
	await _dispose(ride)


func _test_extension_persistence_and_legacy_defaults() -> void:
	var ride: RideStateMachine = await _spawn_carousel()
	if ride == null:
		return
	var controller: CarouselMaintenanceController = _controller_for(ride)
	if controller == null or not _prepare_isolated_machine(ride, controller, 500):
		_check(false, "persistence test reaches isolated machine")
		await _dispose(ride)
		return
	_check(
		_commit_action(controller, ACTION_JOG_FORWARD, 510),
		"committed detent changes before save"
	)
	_check(_align_and_lock(controller, 520), "alignment locks before save")
	var saved_detent: int = _int_property(controller, PROP_DETENT)
	_check(
		_commit_action(controller, ACTION_HATCH_OPEN, 539),
		"hatch opens after saved alignment"
	)
	_check(
		_commit_action(controller, ACTION_RATCHET_PUSH, 540),
		"one committed ratchet stroke exists before save"
	)
	var saved_strokes: int = _int_property(controller, PROP_TENSION_STROKES)
	var saved_direction: int = _int_property(
		controller,
		PROP_LAST_RATCHET_DIRECTION
	)
	var saved_jog_direction: int = _int_property(controller, PROP_LAST_JOG_DIRECTION)
	var saved_knocks: int = _int_property(controller, PROP_DIAGNOSTIC_KNOCKS)
	var saved_pin_misses: int = _int_property(controller, PROP_ALIGNMENT_MISSES)
	var saved_slips: int = _int_property(controller, PROP_RATCHET_SLIPS)
	var saved_warning: bool = _bool_property(controller, PROP_TEMPORARY_WARNING)
	var snapshot: Dictionary = controller.capture_ride_extension_state()
	for committed_key: String in [
		String(PROP_DIAGNOSTIC_KNOCKS),
		String(PROP_DETENT),
		String(PROP_LAST_JOG_DIRECTION),
		String(PROP_ALIGNMENT_LOCKED),
		String(PROP_ALIGNMENT_MISSES),
		String(PROP_TENSION_STROKES),
		String(PROP_LAST_RATCHET_DIRECTION),
		String(PROP_RATCHET_SLIPS),
		String(PROP_TEMPORARY_WARNING),
	]:
		_check(
			snapshot.has(committed_key),
			"save includes committed embodied state '%s'" % committed_key
		)
	for transient_key: String in [
		"active_action",
		"active_interaction",
		"elapsed_s",
		"normalized_progress",
		"claims",
		"claim_registry",
		"ledger",
		"transaction_ledger",
		"guest_reaction",
		"alignment_pin_miss_cue",
		"ratchet_slip_cue",
		"presentation",
		"audio",
		"animation",
	]:
		_check(
			not snapshot.has(transient_key),
			"save excludes transient miss/work state '%s'" % transient_key
		)

	controller.set(PROP_DETENT, posmod(saved_detent + 2, _int_property(
		controller.definition,
		DEF_DETENT_COUNT
	)))
	controller.set(PROP_ALIGNMENT_LOCKED, false)
	controller.set(PROP_DIAGNOSTIC_KNOCKS, saved_knocks + 2)
	controller.set(PROP_LAST_JOG_DIRECTION, 0)
	controller.set(PROP_ALIGNMENT_MISSES, saved_pin_misses + 2)
	controller.set(PROP_TENSION_STROKES, 0)
	controller.set(PROP_LAST_RATCHET_DIRECTION, 0)
	controller.set(PROP_RATCHET_SLIPS, saved_slips + 2)
	controller.set(PROP_TEMPORARY_WARNING, not saved_warning)
	_check(
		controller.restore_ride_extension_state(snapshot) == OK,
		"committed Carousel 3.0 extension snapshot restores"
	)
	_check(
		_int_property(controller, PROP_DETENT) == saved_detent
		and _int_property(controller, PROP_DIAGNOSTIC_KNOCKS) == saved_knocks
		and _int_property(controller, PROP_LAST_JOG_DIRECTION) == saved_jog_direction
		and _bool_property(controller, PROP_ALIGNMENT_LOCKED)
		and _int_property(controller, PROP_ALIGNMENT_MISSES) == saved_pin_misses
		and _int_property(controller, PROP_TENSION_STROKES) == saved_strokes
		and _int_property(controller, PROP_LAST_RATCHET_DIRECTION)
		== saved_direction,
		"restore reproduces committed diagnosis, detent, pin, and rhythm progress"
	)
	_check(
		_int_property(controller, PROP_RATCHET_SLIPS) == saved_slips
		and _bool_property(controller, PROP_TEMPORARY_WARNING) == saved_warning,
		"restore reproduces committed recovery history and warning state"
	)
	_check(
		controller.get("_active_action") == null
		and controller._claims.active_claim_count() == 0,
		"restore clears active work and socket claims"
	)

	var legacy_snapshot: Dictionary = snapshot.duplicate(true)
	for new_key: String in [
		String(PROP_DIAGNOSTIC_KNOCKS),
		String(PROP_DETENT),
		String(PROP_LAST_JOG_DIRECTION),
		String(PROP_ALIGNMENT_LOCKED),
		String(PROP_ALIGNMENT_MISSES),
		String(PROP_TENSION_STROKES),
		String(PROP_LAST_RATCHET_DIRECTION),
		String(PROP_RATCHET_SLIPS),
		String(PROP_TEMPORARY_WARNING),
	]:
		legacy_snapshot.erase(new_key)
	controller.set(PROP_DETENT, posmod(saved_detent + 3, _int_property(
		controller.definition,
		DEF_DETENT_COUNT
	)))
	controller.set(PROP_ALIGNMENT_LOCKED, true)
	controller.set(PROP_DIAGNOSTIC_KNOCKS, 2)
	controller.set(PROP_LAST_JOG_DIRECTION, -1)
	controller.set(PROP_ALIGNMENT_MISSES, 2)
	controller.set(PROP_TENSION_STROKES, 3)
	controller.set(PROP_LAST_RATCHET_DIRECTION, -1)
	controller.set(PROP_RATCHET_SLIPS, 2)
	controller.set(PROP_TEMPORARY_WARNING, true)
	_check(
		controller.restore_ride_extension_state(legacy_snapshot) == OK,
		"pre-3.0 extension snapshot without embodied keys remains loadable"
	)
	_check(
		_int_property(controller, PROP_DETENT)
		== _int_property(controller.definition, DEF_TARGET_DETENT)
		and _int_property(controller, PROP_DIAGNOSTIC_KNOCKS) == 0
		and _int_property(controller, PROP_LAST_JOG_DIRECTION) == 0
		and _bool_property(controller, PROP_ALIGNMENT_LOCKED)
		and _int_property(controller, PROP_ALIGNMENT_MISSES) == 0
		and _int_property(controller, PROP_TENSION_STROKES) == 0
		and _int_property(controller, PROP_LAST_RATCHET_DIRECTION) == 0
		and _int_property(controller, PROP_RATCHET_SLIPS) == 0
		and not _bool_property(controller, PROP_TEMPORARY_WARNING),
		"legacy load derives safe alignment defaults from its open-hatch state"
	)
	await _dispose(ride)


func _test_operation_remains_separate() -> void:
	var ride: RideStateMachine = await _spawn_carousel()
	if ride == null:
		return
	var controller: CarouselMaintenanceController = _controller_for(ride)
	if (
		controller == null
		or not _open_service_bay(ride, controller, 600)
	):
		_check(false, "operation-separation test reaches repair choice")
		await _dispose(ride)
		return
	var next_action: StringName = ACTION_RATCHET_PUSH
	var transaction_id: int = 630
	while (
		controller.repair_choice == CarouselMaintenanceController.RepairChoice.NONE
		and transaction_id < 650
	):
		_check(
			_commit_action(controller, next_action, transaction_id),
			"temporary repair can complete wholly in machine bay"
		)
		next_action = (
			ACTION_RATCHET_PULL
			if next_action == ACTION_RATCHET_PUSH
			else ACTION_RATCHET_PUSH
		)
		transaction_id += 1
	_check(
		controller.repair_choice
		== CarouselMaintenanceController.RepairChoice.TENSION
		and not controller.entry_gate_open
		and not controller.restraints_locked
		and controller.selected_program
		== CarouselMaintenanceController.RideProgram.FAMILY,
		"repair route invokes no gate, restraint, program, or dispatch action"
	)
	_check(
		_commit_action(controller, ACTION_HATCH_CLOSE, 651)
		and not controller.hatch_open
		and not controller.left_latch_open
		and not controller.right_latch_open,
		"same hatch crossbar closes both latches after repair"
	)
	_check(
		_commit_action(controller, ACTION_RECONNECT, 652)
		and not controller.service_power_isolated,
		"machine reconnects locally without an operator-panel errand"
	)
	_check(
		_commit_action(controller, ACTION_TEST, 653),
		"machine-bay lever starts the observable empty test"
	)
	_check(
		ride.current_state == RideStateMachine.State.TESTING,
		"repair finale moves the actual ride rather than only changing text"
	)

	var test_ticks: int = 0
	while (
		ride.current_state == RideStateMachine.State.TESTING
		and test_ticks < 2000
	):
		ride._process(0.25)
		test_ticks += 1
	_check(
		ride.current_state == RideStateMachine.State.READY
		and not controller.test_required,
		"successful machine show makes passenger operation available"
	)
	_check(
		_commit_action(controller, ACTION_PROGRAM, 654),
		"operation program choice remains a separate boarding-flow action"
	)
	_check(
		controller.selected_program
		== CarouselMaintenanceController.RideProgram.STANDARD
		and is_equal_approx(
			ride.operation_motion_multiplier,
			controller.definition.standard_program_motion_multiplier
		),
		"operation choice changes actual ride motion"
	)
	await _dispose(ride)


func _test_authored_queue_seats_and_loading_cancel() -> void:
	var ride: RideStateMachine = await _spawn_carousel()
	if ride == null:
		return
	var queue_sockets := ride.get_node_or_null(ride.queue_sockets_path) as Node3D
	var seat_sockets := ride.get_node_or_null(ride.seat_sockets_path) as Node3D
	if not _check(
		queue_sockets != null and queue_sockets.get_child_count() == 48,
		"spatial test retains all 48 queue sockets"
	):
		await _dispose(ride)
		return
	if not _check(
		seat_sockets != null and seat_sockets.get_child_count() == 24,
		"spatial test retains all 24 seat anchors"
	):
		await _dispose(ride)
		return

	var queue_position_keys: Dictionary[String, bool] = {}
	for index: int in range(queue_sockets.get_child_count()):
		var socket := queue_sockets.get_child(index) as Node3D
		if not _check(socket != null, "queue socket %d is a Node3D" % index):
			continue
		var expected_position: Vector3 = socket.global_position
		_check(
			ride.npc_queue_world_position(index).distance_to(expected_position)
			<= POSITION_EPSILON_M,
			"NPC queue index %d resolves to authored world socket" % index
		)
		var key: String = _position_key(expected_position)
		_check(
			not queue_position_keys.has(key),
			"queue socket %d has a unique position" % index
		)
		queue_position_keys[key] = true
		_check(
			Vector2(expected_position.x, expected_position.z).length() > 5.6,
			"queue socket %d remains outside solid Carousel geometry" % index
		)
		_check(_is_upright(socket), "queue socket %d is upright" % index)
		if index > 0:
			var previous := queue_sockets.get_child(index - 1) as Node3D
			if previous != null:
				var segment_length: float = previous.global_position.distance_to(
					expected_position
				)
				_check(
					segment_length >= 0.4 and segment_length <= 2.0,
					"queue segment %d remains contiguous" % index
				)

	var distinct_yaws: Dictionary[int, bool] = {}
	for seat_index: int in range(seat_sockets.get_child_count()):
		var anchor := seat_sockets.get_child(seat_index) as Node3D
		if not _check(anchor != null, "seat anchor %d is a Node3D" % seat_index):
			continue
		_check(_is_upright(anchor), "seat anchor %d has yaw-only orientation" % seat_index)
		distinct_yaws[roundi(wrapf(anchor.rotation.y, 0.0, TAU) * 100.0)] = true
		var authored: Transform3D = anchor.global_transform
		var resolved: Transform3D = ride.seat_world_transform(seat_index)
		_check(
			resolved.origin.distance_to(authored.origin) <= POSITION_EPSILON_M
			and resolved.basis.is_equal_approx(authored.basis),
			"seat %d resolves to its authored moving transform" % seat_index
		)
	_check(
		distinct_yaws.size() >= 8,
		"seat anchors retain meaningful radial yaw"
	)

	var assembly := ride.get_node_or_null(ride.rotating_assembly_path) as Node3D
	if assembly != null:
		var before: Transform3D = ride.seat_world_transform(0)
		assembly.rotation.y += 0.47
		var after: Transform3D = ride.seat_world_transform(0)
		var anchor_zero := seat_sockets.get_child(0) as Node3D
		_check(
			before.origin.distance_to(after.origin) > 0.25
			and anchor_zero != null
			and after.origin.distance_to(anchor_zero.global_position) <= POSITION_EPSILON_M
			and after.basis.is_equal_approx(anchor_zero.global_basis),
			"rider transform follows the moving Carousel assembly"
		)

	ride.current_state = RideStateMachine.State.READY
	ride.has_fault = false
	ride.has_power = true
	ride.npc_operator_assigned = true
	ride.automatic_operation_enabled = false
	_check(ride.try_join_npc_queue(42), "NPC 42 joins authored Carousel queue")
	_check(ride.try_join_npc_queue(43), "NPC 43 joins next queue socket")
	_check(
		ride.npc_guest_world_position(42).distance_to(
			(queue_sockets.get_child(0) as Node3D).global_position
		) <= POSITION_EPSILON_M
		and ride.npc_guest_world_position(43).distance_to(
			(queue_sockets.get_child(1) as Node3D).global_position
		) <= POSITION_EPSILON_M,
		"waiting NPCs occupy authored sockets instead of abstract offsets"
	)
	ride.current_state = RideStateMachine.State.LOADING
	ride._process_npc_boarding(ride.npc_boarding_interval_s() + 0.01)
	_check(
		ride.is_npc_guest_boarded(42),
		"loading moves queued NPC into an authored seat"
	)
	if ride.is_npc_guest_boarded(42):
		var guest_seat_index: int = int(ride._npc_seats_by_guest.get(42, -1))
		var guest_anchor: Node3D = ride.seat_anchor_for_index(guest_seat_index)
		_check(
			guest_anchor != null
			and ride.npc_guest_world_position(42).distance_to(
				guest_anchor.global_position
			) <= POSITION_EPSILON_M,
			"boarded NPC position is exactly its moving seat"
		)

	var released_peer_ids: Array[int] = []
	ride.passengers_released.connect(
		func(peer_ids: Array[int]) -> void:
			released_peer_ids.append_array(peer_ids)
	)
	_check(ride.perform_player_boarding(1), "player claims authored seat while loading")
	var player_seat: int = ride.seat_index_for_peer(1)
	_check(
		player_seat >= 0 and ride.seat_anchor_for_index(player_seat) != null,
		"player boarding resolves to authored seat anchor"
	)
	_check(
		ride.cancel_player_boarding(1),
		"mapped E can still cancel player boarding before dispatch"
	)
	_check(
		ride.passenger_count() == 0
		and ride.seat_index_for_peer(1) == -1
		and released_peer_ids == [1],
		"pre-dispatch cancellation releases occupancy and presentation"
	)
	_check(ride.perform_player_boarding(1), "player can board again")
	ride.current_state = RideStateMachine.State.RUNNING
	_check(
		not ride.cancel_player_boarding(1)
		and ride.passenger_count() == 1,
		"moving ride keeps safety restraint until stop/unload"
	)
	await _dispose(ride)


func _open_service_bay(
	ride: RideStateMachine,
	controller: CarouselMaintenanceController,
	transaction_base: int
) -> bool:
	if not _prepare_isolated_machine(ride, controller, transaction_base):
		return false
	if not _align_and_lock(controller, transaction_base + 2):
		return false
	if not _commit_action(
		controller,
		ACTION_HATCH_OPEN,
		transaction_base + controller.definition.jog_detent_count + 4
	):
		return false
	return (
		controller.hatch_open
		and controller.left_latch_open
		and controller.right_latch_open
		and controller.alignment_locked
	)


func _prepare_isolated_machine(
	ride: RideStateMachine,
	controller: CarouselMaintenanceController,
	transaction_base: int
) -> bool:
	if (
		ride.current_state != RideStateMachine.State.CLOSED
		or not ride.has_fault
	):
		return false
	if not _commit_action(controller, ACTION_SCAN, transaction_base):
		return false
	if not _commit_action(controller, ACTION_DISCONNECT, transaction_base + 1):
		return false
	return (
		controller.diagnostic_complete
		and controller.service_power_isolated
		and not controller.hatch_open
		and not controller.alignment_locked
	)


func _align_and_lock(
	controller: CarouselMaintenanceController,
	transaction_base: int
) -> bool:
	if not _require_embodied_properties(controller):
		return false
	var target: int = _int_property(controller.definition, DEF_TARGET_DETENT)
	var detent_count: int = _int_property(controller.definition, DEF_DETENT_COUNT)
	var transaction_id: int = transaction_base
	while (
		_int_property(controller, PROP_DETENT) != target
		and transaction_id < transaction_base + detent_count + 1
	):
		if not _commit_action(controller, ACTION_JOG_FORWARD, transaction_id):
			return false
		transaction_id += 1
	if _int_property(controller, PROP_DETENT) != target:
		return false
	return (
		_commit_action(controller, ACTION_TRY_PIN, transaction_id)
		and _bool_property(controller, PROP_ALIGNMENT_LOCKED)
	)


func _require_embodied_properties(
	controller: CarouselMaintenanceController
) -> bool:
	var valid: bool = true
	for property_name: StringName in [
		PROP_DIAGNOSTIC_KNOCKS,
		PROP_DETENT,
		PROP_LAST_JOG_DIRECTION,
		PROP_ALIGNMENT_LOCKED,
		PROP_TENSION_STROKES,
		PROP_LAST_RATCHET_DIRECTION,
		PROP_ALIGNMENT_MISSES,
		PROP_RATCHET_SLIPS,
		PROP_TEMPORARY_WARNING,
	]:
		valid = (
			_check(
				_has_property(controller, property_name),
				"Carousel controller exposes semantic field '%s'" % property_name
			)
			and valid
		)
	return valid


func _all_required_actions() -> Array[StringName]:
	return [
		ACTION_SCAN,
		ACTION_KNOCK,
		ACTION_DISCONNECT,
		ACTION_RECONNECT,
		ACTION_HATCH_OPEN,
		ACTION_HATCH_CLOSE,
		ACTION_JOG_FORWARD,
		ACTION_JOG_REVERSE,
		ACTION_TRY_PIN,
		ACTION_RATCHET_PUSH,
		ACTION_RATCHET_PULL,
		ACTION_REPLACE,
		ACTION_TEST,
		ACTION_GATE,
		ACTION_RESTRAINTS,
		ACTION_PROGRAM,
		ACTION_DISPATCH,
		ACTION_EMERGENCY,
	]


func _assert_point_bindings(
	point: CarouselInteractionPoint,
	expected: Dictionary,
	label: String
) -> void:
	if not _check(point != null, "%s has one physical ray target" % label):
		return
	var activation_actions: Array[StringName] = point.activation_actions(null)
	_check(
		point.supported_action_ids.size() == expected.size()
		and activation_actions.size() == expected.size(),
		"%s exposes %d verbs on that same physical object"
		% [label, expected.size()]
	)
	for input_action_value: Variant in expected:
		var input_action := StringName(input_action_value)
		var semantic_action := StringName(expected[input_action_value])
		_check(
			activation_actions.has(input_action),
			"%s listens to mapped %s"
			% [label, InputBootstrap.action_label(input_action)]
		)
		_check(
			point.supported_action_ids.has(semantic_action),
			"%s supports semantic verb '%s'" % [label, semantic_action]
		)
		_check(
			_mapped_semantic_action(point, input_action) == semantic_action,
			"%s maps %s to '%s'"
			% [
				label,
				InputBootstrap.action_label(input_action),
				semantic_action,
			]
		)


func _assert_contextual_point_binding(
	point: CarouselInteractionPoint,
	input_action: StringName,
	candidate_actions: Array[StringName],
	label: String
) -> void:
	if not _check(point != null, "%s has one physical ray target" % label):
		return
	var activation_actions: Array[StringName] = point.activation_actions(null)
	_check(
		activation_actions == [input_action],
		"%s uses one mapped %s input for its physical two-state control"
		% [label, InputBootstrap.action_label(input_action)]
	)
	_check(
		point.supported_action_ids.size() == candidate_actions.size(),
		"%s declares both state-dependent semantic actions" % label
	)
	for candidate_action: StringName in candidate_actions:
		_check(
			point.supported_action_ids.has(candidate_action),
			"%s supports contextual action '%s'" % [label, candidate_action]
		)


func _mapped_semantic_action(
	point: CarouselInteractionPoint,
	input_action: StringName
) -> StringName:
	for method_name: StringName in [
		&"action_id_for_activation",
		&"action_id_for_input",
		&"semantic_action_for_input",
	]:
		if point.has_method(method_name):
			return StringName(point.call(method_name, input_action))
	return &""


func _spawn_carousel() -> RideStateMachine:
	var packed := load(CAROUSEL_SCENE_PATH) as PackedScene
	if not _check(packed != null, "Carousel scene loads"):
		return null
	var ride := packed.instantiate() as RideStateMachine
	if not _check(ride != null, "Carousel scene has RideStateMachine root"):
		return null
	root.add_child(ride)
	await process_frame
	return ride


func _controller_for(ride: RideStateMachine) -> CarouselMaintenanceController:
	if ride == null:
		return null
	for descendant: Node in _descendants(ride):
		if descendant is CarouselMaintenanceController:
			return descendant as CarouselMaintenanceController
	return null


func _point_for_action(
	controller: CarouselMaintenanceController,
	action_id: StringName
) -> CarouselInteractionPoint:
	if controller == null:
		return null
	for descendant: Node in _descendants(controller):
		var point := descendant as CarouselInteractionPoint
		if point != null and point.supported_action_ids.has(action_id):
			return point
	return null


func _intent_for(
	controller: CarouselMaintenanceController,
	action_id: StringName,
	transaction_id: int,
	actor_peer_id: int = 1
) -> InteractionIntent:
	var point: CarouselInteractionPoint = _point_for_action(controller, action_id)
	if point == null:
		_check(false, "action '%s' has a physical point" % action_id)
		return null
	return InteractionIntent.create(
		actor_peer_id,
		transaction_id,
		controller.point_revision(point.point_id),
		point.point_id,
		point.component_id,
		action_id,
		point.global_position,
		controller.equipped_tool_for(action_id),
		controller.carried_item_for(action_id)
	)


func _commit_action(
	controller: CarouselMaintenanceController,
	action_id: StringName,
	transaction_id: int
) -> bool:
	var intent: InteractionIntent = _intent_for(controller, action_id, transaction_id)
	if intent == null:
		return false
	var revision_before: int = controller.point_revision(intent.point_id)
	if not controller.submit_local_intent(intent):
		return false
	var active := controller.get("_active_action") as CarouselActiveInteraction
	if active != null and active.intent.key() == intent.key():
		controller._process(active.action.duration_s + 0.01)
	return controller.point_revision(intent.point_id) == revision_before + 1


func _has_physical_key(action: StringName, keycode: Key) -> bool:
	if not InputMap.has_action(action):
		return false
	for event: InputEvent in InputMap.action_get_events(action):
		var key_event := event as InputEventKey
		if key_event != null and key_event.physical_keycode == keycode:
			return true
	return false


func _has_mouse_button(
	action: StringName,
	button_index: MouseButton
) -> bool:
	if not InputMap.has_action(action):
		return false
	for event: InputEvent in InputMap.action_get_events(action):
		var mouse_event := event as InputEventMouseButton
		if mouse_event != null and mouse_event.button_index == button_index:
			return true
	return false


func _has_property(object: Object, property_name: StringName) -> bool:
	if object == null:
		return false
	for property_data: Dictionary in object.get_property_list():
		if StringName(property_data.get("name", &"")) == property_name:
			return true
	return false


func _int_property(object: Object, property_name: StringName) -> int:
	if object == null or not _has_property(object, property_name):
		return 0
	return int(object.get(property_name))


func _bool_property(object: Object, property_name: StringName) -> bool:
	if object == null or not _has_property(object, property_name):
		return false
	return bool(object.get(property_name))


func _contains_reaction_fragment(
	reactions: Array[StringName],
	fragment: String
) -> bool:
	for reaction_id: StringName in reactions:
		if String(reaction_id).to_lower().contains(fragment.to_lower()):
			return true
	return false


func _check_visible_seats(
	ride: RideStateMachine,
	seat_sockets: Node3D
) -> void:
	var assembly := ride.get_node_or_null(ride.rotating_assembly_path) as Node3D
	if not _check(assembly != null, "visible seat check has rotating assembly"):
		return
	var meshes: Array[MeshInstance3D] = []
	for descendant: Node in _descendants(assembly):
		var mesh_instance := descendant as MeshInstance3D
		if (
			mesh_instance != null
			and mesh_instance.mesh != null
			and mesh_instance.visible
		):
			meshes.append(mesh_instance)
	_check(meshes.size() >= 24, "rotating assembly retains at least 24 visible seats")
	var assigned_meshes: Dictionary[int, bool] = {}
	var matched_count: int = 0
	for seat_index: int in range(seat_sockets.get_child_count()):
		var anchor := seat_sockets.get_child(seat_index) as Node3D
		if anchor == null:
			continue
		var best_mesh: MeshInstance3D
		var best_distance: float = INF
		for mesh_instance: MeshInstance3D in meshes:
			var instance_id: int = mesh_instance.get_instance_id()
			if assigned_meshes.has(instance_id):
				continue
			var distance: float = anchor.global_position.distance_to(
				mesh_instance.global_position
			)
			if distance < best_distance:
				best_distance = distance
				best_mesh = mesh_instance
		if best_mesh != null and best_distance <= SEAT_VISUAL_MATCH_DISTANCE_M:
			assigned_meshes[best_mesh.get_instance_id()] = true
			matched_count += 1
	_check(
		matched_count == seat_sockets.get_child_count(),
		"all 24 authored anchors retain a distinct nearby visible seat"
	)


func _first_collision_shape(node: Node) -> CollisionShape3D:
	for descendant: Node in _descendants(node):
		if descendant is CollisionShape3D:
			return descendant as CollisionShape3D
	return null


func _descendants(node: Node) -> Array[Node]:
	var result: Array[Node] = []
	for child: Node in node.get_children():
		result.append(child)
		result.append_array(_descendants(child))
	return result


func _position_key(value: Vector3) -> String:
	return "%d:%d:%d" % [
		roundi(value.x * 100.0),
		roundi(value.y * 100.0),
		roundi(value.z * 100.0),
	]


func _is_upright(node: Node3D) -> bool:
	var up: Vector3 = node.global_basis.y.normalized()
	var forward: Vector3 = node.global_basis.z.normalized()
	return (
		up.dot(Vector3.UP) >= 0.999
		and absf(forward.dot(Vector3.UP)) <= 0.001
	)


func _dispose(node: Node) -> void:
	if is_instance_valid(node):
		node.queue_free()
		await process_frame


func _check(condition: bool, message: String) -> bool:
	if condition:
		return true
	_failure_count += 1
	push_error("FAIL: %s" % message)
	return false
