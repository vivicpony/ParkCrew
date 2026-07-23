class_name UtilityCartDefinition
extends Resource


@export_category("Identity")
@export var object_id: StringName = &"V00_UNDEFINED"

@export_category("Physical specification")
@export_range(0.1, 10.0, 0.05) var length_m: float = 1.0
@export_range(0.1, 10.0, 0.05) var width_m: float = 1.0
@export_range(0.1, 10.0, 0.05) var height_m: float = 1.0
@export_range(1.0, 2000.0, 1.0) var mass_kg: float = 1.0
@export_range(1, 8, 1) var seat_count: int = 1
@export_range(1.0, 1000.0, 1.0) var maximum_payload_kg: float = 1.0

@export_category("Authoritative driving")
@export_range(0.1, 30.0, 0.1) var service_road_max_speed_mps: float = 1.0
@export_range(0.1, 30.0, 0.1) var public_zone_max_speed_mps: float = 1.0
@export_range(0.1, 10.0, 0.1) var crowd_max_speed_mps: float = 1.0
@export_range(0.1, 15.0, 0.1) var reverse_max_speed_mps: float = 1.0
@export_range(0.5, 20.0, 0.1) var turning_radius_m: float = 1.0
@export_range(0.1, 20.0, 0.1) var acceleration_mps2: float = 1.0
@export_range(0.1, 30.0, 0.1) var service_brake_mps2: float = 1.0
@export_range(0.1, 30.0, 0.1) var emergency_brake_mps2: float = 1.0
@export_range(0.1, 10.0, 0.1) var coast_deceleration_mps2: float = 1.0
@export_range(0.0, 1.0, 0.01) var steering_deadzone: float = 0.05
@export_range(0.0, 1.0, 0.01) var throttle_deadzone: float = 0.05

@export_category("Interaction")
@export_range(0.5, 8.0, 0.1) var driver_interaction_distance_m: float = 1.0

@export_category("Networking")
@export_range(1.0, 60.0, 1.0) var authoritative_tick_rate_hz: float = 1.0
@export_range(1.0, 30.0, 1.0) var input_send_rate_hz: float = 1.0
@export_range(1.0, 30.0, 1.0) var transform_replication_rate_hz: float = 1.0
@export_range(0.05, 2.0, 0.05) var input_timeout_s: float = 0.5
@export_range(1.0, 40.0, 0.5) var interpolation_speed: float = 1.0
@export_range(0.5, 50.0, 0.5) var network_snap_distance_m: float = 1.0
