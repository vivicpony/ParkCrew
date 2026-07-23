class_name NetworkSession
extends Node


signal session_state_changed(previous: SessionState, current: SessionState)
signal peer_joined(peer_id: int)
signal peer_left(peer_id: int)
signal connection_failed(message: String)

enum SessionState {
	OFFLINE,
	HOSTING,
	CONNECTING,
	CONNECTED,
}

const SERVER_PEER_ID: int = 1

@export_range(1024, 65535, 1) var default_port: int = 27341
@export_range(1, 4, 1) var max_players: int = 4

var state: SessionState = SessionState.OFFLINE
var peers: Dictionary[int, bool] = {}


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func host_game(port: int = default_port) -> Error:
	leave_game()
	var peer := ENetMultiplayerPeer.new()
	var error: Error = peer.create_server(port, max_players - 1)
	if error != OK:
		connection_failed.emit("Unable to host UDP port %d: %s" % [port, error_string(error)])
		return error
	multiplayer.multiplayer_peer = peer
	peers[SERVER_PEER_ID] = true
	_set_state(SessionState.HOSTING)
	print("NetworkSession: hosting UDP %d as peer 1" % port)
	return OK


func join_game(address: String = "127.0.0.1", port: int = default_port) -> Error:
	leave_game()
	var peer := ENetMultiplayerPeer.new()
	var error: Error = peer.create_client(address, port)
	if error != OK:
		connection_failed.emit("Unable to connect to %s:%d: %s" % [address, port, error_string(error)])
		return error
	multiplayer.multiplayer_peer = peer
	_set_state(SessionState.CONNECTING)
	print("NetworkSession: connecting to %s:%d" % [address, port])
	return OK


func leave_game() -> void:
	if state != SessionState.OFFLINE and multiplayer.has_multiplayer_peer():
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	peers.clear()
	_set_state(SessionState.OFFLINE)


func is_online() -> bool:
	return state != SessionState.OFFLINE


func status_text() -> String:
	match state:
		SessionState.HOSTING:
			return "Host · %d/%d peers" % [peers.size(), max_players]
		SessionState.CONNECTING:
			return "Connecting"
		SessionState.CONNECTED:
			return "Client · peer %d" % multiplayer.get_unique_id()
		_:
			return "Offline"


func _set_state(next_state: SessionState) -> void:
	if state == next_state:
		return
	var previous: SessionState = state
	state = next_state
	session_state_changed.emit(previous, state)


func _on_peer_connected(peer_id: int) -> void:
	peers[peer_id] = true
	peer_joined.emit(peer_id)
	print("NetworkSession: peer %d connected" % peer_id)


func _on_peer_disconnected(peer_id: int) -> void:
	peers.erase(peer_id)
	peer_left.emit(peer_id)
	print("NetworkSession: peer %d disconnected" % peer_id)


func _on_connected_to_server() -> void:
	peers[SERVER_PEER_ID] = true
	peers[multiplayer.get_unique_id()] = true
	_set_state(SessionState.CONNECTED)
	print("NetworkSession: connected as peer %d" % multiplayer.get_unique_id())


func _on_connection_failed() -> void:
	connection_failed.emit("Connection attempt failed")
	leave_game()
	print("NetworkSession: connection failed")


func _on_server_disconnected() -> void:
	connection_failed.emit("Host disconnected")
	leave_game()
	print("NetworkSession: host disconnected")
