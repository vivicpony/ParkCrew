class_name ConstructionManager
extends Node3D


signal build_mode_changed(is_active: bool)
signal blueprint_changed(display_name: String, cost: int)
signal object_placed(object_id: StringName, runtime_id: String)

@export var player_path: NodePath
@export var economy_path: NodePath
@export var ledger_path: NodePath
@export var phase_manager_path: NodePath
@export var park_parent_path: NodePath
@export var definitions: Array[BuildableDefinition] = []
@export var map_half_extents: Vector2 = Vector2(59.0, 44.0)
@export_range(0.1, 2.0, 0.1) var grid_size_m: float = 0.5
@export_range(1.0, 40.0, 0.5) var max_remote_placement_distance_m: float = 25.0
@export_range(0.0, 1.0, 0.05) var minimum_object_gap_m: float = 0.1

@onready var _player: PlayerController = get_node(player_path) as PlayerController
@onready var _economy: ParkEconomy = get_node(economy_path) as ParkEconomy
@onready var _ledger: DailyFinanceLedger = get_node(ledger_path) as DailyFinanceLedger
@onready var _phase_manager: GamePhaseManager = get_node(phase_manager_path) as GamePhaseManager
@onready var _park_parent: Node3D = get_node(park_parent_path) as Node3D

var is_build_mode_active: bool = false
var selected_blueprint_index: int = 0
var placed_count: int = 0
var _placement_rotation_y: float = 0.0
var _ghost: MeshInstance3D
var _can_place_current: bool = false
var _next_runtime_index: int = 1
var _next_transaction_id: int = 1
var _last_transaction_by_peer: Dictionary[int, int] = {}
var _placed_records: Array[Dictionary] = []


func _ready() -> void:
	assert(not definitions.is_empty(), "ConstructionManager requires build definitions")
	assert(_player != null and _economy != null and _ledger != null and _park_parent != null)
	_create_ghost()
	_phase_manager.phase_changed.connect(_on_phase_changed)
	multiplayer.peer_connected.connect(_on_peer_connected)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"build_mode"):
		_set_build_mode(not is_build_mode_active)
		get_viewport().set_input_as_handled()
	elif is_build_mode_active and event.is_action_pressed(&"build_cycle"):
		selected_blueprint_index = (selected_blueprint_index + 1) % definitions.size()
		_update_ghost_footprint()
		blueprint_changed.emit(current_definition().display_name, current_definition().cost)
		get_viewport().set_input_as_handled()
	elif is_build_mode_active and event.is_action_pressed(&"build_rotate"):
		_placement_rotation_y = fposmod(_placement_rotation_y + PI * 0.5, TAU)
		_ghost.rotation.y = _placement_rotation_y
		get_viewport().set_input_as_handled()
	elif (
		is_build_mode_active
		and event is InputEventMouseButton
		and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT
		and (event as InputEventMouseButton).pressed
	):
		_request_current_placement()
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if not is_build_mode_active:
		return
	_update_ghost_position()


func current_definition() -> BuildableDefinition:
	return definitions[selected_blueprint_index]


func status_text() -> String:
	if not is_build_mode_active:
		return "[B] Build mode"
	var definition: BuildableDefinition = current_definition()
	return "BUILD  ·  %s  ·  $%d  ·  [LMB] place  [Tab] next  [R] rotate  [B] close" % [
		definition.display_name,
		definition.cost,
	]


func request_placement(
	definition_index: int,
	local_position: Vector3,
	rotation_y: float = 0.0
) -> bool:
	if definition_index < 0 or definition_index >= definitions.size():
		return false
	if not multiplayer.has_multiplayer_peer() or multiplayer.is_server():
		return _place_authoritative(definition_index, local_position, rotation_y)
	var transaction_id: int = _next_transaction_id
	_next_transaction_id += 1
	_request_placement.rpc_id(
		1,
		transaction_id,
		definition_index,
		local_position,
		rotation_y
	)
	return true


func capture_persistent_state() -> Dictionary:
	return {
		"placed_count": placed_count,
		"next_runtime_index": _next_runtime_index,
		"objects": _records_with_feature_state(),
	}


func _records_with_feature_state() -> Array[Dictionary]:
	var records: Array[Dictionary] = []
	for stored_record: Dictionary in _placed_records:
		var record: Dictionary = stored_record.duplicate(true)
		var runtime_id: String = record.get("runtime_id", "")
		var instance: Node = _park_parent.get_node_or_null(NodePath(runtime_id))
		if instance != null and instance.has_method(&"capture_persistent_state"):
			var feature_state: Variant = instance.call(&"capture_persistent_state")
			if typeof(feature_state) == TYPE_DICTIONARY:
				record["feature_state"] = (feature_state as Dictionary).duplicate(true)
		records.append(record)
	return records


func restore_persistent_state(value: Dictionary) -> Error:
	var objects_value: Variant = value.get("objects")
	if typeof(objects_value) != TYPE_ARRAY:
		return ERR_INVALID_DATA
	for child: Node in _park_parent.get_children():
		if child.has_meta(&"construction_runtime"):
			child.free()
	_placed_records.clear()
	placed_count = 0
	for record_value: Variant in objects_value as Array:
		if typeof(record_value) != TYPE_DICTIONARY:
			return ERR_INVALID_DATA
		var record: Dictionary = record_value as Dictionary
		if not _spawn_from_record(record, true):
			return ERR_INVALID_DATA
	_next_runtime_index = maxi(int(value.get("next_runtime_index", placed_count + 1)), 1)
	return OK


func _set_build_mode(value: bool) -> void:
	is_build_mode_active = value
	_player.set_world_tool_input_enabled(not value)
	_ghost.visible = value
	build_mode_changed.emit(value)
	if value:
		blueprint_changed.emit(current_definition().display_name, current_definition().cost)


func _create_ghost() -> void:
	_ghost = MeshInstance3D.new()
	_ghost.name = "PlacementGhost"
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(0.2, 0.95, 0.55, 0.42)
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ghost.material_override = material
	_ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ghost.visible = false
	add_child(_ghost)
	_update_ghost_footprint()


func _update_ghost_footprint() -> void:
	var mesh := BoxMesh.new()
	var footprint: Vector2 = current_definition().footprint_m
	mesh.size = Vector3(footprint.x, 0.08, footprint.y)
	_ghost.mesh = mesh


func _update_ghost_position() -> void:
	var camera: Camera3D = _player.camera_pivot.get_node("Camera3D") as Camera3D
	var origin: Vector3 = camera.global_position
	var direction: Vector3 = -camera.global_transform.basis.z.normalized()
	_can_place_current = false
	if direction.y >= -0.02:
		_set_ghost_validity(false)
		return
	var distance_to_ground: float = -origin.y / direction.y
	if distance_to_ground < 0.5 or distance_to_ground > 24.0:
		_set_ghost_validity(false)
		return
	var world_position: Vector3 = origin + direction * distance_to_ground
	var local_position: Vector3 = _park_parent.to_local(world_position)
	local_position.x = snappedf(local_position.x, grid_size_m)
	local_position.y = 0.18
	local_position.z = snappedf(local_position.z, grid_size_m)
	_ghost.global_position = _park_parent.to_global(local_position)
	_ghost.rotation.y = _placement_rotation_y
	var footprint: Vector2 = current_definition().footprint_m
	_can_place_current = (
		absf(local_position.x) + footprint.x * 0.5 <= map_half_extents.x
		and absf(local_position.z) + footprint.y * 0.5 <= map_half_extents.y
		and _economy.can_afford(current_definition().cost)
	)
	_set_ghost_validity(_can_place_current)


func _set_ghost_validity(is_valid: bool) -> void:
	var material := _ghost.material_override as StandardMaterial3D
	material.albedo_color = (
		Color(0.2, 0.95, 0.55, 0.42) if is_valid else Color(1.0, 0.18, 0.12, 0.42)
	)


func _request_current_placement() -> void:
	if not _can_place_current:
		return
	var local_position: Vector3 = _park_parent.to_local(_ghost.global_position)
	request_placement(selected_blueprint_index, local_position, _placement_rotation_y)


func _place_authoritative(definition_index: int, local_position: Vector3, rotation_y: float) -> bool:
	if definition_index < 0 or definition_index >= definitions.size():
		return false
	var definition: BuildableDefinition = definitions[definition_index]
	if (
		_phase_manager.current_phase == GamePhaseManager.Phase.SUMMARY
		or not _economy.can_afford(definition.cost)
		or not _is_placement_valid(definition, local_position, rotation_y)
	):
		return false
	var normalized_rotation_y: float = fposmod(rotation_y + PI, TAU) - PI
	var runtime_id: String = "BUILD-%06d" % _next_runtime_index
	_next_runtime_index += 1
	var record: Dictionary = {
		"runtime_id": runtime_id,
		"object_id": String(definition.object_id),
		"position": [local_position.x, 0.0, local_position.z],
		"rotation_y": normalized_rotation_y,
	}
	if not _spawn_from_record(record, true):
		return false
	_ledger.record_expense(&"construction", definition.cost, definition.object_id)
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		_spawn_remote.rpc(record)
	return true


func _is_placement_valid(
	definition: BuildableDefinition,
	local_position: Vector3,
	rotation_y: float
) -> bool:
	if not local_position.is_finite() or not is_finite(rotation_y):
		return false
	var candidate_extents: Vector2 = _rotated_footprint_extents(
		definition.footprint_m,
		rotation_y
	)
	if (
		absf(local_position.x) + candidate_extents.x > map_half_extents.x
		or absf(local_position.z) + candidate_extents.y > map_half_extents.y
	):
		return false
	for record: Dictionary in _placed_records:
		var existing_position_value: Variant = record.get("position")
		if (
			typeof(existing_position_value) != TYPE_ARRAY
			or (existing_position_value as Array).size() != 3
		):
			continue
		var existing_definition: BuildableDefinition = _find_definition(
			StringName(record.get("object_id", ""))
		)
		if existing_definition == null:
			continue
		var existing_position_components: Array = existing_position_value as Array
		var existing_position := Vector2(
			float(existing_position_components[0]),
			float(existing_position_components[2])
		)
		if not existing_position.is_finite():
			continue
		var existing_rotation_y: float = float(record.get("rotation_y", 0.0))
		if not is_finite(existing_rotation_y):
			continue
		var existing_extents: Vector2 = _rotated_footprint_extents(
			existing_definition.footprint_m,
			existing_rotation_y
		)
		var separation := Vector2(
			absf(local_position.x - existing_position.x),
			absf(local_position.z - existing_position.y)
		)
		if (
			separation.x < candidate_extents.x + existing_extents.x + minimum_object_gap_m
			and separation.y < candidate_extents.y + existing_extents.y + minimum_object_gap_m
		):
			return false
	return true


func _rotated_footprint_extents(footprint: Vector2, rotation_y: float) -> Vector2:
	var cosine: float = absf(cos(rotation_y))
	var sine: float = absf(sin(rotation_y))
	return Vector2(
		(footprint.x * cosine + footprint.y * sine) * 0.5,
		(footprint.x * sine + footprint.y * cosine) * 0.5
	)


func _is_peer_within_placement_reach(peer_id: int, local_position: Vector3) -> bool:
	var replicator := get_tree().get_first_node_in_group(
		&"remote_player_replicator"
	) as RemotePlayerReplicator
	return (
		replicator != null
		and replicator.is_peer_within(
			peer_id,
			_park_parent.to_global(local_position),
			max_remote_placement_distance_m
		)
	)


func _spawn_from_record(record: Dictionary, append_record: bool) -> bool:
	var definition: BuildableDefinition = _find_definition(StringName(record.get("object_id", "")))
	var position_value: Variant = record.get("position")
	if definition == null or typeof(position_value) != TYPE_ARRAY or (position_value as Array).size() != 3:
		return false
	var instance := definition.scene.instantiate() as Node3D
	if instance == null:
		return false
	var runtime_id: String = record.get("runtime_id", "")
	instance.name = runtime_id
	instance.set_meta(&"construction_runtime", true)
	var components: Array = position_value as Array
	instance.position = Vector3(float(components[0]), float(components[1]), float(components[2]))
	instance.rotation.y = float(record.get("rotation_y", 0.0))
	_park_parent.add_child(instance)
	if record.has("feature_state"):
		var feature_state: Variant = record["feature_state"]
		if (
			typeof(feature_state) != TYPE_DICTIONARY
			or not instance.has_method(&"restore_persistent_state")
			or int(instance.call(&"restore_persistent_state", feature_state as Dictionary)) != OK
		):
			instance.free()
			return false
	if append_record:
		_placed_records.append(record.duplicate(true))
	placed_count += 1
	object_placed.emit(definition.object_id, runtime_id)
	return true


func _find_definition(object_id: StringName) -> BuildableDefinition:
	for definition: BuildableDefinition in definitions:
		if definition.object_id == object_id:
			return definition
	return null


func _on_peer_connected(peer_id: int) -> void:
	if multiplayer.is_server():
		for record: Dictionary in _records_with_feature_state():
			_spawn_remote.rpc_id(peer_id, record)


func _on_phase_changed(_previous: GamePhaseManager.Phase, current: GamePhaseManager.Phase) -> void:
	if current == GamePhaseManager.Phase.SUMMARY and is_build_mode_active:
		_set_build_mode(false)


@rpc("any_peer", "call_remote", "reliable", 3)
func _request_placement(
	transaction_id: int,
	definition_index: int,
	local_position: Vector3,
	rotation_y: float
) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	var last_transaction: int = _last_transaction_by_peer.get(sender_id, 0)
	if (
		sender_id <= 1
		or transaction_id <= last_transaction
		or not local_position.is_finite()
		or not is_finite(rotation_y)
	):
		return
	_last_transaction_by_peer[sender_id] = transaction_id
	if not _is_peer_within_placement_reach(sender_id, local_position):
		return
	_place_authoritative(definition_index, local_position, rotation_y)


@rpc("authority", "call_remote", "reliable", 3)
func _spawn_remote(record: Dictionary) -> void:
	var runtime_id: String = record.get("runtime_id", "")
	if _park_parent.has_node(runtime_id):
		return
	_spawn_from_record(record, true)
