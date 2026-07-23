class_name GddCoordinates
extends RefCounted


static func to_godot(gdd_position: Vector3) -> Vector3:
	return Vector3(gdd_position.x, gdd_position.z, -gdd_position.y)


static func to_gdd(godot_position: Vector3) -> Vector3:
	return Vector3(godot_position.x, -godot_position.z, godot_position.y)


static func map_position(gdd_xy: Vector2, origin_gdd_xy: Vector2 = Vector2.ZERO) -> Vector3:
	var local: Vector2 = gdd_xy - origin_gdd_xy
	return Vector3(local.x, 0.0, -local.y)

