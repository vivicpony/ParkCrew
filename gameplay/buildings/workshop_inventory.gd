class_name WorkshopInventory
extends Node3D


signal stock_changed(part_id: StringName, count: int)
signal peer_part_changed(peer_id: int, part_id: StringName, count: int)
signal local_carried_part_changed(part_id: StringName, count: int)
signal powered_state_changed(has_power: bool)
signal part_request_result(
	transaction_id: int,
	part_id: StringName,
	accepted: bool,
	stock_remaining: int,
	carried_count: int
)

const DRIVE_BELT: StringName = &"DRIVE_BELT"

static var _active_authority: WeakRef = null

@export var definition: WorkshopDefinition
@export_range(0.5, 6.0, 0.1) var pickup_radius_m: float = 3.25
@export var local_player_path: NodePath
@export var remote_player_replicator_path: NodePath
@export var power_grid_path: NodePath

@onready var _pickup_point: Marker3D = %PickupPoint
@onready var _status_label: Label3D = %StatusLabel
@onready var _power_grid := get_node_or_null(power_grid_path) as ParkPowerGrid

var _stock: Dictionary[StringName, int] = {}
var _carried_by_peer: Dictionary[int, Dictionary] = {}
var _client_carried_parts: Dictionary[StringName, int] = {}
var _last_transaction_by_peer: Dictionary[int, int] = {}
var _next_transaction_id: int = 1
var _visible_drive_belt_stock: int = 0
var _local_player: Node3D = null
var _remote_player_replicator: RemotePlayerReplicator = null
var has_power: bool = true


func _ready() -> void:
	assert(definition != null, "WorkshopInventory requires a WorkshopDefinition")
	assert(
		definition.minimum_repair_time_s <= definition.maximum_repair_time_s,
		"Workshop repair time range is invalid"
	)
	_stock[DRIVE_BELT] = definition.starting_drive_belts
	_visible_drive_belt_stock = definition.starting_drive_belts
	_local_player = get_node_or_null(local_player_path) as Node3D
	_remote_player_replicator = (
		get_node_or_null(remote_player_replicator_path) as RemotePlayerReplicator
	)
	if _power_grid != null:
		_power_grid.register_consumer(definition.object_id, self)
	if _is_authority():
		_active_authority = weakref(self)
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	add_to_group(&"inventory_sources")
	_update_status_label()


func _exit_tree() -> void:
	if _power_grid != null:
		_power_grid.unregister_consumer(definition.object_id, self)
	if _is_active_authority_instance(self):
		_active_authority = null


func current_power_draw_kw() -> float:
	return definition.power_kw


func set_power_available(value: bool) -> void:
	if has_power == value:
		return
	has_power = value
	powered_state_changed.emit(has_power)
	_update_status_label()


static func peer_has_part(peer_id: int, part_id: StringName, amount: int = 1) -> bool:
	var inventory: WorkshopInventory = _authority_instance()
	if inventory == null or amount <= 0:
		return false
	return inventory._peer_part_count(peer_id, part_id) >= amount


static func consume_peer_part(
	peer_id: int,
	part_id: StringName,
	amount: int = 1
) -> bool:
	var inventory: WorkshopInventory = _authority_instance()
	if inventory == null:
		return false
	return inventory._consume_peer_part_authoritative(peer_id, part_id, amount)


static func _authority_instance() -> WorkshopInventory:
	if _active_authority == null:
		return null
	var instance: Object = _active_authority.get_ref()
	if instance == null or not is_instance_valid(instance):
		_active_authority = null
		return null
	return instance as WorkshopInventory


static func _is_active_authority_instance(inventory: WorkshopInventory) -> bool:
	return _authority_instance() == inventory


func request_part(part_id: StringName, amount: int = 1) -> bool:
	if not has_power or amount <= 0 or not _is_known_part(part_id):
		return false
	var transaction_id: int = _next_transaction_id
	_next_transaction_id += 1
	if _is_authority():
		var local_peer_id: int = 1
		if multiplayer.has_multiplayer_peer():
			local_peer_id = multiplayer.get_unique_id()
		return _handle_part_request(local_peer_id, part_id, amount, transaction_id)
	if not _is_connected_client():
		return false
	_request_part_rpc.rpc_id(1, String(part_id), amount, transaction_id)
	return true


func request_part_for_peer(peer_id: int, part_id: StringName, amount: int = 1) -> bool:
	if not _is_authority() or not has_power or peer_id <= 0:
		return false
	return _grant_part_authoritative(peer_id, part_id, amount)


func can_request_part_local(part_id: StringName = DRIVE_BELT) -> bool:
	return has_power and _is_known_part(part_id) and visible_stock_count(part_id) > 0


func visible_stock_count(part_id: StringName) -> int:
	if _is_authority():
		return _stock.get(part_id, 0)
	if part_id == DRIVE_BELT:
		return _visible_drive_belt_stock
	return 0


func local_carried_part_count(part_id: StringName) -> int:
	if _is_authority():
		var local_peer_id: int = 1
		if multiplayer.has_multiplayer_peer():
			local_peer_id = multiplayer.get_unique_id()
		return _peer_part_count(local_peer_id, part_id)
	return _client_carried_parts.get(part_id, 0)


func pickup_prompt() -> String:
	if not has_power:
		return "Workshop - no power"
	var carried_count: int = local_carried_part_count(DRIVE_BELT)
	var available_count: int = visible_stock_count(DRIVE_BELT)
	if available_count <= 0:
		return "Workshop · Drive Belt out of stock"
	if carried_count > 0:
		return "[E] Pick up another Drive Belt · carrying ×%d" % carried_count
	return "[E] Pick up Drive Belt · %d available" % available_count


func item_count(part_id: StringName) -> int:
	if not _is_authority():
		return visible_stock_count(part_id)
	return _stock.get(part_id, 0)


func get_pickup_world_position() -> Vector3:
	return _pickup_point.global_position


func restock_item(part_id: StringName, amount: int) -> int:
	if not _is_authority() or amount <= 0 or not _is_known_part(part_id):
		return 0
	var current_total: int = _total_stock_units()
	var accepted: int = mini(amount, definition.spare_unit_capacity - current_total)
	if accepted <= 0:
		return 0
	_stock[part_id] = _stock.get(part_id, 0) + accepted
	stock_changed.emit(part_id, _stock[part_id])
	_broadcast_stock(part_id)
	_update_status_label()
	return accepted


func capture_persistent_state() -> Dictionary:
	var stock_state: Dictionary = {}
	for part_id: StringName in _stock:
		stock_state[String(part_id)] = _stock[part_id]
	var peer_state: Dictionary = {}
	for peer_id: int in _carried_by_peer:
		var parts: Dictionary = _carried_by_peer[peer_id]
		var serialized_parts: Dictionary = {}
		for part_key: Variant in parts:
			serialized_parts[String(part_key)] = int(parts[part_key])
		peer_state[str(peer_id)] = serialized_parts
	return {
		"has_power": has_power,
		"stock": stock_state,
		"carried_by_peer": peer_state,
	}


func restore_persistent_state(value: Dictionary) -> Error:
	if not _is_authority():
		return ERR_UNAUTHORIZED
	var stock_value: Variant = value.get("stock")
	var peer_value: Variant = value.get("carried_by_peer", {})
	var powered_value: Variant = value.get("has_power", true)
	if (
		typeof(stock_value) != TYPE_DICTIONARY
		or typeof(peer_value) != TYPE_DICTIONARY
		or typeof(powered_value) != TYPE_BOOL
	):
		return ERR_INVALID_DATA
	var next_stock: Dictionary[StringName, int] = {}
	var next_total: int = 0
	for part_key: Variant in stock_value as Dictionary:
		var part_id := StringName(String(part_key))
		var count: int = int((stock_value as Dictionary)[part_key])
		if not _is_known_part(part_id) or count < 0:
			return ERR_INVALID_DATA
		next_stock[part_id] = count
		next_total += count
	if next_total > definition.spare_unit_capacity:
		return ERR_INVALID_DATA
	if not next_stock.has(DRIVE_BELT):
		next_stock[DRIVE_BELT] = 0
	var next_carried: Dictionary[int, Dictionary] = {}
	for peer_key: Variant in peer_value as Dictionary:
		var peer_id: int = int(String(peer_key))
		var parts_value: Variant = (peer_value as Dictionary)[peer_key]
		if peer_id <= 0 or typeof(parts_value) != TYPE_DICTIONARY:
			return ERR_INVALID_DATA
		var parts: Dictionary[StringName, int] = {}
		for part_key: Variant in parts_value as Dictionary:
			var part_id := StringName(String(part_key))
			var count: int = int((parts_value as Dictionary)[part_key])
			if not _is_known_part(part_id) or count < 0:
				return ERR_INVALID_DATA
			parts[part_id] = count
		next_carried[peer_id] = parts
	_stock = next_stock
	_carried_by_peer = next_carried
	has_power = powered_value as bool
	_visible_drive_belt_stock = _stock.get(DRIVE_BELT, 0)
	stock_changed.emit(DRIVE_BELT, _visible_drive_belt_stock)
	_update_local_part_signal(DRIVE_BELT)
	_broadcast_stock(DRIVE_BELT)
	powered_state_changed.emit(has_power)
	_update_status_label()
	return OK


func _handle_part_request(
	peer_id: int,
	part_id: StringName,
	amount: int,
	transaction_id: int
) -> bool:
	var accepted: bool = false
	var last_transaction: int = _last_transaction_by_peer.get(peer_id, 0)
	if (
		transaction_id > last_transaction
		and has_power
		and amount > 0
		and amount <= 4
		and _is_known_part(part_id)
		and _is_peer_within_pickup(peer_id)
	):
		_last_transaction_by_peer[peer_id] = transaction_id
		accepted = _grant_part_authoritative(peer_id, part_id, amount)
	_send_request_result(peer_id, transaction_id, part_id, accepted)
	return accepted


func _grant_part_authoritative(
	peer_id: int,
	part_id: StringName,
	amount: int
) -> bool:
	if (
		peer_id <= 0
		or amount <= 0
		or not _is_known_part(part_id)
		or _stock.get(part_id, 0) < amount
	):
		return false
	_stock[part_id] -= amount
	var peer_parts: Dictionary = _carried_by_peer.get(peer_id, {})
	peer_parts[part_id] = int(peer_parts.get(part_id, 0)) + amount
	_carried_by_peer[peer_id] = peer_parts
	stock_changed.emit(part_id, _stock[part_id])
	peer_part_changed.emit(peer_id, part_id, int(peer_parts[part_id]))
	if _is_local_peer(peer_id):
		local_carried_part_changed.emit(part_id, int(peer_parts[part_id]))
	elif multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		_receive_peer_part_update.rpc_id(
			peer_id,
			String(part_id),
			int(peer_parts[part_id])
		)
	_broadcast_stock(part_id)
	_update_status_label()
	return true


func _consume_peer_part_authoritative(
	peer_id: int,
	part_id: StringName,
	amount: int
) -> bool:
	if not _is_authority() or amount <= 0 or not peer_has_part(peer_id, part_id, amount):
		return false
	var peer_parts: Dictionary = _carried_by_peer.get(peer_id, {})
	var next_count: int = int(peer_parts.get(part_id, 0)) - amount
	peer_parts[part_id] = next_count
	_carried_by_peer[peer_id] = peer_parts
	peer_part_changed.emit(peer_id, part_id, next_count)
	if _is_local_peer(peer_id):
		local_carried_part_changed.emit(part_id, next_count)
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server() and peer_id > 1:
		_receive_peer_part_update.rpc_id(peer_id, String(part_id), next_count)
	_update_status_label()
	return true


func _peer_part_count(peer_id: int, part_id: StringName) -> int:
	var peer_parts: Dictionary = _carried_by_peer.get(peer_id, {})
	return int(peer_parts.get(part_id, 0))


func _is_known_part(part_id: StringName) -> bool:
	return part_id == DRIVE_BELT


func _total_stock_units() -> int:
	var total: int = 0
	for count: int in _stock.values():
		total += count
	return total


func _is_peer_within_pickup(peer_id: int) -> bool:
	if not multiplayer.has_multiplayer_peer():
		return _local_player == null or (
			_local_player.global_position.distance_to(_pickup_point.global_position)
			<= pickup_radius_m
		)
	if peer_id == 1:
		return (
			_local_player != null
			and _local_player.global_position.distance_to(_pickup_point.global_position)
			<= pickup_radius_m
		)
	return (
		_remote_player_replicator != null
		and _remote_player_replicator.is_peer_within(
			peer_id,
			_pickup_point.global_position,
			pickup_radius_m
		)
	)


func _is_local_peer(peer_id: int) -> bool:
	if not multiplayer.has_multiplayer_peer():
		return peer_id == 1
	return peer_id == multiplayer.get_unique_id()


func _send_request_result(
	peer_id: int,
	transaction_id: int,
	part_id: StringName,
	accepted: bool
) -> void:
	var stock_remaining: int = _stock.get(part_id, 0)
	var carried_count: int = _peer_part_count(peer_id, part_id)
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server() and peer_id > 1:
		_receive_part_request_result.rpc_id(
			peer_id,
			transaction_id,
			String(part_id),
			accepted,
			stock_remaining,
			carried_count
		)
	else:
		part_request_result.emit(
			transaction_id,
			part_id,
			accepted,
			stock_remaining,
			carried_count
		)


func _broadcast_stock(part_id: StringName) -> void:
	_visible_drive_belt_stock = _stock.get(DRIVE_BELT, 0)
	if (
		multiplayer.has_multiplayer_peer()
		and multiplayer.is_server()
		and not multiplayer.get_peers().is_empty()
	):
		_receive_stock_update.rpc(String(part_id), _stock.get(part_id, 0))


func _update_local_part_signal(part_id: StringName) -> void:
	local_carried_part_changed.emit(part_id, local_carried_part_count(part_id))


func _on_peer_connected(peer_id: int) -> void:
	if not multiplayer.is_server() or peer_id <= 1:
		return
	_receive_stock_update.rpc_id(peer_id, String(DRIVE_BELT), _stock.get(DRIVE_BELT, 0))
	_receive_peer_part_update.rpc_id(
		peer_id,
		String(DRIVE_BELT),
		_peer_part_count(peer_id, DRIVE_BELT)
	)


func _on_peer_disconnected(peer_id: int) -> void:
	_last_transaction_by_peer.erase(peer_id)
	_carried_by_peer.erase(peer_id)


func _is_authority() -> bool:
	return not multiplayer.has_multiplayer_peer() or multiplayer.is_server()


func _is_connected_client() -> bool:
	return (
		multiplayer.has_multiplayer_peer()
		and not multiplayer.is_server()
		and multiplayer.multiplayer_peer.get_connection_status()
		== MultiplayerPeer.CONNECTION_CONNECTED
	)


func _update_status_label() -> void:
	if _status_label == null:
		return
	if not has_power:
		_status_label.text = "WORKSHOP\nPOWER OFF"
		_status_label.modulate = Color(1.0, 0.45, 0.22)
		return
	_status_label.text = "WORKSHOP\nDrive Belt ×%d" % visible_stock_count(DRIVE_BELT)
	_status_label.modulate = Color(1.0, 0.88, 0.42)


@rpc("any_peer", "call_remote", "reliable", 6)
func _request_part_rpc(
	part_id_value: String,
	amount: int,
	transaction_id: int
) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id <= 1:
		return
	_handle_part_request(sender_id, StringName(part_id_value), amount, transaction_id)


@rpc("authority", "call_remote", "reliable", 6)
func _receive_part_request_result(
	transaction_id: int,
	part_id_value: String,
	accepted: bool,
	stock_remaining: int,
	carried_count: int
) -> void:
	var part_id := StringName(part_id_value)
	if not _is_known_part(part_id) or stock_remaining < 0 or carried_count < 0:
		return
	_visible_drive_belt_stock = stock_remaining
	_client_carried_parts[part_id] = carried_count
	stock_changed.emit(part_id, stock_remaining)
	local_carried_part_changed.emit(part_id, carried_count)
	part_request_result.emit(
		transaction_id,
		part_id,
		accepted,
		stock_remaining,
		carried_count
	)
	_update_status_label()


@rpc("authority", "call_remote", "reliable", 6)
func _receive_stock_update(part_id_value: String, count: int) -> void:
	var part_id := StringName(part_id_value)
	if not _is_known_part(part_id) or count < 0:
		return
	if part_id == DRIVE_BELT:
		_visible_drive_belt_stock = count
	stock_changed.emit(part_id, count)
	_update_status_label()


@rpc("authority", "call_remote", "reliable", 6)
func _receive_peer_part_update(part_id_value: String, count: int) -> void:
	var part_id := StringName(part_id_value)
	if not _is_known_part(part_id) or count < 0:
		return
	_client_carried_parts[part_id] = count
	local_carried_part_changed.emit(part_id, count)
	_update_status_label()
