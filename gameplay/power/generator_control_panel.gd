class_name GeneratorControlPanel
extends Interactable3D


enum PanelAction {
	START_SOURCE,
	RESET_BREAKER,
}

@export var power_grid_path: NodePath
@export var status_light_path: NodePath
@export var status_label_path: NodePath
@export_range(1.0, 6.0, 0.1) var interaction_radius_m: float = 3.0

@onready var power_grid: ParkPowerGrid = get_node(power_grid_path) as ParkPowerGrid
@onready var _status_light: MeshInstance3D = get_node_or_null(status_light_path) as MeshInstance3D
@onready var _status_label: Label3D = get_node_or_null(status_label_path) as Label3D

var _next_transaction_id: int = 1
var _last_transaction_by_peer: Dictionary[int, int] = {}


func _ready() -> void:
	assert(power_grid != null, "GeneratorControlPanel requires a ParkPowerGrid")
	power_grid.source_online_changed.connect(_on_source_online_changed)
	power_grid.grid_state_changed.connect(_on_grid_state_changed)
	power_grid.load_updated.connect(_on_load_updated)
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	_update_status_light()


func can_interact(_interactor: Node) -> bool:
	return (
		not power_grid.source_online
		or power_grid.state == ParkPowerGrid.GridState.TRIPPED
	)


func interaction_prompt(_interactor: Node) -> String:
	if not power_grid.source_online:
		return "[E] Start main generator"
	if power_grid.state == ParkPowerGrid.GridState.TRIPPED:
		return "[E] Reset main breaker"
	return "Generator - %.1f / %.1f kW - %s" % [
		power_grid.current_draw_kw,
		power_grid.available_power_kw(),
		power_grid.state_name(),
	]


func interact(interactor: Node) -> bool:
	if not can_interact(interactor):
		return false
	var action: PanelAction = (
		PanelAction.START_SOURCE
		if not power_grid.source_online
		else PanelAction.RESET_BREAKER
	)
	if not request_panel_action(action):
		return false
	interaction_completed.emit(interactor)
	return true


func request_start_generator() -> bool:
	return request_panel_action(PanelAction.START_SOURCE)


func request_panel_action(action: PanelAction) -> bool:
	if not multiplayer.has_multiplayer_peer() or multiplayer.is_server():
		return _perform_authoritative_action(action)
	var transaction_id: int = _next_transaction_id
	_next_transaction_id += 1
	_request_panel_action.rpc_id(1, transaction_id, action)
	return true


func _perform_authoritative_action(action: PanelAction) -> bool:
	var changed: bool = false
	match action:
		PanelAction.START_SOURCE:
			changed = power_grid.set_source_online(true)
		PanelAction.RESET_BREAKER:
			changed = power_grid.reset_breaker()
	if changed:
		_broadcast_reliable_snapshot()
	return changed


func _is_peer_near_panel(peer_id: int) -> bool:
	if peer_id == 1:
		return true
	var replicator := get_tree().get_first_node_in_group(
		&"remote_player_replicator"
	) as RemotePlayerReplicator
	return (
		replicator != null
		and replicator.is_peer_within(peer_id, global_position, interaction_radius_m)
	)


func _broadcast_reliable_snapshot(peer_id: int = 0) -> void:
	if not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return
	if peer_id > 0:
		_apply_grid_reliable_snapshot.rpc_id(
			peer_id,
			power_grid.source_online,
			power_grid.state,
			power_grid.current_draw_kw,
			power_grid.energy_used_kwh_equivalent
		)
	else:
		_apply_grid_reliable_snapshot.rpc(
			power_grid.source_online,
			power_grid.state,
			power_grid.current_draw_kw,
			power_grid.energy_used_kwh_equivalent
		)


func _broadcast_load_snapshot() -> void:
	if not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return
	_apply_grid_load_snapshot.rpc(
		power_grid.source_online,
		power_grid.state,
		power_grid.current_draw_kw,
		power_grid.energy_used_kwh_equivalent
	)


func _apply_snapshot(
	is_online: bool,
	state_value: int,
	draw_kw: float,
	energy_kwh: float
) -> void:
	if multiplayer.is_server():
		return
	power_grid.apply_authoritative_snapshot(
		is_online,
		state_value,
		draw_kw,
		energy_kwh
	)
	_update_status_light()


func _update_status_light() -> void:
	_update_status_label()
	if _status_light == null:
		return
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.emission_enabled = true
	if not power_grid.source_online:
		material.albedo_color = Color(0.55, 0.06, 0.04)
		material.emission = Color(0.55, 0.01, 0.0)
	elif power_grid.state == ParkPowerGrid.GridState.TRIPPED:
		material.albedo_color = Color(1.0, 0.25, 0.02)
		material.emission = Color(1.0, 0.08, 0.0)
	elif power_grid.state in [
		ParkPowerGrid.GridState.CAPACITY_WARNING,
		ParkPowerGrid.GridState.OVERLOAD,
		ParkPowerGrid.GridState.BROWNOUT,
	]:
		material.albedo_color = Color(1.0, 0.72, 0.04)
		material.emission = Color(0.8, 0.35, 0.0)
	else:
		material.albedo_color = Color(0.05, 0.9, 0.24)
		material.emission = Color(0.0, 0.65, 0.08)
	material.emission_energy_multiplier = 2.0
	_status_light.material_override = material


func _update_status_label() -> void:
	if _status_label == null:
		return
	if not power_grid.source_online:
		_status_label.text = "GENERATOR\nMAIN POWER OFFLINE"
		_status_label.modulate = Color(1.0, 0.4, 0.22)
	elif power_grid.state == ParkPowerGrid.GridState.TRIPPED:
		_status_label.text = "GENERATOR\nBREAKER TRIPPED"
		_status_label.modulate = Color(1.0, 0.55, 0.2)
	else:
		_status_label.text = "GENERATOR\n%s · %.1f kW" % [
			power_grid.state_name().to_upper(),
			power_grid.current_draw_kw,
		]
		_status_label.modulate = Color(0.48, 0.95, 0.58)


func _on_source_online_changed(_is_online: bool) -> void:
	_update_status_light()
	_broadcast_reliable_snapshot()


func _on_grid_state_changed(
	_previous: ParkPowerGrid.GridState,
	_current: ParkPowerGrid.GridState
) -> void:
	_update_status_light()
	_broadcast_reliable_snapshot()


func _on_load_updated(_draw_kw: float, _available_kw: float) -> void:
	_update_status_label()
	_broadcast_load_snapshot()


func _on_peer_connected(peer_id: int) -> void:
	if multiplayer.is_server():
		_broadcast_reliable_snapshot(peer_id)


func _on_peer_disconnected(peer_id: int) -> void:
	_last_transaction_by_peer.erase(peer_id)


@rpc("any_peer", "call_remote", "reliable", 15)
func _request_panel_action(transaction_id: int, action_value: int) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	var last_transaction: int = _last_transaction_by_peer.get(sender_id, 0)
	if (
		sender_id <= 1
		or transaction_id <= last_transaction
		or action_value < 0
		or action_value >= PanelAction.size()
	):
		return
	_last_transaction_by_peer[sender_id] = transaction_id
	if not _is_peer_near_panel(sender_id):
		return
	_perform_authoritative_action(action_value as PanelAction)


@rpc("authority", "call_remote", "reliable", 15)
func _apply_grid_reliable_snapshot(
	is_online: bool,
	state_value: int,
	draw_kw: float,
	energy_kwh: float
) -> void:
	_apply_snapshot(is_online, state_value, draw_kw, energy_kwh)


@rpc("authority", "call_remote", "unreliable_ordered", 15)
func _apply_grid_load_snapshot(
	is_online: bool,
	state_value: int,
	draw_kw: float,
	energy_kwh: float
) -> void:
	_apply_snapshot(is_online, state_value, draw_kw, energy_kwh)
