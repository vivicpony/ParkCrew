class_name InteractionLabPrototype
extends Node3D

signal completed(prototype_id: StringName, elapsed_seconds: float)
signal notable_event(event_id: StringName, world_position: Vector3)

var elapsed_seconds: float = 0.0
var attempt_count: int = 0
var initial_seed: int = 0


func prototype_id() -> StringName:
	return &"unimplemented"


func display_name() -> String:
	return "Unimplemented prototype"


func hypothesis() -> String:
	return "No hypothesis"


func brief_text() -> String:
	return "Make the mechanism work."


func controls_text() -> String:
	return ""


func reset_prototype(_seed: int) -> void:
	elapsed_seconds = 0.0
	attempt_count += 1


func simulate_tick(delta: float, _input_frame: InteractionLabInputFrame) -> void:
	elapsed_seconds += delta


func snapshot() -> Dictionary:
	return {
		"prototype_id": prototype_id(),
		"elapsed_seconds": snappedf(elapsed_seconds, 0.0001),
		"complete": is_complete(),
	}


func is_complete() -> bool:
	return false


func short_status() -> String:
	return "Experiment in progress"


func recommended_camera_position() -> Vector3:
	return Vector3(0.0, 6.8, 9.5)


func recommended_camera_target() -> Vector3:
	return Vector3(0.0, 0.9, 0.0)


func set_observer_metrics_visible(_visible: bool) -> void:
	pass
