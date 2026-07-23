class_name RemotePlayerAvatar
extends Node3D


@export_range(1, 64, 1) var peer_id: int = 1
@export_range(1.0, 30.0, 0.5) var interpolation_speed: float = 14.0

@onready var _body: MeshInstance3D = %Body
@onready var _label: Label3D = %PeerLabel

var _target_position: Vector3
var _target_yaw: float = 0.0
var _has_target: bool = false


func _ready() -> void:
	_label.text = "CREW %d" % peer_id
	var material := StandardMaterial3D.new()
	material.albedo_color = Color.from_hsv(fmod(float(peer_id) * 0.173, 1.0), 0.62, 0.92)
	_body.material_override = material


func _process(delta: float) -> void:
	if not _has_target:
		return
	var weight: float = 1.0 - exp(-interpolation_speed * delta)
	position = position.lerp(_target_position, weight)
	rotation.y = lerp_angle(rotation.y, _target_yaw, weight)


func set_target(next_position: Vector3, next_yaw: float, snap: bool = false) -> void:
	_target_position = next_position
	_target_yaw = next_yaw
	if snap or not _has_target:
		position = next_position
		rotation.y = next_yaw
	_has_target = true
