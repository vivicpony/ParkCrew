class_name DrinkKioskDefinition
extends Resource


@export var object_id: StringName = &"S02_DRINK"
@export_range(0.1, 100.0, 0.1) var power_kw: float = 4.0
@export_range(1, 96, 1) var stock_capacity: int = 48
@export_range(1, 24, 1) var crate_size: int = 8
@export_range(1, 12, 1) var crate_count: int = 6
@export_range(0.1, 20.0, 0.1) var service_time_s: float = 4.0
@export_range(0.0, 10.0, 0.1) var no_ice_service_penalty_s: float = 1.5
@export_range(0.1, 2.0, 0.05) var queue_spacing_m: float = 0.8
@export_range(1, 64, 1) var queue_capacity: int = 24
@export_range(0, 96, 1) var low_stock_threshold: int = 14
