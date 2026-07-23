class_name LivingBeltPrototype
extends InteractionLabPrototype

const BELT_DEPTH: float = 0.06
const BELT_COLOR: Color = Color("20252e")
const DRIVE_COLOR: Color = Color("f4b942")
const IDLER_COLOR: Color = Color("4cc9f0")
const TENSIONER_COLOR: Color = Color("8be28b")
const BAD_COLOR: Color = Color("ef476f")
const GOOD_COLOR: Color = Color("65f28b")

var model: LivingBeltModel = LivingBeltModel.new()
var _belt_nodes: Array[MeshInstance3D] = []
var _belt_links: Array[MeshInstance3D] = []
var _pulleys: Array[MeshInstance3D] = []
var _coverage_lights: Array[MeshInstance3D] = []
var _grip_a: MeshInstance3D
var _grip_b: MeshInstance3D
var _latch_a: MeshInstance3D
var _latch_b: MeshInstance3D
var _tension_lever: MeshInstance3D
var _clamp: MeshInstance3D
var _clamp_tether: MeshInstance3D
var _status_label: Label3D
var _payoff_disk: MeshInstance3D
var _last_event_revision: int = 0
var _completion_emitted: bool = false
var _observer_metrics_visible: bool = false


func _ready() -> void:
	_build_world()
	reset_prototype(initial_seed)


func prototype_id() -> StringName:
	return &"living_belt"


func display_name() -> String:
	return "3 · Живой ремень"


func hypothesis() -> String:
	return "Весело ли вдвоём укрощать один гибкий объект, а не заполнять шкалу ремонта?"


func brief_text() -> String:
	return "Посадите ремень во все три ручья и дайте правильное натяжение."


func controls_text() -> String:
	return (
		"Мышь: удерживать ЛКМ и вести янтарный хват · ПКМ + мышь: натяжитель\n"
		+ "Клавиатура: удерживать Space + WASD и вести голубой хват · F: соло-зажим"
	)


func reset_prototype(seed: int) -> void:
	super.reset_prototype(seed)
	model.reset(seed)
	_last_event_revision = model.event_revision
	_completion_emitted = false
	_update_visuals(0.0)


func simulate_tick(delta: float, input_frame: InteractionLabInputFrame) -> void:
	super.simulate_tick(delta, input_frame)
	model.simulate(delta, input_frame)
	if model.event_revision != _last_event_revision:
		_last_event_revision = model.event_revision
		if model.last_event == &"local_slip":
			var slip_position: Vector3 = _to_world(
				model.positions[model.last_slip_node]
				if model.last_slip_node >= 0
				else model.positions[LivingBeltModel.GRIP_A_INDEX]
			)
			notable_event.emit(&"mistake", to_global(slip_position))
		elif model.last_event == &"clamp_on" or model.last_event == &"clamp_off":
			notable_event.emit(&"touch", _clamp.global_position)
	if model.complete and not _completion_emitted:
		_completion_emitted = true
		notable_event.emit(&"success", _payoff_disk.global_position)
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
		return "Ремень сидит ровно — привод ожил"
	if model.last_event == &"local_slip":
		return "Локальный срыв: верните ближайший участок в ручей"
	return "D %d° · I %d° · T %d° · натяжение %d%%" % [
		roundi(model.coverage_degrees[LivingBeltModel.DRIVE_INDEX]),
		roundi(model.coverage_degrees[LivingBeltModel.IDLER_INDEX]),
		roundi(model.coverage_degrees[LivingBeltModel.TENSIONER_INDEX]),
		roundi(model.tension * 100.0),
	]


func recommended_camera_position() -> Vector3:
	return Vector3(0.0, 2.1, 7.7)


func recommended_camera_target() -> Vector3:
	return Vector3(0.0, 0.15, 0.0)


func set_observer_metrics_visible(visible: bool) -> void:
	_observer_metrics_visible = visible
	if _status_label != null:
		_status_label.visible = visible


func _build_world() -> void:
	add_child(InteractionLabVisualFactory.box(
		Vector3(5.7, 3.8, 0.18),
		Color("314052"),
		"ServiceWall",
		Vector3(0.0, 0.05, -0.22)
	))
	add_child(InteractionLabVisualFactory.box(
		Vector3(6.4, 0.18, 2.0),
		Color("697989"),
		"WorkBench",
		Vector3(0.0, -1.9, 0.75)
	))
	add_child(InteractionLabVisualFactory.label(
		"ДВА ХВАТА · ОДИН РЕМЕНЬ",
		Vector3(0.0, 1.72, 0.05),
		34,
		Color("f7f3e8")
	))

	for index: int in range(3):
		var color: Color = [DRIVE_COLOR, IDLER_COLOR, TENSIONER_COLOR][index]
		var radius: float = model.pulley_radii[index] if not model.pulley_radii.is_empty() else [0.67, 0.40, 0.27][index]
		var pulley: MeshInstance3D = InteractionLabVisualFactory.cylinder(
			radius,
			0.26,
			color,
			"Pulley%d" % index
		)
		pulley.rotation.x = PI * 0.5
		add_child(pulley)
		_pulleys.append(pulley)
		var light: MeshInstance3D = InteractionLabVisualFactory.sphere(
			0.085,
			BAD_COLOR,
			"CoverageLight%d" % index
		)
		add_child(light)
		_coverage_lights.append(light)

	for index: int in range(24):
		var node_visual: MeshInstance3D = InteractionLabVisualFactory.sphere(
			0.065,
			BELT_COLOR,
			"BeltNode%d" % index
		)
		add_child(node_visual)
		_belt_nodes.append(node_visual)
		var link_visual: MeshInstance3D = InteractionLabVisualFactory.cylinder(
			0.047,
			0.2,
			BELT_COLOR,
			"BeltLink%d" % index
		)
		add_child(link_visual)
		_belt_links.append(link_visual)

	_grip_a = InteractionLabVisualFactory.box(Vector3(0.28, 0.18, 0.22), DRIVE_COLOR, "MouseGrip")
	_grip_b = InteractionLabVisualFactory.box(Vector3(0.28, 0.18, 0.22), IDLER_COLOR, "KeyboardGrip")
	add_child(_grip_a)
	add_child(_grip_b)
	_latch_a = InteractionLabVisualFactory.box(
		Vector3(0.42, 0.36, 0.10),
		Color("aab4be"),
		"MouseGripLatch"
	)
	_latch_b = InteractionLabVisualFactory.box(
		Vector3(0.42, 0.36, 0.10),
		Color("aab4be"),
		"KeyboardGripLatch"
	)
	add_child(_latch_a)
	add_child(_latch_b)
	_grip_a.add_child(InteractionLabVisualFactory.label("ЛКМ", Vector3(0.0, 0.25, 0.0), 28, DRIVE_COLOR))
	_grip_b.add_child(InteractionLabVisualFactory.label("SPACE", Vector3(0.0, 0.25, 0.0), 24, IDLER_COLOR))

	_tension_lever = InteractionLabVisualFactory.box(
		Vector3(0.13, 0.92, 0.14),
		TENSIONER_COLOR,
		"TensionLever"
	)
	add_child(_tension_lever)
	_tension_lever.add_child(InteractionLabVisualFactory.label(
		"ПКМ + мышь",
		Vector3(0.0, 0.62, 0.0),
		24,
		TENSIONER_COLOR
	))
	_clamp = InteractionLabVisualFactory.box(
		Vector3(0.38, 0.28, 0.25),
		Color("aab4be"),
		"SoloClamp",
		Vector3(2.42, -1.28, -0.02)
	)
	add_child(_clamp)
	_clamp_tether = InteractionLabVisualFactory.cylinder(
		0.025,
		1.0,
		Color("aab4be"),
		"SoloClampTether"
	)
	add_child(_clamp_tether)
	_clamp.add_child(InteractionLabVisualFactory.label(
		"F · ЗАЖИМ",
		Vector3(0.0, 0.33, 0.0),
		24,
		Color("e8eef3")
	))

	_status_label = InteractionLabVisualFactory.label(
		"",
		Vector3(0.0, -1.58, 0.0),
		28,
		Color("f7f3e8")
	)
	add_child(_status_label)
	_payoff_disk = InteractionLabVisualFactory.cylinder(
		0.58,
		0.16,
		Color("cf5c78"),
		"CarouselPayoff",
		Vector3(-2.35, 1.07, -0.02)
	)
	_payoff_disk.rotation.x = PI * 0.5
	add_child(_payoff_disk)
	_payoff_disk.add_child(InteractionLabVisualFactory.label(
		"ПРИВОД",
		Vector3(0.0, 0.8, 0.0),
		23,
		Color("ffd166")
	))


func _update_visuals(delta: float) -> void:
	if model.positions.is_empty():
		return
	for pulley_index: int in range(_pulleys.size()):
		_pulleys[pulley_index].position = _to_world(model.pulley_centers[pulley_index])
		_coverage_lights[pulley_index].position = (
			_pulleys[pulley_index].position
			+ Vector3(0.0, model.pulley_radii[pulley_index] + 0.22, -0.15)
		)
	var thresholds: Array[float] = [
		model.definition.drive_coverage_degrees,
		model.definition.idler_coverage_degrees,
		model.definition.tensioner_coverage_degrees,
	]
	for pulley_index: int in range(_coverage_lights.size()):
		var light_material: StandardMaterial3D = _coverage_lights[pulley_index].material_override
		light_material.albedo_color = (
			GOOD_COLOR
			if model.coverage_degrees[pulley_index] >= thresholds[pulley_index]
			else BAD_COLOR
		)

	for node_index: int in range(_belt_nodes.size()):
		var next_index: int = (node_index + 1) % _belt_nodes.size()
		var start: Vector3 = _to_world(model.positions[node_index])
		var end: Vector3 = _to_world(model.positions[next_index])
		_belt_nodes[node_index].position = start
		var link: MeshInstance3D = _belt_links[node_index]
		var link_delta: Vector3 = end - start
		link.position = (start + end) * 0.5
		link.scale.y = link_delta.length() / 0.2
		link.quaternion = Quaternion(Vector3.UP, link_delta.normalized())

	_grip_a.position = _to_world(model.positions[LivingBeltModel.GRIP_A_INDEX]) + Vector3(0.0, 0.0, -0.13)
	_grip_b.position = _to_world(model.positions[LivingBeltModel.GRIP_B_INDEX]) + Vector3(0.0, 0.0, -0.13)
	_latch_a.position = _grip_a.position + Vector3(0.0, 0.0, -0.06)
	_latch_b.position = _grip_b.position + Vector3(0.0, 0.0, -0.06)
	_latch_a.visible = model.grip_a_latched
	_latch_b.visible = model.grip_b_latched
	var clamp_home: Vector3 = Vector3(2.42, -1.28, -0.02)
	var clamp_attached: Vector3 = _grip_b.position + Vector3(0.0, -0.20, -0.08)
	var clamp_target: Vector3 = clamp_attached if model.clamp_enabled else clamp_home
	var clamp_lerp: float = 1.0 - exp(-16.0 * maxf(delta, 0.0))
	_clamp.position = (
		clamp_target
		if is_zero_approx(delta)
		else _clamp.position.lerp(clamp_target, clamp_lerp)
	)
	_clamp.scale = Vector3.ONE * (1.12 if model.clamp_enabled else 1.0)
	var clamp_material: StandardMaterial3D = _clamp.material_override
	clamp_material.albedo_color = GOOD_COLOR if model.clamp_enabled else Color("aab4be")
	var clamp_tether_delta: Vector3 = _clamp.position - clamp_home
	_clamp_tether.visible = model.clamp_enabled
	_clamp_tether.position = (_clamp.position + clamp_home) * 0.5
	_clamp_tether.scale.y = maxf(clamp_tether_delta.length(), 0.001)
	if not clamp_tether_delta.is_zero_approx():
		_clamp_tether.quaternion = Quaternion(
			Vector3.UP,
			clamp_tether_delta.normalized()
		)
	_tension_lever.position = _to_world(model.pulley_centers[LivingBeltModel.TENSIONER_INDEX]) + Vector3(0.47, 0.0, -0.12)
	_tension_lever.rotation.z = deg_to_rad(model.tensioner_handle_angle_degrees - 65.0)
	_status_label.text = short_status()
	_status_label.visible = _observer_metrics_visible
	_status_label.modulate = GOOD_COLOR if model.complete else Color("f7f3e8")
	if model.complete:
		_payoff_disk.rotation.z += delta * 2.7
		_payoff_disk.scale = Vector3.ONE * (1.0 + sin(elapsed_seconds * 8.0) * 0.025)


func _to_world(point: Vector2) -> Vector3:
	return Vector3(point.x, point.y, BELT_DEPTH)


func _world_status() -> String:
	if model.complete:
		return "РЕМЕНЬ СИДИТ РОВНО · ПРИВОД ОЖИЛ"
	if model.last_event == &"local_slip":
		return "СОРВАЛСЯ БЛИЖАЙШИЙ УЧАСТОК"
	if model.tension > model.definition.maximum_tension:
		return "НАТЯЖИТЕЛЬ НА ПРЕДЕЛЕ"
	if model.tension < model.definition.minimum_tension:
		return "РЕМЕНЬ ПРОВИСАЕТ"
	var coverage_ready: bool = (
		model.coverage_degrees[LivingBeltModel.DRIVE_INDEX]
		>= model.definition.drive_coverage_degrees
		and model.coverage_degrees[LivingBeltModel.IDLER_INDEX]
		>= model.definition.idler_coverage_degrees
		and model.coverage_degrees[LivingBeltModel.TENSIONER_INDEX]
		>= model.definition.tensioner_coverage_degrees
	)
	return (
		"ТРИ РУЧЬЯ ДЕРЖАТ РЕМЕНЬ"
		if coverage_ready
		else "НЕ ВСЕ РУЧЬЯ ДЕРЖАТ РЕМЕНЬ"
	)
