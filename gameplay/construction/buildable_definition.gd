class_name BuildableDefinition
extends Resource


@export var object_id: StringName
@export var display_name: String
@export var scene: PackedScene
@export_range(0, 100000, 1) var cost: int
@export var footprint_m: Vector2 = Vector2.ONE
