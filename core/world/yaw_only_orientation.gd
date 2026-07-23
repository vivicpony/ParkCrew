class_name YawOnlyOrientation
extends RefCounted


const DIRECTION_EPSILON_SQUARED: float = 0.000001


static func apply_local_direction(node: Node3D, local_direction: Vector3) -> bool:
	if node == null:
		return false
	var next_yaw: float = node.rotation.y if is_finite(node.rotation.y) else 0.0
	var horizontal_direction := Vector2(local_direction.x, local_direction.z)
	var has_direction: bool = (
		local_direction.is_finite()
		and horizontal_direction.length_squared() > DIRECTION_EPSILON_SQUARED
	)
	if has_direction:
		# Guest and staff placeholder models use +Z as their authored front.
		next_yaw = atan2(horizontal_direction.x, horizontal_direction.y)
	node.rotation = Vector3(0.0, next_yaw, 0.0)
	return has_direction


static func basis_facing_direction(
	world_direction: Vector3,
	fallback_basis: Basis = Basis.IDENTITY
) -> Basis:
	var horizontal_direction := Vector2(world_direction.x, world_direction.z)
	if (
		not world_direction.is_finite()
		or horizontal_direction.length_squared() <= DIRECTION_EPSILON_SQUARED
	):
		var fallback_yaw: float = fallback_basis.get_euler().y
		return Basis.from_euler(Vector3(0.0, fallback_yaw, 0.0))
	var yaw: float = atan2(horizontal_direction.x, horizontal_direction.y)
	return Basis.from_euler(Vector3(0.0, yaw, 0.0))
