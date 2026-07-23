class_name SuspendedMotorPrototype
extends InteractionLabPrototype

const STEEL: Color = Color("7d8994")
const MOTOR_BLUE: Color = Color("3185a8")
const HANDLE_ORANGE: Color = Color("ff9f1c")
const TARGET_GREEN: Color = Color("62db8a")
const WARNING_RED: Color = Color("ef476f")

var model: SuspendedMotorModel = SuspendedMotorModel.new()
var _trolley: MeshInstance3D
var _cable: MeshInstance3D
var _motor_root: Node3D
var _motor_body: MeshInstance3D
var _guide_handles: Array[MeshInstance3D] = []
var _shadow: MeshInstance3D
var _target_marker: MeshInstance3D
var _left_jaw: MeshInstance3D
var _right_jaw: MeshInstance3D
var _tether_line: MeshInstance3D
var _status_label: Label3D
var _bolts: Array[MeshInstance3D] = []
var _bolt_heights: PackedFloat32Array = PackedFloat32Array([0.0, 0.0, 0.0])
var _bolt_velocities: PackedFloat32Array = PackedFloat32Array([0.0, 0.0, 0.0])
var _last_event_revision: int = 0
var _completion_emitted: bool = false
var _observer_metrics_visible: bool = false


func _ready() -> void:
	_build_world()
	reset_prototype(initial_seed)


func prototype_id() -> StringName:
	return &"suspended_motor"


func display_name() -> String:
	return "2 · Подвесной мотор"


func hypothesis() -> String:
	return "Рождает ли управляемая инерция реальные спасения и смешные переговоры?"


func brief_text() -> String:
	return "Посадите подвесной мотор в зелёные губки."


func controls_text() -> String:
	return (
		"Оператор: держать ЛКМ, мышь X — тележка, Y — трос · ПКМ — демпфер\n"
		+ "Напарник: держать Space; +WASD — направлять · +Q/E — разворот · "
		+ "+Shift — упор · F — соло-трос"
	)


func reset_prototype(seed: int) -> void:
	super.reset_prototype(seed)
	model.reset(seed)
	_last_event_revision = model.event_revision
	_completion_emitted = false
	for index: int in range(_bolt_heights.size()):
		_bolt_heights[index] = 0.0
		_bolt_velocities[index] = 0.0
	_update_visuals(0.0)


func simulate_tick(delta: float, input_frame: InteractionLabInputFrame) -> void:
	super.simulate_tick(delta, input_frame)
	model.simulate(delta, input_frame)
	if model.event_revision != _last_event_revision:
		_last_event_revision = model.event_revision
		match model.last_event:
			&"bumper_hit", &"jaw_reject":
				for index: int in range(_bolt_velocities.size()):
					_bolt_velocities[index] = 1.4 + float(index) * 0.22
				notable_event.emit(&"mistake", _motor_root.global_position)
			&"tether_on", &"tether_off":
				notable_event.emit(&"touch", _motor_root.global_position)
			&"complete":
				notable_event.emit(&"success", _target_marker.global_position)
	if model.complete and not _completion_emitted:
		_completion_emitted = true
		completed.emit(prototype_id(), elapsed_seconds)
	_update_visuals(delta)


func snapshot() -> Dictionary:
	var result: Dictionary = model.normalized_snapshot()
	result["prototype_id"] = prototype_id()
	result["elapsed_seconds"] = snappedf(elapsed_seconds, 0.0001)
	return result


func is_complete() -> bool:
	return model.complete


func short_status() -> String:
	if model.complete:
		return "Мотор сел в губки — привод крутится"
	if model.last_event == &"jaw_reject":
		return "Губки отвергли неверный угол — разверните корпус"
	if model.last_event == &"bumper_hit":
		return "Бампер спас мотор — погасите раскачку"
	return "до гнезда %.2f м · угол %d° · скорость %.2f м/с" % [
		model.position_error(),
		roundi(model.yaw_degrees),
		model.motor_speed(),
	]


func recommended_camera_position() -> Vector3:
	return Vector3(4.0, 3.4, 6.4)


func recommended_camera_target() -> Vector3:
	return Vector3(0.0, 1.45, 0.0)


func set_observer_metrics_visible(visible: bool) -> void:
	_observer_metrics_visible = visible
	if _status_label != null:
		_status_label.visible = visible


func _build_world() -> void:
	add_child(InteractionLabVisualFactory.box(
		Vector3(5.2, 0.12, 4.0),
		Color("34475a"),
		"Floor",
		Vector3(0.0, -0.07, 0.0)
	))
	for x_position: float in [-1.72, 1.72]:
		add_child(InteractionLabVisualFactory.box(
			Vector3(0.18, 3.3, 0.18),
			STEEL,
			"FramePost",
			Vector3(x_position, 1.58, 0.0)
		))
	add_child(InteractionLabVisualFactory.box(
		Vector3(3.7, 0.18, 0.22),
		STEEL,
		"CeilingRail",
		Vector3(0.0, model.definition.rail_height + 0.12, 0.0)
	))
	for x_position: float in [-1.52, 1.52]:
		var bumper: MeshInstance3D = InteractionLabVisualFactory.box(
			Vector3(0.18, 0.52, 0.55),
			WARNING_RED,
			"Bumper",
			Vector3(x_position, 1.16, 0.0)
		)
		add_child(bumper)

	_trolley = InteractionLabVisualFactory.box(
		Vector3(0.48, 0.28, 0.42),
		HANDLE_ORANGE,
		"Trolley"
	)
	add_child(_trolley)
	_cable = InteractionLabVisualFactory.cylinder(
		0.035,
		1.0,
		Color("20242b"),
		"HoistCable"
	)
	add_child(_cable)

	_motor_root = Node3D.new()
	_motor_root.name = "Motor"
	add_child(_motor_root)
	_motor_body = InteractionLabVisualFactory.box(
		Vector3(0.8, 0.6, 0.6),
		MOTOR_BLUE,
		"MotorBody"
	)
	_motor_root.add_child(_motor_body)
	var shaft: MeshInstance3D = InteractionLabVisualFactory.cylinder(
		0.11,
		1.04,
		Color("cad4dc"),
		"MotorShaft"
	)
	shaft.rotation.z = PI * 0.5
	_motor_root.add_child(shaft)
	var offset_mass: MeshInstance3D = InteractionLabVisualFactory.box(
		Vector3(0.26, 0.22, 0.24),
		WARNING_RED,
		"OffsetMass",
		Vector3(0.0, 0.31, 0.37)
	)
	_motor_root.add_child(offset_mass)
	offset_mass.add_child(InteractionLabVisualFactory.label(
		"ВЕС",
		Vector3(0.0, 0.0, 0.18),
		18,
		WARNING_RED
	))
	for z_position: float in [-0.39, 0.39]:
		var handle: MeshInstance3D = InteractionLabVisualFactory.box(
			Vector3(0.58, 0.10, 0.10),
			HANDLE_ORANGE,
			"GuideHandle",
			Vector3(0.0, 0.02, z_position)
		)
		_motor_root.add_child(handle)
		_guide_handles.append(handle)

	_target_marker = InteractionLabVisualFactory.cylinder(
		0.44,
		0.035,
		TARGET_GREEN,
		"TargetShadow",
		Vector3(model.target_position.x, 0.02, model.target_position.z)
	)
	add_child(_target_marker)
	_shadow = InteractionLabVisualFactory.cylinder(
		0.34,
		0.025,
		Color(0.04, 0.05, 0.06, 0.55),
		"MotorShadow"
	)
	add_child(_shadow)
	_left_jaw = InteractionLabVisualFactory.box(
		Vector3(0.18, 0.72, 0.72),
		TARGET_GREEN,
		"LeftJaw",
		model.target_position + Vector3(-0.52, 0.0, 0.0)
	)
	_right_jaw = InteractionLabVisualFactory.box(
		Vector3(0.18, 0.72, 0.72),
		TARGET_GREEN,
		"RightJaw",
		model.target_position + Vector3(0.52, 0.0, 0.0)
	)
	add_child(_left_jaw)
	add_child(_right_jaw)
	add_child(InteractionLabVisualFactory.label(
		"ГНЕЗДО",
		model.target_position + Vector3(0.0, 0.84, 0.0),
		25,
		TARGET_GREEN
	))

	_tether_line = InteractionLabVisualFactory.cylinder(
		0.025,
		1.0,
		Color("f9c74f"),
		"SoloTether"
	)
	add_child(_tether_line)
	var tether_anchor: MeshInstance3D = InteractionLabVisualFactory.box(
		Vector3(0.42, 0.18, 0.42),
		Color("f9c74f"),
		"TetherAnchor",
		Vector3(-0.65, 0.10, -1.25)
	)
	add_child(tether_anchor)
	tether_anchor.add_child(InteractionLabVisualFactory.label(
		"F · СОЛО-ТРОС",
		Vector3(0.0, 0.38, 0.0),
		23,
		Color("f9c74f")
	))

	for index: int in range(3):
		var bolt: MeshInstance3D = InteractionLabVisualFactory.cylinder(
			0.055,
			0.13,
			Color("c4ccd3"),
			"Bolt%d" % index,
			Vector3(1.34 + float(index) * 0.17, 0.12, -0.62)
		)
		add_child(bolt)
		_bolts.append(bolt)
	_status_label = InteractionLabVisualFactory.label(
		"",
		Vector3(0.0, 0.22, 1.64),
		27,
		Color("f7f3e8")
	)
	add_child(_status_label)
	add_child(InteractionLabVisualFactory.label(
		"ЛКМ + МЫШЬ X/Y · ПКМ ДЕМПФЕР",
		Vector3(-0.58, 3.58, 0.0),
		24,
		HANDLE_ORANGE
	))


func _update_visuals(delta: float) -> void:
	var trolley_position: Vector3 = Vector3(
		model.trolley_x,
		model.definition.rail_height,
		0.0
	)
	var motor_position: Vector3 = model.motor_position()
	_trolley.position = trolley_position
	_motor_root.position = motor_position
	_motor_root.rotation.y = deg_to_rad(model.yaw_degrees)
	var cable_delta: Vector3 = motor_position - trolley_position
	_cable.position = (motor_position + trolley_position) * 0.5
	_cable.scale.y = cable_delta.length()
	_cable.quaternion = Quaternion(Vector3.UP, cable_delta.normalized())
	_shadow.position = Vector3(motor_position.x, 0.02, motor_position.z)
	var shadow_scale: float = remap(
		clampf(motor_position.y, 0.8, 2.5),
		0.8,
		2.5,
		1.0,
		0.55
	)
	_shadow.scale = Vector3(shadow_scale, 1.0, shadow_scale)

	var alignment_ratio: float = clampf(
		1.0 - model.position_error() / 0.8,
		0.0,
		1.0
	)
	var jaw_gap: float = lerpf(0.58, 0.46, alignment_ratio)
	_left_jaw.position = model.target_position + Vector3(-jaw_gap, 0.0, 0.0)
	_right_jaw.position = model.target_position + Vector3(jaw_gap, 0.0, 0.0)
	var jaws_ok: bool = (
		model.position_error() <= model.definition.position_tolerance
		and absf(model.yaw_degrees) <= model.definition.yaw_tolerance_degrees
	)
	for jaw: MeshInstance3D in [_left_jaw, _right_jaw]:
		var jaw_material: StandardMaterial3D = jaw.material_override
		jaw_material.albedo_color = (
			TARGET_GREEN if jaws_ok else TARGET_GREEN.darkened(0.38)
		)

	var tether_anchor: Vector3 = Vector3(-0.65, 0.18, -1.25)
	var tether_delta: Vector3 = motor_position - tether_anchor
	_tether_line.visible = model.tether_enabled
	_tether_line.position = (motor_position + tether_anchor) * 0.5
	_tether_line.scale.y = tether_delta.length()
	_tether_line.quaternion = Quaternion(Vector3.UP, tether_delta.normalized())
	var tether_material: StandardMaterial3D = _tether_line.material_override
	tether_material.albedo_color = (
		Color("ef476f") if model.tether_taut else Color("f9c74f")
	)
	for handle: MeshInstance3D in _guide_handles:
		var handle_material: StandardMaterial3D = handle.material_override
		handle_material.albedo_color = (
			Color("ef476f")
			if model.brace_active
			else (TARGET_GREEN if model.guide_gripped else HANDLE_ORANGE)
		)
		handle.scale = Vector3.ONE * (1.12 if model.guide_gripped else 1.0)
	_status_label.text = short_status()
	_status_label.visible = _observer_metrics_visible
	_status_label.modulate = TARGET_GREEN if model.complete else Color("f7f3e8")

	for index: int in range(_bolts.size()):
		if _bolt_heights[index] > 0.0 or _bolt_velocities[index] > 0.0:
			_bolt_velocities[index] -= 4.6 * delta
			_bolt_heights[index] = maxf(0.0, _bolt_heights[index] + _bolt_velocities[index] * delta)
			if is_zero_approx(_bolt_heights[index]) and _bolt_velocities[index] < 0.0:
				_bolt_velocities[index] = 0.0
		_bolts[index].position.y = 0.12 + _bolt_heights[index]
	if model.complete:
		_motor_body.rotation.x = sin(elapsed_seconds * 20.0) * 0.012


func _world_status() -> String:
	if model.complete:
		return "ПРИВОД В СЦЕПЛЕНИИ"
	if model.last_event == &"jaw_reject":
		return "ГУБКИ ОТТОЛКНУЛИ НЕВЕРНЫЙ УГОЛ"
	if model.last_event == &"bumper_hit":
		return "БАМПЕР ПОЙМАЛ ПЕРЕЛЁТ"
	if model.position_error() > 0.70:
		return "СОВМЕСТИТЕ ТЕНЬ С ГНЕЗДОМ"
	if absf(model.yaw_degrees) > model.definition.yaw_tolerance_degrees:
		return "ГУБКИ ЖДУТ РОВНЫЙ КОРПУС"
	if model.motor_speed() > model.definition.speed_tolerance:
		return "ПОГАСИТЕ ДВИЖЕНИЕ"
	return "УДЕРЖИВАЙТЕ КОРПУС В ГУБКАХ"
