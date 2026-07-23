class_name RunningBalanceDefinition
extends Resource

const SOCKET_COUNT: int = 6


@export_category("Arena")
@export_range(1.0, 12.0, 0.1) var arena_size_m: float = 8.0
@export_range(1.0, 6.0, 0.1) var disk_diameter_m: float = 4.8
@export_range(0.5, 3.0, 0.05) var socket_radius_m: float = 1.65
@export_range(0.5, 3.0, 0.05) var player_radial_limit_m: float = 2.1

@export_category("Seeded fault")
@export var fault_unit_vectors: Array[Vector2] = [
	Vector2(1.0, 0.0),
	Vector2(0.5, 0.8660254),
	Vector2(-0.5, 0.8660254),
	Vector2(-1.0, 0.0),
	Vector2(-0.5, -0.8660254),
	Vector2(0.5, -0.8660254),
]
@export var fault_strengths: Array[float] = [0.78, 0.90, 1.02]
@export_range(0.1, 2.0, 0.01) var counterweight_strength: float = 0.90
@export_range(0.0, 1.0, 0.01) var player_radial_influence: float = 0.18

@export_category("Crank")
@export_range(0.01, 1.0, 0.01) var correct_stroke_min_interval_s: float = 0.18
@export_range(0.05, 2.0, 0.01) var correct_stroke_max_interval_s: float = 0.80
@export_range(0.01, 1.0, 0.01) var correct_stroke_impulse_rad_s: float = 0.22
@export_range(0.0, 1.0, 0.01) var late_stroke_impulse_rad_s: float = 0.08
@export_range(0.0, 1.0, 0.01) var passive_drag_rad_s2: float = 0.08
@export_range(0.1, 5.0, 0.05) var brake_deceleration_rad_s2: float = 1.20
@export_range(0.1, 4.0, 0.05) var maximum_speed_rad_s: float = 1.60

@export_category("Diagnostic success")
@export_range(0.0, 3.0, 0.05) var work_speed_min_rad_s: float = 0.80
@export_range(0.0, 3.0, 0.05) var work_speed_max_rad_s: float = 1.25
@export_range(0.01, 1.0, 0.01) var maximum_balanced_imbalance: float = 0.22
@export_range(0.1, 10.0, 0.1) var required_stable_time_s: float = 1.50

@export_category("Intro and success test")
@export_range(0.0, 10.0, 0.1) var intro_duration_s: float = 2.0
@export_range(0.0, 2.0, 0.05) var intro_speed_rad_s: float = 0.55
@export_range(0.1, 10.0, 0.1) var success_test_duration_s: float = 3.0
@export_range(0.1, 5.0, 0.1) var success_acceleration_duration_s: float = 1.5
@export_range(0.1, 3.0, 0.05) var success_test_speed_rad_s: float = 1.40

@export_category("Overspeed limiter")
@export_range(0.1, 4.0, 0.05) var limiter_trigger_speed_rad_s: float = 1.45
@export_range(0.1, 4.0, 0.05) var limiter_release_speed_rad_s: float = 1.20
@export_range(0.1, 5.0, 0.05) var limiter_deceleration_rad_s2: float = 1.50
@export_range(0.0, 10.0, 0.1) var limiter_whistle_cooldown_s: float = 2.0

@export_category("Solo ratchet")
@export_range(0.1, 10.0, 0.1) var ratchet_hold_seconds: float = 6.0
@export_range(0.0, 3.0, 0.05) var ratchet_minimum_speed_rad_s: float = 0.35

@export_category("Counterweight handling")
@export_range(0.1, 5.0, 0.05) var pickup_distance_m: float = 1.40
@export_range(0.01, 1.0, 0.01) var socket_snap_distance_m: float = 0.22
@export_range(0.1, 5.0, 0.05) var maximum_socket_release_speed_mps: float = 1.50
@export_range(0.0, 1.0, 0.01) var socket_eject_distance_m: float = 0.25
@export_range(0.1, 5.0, 0.05) var player_move_speed_mps: float = 1.55
@export_range(1.0, 3.0, 0.05) var player_sprint_multiplier: float = 1.55
@export_range(0.0, 1.0, 0.01) var wrong_socket_extra_imbalance: float = 0.18
@export_range(0.01, 1.0, 0.01) var wrong_socket_second_tap_delay_s: float = 0.22

@export_category("Presentation model")
@export_range(0.1, 10.0, 0.1) var tilt_degrees_per_imbalance: float = 3.8
@export_range(0.1, 10.0, 0.1) var maximum_tilt_degrees: float = 4.0
@export_range(0.0, 5.0, 0.05) var tilt_visible_speed_min_rad_s: float = 0.35
@export_range(0.0, 5.0, 0.05) var tilt_full_speed_rad_s: float = 1.05
@export_range(0.01, 2.0, 0.01) var token_slide_speed_mps: float = 0.18
@export_range(0.0, 5.0, 0.05) var token_return_friction_per_s: float = 0.70
@export_range(0.0, 10.0, 0.1) var token_slide_tilt_threshold_degrees: float = 1.0
