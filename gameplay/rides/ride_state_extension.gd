class_name RideStateExtension
extends Node3D


func manages_repair_timing() -> bool:
	return false


func capture_ride_extension_state() -> Dictionary:
	return {}


func validate_ride_extension_state(_value: Dictionary) -> Error:
	return OK


func restore_ride_extension_state(_value: Dictionary) -> Error:
	return OK
