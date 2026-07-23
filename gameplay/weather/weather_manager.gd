class_name WeatherManager
extends Node3D


signal weather_changed(previous: Weather, current: Weather)

enum Weather {
	CLEAR,
	LIGHT_RAIN,
}

@export var phase_manager_path: NodePath
@export var rain_particles_path: NodePath
@export_range(10.0, 600.0, 1.0) var rain_duration_s: float = 180.0

@onready var _phase_manager: GamePhaseManager = get_node(phase_manager_path) as GamePhaseManager
@onready var _rain_particles: GPUParticles3D = get_node(rain_particles_path) as GPUParticles3D

var current_weather: Weather = Weather.CLEAR
var weather_remaining_s: float = 0.0
var _last_rain_day: int = 0


func _ready() -> void:
	_phase_manager.phase_changed.connect(_on_phase_changed)
	multiplayer.peer_connected.connect(_on_peer_connected)
	_apply_visual_state()


func _process(delta: float) -> void:
	if multiplayer.has_multiplayer_peer() and not multiplayer.is_server():
		return
	if current_weather == Weather.CLEAR:
		return
	weather_remaining_s = maxf(weather_remaining_s - delta, 0.0)
	if weather_remaining_s <= 0.0:
		_set_weather(Weather.CLEAR, 0.0)


func weather_name() -> String:
	return Weather.keys()[current_weather].capitalize()


func outdoor_demand_multiplier() -> float:
	return 0.75 if current_weather == Weather.LIGHT_RAIN else 1.0


func outdoor_wear_multiplier() -> float:
	return 1.15 if current_weather == Weather.LIGHT_RAIN else 1.0


func rain_occurred_today() -> bool:
	return _last_rain_day == _phase_manager.day_number


func capture_persistent_state() -> Dictionary:
	return {
		"weather": current_weather,
		"remaining_s": weather_remaining_s,
		"last_rain_day": _last_rain_day,
	}


func restore_persistent_state(value: Dictionary) -> Error:
	var weather_value: int = value.get("weather", -1)
	var remaining_value: float = value.get("remaining_s", -1.0)
	if weather_value < 0 or weather_value >= Weather.size() or remaining_value < 0.0:
		return ERR_INVALID_DATA
	_last_rain_day = maxi(int(value.get("last_rain_day", 0)), 0)
	_set_weather(weather_value as Weather, remaining_value)
	return OK


func start_vertical_slice_rain() -> void:
	if multiplayer.has_multiplayer_peer() and not multiplayer.is_server():
		return
	_last_rain_day = _phase_manager.day_number
	_set_weather(Weather.LIGHT_RAIN, rain_duration_s)


func _on_phase_changed(_previous: GamePhaseManager.Phase, current: GamePhaseManager.Phase) -> void:
	if multiplayer.has_multiplayer_peer() and not multiplayer.is_server():
		return
	if current == GamePhaseManager.Phase.PREPARATION:
		_set_weather(Weather.CLEAR, 0.0)
	elif current == GamePhaseManager.Phase.PEAK and _last_rain_day != _phase_manager.day_number:
		start_vertical_slice_rain()


func _set_weather(next_weather: Weather, duration_s: float) -> void:
	var previous: Weather = current_weather
	current_weather = next_weather
	weather_remaining_s = maxf(duration_s, 0.0)
	_apply_visual_state()
	if previous != current_weather:
		weather_changed.emit(previous, current_weather)
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		_apply_authoritative_weather.rpc(current_weather, weather_remaining_s, _last_rain_day)


func _apply_visual_state() -> void:
	if _rain_particles != null:
		_rain_particles.emitting = current_weather == Weather.LIGHT_RAIN


func _on_peer_connected(peer_id: int) -> void:
	if multiplayer.is_server():
		_apply_authoritative_weather.rpc_id(
			peer_id,
			current_weather,
			weather_remaining_s,
			_last_rain_day
		)


@rpc("authority", "call_remote", "reliable", 2)
func _apply_authoritative_weather(weather_value: int, remaining_s: float, rain_day: int) -> void:
	var previous: Weather = current_weather
	current_weather = weather_value as Weather
	weather_remaining_s = maxf(remaining_s, 0.0)
	_last_rain_day = maxi(rain_day, 0)
	_apply_visual_state()
	if previous != current_weather:
		weather_changed.emit(previous, current_weather)
