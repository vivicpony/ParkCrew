class_name InteractionLab
extends Node3D

const RUNNING_BALANCE_SCENE: PackedScene = preload(
	"res://interaction_lab/prototypes/running_balance/running_balance_prototype.tscn"
)
const SUSPENDED_MOTOR_SCENE: PackedScene = preload(
	"res://interaction_lab/prototypes/suspended_motor/suspended_motor_prototype.tscn"
)
const LIVING_BELT_SCENE: PackedScene = preload(
	"res://interaction_lab/prototypes/living_belt/living_belt_prototype.tscn"
)

var _input_router: InteractionLabInputRouter
var _audio: InteractionLabAudio
var _camera: Camera3D
var _active_prototype: InteractionLabPrototype
var _active_index: int = 0
var _attempt_seed: int = 4101
var _help_visible: bool = true
var _metrics_visible: bool = false
var _ui_refresh_accumulator: float = 0.0
var _completion_seconds: float = -1.0

var _title_label: Label
var _brief_label: Label
var _controls_label: Label
var _status_label: Label
var _help_panel: PanelContainer


func _ready() -> void:
	_build_environment()
	_build_ui()
	_input_router = InteractionLabInputRouter.new()
	_input_router.name = "InputRouter"
	add_child(_input_router)
	_audio = InteractionLabAudio.new()
	_audio.name = "LocalAudio"
	add_child(_audio)
	_activate_prototype(0)
	if not DisplayServer.get_name().contains("headless"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		_input_router.set_world_input_enabled(true)


func _notification(what: int) -> void:
	if _input_router == null:
		return
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_input_router.set_world_input_enabled(false)
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_rearm_world_input()


func _physics_process(delta: float) -> void:
	if _active_prototype == null:
		return
	var frame: InteractionLabInputFrame = _input_router.consume_frame()
	_active_prototype.simulate_tick(delta, frame)
	_ui_refresh_accumulator += delta
	if _ui_refresh_accumulator >= 0.08:
		_ui_refresh_accumulator = 0.0
		_status_label.text = _formatted_status()


func _unhandled_input(event: InputEvent) -> void:
	var key_event: InputEventKey = event as InputEventKey
	if key_event == null or not key_event.pressed or key_event.echo:
		return
	match key_event.physical_keycode:
		KEY_1:
			_activate_prototype(0)
		KEY_2:
			_activate_prototype(1)
		KEY_3:
			_activate_prototype(2)
		KEY_R:
			_reset_active()
		KEY_H:
			_help_visible = not _help_visible
			_help_panel.visible = _help_visible
		KEY_M:
			_metrics_visible = not _metrics_visible
			_status_label.visible = _metrics_visible or _completion_seconds >= 0.0
			if _active_prototype != null:
				_active_prototype.set_observer_metrics_visible(_metrics_visible)
		KEY_ESCAPE:
			var new_mouse_mode: Input.MouseMode = (
				Input.MOUSE_MODE_VISIBLE
				if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
				else Input.MOUSE_MODE_CAPTURED
			)
			Input.mouse_mode = new_mouse_mode
			_input_router.set_world_input_enabled(
				new_mouse_mode == Input.MOUSE_MODE_CAPTURED
			)


func active_prototype() -> InteractionLabPrototype:
	return _active_prototype


func activate_for_test(index: int, seed: int = 4101) -> void:
	_attempt_seed = seed
	_activate_prototype(index)


func _activate_prototype(index: int) -> void:
	_active_index = clampi(index, 0, 2)
	if _active_prototype != null:
		remove_child(_active_prototype)
		_active_prototype.queue_free()
		_active_prototype = null
	var scenes: Array[PackedScene] = [
		RUNNING_BALANCE_SCENE,
		SUSPENDED_MOTOR_SCENE,
		LIVING_BELT_SCENE,
	]
	_active_prototype = scenes[_active_index].instantiate() as InteractionLabPrototype
	_active_prototype.name = "ActivePrototype"
	_active_prototype.initial_seed = _attempt_seed + _active_index * 101
	_active_prototype.notable_event.connect(_on_notable_event)
	_active_prototype.completed.connect(_on_completed)
	add_child(_active_prototype)
	_active_prototype.set_observer_metrics_visible(_metrics_visible)
	_camera.position = _active_prototype.recommended_camera_position()
	_camera.look_at(_active_prototype.recommended_camera_target(), Vector3.UP)
	_title_label.text = _active_prototype.display_name()
	_brief_label.text = _active_prototype.brief_text()
	_controls_label.text = _active_prototype.controls_text()
	_completion_seconds = -1.0
	_status_label.text = _formatted_status()
	_status_label.visible = _metrics_visible
	_rearm_world_input()


func _reset_active() -> void:
	if _active_prototype == null:
		return
	_attempt_seed += 1
	_active_prototype.reset_prototype(_attempt_seed + _active_index * 101)
	_completion_seconds = -1.0
	_status_label.text = _formatted_status()
	_status_label.visible = _metrics_visible
	_rearm_world_input()


func _on_notable_event(event_id: StringName, world_position: Vector3) -> void:
	_audio.play_cue(event_id, world_position)


func _on_completed(_prototype_id: StringName, elapsed_seconds: float) -> void:
	_completion_seconds = elapsed_seconds
	_status_label.text = _formatted_status()
	_status_label.visible = true


func _formatted_status() -> String:
	if _active_prototype == null:
		return ""
	var result: String = _active_prototype.short_status()
	if _completion_seconds >= 0.0:
		result += " · %.1f c · R — ещё попытка" % _completion_seconds
	return result


func _rearm_world_input() -> void:
	if _input_router == null:
		return
	_input_router.set_world_input_enabled(
		Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	)


func _build_environment() -> void:
	var environment: WorldEnvironment = WorldEnvironment.new()
	environment.name = "WorldEnvironment"
	var settings: Environment = Environment.new()
	settings.background_mode = Environment.BG_COLOR
	settings.background_color = Color("91bed5")
	settings.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	settings.ambient_light_color = Color("d9edf5")
	settings.ambient_light_energy = 0.72
	settings.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.environment = settings
	add_child(environment)

	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-54.0, -28.0, 0.0)
	sun.light_energy = 1.35
	sun.shadow_enabled = true
	add_child(sun)

	_camera = Camera3D.new()
	_camera.name = "LabCamera"
	_camera.fov = 54.0
	_camera.current = true
	add_child(_camera)


func _build_ui() -> void:
	var canvas: CanvasLayer = CanvasLayer.new()
	canvas.name = "LabInterface"
	add_child(canvas)

	var header: PanelContainer = PanelContainer.new()
	header.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	header.offset_left = 18.0
	header.offset_top = 16.0
	header.offset_right = -18.0
	header.offset_bottom = 120.0
	canvas.add_child(header)
	var header_box: VBoxContainer = VBoxContainer.new()
	header_box.add_theme_constant_override("separation", 4)
	header.add_child(header_box)
	_title_label = Label.new()
	_title_label.add_theme_font_size_override("font_size", 24)
	header_box.add_child(_title_label)
	_brief_label = Label.new()
	_brief_label.add_theme_font_size_override("font_size", 16)
	_brief_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	header_box.add_child(_brief_label)
	_status_label = Label.new()
	_status_label.add_theme_font_size_override("font_size", 17)
	_status_label.add_theme_color_override("font_color", Color("ffd166"))
	_status_label.visible = false
	header_box.add_child(_status_label)

	_help_panel = PanelContainer.new()
	_help_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_help_panel.offset_left = 18.0
	_help_panel.offset_top = -148.0
	_help_panel.offset_right = -18.0
	_help_panel.offset_bottom = -18.0
	canvas.add_child(_help_panel)
	var footer_box: VBoxContainer = VBoxContainer.new()
	footer_box.add_theme_constant_override("separation", 4)
	_help_panel.add_child(footer_box)
	_controls_label = Label.new()
	_controls_label.add_theme_font_size_override("font_size", 16)
	_controls_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	footer_box.add_child(_controls_label)
	var global_controls: Label = Label.new()
	global_controls.text = (
		"1/2/3 — прототипы · R — новый заход · H — скрыть помощь · "
		+ "M — метрики наблюдателя · Esc — освободить мышь"
	)
	global_controls.add_theme_font_size_override("font_size", 15)
	global_controls.add_theme_color_override("font_color", Color("b9cad5"))
	global_controls.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	footer_box.add_child(global_controls)
