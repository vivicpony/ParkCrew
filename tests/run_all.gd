extends SceneTree


var _failures: Array[String] = []


class MockPowerConsumer:
	extends Node

	var draw_kw: float
	var powered: bool = true

	func _init(initial_draw_kw: float) -> void:
		draw_kw = initial_draw_kw

	func current_power_draw_kw() -> float:
		return draw_kw

	func set_power_available(value: bool) -> void:
		powered = value


func _initialize() -> void:
	call_deferred(&"_run_all")


func _run_all() -> void:
	_test_day_schedule()
	_test_day_completion_and_restart()
	_test_gdd_coordinates()
	_test_ride_state_machine()
	_test_remote_transform_validation()
	_test_network_session_defaults()
	_test_persistent_ids()
	_test_save_schema()
	_test_save_repository_round_trip()
	_test_power_grid_thresholds()
	_test_main_power_startup()
	_test_daily_finance_ledger()
	_test_guest_runtime_snapshots()
	_test_prototype_day_flow()
	_test_vertical_slice_content()
	_test_weather_modifiers()
	_test_construction_catalog()
	_test_construction_authority_guards()
	if _failures.is_empty():
		print("PARK CREW tests: PASS")
		quit(0)
		return
	for failure: String in _failures:
		printerr("FAIL: %s" % failure)
	printerr("PARK CREW tests: %d failure(s)" % _failures.size())
	quit(1)


func _test_day_schedule() -> void:
	var schedule := load("res://gameplay/day_cycle/default_day_schedule.tres") as DayScheduleDefinition
	_expect(schedule != null, "default day schedule loads")
	if schedule != null:
		_expect(is_equal_approx(schedule.total_duration_s(), 1200.0), "GDD day totals exactly 20 minutes")


func _test_day_completion_and_restart() -> void:
	var manager := GamePhaseManager.new()
	manager.name = "TestPhaseManager"
	manager.schedule = load("res://gameplay/day_cycle/default_day_schedule.tres") as DayScheduleDefinition
	manager.auto_start = false
	root.add_child(manager)
	manager.start_day()
	for _transition: int in 5:
		manager.advance_phase()
	_expect(manager.current_phase == GamePhaseManager.Phase.SUMMARY, "day reaches summary phase")
	manager.advance_phase()
	_expect(not manager.is_running, "day stops after summary")
	_expect(manager.day_number == 1, "completed day number remains stable in report")
	manager.advance_phase()
	_expect(manager.day_number == 1, "completed day cannot be counted twice")
	_expect(manager.start_next_day(), "next day starts explicitly")
	_expect(manager.day_number == 2, "next day increments once")
	_expect(manager.current_phase == GamePhaseManager.Phase.PREPARATION, "next day starts in preparation")
	manager.queue_free()


func _test_gdd_coordinates() -> void:
	var gdd := Vector3(60.0, 48.0, 3.0)
	var godot: Vector3 = GddCoordinates.to_godot(gdd)
	_expect(godot == Vector3(60.0, 3.0, -48.0), "GDD to Godot coordinate mapping")
	_expect(GddCoordinates.to_gdd(godot) == gdd, "coordinate mapping round trip")


func _test_ride_state_machine() -> void:
	var workshop_scene := load("res://gameplay/buildings/workshop.tscn") as PackedScene
	var workshop := workshop_scene.instantiate() as WorkshopInventory
	root.add_child(workshop)
	var ride := RideStateMachine.new()
	var carousel_definition := (
		load("res://gameplay/rides/carousel/carousel_definition.tres") as RideDefinition
	)
	ride.definition = carousel_definition.duplicate(true) as RideDefinition
	ride.starts_with_fault = true
	root.add_child(ride)
	ride.has_fault = true
	var completed_npc_batches: Array = []
	ride.npc_ride_completed.connect(func(guest_ids: Array[int]) -> void:
		completed_npc_batches.append(guest_ids.duplicate())
	)
	_expect(ride.current_state == RideStateMachine.State.CLOSED, "ride starts closed")
	_expect(not ride.try_join_npc_queue(10), "closed ride rejects NPC queue admission")
	_expect(ride.perform_context_action(), "closed to inspection")
	_expect(ride.perform_context_action(), "inspection discovers fault")
	_expect(ride.current_state == RideStateMachine.State.FAULTED, "faulted state entered")
	_expect(ride.perform_fault_scan(), "fault scan starts")
	_expect(
		ride.repair_stage == RideStateMachine.RepairStage.SCANNING,
		"fault remains unresolved during two-second scan"
	)
	ride.repair_action_elapsed_s = ride.fault_scan_duration_s
	ride._process(0.0)
	_expect(
		ride.repair_stage == RideStateMachine.RepairStage.IDENTIFIED,
		"scan identifies the drive-belt fault"
	)
	_expect(
		workshop.request_part_for_peer(1, WorkshopInventory.DRIVE_BELT),
		"player picks up a Drive Belt from the Workshop"
	)
	_expect(
		ride.perform_fault_part_install(1, WorkshopInventory.DRIVE_BELT),
		"identified repair consumes the carried Drive Belt"
	)
	_expect(
		not WorkshopInventory.peer_has_part(1, WorkshopInventory.DRIVE_BELT),
		"installed belt leaves player inventory"
	)
	ride.repair_action_elapsed_s = ride.repair_install_duration_s
	ride._process(0.0)
	_expect(
		ride.repair_stage == RideStateMachine.RepairStage.PART_INSTALLED,
		"belt replacement completes after authored repair time"
	)
	_expect(ride.perform_context_action(), "closed drive cover returns ride to inspection")
	_expect(not ride.has_fault, "repair clears fault")
	_expect(ride.perform_context_action(), "inspection starts the empty test cycle")
	_expect(ride.current_state == RideStateMachine.State.TESTING, "empty test enters Testing")
	_expect(not ride.perform_context_action(), "empty test cannot be skipped manually")
	ride.state_elapsed_s = ride.definition.cycle_time_s
	ride._process(0.0)
	_expect(ride.current_state == RideStateMachine.State.READY, "completed empty test reaches Ready")
	_expect(ride.definition.queue_capacity == 48, "Carousel GDD queue capacity is 48")
	_expect(ride.definition.ticket_price == 3, "Carousel GDD ticket price is three dollars")
	var pirate_definition := (
		load("res://gameplay/rides/pirate_ship/pirate_ship_definition.tres") as RideDefinition
	)
	_expect(pirate_definition.queue_capacity == 72, "Pirate Ship GDD queue capacity is 72")
	_expect(pirate_definition.ticket_price == 5, "Pirate Ship GDD ticket price is five dollars")
	ride.set_power_available(false)
	_expect(not ride.try_join_npc_queue(10), "unpowered ride rejects NPC queue admission")
	ride.set_power_available(true)
	ride.has_fault = true
	_expect(not ride.try_join_npc_queue(10), "faulted ride rejects NPC queue admission")
	ride.has_fault = false
	_expect(ride.try_join_npc_queue(10), "operational ride accepts an NPC into its FIFO queue")
	_expect(not ride.try_join_npc_queue(10), "one NPC cannot reserve the same ride twice")
	ride._process(0.0)
	_expect(ride.current_state == RideStateMachine.State.LOADING, "NPC operator opens loading for a waiting guest")
	_expect(ride.npc_queue_count() == 0, "loading boards the first FIFO batch")
	_expect(ride.npc_boarded_count() == 1, "one real NPC occupies one ride seat")
	var occupied_ride_save: Dictionary = ride.capture_persistent_state("TEST-RIDE-OCCUPIED")
	var occupied_ride_json: String = JSON.stringify(occupied_ride_save)
	var occupied_ride_round_trip: Variant = JSON.parse_string(occupied_ride_json)
	var restored_occupied_ride := RideStateMachine.new()
	restored_occupied_ride.definition = carousel_definition.duplicate(true) as RideDefinition
	restored_occupied_ride.starts_with_fault = false
	root.add_child(restored_occupied_ride)
	_expect(
		typeof(occupied_ride_round_trip) == TYPE_DICTIONARY
		and restored_occupied_ride.restore_persistent_state(
			occupied_ride_round_trip as Dictionary
		) == OK,
		"ride occupancy survives a JSON persistence round trip"
	)
	_expect(
		restored_occupied_ride.current_state == RideStateMachine.State.LOADING
		and restored_occupied_ride.npc_boarded_count() == 1,
		"restored Loading retains its real boarded NPC"
	)
	restored_occupied_ride.free()
	ride.state_elapsed_s = ride.effective_load_time_s()
	_expect(ride.perform_context_action(), "loading to running")
	_expect(ride.current_state == RideStateMachine.State.RUNNING, "ride dispatch reaches running")
	ride.state_elapsed_s = ride.definition.cycle_time_s
	ride._process(0.0)
	_expect(ride.current_state == RideStateMachine.State.UNLOADING, "completed cycle enters unloading")
	_expect(ride.npc_boarded_count() == 0, "completed cycle releases NPC seats")
	_expect(completed_npc_batches.size() == 1, "completed NPC cycle emits exactly one revenue event")
	if not completed_npc_batches.is_empty():
		_expect(completed_npc_batches[0] == [10], "completion event contains the actually served guest")
	ride._process(0.0)
	_expect(completed_npc_batches.size() == 1, "late process ticks cannot duplicate ride completion")
	_expect(is_equal_approx(ride.effective_load_time_s(), 24.0), "Carousel base load time")
	_expect(ride.install_upgrade(&"FAST_GATES"), "Fast Gates can be installed once")
	_expect(is_equal_approx(ride.effective_load_time_s(), 20.0), "Fast Gates reduce load time by four seconds")
	_expect(not ride.install_upgrade(&"FAST_GATES"), "Fast Gates cannot be installed twice")
	ride.current_state = RideStateMachine.State.READY
	ride.state_elapsed_s = 0.0
	_expect(not ride.perform_player_boarding(1), "player cannot board before loading opens")
	_expect(ride.perform_context_action(), "ready ride opens loading explicitly")
	_expect(ride.current_state == RideStateMachine.State.LOADING, "ride enters loading explicitly")
	ride.definition.capacity = 2
	ride.state_elapsed_s = ride.effective_load_time_s()
	_expect(not ride.perform_context_action(), "empty Loading cannot dispatch without a rider")
	ride.state_elapsed_s = 0.0
	_expect(ride.try_join_npc_queue(11), "NPC can join while the loading gate is open")
	for _boarding_tick: int in (
		ceili(ride.npc_boarding_interval_s() * ride.semantic_tick_rate_hz) + 1
	):
		ride._process(1.0 / ride.semantic_tick_rate_hz)
	_expect(ride.npc_boarded_count() == 1, "open loading boards a queued NPC at the authored pace")
	_expect(ride.perform_player_boarding(1), "player can board during loading")
	_expect(ride.current_state == RideStateMachine.State.LOADING, "boarding alone does not dispatch")
	_expect(ride.passenger_count() == 1, "boarding reserves one passenger seat")
	_expect(ride.seat_index_for_peer(1) == 1, "player seat does not overlap an NPC seat")
	_expect(not ride.perform_player_boarding(1), "one peer cannot board the same ride twice")
	_expect(not ride.perform_player_boarding(2), "NPC and players share the authored ride capacity")
	_expect(ride.cancel_npc_guest(11, &"test"), "loading NPC can safely leave before dispatch")
	_expect(ride.perform_player_boarding(2), "released NPC seat becomes available to a player")
	_expect(not ride.perform_player_boarding(3), "boarding respects ride capacity")
	_expect(ride.cancel_player_boarding(2), "boarding can be cancelled during loading")
	_expect(ride.perform_player_boarding(2), "cancelled seat becomes available again")
	ride._on_network_peer_disconnected(2)
	_expect(ride.passenger_count() == 1, "disconnect releases only that player's seat")
	ride.state_elapsed_s = ride.effective_load_time_s()
	_expect(ride.perform_context_action(), "staff explicitly dispatches after loading")
	_expect(ride.current_state == RideStateMachine.State.RUNNING, "ride dispatch reaches running")
	ride.set_power_available(false)
	var emergency_ticks: int = ceili(ride.emergency_safe_stop_s * ride.semantic_tick_rate_hz) + 2
	for _tick: int in emergency_ticks:
		ride._process(1.0 / ride.semantic_tick_rate_hz)
	_expect(ride.current_state == RideStateMachine.State.EMERGENCY_STOP, "power loss triggers emergency stop")
	_expect(ride.passenger_count() == 1, "emergency stop initially keeps passenger restrained")
	ride.state_elapsed_s = ride.emergency_safe_stop_s
	ride._process(0.0)
	_expect(ride.passenger_count() == 0, "safe-stop delay releases emergency passengers")
	var empty_loading_save: Dictionary = ride.capture_persistent_state("TEST-RIDE")
	empty_loading_save["semantic_state"] = RideStateMachine.State.LOADING
	empty_loading_save["state_elapsed_s"] = ride.effective_load_time_s()
	empty_loading_save["has_fault"] = false
	empty_loading_save["has_power"] = true
	empty_loading_save["queue_configuration"] = {}
	_expect(ride.restore_persistent_state(empty_loading_save) == OK, "empty Loading save restores safely")
	_expect(ride.current_state == RideStateMachine.State.READY, "restored empty Loading normalizes to Ready")
	ride.queue_free()
	workshop.queue_free()


func _test_network_session_defaults() -> void:
	var session := NetworkSession.new()
	root.add_child(session)
	_expect(session.state == NetworkSession.SessionState.OFFLINE, "network session starts offline")
	_expect(session.default_port == 27341, "network session uses ParkCrew development port")
	_expect(session.max_players == 4, "network session enforces GDD four-player maximum")
	_expect(not session.is_online(), "offline session has no active multiplayer peer")
	session.queue_free()


func _test_remote_transform_validation() -> void:
	var replicator := RemotePlayerReplicator.new()
	var now_msec: int = Time.get_ticks_msec()
	replicator._authoritative_transforms[2] = {
		"position": Vector3.ZERO,
		"yaw": 0.0,
		"received_msec": now_msec,
	}
	_expect(
		not replicator._validate_client_transform(2, Vector3(40.0, 0.0, 0.0), 0.0),
		"remote transform rejects arbitrary teleport"
	)
	replicator._passenger_transfer_grants[2] = {
		"target_position": Vector3(10.0, 0.0, 0.0),
		"radius_m": 1.0,
		"expires_msec": now_msec + 1000,
	}
	_expect(
		not replicator._validate_client_transform(2, Vector3(20.0, 0.0, 0.0), 0.0),
		"passenger transfer grant rejects a position away from its exact target"
	)
	_expect(
		replicator._validate_client_transform(2, Vector3(10.0, 0.0, 0.0), 0.0),
		"passenger transfer grant accepts its exact target"
	)
	_expect(
		not replicator._passenger_transfer_grants.has(2),
		"passenger transfer grant is single use"
	)
	_expect(
		not replicator._validate_client_transform(2, Vector3(NAN, 0.0, 0.0), 0.0),
		"remote transform rejects non-finite coordinates"
	)
	replicator.free()


func _test_persistent_ids() -> void:
	var allocator := PersistentIdAllocator.new("A7F2")
	_expect(allocator.next_id(&"RIDE") == "A7F2-RIDE-000001", "persistent ID GDD format")
	_expect(allocator.next_id(&"RIDE") == "A7F2-RIDE-000002", "persistent ID increments")
	_expect(allocator.next_id(&"SHOP") == "A7F2-SHOP-000001", "persistent IDs count by category")
	var restored := PersistentIdAllocator.new("A7F2")
	_expect(restored.restore_counters(allocator.capture_counters()) == OK, "ID counters restore")
	_expect(restored.next_id(&"RIDE") == "A7F2-RIDE-000003", "restored ID counter continues")


func _test_save_schema() -> void:
	var document: Dictionary = SaveSchema.create_document("TEST0001", 42)
	var normalized: Dictionary = SaveMigrations.normalize(document)
	_expect(normalized.get("ok", false), "current save schema validates")
	var future_document: Dictionary = document.duplicate(true)
	future_document["schema_version"] = "2.0.0"
	var future_result: Dictionary = SaveMigrations.normalize(future_document)
	_expect(not future_result.get("ok", true), "future major save is rejected")
	_expect(future_result.get("incompatible_major", false), "major incompatibility is explicit")


func _test_save_repository_round_trip() -> void:
	var test_root: String = "user://park_crew_tests/run_%d" % Time.get_ticks_usec()
	var repository := SaveRepository.new(test_root)
	var document: Dictionary = SaveSchema.create_document("TEST0002", 73)
	(document["economy"] as Dictionary)["cash"] = 9876
	_expect(repository.save_slot("round_trip", document) == OK, "save repository writes atomically")
	var loaded: Dictionary = repository.load_slot("round_trip")
	_expect(loaded.get("ok", false), "save repository reads current schema")
	if loaded.get("ok", false):
		var loaded_document: Dictionary = loaded["document"] as Dictionary
		var loaded_cash: Variant = (loaded_document["economy"] as Dictionary)["cash"]
		_expect(typeof(loaded_cash) == TYPE_INT, "save round trip preserves integer types")
		_expect(loaded_cash == 9876, "save round trip preserves semantic values")
	_expect(
		repository.save_slot("../invalid", document) == ERR_INVALID_PARAMETER,
		"save slots reject path traversal"
	)
	_cleanup_test_save_directory(test_root, ["round_trip"])


func _test_power_grid_thresholds() -> void:
	var grid := ParkPowerGrid.new()
	root.add_child(grid)
	var consumer := MockPowerConsumer.new(20.0)
	root.add_child(consumer)
	grid.register_consumer(&"TEST", consumer)
	grid._simulate_tick(0.25)
	_expect(is_equal_approx(grid.available_power_kw(), 108.0), "power grid reserves 10 percent safety")
	_expect(grid.state == ParkPowerGrid.GridState.NORMAL, "power grid normal below 75 percent")
	consumer.draw_kw = 90.0
	grid._simulate_tick(0.25)
	_expect(
		grid.state == ParkPowerGrid.GridState.CAPACITY_WARNING,
		"power grid warns between 75 and 100 percent"
	)
	consumer.draw_kw = 120.0
	for _tick: int in 20:
		grid._simulate_tick(0.25)
	_expect(grid.state == ParkPowerGrid.GridState.BROWNOUT, "power grid brownout after five seconds")
	consumer.draw_kw = 140.0
	for _tick: int in 4:
		grid._simulate_tick(0.25)
	_expect(grid.state == ParkPowerGrid.GridState.TRIPPED, "breaker trips above 125 percent")
	_expect(not consumer.powered, "tripped breaker removes consumer power")
	consumer.draw_kw = 10.0
	_expect(grid.reset_breaker(), "breaker resets after load reduction")
	_expect(consumer.powered, "breaker reset restores consumer power")
	grid.unregister_consumer(&"TEST")
	consumer.queue_free()
	grid.queue_free()


func _test_main_power_startup() -> void:
	var packed := load("res://main/main.tscn") as PackedScene
	_expect(packed != null, "main scene loads for power startup test")
	if packed == null:
		return
	var main_scene := packed.instantiate() as ParkCrewMain
	root.add_child(main_scene)
	var grid := main_scene.get_node("Match/MatchSystems/PowerGrid") as ParkPowerGrid
	var carousel := (
		main_scene.get_node("Match/WorldRoot/PrototypePark/Carousel") as RideStateMachine
	)
	_expect(not grid.source_online, "fresh Gate 1 park generator starts offline")
	_expect(grid.state == ParkPowerGrid.GridState.OFFLINE, "offline generator exposes OFFLINE grid state")
	_expect(not carousel.has_power, "fresh Carousel is unpowered")
	_expect(grid.set_source_online(true), "player can start the park generator")
	_expect(grid.source_online and carousel.has_power, "online generator powers registered consumers")
	_expect(not grid.set_source_online(true), "starting an online generator is an idempotent no-op")
	var operations := main_scene.get_node("Network/ParkOperationsReplicator") as ParkOperationsReplicator
	_expect(operations != null, "main scene owns the park operations replicator")
	var semantic_snapshot: Dictionary = operations._capture_semantic_snapshot()
	_expect(
		operations.semantic_snapshot_is_valid(semantic_snapshot),
		"operations replicator accepts a complete semantic snapshot"
	)
	var malformed_semantics: Dictionary = semantic_snapshot.duplicate(true)
	malformed_semantics["staff"] = []
	_expect(
		not operations.semantic_snapshot_is_valid(malformed_semantics),
		"operations replicator rejects malformed staff snapshot sizes"
	)
	main_scene.free()


func _test_daily_finance_ledger() -> void:
	var economy := ParkEconomy.new()
	economy.name = "LedgerTestEconomy"
	economy.starting_cash = 8000
	root.add_child(economy)
	var ledger := DailyFinanceLedger.new()
	ledger.name = "LedgerTest"
	ledger.economy_path = NodePath("../LedgerTestEconomy")
	root.add_child(ledger)
	ledger.begin_day(1)
	ledger.record_visitors(10)
	ledger.record_revenue(&"entry_revenue", 60, &"S01_GATE")
	ledger.record_revenue(&"ride_revenue", 30, &"R01_CAROUSEL")
	ledger.record_expense(&"cost_of_goods", 10, &"S02_DRINK")
	ledger.record_expense(&"park_fee", 100)
	var report: Dictionary = ledger.close_day()
	_expect(report.get("visitors") == 10, "daily report records visitors")
	_expect(report.get("gross_revenue") == 90, "daily report totals revenue")
	_expect(report.get("total_expenses") == 110, "daily report totals expenses")
	_expect(report.get("net_profit") == -20, "daily report calculates net profit")
	_expect(economy.cash == 7980, "daily ledger settles shared park cash")
	ledger.queue_free()
	economy.queue_free()


func _test_guest_runtime_snapshots() -> void:
	var definition := (
		load("res://gameplay/guests/guest_crowd_definition.tres") as GuestCrowdDefinition
	)
	_expect(is_equal_approx(definition.simulation_step_s, 0.25), "guest needs simulate at GDD 4 Hz")
	var source := GuestCrowdSimulator.new()
	source.name = "SnapshotSourceCrowd"
	source.definition = definition
	source.guest_count = 4
	root.add_child(source)
	source.set_day_context(1, true)
	source.set_active_guest_count(4)
	source._physics_process(0.25)
	var first_snapshot: Dictionary = source.capture_runtime_snapshot()
	var replica := GuestCrowdSimulator.new()
	replica.name = "SnapshotReplicaCrowd"
	replica.definition = definition
	replica.guest_count = 4
	root.add_child(replica)
	replica.set_runtime_replica_mode(true)
	replica.set_physics_process(false)
	_expect(replica.apply_runtime_snapshot(first_snapshot, 0.0) == OK, "crowd applies a valid runtime snapshot")
	_expect(replica.active_guest_count == 4, "crowd snapshot applies active guest count")
	_expect(
		replica.guest_destination(0) == source.guest_destination(0),
		"crowd snapshot applies guest destinations"
	)
	var malformed_snapshot: Dictionary = first_snapshot.duplicate(true)
	malformed_snapshot["positions"] = PackedVector3Array([Vector3.ZERO])
	_expect(
		replica.apply_runtime_snapshot(malformed_snapshot, 0.0) == ERR_INVALID_DATA,
		"crowd rejects malformed snapshot array sizes"
	)
	source._physics_process(0.25)
	var moving_snapshot: Dictionary = source.capture_runtime_snapshot()
	var visual_before: Vector3 = replica.guest_visual_position(0)
	var authoritative_position: Vector3 = (moving_snapshot["positions"] as PackedVector3Array)[0]
	_expect(replica.apply_runtime_snapshot(moving_snapshot, 0.1) == OK, "crowd accepts interpolated runtime snapshot")
	replica._process(0.05)
	var visual_midpoint: Vector3 = replica.guest_visual_position(0)
	_expect(
		visual_midpoint.distance_to(authoritative_position)
		< visual_before.distance_to(authoritative_position),
		"crowd replica interpolates toward the authoritative position"
	)
	replica._process(0.05)
	_expect(
		replica.guest_visual_position(0).is_equal_approx(authoritative_position),
		"crowd interpolation reaches the authoritative position"
	)
	source._positions[0] = Vector3(7.25, 0.0, -3.5)
	source._targets[0] = Vector3(8.0, 0.0, -3.5)
	source._states[0] = GuestCrowdSimulator.GuestState.QUEUEING
	source._destinations[0] = GuestCrowdSimulator.Destination.DRINK_KIOSK
	source._fun[0] = 37.5
	source._rest[0] = 44.0
	source._decision_remaining_s[0] = 2.25
	var persistent_crowd: Dictionary = source.capture_persistent_state()
	var persistent_crowd_round_trip: Variant = JSON.parse_string(
		JSON.stringify(persistent_crowd)
	)
	var restored := GuestCrowdSimulator.new()
	restored.name = "PersistentRestoredCrowd"
	restored.definition = definition
	restored.guest_count = 4
	root.add_child(restored)
	_expect(
		typeof(persistent_crowd_round_trip) == TYPE_DICTIONARY
		and restored.restore_persistent_state(
			persistent_crowd_round_trip as Dictionary
		) == OK,
		"crowd restores exact per-guest state after a JSON round trip"
	)
	_expect(
		restored.guest_visual_position(0).is_equal_approx(Vector3(7.25, 0.0, -3.5)),
		"crowd persistence preserves exact guest position"
	)
	_expect(
		restored.guest_state(0) == GuestCrowdSimulator.GuestState.QUEUEING
		and restored.guest_destination(0) == GuestCrowdSimulator.Destination.DRINK_KIOSK,
		"crowd persistence preserves exact semantic queue ownership"
	)
	_expect(
		is_equal_approx(restored.guest_needs(0).get("fun", 0.0), 37.5)
		and is_equal_approx(restored.guest_needs(0).get("rest", 0.0), 44.0),
		"crowd persistence preserves exact needs"
	)
	var malformed_persistent: Dictionary = persistent_crowd.duplicate(true)
	var malformed_guests: Array = malformed_persistent["runtime_guests"] as Array
	(malformed_guests[0] as Dictionary)["position"] = [NAN, 0.0, 0.0]
	_expect(
		restored.restore_persistent_state(malformed_persistent) == ERR_INVALID_DATA,
		"crowd persistence rejects non-finite exact guest state"
	)
	var legacy_aggregate: Dictionary = persistent_crowd.duplicate(true)
	legacy_aggregate.erase("runtime_guests")
	_expect(
		restored.restore_persistent_state(legacy_aggregate) == OK,
		"aggregate-only legacy crowd saves use a safe deterministic fallback"
	)
	var bench := ParkBench.new()
	bench.position = source.to_global(source._positions[0])
	root.add_child(bench)
	_expect(
		source.nearest_available_bench(source.to_global(source._positions[0])) == bench,
		"guest crowd discovers constructed benches through the neutral amenity group"
	)
	var rest_before: float = source.guest_needs(0).get("rest", 0.0)
	_expect(source.begin_bench_rest(0, bench), "guest reserves one of the bench's three seats")
	_expect(source.apply_bench_rest(0, 1.0), "bench applies authored rest recovery")
	_expect(
		is_equal_approx(
			source.guest_needs(0).get("rest", 0.0),
			minf(rest_before + 1.8, 100.0)
		),
		"bench restores exactly 1.8 Rest per second"
	)
	_expect(source.end_bench_rest(0, bench), "guest releases the occupied bench seat")
	var trash_bin := ParkTrashBin.new()
	trash_bin.position = source.to_global(source._positions[0])
	root.add_child(trash_bin)
	var litter_before: int = source.litter_count()
	_expect(
		not source.record_drink_litter(0) and trash_bin.fill_units == 1,
		"drink waste uses an available trash bin within the GDD 20 meter coverage"
	)
	trash_bin.position += Vector3(30.0, 0.0, 0.0)
	_expect(source.record_drink_litter(0), "uncovered drink waste becomes visible litter")
	_expect(source.litter_count() == litter_before + 1, "crowd exposes visible litter count")
	_expect(
		source.average_satisfaction() >= 0.0 and source.average_satisfaction() <= 100.0,
		"crowd exposes stable zero-to-one-hundred average satisfaction"
	)
	trash_bin.free()
	bench.free()
	restored.free()
	replica.free()
	source.free()


func _test_prototype_day_flow() -> void:
	var packed := load("res://main/main.tscn") as PackedScene
	_expect(packed != null, "main scene loads for prototype day-flow test")
	if packed == null:
		return
	var main_scene := packed.instantiate() as ParkCrewMain
	root.add_child(main_scene)
	var phase_manager := (
		main_scene.get_node("Match/MatchSystems/PhaseManager") as GamePhaseManager
	)
	var ledger := (
		main_scene.get_node("Match/MatchSystems/DailyFinanceLedger") as DailyFinanceLedger
	)
	var economy := main_scene.get_node("Match/MatchSystems/ParkEconomy") as ParkEconomy
	var power_grid := main_scene.get_node("Match/MatchSystems/PowerGrid") as ParkPowerGrid
	var flow := main_scene.get_node("Match/MatchSystems/PrototypeParkFlow") as PrototypeParkFlow
	var crowd := (
		main_scene.get_node("Match/WorldRoot/PrototypePark/GuestCrowd") as GuestCrowdSimulator
	)
	var carousel := (
		main_scene.get_node("Match/WorldRoot/PrototypePark/Carousel") as RideStateMachine
	)
	_expect(ledger.is_day_open and ledger.current_day == 1, "day one ledger begins in Preparation")
	carousel.current_state = RideStateMachine.State.READY
	carousel.has_fault = false
	carousel.repair_stage = RideStateMachine.RepairStage.NONE
	carousel.set_power_available(true)
	_expect(
		carousel.perform_explicit_loading_open(),
		"economy proof opens Carousel loading explicitly"
	)
	phase_manager.advance_phase()
	_expect(crowd.active_guest_count == 16, "Opening admits cumulative 20 percent")
	_expect(ledger.visitors == 16, "Opening records cumulative 20 percent visitors")
	_expect(
		ledger.revenue.get("ride_revenue", 0) == 0,
		"arrival cohorts no longer project ride revenue"
	)
	crowd._set_destination(0, GuestCrowdSimulator.Destination.CAROUSEL)
	crowd._set_state(0, GuestCrowdSimulator.GuestState.QUEUEING)
	_expect(carousel.try_join_npc_queue(0), "active guest joins the operational Carousel")
	for _boarding_tick: int in (
		ceili(
			carousel.npc_boarding_interval_s()
			* carousel.semantic_tick_rate_hz
			/ carousel.prototype_time_scale
		) + 1
	):
		carousel._process(1.0 / carousel.semantic_tick_rate_hz)
	_expect(
		crowd.guest_state(0) == GuestCrowdSimulator.GuestState.VISITING_RIDE,
		"guest enters VisitingRide only after real boarding"
	)
	_expect(
		carousel.perform_explicit_dispatch(),
		"economy proof dispatches the boarded guest explicitly"
	)
	carousel.state_elapsed_s = carousel.definition.cycle_time_s
	carousel._process(0.0)
	_expect(
		ledger.revenue.get("ride_revenue", 0) == carousel.definition.ticket_price,
		"one actually completed Carousel rider earns exactly one ticket"
	)
	carousel._process(0.0)
	_expect(
		ledger.revenue.get("ride_revenue", 0) == carousel.definition.ticket_price,
		"late ride ticks do not duplicate ticket revenue"
	)
	phase_manager.advance_phase()
	_expect(crowd.active_guest_count == 40, "Main Shift starts at cumulative 50 percent")
	_expect(ledger.visitors == 40, "Main Shift records cumulative 50 percent visitors")
	phase_manager.elapsed_in_phase_s = (
		phase_manager.schedule.duration_for_phase(GamePhaseManager.Phase.MAIN_SHIFT) * 0.5
	)
	flow._process(0.0)
	_expect(crowd.active_guest_count == 60, "Main Shift midpoint reaches cumulative 75 percent")
	_expect(ledger.visitors == 60, "Main Shift midpoint records cumulative 75 percent visitors")
	phase_manager.advance_phase()
	_expect(crowd.active_guest_count == 80, "Peak reaches cumulative 100 percent")
	_expect(ledger.visitors == 80, "Peak records the complete daily cohort")
	phase_manager.advance_phase()
	_expect(ledger.reports.is_empty(), "Closing starts before the finance report is closed")
	phase_manager.elapsed_in_phase_s = (
		phase_manager.schedule.duration_for_phase(GamePhaseManager.Phase.CLOSING) * 0.5
	)
	flow._process(0.0)
	_expect(crowd.active_guest_count == 40, "Closing visibly drains half the active guests")
	power_grid.energy_used_kwh_equivalent = 10.0
	phase_manager.advance_phase()
	_expect(crowd.active_guest_count == 0, "Summary forces all remaining guests to leave")
	_expect(ledger.reports.size() == 1, "finance report closes on transition into Summary")
	_expect(not ledger.is_day_open, "settled Summary ledger is closed")
	var report: Dictionary = ledger.reports.back()
	_expect(report.get("day") == 1, "Summary report belongs to the completed day")
	_expect(report.get("visitors") == 80, "Summary report contains the full daily cohort")
	_expect(report.get("wages") == 250, "Summary settles all prototype staff wages")
	_expect(report.get("maintenance") == 34, "rainy Summary settles ride maintenance")
	_expect(report.get("power") == 2, "Summary settles accumulated power usage")
	_expect(report.get("park_fee") == 100, "Summary settles the daily park fee")
	_expect(is_zero_approx(power_grid.energy_used_kwh_equivalent), "Summary resets daily power usage")
	var settled_cash: int = economy.cash
	flow._on_day_completed(1)
	_expect(ledger.reports.size() == 1, "duplicate completion signal cannot close twice")
	_expect(economy.cash == settled_cash, "duplicate completion signal cannot charge twice")
	_expect(phase_manager.start_next_day(), "next day may begin directly from Summary")
	_expect(ledger.is_day_open and ledger.current_day == 2, "Preparation begins exactly one new ledger")
	_expect(ledger.reports.size() == 1, "starting the next day preserves report history")
	main_scene.free()


func _test_vertical_slice_content() -> void:
	var packed := load("res://gameplay/world/prototype_park.tscn") as PackedScene
	_expect(packed != null, "vertical-slice park scene loads")
	if packed == null:
		return
	var park := packed.instantiate() as Node3D
	_expect(park.get_node_or_null("Carousel") is RideStateMachine, "vertical slice has Carousel")
	var pirate := park.get_node_or_null("PirateShip") as RideStateMachine
	_expect(pirate != null, "vertical slice has Pirate Ship")
	if pirate != null:
		_expect(pirate.get_node_or_null("Visual/SwingAssembly") is Node3D, "Pirate Ship has animated swing pivot")
	_expect(park.get_node_or_null("DrinkKiosk") != null, "vertical slice has drink kiosk")
	_expect(park.get_node_or_null("ToiletBlock") != null, "vertical slice has toilet")
	_expect(park.get_node_or_null("Workshop") != null, "vertical slice has workshop")
	_expect(park.get_node_or_null("SmallGenerator") != null, "vertical slice has generator")
	_expect(park.get_node_or_null("UtilityCart") != null, "vertical slice has utility cart")
	var crowd := park.get_node_or_null("GuestCrowd") as GuestCrowdSimulator
	_expect(crowd != null and crowd.guest_count == 80, "vertical slice has 80 guests")
	var roles: Array[int] = []
	for staff_name: String in ["RideOperator", "Vendor", "Cleaner"]:
		var staff_member := park.get_node_or_null(staff_name) as StaffMember
		if staff_member != null:
			roles.append(staff_member.role)
	_expect(roles.size() == 3, "vertical slice has three staff members")
	_expect(roles.has(StaffMember.Role.RIDE_OPERATOR), "vertical slice has ride operator")
	_expect(roles.has(StaffMember.Role.VENDOR), "vertical slice has vendor")
	_expect(roles.has(StaffMember.Role.CLEANER), "vertical slice has cleaner")
	park.free()


func _test_weather_modifiers() -> void:
	var weather := WeatherManager.new()
	_expect(is_equal_approx(weather.outdoor_demand_multiplier(), 1.0), "clear weather keeps demand")
	weather.current_weather = WeatherManager.Weather.LIGHT_RAIN
	_expect(is_equal_approx(weather.outdoor_demand_multiplier(), 0.75), "light rain reduces outdoor demand by 25 percent")
	_expect(is_equal_approx(weather.outdoor_wear_multiplier(), 1.15), "light rain increases outdoor wear by 15 percent")
	var ride := RideStateMachine.new()
	ride.definition = load("res://gameplay/rides/carousel/carousel_definition.tres") as RideDefinition
	_expect(
		is_equal_approx(
			ride.effective_outdoor_demand_multiplier(weather.outdoor_demand_multiplier()),
			0.75
		),
		"rain reduces demand for an uncovered outdoor ride"
	)
	ride.install_upgrade(&"WEATHER_CANOPY")
	_expect(
		is_equal_approx(
			ride.effective_outdoor_demand_multiplier(weather.outdoor_demand_multiplier()),
			0.95
		),
		"Weather Canopy protects outdoor ride demand"
	)
	ride.free()
	weather.free()


func _test_construction_catalog() -> void:
	var expected: Dictionary[String, int] = {
		"res://gameplay/construction/definitions/bench.tres": 180,
		"res://gameplay/construction/definitions/trash_bin.tres": 90,
		"res://gameplay/construction/definitions/park_lamp.tres": 260,
	}
	for path: String in expected:
		var definition := load(path) as BuildableDefinition
		_expect(definition != null, "construction definition loads: %s" % path)
		if definition != null:
			_expect(definition.cost == expected[path], "construction cost matches GDD: %s" % path)
			_expect(definition.scene != null, "construction definition has scene: %s" % path)


func _test_construction_authority_guards() -> void:
	var packed := load("res://main/main.tscn") as PackedScene
	var main_scene := packed.instantiate() as ParkCrewMain
	root.add_child(main_scene)
	var construction := (
		main_scene.get_node("Match/MatchSystems/ConstructionManager") as ConstructionManager
	)
	var economy := main_scene.get_node("Match/MatchSystems/ParkEconomy") as ParkEconomy
	var phase := main_scene.get_node("Match/MatchSystems/PhaseManager") as GamePhaseManager
	var initial_cash: int = economy.cash
	_expect(
		not construction.request_placement(0, Vector3(NAN, 0.0, 0.0)),
		"construction rejects non-finite positions"
	)
	_expect(
		not construction.request_placement(0, Vector3.ZERO, INF),
		"construction rejects non-finite rotations"
	)
	_expect(
		construction.request_placement(0, Vector3(30.0, 0.0, 30.0)),
		"construction accepts a valid in-bounds placement"
	)
	_expect(economy.cash == initial_cash - 180, "valid construction spends its GDD cost once")
	_expect(
		not construction.request_placement(1, Vector3(30.0, 0.0, 30.0)),
		"construction rejects overlapping footprints"
	)
	_expect(economy.cash == initial_cash - 180, "rejected construction does not spend cash")
	phase.current_phase = GamePhaseManager.Phase.SUMMARY
	_expect(
		not construction.request_placement(1, Vector3(34.0, 0.0, 30.0)),
		"construction rejects placements during Summary"
	)
	main_scene.free()


func _cleanup_test_save_directory(root_path: String, slots: Array[String]) -> void:
	for slot_name: String in slots:
		var path: String = "%s/%s.json" % [root_path, slot_name]
		for suffix: String in ["", ".tmp", ".bak"]:
			var candidate: String = "%s%s" % [path, suffix]
			if FileAccess.file_exists(candidate):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(candidate))
	var absolute_root: String = ProjectSettings.globalize_path(root_path)
	if DirAccess.dir_exists_absolute(absolute_root):
		DirAccess.remove_absolute(absolute_root)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
