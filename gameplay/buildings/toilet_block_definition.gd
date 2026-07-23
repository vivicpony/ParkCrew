class_name ToiletBlockDefinition
extends Resource


@export var object_id: StringName = &"S07_TOILET"
@export_range(0.1, 100.0, 0.1) var power_kw: float = 5.0
@export_range(1, 16, 1) var stall_count: int = 8
@export_range(1, 16, 1) var starting_open_stall_count: int = 4
@export_range(1, 12, 1) var sink_count: int = 4
@export_range(1.0, 90.0, 0.5) var average_use_time_s: float = 28.0
@export_range(1, 300, 1) var soap_capacity: int = 100
@export_range(1, 400, 1) var paper_capacity: int = 160
@export_range(0.0, 100.0, 1.0) var refusal_cleanliness: float = 35.0
@export_range(0.0, 100.0, 1.0) var cleaning_trigger: float = 70.0
@export_range(0.1, 20.0, 0.1) var cleaning_time_s: float = 4.0
@export_range(0.0, 100.0, 1.0) var cleaning_gain: float = 45.0
@export_range(0.0, 20.0, 0.5) var cleanliness_cost_per_guest: float = 3.0
@export_range(0.0, 1.0, 0.05) var restock_trigger_ratio: float = 0.3
@export_range(0.1, 2.0, 0.05) var queue_spacing_m: float = 0.8
@export_range(1, 96, 1) var queue_capacity: int = 40
