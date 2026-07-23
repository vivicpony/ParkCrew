extends SceneTree


const TEST_PORT: int = 24863
const WAIT_STEP_S: float = 0.05
const TEST_TIMEOUT_S: float = 8.0


class NetworkFakePlayer:
	extends Node3D

	var is_mounted: bool = false
	var unmount_count: int = 0

	func mount_utility_cart(
		_cart: UtilityCart,
		_anchor: Node3D,
		_exit_transform: Transform3D
	) -> bool:
		is_mounted = true
		return true

	func unmount_utility_cart() -> void:
		is_mounted = false
		unmount_count += 1


func _initialize() -> void:
	call_deferred(&"_run")


func _run() -> void:
	var arguments: PackedStringArray = OS.get_cmdline_user_args()
	if arguments.is_empty() or arguments[0] not in ["host", "client"]:
		push_error("Expected -- host or -- client")
		quit(2)
		return
	if arguments[0] == "host":
		await _run_host()
	else:
		await _run_client()


func _run_host() -> void:
	var peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	var create_error: Error = peer.create_server(TEST_PORT, 4)
	if create_error != OK:
		_fail("host could not listen: %s" % error_string(create_error))
		return
	root.get_multiplayer().multiplayer_peer = peer
	_add_test_floor()
	var cart: UtilityCart = _add_cart()
	if cart == null:
		return
	if not await _wait_until(func() -> bool: return cart.has_driver()):
		_fail("host did not accept the enter intent")
		return
	var initial_position: Vector3 = cart.global_position
	if not await _wait_until(
		func() -> bool:
			var offset: Vector3 = cart.global_position - initial_position
			return Vector2(offset.x, offset.z).length() > 0.2
	):
		_fail("host did not simulate client input")
		return
	if not await _wait_until(func() -> bool: return not cart.has_driver()):
		_fail("host did not release the driver after exit intent")
		return
	if not await _wait_until(func() -> bool: return cart.has_driver()):
		_fail("host did not accept the second enter intent")
		return
	if not await _wait_until(func() -> bool: return not cart.has_driver()):
		_fail("host did not safely release the disconnected driver")
		return
	print("Utility cart network host: PASS")
	peer.close()
	quit(0)


func _run_client() -> void:
	var peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	var create_error: Error = peer.create_client("127.0.0.1", TEST_PORT)
	if create_error != OK:
		_fail("client could not start: %s" % error_string(create_error))
		return
	root.get_multiplayer().multiplayer_peer = peer
	_add_test_floor()
	var cart: UtilityCart = _add_cart()
	if cart == null:
		return
	if not await _wait_until(
		func() -> bool:
			return (
				peer.get_connection_status()
				== MultiplayerPeer.CONNECTION_CONNECTED
			)
	):
		_fail("client did not connect")
		return
	var player: NetworkFakePlayer = NetworkFakePlayer.new()
	player.name = "LocalDriver"
	root.add_child(player)
	player.global_position = cart.driver_anchor.global_position
	if not cart.request_driver(player):
		_fail("client could not submit enter intent")
		return
	if not await _wait_until(
		func() -> bool: return cart.is_local_driver() and player.is_mounted
	):
		_fail("client did not receive accepted enter ack")
		return
	cart.set_automatic_input_sampling_enabled(false)
	var initial_position: Vector3 = cart.global_position
	if not cart.submit_local_driver_input(1.0, 0.0, false):
		_fail("client could not submit driver input")
		return
	if not await _wait_until(
		func() -> bool:
			var offset: Vector3 = cart.global_position - initial_position
			return Vector2(offset.x, offset.z).length() > 0.15
	):
		_fail("client did not receive replicated 10 Hz movement")
		return
	if not cart.request_exit_driver(root.get_multiplayer().get_unique_id()):
		_fail("client could not submit exit intent")
		return
	if not await _wait_until(
		func() -> bool:
			return (
				not cart.has_driver()
				and not player.is_mounted
				and player.unmount_count == 1
			)
	):
		_fail("client did not receive accepted exit ack")
		return
	player.global_position = cart.driver_anchor.global_position
	if not cart.request_driver(player):
		_fail("client could not submit the second enter intent")
		return
	if not await _wait_until(
		func() -> bool: return cart.is_local_driver() and player.is_mounted
	):
		_fail("client did not receive the second enter ack")
		return
	print("Utility cart network client: PASS")
	peer.close()
	quit(0)


func _add_cart() -> UtilityCart:
	var cart_scene: PackedScene = load(
		"res://gameplay/vehicles/utility_cart.tscn"
	) as PackedScene
	if cart_scene == null:
		_fail("utility cart scene did not load")
		return null
	var cart: UtilityCart = cart_scene.instantiate() as UtilityCart
	if cart == null:
		_fail("utility cart scene has the wrong root type")
		return null
	root.add_child(cart)
	return cart


func _add_test_floor() -> void:
	var floor_body: StaticBody3D = StaticBody3D.new()
	floor_body.name = "Floor"
	var floor_collision: CollisionShape3D = CollisionShape3D.new()
	var floor_shape: BoxShape3D = BoxShape3D.new()
	floor_shape.size = Vector3(40.0, 0.2, 40.0)
	floor_collision.position.y = -0.1
	floor_collision.shape = floor_shape
	floor_body.add_child(floor_collision)
	root.add_child(floor_body)


func _wait_until(predicate: Callable) -> bool:
	var elapsed_s: float = 0.0
	while elapsed_s < TEST_TIMEOUT_S:
		if bool(predicate.call()):
			return true
		await create_timer(WAIT_STEP_S).timeout
		elapsed_s += WAIT_STEP_S
	return false


func _fail(message: String) -> void:
	push_error(message)
	quit(1)
