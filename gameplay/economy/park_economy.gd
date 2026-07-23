class_name ParkEconomy
extends Node


signal cash_changed(previous: int, current: int, reason: StringName)

@export var starting_cash: int = 8000

var cash: int = 0
var _network_revision: int = 0
var _last_applied_network_revision: int = -1


func _ready() -> void:
	cash = starting_cash
	_network_revision = 1
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)


func can_afford(amount: int) -> bool:
	return amount >= 0 and cash >= amount


func try_spend(amount: int, reason: StringName) -> bool:
	if not _is_authority() or not can_afford(amount):
		return false
	_set_cash_authoritative(cash - amount, reason)
	return true


func credit(amount: int, reason: StringName) -> void:
	assert(amount >= 0, "Credits cannot be negative")
	if not _is_authority():
		return
	_set_cash_authoritative(cash + amount, reason)


func debit(amount: int, reason: StringName) -> void:
	assert(amount >= 0, "Debits cannot be negative")
	if not _is_authority():
		return
	_set_cash_authoritative(cash - amount, reason)


func capture_persistent_state() -> Dictionary:
	return {
		"cash": cash,
		"loan": 0,
		"reputation": 0.0,
		"research_points": 0,
	}


func restore_persistent_state(value: Dictionary) -> Error:
	if not _is_authority():
		return ERR_UNAUTHORIZED
	var cash_value: Variant = value.get("cash")
	if typeof(cash_value) != TYPE_INT:
		return ERR_INVALID_DATA
	_set_cash_authoritative(cash_value as int, &"save_load")
	return OK


func _set_cash_authoritative(next_cash: int, reason: StringName) -> void:
	assert(_is_authority(), "Only the host or offline game may mutate park cash")
	var previous: int = cash
	cash = next_cash
	_network_revision += 1
	cash_changed.emit(previous, cash, reason)
	if multiplayer.has_multiplayer_peer() and not multiplayer.get_peers().is_empty():
		_apply_authoritative_cash.rpc(_network_revision, cash, String(reason))


func _send_snapshot_to_peer(peer_id: int) -> void:
	if not multiplayer.is_server() or peer_id <= 1:
		return
	_apply_authoritative_cash.rpc_id(
		peer_id,
		_network_revision,
		cash,
		"authoritative_snapshot"
	)


func _on_peer_connected(peer_id: int) -> void:
	if multiplayer.is_server():
		_send_snapshot_to_peer(peer_id)


func _on_connected_to_server() -> void:
	if _is_connected_client():
		_request_cash_snapshot.rpc_id(1)


func _is_authority() -> bool:
	return multiplayer.multiplayer_peer is OfflineMultiplayerPeer or multiplayer.is_server()


func _is_connected_client() -> bool:
	return (
		multiplayer.has_multiplayer_peer()
		and not multiplayer.is_server()
		and multiplayer.multiplayer_peer.get_connection_status()
		== MultiplayerPeer.CONNECTION_CONNECTED
	)


@rpc("any_peer", "call_remote", "reliable", 9)
func _request_cash_snapshot() -> void:
	if not multiplayer.is_server():
		return
	_send_snapshot_to_peer(multiplayer.get_remote_sender_id())


@rpc("authority", "call_remote", "reliable", 9)
func _apply_authoritative_cash(revision: int, next_cash: int, reason: String) -> void:
	if _is_authority() or revision <= _last_applied_network_revision:
		return
	_last_applied_network_revision = revision
	var previous: int = cash
	cash = next_cash
	cash_changed.emit(previous, cash, StringName(reason))
