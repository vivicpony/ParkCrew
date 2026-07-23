class_name UtilityCartMotionModel
extends RefCounted


var definition: UtilityCartDefinition
var speed_mps: float = 0.0


func configure(value: UtilityCartDefinition) -> void:
	definition = value
	reset()


func reset() -> void:
	speed_mps = 0.0


func step(
	throttle: float,
	service_brake: bool,
	emergency_brake: bool,
	forward_speed_limit_mps: float,
	delta: float
) -> float:
	assert(definition != null, "UtilityCartMotionModel requires a definition")
	var safe_delta: float = maxf(delta, 0.0)
	var safe_forward_limit: float = maxf(forward_speed_limit_mps, 0.0)
	var clamped_throttle: float = clampf(throttle, -1.0, 1.0)
	if absf(clamped_throttle) < definition.throttle_deadzone:
		clamped_throttle = 0.0

	if emergency_brake:
		speed_mps = move_toward(
			speed_mps,
			0.0,
			definition.emergency_brake_mps2 * safe_delta
		)
	elif service_brake:
		speed_mps = move_toward(
			speed_mps,
			0.0,
			definition.service_brake_mps2 * safe_delta
		)
	elif clamped_throttle > 0.0:
		if speed_mps < 0.0:
			speed_mps = move_toward(
				speed_mps,
				0.0,
				definition.service_brake_mps2 * safe_delta
			)
		else:
			speed_mps = move_toward(
				speed_mps,
				clamped_throttle * safe_forward_limit,
				definition.acceleration_mps2 * safe_delta
			)
	elif clamped_throttle < 0.0:
		if speed_mps > 0.0:
			speed_mps = move_toward(
				speed_mps,
				0.0,
				definition.service_brake_mps2 * safe_delta
			)
		else:
			speed_mps = move_toward(
				speed_mps,
				clamped_throttle * definition.reverse_max_speed_mps,
				definition.acceleration_mps2 * safe_delta
			)
	else:
		speed_mps = move_toward(
			speed_mps,
			0.0,
			definition.coast_deceleration_mps2 * safe_delta
		)

	speed_mps = clampf(
		speed_mps,
		-definition.reverse_max_speed_mps,
		safe_forward_limit
	)
	return speed_mps


func steering_delta_rad(steering: float, delta: float) -> float:
	assert(definition != null, "UtilityCartMotionModel requires a definition")
	var clamped_steering: float = clampf(steering, -1.0, 1.0)
	if (
		absf(clamped_steering) < definition.steering_deadzone
		or is_zero_approx(speed_mps)
	):
		return 0.0
	var travel_direction: float = 1.0 if speed_mps > 0.0 else -1.0
	var angular_speed_rad_s: float = absf(speed_mps) / definition.turning_radius_m
	return -clamped_steering * travel_direction * angular_speed_rad_s * maxf(delta, 0.0)


func synchronize_speed(value: float, forward_speed_limit_mps: float) -> void:
	assert(definition != null, "UtilityCartMotionModel requires a definition")
	speed_mps = clampf(
		value,
		-definition.reverse_max_speed_mps,
		maxf(forward_speed_limit_mps, 0.0)
	)
