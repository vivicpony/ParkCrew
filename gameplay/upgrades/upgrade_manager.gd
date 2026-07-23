class_name UpgradeManager
extends Node


signal upgrade_installed(upgrade_id: StringName)
signal upgrade_purchase_failed(message: String)
signal selected_upgrade_changed(upgrade_id: StringName)

const FAST_GATES_ID: StringName = &"FAST_GATES"
const WEATHER_CANOPY_ID: StringName = &"WEATHER_CANOPY"
const UPGRADE_IDS: Array[StringName] = [FAST_GATES_ID, WEATHER_CANOPY_ID]

@export var phase_manager_path: NodePath
@export var economy_path: NodePath
@export var carousel_path: NodePath
@export_range(0, 10000, 1) var fast_gates_cost: int = 250
@export_range(0, 10000, 1) var weather_canopy_cost: int = 250

@onready var _phase_manager: GamePhaseManager = get_node(phase_manager_path) as GamePhaseManager
@onready var _economy: ParkEconomy = get_node(economy_path) as ParkEconomy
@onready var _carousel: RideStateMachine = get_node(carousel_path) as RideStateMachine

var _next_transaction_id: int = 1
var _last_transaction_by_peer: Dictionary[int, int] = {}
var _selected_upgrade_index: int = 0


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	_refresh_upgrade_visuals()


func _unhandled_input(event: InputEvent) -> void:
	if _phase_manager.current_phase != GamePhaseManager.Phase.SUMMARY:
		return
	if event.is_action_pressed(&"upgrade_cycle"):
		cycle_selected_upgrade()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"upgrade_purchase"):
		request_selected_purchase()
		get_viewport().set_input_as_handled()


func cycle_selected_upgrade() -> void:
	_selected_upgrade_index = wrapi(_selected_upgrade_index + 1, 0, UPGRADE_IDS.size())
	selected_upgrade_changed.emit(selected_upgrade_id())


func selected_upgrade_id() -> StringName:
	return UPGRADE_IDS[_selected_upgrade_index]


func request_selected_purchase() -> bool:
	return request_upgrade_purchase(selected_upgrade_id())


func request_fast_gates_purchase() -> bool:
	return request_upgrade_purchase(FAST_GATES_ID)


func request_upgrade_purchase(upgrade_id: StringName) -> bool:
	if not UPGRADE_IDS.has(upgrade_id) or _carousel.has_upgrade(upgrade_id):
		return false
	if not multiplayer.has_multiplayer_peer() or multiplayer.is_server():
		return _purchase_upgrade_authoritative(upgrade_id)
	var transaction_id: int = _next_transaction_id
	_next_transaction_id += 1
	_request_upgrade.rpc_id(1, upgrade_id, transaction_id)
	return true


func offer_text() -> String:
	if _phase_manager.current_phase != GamePhaseManager.Phase.SUMMARY:
		return ""
	var lines := PackedStringArray(["REINVEST  ·  [I] choose  ·  [U] buy"])
	for upgrade_id: StringName in UPGRADE_IDS:
		var marker: String = ">" if upgrade_id == selected_upgrade_id() else " "
		var status: String = (
			"INSTALLED"
			if _carousel.has_upgrade(upgrade_id)
			else "$%d" % _upgrade_cost(upgrade_id)
		)
		lines.append("%s %s  ·  %s  ·  %s" % [
			marker,
			_upgrade_display_name(upgrade_id),
			_upgrade_benefit(upgrade_id),
			status,
		])
	return "\n".join(lines)


func capture_persistent_state() -> Dictionary:
	return {
		"fast_gates_installed": _carousel.has_upgrade(FAST_GATES_ID),
		"installed_upgrades": Array(_carousel.installed_upgrades),
	}


func restore_persistent_state(value: Dictionary) -> Error:
	var installed_value: Variant = value.get("installed_upgrades")
	if installed_value == null:
		if typeof(value.get("fast_gates_installed")) != TYPE_BOOL:
			return ERR_INVALID_DATA
		installed_value = [FAST_GATES_ID] if bool(value["fast_gates_installed"]) else []
	if typeof(installed_value) != TYPE_ARRAY:
		return ERR_INVALID_DATA
	for upgrade_value: Variant in installed_value as Array:
		var upgrade_id := StringName(upgrade_value)
		if UPGRADE_IDS.has(upgrade_id):
			_carousel.install_upgrade(upgrade_id)
	_refresh_upgrade_visuals()
	return OK


func _purchase_upgrade_authoritative(upgrade_id: StringName) -> bool:
	if not UPGRADE_IDS.has(upgrade_id) or _carousel.has_upgrade(upgrade_id):
		return false
	if _phase_manager.current_phase != GamePhaseManager.Phase.SUMMARY:
		upgrade_purchase_failed.emit("Upgrades are purchased in the end-of-day summary")
		return false
	if not _economy.try_spend(
		_upgrade_cost(upgrade_id),
		StringName("upgrade_%s" % String(upgrade_id).to_lower())
	):
		upgrade_purchase_failed.emit(
			"Not enough cash for %s" % _upgrade_display_name(upgrade_id)
		)
		return false
	_carousel.install_upgrade(upgrade_id)
	_refresh_upgrade_visuals()
	upgrade_installed.emit(upgrade_id)
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		_apply_upgrades.rpc(Array(_carousel.installed_upgrades))
	return true


func _on_peer_connected(peer_id: int) -> void:
	if multiplayer.is_server():
		_apply_upgrades.rpc_id(peer_id, Array(_carousel.installed_upgrades))


@rpc("any_peer", "call_remote", "reliable", 4)
func _request_upgrade(upgrade_id: StringName, transaction_id: int) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	var last_transaction: int = _last_transaction_by_peer.get(sender_id, 0)
	if (
		sender_id <= 0
		or transaction_id <= last_transaction
		or not UPGRADE_IDS.has(upgrade_id)
	):
		return
	_last_transaction_by_peer[sender_id] = transaction_id
	_purchase_upgrade_authoritative(upgrade_id)


@rpc("authority", "call_remote", "reliable", 4)
func _apply_upgrades(installed_values: Array) -> void:
	for upgrade_value: Variant in installed_values:
		var upgrade_id := StringName(upgrade_value)
		if UPGRADE_IDS.has(upgrade_id) and _carousel.install_upgrade(upgrade_id):
			upgrade_installed.emit(upgrade_id)
	_refresh_upgrade_visuals()


func _upgrade_cost(upgrade_id: StringName) -> int:
	return fast_gates_cost if upgrade_id == FAST_GATES_ID else weather_canopy_cost


func _upgrade_display_name(upgrade_id: StringName) -> String:
	return (
		"Carousel Fast Gates"
		if upgrade_id == FAST_GATES_ID
		else "Carousel Weather Canopy"
	)


func _upgrade_benefit(upgrade_id: StringName) -> String:
	return "loading −4 s" if upgrade_id == FAST_GATES_ID else "rain demand restored"


func _refresh_upgrade_visuals() -> void:
	var visuals := _carousel.get_node_or_null("UpgradeVisuals") as Node3D
	if visuals == null:
		return
	var fast_gates := visuals.get_node_or_null("FastGates") as Node3D
	if fast_gates != null:
		fast_gates.visible = _carousel.has_upgrade(FAST_GATES_ID)
	var canopy := visuals.get_node_or_null("WeatherCanopy") as Node3D
	if canopy != null:
		canopy.visible = _carousel.has_upgrade(WEATHER_CANOPY_ID)
