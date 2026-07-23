class_name LivingBeltModel
extends RefCounted

const DRIVE_INDEX: int = 0
const IDLER_INDEX: int = 1
const TENSIONER_INDEX: int = 2
const GRIP_A_INDEX: int = 19
const GRIP_B_INDEX: int = 23

var definition: LivingBeltDefinition
var positions: PackedVector2Array = PackedVector2Array()
var previous_positions: PackedVector2Array = PackedVector2Array()
var rest_lengths: PackedFloat32Array = PackedFloat32Array()
var pulley_centers: PackedVector2Array = PackedVector2Array()
var pulley_radii: PackedFloat32Array = PackedFloat32Array()

var grip_a_target: Vector2 = Vector2.ZERO
var grip_b_target: Vector2 = Vector2.ZERO
var grip_a_engaged: bool = false
var grip_b_engaged: bool = false
var grip_a_latched: bool = true
var grip_b_latched: bool = true
var clamp_position: Vector2 = Vector2.ZERO
var clamp_enabled: bool = false
var tensioner_y: float = -0.78
var tensioner_handle_angle_degrees: float = 46.0
var tensioner_speed_degrees: float = 0.0
var coverage_degrees: PackedFloat32Array = PackedFloat32Array([0.0, 0.0, 0.0])
var tension: float = 0.0
var success_hold: float = 0.0
var over_tension_hold: float = 0.0
var complete: bool = false
var slip_count: int = 0
var last_event: StringName = &"reset"
var event_revision: int = 0
var last_slip_node: int = -1
var last_slip_pulley: int = -1
var last_constraint_load: float = 0.0
var grip_a_controlled: bool = false
var grip_b_controlled: bool = false


func _init(custom_definition: LivingBeltDefinition = null) -> void:
	definition = custom_definition if custom_definition != null else LivingBeltDefinition.new()


func reset(seed: int) -> void:
	pulley_centers = PackedVector2Array([
		Vector2(-0.92, 0.35),
		Vector2(1.15, 0.42),
		Vector2(0.12, -0.82),
	])
	pulley_radii = PackedFloat32Array([0.67, 0.40, 0.27])
	tensioner_y = pulley_centers[TENSIONER_INDEX].y
	tensioner_handle_angle_degrees = 46.0
	tensioner_speed_degrees = 0.0
	clamp_enabled = false
	grip_a_engaged = false
	grip_b_engaged = false
	grip_a_latched = true
	grip_b_latched = true
	complete = false
	success_hold = 0.0
	over_tension_hold = 0.0
	slip_count = 0
	last_event = &"reset"
	event_revision = 0
	last_slip_node = -1
	last_slip_pulley = -1

	var route: PackedVector2Array = _build_seated_route()
	positions = route.duplicate()
	previous_positions = route.duplicate()
	rest_lengths.resize(LivingBeltDefinition.NODE_COUNT)
	for index: int in range(LivingBeltDefinition.NODE_COUNT):
		rest_lengths[index] = positions[index].distance_to(
			positions[(index + 1) % LivingBeltDefinition.NODE_COUNT]
		)

	var random: RandomNumberGenerator = RandomNumberGenerator.new()
	random.seed = seed
	var fault_offset: Vector2 = Vector2(-0.34, 0.04 + random.randf_range(-0.035, 0.035))
	for index: int in [18, 19, 20, 21, 22, 23, 0]:
		var distance_from_middle: float = absf(float(index if index >= 18 else 24) - 21.0)
		var falloff: float = 1.0 - distance_from_middle * 0.055
		positions[index] += fault_offset * falloff
		previous_positions[index] = positions[index]
	grip_a_target = positions[GRIP_A_INDEX]
	grip_b_target = positions[GRIP_B_INDEX]
	clamp_position = grip_b_target
	_update_measurements()


func simulate(delta: float, input_frame: InteractionLabInputFrame) -> void:
	if complete:
		return
	var safe_delta: float = minf(delta, 1.0 / 30.0)
	if input_frame.fixture_pressed:
		clamp_enabled = not clamp_enabled
		clamp_position = positions[GRIP_B_INDEX]
		_raise_event(&"clamp_on" if clamp_enabled else &"clamp_off")

	var grip_a_held: bool = input_frame.mouse_primary_held
	var grip_b_held: bool = input_frame.p2_primary_held or clamp_enabled
	grip_a_controlled = grip_a_held
	grip_b_controlled = grip_b_held
	if input_frame.mouse_primary_pressed:
		grip_a_target = positions[GRIP_A_INDEX]
		grip_a_latched = false
		_raise_event(&"grip_a_released")
	if input_frame.p2_primary_pressed:
		grip_b_target = positions[GRIP_B_INDEX]
		grip_b_latched = false
		_raise_event(&"grip_b_released")

	if grip_a_held and not input_frame.mouse_secondary_held:
		if input_frame.mouse_delta.length_squared() > 0.04:
			grip_a_engaged = true
		grip_a_target += Vector2(
			input_frame.mouse_delta.x,
			-input_frame.mouse_delta.y
		) * definition.mouse_drag_scale
	if input_frame.p2_primary_held:
		if input_frame.p2_axis.length_squared() > 0.0025:
			grip_b_engaged = true
		grip_b_target += Vector2(input_frame.p2_axis.x, -input_frame.p2_axis.y) * (
			definition.keyboard_drag_speed * safe_delta
		)
	elif clamp_enabled:
		grip_b_target = clamp_position
	grip_a_target = _clamp_to_workspace(grip_a_target)
	grip_b_target = _clamp_to_workspace(grip_b_target)

	var old_tensioner_y: float = tensioner_y
	if input_frame.mouse_secondary_held:
		tensioner_y = clampf(
			tensioner_y - input_frame.mouse_delta.y * definition.mouse_drag_scale * 0.72,
			-1.23,
			-0.48
		)
	tensioner_speed_degrees = (
		(tensioner_y - old_tensioner_y) / maxf(safe_delta, 0.0001) * 195.0
	)
	tensioner_handle_angle_degrees = remap(tensioner_y, -0.48, -1.23, 25.0, 112.0)
	pulley_centers[TENSIONER_INDEX] = Vector2(pulley_centers[TENSIONER_INDEX].x, tensioner_y)

	var pin_grip_a: bool = grip_a_held or grip_a_latched
	var pin_grip_b: bool = grip_b_held or grip_b_latched
	_integrate(safe_delta, pin_grip_a, pin_grip_b)
	_solve_constraints(pin_grip_a, pin_grip_b)
	_update_measurements()
	_update_outcomes(safe_delta)


func normalized_snapshot() -> Dictionary:
	var packed_positions: Array[Vector2] = []
	for position: Vector2 in positions:
		packed_positions.append(Vector2(snappedf(position.x, 0.0001), snappedf(position.y, 0.0001)))
	return {
		"positions": packed_positions,
		"coverage_degrees": [
			snappedf(coverage_degrees[DRIVE_INDEX], 0.01),
			snappedf(coverage_degrees[IDLER_INDEX], 0.01),
			snappedf(coverage_degrees[TENSIONER_INDEX], 0.01),
		],
		"tension": snappedf(tension, 0.0001),
		"tensioner_y": snappedf(tensioner_y, 0.0001),
		"grip_a_engaged": grip_a_engaged,
		"grip_b_engaged": grip_b_engaged,
		"grip_a_latched": grip_a_latched,
		"grip_b_latched": grip_b_latched,
		"clamp_enabled": clamp_enabled,
		"success_hold": snappedf(success_hold, 0.0001),
		"complete": complete,
		"slip_count": slip_count,
		"last_event": last_event,
		"event_revision": event_revision,
		"last_slip_node": last_slip_node,
		"last_slip_pulley": last_slip_pulley,
	}


func _build_seated_route() -> PackedVector2Array:
	var route: PackedVector2Array = PackedVector2Array()
	route.append(_point_on_pulley(DRIVE_INDEX, 45.0))
	_append_link_points(
		route,
		_point_on_pulley(DRIVE_INDEX, 45.0),
		_point_on_pulley(IDLER_INDEX, 135.0),
		2
	)
	_append_arc(route, IDLER_INDEX, 135.0, -45.0, 5)
	_append_link_points(
		route,
		_point_on_pulley(IDLER_INDEX, -45.0),
		_point_on_pulley(TENSIONER_INDEX, 45.0),
		1
	)
	_append_arc(route, TENSIONER_INDEX, 45.0, -195.0, 6)
	_append_link_points(
		route,
		_point_on_pulley(TENSIONER_INDEX, 165.0),
		_point_on_pulley(DRIVE_INDEX, 240.0),
		3
	)
	_append_arc_excluding_end(route, DRIVE_INDEX, 240.0, 45.0, 6)
	assert(route.size() == LivingBeltDefinition.NODE_COUNT)
	return route


func _append_arc(
	route: PackedVector2Array,
	pulley_index: int,
	start_degrees: float,
	end_degrees: float,
	sample_count: int
) -> void:
	for sample_index: int in range(sample_count):
		var weight: float = (
			float(sample_index) / float(sample_count - 1)
			if sample_count > 1
			else 0.0
		)
		route.append(_point_on_pulley(pulley_index, lerpf(start_degrees, end_degrees, weight)))


func _append_arc_excluding_end(
	route: PackedVector2Array,
	pulley_index: int,
	start_degrees: float,
	end_degrees: float,
	sample_count: int
) -> void:
	for sample_index: int in range(sample_count):
		var weight: float = float(sample_index) / float(sample_count)
		route.append(_point_on_pulley(pulley_index, lerpf(start_degrees, end_degrees, weight)))


func _append_link_points(
	route: PackedVector2Array,
	start: Vector2,
	end: Vector2,
	intermediate_count: int
) -> void:
	for sample_index: int in range(intermediate_count):
		var weight: float = float(sample_index + 1) / float(intermediate_count + 1)
		route.append(start.lerp(end, weight))


func _point_on_pulley(pulley_index: int, degrees: float) -> Vector2:
	return pulley_centers[pulley_index] + Vector2.from_angle(deg_to_rad(degrees)) * (
		pulley_radii[pulley_index] + definition.belt_radius
	)


func _integrate(delta: float, grip_a_held: bool, grip_b_held: bool) -> void:
	for index: int in range(positions.size()):
		if (index == GRIP_A_INDEX and grip_a_held) or (index == GRIP_B_INDEX and grip_b_held):
			continue
		var position: Vector2 = positions[index]
		var velocity: Vector2 = (position - previous_positions[index]) * definition.verlet_damping
		previous_positions[index] = position
		positions[index] = position + velocity + Vector2.DOWN * definition.gravity * delta * delta


func _solve_constraints(grip_a_held: bool, grip_b_held: bool) -> void:
	last_constraint_load = 0.0
	for _iteration: int in range(definition.constraint_iterations):
		_pin_grips(grip_a_held, grip_b_held)
		for edge_index: int in range(positions.size()):
			var next_index: int = (edge_index + 1) % positions.size()
			var delta: Vector2 = positions[next_index] - positions[edge_index]
			var distance: float = maxf(delta.length(), 0.0001)
			var error: float = distance - rest_lengths[edge_index]
			last_constraint_load += absf(error)
			var correction: Vector2 = delta / distance * error
			var first_pinned: bool = (
				(edge_index == GRIP_A_INDEX and grip_a_held)
				or (edge_index == GRIP_B_INDEX and grip_b_held)
			)
			var second_pinned: bool = (
				(next_index == GRIP_A_INDEX and grip_a_held)
				or (next_index == GRIP_B_INDEX and grip_b_held)
			)
			if first_pinned and not second_pinned:
				positions[next_index] -= correction
			elif second_pinned and not first_pinned:
				positions[edge_index] += correction
			elif not first_pinned and not second_pinned:
				positions[edge_index] += correction * 0.5
				positions[next_index] -= correction * 0.5
		_resolve_pulley_collisions()
	_pin_grips(grip_a_held, grip_b_held)


func _pin_grips(grip_a_held: bool, grip_b_held: bool) -> void:
	if grip_a_held:
		positions[GRIP_A_INDEX] = grip_a_target
		previous_positions[GRIP_A_INDEX] = grip_a_target
	if grip_b_held:
		positions[GRIP_B_INDEX] = grip_b_target
		previous_positions[GRIP_B_INDEX] = grip_b_target


func _resolve_pulley_collisions() -> void:
	for node_index: int in range(positions.size()):
		for pulley_index: int in range(pulley_centers.size()):
			var offset: Vector2 = positions[node_index] - pulley_centers[pulley_index]
			var minimum_distance: float = pulley_radii[pulley_index] + definition.belt_radius
			if offset.length_squared() >= minimum_distance * minimum_distance:
				continue
			var normal: Vector2 = offset.normalized()
			if normal.is_zero_approx():
				normal = Vector2.UP
			positions[node_index] = pulley_centers[pulley_index] + normal * minimum_distance
	for node_index: int in range(positions.size()):
		positions[node_index] = _clamp_to_workspace(positions[node_index])


func _clamp_to_workspace(point: Vector2) -> Vector2:
	return Vector2(
		clampf(point.x, -2.35, 2.35),
		clampf(point.y, -1.62, 1.55)
	)


func _update_measurements() -> void:
	for pulley_index: int in range(pulley_centers.size()):
		coverage_degrees[pulley_index] = _coverage_for_pulley(pulley_index)
	var position_tension: float = remap(tensioner_y, -0.48, -1.23, 0.34, 0.94)
	var solver_tension: float = clampf(
		last_constraint_load
		/ float(definition.constraint_iterations * LivingBeltDefinition.NODE_COUNT)
		* 3.5,
		0.0,
		0.12
	)
	tension = clampf(position_tension + solver_tension, 0.0, 1.2)


func _coverage_for_pulley(pulley_index: int) -> float:
	var contact_distance: float = (
		pulley_radii[pulley_index]
		+ definition.belt_radius
		+ definition.contact_tolerance
	)
	var contacts: Array[bool] = []
	var contact_count: int = 0
	for position: Vector2 in positions:
		var is_contact: bool = (
			position.distance_to(pulley_centers[pulley_index]) <= contact_distance
		)
		contacts.append(is_contact)
		contact_count += 1 if is_contact else 0
	if contact_count < 2:
		return 0.0
	if contact_count == positions.size():
		return 360.0
	var largest_span: float = 0.0
	for start_index: int in range(positions.size()):
		var previous_index: int = (
			start_index - 1
			if start_index > 0
			else positions.size() - 1
		)
		if not contacts[start_index] or contacts[previous_index]:
			continue
		var run_signed_span: float = 0.0
		var run_angular_travel: float = 0.0
		var previous_angle: float = (
			positions[start_index] - pulley_centers[pulley_index]
		).angle()
		for step: int in range(1, positions.size()):
			var node_index: int = (start_index + step) % positions.size()
			if not contacts[node_index]:
				break
			var current_angle: float = (
				positions[node_index] - pulley_centers[pulley_index]
			).angle()
			var angle_step: float = wrapf(
				current_angle - previous_angle,
				-PI,
				PI
			)
			run_signed_span += angle_step
			run_angular_travel += absf(angle_step)
			previous_angle = current_angle
		if run_angular_travel <= TAU + deg_to_rad(8.0):
			largest_span = maxf(largest_span, absf(run_signed_span))
	return clampf(rad_to_deg(largest_span), 0.0, 360.0)


func _update_outcomes(delta: float) -> void:
	var coverage_ok: bool = (
		coverage_degrees[DRIVE_INDEX] >= definition.drive_coverage_degrees
		and coverage_degrees[IDLER_INDEX] >= definition.idler_coverage_degrees
		and coverage_degrees[TENSIONER_INDEX] >= definition.tensioner_coverage_degrees
	)
	var tension_ok: bool = tension >= definition.minimum_tension and tension <= definition.maximum_tension
	if coverage_ok and tension_ok:
		success_hold += delta
		last_event = &"holding_success"
		if success_hold >= definition.success_hold_seconds:
			complete = true
			_raise_event(&"complete")
	else:
		success_hold = maxf(0.0, success_hold - delta * 1.5)

	var dangerous_speed: bool = (
		absf(tensioner_speed_degrees) > 100.0
		and not coverage_ok
	)
	if tension > 0.88 or dangerous_speed:
		over_tension_hold += delta
	else:
		over_tension_hold = maxf(0.0, over_tension_hold - delta * 2.0)
	if over_tension_hold >= definition.over_tension_seconds:
		_trigger_local_slip(grip_a_controlled, grip_b_controlled)


func _trigger_local_slip(grip_a_held: bool, grip_b_held: bool) -> void:
	var thresholds: PackedFloat32Array = PackedFloat32Array([
		definition.drive_coverage_degrees,
		definition.idler_coverage_degrees,
		definition.tensioner_coverage_degrees,
	])
	var selected_pulley: int = -1
	var lowest_ratio: float = INF
	for pulley_index: int in range(pulley_centers.size()):
		var ratio: float = coverage_degrees[pulley_index] / thresholds[pulley_index]
		if ratio < 1.0 and ratio < lowest_ratio:
			selected_pulley = pulley_index
			lowest_ratio = ratio
	if selected_pulley < 0:
		selected_pulley = TENSIONER_INDEX

	var nearest_index: int = -1
	var nearest_distance: float = INF
	for node_index: int in range(positions.size()):
		if (
			(node_index == GRIP_A_INDEX and grip_a_held)
			or (node_index == GRIP_B_INDEX and (grip_b_held or clamp_enabled))
		):
			continue
		var distance: float = positions[node_index].distance_to(pulley_centers[selected_pulley])
		if distance < nearest_distance:
			nearest_distance = distance
			nearest_index = node_index
	if nearest_index < 0:
		return
	var outward: Vector2 = (
		positions[nearest_index] - pulley_centers[selected_pulley]
	).normalized()
	if outward.is_zero_approx():
		outward = Vector2.UP
	positions[nearest_index] = _clamp_to_workspace(
		positions[nearest_index] + outward * 0.28
	)
	previous_positions[nearest_index] = positions[nearest_index] - outward * 0.16
	tensioner_y = -0.48
	pulley_centers[TENSIONER_INDEX].y = tensioner_y
	tensioner_handle_angle_degrees = 25.0
	over_tension_hold = 0.0
	success_hold = 0.0
	slip_count += 1
	last_slip_node = nearest_index
	last_slip_pulley = selected_pulley
	_raise_event(&"local_slip")


func _raise_event(event_id: StringName) -> void:
	last_event = event_id
	event_revision += 1
