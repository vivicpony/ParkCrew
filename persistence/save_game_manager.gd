class_name SaveGameManager
extends Node


signal save_completed(slot_name: String)
signal load_completed(slot_name: String)
signal persistence_failed(message: String)

@export var phase_manager_path: NodePath
@export var economy_path: NodePath
@export var ride_paths: Array[NodePath] = []
@export var player_path: NodePath
@export var crowd_path: NodePath
@export var power_grid_path: NodePath
@export var ledger_path: NodePath
@export var weather_manager_path: NodePath
@export var staff_paths: Array[NodePath] = []
@export var construction_manager_path: NodePath
@export var upgrade_manager_path: NodePath
@export var objective_manager_path: NodePath
@export var drink_kiosk_path: NodePath
@export var toilet_block_path: NodePath
@export var workshop_path: NodePath
@export var utility_cart_path: NodePath
@export var autosave_enabled: bool = true
@export_range(10.0, 300.0, 1.0) var recovery_interval_s: float = 60.0
@export var park_seed: int = 124701
@export var save_guid: String = ""

@onready var _phase_manager: GamePhaseManager = get_node(phase_manager_path) as GamePhaseManager
@onready var _economy: ParkEconomy = get_node(economy_path) as ParkEconomy
@onready var _player: PlayerController = get_node(player_path) as PlayerController
@onready var _crowd: GuestCrowdSimulator = get_node(crowd_path) as GuestCrowdSimulator
@onready var _power_grid: ParkPowerGrid = get_node(power_grid_path) as ParkPowerGrid
@onready var _ledger: DailyFinanceLedger = get_node(ledger_path) as DailyFinanceLedger
@onready var _weather_manager: WeatherManager = get_node(weather_manager_path) as WeatherManager
@onready var _construction_manager: ConstructionManager = (
	get_node(construction_manager_path) as ConstructionManager
)
@onready var _upgrade_manager: UpgradeManager = get_node(upgrade_manager_path) as UpgradeManager
@onready var _objective_manager: VerticalSliceObjectiveManager = (
	get_node(objective_manager_path) as VerticalSliceObjectiveManager
)
@onready var _drink_kiosk: DrinkKiosk = get_node(drink_kiosk_path) as DrinkKiosk
@onready var _toilet_block: ToiletBlock = get_node(toilet_block_path) as ToiletBlock
@onready var _workshop: WorkshopInventory = get_node(workshop_path) as WorkshopInventory
@onready var _utility_cart: UtilityCart = get_node(utility_cart_path) as UtilityCart

var severity_five_incident_active: bool = false
var _repository := SaveRepository.new()
var _id_allocator: PersistentIdAllocator
var _rides: Array[RideStateMachine] = []
var _ride_runtime_ids: Dictionary = {}
var _staff: Array[StaffMember] = []
var _staff_runtime_ids: Dictionary = {}
var _recovery_elapsed_s: float = 0.0
var _is_applying_document: bool = false


func _ready() -> void:
	if save_guid.is_empty():
		save_guid = SaveSchema.generate_save_guid()
	_id_allocator = PersistentIdAllocator.new(save_guid)
	for ride_path: NodePath in ride_paths:
		var ride := get_node(ride_path) as RideStateMachine
		assert(ride != null, "SaveGameManager ride path must resolve to RideStateMachine")
		_rides.append(ride)
		_ride_runtime_ids[ride.definition.object_id] = _id_allocator.next_id(&"RIDE")
	assert(not _rides.is_empty(), "SaveGameManager requires at least one ride")
	for staff_path: NodePath in staff_paths:
		var staff_member := get_node(staff_path) as StaffMember
		assert(staff_member != null, "SaveGameManager staff path must resolve to StaffMember")
		_staff.append(staff_member)
		_staff_runtime_ids[staff_member.role] = _id_allocator.next_id(&"STAFF")
	_phase_manager.phase_changed.connect(_on_phase_changed)
	_phase_manager.day_completed.connect(_on_day_completed)
	if autosave_enabled:
		call_deferred(&"_save_initial_autosave")


func _process(delta: float) -> void:
	if not autosave_enabled or not _can_write_authoritative_save():
		return
	if _phase_manager.current_phase in [
		GamePhaseManager.Phase.PREPARATION,
		GamePhaseManager.Phase.SUMMARY,
	]:
		_recovery_elapsed_s = 0.0
		return
	_recovery_elapsed_s += delta
	if _recovery_elapsed_s >= recovery_interval_s:
		_recovery_elapsed_s = 0.0
		_save_named_slot("recovery", capture_document("recovery"))


func capture_document(snapshot_kind: String = "full") -> Dictionary:
	var document: Dictionary = SaveSchema.create_document(save_guid, park_seed)
	var ride_objects: Array[Dictionary] = []
	for ride: RideStateMachine in _rides:
		var asset_id: StringName = ride.definition.object_id
		var runtime_id: String = _ride_runtime_ids.get(asset_id, "")
		if runtime_id.is_empty():
			runtime_id = _id_allocator.next_id(&"RIDE")
			_ride_runtime_ids[asset_id] = runtime_id
		ride_objects.append(ride.capture_persistent_state(runtime_id))
	var staff_objects: Array[Dictionary] = []
	for staff_member: StaffMember in _staff:
		var staff_runtime_id: String = _staff_runtime_ids.get(staff_member.role, "")
		if staff_runtime_id.is_empty():
			staff_runtime_id = _id_allocator.next_id(&"STAFF")
			_staff_runtime_ids[staff_member.role] = staff_runtime_id
		staff_objects.append(staff_member.capture_persistent_state(staff_runtime_id))
	document["snapshot_kind"] = snapshot_kind
	document["id_counters"] = _id_allocator.capture_counters()
	document["campaign"] = _phase_manager.capture_persistent_state()
	document["economy"] = _economy.capture_persistent_state()
	document["objects"] = ride_objects
	document["staff"] = staff_objects
	document["players"] = [_player.capture_persistent_state(1)]
	document["guest_aggregates"] = _crowd.capture_persistent_state()
	document["power_grid"] = _power_grid.capture_persistent_state()
	document["weather"] = _weather_manager.capture_persistent_state()
	document["construction"] = _construction_manager.capture_persistent_state()
	document["upgrades"] = _upgrade_manager.capture_persistent_state()
	document["objectives"] = _objective_manager.capture_persistent_state()
	document["finance_ledger"] = _ledger.capture_persistent_state()
	document["daily_reports"] = _ledger.reports.duplicate(true)
	document["services"] = {
		"drink_kiosk": _drink_kiosk.capture_persistent_state(),
		"toilet_block": _toilet_block.capture_persistent_state(),
		"workshop": _workshop.capture_persistent_state(),
	}
	document["vehicles"] = [_utility_cart.capture_persistent_state()]
	return document


func autosave() -> bool:
	if not _can_write_authoritative_save():
		return false
	var result: Dictionary = _repository.save_rotating_autosave(capture_document())
	if result.get("ok", false):
		save_completed.emit(result["slot"] as String)
		return true
	persistence_failed.emit(result.get("error", "Autosave failed"))
	return false


func manual_save(slot_index: int) -> bool:
	if severity_five_incident_active or not _can_write_authoritative_save():
		return false
	var save_error: Error = _repository.save_manual_slot(slot_index, capture_document())
	if save_error != OK:
		persistence_failed.emit(_repository.last_error)
		return false
	var slot_name: String = "manual_%d" % slot_index
	save_completed.emit(slot_name)
	return true


func load_slot(slot_name: String) -> bool:
	if not _can_write_authoritative_save():
		return false
	var result: Dictionary = _repository.load_slot(slot_name)
	if not result.get("ok", false):
		persistence_failed.emit(result.get("error", "Load failed"))
		return false
	var document: Dictionary = result["document"] as Dictionary
	if not _apply_document(document):
		return false
	load_completed.emit(slot_name)
	return true


func _apply_document(document: Dictionary) -> bool:
	var next_guid: String = document.get("save_guid", "")
	if next_guid.is_empty():
		persistence_failed.emit("Save document has no GUID")
		return false
	var next_allocator := PersistentIdAllocator.new(next_guid)
	if next_allocator.restore_counters(document.get("id_counters", {})) != OK:
		persistence_failed.emit("Save document has invalid ID counters")
		return false
	var objects_value: Variant = document.get("objects")
	if typeof(objects_value) != TYPE_ARRAY or (objects_value as Array).is_empty():
		persistence_failed.emit("Save document has no ride state")
		return false
	var objects: Array = objects_value as Array
	var saved_rides: Dictionary = {}
	for object_value: Variant in objects:
		if typeof(object_value) != TYPE_DICTIONARY:
			continue
		var object_state: Dictionary = object_value as Dictionary
		var asset_id := StringName(object_state.get("asset_id", ""))
		if not asset_id.is_empty():
			saved_rides[asset_id] = object_state
	if saved_rides.is_empty():
		persistence_failed.emit("Save document has no valid ride state")
		return false
	var players: Array = document.get("players", [])
	if players.is_empty() or typeof(players[0]) != TYPE_DICTIONARY:
		persistence_failed.emit("Save document has no player state")
		return false
	var saved_staff: Dictionary = {}
	var staff_value: Variant = document.get("staff", [])
	if typeof(staff_value) == TYPE_ARRAY:
		for staff_state_value: Variant in staff_value as Array:
			if typeof(staff_state_value) == TYPE_DICTIONARY:
				var staff_state: Dictionary = staff_state_value as Dictionary
				saved_staff[int(staff_state.get("role", -1))] = staff_state
	_is_applying_document = true
	if _phase_manager.restore_persistent_state(document["campaign"] as Dictionary) != OK:
		return _fail_document_apply("Invalid day state in save")
	if _economy.restore_persistent_state(document["economy"] as Dictionary) != OK:
		return _fail_document_apply("Invalid economy state in save")
	for ride: RideStateMachine in _rides:
		var ride_asset_id: StringName = ride.definition.object_id
		if saved_rides.has(ride_asset_id):
			if ride.restore_persistent_state(saved_rides[ride_asset_id] as Dictionary) != OK:
				return _fail_document_apply("Invalid ride state in save: %s" % ride_asset_id)
	if document.has("vehicles"):
		var vehicles_value: Variant = document["vehicles"]
		if typeof(vehicles_value) != TYPE_ARRAY or (vehicles_value as Array).is_empty():
			return _fail_document_apply("Invalid vehicle state in save")
		var cart_state: Variant = (vehicles_value as Array)[0]
		if (
			typeof(cart_state) != TYPE_DICTIONARY
			or _utility_cart.restore_persistent_state(cart_state as Dictionary) != OK
		):
			return _fail_document_apply("Invalid utility-cart state in save")
	if _player.restore_persistent_state(players[0] as Dictionary) != OK:
		return _fail_document_apply("Invalid player state in save")
	for staff_member: StaffMember in _staff:
		if saved_staff.has(staff_member.role):
			if staff_member.restore_persistent_state(saved_staff[staff_member.role]) != OK:
				return _fail_document_apply("Invalid staff state in save")
	if _crowd.restore_persistent_state(document.get("guest_aggregates", {})) != OK:
		return _fail_document_apply("Invalid guest aggregate state in save")
	# Crowd restore first releases the live session's kiosk/toilet reservations.
	# Apply the saved service queues afterwards so exact guest destinations and
	# building queue ownership survive the load together.
	if document.has("services"):
		var services_value: Variant = document["services"]
		if typeof(services_value) != TYPE_DICTIONARY:
			return _fail_document_apply("Invalid service-building state in save")
		var services: Dictionary = services_value as Dictionary
		if (
			_drink_kiosk.restore_persistent_state(services.get("drink_kiosk", {})) != OK
			or _toilet_block.restore_persistent_state(services.get("toilet_block", {})) != OK
			or _workshop.restore_persistent_state(services.get("workshop", {})) != OK
		):
			return _fail_document_apply("Invalid service-building state in save")
	if _power_grid.restore_persistent_state(document.get("power_grid", {})) != OK:
		return _fail_document_apply("Invalid power-grid state in save")
	if document.has("weather"):
		if _weather_manager.restore_persistent_state(document["weather"] as Dictionary) != OK:
			return _fail_document_apply("Invalid weather state in save")
	if document.has("construction"):
		if (
			_construction_manager.restore_persistent_state(document["construction"] as Dictionary)
			!= OK
		):
			return _fail_document_apply("Invalid construction state in save")
	if document.has("upgrades"):
		if _upgrade_manager.restore_persistent_state(document["upgrades"] as Dictionary) != OK:
			return _fail_document_apply("Invalid upgrade state in save")
	if document.has("objectives"):
		if (
			_objective_manager.restore_persistent_state(document["objectives"] as Dictionary)
			!= OK
		):
			return _fail_document_apply("Invalid objective state in save")
	if _ledger.restore_persistent_state(document.get("finance_ledger", {})) != OK:
		return _fail_document_apply("Invalid daily finance state in save")
	save_guid = next_guid
	park_seed = document.get("park_seed", park_seed)
	_id_allocator = next_allocator
	_ride_runtime_ids.clear()
	for ride: RideStateMachine in _rides:
		var ride_asset_id: StringName = ride.definition.object_id
		var runtime_id: String = ""
		if saved_rides.has(ride_asset_id):
			runtime_id = (saved_rides[ride_asset_id] as Dictionary).get("runtime_id", "")
		if runtime_id.is_empty():
			runtime_id = _id_allocator.next_id(&"RIDE")
		_ride_runtime_ids[ride_asset_id] = runtime_id
	_staff_runtime_ids.clear()
	for staff_member: StaffMember in _staff:
		var staff_runtime_id: String = ""
		if saved_staff.has(staff_member.role):
			staff_runtime_id = (saved_staff[staff_member.role] as Dictionary).get(
				"runtime_id", ""
			)
		if staff_runtime_id.is_empty():
			staff_runtime_id = _id_allocator.next_id(&"STAFF")
		_staff_runtime_ids[staff_member.role] = staff_runtime_id
	_is_applying_document = false
	return true


func _on_phase_changed(_previous: GamePhaseManager.Phase, current: GamePhaseManager.Phase) -> void:
	if _is_applying_document:
		return
	if current in [
		GamePhaseManager.Phase.PREPARATION,
		GamePhaseManager.Phase.MAIN_SHIFT,
		GamePhaseManager.Phase.SUMMARY,
	]:
		autosave()


func _on_day_completed(_day_number: int) -> void:
	if not _is_applying_document:
		autosave()


func _save_initial_autosave() -> void:
	if _can_write_authoritative_save():
		autosave()


func _save_named_slot(slot_name: String, document: Dictionary) -> bool:
	var save_error: Error = _repository.save_slot(slot_name, document)
	if save_error != OK:
		persistence_failed.emit(_repository.last_error)
		return false
	save_completed.emit(slot_name)
	return true


func _can_write_authoritative_save() -> bool:
	return multiplayer.multiplayer_peer is OfflineMultiplayerPeer or multiplayer.is_server()


func _fail_document_apply(message: String) -> bool:
	_is_applying_document = false
	persistence_failed.emit(message)
	return false
