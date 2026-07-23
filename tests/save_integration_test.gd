extends SceneTree


var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var packed := load("res://main/main.tscn") as PackedScene
	_expect(packed != null, "Main scene loads")
	if packed == null:
		_finish()
		return
	var main := packed.instantiate() as ParkCrewMain
	_expect(main != null, "Main scene has the expected root type")
	if main == null:
		_finish()
		return
	var save_manager := main.get_node(
		"Match/MatchSystems/SaveGameManager"
	) as SaveGameManager
	save_manager.autosave_enabled = false
	root.add_child(main)
	await process_frame

	var park := main.get_node("Match/WorldRoot/PrototypePark") as Node3D
	var crowd := park.get_node("GuestCrowd") as GuestCrowdSimulator
	var kiosk := park.get_node("DrinkKiosk") as DrinkKiosk
	var toilet := park.get_node("ToiletBlock") as ToiletBlock
	var carousel := park.get_node("Carousel") as RideStateMachine
	var vendor := park.get_node("Vendor") as StaffMember
	var grid := main.get_node("Match/MatchSystems/PowerGrid") as ParkPowerGrid

	grid.set_source_online(true)
	kiosk.set_open(true)
	toilet.set_open(true)
	if not kiosk.has_vendor_on_duty():
		kiosk.assign_staff(vendor)
		kiosk.set_staff_on_duty(vendor, true)
	crowd.set_active_guest_count(6)
	carousel.has_fault = false
	carousel.has_power = true
	carousel.current_state = RideStateMachine.State.READY
	crowd._destinations[0] = GuestCrowdSimulator.Destination.DRINK_KIOSK
	crowd._states[0] = GuestCrowdSimulator.GuestState.QUEUEING
	crowd._destinations[1] = GuestCrowdSimulator.Destination.TOILET
	crowd._states[1] = GuestCrowdSimulator.GuestState.QUEUEING
	crowd._destinations[2] = GuestCrowdSimulator.Destination.CAROUSEL
	crowd._states[2] = GuestCrowdSimulator.GuestState.QUEUEING
	_expect(kiosk.try_join_queue(0), "Kiosk accepts the saved guest")
	_expect(toilet.try_join_queue(1), "Toilet accepts the saved guest")
	_expect(carousel.try_join_npc_queue(2), "Carousel accepts the saved guest")

	var document: Dictionary = save_manager.capture_document("integration_test")
	save_manager.persistence_failed.connect(
		func(message: String) -> void: printerr("SAVE_INTEGRATION_DIAGNOSTIC: %s" % message)
	)
	_expect(kiosk.cancel_guest(0, &"test_mutation"), "Kiosk queue can be mutated")
	_expect(toilet.cancel_guest(1, &"test_mutation"), "Toilet queue can be mutated")
	_expect(carousel.cancel_npc_guest(2, &"test_mutation"), "Ride queue can be mutated")
	crowd._destinations[0] = GuestCrowdSimulator.Destination.EXIT
	crowd._destinations[1] = GuestCrowdSimulator.Destination.EXIT
	crowd._destinations[2] = GuestCrowdSimulator.Destination.EXIT

	_expect(save_manager._apply_document(document), "Complete semantic document restores")
	_expect(kiosk.has_guest(0), "Kiosk queue ownership survives crowd-first restore")
	_expect(toilet.has_guest(1), "Toilet queue ownership survives crowd-first restore")
	_expect(carousel.has_npc_guest(2), "Ride queue ownership survives restore")
	_expect(
		crowd._destinations[0] == GuestCrowdSimulator.Destination.DRINK_KIOSK
		and crowd._destinations[1] == GuestCrowdSimulator.Destination.TOILET
		and crowd._destinations[2] == GuestCrowdSimulator.Destination.CAROUSEL,
		"Exact guest destinations remain consistent with restored queues"
	)

	main.queue_free()
	await process_frame
	_finish()


func _finish() -> void:
	if _failures.is_empty():
		print("Save integration tests: PASS")
		quit(0)
		return
	for failure: String in _failures:
		printerr("FAIL: %s" % failure)
	printerr("Save integration tests: %d failure(s)" % _failures.size())
	quit(1)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
