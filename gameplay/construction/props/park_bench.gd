class_name ParkBench
extends Node3D


const CAPACITY: int = 3
const REST_GAIN_PER_SECOND: float = 1.8

var _seated_guest_ids: Array[int] = []


func _ready() -> void:
	add_to_group(&"park_bench")


func has_available_seat() -> bool:
	return _seated_guest_ids.size() < CAPACITY


func try_seat_guest(guest_id: int) -> bool:
	if guest_id < 0 or _seated_guest_ids.has(guest_id) or not has_available_seat():
		return false
	_seated_guest_ids.append(guest_id)
	return true


func release_guest(guest_id: int) -> bool:
	var seat_index: int = _seated_guest_ids.find(guest_id)
	if seat_index < 0:
		return false
	_seated_guest_ids.remove_at(seat_index)
	return true


func seat_world_position(guest_id: int) -> Vector3:
	var seat_index: int = _seated_guest_ids.find(guest_id)
	if seat_index < 0:
		seat_index = _seated_guest_ids.size() % CAPACITY
	var marker := get_node_or_null("Seat%d" % seat_index) as Marker3D
	return marker.global_position if marker != null else global_position


func seated_guest_count() -> int:
	return _seated_guest_ids.size()
