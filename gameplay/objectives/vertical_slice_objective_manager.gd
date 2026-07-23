class_name VerticalSliceObjectiveManager
extends Node


signal objectives_changed(tasks: Array[Dictionary])

const REPAIR_CAROUSEL: StringName = &"REPAIR_CAROUSEL"
const BUILD_THREE_PROPS: StringName = &"BUILD_THREE_PROPS"
const COMPLETE_DAY: StringName = &"COMPLETE_DAY"
const BUY_FAST_GATES: StringName = &"BUY_FAST_GATES"
const RIDE_AS_PASSENGER: StringName = &"RIDE_AS_PASSENGER"

@export var carousel_path: NodePath
@export var pirate_ship_path: NodePath
@export var construction_manager_path: NodePath
@export var phase_manager_path: NodePath
@export var upgrade_manager_path: NodePath

@onready var _carousel: RideStateMachine = get_node(carousel_path) as RideStateMachine
@onready var _pirate_ship: RideStateMachine = get_node(pirate_ship_path) as RideStateMachine
@onready var _construction_manager: ConstructionManager = (
	get_node(construction_manager_path) as ConstructionManager
)
@onready var _phase_manager: GamePhaseManager = get_node(phase_manager_path) as GamePhaseManager
@onready var _upgrade_manager: UpgradeManager = get_node(upgrade_manager_path) as UpgradeManager

var tasks: Array[Dictionary] = []
var _next_transaction_id: int = 1
var _last_transaction_by_peer: Dictionary[int, int] = {}


func _ready() -> void:
	_reset_tasks()
	_carousel.fault_changed.connect(_on_carousel_fault_changed)
	_carousel.state_changed.connect(_on_carousel_state_changed)
	_carousel.player_boarded.connect(_on_player_boarded)
	_pirate_ship.player_boarded.connect(_on_player_boarded)
	_construction_manager.object_placed.connect(_on_object_placed)
	_phase_manager.day_completed.connect(_on_day_completed)
	_upgrade_manager.upgrade_installed.connect(_on_upgrade_installed)
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"task_claim"):
		claim_next_task()
		get_viewport().set_input_as_handled()


func claim_next_task() -> bool:
	var peer_id: int = multiplayer.get_unique_id()
	if _is_authority():
		return _claim_next_task_authoritative(peer_id)
	var transaction_id: int = _next_transaction_id
	_next_transaction_id += 1
	_request_claim.rpc_id(1, transaction_id)
	return true


func completed_count() -> int:
	var count: int = 0
	for task: Dictionary in tasks:
		if bool(task["completed"]):
			count += 1
	return count


func claimed_count() -> int:
	var count: int = 0
	for task: Dictionary in tasks:
		if int(task["claimed_by"]) > 0:
			count += 1
	return count


func status_text(local_peer_id: int) -> String:
	var lines := PackedStringArray(["SHARED OBJECTIVES  ·  [T] claim next"])
	for task: Dictionary in tasks:
		var marker: String = "✓" if bool(task["completed"]) else "○"
		var owner: int = int(task["claimed_by"])
		var claim_text: String = ""
		if owner == local_peer_id:
			claim_text = "  ·  YOU"
		elif owner > 0:
			claim_text = "  ·  CREW %d" % owner
		var progress_text: String = ""
		if int(task["target"]) > 1:
			progress_text = "  %d/%d" % [int(task["progress"]), int(task["target"])]
		lines.append("%s %s%s%s" % [marker, String(task["title"]), progress_text, claim_text])
	return "\n".join(lines)


func capture_persistent_state() -> Dictionary:
	var saved_tasks: Array[Dictionary] = []
	for task: Dictionary in tasks:
		saved_tasks.append({
			"id": task["id"],
			"progress": task["progress"],
			"completed": task["completed"],
		})
	return {"tasks": saved_tasks}


func restore_persistent_state(value: Dictionary) -> Error:
	var saved_value: Variant = value.get("tasks")
	if typeof(saved_value) != TYPE_ARRAY:
		return ERR_INVALID_DATA
	var saved_by_id: Dictionary = {}
	for saved_task_value: Variant in saved_value as Array:
		if typeof(saved_task_value) != TYPE_DICTIONARY:
			return ERR_INVALID_DATA
		var saved_task: Dictionary = saved_task_value as Dictionary
		saved_by_id[StringName(saved_task.get("id", ""))] = saved_task
	for task: Dictionary in tasks:
		var task_id: StringName = task["id"]
		if saved_by_id.has(task_id):
			var saved_task: Dictionary = saved_by_id[task_id]
			task["progress"] = clampi(
				int(saved_task.get("progress", 0)),
				0,
				int(task["target"])
			)
			task["completed"] = bool(saved_task.get("completed", false))
		task["claimed_by"] = 0
	_emit_and_broadcast()
	return OK


func _reset_tasks() -> void:
	tasks = [
		_create_task(REPAIR_CAROUSEL, "Repair and open the Carousel", 1),
		_create_task(BUILD_THREE_PROPS, "Place three park props", 3),
		_create_task(COMPLETE_DAY, "Complete the first day", 1),
		_create_task(BUY_FAST_GATES, "Choose and install one reinvestment", 1),
		_create_task(RIDE_AS_PASSENGER, "Ride as a passenger", 1),
	]


func _create_task(task_id: StringName, title: String, target: int) -> Dictionary:
	return {
		"id": task_id,
		"title": title,
		"progress": 0,
		"target": target,
		"completed": false,
		"claimed_by": 0,
	}


func _claim_next_task_authoritative(peer_id: int) -> bool:
	for task: Dictionary in tasks:
		if not bool(task["completed"]) and int(task["claimed_by"]) == 0:
			task["claimed_by"] = peer_id
			_emit_and_broadcast()
			return true
	return false


func _set_progress(task_id: StringName, progress: int) -> void:
	if not _is_authority():
		return
	for task: Dictionary in tasks:
		if task["id"] != task_id:
			continue
		task["progress"] = clampi(progress, 0, int(task["target"]))
		task["completed"] = int(task["progress"]) >= int(task["target"])
		_emit_and_broadcast()
		return


func _on_carousel_fault_changed(has_fault: bool) -> void:
	if not has_fault and _carousel.current_state in [
		RideStateMachine.State.READY,
		RideStateMachine.State.LOADING,
		RideStateMachine.State.RUNNING,
		RideStateMachine.State.UNLOADING,
	]:
		_set_progress(REPAIR_CAROUSEL, 1)


func _on_carousel_state_changed(
	_previous: RideStateMachine.State,
	current: RideStateMachine.State
) -> void:
	if not _carousel.has_fault and current in [
		RideStateMachine.State.READY,
		RideStateMachine.State.LOADING,
		RideStateMachine.State.RUNNING,
		RideStateMachine.State.UNLOADING,
	]:
		_set_progress(REPAIR_CAROUSEL, 1)


func _on_object_placed(_object_id: StringName, _runtime_id: String) -> void:
	if _is_authority():
		_set_progress(BUILD_THREE_PROPS, mini(_construction_manager.placed_count, 3))


func _on_day_completed(day_number: int) -> void:
	if day_number == 1:
		_set_progress(COMPLETE_DAY, 1)


func _on_upgrade_installed(upgrade_id: StringName) -> void:
	if UpgradeManager.UPGRADE_IDS.has(upgrade_id):
		_set_progress(BUY_FAST_GATES, 1)


func _on_player_boarded(_peer_id: int) -> void:
	_set_progress(RIDE_AS_PASSENGER, 1)


func _on_peer_connected(peer_id: int) -> void:
	if multiplayer.is_server():
		_apply_authoritative_tasks.rpc_id(peer_id, tasks)


func _on_peer_disconnected(peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	var changed: bool = false
	for task: Dictionary in tasks:
		if int(task["claimed_by"]) == peer_id and not bool(task["completed"]):
			task["claimed_by"] = 0
			changed = true
	if changed:
		_emit_and_broadcast()


func _emit_and_broadcast() -> void:
	objectives_changed.emit(tasks.duplicate(true))
	if (
		multiplayer.has_multiplayer_peer()
		and multiplayer.is_server()
		and not multiplayer.get_peers().is_empty()
	):
		_apply_authoritative_tasks.rpc(tasks)


func _is_authority() -> bool:
	return multiplayer.multiplayer_peer is OfflineMultiplayerPeer or multiplayer.is_server()


@rpc("any_peer", "call_remote", "reliable", 6)
func _request_claim(transaction_id: int) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	var last_transaction: int = _last_transaction_by_peer.get(sender_id, 0)
	if sender_id <= 1 or transaction_id <= last_transaction:
		return
	_last_transaction_by_peer[sender_id] = transaction_id
	_claim_next_task_authoritative(sender_id)


@rpc("authority", "call_remote", "reliable", 6)
func _apply_authoritative_tasks(next_tasks: Array) -> void:
	var typed_tasks: Array[Dictionary] = []
	for task_value: Variant in next_tasks:
		if typeof(task_value) == TYPE_DICTIONARY:
			typed_tasks.append((task_value as Dictionary).duplicate(true))
	if typed_tasks.size() != tasks.size():
		return
	tasks = typed_tasks
	objectives_changed.emit(tasks.duplicate(true))
