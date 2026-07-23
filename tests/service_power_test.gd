extends SceneTree


var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred(&"_run")


func _run() -> void:
	var world := Node3D.new()
	world.name = "ServicePowerTestWorld"
	root.add_child(world)

	var grid := ParkPowerGrid.new()
	grid.name = "PowerGrid"
	grid.starts_online = false
	world.add_child(grid)

	var local_player := Node3D.new()
	local_player.name = "LocalPlayer"
	world.add_child(local_player)

	var kiosk_scene := load("res://gameplay/buildings/drink_kiosk.tscn") as PackedScene
	var toilet_scene := load("res://gameplay/buildings/toilet_block.tscn") as PackedScene
	var workshop_scene := load("res://gameplay/buildings/workshop.tscn") as PackedScene
	_expect(kiosk_scene != null, "Drink Kiosk scene loads")
	_expect(toilet_scene != null, "Toilet scene loads")
	_expect(workshop_scene != null, "Workshop scene loads")
	if kiosk_scene == null or toilet_scene == null or workshop_scene == null:
		await _finish(world)
		return

	var kiosk := kiosk_scene.instantiate() as DrinkKiosk
	kiosk.name = "DrinkKiosk"
	kiosk.power_grid_path = NodePath("../PowerGrid")
	kiosk.local_player_path = NodePath("../LocalPlayer")
	world.add_child(kiosk)
	var toilet := toilet_scene.instantiate() as ToiletBlock
	toilet.name = "ToiletBlock"
	toilet.power_grid_path = NodePath("../PowerGrid")
	toilet.local_player_path = NodePath("../LocalPlayer")
	world.add_child(toilet)
	var workshop := workshop_scene.instantiate() as WorkshopInventory
	workshop.name = "Workshop"
	workshop.power_grid_path = NodePath("../PowerGrid")
	workshop.local_player_path = NodePath("../LocalPlayer")
	world.add_child(workshop)
	await process_frame

	_expect(kiosk.get_node_or_null("ManualCounter") is DrinkKioskCounter, "Kiosk owns a physical manual counter")
	_expect(toilet.get_node_or_null("ServicePanel") is ToiletServicePanel, "Toilet owns a physical service panel")
	_expect(grid.registered_consumer_count() == 3, "All three service buildings register with the grid")
	_expect(is_equal_approx(kiosk.current_power_draw_kw(), 4.0), "Drink Kiosk uses the GDD 4 kW load")
	_expect(is_equal_approx(toilet.current_power_draw_kw(), 5.0), "Toilet uses the GDD 5 kW load")
	_expect(is_equal_approx(workshop.current_power_draw_kw(), 15.0), "Workshop uses the GDD 15 kW load")
	_expect(is_equal_approx(grid.current_draw_kw, 24.0), "Service loads total exactly 24 kW")
	_expect(not kiosk.has_power and not toilet.has_power and not workshop.has_power, "Offline generator immediately blackouts services")

	_expect(grid.set_source_online(true), "Grid can energize services")
	_expect(kiosk.has_power and toilet.has_power and workshop.has_power, "Online grid powers every service building")

	var vendor := Node.new()
	vendor.name = "Vendor"
	world.add_child(vendor)
	_expect(kiosk.assign_staff(vendor), "Kiosk keeps NPC vendor assignment")
	_expect(kiosk.set_staff_on_duty(vendor, true), "NPC vendor automation remains available")
	_expect(kiosk.try_join_queue(7), "Powered kiosk accepts a guest")
	kiosk._physics_process(0.01)
	_expect(kiosk.active_guest_id() == 7, "NPC automation starts the queued order")
	local_player.global_position = kiosk.get_node("ManualCounter").global_position + Vector3(20.0, 0.0, 0.0)
	_expect(
		not kiosk.request_manual_action(DrinkKiosk.ManualAction.SERVE_ORDER, local_player),
		"Kiosk rejects an out-of-range local action"
	)
	local_player.global_position = kiosk.get_node("ManualCounter").global_position
	_expect(
		kiosk.request_manual_action(DrinkKiosk.ManualAction.SERVE_ORDER, local_player),
		"Nearby player can manually serve the active order"
	)
	_expect(kiosk.completed_orders == 1 and kiosk.stock_units == 47, "Manual service completes the order and consumes stock")
	kiosk.stock_units = kiosk.definition.stock_capacity - kiosk.definition.crate_size
	_expect(
		kiosk.request_manual_action(DrinkKiosk.ManualAction.RESTOCK_CRATE, local_player),
		"Nearby player can restock one authored crate"
	)
	_expect(kiosk.stock_units == kiosk.definition.stock_capacity, "Kiosk crate restock respects capacity")
	kiosk.set_ice_available(false)
	_expect(kiosk.request_manual_action(DrinkKiosk.ManualAction.REFILL_ICE, local_player), "Player can refill ice")
	kiosk.set_co2_available(false)
	_expect(kiosk.request_manual_action(DrinkKiosk.ManualAction.REPLACE_CO2, local_player), "Player can replace CO2")

	local_player.global_position = toilet.get_node("ServicePanel").global_position + Vector3(20.0, 0.0, 0.0)
	_expect(
		not toilet.request_manual_action(ToiletBlock.ManualAction.OPEN_STALL, local_player),
		"Toilet rejects an out-of-range local action"
	)
	local_player.global_position = toilet.get_node("ServicePanel").global_position
	var initial_open_stalls: int = toilet.open_stall_count
	_expect(
		toilet.request_manual_action(ToiletBlock.ManualAction.OPEN_STALL, local_player),
		"Nearby player can open a stall"
	)
	_expect(toilet.open_stall_count == initial_open_stalls + 1, "Manual stall action increases capacity once")
	toilet.cleanliness = 50.0
	_expect(
		toilet.request_manual_action(ToiletBlock.ManualAction.CLEAN_STALL, local_player),
		"Nearby player can clean an unoccupied stall"
	)
	_expect(is_equal_approx(toilet.cleanliness, 95.0), "Manual cleaning applies the authored +45 cleanliness")
	toilet.soap_units = 0
	toilet.paper_units = 0
	_expect(
		toilet.request_manual_action(ToiletBlock.ManualAction.RESTOCK_SUPPLIES, local_player),
		"Nearby player can restock toilet supplies"
	)
	_expect(
		toilet.soap_units == toilet.definition.soap_capacity
		and toilet.paper_units == toilet.definition.paper_capacity,
		"Manual restock fills authored soap and paper capacities"
	)

	_expect(kiosk.try_join_queue(8), "NPC kiosk automation accepts another powered order")
	kiosk._physics_process(0.01)
	var kiosk_remaining_before_blackout: float = kiosk._service_remaining_s
	_expect(toilet.try_join_queue(9), "Powered toilet accepts another guest")
	toilet._physics_process(0.0)
	var toilet_remaining_before_blackout: float = float(toilet._active_users.get(9, -1.0))
	var cleaner := Node.new()
	cleaner.name = "Cleaner"
	world.add_child(cleaner)
	_expect(toilet.assign_staff(cleaner), "Toilet keeps NPC cleaner assignment")
	_expect(toilet.set_staff_on_duty(cleaner, true), "NPC cleaner automation remains available")
	local_player.global_position = workshop.get_pickup_world_position()
	_expect(workshop.request_part(WorkshopInventory.DRIVE_BELT), "Powered Workshop dispenses a repair part")
	_expect(grid.set_source_online(false), "Grid can enter blackout")
	kiosk._physics_process(10.0)
	toilet._physics_process(10.0)
	_expect(
		is_equal_approx(kiosk._service_remaining_s, kiosk_remaining_before_blackout),
		"Kiosk order timer pauses during blackout"
	)
	_expect(
		is_equal_approx(float(toilet._active_users.get(9, -1.0)), toilet_remaining_before_blackout),
		"Toilet visit timer pauses during blackout"
	)
	toilet.cleanliness = 0.0
	_expect(
		not toilet.perform_staff_service(toilet.definition.cleaning_time_s, cleaner),
		"NPC cleaner automation pauses during blackout"
	)
	_expect(not workshop.request_part(WorkshopInventory.DRIVE_BELT), "Workshop blocks pickup during blackout")
	_expect(not kiosk.is_available() and not toilet.is_available(), "Blackout makes guest services unavailable")
	var kiosk_snapshot: Dictionary = kiosk.capture_persistent_state()
	var toilet_snapshot: Dictionary = toilet.capture_persistent_state()
	var workshop_snapshot: Dictionary = workshop.capture_persistent_state()
	_expect(kiosk_snapshot.get("has_power") == false, "Kiosk snapshot persists powered state")
	_expect(toilet_snapshot.get("has_power") == false, "Toilet snapshot persists powered state")
	_expect(workshop_snapshot.get("has_power") == false, "Workshop snapshot persists powered state")
	kiosk.set_power_available(true)
	toilet.set_power_available(true)
	workshop.set_power_available(true)
	_expect(kiosk.restore_persistent_state(kiosk_snapshot) == OK, "Kiosk powered state restores")
	_expect(toilet.restore_persistent_state(toilet_snapshot) == OK, "Toilet powered state restores")
	_expect(workshop.restore_persistent_state(workshop_snapshot) == OK, "Workshop powered state restores")
	_expect(
		not kiosk.has_power and not toilet.has_power and not workshop.has_power,
		"Service snapshots round-trip blackout state"
	)

	_expect(grid.set_source_online(true), "Grid re-energizes for dynamic consumer test")
	var lamp_scene := load(
		"res://gameplay/construction/props/park_lamp.tscn"
	) as PackedScene
	var lamp := lamp_scene.instantiate() as PoweredParkLamp
	lamp.name = "BUILD-000001"
	lamp.set_meta(&"construction_runtime", true)
	lamp.power_grid_path = NodePath("../PowerGrid")
	world.add_child(lamp)
	var lamp_light := lamp.get_node("Body/Light") as OmniLight3D
	_expect(grid.has_consumer(&"BUILD-000001"), "Built lamp registers its unique runtime consumer ID")
	_expect(is_equal_approx(lamp.current_power_draw_kw(), 0.2), "Park Lamp uses the GDD 0.2 kW load")
	_expect(lamp_light.visible, "Powered built lamp light is visible")
	grid.set_source_online(false)
	_expect(not lamp_light.visible, "Built lamp goes dark during blackout")
	grid.set_source_online(true)
	_expect(lamp_light.visible, "Built lamp relights when power returns")

	var trash_scene := load(
		"res://gameplay/construction/props/trash_bin.tscn"
	) as PackedScene
	var trash_bin := trash_scene.instantiate() as ParkTrashBin
	trash_bin.name = "BUILD-000002"
	world.add_child(trash_bin)
	_expect(
		trash_bin.try_dispose_litter(trash_bin.global_position, 24),
		"Built trash bin accepts litter inside its 20 m coverage"
	)
	_expect(
		not trash_bin.try_dispose_litter(trash_bin.global_position + Vector3(21.0, 0.0, 0.0)),
		"Built trash bin rejects litter outside its 20 m coverage"
	)
	_expect(trash_bin.needs_emptying(), "Trash bin raises its 80 percent emptying threshold")
	var trash_snapshot: Dictionary = trash_bin.capture_persistent_state()
	_expect(trash_bin.empty_authoritative(), "Trash bin can be emptied authoritatively")
	_expect(
		trash_bin.restore_persistent_state(trash_snapshot) == OK
		and trash_bin.fill_units == 24,
		"Trash-bin fill state round-trips"
	)

	var bench_scene := load(
		"res://gameplay/construction/props/bench.tscn"
	) as PackedScene
	var bench := bench_scene.instantiate() as ParkBench
	bench.name = "BUILD-000003"
	world.add_child(bench)
	_expect(
		bench.try_seat_guest(1)
		and bench.try_seat_guest(2)
		and bench.try_seat_guest(3),
		"Built bench accepts its three authored seats"
	)
	_expect(not bench.try_seat_guest(4), "Built bench rejects a fourth guest")
	_expect(bench.release_guest(2) and bench.has_available_seat(), "Bench releases a reserved seat")

	await _finish(world)


func _finish(world: Node) -> void:
	world.queue_free()
	await process_frame
	if _failures.is_empty():
		print("Service power tests: PASS")
		quit(0)
		return
	for failure: String in _failures:
		printerr("FAIL: %s" % failure)
	printerr("Service power tests: %d failure(s)" % _failures.size())
	quit(1)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
