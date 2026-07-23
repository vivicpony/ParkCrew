class_name WorkshopDefinition
extends Resource


@export var object_id: StringName = &"S11_WORKSHOP"
@export_range(0.1, 100.0, 0.1) var power_kw: float = 15.0
@export_range(1, 24, 1) var part_bin_count: int = 12
@export_range(1, 8, 1) var workbench_count: int = 2
@export_range(1, 480, 1) var spare_unit_capacity: int = 240
@export_range(0, 24, 1) var starting_drive_belts: int = 4
@export_range(1.0, 60.0, 1.0) var minimum_repair_time_s: float = 10.0
@export_range(1.0, 60.0, 1.0) var maximum_repair_time_s: float = 30.0
