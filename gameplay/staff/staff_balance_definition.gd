class_name StaffBalanceDefinition
extends Resource


@export_range(0.0, 1.0, 0.005) var walking_energy_drain_per_s: float = 0.01
@export_range(0.0, 1.0, 0.005) var working_energy_drain_per_s: float = 0.055
@export_range(0.0, 100.0, 1.0) var low_energy_threshold: float = 30.0
@export_range(0.1, 1.0, 0.05) var low_energy_speed_factor: float = 0.85
@export_range(0.5, 10.0, 0.5) var task_reevaluation_s: float = 2.0
@export var skill_speed_factors: PackedFloat32Array = PackedFloat32Array([
	0.85,
	0.95,
	1.0,
	1.1,
	1.15,
])
@export_range(0, 500, 1) var ride_operator_wage: int = 90
@export_range(0, 500, 1) var vendor_wage: int = 85
@export_range(0, 500, 1) var cleaner_wage: int = 75
