class_name ParkCrewMain
extends Node


@onready var phase_manager: GamePhaseManager = %PhaseManager
@onready var network_session: NetworkSession = %NetworkSession
@onready var save_game_manager: SaveGameManager = %SaveGameManager
@onready var remote_player_replicator: RemotePlayerReplicator = %RemotePlayerReplicator
@onready var carousel: RideStateMachine = $Match/WorldRoot/PrototypePark/Carousel
@onready var carousel_maintenance: CarouselMaintenanceController = (
	$Match/WorldRoot/PrototypePark/Carousel/MaintenanceController
)
@onready var weather_manager: WeatherManager = %WeatherManager
@onready var construction_manager: ConstructionManager = %ConstructionManager
@onready var upgrade_manager: UpgradeManager = %UpgradeManager
@onready var objective_manager: VerticalSliceObjectiveManager = %ObjectiveManager
@onready var local_player: PlayerController = %Player
@onready var park_economy: ParkEconomy = %ParkEconomy
@onready var finance_ledger: DailyFinanceLedger = %DailyFinanceLedger
@onready var workshop: WorkshopInventory = $Match/WorldRoot/PrototypePark/Workshop
@onready var power_grid: ParkPowerGrid = %PowerGrid
@onready var operations_replicator: ParkOperationsReplicator = %ParkOperationsReplicator
@onready var guest_crowd: GuestCrowdSimulator = $Match/WorldRoot/PrototypePark/GuestCrowd
@onready var drink_kiosk: DrinkKiosk = $Match/WorldRoot/PrototypePark/DrinkKiosk
@onready var toilet_block: ToiletBlock = $Match/WorldRoot/PrototypePark/ToiletBlock

var _network_smoke_enabled: bool = false
var _network_smoke_client_acks: Dictionary[int, Dictionary] = {}
var _network_resilience_enabled: bool = false
var _network_resilience_host_join_count: int = 0
var _network_resilience_host_leave_count: int = 0
var _network_resilience_client_ack: Dictionary = {}


func _ready() -> void:
	InputBootstrap.install_defaults()
	_configure_network_from_command_line()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"start_next_day"):
		phase_manager.start_next_day()
	elif event.is_action_pressed(&"debug_advance_phase"):
		if not phase_manager.start_next_day():
			phase_manager.advance_phase()
	elif event.is_action_pressed(&"debug_quicksave"):
		save_game_manager.manual_save(0)
	elif event.is_action_pressed(&"debug_quickload"):
		save_game_manager.load_slot("manual_0")


func _configure_network_from_command_line() -> void:
	var arguments: PackedStringArray = OS.get_cmdline_user_args()
	var port: int = network_session.default_port
	var client_address: String = ""
	var load_slot_name: String = ""
	var should_host: bool = false
	var network_smoke_role: String = ""
	var network_resilience_role: String = ""
	for argument: String in arguments:
		if argument == "--server":
			should_host = true
		elif argument.begins_with("--client="):
			client_address = argument.trim_prefix("--client=")
		elif argument.begins_with("--port="):
			port = argument.trim_prefix("--port=").to_int()
		elif argument.begins_with("--load-slot="):
			load_slot_name = argument.trim_prefix("--load-slot=")
		elif argument.begins_with("--network-smoke="):
			network_smoke_role = argument.trim_prefix("--network-smoke=")
		elif argument.begins_with("--network-resilience="):
			network_resilience_role = argument.trim_prefix("--network-resilience=")
	if should_host:
		network_session.host_game(port)
	elif not client_address.is_empty():
		network_session.join_game(client_address, port)
	if not load_slot_name.is_empty():
		save_game_manager.load_slot.call_deferred(load_slot_name)
	if OS.is_debug_build() and network_smoke_role in ["host", "client"]:
		_network_smoke_enabled = true
		_run_network_smoke_probe.call_deferred(network_smoke_role)
	elif OS.is_debug_build() and network_resilience_role in ["host", "client"]:
		_network_resilience_enabled = true
		if network_resilience_role == "host":
			network_session.peer_joined.connect(_on_network_resilience_peer_joined)
			network_session.peer_left.connect(_on_network_resilience_peer_left)
		var resilience_address: String = (
			client_address if not client_address.is_empty() else "127.0.0.1"
		)
		_run_network_resilience_probe.call_deferred(
			network_resilience_role,
			resilience_address,
			port
		)


func _run_network_smoke_probe(role: String) -> void:
	if role != "host":
		return
	var peers_ready: bool = await _wait_for_smoke_peer_count(3, 4.0)
	if not peers_ready:
		_fail_network_smoke("two clients did not connect")
		return
	if not power_grid.set_source_online(true) or not carousel.has_power:
		_fail_network_smoke("host could not start the park generator")
		return
	for action_id: StringName in [
		CarouselMaintenanceController.ACTION_SCAN,
		CarouselMaintenanceController.ACTION_DISCONNECT,
	]:
		if not _perform_host_carousel_action(action_id):
			_fail_network_smoke("Carousel maintenance preparation failed at %s" % action_id)
			return
	var maximum_jog_attempts: int = carousel_maintenance.definition.jog_detent_count
	while (
		carousel_maintenance.manual_alignment_detent
		!= carousel_maintenance.definition.service_alignment_detent
		and maximum_jog_attempts > 0
	):
		if not _perform_host_carousel_action(
			CarouselMaintenanceController.ACTION_JOG_FORWARD
		):
			_fail_network_smoke("Carousel service jog failed")
			return
		maximum_jog_attempts -= 1
	if (
		carousel_maintenance.manual_alignment_detent
		!= carousel_maintenance.definition.service_alignment_detent
		or not _perform_host_carousel_action(
			CarouselMaintenanceController.ACTION_ALIGNMENT_PIN
		)
		or not _perform_host_carousel_action(
			CarouselMaintenanceController.ACTION_OPEN_HATCH
		)
	):
		_fail_network_smoke("Carousel Jog & Catch preparation failed")
		return
	workshop.request_part_for_peer(1, WorkshopInventory.DRIVE_BELT)
	if not _perform_host_carousel_action(
		CarouselMaintenanceController.ACTION_REPLACE
	):
		_fail_network_smoke("Carousel reliable belt replacement failed")
		return
	for action_id: StringName in [
		CarouselMaintenanceController.ACTION_CLOSE_HATCH,
		CarouselMaintenanceController.ACTION_RECONNECT,
		CarouselMaintenanceController.ACTION_TEST,
	]:
		if not _perform_host_carousel_action(action_id):
			_fail_network_smoke("Carousel reassembly/test failed at %s" % action_id)
			return
	carousel.state_elapsed_s = carousel.definition.cycle_time_s
	carousel._process(0.0)
	if carousel.current_state != RideStateMachine.State.READY:
		_fail_network_smoke("Carousel did not reach Ready")
		return
	if (
		not _perform_host_carousel_action(CarouselMaintenanceController.ACTION_GATE)
		or carousel.current_state != RideStateMachine.State.LOADING
	):
		_fail_network_smoke("host did not open the Carousel loading gate")
		return
	var client_peers: Array[int] = []
	for peer_id: int in multiplayer.get_peers():
		client_peers.append(peer_id)
	client_peers.sort()
	var passenger_station := carousel.get_node("PassengerStation") as RidePassengerStation
	for index: int in client_peers.size():
		remote_player_replicator.place_peer_authoritatively(
			client_peers[index],
			passenger_station.global_position + Vector3(0.0, 0.0, float(index) * 0.7),
			carousel.global_rotation.y
		)
		_begin_client_smoke_actions.rpc_id(client_peers[index], index)
	var actions_ready: bool = await _wait_for_smoke_client_actions(4.0)
	if not actions_ready:
		_fail_network_smoke("client construction, claims, or passenger requests did not converge")
		return
	for action_id: StringName in [
		CarouselMaintenanceController.ACTION_GATE,
		CarouselMaintenanceController.ACTION_RESTRAINTS,
		CarouselMaintenanceController.ACTION_DISPATCH,
	]:
		if not _perform_host_carousel_action(action_id):
			_fail_network_smoke("Carousel dispatch interlock failed at %s" % action_id)
			return
	if carousel.current_state != RideStateMachine.State.RUNNING:
		_fail_network_smoke("Carousel did not dispatch after client boarding")
		return
	# Exercise every authoritative phase transition, close the first report,
	# and retain the real 20-minute schedule for normal gameplay.
	for _transition: int in 5:
		phase_manager.advance_phase()
	phase_manager.advance_phase()
	if finance_ledger.reports.is_empty():
		_fail_network_smoke("host did not close the first-day finance report")
		return
	if not upgrade_manager.request_fast_gates_purchase():
		_fail_network_smoke("host could not buy Fast Gates in Summary")
		return
	_request_client_start_next_day.rpc_id(client_peers[0])
	var next_day_started: bool = await _wait_for_smoke_day(2, 4.0)
	if not next_day_started:
		_fail_network_smoke("client start-next-day intent was not accepted by the host")
		return
	# Leave a deterministic, non-default operations state for replication checks.
	guest_crowd.set_day_context(phase_manager.day_number, true)
	guest_crowd.set_active_guest_count(6)
	drink_kiosk.set_ice_available(false)
	toilet_block.set_open_stall_count(3)
	weather_manager.start_vertical_slice_rain()
	if (
		weather_manager.current_weather != WeatherManager.Weather.LIGHT_RAIN
		or not power_grid.source_online
		or not carousel.has_power
	):
		_fail_network_smoke("host could not hold rain and powered rides at the checkpoint")
		return
	var operations_ready: bool = await _wait_for_smoke_operations(4.0)
	if not operations_ready:
		_fail_network_smoke("host operations did not reach the smoke checkpoint")
		return
	var expected_operations: Dictionary = operations_replicator.convergence_signature()
	var report: Dictionary = finance_ledger.reports.back()
	for peer_id: int in client_peers:
		_verify_client_smoke_state.rpc_id(
			peer_id,
			phase_manager.day_number,
			phase_manager.current_phase,
			park_economy.cash,
			int(report.get("day", 0)),
			int(report.get("net_profit", 0)),
			weather_manager.current_weather,
			power_grid.source_online,
			expected_operations
		)
	var acknowledgements_ready: bool = await _wait_for_smoke_acknowledgements(2, 4.0)
	if not acknowledgements_ready:
		_fail_network_smoke("clients did not acknowledge the authoritative day/economy report")
		return
	for peer_id: int in client_peers:
		var acknowledgement: Dictionary = _network_smoke_client_acks.get(peer_id, {})
		if (
			not bool(acknowledgement.get("matches", false))
			or int(acknowledgement.get("weather", -1))
			!= WeatherManager.Weather.LIGHT_RAIN
			or not bool(acknowledgement.get("power_online", false))
		):
			_fail_network_smoke("client %d reported divergent authoritative state" % peer_id)
			return
	print("NETWORK_SMOKE host_state=%s peers=%d avatars=%d ride_avatars=%d passengers=%d weather=%s rain_visual=%s power_online=%s ride_power=%s builds=%d upgrade=%s objectives=%d claims=%d day=%d phase=%s cash=%d report_day=%d report_net=%d guests=%d guest_dest=%d drink_ice=%s toilet_stalls=%d staff_duty=%d client_matches=%d" % [
		carousel.state_name(),
		network_session.peers.size(),
		remote_player_replicator.remote_avatar_count(),
		remote_player_replicator.authoritative_peer_count_near(carousel.global_position, 7.0),
		carousel.passenger_count(),
		WeatherManager.Weather.keys()[weather_manager.current_weather],
		str(_rain_visual_active()),
		str(power_grid.source_online),
		str(carousel.has_power),
		construction_manager.placed_count,
		str(carousel.has_upgrade(&"FAST_GATES")),
		objective_manager.completed_count(),
		objective_manager.claimed_count(),
		phase_manager.day_number,
		phase_manager.phase_name(),
		park_economy.cash,
		int(report.get("day", 0)),
		int(report.get("net_profit", 0)),
		int(expected_operations["active_guests"]),
		int(expected_operations["destination_checksum"]),
		str(expected_operations["drink_ice"]),
		int(expected_operations["toilet_open_stalls"]),
		int(expected_operations["staff_duty_mask"]),
		_network_smoke_client_acks.size(),
	])
	# End the smoke from the host after every reliable client acknowledgement.
	# This avoids treating clients' normal quit-after teardown as a replication error.
	get_tree().quit(0)


func _wait_for_smoke_peer_count(target_count: int, timeout_s: float) -> bool:
	var deadline_msec: int = Time.get_ticks_msec() + int(timeout_s * 1000.0)
	while Time.get_ticks_msec() < deadline_msec:
		if network_session.peers.size() >= target_count:
			return true
		await get_tree().process_frame
	return network_session.peers.size() >= target_count


func _wait_for_smoke_client_actions(timeout_s: float) -> bool:
	var deadline_msec: int = Time.get_ticks_msec() + int(timeout_s * 1000.0)
	while Time.get_ticks_msec() < deadline_msec:
		if (
			carousel.passenger_count() == 2
			and construction_manager.placed_count == 2
			and objective_manager.claimed_count() == 2
		):
			return true
		await get_tree().process_frame
	return false


func _wait_for_smoke_day(expected_day: int, timeout_s: float) -> bool:
	var deadline_msec: int = Time.get_ticks_msec() + int(timeout_s * 1000.0)
	while Time.get_ticks_msec() < deadline_msec:
		if phase_manager.day_number == expected_day:
			return true
		await get_tree().process_frame
	return false


func _wait_for_smoke_operations(timeout_s: float) -> bool:
	var deadline_msec: int = Time.get_ticks_msec() + int(timeout_s * 1000.0)
	while Time.get_ticks_msec() < deadline_msec:
		var signature: Dictionary = operations_replicator.convergence_signature()
		if (
			int(signature.get("active_guests", -1)) == 6
			and int(signature.get("visible_guests", -1)) == 6
			and (int(signature.get("staff_duty_mask", 0)) & 0b011) == 0b011
		):
			return true
		await get_tree().process_frame
	return false


func _wait_for_smoke_acknowledgements(expected_count: int, timeout_s: float) -> bool:
	var deadline_msec: int = Time.get_ticks_msec() + int(timeout_s * 1000.0)
	while Time.get_ticks_msec() < deadline_msec:
		if _network_smoke_client_acks.size() >= expected_count:
			return true
		await get_tree().process_frame
	return false


func _perform_host_carousel_action(action_id: StringName) -> bool:
	if carousel_maintenance == null or carousel_maintenance.definition == null:
		return false
	var points_root := carousel_maintenance.get_node_or_null(
		carousel_maintenance.interaction_points_path
	) as Node3D
	if points_root == null:
		return false
	var point: CarouselInteractionPoint = _carousel_point_for_action(
		points_root,
		action_id
	)
	if point == null:
		return false
	var action: InteractionActionDefinition = (
		carousel_maintenance.definition.procedure.action_definition(action_id)
	)
	if action == null:
		return false
	var previous_revision: int = carousel_maintenance.point_revision(point.point_id)
	var intent := point.create_intent(
		1,
		carousel_maintenance.take_local_transaction_id(),
		previous_revision,
		action_id,
		point.global_position,
		carousel_maintenance.equipped_tool_for(action_id),
		carousel_maintenance.carried_item_for(action_id)
	)
	if not carousel_maintenance.submit_local_intent(intent):
		return false
	if action.duration_s > 0.0:
		carousel_maintenance._process(action.duration_s)
	return (
		carousel_maintenance.point_revision(point.point_id)
		== previous_revision + 1
	)


func _carousel_point_for_action(
	root_node: Node,
	action_id: StringName
) -> CarouselInteractionPoint:
	for child: Node in root_node.get_children():
		var point := child as CarouselInteractionPoint
		if point != null and point.has_action_id(action_id):
			return point
		var nested_point: CarouselInteractionPoint = _carousel_point_for_action(
			child,
			action_id
		)
		if nested_point != null:
			return nested_point
	return null


func _perform_client_smoke_actions(definition_index: int) -> void:
	var deadline_msec: int = Time.get_ticks_msec() + 4000
	while Time.get_ticks_msec() < deadline_msec:
		if carousel.current_state == RideStateMachine.State.LOADING:
			break
		await get_tree().process_frame
	objective_manager.claim_next_task()
	var build_position: Vector3 = carousel.position + Vector3(
		5.0 + float(definition_index) * 3.0,
		0.0,
		6.0
	)
	construction_manager.request_placement(
		definition_index,
		build_position,
		0.0
	)
	var passenger_station := carousel.get_node("PassengerStation") as RidePassengerStation
	passenger_station.interact(local_player)


func _perform_client_smoke_verification(
	expected_day: int,
	expected_phase: int,
	expected_cash: int,
	expected_report_day: int,
	expected_report_net: int,
	expected_weather: WeatherManager.Weather,
	expected_power_online: bool,
	expected_operations: Dictionary
) -> void:
	var deadline_msec: int = Time.get_ticks_msec() + 4000
	var matches: bool = false
	var rotating_assembly := carousel.get_node(carousel.rotating_assembly_path) as Node3D
	while Time.get_ticks_msec() < deadline_msec:
		var report: Dictionary = (
			finance_ledger.reports.back() if not finance_ledger.reports.is_empty() else {}
		)
		var has_client_motion: bool = absf(rotating_assembly.rotation.y) > 0.05
		var actual_operations: Dictionary = operations_replicator.convergence_signature()
		matches = (
			phase_manager.day_number == expected_day
			and phase_manager.current_phase == expected_phase
			and park_economy.cash == expected_cash
			and int(report.get("day", -1)) == expected_report_day
			and int(report.get("net_profit", 0x7FFFFFFF)) == expected_report_net
			and remote_player_replicator.remote_avatar_count() == 2
			and local_player.is_ride_passenger()
			and has_client_motion
			and construction_manager.placed_count == 2
			and carousel.has_upgrade(&"FAST_GATES")
			and weather_manager.current_weather == expected_weather
			and _rain_visual_active()
			and power_grid.source_online == expected_power_online
			and carousel.has_power
			and objective_manager.completed_count() == 4
			and objective_manager.claimed_count() == 2
			and operations_replicator.is_client_replica()
			and operations_replicator.received_crowd_snapshot_count() >= 2
			and _operation_signatures_match(actual_operations, expected_operations)
		)
		if matches:
			break
		await get_tree().process_frame
	var final_report: Dictionary = (
		finance_ledger.reports.back() if not finance_ledger.reports.is_empty() else {}
	)
	var has_client_motion: bool = absf(rotating_assembly.rotation.y) > 0.05
	var final_operations: Dictionary = operations_replicator.convergence_signature()
	print("NETWORK_SMOKE client_state=%s peer=%d avatars=%d passenger=%s motion=%s weather=%s rain_visual=%s power_online=%s ride_power=%s builds=%d upgrade=%s objectives=%d claims=%d day=%d phase=%s cash=%d report_day=%d report_net=%d guests=%d guest_dest=%d drink_ice=%s toilet_stalls=%d staff_duty=%d ops_snapshots=%d matches=%s" % [
		carousel.state_name(),
		multiplayer.get_unique_id(),
		remote_player_replicator.remote_avatar_count(),
		str(local_player.is_ride_passenger()),
		str(has_client_motion),
		WeatherManager.Weather.keys()[weather_manager.current_weather],
		str(_rain_visual_active()),
		str(power_grid.source_online),
		str(carousel.has_power),
		construction_manager.placed_count,
		str(carousel.has_upgrade(&"FAST_GATES")),
		objective_manager.completed_count(),
		objective_manager.claimed_count(),
		phase_manager.day_number,
		phase_manager.phase_name(),
		park_economy.cash,
		int(final_report.get("day", -1)),
		int(final_report.get("net_profit", 0)),
		int(final_operations.get("active_guests", -1)),
		int(final_operations.get("destination_checksum", -1)),
		str(final_operations.get("drink_ice", true)),
		int(final_operations.get("toilet_open_stalls", -1)),
		int(final_operations.get("staff_duty_mask", -1)),
		operations_replicator.received_crowd_snapshot_count(),
		str(matches),
	])
	_acknowledge_client_smoke_state.rpc_id(
		1,
		matches,
		phase_manager.day_number,
		phase_manager.current_phase,
		park_economy.cash,
		int(final_report.get("day", -1)),
		int(final_report.get("net_profit", 0)),
		weather_manager.current_weather,
		power_grid.source_online,
		final_operations
	)


func _operation_signatures_match(actual: Dictionary, expected: Dictionary) -> bool:
	if actual.size() != expected.size():
		return false
	for key: Variant in expected:
		if not actual.has(key) or actual[key] != expected[key]:
			return false
	return true


func _rain_visual_active() -> bool:
	var rain_particles: GPUParticles3D = weather_manager.get_node_or_null(
		weather_manager.rain_particles_path
	) as GPUParticles3D
	return rain_particles != null and rain_particles.emitting


func _fail_network_smoke(message: String) -> void:
	printerr("NETWORK_SMOKE failure: %s" % message)
	get_tree().quit(2)


func _run_network_resilience_probe(role: String, address: String, port: int) -> void:
	if role == "host":
		await _run_network_resilience_host()
	else:
		await _run_network_resilience_client(address, port)


func _run_network_resilience_host() -> void:
	var reconnect_observed: bool = await _wait_for_network_resilience_reconnect(10.0)
	if not reconnect_observed:
		_fail_network_resilience("host did not observe connect, disconnect, and reconnect")
		return
	var save_write: bool = save_game_manager.manual_save(4)
	var save_path_exists: bool = FileAccess.file_exists("user://saves/manual_4.json")
	var repository := SaveRepository.new()
	var save_readback: Dictionary = repository.load_slot("manual_4")
	var save_readback_ok: bool = bool(save_readback.get("ok", false))
	if not save_write or not save_path_exists or not save_readback_ok:
		_fail_network_resilience("host could not commit and read back the quit save")
		return
	print(
		(
			"NETWORK_RESILIENCE host joins=%d leaves=%d first_peer=%d reconnect_peer=%d "
			+ "save_slot=manual_4 save_write=true save_readback=true path_exists=true"
		)
		% [
			_network_resilience_host_join_count,
			_network_resilience_host_leave_count,
			int(_network_resilience_client_ack.get("first_peer", -1)),
			int(_network_resilience_client_ack.get("reconnect_peer", -1)),
		]
	)
	# The save above is the last host mutation. A normal SceneTree quit must then
	# surface as server_disconnected on the reconnected client.
	get_tree().quit(0)


func _run_network_resilience_client(address: String, port: int) -> void:
	if not await _wait_for_network_session_state(NetworkSession.SessionState.CONNECTED, 4.0):
		_fail_network_resilience("client did not complete the initial connection")
		return
	var first_peer_id: int = multiplayer.get_unique_id()
	await get_tree().create_timer(0.25).timeout
	network_session.leave_game()
	await get_tree().create_timer(0.35).timeout
	var reconnect_error: Error = network_session.join_game(address, port)
	if reconnect_error != OK:
		_fail_network_resilience("client reconnect setup failed: %s" % error_string(reconnect_error))
		return
	if not await _wait_for_network_session_state(NetworkSession.SessionState.CONNECTED, 4.0):
		_fail_network_resilience("client did not complete the reconnect")
		return
	var reconnect_peer_id: int = multiplayer.get_unique_id()
	if first_peer_id <= 1 or reconnect_peer_id <= 1 or reconnect_peer_id == first_peer_id:
		_fail_network_resilience("client reconnect did not receive a fresh ENet peer id")
		return
	_acknowledge_network_resilience_reconnect.rpc_id(
		1,
		first_peer_id,
		reconnect_peer_id
	)
	var host_disconnect_observed: bool = await _wait_for_network_session_state(
		NetworkSession.SessionState.OFFLINE,
		6.0
	)
	if not host_disconnect_observed:
		_fail_network_resilience("client did not observe the host's controlled quit")
		return
	print(
		"NETWORK_RESILIENCE client first_peer=%d reconnect_peer=%d reconnected=true host_disconnect=true"
		% [first_peer_id, reconnect_peer_id]
	)
	get_tree().quit(0)


func _wait_for_network_resilience_reconnect(timeout_s: float) -> bool:
	var deadline_msec: int = Time.get_ticks_msec() + int(timeout_s * 1000.0)
	while Time.get_ticks_msec() < deadline_msec:
		if (
			_network_resilience_host_join_count >= 2
			and _network_resilience_host_leave_count >= 1
			and not _network_resilience_client_ack.is_empty()
		):
			return true
		await get_tree().process_frame
	return false


func _wait_for_network_session_state(
	expected_state: NetworkSession.SessionState,
	timeout_s: float
) -> bool:
	var deadline_msec: int = Time.get_ticks_msec() + int(timeout_s * 1000.0)
	while Time.get_ticks_msec() < deadline_msec:
		if network_session.state == expected_state:
			return true
		await get_tree().process_frame
	return network_session.state == expected_state


func _on_network_resilience_peer_joined(_peer_id: int) -> void:
	_network_resilience_host_join_count += 1


func _on_network_resilience_peer_left(_peer_id: int) -> void:
	_network_resilience_host_leave_count += 1


func _fail_network_resilience(message: String) -> void:
	printerr("NETWORK_RESILIENCE failure: %s" % message)
	get_tree().quit(2)


@rpc("authority", "call_remote", "reliable", 11)
func _begin_client_smoke_actions(definition_index: int) -> void:
	if _network_smoke_enabled and not multiplayer.is_server():
		_perform_client_smoke_actions.call_deferred(definition_index)


@rpc("authority", "call_remote", "reliable", 11)
func _request_client_start_next_day() -> void:
	if _network_smoke_enabled and not multiplayer.is_server():
		phase_manager.start_next_day()


@rpc("authority", "call_remote", "reliable", 11)
func _verify_client_smoke_state(
	expected_day: int,
	expected_phase: int,
	expected_cash: int,
	expected_report_day: int,
	expected_report_net: int,
	expected_weather: WeatherManager.Weather,
	expected_power_online: bool,
	expected_operations: Dictionary
) -> void:
	if _network_smoke_enabled and not multiplayer.is_server():
		_perform_client_smoke_verification.call_deferred(
			expected_day,
			expected_phase,
			expected_cash,
			expected_report_day,
			expected_report_net,
			expected_weather,
			expected_power_online,
			expected_operations
		)


@rpc("any_peer", "call_remote", "reliable", 11)
func _acknowledge_client_smoke_state(
	matches: bool,
	client_day: int,
	client_phase: int,
	client_cash: int,
	report_day: int,
	report_net: int,
	client_weather: int,
	client_power_online: bool,
	operations_signature: Dictionary
) -> void:
	if not _network_smoke_enabled or not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id <= 1:
		return
	_network_smoke_client_acks[sender_id] = {
		"matches": matches,
		"day": client_day,
		"phase": client_phase,
		"cash": client_cash,
		"report_day": report_day,
		"report_net": report_net,
		"weather": client_weather,
		"power_online": client_power_online,
		"operations": operations_signature.duplicate(true),
	}


@rpc("any_peer", "call_remote", "reliable", 11)
func _acknowledge_network_resilience_reconnect(
	first_peer_id: int,
	reconnect_peer_id: int
) -> void:
	if not _network_resilience_enabled or not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if (
		first_peer_id <= 1
		or reconnect_peer_id <= 1
		or first_peer_id == reconnect_peer_id
		or sender_id != reconnect_peer_id
	):
		return
	_network_resilience_client_ack = {
		"first_peer": first_peer_id,
		"reconnect_peer": reconnect_peer_id,
	}
