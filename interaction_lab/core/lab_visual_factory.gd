class_name InteractionLabVisualFactory
extends RefCounted


static func material(color: Color, metallic: float = 0.0, roughness: float = 0.72) -> StandardMaterial3D:
	var result: StandardMaterial3D = StandardMaterial3D.new()
	result.albedo_color = color
	result.metallic = metallic
	result.roughness = roughness
	return result


static func box(
	size: Vector3,
	color: Color,
	node_name: String = "Box",
	position: Vector3 = Vector3.ZERO
) -> MeshInstance3D:
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	var instance: MeshInstance3D = MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.position = position
	instance.material_override = material(color)
	return instance


static func cylinder(
	radius: float,
	height: float,
	color: Color,
	node_name: String = "Cylinder",
	position: Vector3 = Vector3.ZERO
) -> MeshInstance3D:
	var mesh: CylinderMesh = CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 24
	var instance: MeshInstance3D = MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.position = position
	instance.material_override = material(color)
	return instance


static func sphere(
	radius: float,
	color: Color,
	node_name: String = "Sphere",
	position: Vector3 = Vector3.ZERO
) -> MeshInstance3D:
	var mesh: SphereMesh = SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 20
	mesh.rings = 10
	var instance: MeshInstance3D = MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.position = position
	instance.material_override = material(color)
	return instance


static func label(
	text: String,
	position: Vector3,
	font_size: int = 36,
	color: Color = Color.WHITE
) -> Label3D:
	var result: Label3D = Label3D.new()
	result.text = text
	result.position = position
	result.font_size = font_size
	result.modulate = color
	result.outline_size = 8
	result.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	result.no_depth_test = true
	return result


static func line_between(
	start: Vector3,
	end: Vector3,
	radius: float,
	color: Color,
	node_name: String = "Link"
) -> MeshInstance3D:
	var delta: Vector3 = end - start
	var result: MeshInstance3D = cylinder(radius, maxf(delta.length(), 0.001), color, node_name)
	result.position = (start + end) * 0.5
	result.quaternion = Quaternion(Vector3.UP, delta.normalized())
	return result
