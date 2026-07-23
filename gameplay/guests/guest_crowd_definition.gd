class_name GuestCrowdDefinition
extends Resource


@export_range(0.1, 5.0, 0.05) var walking_speed_mps: float = 1.45
@export_range(0.05, 1.0, 0.05) var simulation_step_s: float = 0.25
@export_range(1.0, 15.0, 0.5) var decision_interval_min_s: float = 3.0
@export_range(1.0, 15.0, 0.5) var decision_interval_max_s: float = 8.0
@export_range(1.0, 20.0, 0.5) var target_lock_s: float = 8.0
@export_range(0.1, 2.0, 0.05) var queue_spacing_m: float = 0.8
@export_range(0.0, 2.0, 0.05) var segment_preference_bonus: float = 0.85

@export_range(0.0, 100.0, 1.0) var fun_start_min: float = 55.0
@export_range(0.0, 100.0, 1.0) var fun_start_max: float = 85.0
@export_range(0.0, 1.0, 0.005) var fun_decay_per_s: float = 0.035
@export_range(0.0, 100.0, 1.0) var fun_critical: float = 25.0

@export_range(0.0, 100.0, 1.0) var thirst_start_min: float = 55.0
@export_range(0.0, 100.0, 1.0) var thirst_start_max: float = 100.0
@export_range(0.0, 1.0, 0.005) var thirst_decay_per_s: float = 0.06
@export_range(0.0, 100.0, 1.0) var thirst_need_fit_threshold: float = 40.0
@export_range(0.0, 100.0, 1.0) var thirst_critical: float = 20.0
@export_range(1.0, 300.0, 1.0) var drink_cooldown_s: float = 90.0

@export_range(0.0, 100.0, 1.0) var toilet_start_min: float = 70.0
@export_range(0.0, 100.0, 1.0) var toilet_start_max: float = 100.0
@export_range(0.0, 1.0, 0.005) var toilet_decay_per_s: float = 0.035
@export_range(0.0, 100.0, 1.0) var toilet_need_fit_threshold: float = 35.0
@export_range(0.0, 100.0, 1.0) var toilet_critical: float = 15.0
@export_range(1.0, 600.0, 1.0) var toilet_cooldown_s: float = 180.0

@export_range(0.0, 100.0, 1.0) var rest_start_min: float = 65.0
@export_range(0.0, 100.0, 1.0) var rest_start_max: float = 100.0
@export_range(0.0, 1.0, 0.005) var rest_decay_per_s: float = 0.025
@export_range(0.0, 100.0, 1.0) var rest_critical: float = 20.0
@export_range(0.0, 10.0, 0.1) var bench_rest_gain_per_s: float = 1.8
@export_range(1, 12, 1) var bench_capacity: int = 3
@export_range(1.0, 100.0, 1.0) var bench_coverage_m: float = 35.0
@export_range(1, 200, 1) var trash_bin_capacity: int = 30
@export_range(1.0, 100.0, 1.0) var trash_bin_coverage_m: float = 20.0

@export_range(1.0, 60.0, 0.5) var ride_visit_time_s: float = 18.0
@export_range(0.0, 100.0, 1.0) var ride_fun_gain: float = 42.0
@export_range(0.0, 100.0, 1.0) var drink_thirst_gain: float = 72.0
