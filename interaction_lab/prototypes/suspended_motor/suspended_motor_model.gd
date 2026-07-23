class_name SuspendedMotorModel
extends RefCounted

var definition: SuspendedMotorDefinition

var trolley_x: float = -1.22
var trolley_velocity: float = 0.0
var cable_length: float = 0.82
var cable_velocity: float = 0.0
var sway_offset: Vector2 = Vector2.ZERO
var sway_velocity: Vector2 = Vector2.ZERO
var yaw_degrees: float = 28.0
var yaw_velocity: float = 0.0
var tether_enabled: bool = false
var tether_taut: bool = false
var guide_gripped: bool = false
var brace_active: bool = false
var complete: bool = false
var success_hold: float = 0.0
var collision_count: int = 0
var jaw_rejection_count: int = 0
var last_event: StringName = &"reset"
var event_revision: int = 0
var contact_cooldown: float = 0.0
var target_position: Vector3 = Vector3(1.02, 1.03, 0.0)
var tether_anchor_xz: Vector2 = Vector2(-0.65, -1.25)


func _init(custom_definition: SuspendedMotorDefinition = null) -> void:
	definition = (
		custom_definition
		if custom_definition != null
		else SuspendedMotorDefinition.new()
	)


func reset(seed: int) -> void:
	var random: RandomNumberGenerator = RandomNumberGenerator.new()
	random.seed = seed
	trolley_x = -1.22
	trolley_velocity = 0.0
	cable_length = 0.82
	cable_velocity = 0.0
	sway_offset = Vector2(random.randf_range(-0.05, 0.05), random.randf_range(-0.04, 0.04))
	sway_velocity = Vector2.ZERO
	yaw_degrees = random.randf_range(24.0, 34.0) * (-1.0 if seed % 2 == 0 else 1.0)
	yaw_velocity = 0.0
	tether_enabled = false
	tether_taut = false
	guide_gripped = false
	brace_active = false
	complete = false
	success_hold = 0.0
	collision_count = 0
	jaw_rejection_count = 0
	last_event = &"reset"
	event_revision = 0
	contact_cooldown = 0.0


func simulate(delta: float, input_frame: InteractionLabInputFrame) -> void:
	if complete:
		return
	var safe_delta: float = minf(delta, 1.0 / 30.0)
	contact_cooldown = maxf(0.0, contact_cooldown - safe_delta)
	if input_frame.fixture_pressed:
		tether_enabled = not tether_enabled
		_raise_event(&"tether_on" if tether_enabled else &"tether_off")

	var damper_active: bool = input_frame.mouse_secondary_held
	guide_gripped = input_frame.p2_primary_held
	brace_active = guide_gripped and input_frame.p2_secondary_held
	var speed_cap: float = (
		definition.damped_speed
		if damper_active
		else definition.maximum_trolley_speed
	)
	var old_trolley_velocity: float = trolley_velocity
	if input_frame.mouse_primary_held and absf(input_frame.mouse_delta.x) > 0.01:
		var requested_trolley_velocity: float = (
			input_frame.mouse_delta.x * 0.011 / maxf(safe_delta, 0.0001)
		)
		trolley_velocity = clampf(requested_trolley_velocity, -speed_cap, speed_cap)
	else:
		trolley_velocity = move_toward(
			trolley_velocity,
			0.0,
			(2.8 if damper_active else 1.1) * safe_delta
		)

	var cable_speed_cap: float = (
		definition.damped_speed
		if damper_active
		else definition.maximum_cable_speed
	)
	if input_frame.mouse_primary_held and absf(input_frame.mouse_delta.y) > 0.01:
		var requested_cable_velocity: float = (
			input_frame.mouse_delta.y * 0.009 / maxf(safe_delta, 0.0001)
		)
		cable_velocity = clampf(
			requested_cable_velocity,
			-cable_speed_cap,
			cable_speed_cap
		)
	else:
		cable_velocity = move_toward(
			cable_velocity,
			0.0,
			(2.4 if damper_active else 1.0) * safe_delta
		)

	trolley_x = clampf(
		trolley_x + trolley_velocity * safe_delta,
		-definition.rail_half_length,
		definition.rail_half_length
	)
	cable_length = clampf(
		cable_length + cable_velocity * safe_delta,
		definition.minimum_cable_length,
		definition.maximum_cable_length
	)
	if is_equal_approx(absf(trolley_x), definition.rail_half_length):
		trolley_velocity = 0.0
	if (
		is_equal_approx(cable_length, definition.minimum_cable_length)
		or is_equal_approx(cable_length, definition.maximum_cable_length)
	):
		cable_velocity = 0.0

	var trolley_acceleration: float = (
		(trolley_velocity - old_trolley_velocity) / maxf(safe_delta, 0.0001)
	)
	var pendulum_acceleration: Vector2 = (
		-sway_offset * (9.81 / maxf(cable_length, 0.1))
		- Vector2(trolley_acceleration, 0.0)
		+ Vector2(0.0, definition.lateral_drift_acceleration)
	)
	if guide_gripped and not brace_active:
		pendulum_acceleration += Vector2(
			input_frame.p2_axis.x,
			input_frame.p2_axis.y
		) * definition.guide_acceleration
	var damping: float = 0.36
	if brace_active:
		damping += definition.brace_damping
	if damper_active:
		damping += 1.8
	if tether_enabled:
		damping += 2.5
		var horizontal_position: Vector2 = Vector2(
			trolley_x + sway_offset.x,
			sway_offset.y
		)
		var anchor_delta: Vector2 = tether_anchor_xz - horizontal_position
		var anchor_distance: float = anchor_delta.length()
		tether_taut = anchor_distance > definition.tether_rest_length
		if tether_taut:
			pendulum_acceleration += (
				anchor_delta.normalized()
				* (anchor_distance - definition.tether_rest_length)
				* definition.tether_spring_acceleration
			)
	else:
		tether_taut = false
	sway_velocity += pendulum_acceleration * safe_delta
	sway_velocity *= exp(-damping * safe_delta)
	sway_velocity = sway_velocity.limit_length(definition.maximum_module_speed)
	sway_offset += sway_velocity * safe_delta
	var maximum_offset: float = (
		sin(deg_to_rad(definition.maximum_cable_angle_degrees)) * cable_length
	)
	if sway_offset.length() > maximum_offset:
		var normal: Vector2 = sway_offset.normalized()
		sway_offset = normal * maximum_offset
		var outward_speed: float = sway_velocity.dot(normal)
		if outward_speed > 0.0:
			sway_velocity -= normal * outward_speed

	var yaw_input: float = (
		float(input_frame.p2_aux_right_held)
		- float(input_frame.p2_aux_left_held)
	)
	if guide_gripped and not brace_active:
		yaw_velocity += yaw_input * 135.0 * safe_delta
	yaw_velocity *= exp(-(5.0 if brace_active else 1.8) * safe_delta)
	yaw_velocity = clampf(yaw_velocity, -100.0, 100.0)
	yaw_degrees = wrapf(yaw_degrees + yaw_velocity * safe_delta, -180.0, 180.0)

	_resolve_bumper()
	_resolve_jaws()
	_update_success(safe_delta)


func motor_position() -> Vector3:
	var horizontal_offset: float = minf(sway_offset.length(), cable_length * 0.999)
	var vertical_drop: float = sqrt(
		maxf(cable_length * cable_length - horizontal_offset * horizontal_offset, 0.0)
	)
	return Vector3(
		trolley_x + sway_offset.x,
		definition.rail_height - vertical_drop,
		sway_offset.y
	)


func motor_speed() -> float:
	var vertical_speed: float = absf(cable_velocity)
	return Vector3(
		trolley_velocity + sway_velocity.x,
		vertical_speed,
		sway_velocity.y
	).length()


func position_error() -> float:
	return motor_position().distance_to(target_position)


func normalized_snapshot() -> Dictionary:
	return {
		"trolley_x": snappedf(trolley_x, 0.0001),
		"trolley_velocity": snappedf(trolley_velocity, 0.0001),
		"cable_length": snappedf(cable_length, 0.0001),
		"cable_velocity": snappedf(cable_velocity, 0.0001),
		"sway_offset": Vector2(snappedf(sway_offset.x, 0.0001), snappedf(sway_offset.y, 0.0001)),
		"sway_velocity": Vector2(snappedf(sway_velocity.x, 0.0001), snappedf(sway_velocity.y, 0.0001)),
		"yaw_degrees": snappedf(yaw_degrees, 0.01),
		"yaw_velocity": snappedf(yaw_velocity, 0.01),
		"motor_position": _snapped_vector3(motor_position()),
		"motor_speed": snappedf(motor_speed(), 0.0001),
		"position_error": snappedf(position_error(), 0.0001),
		"tether_enabled": tether_enabled,
		"tether_taut": tether_taut,
		"guide_gripped": guide_gripped,
		"brace_active": brace_active,
		"success_hold": snappedf(success_hold, 0.0001),
		"complete": complete,
		"collision_count": collision_count,
		"jaw_rejection_count": jaw_rejection_count,
		"last_event": last_event,
		"event_revision": event_revision,
	}


func _resolve_bumper() -> void:
	var position: Vector3 = motor_position()
	var bumper_height_matches: bool = absf(position.y - 1.16) <= 0.58
	var bumper_depth_matches: bool = absf(position.z) <= 0.58
	if not bumper_height_matches or not bumper_depth_matches:
		return
	var crossed_right_bumper: bool = position.x > 1.48 and (
		trolley_velocity + sway_velocity.x
	) > 0.15
	var crossed_left_bumper: bool = position.x < -1.48 and (
		trolley_velocity + sway_velocity.x
	) < -0.15
	if not crossed_right_bumper and not crossed_left_bumper:
		return
	var normal_x: float = -1.0 if crossed_right_bumper else 1.0
	sway_offset.x += normal_x * minf(absf(position.x) - 1.48, 0.18)
	sway_velocity.x = absf(sway_velocity.x + trolley_velocity) * normal_x * (
		definition.bumper_restitution
	)
	trolley_velocity *= -definition.bumper_restitution
	collision_count += 1
	success_hold = 0.0
	_raise_event(&"bumper_hit")


func _resolve_jaws() -> void:
	if contact_cooldown > 0.0:
		return
	var error: float = position_error()
	if error > definition.position_tolerance:
		return
	if absf(yaw_degrees) <= definition.yaw_tolerance_degrees:
		return
	var away: Vector2 = Vector2(
		motor_position().x - target_position.x,
		motor_position().z - target_position.z
	).normalized()
	if away.is_zero_approx():
		away = Vector2.LEFT
	sway_offset += away * 0.25
	sway_velocity += away * 0.48
	jaw_rejection_count += 1
	success_hold = 0.0
	contact_cooldown = 0.55
	_raise_event(&"jaw_reject")


func _update_success(delta: float) -> void:
	var aligned: bool = (
		position_error() <= definition.position_tolerance
		and absf(yaw_degrees) <= definition.yaw_tolerance_degrees
		and motor_speed() <= definition.speed_tolerance
	)
	if aligned:
		success_hold += delta
		if success_hold >= definition.success_hold_seconds:
			complete = true
			_raise_event(&"complete")
	else:
		success_hold = maxf(0.0, success_hold - delta * 2.0)


func _raise_event(event_id: StringName) -> void:
	last_event = event_id
	event_revision += 1


func _snapped_vector3(value: Vector3) -> Vector3:
	return Vector3(
		snappedf(value.x, 0.0001),
		snappedf(value.y, 0.0001),
		snappedf(value.z, 0.0001)
	)
