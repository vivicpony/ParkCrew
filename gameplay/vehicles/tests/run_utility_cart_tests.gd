extends SceneTree


class FakePlayer:
	extends Node3D

	var mounted_cart: UtilityCart
	var mounted_anchor: Node3D
	var received_exit_transform: Transform3D = Transform3D.IDENTITY
	var unmount_count: int = 0

	func mount_utility_cart(
		cart: UtilityCart,
		anchor: Node3D,
		exit_transform: Transform3D
	) -> bool:
		mounted_cart = cart
		mounted_anchor = anchor
		received_exit_transform = exit_transform
		return true

	func unmount_utility_cart() -> void:
		mounted_cart = null
		mounted_anchor = null
		unmount_count += 1


var _failure_count: int = 0


func _initialize() -> void:
	call_deferred(&"_run")


func _run() -> void:
	_test_motion_limits()
	await _test_offline_driver_lifecycle()
	if _failure_count == 0:
		print("Utility cart tests passed")
	else:
		push_error("Utility cart tests failed: %d" % _failure_count)
	quit(_failure_count)


func _test_motion_limits() -> void:
	var definition: UtilityCartDefinition = load(
		"res://gameplay/vehicles/utility_cart_definition.tres"
	) as UtilityCartDefinition
	_expect(definition != null, "definition loads")
	if definition == null:
		return
	var model: UtilityCartMotionModel = UtilityCartMotionModel.new()
	model.configure(definition)
	for _step: int in 200:
		model.step(1.0, false, false, definition.service_road_max_speed_mps, 0.05)
	_expect(
		is_equal_approx(model.speed_mps, definition.service_road_max_speed_mps),
		"service-road speed is capped at 12 m/s"
	)
	model.step(1.0, false, false, definition.public_zone_max_speed_mps, 0.05)
	_expect(
		model.speed_mps <= definition.public_zone_max_speed_mps,
		"public-zone speed is capped at 8 m/s"
	)
	model.step(1.0, false, false, definition.crowd_max_speed_mps, 0.05)
	_expect(
		model.speed_mps <= definition.crowd_max_speed_mps,
		"crowd speed is capped at 3 m/s"
	)
	model.reset()
	for _step: int in 200:
		model.step(-1.0, false, false, definition.service_road_max_speed_mps, 0.05)
	_expect(
		is_equal_approx(model.speed_mps, -definition.reverse_max_speed_mps),
		"reverse speed is capped"
	)
	model.synchronize_speed(
		definition.service_road_max_speed_mps,
		definition.service_road_max_speed_mps
	)
	var expected_turn_rad: float = (
		-definition.service_road_max_speed_mps / definition.turning_radius_m
	)
	_expect(
		is_equal_approx(model.steering_delta_rad(1.0, 1.0), expected_turn_rad),
		"steering follows the authored 3.2 m turning radius"
	)
	model.step(1.0, false, true, definition.service_road_max_speed_mps, 1.0)
	_expect(is_zero_approx(model.speed_mps), "emergency safety brake stops the cart")


func _test_offline_driver_lifecycle() -> void:
	var cart_scene: PackedScene = load(
		"res://gameplay/vehicles/utility_cart.tscn"
	) as PackedScene
	_expect(cart_scene != null, "utility cart scene loads")
	if cart_scene == null:
		return
	var cart: UtilityCart = cart_scene.instantiate() as UtilityCart
	_expect(cart != null, "utility cart root is CharacterBody3D-backed")
	if cart == null:
		return
	root.add_child(cart)
	await process_frame
	var distant_player: FakePlayer = FakePlayer.new()
	root.add_child(distant_player)
	distant_player.global_position = cart.driver_anchor.global_position + Vector3(20.0, 0.0, 0.0)
	_expect(
		not cart.request_driver(distant_player),
		"authority rejects an out-of-range driver request"
	)
	var player: FakePlayer = FakePlayer.new()
	root.add_child(player)
	player.global_position = cart.driver_anchor.global_position
	_expect(cart.request_driver(player), "offline driver request is accepted")
	_expect(cart.driver_peer_id == 1, "offline driver owns peer 1")
	_expect(cart.is_local_driver(), "local-driver query reflects ownership")
	_expect(player.mounted_cart == cart, "mount integration contract is invoked")
	_expect(player.mounted_anchor == cart.driver_anchor, "authored DriverAnchor is passed")
	var competing_player: FakePlayer = FakePlayer.new()
	root.add_child(competing_player)
	competing_player.global_position = cart.driver_anchor.global_position
	_expect(
		not cart.request_driver(competing_player),
		"a second driver cannot acquire the occupied seat"
	)
	_expect(cart.request_exit_driver(1), "offline exit request is accepted")
	_expect(not cart.has_driver(), "driver seat is released")
	_expect(player.unmount_count == 1, "unmount integration contract is invoked")
	distant_player.queue_free()
	competing_player.queue_free()
	player.queue_free()
	cart.queue_free()
	await process_frame


func _expect(condition: bool, message: String) -> void:
	if condition:
		return
	_failure_count += 1
	push_error("FAIL: %s" % message)
