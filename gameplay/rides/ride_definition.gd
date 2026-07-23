class_name RideDefinition
extends Resource


@export var object_id: StringName = &"R00_UNDEFINED"
@export var display_name: String = "Undefined Ride"
@export var footprint_m: Vector2 = Vector2.ZERO
@export var operational_envelope_m: Vector3 = Vector3.ZERO
@export_range(0, 1000000, 1) var build_cost: int = 0
@export_range(0.0, 10000.0, 0.1) var power_kw: float = 0.0
@export_range(0, 256, 1) var capacity: int = 0
@export_range(0, 512, 1) var queue_capacity: int = 0
@export_range(0.1, 2.0, 0.05) var queue_spacing_m: float = 0.8
@export_range(0, 100, 1) var ticket_price: int = 0
@export_range(0.0, 600.0, 0.1) var load_time_s: float = 0.0
@export_range(0.0, 600.0, 0.1) var cycle_time_s: float = 0.0
@export_range(0.0, 600.0, 0.1) var unload_time_s: float = 0.0
