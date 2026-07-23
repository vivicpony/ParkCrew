extends SceneTree


const PLAYER_SCENE: PackedScene = preload("res://gameplay/player/player.tscn")
const ACTIVATION_PROBE_SCRIPT: Script = preload(
	"res://gameplay/interactions/spatial/tests/activation_probe_interactable.gd"
)
const LEGACY_HOLD_PROBE_SCRIPT: Script = preload(
	"res://gameplay/interactions/spatial/tests/legacy_hold_probe_interactable.gd"
)

var _failure_count: int = 0


func _initialize() -> void:
	call_deferred(&"_run")


func _run() -> void:
	InputBootstrap.install_defaults()
	_test_interaction_input_defaults()
	_test_backward_compatible_activation_api()
	_test_player_activation_routing_and_hold_release()
	_test_intent_and_explicit_point_action()
	_test_feedback_and_procedure_definitions()
	_test_resource_round_trip()
	_test_revision_guard()
	_test_transaction_idempotency()
	_test_independent_point_claims()
	_test_lifecycle_order_and_idempotency()
	if _failure_count == 0:
		print("Spatial interaction foundation tests: PASS")
	else:
		push_error("Spatial interaction foundation tests failed: %d" % _failure_count)
	quit(_failure_count)


func _test_interaction_input_defaults() -> void:
	_expect(
		InputBootstrap.interaction_actions()
		== [
			InputBootstrap.ACTION_INTERACT,
			InputBootstrap.ACTION_ALTERNATE_INTERACT,
			InputBootstrap.ACTION_TOOL_PRIMARY,
			InputBootstrap.ACTION_TOOL_SECONDARY,
		],
		"input bootstrap exposes the four stable embodied activation actions"
	)
	_expect(
		_has_physical_key(InputBootstrap.ACTION_INTERACT, KEY_E),
		"legacy interact remains mapped to physical E"
	)
	_expect(
		_has_physical_key(InputBootstrap.ACTION_ALTERNATE_INTERACT, KEY_F),
		"alternate interact is mapped to physical F"
	)
	_expect(
		_has_mouse_button(InputBootstrap.ACTION_TOOL_PRIMARY, MOUSE_BUTTON_LEFT),
		"tool primary is mapped to LMB"
	)
	_expect(
		_has_mouse_button(InputBootstrap.ACTION_TOOL_SECONDARY, MOUSE_BUTTON_RIGHT),
		"tool secondary is mapped to RMB"
	)
	_expect(
		InputBootstrap.action_label(InputBootstrap.ACTION_INTERACT) == "E"
		and InputBootstrap.action_label(InputBootstrap.ACTION_ALTERNATE_INTERACT) == "F"
		and InputBootstrap.action_label(InputBootstrap.ACTION_TOOL_PRIMARY) == "LMB"
		and InputBootstrap.action_label(InputBootstrap.ACTION_TOOL_SECONDARY) == "RMB",
		"interaction prompts can use layout-independent key and mouse labels"
	)


func _test_backward_compatible_activation_api() -> void:
	var point := Interactable3D.new()
	root.add_child(point)
	var completions: Array[Node] = []
	point.interaction_completed.connect(
		func(interactor: Node) -> void:
			completions.append(interactor)
	)
	_expect(
		point.activation_actions(point) == [InputBootstrap.ACTION_INTERACT],
		"legacy interactables expose only E unless they opt into another activation"
	)
	_expect(
		not point.activate(point, InputBootstrap.ACTION_ALTERNATE_INTERACT),
		"legacy interactables do not accidentally duplicate their verb onto F"
	)
	_expect(
		point.activate(point, InputBootstrap.ACTION_INTERACT)
		and completions == [point],
		"generic E activation delegates to the legacy interact method"
	)
	point.queue_free()


func _test_player_activation_routing_and_hold_release() -> void:
	var player := PLAYER_SCENE.instantiate() as PlayerController
	root.add_child(player)
	var probe := ACTIVATION_PROBE_SCRIPT.new() as TestActivationProbeInteractable3D
	root.add_child(probe)
	player._current_interactable = probe

	player._unhandled_input(_physical_key_event(KEY_F, true))
	_expect(
		probe.activated_actions == [InputBootstrap.ACTION_ALTERNATE_INTERACT],
		"player routes F to the targeted interactable through the generic API"
	)
	player._unhandled_input(_mouse_button_event(MOUSE_BUTTON_LEFT, true))
	_expect(
		probe.activated_actions
		== [
			InputBootstrap.ACTION_ALTERNATE_INTERACT,
			InputBootstrap.ACTION_TOOL_PRIMARY,
		]
		and player.active_hold_input_action() == InputBootstrap.ACTION_TOOL_PRIMARY,
		"player tracks a held activation by its exact initiating input"
	)
	player._unhandled_input(_mouse_button_event(MOUSE_BUTTON_RIGHT, false))
	_expect(
		probe.canceled_actions.is_empty()
		and player.active_hold_input_action() == InputBootstrap.ACTION_TOOL_PRIMARY,
		"releasing a different input cannot cancel the active tool action"
	)
	player._unhandled_input(_mouse_button_event(MOUSE_BUTTON_LEFT, false))
	_expect(
		probe.canceled_actions == [InputBootstrap.ACTION_TOOL_PRIMARY]
		and player.active_hold_input_action().is_empty(),
		"releasing the initiating input cancels that exact held tool action"
	)
	player.set_world_tool_input_enabled(false)
	player._unhandled_input(_mouse_button_event(MOUSE_BUTTON_RIGHT, true))
	_expect(
		probe.activated_actions.size() == 2,
		"build/UI input context prevents tool clicks from also operating the world target"
	)
	player.set_world_tool_input_enabled(true)

	var legacy_probe := LEGACY_HOLD_PROBE_SCRIPT.new() as TestLegacyHoldProbeInteractable3D
	root.add_child(legacy_probe)
	player._current_interactable = legacy_probe
	player._unhandled_input(_physical_key_event(KEY_E, true))
	_expect(
		legacy_probe.interaction_count == 1
		and player.active_hold_input_action() == InputBootstrap.ACTION_INTERACT,
		"legacy interact and requires_hold overrides still start through E"
	)
	player._unhandled_input(_physical_key_event(KEY_F, false))
	_expect(
		legacy_probe.cancel_count == 0
		and player.active_hold_input_action() == InputBootstrap.ACTION_INTERACT,
		"legacy E hold also ignores unrelated input releases"
	)
	player._unhandled_input(_physical_key_event(KEY_E, false))
	_expect(
		legacy_probe.cancel_count == 1
		and player.active_hold_input_action().is_empty(),
		"legacy cancel_interaction receives the matching E release"
	)

	probe.queue_free()
	legacy_probe.queue_free()
	player.queue_free()


func _test_intent_and_explicit_point_action() -> void:
	var point := InteractionPoint3D.new()
	point.point_id = &"carousel_service_hatch"
	point.component_id = &"carousel_drive"
	point.supported_action_ids = [&"open_hatch", &"inspect_belt"]
	point.interaction_range_m = 2.4
	root.add_child(point)

	var submitted: Array[InteractionIntent] = []
	point.intent_submitted.connect(
		func(intent: InteractionIntent) -> void:
			submitted.append(intent)
	)
	var intent := point.create_intent(
		2,
		41,
		7,
		&"open_hatch",
		Vector3(1.0, 0.0, 0.0),
		&"universal_wrench"
	)
	_expect(intent.is_structurally_valid(), "point creates a typed, structurally valid intent")
	_expect(point.submit_intent(intent), "point emits an explicitly selected supported action")
	_expect(submitted.size() == 1, "point emits one intent without mutating feature state")
	intent.action_id = &"tampered_after_submit"
	_expect(
		submitted[0].action_id == &"open_hatch",
		"point emits a defensive intent copy"
	)

	var unknown_action := point.create_intent(
		2,
		42,
		7,
		&"repair_everything",
		Vector3(1.0, 0.0, 0.0)
	)
	_expect(
		not point.submit_intent(unknown_action),
		"point rejects a universal or unsupported context action"
	)
	_expect(
		point.is_within_authoritative_range(Vector3(2.4, 0.0, 0.0)),
		"host can recheck the exact GDD interaction range"
	)
	_expect(
		not point.is_within_authoritative_range(Vector3(2.41, 0.0, 0.0)),
		"host range check rejects an out-of-range actor"
	)
	_expect(
		not point.is_within_authoritative_range(Vector3(NAN, 0.0, 0.0)),
		"host range check rejects non-finite positions"
	)
	_expect(point.configuration_errors().is_empty(), "configured point validates")
	point.queue_free()


func _test_feedback_and_procedure_definitions() -> void:
	var feedback := _make_feedback(&"carousel_belt")
	_expect(
		feedback.validation_errors().is_empty(),
		"all six feedback lifecycle phases and their budgets validate"
	)
	feedback.commit.caption_key = &""
	_expect(
		not feedback.validation_errors().is_empty(),
		"audible commit feedback requires an accessibility caption"
	)
	feedback.commit.caption_key = &"carousel_belt_commit_caption"
	feedback.commit.allow_local_prediction = true
	_expect(
		not feedback.validation_errors().is_empty(),
		"host-owned commit feedback cannot be client-predicted"
	)
	feedback.commit.allow_local_prediction = false

	var tension_action := _make_action(
		&"tension_old_belt",
		&"Tension old belt",
		&"carousel_drive_belt",
		&"apply_temporary_belt_tension",
		&"temporary_repair",
		feedback
	)
	var replace_action := _make_action(
		&"replace_belt",
		&"Replace drive belt",
		&"carousel_drive_belt",
		&"install_new_drive_belt",
		&"full_repair",
		_make_feedback(&"carousel_belt_replacement")
	)
	replace_action.required_item_id = &"drive_belt"
	replace_action.consume_item_on_commit = true

	var choice_step := InteractionProcedureStepDefinition.new()
	choice_step.step_id = &"resolve_belt_fault"
	choice_step.point_id = &"carousel_belt_socket"
	choice_step.component_id = &"carousel_drive_belt"
	choice_step.allowed_action_ids = [&"tension_old_belt", &"replace_belt"]

	var procedure := InteractionProcedureDefinition.new()
	procedure.procedure_id = &"carousel_drive_belt_repair"
	procedure.branch_ids = [&"temporary_repair", &"full_repair"]
	procedure.entry_step_ids = [&"resolve_belt_fault"]
	procedure.actions = [tension_action, replace_action]
	procedure.steps = [choice_step]
	_expect(
		procedure.validation_errors().is_empty(),
		"typed procedure validates two explicit, viable repair branches"
	)
	_expect(
		procedure.action_definition(&"replace_belt") == replace_action,
		"procedure resolves only the explicitly requested action"
	)
	_expect(
		procedure.action_definition(&"suggested_next_action") == null,
		"procedure has no API that chooses a solution for the player"
	)

	choice_step.next_step_ids = [&"missing_test_step"]
	_expect(
		not procedure.validation_errors().is_empty(),
		"procedure rejects broken step references deterministically"
	)


func _test_revision_guard() -> void:
	var revision := InteractionRevision.new()
	_expect(revision.current() == 0, "semantic revision starts deterministically at zero")
	_expect(revision.commit(0) == 1, "matching expected revision commits exactly once")
	_expect(revision.commit(0) == -1, "stale expected revision cannot commit")
	_expect(revision.current() == 1, "stale command cannot advance semantic revision")
	_expect(revision.restore(8), "authoritative revision can be restored")
	_expect(not revision.apply_if_newer(8), "equal replicated revision is idempotent")
	_expect(revision.apply_if_newer(9), "newer replicated revision applies")
	_expect(not revision.restore(-1), "negative revision is rejected")


func _test_resource_round_trip() -> void:
	var action := _make_action(
		&"open_service_hatch",
		&"Open service hatch",
		&"carousel_service_hatch",
		&"set_hatch_open",
		&"",
		_make_feedback(&"carousel_hatch")
	)
	var step := InteractionProcedureStepDefinition.new()
	step.step_id = &"open_hatch"
	step.point_id = &"carousel_hatch_handle"
	step.component_id = &"carousel_service_hatch"
	step.allowed_action_ids = [&"open_service_hatch"]
	var procedure := InteractionProcedureDefinition.new()
	procedure.procedure_id = &"carousel_service_access"
	procedure.entry_step_ids = [&"open_hatch"]
	procedure.actions = [action]
	procedure.steps = [step]

	var path := "user://spatial_interaction_foundation_round_trip.tres"
	var save_error: Error = ResourceSaver.save(procedure, path)
	_expect(save_error == OK, "typed procedure Resource saves")
	if save_error != OK:
		return
	var loaded_resource: Resource = ResourceLoader.load(
		path,
		"",
		ResourceLoader.CACHE_MODE_IGNORE
	)
	var loaded := loaded_resource as InteractionProcedureDefinition
	_expect(loaded != null, "typed procedure Resource loads")
	if loaded != null:
		_expect(
			loaded.validation_errors().is_empty()
			and loaded.action_definition(&"open_service_hatch") != null
			and loaded.action_definition(&"open_service_hatch").feedback.commit.priority == 60,
			"nested action and feedback definitions survive serialization"
		)
	var absolute_path: String = ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(absolute_path)


func _test_transaction_idempotency() -> void:
	var ledger := InteractionTransactionLedger.new()
	ledger.max_cached_outcomes = 1
	var first_intent := InteractionIntent.create(
		2,
		1,
		0,
		&"carousel_belt_socket",
		&"carousel_drive_belt",
		&"tension_old_belt",
		Vector3.ZERO
	)
	_expect(
		ledger.classify(2, 1) == InteractionTransactionLedger.Classification.NEW,
		"unseen transaction is classified as new"
	)
	var accepted := InteractionIntentOutcome.accept(first_intent, 1, &"belt_tensioned", 1701)
	_expect(ledger.record(accepted), "host records an accepted command outcome")
	accepted.semantic_event_id = &"tampered"
	var replay: InteractionIntentOutcome = ledger.outcome_for(2, 1)
	_expect(
		replay != null
		and replay.semantic_event_id == &"belt_tensioned"
		and replay.deterministic_seed == 1701,
		"duplicate command receives the original defensive-copy outcome"
	)
	_expect(
		ledger.classify(2, 1) == InteractionTransactionLedger.Classification.DUPLICATE,
		"cached retry is idempotently classified as duplicate"
	)

	var second_intent := first_intent.copy()
	second_intent.transaction_id = 2
	var rejected := InteractionIntentOutcome.reject(
		second_intent,
		InteractionIntentOutcome.RejectReason.POINT_BUSY,
		1
	)
	_expect(ledger.record(rejected), "rejected outcomes are idempotent too")
	_expect(ledger.cached_outcome_count() == 1, "ledger obeys its bounded outcome budget")
	_expect(
		ledger.classify(2, 1) == InteractionTransactionLedger.Classification.STALE,
		"evicted old retry stays stale and cannot execute again"
	)
	_expect(
		ledger.classify(2, 3) == InteractionTransactionLedger.Classification.NEW,
		"next monotonic transaction remains valid"
	)
	_expect(
		ledger.classify(0, 1) == InteractionTransactionLedger.Classification.INVALID,
		"invalid peer is rejected before feature semantics"
	)


func _test_independent_point_claims() -> void:
	var claims := InteractionPointClaimRegistry.new()
	_expect(
		claims.try_claim(&"left_latch", 2, 10, 4, 100, 20)
		== InteractionPointClaimRegistry.ClaimResult.ACQUIRED,
		"first actor acquires one physical point"
	)
	_expect(
		claims.try_claim(&"right_latch", 3, 11, 4, 100, 20)
		== InteractionPointClaimRegistry.ClaimResult.ACQUIRED,
		"different point can progress in parallel"
	)
	_expect(claims.active_claim_count() == 2, "parallel point claims do not block each other")
	_expect(
		claims.try_claim(&"left_latch", 2, 10, 4, 101, 20)
		== InteractionPointClaimRegistry.ClaimResult.ALREADY_OWNED,
		"same command retry keeps its existing claim"
	)
	_expect(
		claims.try_claim(&"left_latch", 3, 12, 4, 101, 20)
		== InteractionPointClaimRegistry.ClaimResult.BUSY,
		"another actor cannot steal an active point claim"
	)
	_expect(
		not claims.release(&"left_latch", 3, 12),
		"non-owner cannot release a point claim"
	)
	_expect(claims.renew(&"left_latch", 2, 10, 110, 20), "owner renews the exact lease")
	_expect(
		claims.claim_for(&"left_latch", 129) != null,
		"renewed claim remains active before its deterministic expiry tick"
	)
	_expect(
		claims.claim_for(&"left_latch", 130) == null,
		"claim expires exactly on its deterministic expiry tick"
	)
	_expect(claims.release_peer(3) == 1, "disconnect cleanup releases all claims for a peer")
	_expect(claims.active_claim_count() == 0, "disconnect cleanup leaves no orphan claim")
	_expect(
		claims.registry_revision() == 5,
		"claim acquire, renew, expiry, and disconnect revisions are deterministic"
	)


func _test_lifecycle_order_and_idempotency() -> void:
	var lifecycle := InteractionLifecycle.new()
	root.add_child(lifecycle)
	var stages: Array[StringName] = []
	lifecycle.action_anticipated.connect(
		func(_event: InteractionLifecycleEvent) -> void:
			stages.append(&"anticipation")
	)
	lifecycle.action_started.connect(
		func(_event: InteractionLifecycleEvent) -> void:
			stages.append(&"started")
	)
	lifecycle.action_progressed.connect(
		func(_event: InteractionLifecycleEvent) -> void:
			stages.append(&"progress")
	)
	lifecycle.action_committed.connect(
		func(_event: InteractionLifecycleEvent) -> void:
			stages.append(&"commit")
	)
	lifecycle.action_aftermath.connect(
		func(_event: InteractionLifecycleEvent) -> void:
			stages.append(&"aftermath")
	)

	var intent := InteractionIntent.create(
		2,
		70,
		3,
		&"carousel_belt_socket",
		&"carousel_drive_belt",
		&"replace_belt",
		Vector3.ZERO
	)
	var anticipation := InteractionLifecycleEvent.from_intent(
		intent,
		InteractionLifecycleEvent.Stage.ANTICIPATION,
		3
	)
	var started := InteractionLifecycleEvent.from_intent(
		intent,
		InteractionLifecycleEvent.Stage.STARTED,
		3
	)
	var progress := InteractionLifecycleEvent.from_intent(
		intent,
		InteractionLifecycleEvent.Stage.PROGRESS,
		3
	)
	progress.normalized_progress = 0.5
	var commit := InteractionLifecycleEvent.from_intent(
		intent,
		InteractionLifecycleEvent.Stage.COMMIT,
		4,
		&"new_belt_installed",
		404
	)
	var aftermath := InteractionLifecycleEvent.from_intent(
		intent,
		InteractionLifecycleEvent.Stage.AFTERMATH,
		4,
		&"carousel_drive_stable",
		404
	)
	_expect(lifecycle.publish_anticipation(anticipation), "anticipation publishes first")
	_expect(lifecycle.publish_started(started), "active lifecycle starts")
	_expect(lifecycle.publish_progress(progress), "monotonic progress publishes")
	var backwards_progress := progress.copy()
	backwards_progress.normalized_progress = 0.25
	_expect(
		not lifecycle.publish_progress(backwards_progress),
		"out-of-order progress cannot rewind presentation"
	)
	var mismatched_commit := InteractionLifecycleEvent.from_intent(
		intent,
		InteractionLifecycleEvent.Stage.COMMIT,
		4,
		&"new_belt_installed",
		404
	)
	mismatched_commit.point_id = &"different_point"
	_expect(
		not lifecycle.publish_commit(mismatched_commit),
		"one transaction cannot switch physical identity during its lifecycle"
	)
	_expect(lifecycle.publish_commit(commit), "host-confirmed semantic commit publishes")
	_expect(not lifecycle.publish_commit(commit), "duplicate commit is suppressed")
	_expect(lifecycle.publish_aftermath(aftermath), "aftermath follows commit")
	_expect(
		stages == [&"anticipation", &"started", &"progress", &"commit", &"aftermath"],
		"feature-local signals retain deterministic lifecycle order"
	)

	var rejected_intent := intent.copy()
	rejected_intent.transaction_id = 71
	var rejected_event := InteractionLifecycleEvent.from_intent(
		rejected_intent,
		InteractionLifecycleEvent.Stage.REJECTION,
		4
	)
	rejected_event.rejection_reason = InteractionIntentOutcome.RejectReason.POINT_BUSY
	var recovery_event := InteractionLifecycleEvent.from_intent(
		rejected_intent,
		InteractionLifecycleEvent.Stage.RECOVERY,
		4,
		&"claim_released"
	)
	_expect(lifecycle.publish_rejection(rejected_event), "rejection publishes without semantic commit")
	_expect(lifecycle.publish_recovery(recovery_event), "recoverable rejection can complete recovery")
	lifecycle.queue_free()


func _make_action(
	action_id: StringName,
	display_name: String,
	component_id: StringName,
	effect_id: StringName,
	branch_id: StringName,
	feedback: InteractionFeedbackDefinition
) -> InteractionActionDefinition:
	var action := InteractionActionDefinition.new()
	action.action_id = action_id
	action.display_name = display_name
	action.target_component_id = component_id
	action.semantic_effect_id = effect_id
	action.alternative_branch_id = branch_id
	action.kind = InteractionActionDefinition.Kind.HOLD
	action.duration_s = 3.0
	action.cancel_behavior = InteractionActionDefinition.CancelBehavior.PRESERVE_PROGRESS
	action.feedback = feedback
	return action


func _make_feedback(prefix: StringName) -> InteractionFeedbackDefinition:
	var feedback := InteractionFeedbackDefinition.new()
	feedback.anticipation = _make_feedback_phase(prefix, &"anticipation", true)
	feedback.progress = _make_feedback_phase(prefix, &"progress", true)
	feedback.commit = _make_feedback_phase(prefix, &"commit", false)
	feedback.rejection = _make_feedback_phase(prefix, &"rejection", false)
	feedback.recovery = _make_feedback_phase(prefix, &"recovery", false)
	feedback.aftermath = _make_feedback_phase(prefix, &"aftermath", false)
	return feedback


func _make_feedback_phase(
	prefix: StringName,
	suffix: StringName,
	allow_prediction: bool
) -> InteractionFeedbackPhaseDefinition:
	var phase := InteractionFeedbackPhaseDefinition.new()
	phase.cue_id = StringName("%s_%s" % [prefix, suffix])
	phase.variant_ids = [StringName("%s_%s_a" % [prefix, suffix])]
	phase.priority = 60
	phase.cooldown_s = 0.15
	phase.audience_radius_m = 12.0
	phase.lod_policy = InteractionFeedbackPhaseDefinition.LodPolicy.NEAR_AND_FAR
	phase.max_concurrency = 2
	phase.allow_local_prediction = allow_prediction
	phase.emits_audio = true
	phase.emits_visual = true
	phase.caption_key = StringName("%s_%s_caption" % [prefix, suffix])
	phase.has_non_audio_alternative = true
	phase.has_non_color_alternative = true
	return phase


func _expect(condition: bool, message: String) -> void:
	if condition:
		return
	_failure_count += 1
	push_error("FAIL: %s" % message)


func _has_physical_key(action: StringName, key: Key) -> bool:
	for event: InputEvent in InputMap.action_get_events(action):
		if event is InputEventKey and (event as InputEventKey).physical_keycode == key:
			return true
	return false


func _has_mouse_button(action: StringName, button: MouseButton) -> bool:
	for event: InputEvent in InputMap.action_get_events(action):
		if (
			event is InputEventMouseButton
			and (event as InputEventMouseButton).button_index == button
		):
			return true
	return false


func _physical_key_event(key: Key, pressed: bool) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = pressed
	return event


func _mouse_button_event(
	button: MouseButton,
	pressed: bool
) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	return event
