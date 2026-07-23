class_name LivingBeltDefinition
extends Resource

const NODE_COUNT: int = 24

@export var constraint_iterations: int = 6
@export var gravity: float = 0.34
@export var verlet_damping: float = 0.985
@export var belt_radius: float = 0.055
@export var contact_tolerance: float = 0.13
@export var mouse_drag_scale: float = 0.006
@export var keyboard_drag_speed: float = 1.25
@export var success_hold_seconds: float = 0.8
@export var over_tension_seconds: float = 0.18
@export var drive_coverage_degrees: float = 160.0
@export var idler_coverage_degrees: float = 110.0
@export var tensioner_coverage_degrees: float = 70.0
@export var minimum_tension: float = 0.42
@export var maximum_tension: float = 0.72
