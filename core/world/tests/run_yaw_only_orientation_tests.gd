extends SceneTree


const YAW_ONLY_ORIENTATION := preload(
	"res://core/world/yaw_only_orientation.gd"
)


var _failure_count: int = 0


func _initialize() -> void:
	call_deferred(&"_run")


func _run() -> void:
	_test_yaw_only_helper()
	await _test_guest_visual_orientation()
	await _test_staff_root_orientation()
	if _failure_count == 0:
		print("Yaw-only character orientation tests passed")
	else:
		push_error(
			"Yaw-only character orientation tests failed: %d" % _failure_count
		)
	quit(_failure_count)


func _test_yaw_only_helper() -> void:
	var node := Node3D.new()
	node.rotation = Vector3(0.7, -0.4, -0.9)
	var direction := Vector3(4.0, 12.0, -3.0)
	_expect(
		YAW_ONLY_ORIENTATION.apply_local_direction(node, direction),
		"helper accepts a horizontal facing direction"
	)
	_expect(_is_upright(node), "helper removes pitch and roll")
	_expect(
		_forward_matches(node, direction),
		"helper points authored +Z front along the horizontal direction"
	)
	var previous_yaw: float = node.rotation.y
	node.rotation.x = 0.6
	node.rotation.z = -0.5
	_expect(
		not YAW_ONLY_ORIENTATION.apply_local_direction(
			node,
			Vector3(0.0, 8.0, 0.0)
		),
		"vertical-only movement does not invent a facing direction"
	)
	_expect(_is_upright(node), "idle alignment still removes pitch and roll")
	_expect(
		is_equal_approx(node.rotation.y, previous_yaw),
		"idle alignment preserves the last valid yaw"
	)
	node.free()


func _test_guest_visual_orientation() -> void:
	var crowd := GuestCrowdSimulator.new()
	crowd.definition = load(
		"res://gameplay/guests/guest_crowd_definition.tres"
	) as GuestCrowdDefinition
	crowd.guest_count = 1
	root.add_child(crowd)
	await process_frame
	crowd.set_active_guest_count(1)
	var visual: MeshInstance3D = crowd._visuals[0]
	crowd._positions[0] = Vector3(1.0, 0.0, 2.0)
	crowd._targets[0] = Vector3(5.0, 7.0, -1.0)
	visual.rotation = Vector3(-0.8, 0.2, 0.65)
	crowd._update_visual_transform(0, true)
	_expect(_is_upright(visual), "moving guest visual remains upright")
	_expect(
		_forward_matches(
			visual,
			crowd._targets[0] - crowd._positions[0]
		),
		"moving guest faces its horizontal target"
	)
	var previous_yaw: float = visual.rotation.y
	visual.rotation.x = 0.45
	visual.rotation.z = -0.35
	crowd._update_visual_transform(0, false)
	_expect(_is_upright(visual), "waiting guest visual is straightened")
	_expect(
		is_equal_approx(visual.rotation.y, previous_yaw),
		"waiting guest keeps its last yaw"
	)
	visual.rotation = Vector3(0.9, previous_yaw, -0.7)
	crowd._apply_replica_visual_position(0, Vector3(8.0, 4.0, 6.0))
	_expect(_is_upright(visual), "replicated guest movement remains upright")
	_expect(
		_forward_matches(visual, Vector3(7.0, 4.0, 4.0)),
		"replicated guest faces horizontal movement"
	)
	crowd.queue_free()
	await process_frame


func _test_staff_root_orientation() -> void:
	var parent := Node3D.new()
	root.add_child(parent)
	var staff_scene := load(
		"res://gameplay/staff/staff_member.tscn"
	) as PackedScene
	var staff := staff_scene.instantiate() as StaffMember
	parent.add_child(staff)
	await process_frame
	staff.rotation = Vector3(0.75, -0.2, -0.6)
	staff._move_toward_local_position(Vector3(4.0, 6.0, -3.0), 0.1)
	_expect(_is_upright(staff), "moving staff root remains upright")
	_expect(
		_forward_matches(staff, Vector3(4.0, 6.0, -3.0)),
		"moving staff faces its horizontal route direction"
	)
	var assignment := Node3D.new()
	parent.add_child(assignment)
	assignment.position = Vector3(-5.0, 9.0, 2.0)
	staff._assignment = assignment
	staff.rotation = Vector3(-0.45, staff.rotation.y, 0.8)
	staff._face_assignment()
	_expect(_is_upright(staff), "waiting staff root remains upright")
	_expect(
		_forward_matches(staff, assignment.position - staff.position),
		"waiting staff faces the assignment only around yaw"
	)
	staff.rotation.x = 0.5
	staff.rotation.z = 0.4
	staff._physics_process(0.0)
	_expect(_is_upright(staff), "staff physics tick enforces yaw-only root")
	parent.queue_free()
	await process_frame


func _is_upright(node: Node3D) -> bool:
	return (
		is_zero_approx(node.rotation.x)
		and is_zero_approx(node.rotation.z)
		and node.transform.basis.y.normalized().is_equal_approx(Vector3.UP)
	)


func _forward_matches(node: Node3D, direction: Vector3) -> bool:
	var expected := Vector3(direction.x, 0.0, direction.z).normalized()
	var actual := node.transform.basis.z.normalized()
	return actual.is_equal_approx(expected)


func _expect(condition: bool, message: String) -> void:
	if condition:
		return
	_failure_count += 1
	push_error("FAIL: %s" % message)
