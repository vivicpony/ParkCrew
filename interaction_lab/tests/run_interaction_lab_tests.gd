extends SceneTree

const FIXED_DELTA: float = 1.0 / 60.0

var _failure_count: int = 0


func _initialize() -> void:
	call_deferred(&"_run")


func _run() -> void:
	var user_arguments: PackedStringArray = OS.get_cmdline_user_args()
	if not user_arguments.has("--scene-only"):
		_test_living_belt_determinism_and_guards()
		_test_living_belt_slip_and_completion()
		_test_living_belt_public_input_completion()
		_test_suspended_motor_determinism_and_guards()
		_test_suspended_motor_recovery_and_completion()
		_test_suspended_motor_public_input_routes()
		_test_running_balance_determinism_and_guards()
		_test_running_balance_wrong_socket_and_limiter()
		_test_running_balance_public_input_completion_and_recovery()
		await _test_input_router_focus_gate()
	if not user_arguments.has("--models-only"):
		await _test_scene_smoke(_smoke_index_from_arguments(user_arguments))
	if _failure_count == 0:
		print("Interaction Lab deterministic tests passed")
	else:
		push_error("Interaction Lab tests failed: %d" % _failure_count)
	quit(_failure_count)


func _test_living_belt_determinism_and_guards() -> void:
	var first: LivingBeltModel = LivingBeltModel.new()
	var second: LivingBeltModel = LivingBeltModel.new()
	first.reset(7301)
	second.reset(7301)
	for tick: int in range(240):
		var first_frame: InteractionLabInputFrame = _belt_input_for_tick(tick)
		var second_frame: InteractionLabInputFrame = _belt_input_for_tick(tick)
		first.simulate(FIXED_DELTA, first_frame)
		second.simulate(FIXED_DELTA, second_frame)
	_expect(
		first.normalized_snapshot() == second.normalized_snapshot(),
		"living belt is deterministic for identical seed and input"
	)

	var passive: LivingBeltModel = LivingBeltModel.new()
	passive.reset(7302)
	for _tick: int in range(360):
		passive.simulate(FIXED_DELTA, InteractionLabInputFrame.new())
	_expect(not passive.complete, "living belt cannot complete from passive waiting")

	var clamped: LivingBeltModel = LivingBeltModel.new()
	clamped.reset(7303)
	var clamp_frame: InteractionLabInputFrame = InteractionLabInputFrame.new()
	clamp_frame.fixture_pressed = true
	clamped.simulate(FIXED_DELTA, clamp_frame)
	for _tick: int in range(360):
		clamped.simulate(FIXED_DELTA, InteractionLabInputFrame.new())
	_expect(clamped.clamp_enabled, "living belt solo clamp preserves the chosen tab")
	_expect(not clamped.complete, "living belt solo clamp never auto-solves")

	var adversarial: LivingBeltModel = LivingBeltModel.new()
	adversarial.reset(7304)
	var random: RandomNumberGenerator = RandomNumberGenerator.new()
	random.seed = 7304
	var remained_bounded: bool = true
	for tick: int in range(600):
		var frame: InteractionLabInputFrame = InteractionLabInputFrame.new()
		frame.mouse_primary_held = tick % 5 != 0
		frame.mouse_primary_pressed = tick == 1
		frame.mouse_secondary_held = tick % 5 == 0
		frame.mouse_delta = Vector2(
			random.randf_range(-220.0, 220.0),
			random.randf_range(-220.0, 220.0)
		)
		frame.p2_primary_held = true
		frame.p2_primary_pressed = tick == 0
		frame.p2_axis = Vector2(
			random.randf_range(-1.0, 1.0),
			random.randf_range(-1.0, 1.0)
		).limit_length(1.0)
		frame.fixture_pressed = tick > 0 and tick % 137 == 0
		adversarial.simulate(FIXED_DELTA, frame)
		if (
			not _all_belt_nodes_bounded(adversarial)
			or not _belt_measurements_valid(adversarial)
		):
			remained_bounded = false
			break
	_expect(
		remained_bounded,
		"living belt keeps every held tab and solver node finite and inside the workspace"
	)


func _test_living_belt_slip_and_completion() -> void:
	var slipping: LivingBeltModel = LivingBeltModel.new()
	slipping.reset(7310)
	var pull_frame: InteractionLabInputFrame = InteractionLabInputFrame.new()
	pull_frame.mouse_secondary_held = true
	pull_frame.mouse_delta = Vector2(0.0, 180.0)
	slipping.simulate(FIXED_DELTA, pull_frame)
	for _tick: int in range(30):
		var hold_frame: InteractionLabInputFrame = InteractionLabInputFrame.new()
		hold_frame.mouse_secondary_held = true
		slipping.simulate(FIXED_DELTA, hold_frame)
	_expect(slipping.slip_count >= 1, "living belt over-tension creates a local recoverable slip")
	_expect(
		is_equal_approx(slipping.tensioner_handle_angle_degrees, 25.0),
		"living belt slip releases the tensioner to its recovery angle"
	)
	_expect(_all_belt_nodes_bounded(slipping), "living belt local slip keeps every node bounded")

	var seated: LivingBeltModel = LivingBeltModel.new()
	seated.reset(7311)
	seated.positions = seated._build_seated_route()
	seated.previous_positions = seated.positions.duplicate()
	seated.grip_a_engaged = true
	seated.grip_b_engaged = true
	seated.grip_a_latched = false
	seated.grip_b_latched = false
	seated.tensioner_y = -0.82
	seated.pulley_centers[LivingBeltModel.TENSIONER_INDEX].y = seated.tensioner_y
	for _tick: int in range(90):
		seated.simulate(FIXED_DELTA, InteractionLabInputFrame.new())
	_expect(seated.complete, "living belt completes only after seated coverage and stable tension")


func _test_living_belt_public_input_completion() -> void:
	var model: LivingBeltModel = LivingBeltModel.new()
	model.reset(7312)
	var completion_tick: int = -1
	for tick: int in range(360):
		model.simulate(FIXED_DELTA, _living_belt_completion_input_for_tick(tick))
		if model.complete:
			completion_tick = tick
			break
	_expect(
		completion_tick >= 0,
		"living belt can be completed from reset using only public player input"
	)
	_expect(
		completion_tick <= 300,
		"living belt public-input solution remains a bounded active manipulation"
	)
	_expect(
		not model.grip_a_latched and not model.grip_b_latched,
		"living belt solution physically releases both visible starting latches"
	)
	_expect(
		not model.clamp_enabled,
		"living belt cooperative route leaves the solo fixture unused"
	)
	for seed: int in [0, 7, 19, 31, 43, 55, 63]:
		var seeded_model: LivingBeltModel = LivingBeltModel.new()
		seeded_model.reset(seed)
		for tick: int in range(360):
			seeded_model.simulate(
				FIXED_DELTA,
				_living_belt_completion_input_for_tick(tick)
			)
			if seeded_model.complete:
				break
		_expect(
			seeded_model.complete,
			"living belt public-input route remains reachable for seed %d" % seed
		)

	var clamped_model: LivingBeltModel = LivingBeltModel.new()
	clamped_model.reset(7313)
	var clamped_completion_tick: int = -1
	for tick: int in range(360):
		clamped_model.simulate(
			FIXED_DELTA,
			_living_belt_clamped_completion_input_for_tick(tick)
		)
		if clamped_model.complete:
			clamped_completion_tick = tick
			break
	_expect(
		clamped_completion_tick >= 0,
		"living belt visible clamp supports a public-input sequential solo route"
	)
	_expect(
		clamped_model.clamp_enabled,
		"living belt solo completion retains the explicitly chosen clamp state"
	)


func _test_suspended_motor_determinism_and_guards() -> void:
	var first: SuspendedMotorModel = SuspendedMotorModel.new()
	var second: SuspendedMotorModel = SuspendedMotorModel.new()
	first.reset(8401)
	second.reset(8401)
	for tick: int in range(240):
		var first_frame: InteractionLabInputFrame = _motor_input_for_tick(tick)
		var second_frame: InteractionLabInputFrame = _motor_input_for_tick(tick)
		first.simulate(FIXED_DELTA, first_frame)
		second.simulate(FIXED_DELTA, second_frame)
	_expect(
		first.normalized_snapshot() == second.normalized_snapshot(),
		"suspended motor is deterministic for identical seed and input"
	)

	var passive: SuspendedMotorModel = SuspendedMotorModel.new()
	passive.reset(8402)
	for _tick: int in range(600):
		passive.simulate(FIXED_DELTA, InteractionLabInputFrame.new())
	_expect(not passive.complete, "suspended motor cannot complete from passive waiting")

	var tethered: SuspendedMotorModel = SuspendedMotorModel.new()
	tethered.reset(8403)
	var tether_frame: InteractionLabInputFrame = InteractionLabInputFrame.new()
	tether_frame.fixture_pressed = true
	tethered.simulate(FIXED_DELTA, tether_frame)
	for _tick: int in range(600):
		tethered.simulate(FIXED_DELTA, InteractionLabInputFrame.new())
	_expect(tethered.tether_enabled, "suspended motor solo tether remains explicit world state")
	_expect(not tethered.complete, "suspended motor solo tether never auto-solves")

	var fast: SuspendedMotorModel = SuspendedMotorModel.new()
	var damped: SuspendedMotorModel = SuspendedMotorModel.new()
	fast.reset(8404)
	damped.reset(8404)
	var fast_frame: InteractionLabInputFrame = InteractionLabInputFrame.new()
	fast_frame.mouse_primary_held = true
	fast_frame.mouse_delta = Vector2(120.0, 0.0)
	var damped_frame: InteractionLabInputFrame = InteractionLabInputFrame.new()
	damped_frame.mouse_primary_held = true
	damped_frame.mouse_secondary_held = true
	damped_frame.mouse_delta = Vector2(120.0, 0.0)
	fast.simulate(FIXED_DELTA, fast_frame)
	damped.simulate(FIXED_DELTA, damped_frame)
	_expect(
		absf(fast.trolley_velocity) > absf(damped.trolley_velocity),
		"suspended motor fast and damped approaches have materially different speeds"
	)
	_expect(
		absf(damped.trolley_velocity) <= damped.definition.damped_speed + 0.0001,
		"suspended motor damper enforces its physical speed cap"
	)


func _test_suspended_motor_recovery_and_completion() -> void:
	var bumper: SuspendedMotorModel = SuspendedMotorModel.new()
	bumper.reset(8410)
	bumper.trolley_x = 1.47
	bumper.trolley_velocity = 1.0
	bumper.cable_length = 1.5
	bumper.sway_offset = Vector2(0.10, 0.0)
	bumper.sway_velocity = Vector2(0.7, 0.0)
	bumper.simulate(FIXED_DELTA, InteractionLabInputFrame.new())
	_expect(bumper.collision_count == 1, "suspended motor bumper catches an overshoot")
	_expect(
		bumper.trolley_velocity <= 0.0 and bumper.sway_velocity.x <= 0.0,
		"suspended motor bumper returns only a bounded fraction of velocity"
	)

	var jaws: SuspendedMotorModel = SuspendedMotorModel.new()
	jaws.reset(8411)
	_place_motor_at_target(jaws)
	jaws.yaw_degrees = 34.0
	jaws.simulate(FIXED_DELTA, InteractionLabInputFrame.new())
	_expect(jaws.jaw_rejection_count == 1, "suspended motor jaws reject wrong yaw")
	_expect(jaws.position_error() > 0.14, "suspended motor jaw rejection creates room to recover")

	var seated: SuspendedMotorModel = SuspendedMotorModel.new()
	seated.reset(8412)
	_place_motor_at_target(seated)
	seated.yaw_degrees = 0.0
	for _tick: int in range(24):
		seated.simulate(FIXED_DELTA, InteractionLabInputFrame.new())
	_expect(seated.complete, "suspended motor completes after stable position, yaw, and speed")


func _test_suspended_motor_public_input_routes() -> void:
	var cooperative_ticks: int = _run_motor_public_input_trace(8420, true, false)
	_expect(
		cooperative_ticks > 0,
		"suspended motor can be completed from reset using only public cooperative input"
	)
	_expect(
		cooperative_ticks <= 360,
		"suspended motor cooperative public-input route remains bounded"
	)

	var unsupported_ticks: int = _run_motor_public_input_trace(8420, false, false)
	_expect(
		unsupported_ticks < 0,
		"suspended motor lateral drift cannot be solved by passive settling without guide or tether"
	)

	var safe_ticks: int = _run_motor_public_input_trace(8420, false, true)
	_expect(
		safe_ticks > 0,
		"suspended motor visible tether enables a public-input solo route"
	)
	_expect(
		safe_ticks > cooperative_ticks + 90,
		"suspended motor safe damped route is materially slower than active cooperative guidance"
	)


func _test_running_balance_determinism_and_guards() -> void:
	var definition: RunningBalanceDefinition = load(
		"res://interaction_lab/prototypes/running_balance/running_balance_definition.tres"
	) as RunningBalanceDefinition
	_expect(definition != null, "running balance typed definition loads")
	if definition == null:
		return
	var first: RunningBalanceModel = RunningBalanceModel.new()
	var second: RunningBalanceModel = RunningBalanceModel.new()
	first.configure(definition, 9501)
	second.configure(definition, 9501)
	first.force_active_for_test()
	second.force_active_for_test()
	for tick: int in range(300):
		var stroke: int = RunningBalanceModel.CRANK_NONE
		if tick % 30 == 2:
			stroke = (
				RunningBalanceModel.CRANK_PUSH
				if (tick / 30) % 2 == 0
				else RunningBalanceModel.CRANK_PULL
			)
		var axis: Vector2 = Vector2(0.35, -0.2) if tick < 120 else Vector2.ZERO
		first.simulate_tick(FIXED_DELTA, stroke, false, axis)
		second.simulate_tick(FIXED_DELTA, stroke, false, axis)
	_expect(
		_normalize_balance_snapshot(first.snapshot())
		== _normalize_balance_snapshot(second.snapshot()),
		"running balance is deterministic for identical seed and input"
	)

	var passive: RunningBalanceModel = RunningBalanceModel.new()
	passive.configure(definition, 9502)
	passive.force_active_for_test()
	for _tick: int in range(600):
		passive.simulate_tick(FIXED_DELTA)
	_expect(not passive.is_complete(), "running balance cannot complete from passive waiting")
	_expect(
		passive.weight_state == RunningBalanceModel.WeightState.RACK,
		"running balance passive waiting cannot install the weight"
	)


func _test_running_balance_wrong_socket_and_limiter() -> void:
	var definition: RunningBalanceDefinition = load(
		"res://interaction_lab/prototypes/running_balance/running_balance_definition.tres"
	) as RunningBalanceDefinition
	if definition == null:
		return
	var wrong: RunningBalanceModel = RunningBalanceModel.new()
	wrong.configure(definition, 9510)
	wrong.force_active_for_test()
	wrong.weight_state = RunningBalanceModel.WeightState.CARRIED
	wrong.carrier_peer = 2
	var wrong_socket: int = (
		_counterweight_socket_from_observed_fault(wrong)
		+ int(RunningBalanceDefinition.SOCKET_COUNT / 2)
	) % RunningBalanceDefinition.SOCKET_COUNT
	wrong.p2_world_position = wrong.socket_world_position(wrong_socket)
	_expect(wrong.toggle_weight_grab(), "running balance accepts a deliberate socket placement")
	_expect(
		wrong.weight_state == RunningBalanceModel.WeightState.SOCKET,
		"running balance keeps the weight in a wrong socket instead of rejecting input"
	)
	_expect(wrong.wrong_socket_count == 1, "running balance exposes a worse wrong-socket consequence")
	_expect(
		wrong.eject_weight_from_socket(),
		"running balance wrong socket can be recovered without resetting the attempt"
	)

	var moving_drop: RunningBalanceModel = RunningBalanceModel.new()
	moving_drop.configure(definition, 9512)
	moving_drop.force_active_for_test()
	moving_drop.angular_speed_rad_s = 1.10
	moving_drop.weight_state = RunningBalanceModel.WeightState.CARRIED
	moving_drop.carrier_peer = 2
	moving_drop.p2_world_position = moving_drop.socket_world_position(
		_counterweight_socket_from_observed_fault(moving_drop)
	)
	moving_drop.p2_velocity = Vector2.ZERO
	_expect(
		moving_drop.toggle_weight_grab(),
		"running balance accepts a release from a rider stationary on the moving disk"
	)
	_expect(
		moving_drop.weight_state == RunningBalanceModel.WeightState.SOCKET,
		"running balance compares socket release speed in the rotating platform frame"
	)

	var limiter: RunningBalanceModel = RunningBalanceModel.new()
	limiter.configure(definition, 9511)
	limiter.force_active_for_test()
	limiter.angular_speed_rad_s = 1.52
	for _tick: int in range(30):
		limiter.simulate_tick(FIXED_DELTA)
	_expect(limiter.limiter_activation_count == 1, "running balance overspeed limiter is causal")
	_expect(
		limiter.angular_speed_rad_s < 1.52,
		"running balance limiter recovers locally instead of resetting progress"
	)


func _test_running_balance_public_input_completion_and_recovery() -> void:
	var definition: RunningBalanceDefinition = load(
		"res://interaction_lab/prototypes/running_balance/running_balance_definition.tres"
	) as RunningBalanceDefinition
	if definition == null:
		return
	var safe_result: Dictionary = _run_balance_public_input_trace(
		definition,
		9520,
		false
	)
	_expect(
		safe_result["complete"] as bool,
		"running balance can be completed from reset using only public player input"
	)
	_expect(
		safe_result["ratchet_engaged"] as bool,
		"running balance public-input solo route uses the visible temporary ratchet"
	)
	_expect(
		(safe_result["completion_ticks"] as int) <= 660,
		"running balance public-input solution remains a bounded active sequence"
	)
	var cooperative_result: Dictionary = _run_balance_cooperative_input_trace(
		definition,
		9520
	)
	_expect(
		cooperative_result["complete"] as bool,
		"running balance supports an input-only moving-disk cooperative route"
	)
	_expect(
		not (cooperative_result["ratchet_used"] as bool),
		"running balance cooperative route does not depend on the solo ratchet"
	)
	_expect(
		(cooperative_result["completion_ticks"] as int)
		< (safe_result["completion_ticks"] as int) - 90,
		"running balance moving-disk route is materially faster than stop-place-ratchet"
	)

	var recovery_result: Dictionary = _run_balance_public_input_trace(
		definition,
		9521,
		true
	)
	_expect(
		recovery_result["wrong_socket_count"] as int == 1,
		"running balance public-input mistake is accepted as a wrong physical socket"
	)
	_expect(
		(recovery_result["recovery_ticks"] as int) > 0
		and (recovery_result["recovery_ticks"] as int) <= 300,
		"running balance wrong socket is recoverable through public input within five seconds"
	)
	_expect(
		recovery_result["complete"] as bool,
		"running balance remains completable after public-input wrong-socket recovery"
	)


func _test_scene_smoke(only_prototype_index: int = -1) -> void:
	var packed_scene: PackedScene = load(
		"res://interaction_lab/interaction_lab.tscn"
	) as PackedScene
	_expect(packed_scene != null, "Interaction Lab scene loads")
	if packed_scene == null:
		return
	var lab: Node3D = packed_scene.instantiate() as Node3D
	_expect(lab != null, "Interaction Lab scene instantiates with its typed root")
	if lab == null:
		return
	root.add_child(lab)
	await process_frame
	var lab_router: InteractionLabInputRouter = lab.get_node(
		"InputRouter"
	) as InteractionLabInputRouter
	_expect(lab_router != null, "Interaction Lab owns its scoped input router")
	if lab_router != null:
		lab_router.set_world_input_enabled(true)
		lab.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
		_expect(
			not lab_router.is_world_input_enabled(),
			"Interaction Lab blocks world input on a real application focus-out notification"
		)
		lab.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
		_expect(
			not lab_router.is_world_input_enabled(),
			"Interaction Lab does not rearm world input on focus-in while the mouse is visible"
		)
	var prototype_indices: Array[int] = [0, 1, 2]
	if only_prototype_index >= 0:
		prototype_indices = [only_prototype_index]
	for prototype_index: int in prototype_indices:
		lab.call(&"activate_for_test", prototype_index, 9900 + prototype_index)
		await process_frame
		var active: InteractionLabPrototype = (
			lab.call(&"active_prototype") as InteractionLabPrototype
		)
		_expect(
			active != null,
			"Interaction Lab activates prototype %d" % (prototype_index + 1)
		)
		if active != null:
			_expect(
				not active.display_name().is_empty(),
				"Interaction Lab prototype %d has a visible identity" % (prototype_index + 1)
			)
			_expect(
				not active.brief_text().is_empty(),
				"Interaction Lab prototype %d has a one-sentence blind brief" % (prototype_index + 1)
			)
			_expect(
				active.brief_text() != active.hypothesis(),
				"Interaction Lab prototype %d keeps its design hypothesis out of the player brief"
				% (prototype_index + 1)
			)
	var lab_reference: WeakRef = weakref(lab)
	lab.queue_free()
	await process_frame
	await process_frame
	await process_frame
	_expect(lab_reference.get_ref() == null, "Interaction Lab releases its scene tree after smoke testing")


func _test_input_router_focus_gate() -> void:
	var router: InteractionLabInputRouter = InteractionLabInputRouter.new()
	root.add_child(router)
	await process_frame
	router.set_world_input_enabled(true)
	var neutral_frame: InteractionLabInputFrame = router.consume_frame()
	_expect(not neutral_frame.has_active_input(), "input router arms only from a neutral frame")

	Input.action_press(InteractionLabInputRouter.ACTION_P2_PRIMARY)
	var active_frame: InteractionLabInputFrame = router.consume_frame()
	_expect(active_frame.p2_primary_held, "input router forwards held world input while captured")

	router.set_world_input_enabled(false)
	var disabled_frame: InteractionLabInputFrame = router.consume_frame()
	_expect(
		not disabled_frame.has_active_input(),
		"input router blocks held actions while world input is disabled"
	)

	router.set_world_input_enabled(true)
	var still_held_frame: InteractionLabInputFrame = router.consume_frame()
	_expect(
		not still_held_frame.has_active_input(),
		"input router does not leak a button held across focus regain"
	)
	Input.action_release(InteractionLabInputRouter.ACTION_P2_PRIMARY)
	router.consume_frame()
	Input.action_press(InteractionLabInputRouter.ACTION_MOUSE_TERTIARY)
	var tertiary_frame: InteractionLabInputFrame = router.consume_frame()
	_expect(
		tertiary_frame.mouse_tertiary_held,
		"input router exposes the operator brake as a distinct semantic channel"
	)
	Input.action_release(InteractionLabInputRouter.ACTION_MOUSE_TERTIARY)
	router.queue_free()
	await process_frame


func _smoke_index_from_arguments(arguments: PackedStringArray) -> int:
	for argument: String in arguments:
		if argument.begins_with("--smoke-index="):
			return clampi(argument.trim_prefix("--smoke-index=").to_int(), 0, 2)
	return -1


func _belt_input_for_tick(tick: int) -> InteractionLabInputFrame:
	var frame: InteractionLabInputFrame = InteractionLabInputFrame.new()
	if tick < 90:
		frame.mouse_primary_held = true
		frame.mouse_primary_pressed = tick == 0
		frame.mouse_delta = Vector2(0.42, -0.16)
	if tick >= 24 and tick < 120:
		frame.p2_primary_held = true
		frame.p2_primary_pressed = tick == 24
		frame.p2_axis = Vector2(0.18, -0.12)
	if tick >= 150 and tick < 165:
		frame.mouse_secondary_held = true
		frame.mouse_delta = Vector2(0.0, -0.18)
	return frame


func _living_belt_completion_input_for_tick(tick: int) -> InteractionLabInputFrame:
	var frame: InteractionLabInputFrame = InteractionLabInputFrame.new()
	if tick < 80:
		frame.mouse_primary_held = true
		frame.mouse_primary_pressed = tick == 0
		frame.mouse_delta = Vector2(0.7, 0.0)
	if tick < 40:
		frame.p2_primary_held = true
		frame.p2_primary_pressed = tick == 0
		frame.p2_axis = Vector2(0.6, 0.0)
	if tick >= 100 and tick < 145:
		frame.mouse_secondary_held = true
		frame.mouse_delta = Vector2(0.0, 0.4)
	return frame


func _living_belt_clamped_completion_input_for_tick(
	tick: int
) -> InteractionLabInputFrame:
	var frame: InteractionLabInputFrame = InteractionLabInputFrame.new()
	if tick < 40:
		frame.p2_primary_held = true
		frame.p2_primary_pressed = tick == 0
		frame.p2_axis = Vector2(0.6, 0.0)
	if tick == 42:
		frame.fixture_pressed = true
	if tick >= 45 and tick < 125:
		frame.mouse_primary_held = true
		frame.mouse_primary_pressed = tick == 45
		frame.mouse_delta = Vector2(0.7, 0.0)
	if tick >= 145 and tick < 190:
		frame.mouse_secondary_held = true
		frame.mouse_delta = Vector2(0.0, 0.4)
	return frame


func _motor_input_for_tick(tick: int) -> InteractionLabInputFrame:
	var frame: InteractionLabInputFrame = InteractionLabInputFrame.new()
	if tick < 120:
		frame.mouse_primary_held = true
		frame.mouse_delta = Vector2(0.75, 0.52)
	if tick >= 36 and tick < 170:
		frame.p2_primary_held = true
		frame.p2_axis = Vector2(0.34, -0.12)
		frame.p2_aux_left_held = tick >= 80 and tick < 130
	if tick >= 170:
		frame.mouse_secondary_held = true
		frame.p2_secondary_held = true
	return frame


func _run_balance_public_input_trace(
	definition: RunningBalanceDefinition,
	seed: int,
	use_wrong_socket_first: bool
) -> Dictionary:
	var model: RunningBalanceModel = RunningBalanceModel.new()
	model.configure(definition, seed)
	var total_ticks: int = 0
	for _tick: int in range(121):
		model.simulate(FIXED_DELTA, InteractionLabInputFrame.new())
		total_ticks += 1

	var grab_frame: InteractionLabInputFrame = InteractionLabInputFrame.new()
	grab_frame.p2_primary_pressed = true
	model.simulate(FIXED_DELTA, grab_frame)
	total_ticks += 1
	for _tick: int in range(30):
		var brake_frame: InteractionLabInputFrame = InteractionLabInputFrame.new()
		brake_frame.mouse_tertiary_held = true
		model.simulate(FIXED_DELTA, brake_frame)
		total_ticks += 1

	var first_socket: int = (
		(
			_counterweight_socket_from_observed_fault(model)
			+ int(RunningBalanceDefinition.SOCKET_COUNT / 2)
		) % RunningBalanceDefinition.SOCKET_COUNT
		if use_wrong_socket_first
		else _counterweight_socket_from_observed_fault(model)
	)
	var move_ticks: int = _move_balance_player(
		model,
		model.socket_world_position(first_socket),
		180
	)
	total_ticks += maxi(move_ticks, 0)
	model.simulate(FIXED_DELTA, InteractionLabInputFrame.new())
	total_ticks += 1
	var place_frame: InteractionLabInputFrame = InteractionLabInputFrame.new()
	place_frame.p2_primary_pressed = true
	model.simulate(FIXED_DELTA, place_frame)
	total_ticks += 1

	var recovery_ticks: int = 0
	if use_wrong_socket_first:
		var eject_frame: InteractionLabInputFrame = InteractionLabInputFrame.new()
		eject_frame.p2_aux_left_pressed = true
		model.simulate(FIXED_DELTA, eject_frame)
		total_ticks += 1
		recovery_ticks += 1
		var correction_move_ticks: int = _move_balance_player(
			model,
			model.socket_world_position(
				_counterweight_socket_from_observed_fault(model)
			),
			180
		)
		total_ticks += maxi(correction_move_ticks, 0)
		recovery_ticks += maxi(correction_move_ticks, 0)
		model.simulate(FIXED_DELTA, InteractionLabInputFrame.new())
		total_ticks += 1
		recovery_ticks += 1
		var correct_place_frame: InteractionLabInputFrame = InteractionLabInputFrame.new()
		correct_place_frame.p2_primary_pressed = true
		model.simulate(FIXED_DELTA, correct_place_frame)
		total_ticks += 1
		recovery_ticks += 1

	var center_ticks: int = _move_balance_player(model, Vector2.ZERO, 180)
	total_ticks += maxi(center_ticks, 0)
	model.simulate(FIXED_DELTA, InteractionLabInputFrame.new())
	total_ticks += 1
	for stroke_index: int in range(5):
		var stroke_frame: InteractionLabInputFrame = InteractionLabInputFrame.new()
		if stroke_index % 2 == 0:
			stroke_frame.mouse_primary_pressed = true
		else:
			stroke_frame.mouse_secondary_pressed = true
		model.simulate(FIXED_DELTA, stroke_frame)
		total_ticks += 1
		for _gap_tick: int in range(17):
			model.simulate(FIXED_DELTA, InteractionLabInputFrame.new())
			total_ticks += 1

	var ratchet_frame: InteractionLabInputFrame = InteractionLabInputFrame.new()
	ratchet_frame.fixture_pressed = true
	model.simulate(FIXED_DELTA, ratchet_frame)
	total_ticks += 1
	var ratchet_engaged: bool = model.ratchet_enabled
	for _tick: int in range(300):
		if model.is_complete():
			break
		model.simulate(FIXED_DELTA, InteractionLabInputFrame.new())
		total_ticks += 1
	return {
		"complete": model.is_complete(),
		"completion_ticks": total_ticks,
		"ratchet_engaged": ratchet_engaged,
		"wrong_socket_count": model.wrong_socket_count,
		"recovery_ticks": recovery_ticks,
	}


func _run_motor_public_input_trace(
	seed: int,
	use_active_guide: bool,
	use_tether: bool
) -> int:
	var model: SuspendedMotorModel = SuspendedMotorModel.new()
	model.reset(seed)
	for tick: int in range(900):
		var frame: InteractionLabInputFrame = InteractionLabInputFrame.new()
		frame.mouse_primary_held = true
		frame.mouse_secondary_held = (
			use_tether
			or model.position_error() < 0.55
		)
		frame.p2_primary_held = true
		frame.fixture_pressed = use_tether and tick == 0

		var position: Vector3 = model.motor_position()
		var trolley_error: float = model.target_position.x - position.x
		if trolley_error > 0.055:
			frame.mouse_delta.x = 1.0
		elif trolley_error < -0.055:
			frame.mouse_delta.x = -1.0

		var desired_drop: float = (
			model.definition.rail_height - model.target_position.y
		)
		var desired_cable: float = sqrt(
			desired_drop * desired_drop + model.sway_offset.length_squared()
		)
		var cable_error: float = desired_cable - model.cable_length
		if cable_error > 0.045:
			frame.mouse_delta.y = 1.0
		elif cable_error < -0.045:
			frame.mouse_delta.y = -1.0

		if use_active_guide:
			var guide_request: Vector2 = Vector2(
				-model.sway_offset.x * 2.0 - model.sway_velocity.x * 1.2,
				-model.sway_offset.y * 7.0
				- model.sway_velocity.y * 3.0
				- model.definition.lateral_drift_acceleration
			)
			frame.p2_axis = (
				guide_request / model.definition.guide_acceleration
			).limit_length(1.0)
		if model.yaw_degrees > 1.0:
			frame.p2_aux_left_held = true
		elif model.yaw_degrees < -1.0:
			frame.p2_aux_right_held = true

		model.simulate(FIXED_DELTA, frame)
		if model.complete:
			return tick + 1
	return -1


func _run_balance_cooperative_input_trace(
	definition: RunningBalanceDefinition,
	seed: int
) -> Dictionary:
	var model: RunningBalanceModel = RunningBalanceModel.new()
	model.configure(definition, seed)
	var total_ticks: int = 0
	for _tick: int in range(121):
		model.simulate(FIXED_DELTA, InteractionLabInputFrame.new())
		total_ticks += 1
	var grab_frame: InteractionLabInputFrame = InteractionLabInputFrame.new()
	grab_frame.p2_primary_pressed = true
	model.simulate(FIXED_DELTA, grab_frame)
	total_ticks += 1

	var next_stroke_is_push: bool = true
	var frames_since_stroke: int = 100
	var placed: bool = false
	var centered: bool = false
	for _tick: int in range(720):
		var frame: InteractionLabInputFrame = InteractionLabInputFrame.new()
		frames_since_stroke += 1
		if model.angular_speed_rad_s < 0.90 and frames_since_stroke >= 18:
			if next_stroke_is_push:
				frame.mouse_primary_pressed = true
			else:
				frame.mouse_secondary_pressed = true
			next_stroke_is_push = not next_stroke_is_push
			frames_since_stroke = 0
		elif model.angular_speed_rad_s > 1.12:
			frame.mouse_tertiary_held = true

		if not placed:
			var socket_target: Vector2 = model.socket_world_position(
				_counterweight_socket_from_observed_fault(model)
			)
			var socket_offset: Vector2 = socket_target - model.p2_world_position
			if socket_offset.length() > 0.025:
				frame.p2_axis = socket_offset.normalized()
				frame.p2_secondary_held = true
			else:
				frame.p2_primary_pressed = true
				placed = true
		elif not centered:
			var center_offset: Vector2 = -model.p2_world_position
			if center_offset.length() > 0.025:
				frame.p2_axis = center_offset.normalized()
				frame.p2_secondary_held = true
			else:
				centered = true

		model.simulate(FIXED_DELTA, frame)
		total_ticks += 1
		if model.is_complete():
			break
	return {
		"complete": model.is_complete(),
		"completion_ticks": total_ticks,
		"ratchet_used": model.ratchet_toggle_count > 0,
	}


func _move_balance_player(
	model: RunningBalanceModel,
	target_world_position: Vector2,
	max_ticks: int
) -> int:
	var maximum_step: float = (
		model.definition.player_move_speed_mps
		* model.definition.player_sprint_multiplier
		* FIXED_DELTA
	)
	for tick: int in range(max_ticks):
		var offset: Vector2 = target_world_position - model.p2_world_position
		if offset.length() <= 0.005:
			return tick
		var move_frame: InteractionLabInputFrame = InteractionLabInputFrame.new()
		move_frame.p2_axis = offset / maxf(maximum_step, offset.length())
		move_frame.p2_secondary_held = true
		model.simulate(FIXED_DELTA, move_frame)
	return max_ticks


func _counterweight_socket_from_observed_fault(
	model: RunningBalanceModel
) -> int:
	var observed_heavy_direction: Vector2 = model.fault_vector.normalized()
	var best_socket: int = 0
	var best_opposition: float = -INF
	for socket_index: int in RunningBalanceDefinition.SOCKET_COUNT:
		var socket_direction: Vector2 = model.socket_local_position(
			socket_index
		).normalized()
		var opposition: float = socket_direction.dot(-observed_heavy_direction)
		if opposition > best_opposition:
			best_opposition = opposition
			best_socket = socket_index
	return best_socket


func _place_motor_at_target(model: SuspendedMotorModel) -> void:
	model.trolley_x = model.target_position.x
	model.trolley_velocity = 0.0
	model.cable_length = model.definition.rail_height - model.target_position.y
	model.cable_velocity = 0.0
	model.sway_offset = Vector2(0.0, model.target_position.z)
	model.sway_velocity = Vector2.ZERO
	model.success_hold = 0.0
	model.complete = false
	model.contact_cooldown = 0.0


func _all_belt_nodes_bounded(model: LivingBeltModel) -> bool:
	for position: Vector2 in model.positions:
		if (
			not is_finite(position.x)
			or not is_finite(position.y)
			or absf(position.x) > 2.36
			or position.y < -1.63
			or position.y > 1.56
		):
			return false
	return true


func _belt_measurements_valid(model: LivingBeltModel) -> bool:
	if not is_finite(model.tension):
		return false
	for coverage: float in model.coverage_degrees:
		if not is_finite(coverage) or coverage < 0.0 or coverage > 360.0001:
			return false
	return true


func _normalize_balance_snapshot(snapshot: Dictionary) -> Dictionary:
	var normalized: Dictionary = snapshot.duplicate(true)
	for key: Variant in normalized.keys():
		var value: Variant = normalized[key]
		if value is float:
			normalized[key] = snappedf(value as float, 0.0001)
		elif value is Vector2:
			var vector: Vector2 = value as Vector2
			normalized[key] = Vector2(
				snappedf(vector.x, 0.0001),
				snappedf(vector.y, 0.0001)
			)
	return normalized


func _expect(condition: bool, message: String) -> void:
	if condition:
		return
	_failure_count += 1
	push_error("FAIL: %s" % message)
