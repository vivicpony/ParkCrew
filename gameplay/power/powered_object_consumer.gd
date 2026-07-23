class_name PoweredObjectConsumer
extends Node


signal powered_state_changed(has_power: bool)

@export var definition: PowerConsumerDefinition
@export var runtime_consumer_id: StringName
@export var power_grid_path: NodePath
@export var controlled_node_paths: Array[NodePath] = []

var has_power: bool = true
var _power_grid: ParkPowerGrid = null
var _registered_consumer_id: StringName


func _ready() -> void:
	assert(definition != null, "PoweredObjectConsumer requires a definition")
	if not power_grid_path.is_empty():
		var resolved_grid := get_node_or_null(power_grid_path) as ParkPowerGrid
		if resolved_grid != null:
			bind_to_power_grid(resolved_grid, runtime_consumer_id)
	_apply_power_state()


func _exit_tree() -> void:
	_unregister_from_grid()


func bind_to_power_grid(grid: ParkPowerGrid, consumer_id: StringName = &"") -> bool:
	if grid == null or definition == null:
		return false
	var next_consumer_id: StringName = _resolve_consumer_id(consumer_id)
	if next_consumer_id.is_empty():
		return false
	if _power_grid == grid and _registered_consumer_id == next_consumer_id:
		return true
	_unregister_from_grid()
	_power_grid = grid
	_registered_consumer_id = next_consumer_id
	runtime_consumer_id = next_consumer_id
	if not _power_grid.register_consumer(_registered_consumer_id, self):
		_power_grid = null
		_registered_consumer_id = &""
		return false
	return true


func current_power_draw_kw() -> float:
	return definition.power_kw if definition != null else 0.0


func set_power_available(value: bool) -> void:
	var changed: bool = has_power != value
	has_power = value
	_apply_power_state()
	if changed:
		powered_state_changed.emit(has_power)


func capture_persistent_state() -> Dictionary:
	return {
		"consumer_id": String(_registered_consumer_id),
		"has_power": has_power,
	}


func restore_persistent_state(value: Dictionary) -> Error:
	var powered_value: Variant = value.get("has_power")
	if typeof(powered_value) != TYPE_BOOL:
		return ERR_INVALID_DATA
	set_power_available(powered_value as bool)
	return OK


func _unregister_from_grid() -> void:
	if _power_grid != null and not _registered_consumer_id.is_empty():
		_power_grid.unregister_consumer(_registered_consumer_id, self)
	_power_grid = null
	_registered_consumer_id = &""


func _resolve_consumer_id(requested_id: StringName) -> StringName:
	if not requested_id.is_empty():
		return requested_id
	if not runtime_consumer_id.is_empty():
		return runtime_consumer_id
	if has_meta(&"construction_runtime"):
		return StringName(name)
	var parent := get_parent()
	if parent != null and parent.has_meta(&"construction_runtime"):
		return StringName(parent.name)
	return definition.object_id


func _apply_power_state() -> void:
	for target_path: NodePath in controlled_node_paths:
		var target := get_node_or_null(target_path) as Node3D
		if target != null:
			target.visible = has_power
