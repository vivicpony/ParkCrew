class_name RunningBalanceModel
extends RefCounted


enum RunState {
	INTRO,
	ACTIVE,
	SUCCESS_TEST,
	COMPLETE,
}

enum WeightState {
	RACK,
	CARRIED,
	SOCKET,
	FREE,
}

const CRANK_NONE: int = 0
const CRANK_PUSH: int = 1
const CRANK_PULL: int = -1

var definition: RunningBalanceDefinition

var run_state: RunState = RunState.INTRO
var weight_state: WeightState = WeightState.RACK
var attempt_seed: int = 0
var fault_sector: int = 0
var fault_strength: float = 0.0
var fault_vector: Vector2 = Vector2.ZERO

var simulation_time_s: float = 0.0
var state_time_s: float = 0.0
var rotation_phase_rad: float = 0.0
var total_rotation_rad: float = 0.0
var angular_speed_rad_s: float = 0.0
var stable_time_s: float = 0.0
var success_start_speed_rad_s: float = 0.0

var brake_held: bool = false
var ratchet_enabled: bool = false
var ratchet_remaining_s: float = 0.0
var ratchet_locked_speed_rad_s: float = 0.0
var ratchet_toggle_count: int = 0
var limiter_active: bool = false
var limiter_whistle_cooldown_remaining_s: float = 0.0
var last_crank_side: int = CRANK_NONE
var last_crank_time_s: float = -1000.0
var last_stroke_outcome: StringName = &"none"
var stroke_serial: int = 0
var correct_stroke_count: int = 0
var late_stroke_count: int = 0
var rejected_stroke_count: int = 0
var limiter_activation_count: int = 0

var p2_local_position: Vector2 = Vector2.ZERO
var p2_world_position: Vector2:
	get:
		return p2_local_position.rotated(rotation_phase_rad)
	set(value):
		p2_local_position = value.rotated(-rotation_phase_rad)
var p2_velocity: Vector2 = Vector2.ZERO
var counterweight_free_local_position: Vector2 = Vector2.ZERO
var weight_socket: int = -1
var carrier_peer: int = 0
var last_weight_outcome: StringName = &"at_rack"
var weight_action_serial: int = 0
var wrong_socket_count: int = 0
var wrong_socket_tap_serial: int = 0
var wrong_socket_taps_remaining: int = 0
var wrong_socket_next_tap_s: float = 0.0
var ejection_side: int = 0

var thump_serial: int = 0
var _previous_thump_cycle: int = 0
var token_positions: Array[Vector2] = []
var _token_origins: Array[Vector2] = []


func _init(custom_definition: RunningBalanceDefinition = null) -> void:
	definition = (
		custom_definition
		if custom_definition != null
		else RunningBalanceDefinition.new()
	)


func configure(value: RunningBalanceDefinition, seed: int = 0) -> void:
	assert(value != null, "RunningBalanceModel requires a definition")
	definition = value
	reset(seed)


func reset(seed: int) -> void:
	assert(definition != null, "RunningBalanceModel requires a definition")
	assert(
		definition.fault_unit_vectors.size() == RunningBalanceDefinition.SOCKET_COUNT,
		"Running Balance requires one seeded unit vector per socket"
	)
	assert(
		not definition.fault_strengths.is_empty(),
		"Running Balance requires at least one fault strength"
	)

	attempt_seed = seed
	fault_sector = _positive_modulo(
		int(hash(attempt_seed)),
		RunningBalanceDefinition.SOCKET_COUNT
	)
	var strength_hash: int = int(hash(attempt_seed ^ 0x51F15E))
	var strength_index: int = _positive_modulo(
		strength_hash,
		definition.fault_strengths.size()
	)
	fault_strength = definition.fault_strengths[strength_index]
	fault_vector = definition.fault_unit_vectors[fault_sector].normalized() * fault_strength

	run_state = RunState.INTRO
	weight_state = WeightState.RACK
	simulation_time_s = 0.0
	state_time_s = 0.0
	rotation_phase_rad = 0.0
	total_rotation_rad = 0.0
	angular_speed_rad_s = definition.intro_speed_rad_s
	stable_time_s = 0.0
	success_start_speed_rad_s = 0.0
	brake_held = false
	ratchet_enabled = false
	ratchet_remaining_s = 0.0
	ratchet_locked_speed_rad_s = 0.0
	ratchet_toggle_count = 0
	limiter_active = false
	limiter_whistle_cooldown_remaining_s = 0.0
	last_crank_side = CRANK_NONE
	last_crank_time_s = -1000.0
	last_stroke_outcome = &"none"
	stroke_serial = 0
	correct_stroke_count = 0
	late_stroke_count = 0
	rejected_stroke_count = 0
	limiter_activation_count = 0
	p2_world_position = Vector2.ZERO
	p2_local_position = Vector2.ZERO
	p2_velocity = Vector2.ZERO
	counterweight_free_local_position = Vector2.ZERO
	weight_socket = -1
	carrier_peer = 0
	last_weight_outcome = &"at_rack"
	weight_action_serial = 0
	wrong_socket_count = 0
	wrong_socket_tap_serial = 0
	wrong_socket_taps_remaining = 0
	wrong_socket_next_tap_s = 0.0
	ejection_side = 0
	thump_serial = 0
	_previous_thump_cycle = _thump_cycle()
	_token_origins = [
		Vector2(-0.36, -0.12),
		Vector2(0.0, 0.28),
		Vector2(0.36, -0.12),
	]
	token_positions = _token_origins.duplicate()


func simulate(delta: float, input_frame: InteractionLabInputFrame) -> void:
	var crank_side: int = CRANK_NONE
	if input_frame.mouse_primary_pressed:
		crank_side = CRANK_PUSH
	elif input_frame.mouse_secondary_pressed:
		crank_side = CRANK_PULL
	simulate_tick(
		delta,
		crank_side,
		input_frame.mouse_tertiary_held,
		input_frame.p2_axis,
		input_frame.p2_primary_pressed,
		input_frame.p2_secondary_held,
		input_frame.p2_aux_left_pressed,
		input_frame.p2_aux_right_pressed,
		input_frame.fixture_pressed
	)


func simulate_tick(
	delta: float,
	crank_stroke_side: int = CRANK_NONE,
	brake_is_held: bool = false,
	p2_input_axis: Vector2 = Vector2.ZERO,
	p2_grab_drop_pressed: bool = false,
	p2_sprint_held: bool = false,
	p2_aux_left_pressed: bool = false,
	p2_aux_right_pressed: bool = false,
	ratchet_toggle_pressed: bool = false
) -> void:
	assert(definition != null, "RunningBalanceModel requires a definition")
	var safe_delta: float = maxf(delta, 0.0)
	if is_zero_approx(safe_delta):
		return

	simulation_time_s += safe_delta
	state_time_s += safe_delta
	limiter_whistle_cooldown_remaining_s = maxf(
		limiter_whistle_cooldown_remaining_s - safe_delta,
		0.0
	)
	if ratchet_toggle_pressed and run_state == RunState.ACTIVE:
		_toggle_ratchet()

	match run_state:
		RunState.INTRO:
			_simulate_intro(safe_delta)
		RunState.ACTIVE:
			_simulate_active(
				safe_delta,
				crank_stroke_side,
				brake_is_held,
				p2_input_axis,
				p2_grab_drop_pressed,
				p2_sprint_held,
				p2_aux_left_pressed,
				p2_aux_right_pressed
			)
		RunState.SUCCESS_TEST:
			_simulate_success_test(safe_delta)
		RunState.COMPLETE:
			angular_speed_rad_s = definition.success_test_speed_rad_s
			_advance_rotation(safe_delta)

	_update_thump()
	_update_wrong_socket_taps()
	_update_tokens(safe_delta)


func apply_crank_stroke(side: int) -> StringName:
	assert(definition != null, "RunningBalanceModel requires a definition")
	assert(
		side == CRANK_PUSH or side == CRANK_PULL,
		"Crank side must be CRANK_PUSH or CRANK_PULL"
	)
	stroke_serial += 1

	if run_state != RunState.ACTIVE:
		last_stroke_outcome = &"inactive"
		return last_stroke_outcome

	var interval_s: float = simulation_time_s - last_crank_time_s
	if limiter_active or angular_speed_rad_s > definition.limiter_trigger_speed_rad_s:
		last_stroke_outcome = &"limiter_clang"
		rejected_stroke_count += 1
	elif side == last_crank_side:
		last_stroke_outcome = &"repeated_side"
		rejected_stroke_count += 1
	elif last_crank_side == CRANK_NONE or interval_s > definition.correct_stroke_max_interval_s:
		angular_speed_rad_s = minf(
			angular_speed_rad_s + definition.late_stroke_impulse_rad_s,
			definition.maximum_speed_rad_s
		)
		last_stroke_outcome = &"starter"
		late_stroke_count += 1
	elif interval_s < definition.correct_stroke_min_interval_s:
		last_stroke_outcome = &"too_fast"
		rejected_stroke_count += 1
	else:
		angular_speed_rad_s = minf(
			angular_speed_rad_s + definition.correct_stroke_impulse_rad_s,
			definition.maximum_speed_rad_s
		)
		last_stroke_outcome = &"correct"
		correct_stroke_count += 1

	last_crank_side = side
	last_crank_time_s = simulation_time_s
	return last_stroke_outcome


func toggle_weight_grab() -> bool:
	assert(definition != null, "RunningBalanceModel requires a definition")
	if run_state != RunState.ACTIVE:
		return false

	if weight_state == WeightState.CARRIED:
		_release_counterweight()
		return true
	if weight_state == WeightState.SOCKET:
		last_weight_outcome = &"socket_requires_eject"
		return false

	var weight_world: Vector2 = counterweight_world_position()
	if p2_world_position.distance_to(weight_world) > definition.pickup_distance_m:
		last_weight_outcome = &"too_far"
		return false

	weight_state = WeightState.CARRIED
	carrier_peer = 2
	weight_socket = -1
	last_weight_outcome = &"grabbed"
	weight_action_serial += 1
	return true


func eject_weight_from_socket(direction: int = 0) -> bool:
	assert(definition != null, "RunningBalanceModel requires a definition")
	if run_state != RunState.ACTIVE or weight_state != WeightState.SOCKET:
		return false
	var socket_world: Vector2 = socket_world_position(weight_socket)
	if p2_world_position.distance_to(socket_world) > definition.pickup_distance_m:
		last_weight_outcome = &"too_far"
		return false

	var radial_inward: Vector2 = -socket_world.normalized()
	if radial_inward.is_zero_approx():
		radial_inward = Vector2(0.0, -1.0)
	var tangent: Vector2 = Vector2(-socket_world.y, socket_world.x).normalized()
	p2_world_position = (
		socket_world
		+ radial_inward * definition.socket_eject_distance_m
		+ tangent * float(clampi(direction, -1, 1)) * definition.socket_eject_distance_m
	)
	weight_state = WeightState.CARRIED
	carrier_peer = 2
	ejection_side = clampi(direction, -1, 1)
	weight_socket = -1
	last_weight_outcome = &"ejected"
	weight_action_serial += 1
	return true


func force_active_for_test() -> void:
	begin_active()


func begin_active() -> void:
	assert(definition != null, "RunningBalanceModel requires a definition")
	run_state = RunState.ACTIVE
	state_time_s = 0.0


func socket_local_position(socket_index: int) -> Vector2:
	assert(definition != null, "RunningBalanceModel requires a definition")
	var safe_index: int = _positive_modulo(
		socket_index,
		RunningBalanceDefinition.SOCKET_COUNT
	)
	var angle_rad: float = (
		float(safe_index) * TAU / float(RunningBalanceDefinition.SOCKET_COUNT)
	)
	return Vector2(cos(angle_rad), sin(angle_rad)) * definition.socket_radius_m


func socket_world_position(socket_index: int) -> Vector2:
	return socket_local_position(socket_index).rotated(rotation_phase_rad)


func counterweight_world_position() -> Vector2:
	match weight_state:
		WeightState.RACK:
			return Vector2.ZERO
		WeightState.CARRIED:
			return p2_world_position
		WeightState.SOCKET:
			return socket_world_position(weight_socket)
		WeightState.FREE:
			return counterweight_free_local_position.rotated(rotation_phase_rad)
	return Vector2.ZERO


func counterweight_local_position() -> Vector2:
	match weight_state:
		WeightState.RACK:
			return Vector2.ZERO
		WeightState.CARRIED:
			return p2_world_position.rotated(-rotation_phase_rad)
		WeightState.SOCKET:
			return socket_local_position(weight_socket)
		WeightState.FREE:
			return counterweight_free_local_position
	return Vector2.ZERO


func weight_balance_vector() -> Vector2:
	if weight_state != WeightState.SOCKET:
		return Vector2.ZERO
	return socket_local_position(weight_socket).normalized() * definition.counterweight_strength


func player_local_position() -> Vector2:
	return p2_local_position


func player_balance_vector() -> Vector2:
	assert(definition != null, "RunningBalanceModel requires a definition")
	var local_position: Vector2 = player_local_position()
	var radial_distance: float = local_position.length()
	if is_zero_approx(radial_distance):
		return Vector2.ZERO
	var radial_fraction: float = clampf(
		radial_distance / definition.socket_radius_m,
		0.0,
		1.0
	)
	return (
		local_position.normalized()
		* definition.player_radial_influence
		* radial_fraction
	)


func imbalance_vector() -> Vector2:
	return fault_vector + weight_balance_vector() + player_balance_vector()


func imbalance_magnitude() -> float:
	return imbalance_vector().length()


func tilt_degrees() -> float:
	assert(definition != null, "RunningBalanceModel requires a definition")
	var speed_factor: float = smoothstep(
		definition.tilt_visible_speed_min_rad_s,
		definition.tilt_full_speed_rad_s,
		angular_speed_rad_s
	)
	return minf(
		definition.tilt_degrees_per_imbalance * imbalance_magnitude() * speed_factor,
		definition.maximum_tilt_degrees
	)


func is_in_diagnostic_band() -> bool:
	assert(definition != null, "RunningBalanceModel requires a definition")
	return (
		angular_speed_rad_s >= definition.work_speed_min_rad_s
		and angular_speed_rad_s <= definition.work_speed_max_rad_s
	)


func is_balanced() -> bool:
	assert(definition != null, "RunningBalanceModel requires a definition")
	return imbalance_magnitude() <= definition.maximum_balanced_imbalance


func is_complete() -> bool:
	return run_state == RunState.COMPLETE


func snapshot() -> Dictionary:
	return {
		"prototype": &"running_balance",
		"run_state": RunState.keys()[run_state],
		"run_state_id": int(run_state),
		"attempt_seed": attempt_seed,
		"fault_sector": fault_sector,
		"fault_strength": fault_strength,
		"simulation_time_s": simulation_time_s,
		"state_time_s": state_time_s,
		"rotation_phase_rad": rotation_phase_rad,
		"total_rotation_rad": total_rotation_rad,
		"angular_speed_rad_s": angular_speed_rad_s,
		"brake_held": brake_held,
		"ratchet_enabled": ratchet_enabled,
		"ratchet_remaining_s": ratchet_remaining_s,
		"ratchet_locked_speed_rad_s": ratchet_locked_speed_rad_s,
		"ratchet_toggle_count": ratchet_toggle_count,
		"limiter_active": limiter_active,
		"stable_time_s": stable_time_s,
		"work_speed": is_in_diagnostic_band(),
		"balanced": is_balanced(),
		"imbalance": imbalance_magnitude(),
		"imbalance_vector": imbalance_vector(),
		"fault_vector": fault_vector,
		"weight_vector": weight_balance_vector(),
		"player_vector": player_balance_vector(),
		"weight_state": WeightState.keys()[weight_state],
		"weight_state_id": int(weight_state),
		"weight_socket": weight_socket,
		"weight_world_position": counterweight_world_position(),
		"p2_world_position": p2_world_position,
		"p2_local_position": p2_local_position,
		"last_stroke_outcome": last_stroke_outcome,
		"stroke_serial": stroke_serial,
		"correct_strokes": correct_stroke_count,
		"late_strokes": late_stroke_count,
		"rejected_strokes": rejected_stroke_count,
		"last_weight_outcome": last_weight_outcome,
		"weight_action_serial": weight_action_serial,
		"wrong_socket_count": wrong_socket_count,
		"wrong_socket_tap_serial": wrong_socket_tap_serial,
		"thump_serial": thump_serial,
		"tilt_degrees": tilt_degrees(),
		"tilt_direction_rad": imbalance_vector().angle(),
		"complete": is_complete(),
	}


func _simulate_intro(delta: float) -> void:
	angular_speed_rad_s = definition.intro_speed_rad_s
	_advance_rotation(delta)
	if state_time_s >= definition.intro_duration_s:
		run_state = RunState.ACTIVE
		state_time_s = 0.0


func _simulate_active(
	delta: float,
	crank_stroke_side: int,
	brake_is_held: bool,
	p2_input_axis: Vector2,
	p2_grab_drop_pressed: bool,
	p2_sprint_held: bool,
	p2_aux_left_pressed: bool,
	p2_aux_right_pressed: bool
) -> void:
	_simulate_p2_movement(delta, p2_input_axis, p2_sprint_held)
	if p2_aux_left_pressed:
		eject_weight_from_socket(-1)
	elif p2_aux_right_pressed:
		eject_weight_from_socket(1)
	if p2_grab_drop_pressed:
		toggle_weight_grab()

	if crank_stroke_side != CRANK_NONE:
		apply_crank_stroke(crank_stroke_side)
	brake_held = brake_is_held
	if ratchet_enabled:
		ratchet_remaining_s = maxf(ratchet_remaining_s - delta, 0.0)
		if is_zero_approx(ratchet_remaining_s):
			ratchet_enabled = false

	if angular_speed_rad_s > definition.limiter_trigger_speed_rad_s and not limiter_active:
		limiter_active = true
		limiter_activation_count += 1
		if is_zero_approx(limiter_whistle_cooldown_remaining_s):
			limiter_whistle_cooldown_remaining_s = definition.limiter_whistle_cooldown_s
	if limiter_active:
		ratchet_enabled = false
		ratchet_remaining_s = 0.0
		angular_speed_rad_s = move_toward(
			angular_speed_rad_s,
			0.0,
			definition.limiter_deceleration_rad_s2 * delta
		)
		if angular_speed_rad_s <= definition.limiter_release_speed_rad_s:
			limiter_active = false
	elif brake_held:
		ratchet_enabled = false
		ratchet_remaining_s = 0.0
		angular_speed_rad_s = move_toward(
			angular_speed_rad_s,
			0.0,
			definition.brake_deceleration_rad_s2 * delta
		)
	elif ratchet_enabled:
		angular_speed_rad_s = minf(
			ratchet_locked_speed_rad_s,
			definition.maximum_speed_rad_s
		)
	else:
		angular_speed_rad_s = move_toward(
			angular_speed_rad_s,
			0.0,
			definition.passive_drag_rad_s2 * delta
		)
	angular_speed_rad_s = clampf(
		angular_speed_rad_s,
		0.0,
		definition.maximum_speed_rad_s
	)
	_advance_rotation(delta)

	if is_in_diagnostic_band() and is_balanced():
		stable_time_s += delta
	else:
		stable_time_s = 0.0
	if stable_time_s >= definition.required_stable_time_s:
		run_state = RunState.SUCCESS_TEST
		state_time_s = 0.0
		success_start_speed_rad_s = angular_speed_rad_s
		brake_held = false
		limiter_active = false
		carrier_peer = 0
		if weight_state == WeightState.CARRIED:
			counterweight_free_local_position = p2_world_position.rotated(-rotation_phase_rad)
			weight_state = WeightState.FREE
			last_weight_outcome = &"clutch_release"
			weight_action_serial += 1


func _simulate_success_test(delta: float) -> void:
	var acceleration_duration: float = definition.success_acceleration_duration_s
	if state_time_s <= acceleration_duration:
		var alpha: float = clampf(state_time_s / acceleration_duration, 0.0, 1.0)
		angular_speed_rad_s = lerpf(
			success_start_speed_rad_s,
			definition.success_test_speed_rad_s,
			alpha
		)
	else:
		angular_speed_rad_s = definition.success_test_speed_rad_s
	_advance_rotation(delta)
	if state_time_s >= definition.success_test_duration_s:
		run_state = RunState.COMPLETE
		state_time_s = 0.0


func _simulate_p2_movement(
	delta: float,
	input_axis: Vector2,
	sprint_held: bool
) -> void:
	var safe_axis: Vector2 = input_axis.limit_length(1.0)
	var move_speed: float = definition.player_move_speed_mps
	if sprint_held:
		move_speed *= definition.player_sprint_multiplier
	p2_velocity = safe_axis * move_speed
	p2_local_position += p2_velocity.rotated(-rotation_phase_rad) * delta
	if p2_local_position.length() > definition.player_radial_limit_m:
		p2_local_position = (
			p2_local_position.normalized()
			* definition.player_radial_limit_m
		)


func _toggle_ratchet() -> void:
	ratchet_toggle_count += 1
	if ratchet_enabled:
		ratchet_enabled = false
		ratchet_remaining_s = 0.0
		return
	if angular_speed_rad_s < definition.ratchet_minimum_speed_rad_s:
		return
	ratchet_enabled = true
	ratchet_remaining_s = definition.ratchet_hold_seconds
	ratchet_locked_speed_rad_s = angular_speed_rad_s


func _release_counterweight() -> void:
	var previous_imbalance: float = imbalance_magnitude()
	var nearest_socket: int = -1
	var nearest_distance: float = INF
	var nearest_relative_speed: float = INF
	for socket_index: int in RunningBalanceDefinition.SOCKET_COUNT:
		var socket_world: Vector2 = socket_world_position(socket_index)
		var distance: float = p2_world_position.distance_to(socket_world)
		if distance >= nearest_distance:
			continue
		nearest_socket = socket_index
		nearest_distance = distance
		var player_platform_velocity: Vector2 = Vector2(
			-p2_world_position.y,
			p2_world_position.x
		) * angular_speed_rad_s
		var player_world_velocity: Vector2 = p2_velocity + player_platform_velocity
		var socket_velocity: Vector2 = Vector2(
			-socket_world.y,
			socket_world.x
		) * angular_speed_rad_s
		nearest_relative_speed = (player_world_velocity - socket_velocity).length()

	carrier_peer = 0
	if (
		nearest_socket >= 0
		and nearest_distance <= definition.socket_snap_distance_m
		and nearest_relative_speed <= definition.maximum_socket_release_speed_mps
	):
		weight_state = WeightState.SOCKET
		weight_socket = nearest_socket
		last_weight_outcome = &"socketed"
		var resulting_imbalance: float = imbalance_magnitude()
		if (
			resulting_imbalance
			>= previous_imbalance + definition.wrong_socket_extra_imbalance
		):
			wrong_socket_count += 1
			wrong_socket_taps_remaining = 2
			wrong_socket_next_tap_s = simulation_time_s
			last_weight_outcome = &"wrong_socket_worse"
	else:
		weight_state = WeightState.FREE
		weight_socket = -1
		counterweight_free_local_position = p2_world_position.rotated(
			-rotation_phase_rad
		)
		last_weight_outcome = &"free_drop"
	weight_action_serial += 1


func _update_wrong_socket_taps() -> void:
	if (
		wrong_socket_taps_remaining <= 0
		or simulation_time_s + 0.00001 < wrong_socket_next_tap_s
	):
		return
	wrong_socket_tap_serial += 1
	wrong_socket_taps_remaining -= 1
	wrong_socket_next_tap_s += definition.wrong_socket_second_tap_delay_s


func _update_tokens(delta: float) -> void:
	var imbalance: Vector2 = imbalance_vector()
	var current_tilt: float = tilt_degrees()
	for token_index: int in token_positions.size():
		var token_position: Vector2 = token_positions[token_index]
		if (
			current_tilt > definition.token_slide_tilt_threshold_degrees
			and not imbalance.is_zero_approx()
		):
			token_position += (
				imbalance.normalized()
				* definition.token_slide_speed_mps
				* delta
			)
		else:
			token_position = token_position.move_toward(
				_token_origins[token_index],
				definition.token_return_friction_per_s * delta
			)
		var maximum_token_radius: float = definition.disk_diameter_m * 0.43
		if token_position.length() > maximum_token_radius:
			token_position = token_position.normalized() * maximum_token_radius
		token_positions[token_index] = token_position


func _update_thump() -> void:
	var current_cycle: int = _thump_cycle()
	if current_cycle != _previous_thump_cycle:
		thump_serial += absi(current_cycle - _previous_thump_cycle)
		_previous_thump_cycle = current_cycle


func _thump_cycle() -> int:
	var fault_angle: float = fault_vector.angle()
	var service_mark_angle: float = PI * 0.5
	return floori(
		(total_rotation_rad + fault_angle - service_mark_angle) / TAU
	)


func _advance_rotation(delta: float) -> void:
	total_rotation_rad += angular_speed_rad_s * delta
	rotation_phase_rad = fposmod(total_rotation_rad, TAU)


func _positive_modulo(value: int, divisor: int) -> int:
	var result: int = value % divisor
	if result < 0:
		result += divisor
	return result
