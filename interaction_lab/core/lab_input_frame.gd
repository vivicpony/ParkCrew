class_name InteractionLabInputFrame
extends RefCounted

var mouse_delta: Vector2 = Vector2.ZERO

var mouse_primary_held: bool = false
var mouse_primary_pressed: bool = false
var mouse_primary_released: bool = false
var mouse_secondary_held: bool = false
var mouse_secondary_pressed: bool = false
var mouse_secondary_released: bool = false
var mouse_tertiary_held: bool = false
var mouse_tertiary_pressed: bool = false
var mouse_tertiary_released: bool = false

var p2_axis: Vector2 = Vector2.ZERO
var p2_primary_held: bool = false
var p2_primary_pressed: bool = false
var p2_primary_released: bool = false
var p2_secondary_held: bool = false
var p2_secondary_pressed: bool = false
var p2_secondary_released: bool = false
var p2_aux_left_held: bool = false
var p2_aux_left_pressed: bool = false
var p2_aux_right_held: bool = false
var p2_aux_right_pressed: bool = false

var fixture_held: bool = false
var fixture_pressed: bool = false
var fixture_released: bool = false


func has_active_input() -> bool:
	return (
		not mouse_delta.is_zero_approx()
		or mouse_primary_held
		or mouse_secondary_held
		or mouse_tertiary_held
		or not p2_axis.is_zero_approx()
		or p2_primary_held
		or p2_secondary_held
		or p2_aux_left_held
		or p2_aux_right_held
		or fixture_held
	)
