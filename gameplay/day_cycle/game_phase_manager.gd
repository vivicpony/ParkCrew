class_name GamePhaseManager
extends Node


signal phase_changed(previous: Phase, current: Phase)
signal day_completed(day_number: int)

enum Phase {
	PREPARATION,
	OPENING,
	MAIN_SHIFT,
	PEAK,
	CLOSING,
	SUMMARY,
}

@export var schedule: DayScheduleDefinition
@export var auto_start: bool = true

var current_phase: Phase = Phase.PREPARATION
var elapsed_in_phase_s: float = 0.0
var elapsed_in_day_s: float = 0.0
var day_number: int = 1
var is_running: bool = false
var _network_revision: int = 0
var _last_applied_network_revision: int = -1
var _next_transaction_id: int = 1
var _last_transaction_by_peer: Dictionary[int, int] = {}


func _ready() -> void:
	assert(schedule != null, "GamePhaseManager requires a DayScheduleDefinition")
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	if auto_start:
		start_day()


func _process(delta: float) -> void:
	if not is_running:
		return
	if not _is_authority():
		# Clients only estimate the clock between reliable host snapshots. They
		# never cross a phase boundary on their own.
		elapsed_in_phase_s = minf(
			elapsed_in_phase_s + delta,
			schedule.duration_for_phase(current_phase)
		)
		elapsed_in_day_s = minf(elapsed_in_day_s + delta, schedule.total_duration_s())
		return
	elapsed_in_phase_s += delta
	elapsed_in_day_s += delta
	if elapsed_in_phase_s >= schedule.duration_for_phase(current_phase):
		advance_phase()


func start_day() -> void:
	if not _is_authority():
		return
	current_phase = Phase.PREPARATION
	elapsed_in_phase_s = 0.0
	elapsed_in_day_s = 0.0
	is_running = true
	_mark_authoritative_change()


func advance_phase() -> void:
	if not _is_authority() or not is_running:
		return
	var previous: Phase = current_phase
	if current_phase == Phase.SUMMARY:
		is_running = false
		_mark_authoritative_change()
		return
	current_phase = (current_phase + 1) as Phase
	elapsed_in_phase_s = 0.0
	phase_changed.emit(previous, current_phase)
	if current_phase == Phase.SUMMARY:
		day_completed.emit(day_number)
	_mark_authoritative_change()


func start_next_day() -> bool:
	if _is_authority():
		return _start_next_day_authoritative()
	if not _is_connected_client():
		return false
	var transaction_id: int = _next_transaction_id
	_next_transaction_id += 1
	_request_start_next_day.rpc_id(1, transaction_id)
	return true


func _start_next_day_authoritative() -> bool:
	if current_phase != Phase.SUMMARY:
		return false
	var previous: Phase = current_phase
	day_number += 1
	current_phase = Phase.PREPARATION
	elapsed_in_phase_s = 0.0
	elapsed_in_day_s = 0.0
	is_running = true
	phase_changed.emit(previous, current_phase)
	_mark_authoritative_change()
	return true


func phase_name() -> String:
	return Phase.keys()[current_phase].capitalize()


func phase_remaining_s() -> float:
	return maxf(schedule.duration_for_phase(current_phase) - elapsed_in_phase_s, 0.0)


func capture_persistent_state() -> Dictionary:
	return {
		"act": 1,
		"day": day_number,
		"phase": current_phase,
		"elapsed_in_phase_s": elapsed_in_phase_s,
		"elapsed_in_day_s": elapsed_in_day_s,
		"is_running": is_running,
		"objectives": [],
	}


func restore_persistent_state(value: Dictionary) -> Error:
	if not _is_authority():
		return ERR_UNAUTHORIZED
	var next_day: int = value.get("day", 0)
	var next_phase: int = value.get("phase", -1)
	var next_phase_elapsed: float = value.get("elapsed_in_phase_s", -1.0)
	var next_day_elapsed: float = value.get("elapsed_in_day_s", -1.0)
	if (
		next_day < 1
		or next_phase < 0
		or next_phase >= Phase.size()
		or next_phase_elapsed < 0.0
		or next_day_elapsed < 0.0
	):
		return ERR_INVALID_DATA
	var previous: Phase = current_phase
	day_number = next_day
	current_phase = next_phase as Phase
	elapsed_in_phase_s = next_phase_elapsed
	elapsed_in_day_s = next_day_elapsed
	is_running = value.get("is_running", true)
	if previous != current_phase:
		phase_changed.emit(previous, current_phase)
	_mark_authoritative_change()
	return OK


func _mark_authoritative_change() -> void:
	if not _is_authority():
		return
	_network_revision += 1
	if multiplayer.has_multiplayer_peer() and not multiplayer.get_peers().is_empty():
		_send_authoritative_snapshot.rpc(
			_network_revision,
			day_number,
			current_phase,
			elapsed_in_phase_s,
			elapsed_in_day_s,
			is_running
		)


func _send_snapshot_to_peer(peer_id: int) -> void:
	if not multiplayer.is_server() or peer_id <= 1:
		return
	_send_authoritative_snapshot.rpc_id(
		peer_id,
		_network_revision,
		day_number,
		current_phase,
		elapsed_in_phase_s,
		elapsed_in_day_s,
		is_running
	)


func _on_peer_connected(peer_id: int) -> void:
	if multiplayer.is_server():
		_send_snapshot_to_peer(peer_id)


func _on_peer_disconnected(peer_id: int) -> void:
	_last_transaction_by_peer.erase(peer_id)


func _on_connected_to_server() -> void:
	if _is_connected_client():
		_request_day_snapshot.rpc_id(1)


func _is_authority() -> bool:
	return multiplayer.multiplayer_peer is OfflineMultiplayerPeer or multiplayer.is_server()


func _is_connected_client() -> bool:
	return (
		multiplayer.has_multiplayer_peer()
		and not multiplayer.is_server()
		and multiplayer.multiplayer_peer.get_connection_status()
		== MultiplayerPeer.CONNECTION_CONNECTED
	)


@rpc("any_peer", "call_remote", "reliable", 8)
func _request_day_snapshot() -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	_send_snapshot_to_peer(sender_id)


@rpc("any_peer", "call_remote", "reliable", 8)
func _request_start_next_day(transaction_id: int) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id <= 1 or transaction_id <= 0:
		return
	var last_transaction_id: int = _last_transaction_by_peer.get(sender_id, 0)
	if transaction_id <= last_transaction_id:
		return
	_last_transaction_by_peer[sender_id] = transaction_id
	_start_next_day_authoritative()


@rpc("authority", "call_remote", "reliable", 8)
func _send_authoritative_snapshot(
	revision: int,
	next_day: int,
	next_phase: int,
	next_phase_elapsed_s: float,
	next_day_elapsed_s: float,
	next_is_running: bool
) -> void:
	if _is_authority() or revision <= _last_applied_network_revision:
		return
	if (
		next_day < 1
		or next_phase < 0
		or next_phase >= Phase.size()
		or next_phase_elapsed_s < 0.0
		or next_day_elapsed_s < 0.0
	):
		return
	_last_applied_network_revision = revision
	var previous: Phase = current_phase
	day_number = next_day
	current_phase = next_phase as Phase
	elapsed_in_phase_s = minf(
		next_phase_elapsed_s,
		schedule.duration_for_phase(current_phase)
	)
	elapsed_in_day_s = minf(next_day_elapsed_s, schedule.total_duration_s())
	is_running = next_is_running
	if previous != current_phase:
		phase_changed.emit(previous, current_phase)
