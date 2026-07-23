class_name RunningBalancePrototype
extends InteractionLabPrototype


const PUSH_TINT: Color = Color(0.22, 0.78, 1.0)
const PULL_TINT: Color = Color(1.0, 0.53, 0.22)

@export var definition: RunningBalanceDefinition
@export var reduced_motion: bool = false

var _disk_visual: Node3D
var _mast_pivot: Node3D
var _cause_arrow: Node3D
var _counterweight: Node3D
var _p2_avatar: Node3D
var _handle_pivot: Node3D
var _brake_pivot: Node3D
var _tach_needle_pivot: Node3D
var _limiter_flag: Node3D
var _ratchet_visual: MeshInstance3D
var _status_label: Label3D
var _stable_lamp: MeshInstance3D
var _clutch_lamp: OmniLight3D
var _weight_body: MeshInstance3D
var _socket_markers: Array[Node3D] = []
var _tokens: Array[MeshInstance3D] = []
var _spectators: Array[Node3D] = []
var _push_audio: AudioStreamPlayer3D
var _pull_audio: AudioStreamPlayer3D
var _clang_audio: AudioStreamPlayer3D
var _thump_audio: AudioStreamPlayer3D
var _whistle_audio: AudioStreamPlayer3D
var _weight_audio: AudioStreamPlayer3D
var _success_audio: AudioStreamPlayer3D

var model: RunningBalanceModel = RunningBalanceModel.new()
var _handle_kick_rad: float = 0.0
var _mast_tap_time_s: float = 0.0
var _presentation_time_s: float = 0.0
var _last_stroke_serial: int = 0
var _last_weight_action_serial: int = 0
var _last_wrong_tap_serial: int = 0
var _last_thump_serial: int = 0
var _last_limiter_count: int = 0
var _last_ratchet_toggle_count: int = 0
var _last_run_state: int = RunningBalanceModel.RunState.INTRO
var _completion_emitted: bool = false
var _material_normal: StandardMaterial3D
var _material_occupied: StandardMaterial3D
var _material_stable: StandardMaterial3D
var _observer_metrics_visible: bool = false


func _ready() -> void:
	assert(
		get_node_or_null("DiskVisual") != null,
		"Instantiate running_balance_prototype.tscn instead of constructing its script"
	)
	_bind_scene_nodes()
	_create_ratchet_visual()
	assert(definition != null, "RunningBalancePrototype requires its definition")
	_prepare_materials()
	_prepare_synthesized_audio()
	set_observer_metrics_visible(false)
	reset_prototype(initial_seed)


func prototype_id() -> StringName:
	return &"running_balance"


func display_name() -> String:
	return "1 · Бегущая балансировка"


func hypothesis() -> String:
	return (
		"Общий вращающийся объект заставит одного игрока держать ритм и скорость, "
		+ "а второго — читать наклон, ловить сокет и просить разгон либо торможение."
	)


func brief_text() -> String:
	return "Запустите диск и погасите биение одним грузом."


func controls_text() -> String:
	return (
		"Игрок 1: ЛКМ/ПКМ попеременно — качалка; СКМ — тормоз; F — храповик.  "
		+ "Игрок 2: WASD — бег; Shift — рывок; Space — взять/положить массу; "
		+ "Q/E — выбить массу из сокета влево/вправо."
	)


func reset_prototype(seed: int) -> void:
	if definition == null:
		return
	super.reset_prototype(seed)
	if model.definition != definition:
		model.configure(definition, seed)
	else:
		model.reset(seed)
	_handle_kick_rad = 0.0
	_mast_tap_time_s = 0.0
	_presentation_time_s = 0.0
	_last_stroke_serial = model.stroke_serial
	_last_weight_action_serial = model.weight_action_serial
	_last_wrong_tap_serial = model.wrong_socket_tap_serial
	_last_thump_serial = model.thump_serial
	_last_limiter_count = model.limiter_activation_count
	_last_ratchet_toggle_count = model.ratchet_toggle_count
	_last_run_state = int(model.run_state)
	_completion_emitted = false
	_update_presentation(0.0)


func simulate_tick(delta: float, input_frame: InteractionLabInputFrame) -> void:
	super.simulate_tick(delta, input_frame)
	if model.run_state == RunningBalanceModel.RunState.INTRO and input_frame.has_active_input():
		model.begin_active()
	var crank_side: int = RunningBalanceModel.CRANK_NONE
	if input_frame.mouse_primary_pressed:
		crank_side = RunningBalanceModel.CRANK_PUSH
	elif input_frame.mouse_secondary_pressed:
		crank_side = RunningBalanceModel.CRANK_PULL

	model.simulate_tick(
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
	_consume_model_cues(crank_side)
	if model.is_complete() and not _completion_emitted:
		_completion_emitted = true
		notable_event.emit(&"success", _mast_pivot.global_position)
		completed.emit(prototype_id(), elapsed_seconds)
	_update_presentation(delta)


func snapshot() -> Dictionary:
	var result: Dictionary = model.snapshot()
	result["prototype_id"] = prototype_id()
	result["elapsed_seconds"] = snappedf(elapsed_seconds, 0.0001)
	return result


func is_complete() -> bool:
	return model.is_complete()


func short_status() -> String:
	if model.definition == null:
		return "Инициализация"
	if model.is_complete():
		return "Баланс держится — тестовый прогон завершён"
	if model.run_state == RunningBalanceModel.RunState.INTRO:
		return "Автопоказ: следите за мачтой, жетонами и тяжёлой стороной"
	if model.limiter_active:
		return "Ограничитель гасит перебор скорости"
	if model.weight_state == RunningBalanceModel.WeightState.CARRIED:
		return "Масса в руках — поймайте движущийся сокет"
	if model.is_in_diagnostic_band():
		return "Диагностическая скорость — читайте направление качания"
	return "Качалка задаёт скорость; тормоз оставляет время для решения"


func recommended_camera_position() -> Vector3:
	return Vector3(6.8, 6.2, 8.7)


func recommended_camera_target() -> Vector3:
	return Vector3(0.0, 0.75, 0.0)


func set_observer_metrics_visible(visible: bool) -> void:
	_observer_metrics_visible = visible
	if _cause_arrow != null:
		_cause_arrow.visible = visible
	if _status_label != null:
		_status_label.visible = visible
	for spectator: Node3D in _spectators:
		spectator.visible = visible


func _consume_model_cues(crank_side: int) -> void:
	if model.stroke_serial != _last_stroke_serial:
		_last_stroke_serial = model.stroke_serial
		_handle_kick_rad = deg_to_rad(28.0) * float(crank_side)
		match model.last_stroke_outcome:
			&"correct", &"starter":
				if crank_side == RunningBalanceModel.CRANK_PUSH:
					_push_audio.play()
				else:
					_pull_audio.play()
			_:
				_clang_audio.play()

	if model.weight_action_serial != _last_weight_action_serial:
		_last_weight_action_serial = model.weight_action_serial
		_weight_audio.pitch_scale = (
			0.82 if model.weight_state == RunningBalanceModel.WeightState.SOCKET
			else 1.08
		)
		_weight_audio.play()
		notable_event.emit(&"touch", _counterweight.global_position)

	if model.wrong_socket_tap_serial != _last_wrong_tap_serial:
		_last_wrong_tap_serial = model.wrong_socket_tap_serial
		_mast_tap_time_s = 0.18
		_clang_audio.pitch_scale = 0.72
		_clang_audio.play()
		notable_event.emit(&"mistake", _mast_pivot.global_position)

	if model.thump_serial != _last_thump_serial:
		_last_thump_serial = model.thump_serial
		_thump_audio.pitch_scale = clampf(
			0.72 + model.imbalance_magnitude() * 0.22,
			0.72,
			1.18
		)
		_thump_audio.play()

	if model.limiter_activation_count != _last_limiter_count:
		_last_limiter_count = model.limiter_activation_count
		_whistle_audio.play()
		notable_event.emit(&"mistake", _limiter_flag.global_position)

	if model.ratchet_toggle_count != _last_ratchet_toggle_count:
		_last_ratchet_toggle_count = model.ratchet_toggle_count
		_weight_audio.pitch_scale = 1.22 if model.ratchet_enabled else 0.82
		_weight_audio.play()
		notable_event.emit(&"touch", _ratchet_visual.global_position)

	if (
		_last_run_state == RunningBalanceModel.RunState.ACTIVE
		and model.run_state == RunningBalanceModel.RunState.SUCCESS_TEST
	):
		_success_audio.play()
	_last_run_state = int(model.run_state)


func _update_presentation(delta: float) -> void:
	if model.definition == null:
		return
	_presentation_time_s += delta
	_handle_kick_rad = move_toward(
		_handle_kick_rad,
		0.0,
		deg_to_rad(190.0) * delta
	)
	_mast_tap_time_s = maxf(_mast_tap_time_s - delta, 0.0)

	var imbalance: Vector2 = model.imbalance_vector()
	var tilt_rad: float = deg_to_rad(model.tilt_degrees())
	if reduced_motion:
		tilt_rad = minf(tilt_rad, deg_to_rad(0.8))
	var tilt_unit: Vector2 = (
		imbalance.normalized() if not imbalance.is_zero_approx() else Vector2.ZERO
	)
	_disk_visual.rotation = Vector3(
		tilt_unit.y * tilt_rad,
		model.rotation_phase_rad,
		-tilt_unit.x * tilt_rad
	)

	var mast_tap: float = 0.0
	if _mast_tap_time_s > 0.0:
		mast_tap = sin(_mast_tap_time_s * 55.0) * deg_to_rad(5.0)
	var mast_multiplier: float = 2.4 if not reduced_motion else 5.0
	_mast_pivot.rotation = Vector3(
		tilt_unit.y * tilt_rad * mast_multiplier,
		0.0,
		-tilt_unit.x * tilt_rad * mast_multiplier + mast_tap
	)

	var arrow_angle: float = imbalance.angle()
	_cause_arrow.rotation.y = PI * 0.5 - arrow_angle
	_cause_arrow.scale.z = clampf(imbalance.length(), 0.20, 1.35)

	for token_index: int in mini(_tokens.size(), model.token_positions.size()):
		var token_position: Vector2 = model.token_positions[token_index]
		_tokens[token_index].position.x = token_position.x
		_tokens[token_index].position.z = token_position.y

	var weight_world: Vector2 = model.counterweight_world_position()
	_counterweight.position.x = weight_world.x
	_counterweight.position.z = weight_world.y
	_counterweight.position.y = (
		0.94
		if model.weight_state == RunningBalanceModel.WeightState.CARRIED
		else 0.60
	)
	_counterweight.rotation.y = -model.rotation_phase_rad

	_p2_avatar.position.x = model.p2_world_position.x
	_p2_avatar.position.z = model.p2_world_position.y
	if not model.p2_velocity.is_zero_approx():
		_p2_avatar.rotation.y = (
			PI * 0.5 - model.p2_velocity.angle()
		)
	var run_bob: float = minf(model.p2_velocity.length() * 0.035, 0.08)
	_p2_avatar.position.y = 0.87 + absf(
		sin(_presentation_time_s * 11.0)
	) * run_bob

	_handle_pivot.rotation.x = _handle_kick_rad
	_brake_pivot.rotation.x = (
		deg_to_rad(-34.0) if model.brake_held else deg_to_rad(16.0)
	)
	var tach_alpha: float = clampf(
		model.angular_speed_rad_s / definition.maximum_speed_rad_s,
		0.0,
		1.0
	)
	_tach_needle_pivot.rotation.z = lerpf(
		deg_to_rad(62.0),
		deg_to_rad(-62.0),
		tach_alpha
	)
	_limiter_flag.visible = model.limiter_active
	if model.limiter_active:
		_limiter_flag.position.y = 1.42 + sin(_presentation_time_s * 18.0) * 0.04
	_ratchet_visual.scale = Vector3.ONE * (1.16 if model.ratchet_enabled else 1.0)
	_ratchet_visual.material_override = (
		_material_stable if model.ratchet_enabled else _material_normal
	)

	for socket_index: int in _socket_markers.size():
		var occupied: bool = (
			model.weight_state == RunningBalanceModel.WeightState.SOCKET
			and model.weight_socket == socket_index
		)
		var marker_mesh: MeshInstance3D = _socket_markers[socket_index].get_node(
			"Marker"
		) as MeshInstance3D
		marker_mesh.material_override = (
			_material_occupied if occupied else _material_normal
		)

	var stable_now: bool = (
		model.is_balanced()
		and model.is_in_diagnostic_band()
		and model.run_state == RunningBalanceModel.RunState.ACTIVE
	)
	_stable_lamp.material_override = (
		_material_stable if stable_now else _material_normal
	)
	_clutch_lamp.visible = (
		model.run_state == RunningBalanceModel.RunState.SUCCESS_TEST
		or model.run_state == RunningBalanceModel.RunState.COMPLETE
	)

	match model.run_state:
		RunningBalanceModel.RunState.INTRO:
			_status_label.text = "СМОТРИ: ТЯЖЁЛАЯ СТОРОНА ТАЩИТ ДИСК"
		RunningBalanceModel.RunState.ACTIVE:
			if model.limiter_active:
				_status_label.text = "ОГРАНИЧИТЕЛЬ: ДАЙ ДИСКУ ОСТЫТЬ"
			elif stable_now:
				_status_label.text = "ДЕРЖИ РИТМ — МАЧТА УСПОКОИЛАСЬ"
			elif model.angular_speed_rad_s < definition.work_speed_min_rad_s:
				_status_label.text = "РАЗГОНИ ДО УЗОРНОЙ ЗОНЫ"
			elif model.angular_speed_rad_s > definition.work_speed_max_rad_s:
				_status_label.text = "СЛИШКОМ БЫСТРО — ТОРМОЗ"
			else:
				_status_label.text = "СКОРОСТЬ ЕСТЬ — ЧИТАЙ МАЧТУ И ЖЕТОНЫ"
		RunningBalanceModel.RunState.SUCCESS_TEST:
			_status_label.text = "СЦЕПЛЕНИЕ СХВАТИЛО — ТЕСТОВЫЙ РАЗГОН!"
		RunningBalanceModel.RunState.COMPLETE:
			_status_label.text = "БАЛАНС ДЕРЖИТСЯ"

	var success_reaction: bool = (
		model.run_state == RunningBalanceModel.RunState.SUCCESS_TEST
		or model.run_state == RunningBalanceModel.RunState.COMPLETE
	)
	for spectator_index: int in _spectators.size():
		var bounce: float = 0.0
		if success_reaction:
			bounce = absf(
				sin(_presentation_time_s * 6.5 + float(spectator_index))
			) * 0.16
		_spectators[spectator_index].position.y = bounce


func _bind_scene_nodes() -> void:
	_disk_visual = get_node("DiskVisual") as Node3D
	_mast_pivot = get_node("DiskVisual/MastPivot") as Node3D
	_cause_arrow = get_node("DiskVisual/CauseArrow") as Node3D
	_counterweight = get_node("Counterweight") as Node3D
	_p2_avatar = get_node("P2Avatar") as Node3D
	_handle_pivot = get_node("CrankStation/HandlePivot") as Node3D
	_brake_pivot = get_node("CrankStation/BrakePivot") as Node3D
	_tach_needle_pivot = get_node("CrankStation/TachNeedlePivot") as Node3D
	_limiter_flag = get_node("CrankStation/LimiterFlag") as Node3D
	_status_label = get_node("StatusLabel") as Label3D
	var brake_label: Label3D = get_node("CrankStation/BrakePivot/BrakeLabel") as Label3D
	brake_label.text = "СКМ · ТОРМОЗ"
	_stable_lamp = get_node("CrankStation/StableLamp") as MeshInstance3D
	_clutch_lamp = get_node("ClutchLamp") as OmniLight3D
	_weight_body = get_node("Counterweight/CounterweightBody") as MeshInstance3D
	_socket_markers = [
		get_node("DiskVisual/Socket0") as Node3D,
		get_node("DiskVisual/Socket1") as Node3D,
		get_node("DiskVisual/Socket2") as Node3D,
		get_node("DiskVisual/Socket3") as Node3D,
		get_node("DiskVisual/Socket4") as Node3D,
		get_node("DiskVisual/Socket5") as Node3D,
	]
	_tokens = [
		get_node("DiskVisual/Token0") as MeshInstance3D,
		get_node("DiskVisual/Token1") as MeshInstance3D,
		get_node("DiskVisual/Token2") as MeshInstance3D,
	]
	_spectators = [
		get_node("Spectator0") as Node3D,
		get_node("Spectator1") as Node3D,
		get_node("Spectator2") as Node3D,
	]
	_push_audio = get_node("CrankStation/PushAudio") as AudioStreamPlayer3D
	_pull_audio = get_node("CrankStation/PullAudio") as AudioStreamPlayer3D
	_clang_audio = get_node("CrankStation/ClangAudio") as AudioStreamPlayer3D
	_thump_audio = get_node("DiskVisual/ThumpAudio") as AudioStreamPlayer3D
	_whistle_audio = get_node("CrankStation/WhistleAudio") as AudioStreamPlayer3D
	_weight_audio = get_node("Counterweight/WeightAudio") as AudioStreamPlayer3D
	_success_audio = get_node("SuccessAudio") as AudioStreamPlayer3D


func _create_ratchet_visual() -> void:
	var station: Node3D = get_node("CrankStation") as Node3D
	_ratchet_visual = InteractionLabVisualFactory.box(
		Vector3(0.34, 0.24, 0.34),
		Color(0.16, 0.22, 0.27),
		"SoloRatchet",
		Vector3(1.05, 0.30, -0.05)
	)
	station.add_child(_ratchet_visual)
	_ratchet_visual.add_child(InteractionLabVisualFactory.label(
		"F · ХРАПОВИК 6 c",
		Vector3(0.0, 0.48, 0.0),
		23,
		Color("f7f3e8")
	))


func _prepare_materials() -> void:
	_material_normal = StandardMaterial3D.new()
	_material_normal.albedo_color = Color(0.16, 0.22, 0.27)
	_material_normal.metallic = 0.45
	_material_normal.roughness = 0.55

	_material_occupied = StandardMaterial3D.new()
	_material_occupied.albedo_color = Color(1.0, 0.68, 0.12)
	_material_occupied.metallic = 0.35
	_material_occupied.roughness = 0.38
	_material_occupied.emission_enabled = true
	_material_occupied.emission = Color(0.34, 0.12, 0.01)
	_material_occupied.emission_energy_multiplier = 1.2

	_material_stable = StandardMaterial3D.new()
	_material_stable.albedo_color = Color(0.20, 0.92, 0.48)
	_material_stable.emission_enabled = true
	_material_stable.emission = Color(0.03, 0.28, 0.09)
	_material_stable.emission_energy_multiplier = 1.5


func _prepare_synthesized_audio() -> void:
	_push_audio.stream = _make_tone(286.0, 0.075, 0.55)
	_pull_audio.stream = _make_tone(196.0, 0.090, 0.55)
	_clang_audio.stream = _make_tone(104.0, 0.115, 0.70)
	_thump_audio.stream = _make_tone(58.0, 0.145, 0.78)
	_whistle_audio.stream = _make_tone(720.0, 0.26, 0.34)
	_weight_audio.stream = _make_tone(138.0, 0.13, 0.64)
	_success_audio.stream = _make_tone(440.0, 0.42, 0.42)


func _make_tone(
	frequency_hz: float,
	duration_s: float,
	amplitude: float
) -> AudioStreamWAV:
	var stream: AudioStreamWAV = AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = 22050
	stream.stereo = false
	var sample_count: int = maxi(1, int(duration_s * float(stream.mix_rate)))
	var pcm: PackedByteArray = PackedByteArray()
	pcm.resize(sample_count * 2)
	for sample_index: int in sample_count:
		var sample_time: float = float(sample_index) / float(stream.mix_rate)
		var envelope: float = pow(
			1.0 - float(sample_index) / float(sample_count),
			1.7
		)
		var wave: float = sin(TAU * frequency_hz * sample_time)
		var sample_value: int = int(
			clampf(wave * envelope * amplitude, -1.0, 1.0) * 32767.0
		)
		pcm.encode_s16(sample_index * 2, sample_value)
	stream.data = pcm
	return stream
