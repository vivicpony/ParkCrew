class_name PoweredParkLamp
extends Node3D


const NOMINAL_POWER_KW: float = 0.2

@export var power_grid_path: NodePath = NodePath("../../../MatchSystems/PowerGrid")

@onready var _light: OmniLight3D = get_node_or_null("Body/Light") as OmniLight3D
@onready var _lamp_mesh: MeshInstance3D = get_node_or_null("Body/Lamp") as MeshInstance3D

var _power_grid: ParkPowerGrid
var _has_power: bool = true


func _ready() -> void:
	_power_grid = get_node_or_null(power_grid_path) as ParkPowerGrid
	if _power_grid != null:
		_power_grid.register_consumer(StringName(name), self)
	_apply_power_visual()


func _exit_tree() -> void:
	if _power_grid != null:
		_power_grid.unregister_consumer(StringName(name))


func current_power_draw_kw() -> float:
	return NOMINAL_POWER_KW


func set_power_available(value: bool) -> void:
	_has_power = value
	_apply_power_visual()


func _apply_power_visual() -> void:
	if _light != null:
		_light.visible = _has_power
	if _lamp_mesh == null:
		return
	var source := _lamp_mesh.material_override as StandardMaterial3D
	if source == null:
		return
	var material := source.duplicate() as StandardMaterial3D
	material.emission_enabled = _has_power
	_lamp_mesh.material_override = material
