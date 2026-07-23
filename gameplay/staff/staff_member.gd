class_name StaffMember
extends Node3D


const YAW_ONLY_ORIENTATION := preload(
	"res://core/world/yaw_only_orientation.gd"
)


signal activity_changed(previous: Activity, current: Activity)
signal duty_changed(on_duty: bool, assignment: Node)
signal task_completed(role: Role, assignment: Node, completed_count: int)

enum Role {
	RIDE_OPERATOR,
	VENDOR,
	CLEANER,
}

enum Activity {
	PATROLLING,
	TRAVELING_TO_DUTY,
	OPERATING_RIDE,
	AT_COUNTER,
	SERVING_GUESTS,
	CLEANING_TOILET,
}

@export var balance: StaffBalanceDefinition
@export var role: Role = Role.RIDE_OPERATOR
@export_range(1, 5, 1) var skill: int = 2
@export_range(0.85, 1.15, 0.01) var speed_modifier: float = 1.0
@export_range(0.85, 1.15, 0.01) var service_quality: float = 1.0
@export var route: PackedVector3Array = PackedVector3Array([Vector3.ZERO])
@export_range(0.1, 5.0, 0.05) var base_speed_mps: float = 3.2
@export var assignment_path: NodePath

@onready var _visual: MeshInstance3D = %Visual
@onready var _status_label: Label3D = %StatusLabel

var energy: float = 100.0
var morale: float = 100.0
var completed_task_count: int = 0
var current_activity: Activity = Activity.PATROLLING

var _route_index: int = 0
var _assignment: Node = null
var _on_duty: bool = false
var _assignment_needs_service: bool = false
var _task_reevaluation_elapsed_s: float = 0.0


func _ready() -> void:
	assert(balance != null, "StaffMember requires a StaffBalanceDefinition")
	assert(not route.is_empty(), "StaffMember requires at least one route point")
	assert(
		balance.skill_speed_factors.size() == 5,
		"Staff skill balance must define five levels"
	)
	position = route[0]
	_assignment = get_node_or_null(assignment_path)
	_register_with_assignment()
	_reevaluate_assignment()
	_apply_role_material()
	_update_status_label()


func _exit_tree() -> void:
	_set_on_duty(false)
	if _assignment != null and is_instance_valid(_assignment):
		if _assignment.has_method("unassign_staff"):
			_assignment.call("unassign_staff", self)
		if _assignment is RideStateMachine:
			var ride := _assignment as RideStateMachine
			var callback: Callable = _on_assigned_ride_state_changed
			if ride.state_changed.is_connected(callback):
				ride.state_changed.disconnect(callback)


func _physics_process(delta: float) -> void:
	YAW_ONLY_ORIENTATION.apply_local_direction(self, Vector3.ZERO)
	_task_reevaluation_elapsed_s += delta
	if _task_reevaluation_elapsed_s >= balance.task_reevaluation_s:
		_task_reevaluation_elapsed_s = 0.0
		_reevaluate_assignment()
	if _assignment == null or not is_instance_valid(_assignment):
		_assignment = null
		_set_on_duty(false)
		_process_patrol(delta)
		return
	match role:
		Role.RIDE_OPERATOR:
			_process_operator_duty(delta)
		Role.VENDOR:
			_process_vendor_duty(delta)
		Role.CLEANER:
			_process_cleaner_duty(delta)


func role_name() -> String:
	match role:
		Role.RIDE_OPERATOR:
			return "Ride operator"
		Role.VENDOR:
			return "Vendor"
		Role.CLEANER:
			return "Cleaner"
		_:
			return "Staff"


func activity_name() -> String:
	return Activity.keys()[current_activity].capitalize()


func assigned_target() -> Node:
	return _assignment


func is_on_duty() -> bool:
	return _on_duty


func service_speed_factor() -> float:
	var skill_factor: float = balance.skill_speed_factors[skill - 1]
	return skill_factor * service_quality


func daily_wage() -> int:
	match role:
		Role.RIDE_OPERATOR:
			return balance.ride_operator_wage
		Role.VENDOR:
			return balance.vendor_wage
		Role.CLEANER:
			return balance.cleaner_wage
		_:
			return 0


func capture_persistent_state(runtime_id: String) -> Dictionary:
	return {
		"runtime_id": runtime_id,
		"role": role,
		"skill": skill,
		"energy": energy,
		"morale": morale,
		"position": [position.x, position.y, position.z],
		"route_index": _route_index,
		"activity": current_activity,
		"completed_task_count": completed_task_count,
		"assignment_path": String(assignment_path),
	}


func restore_persistent_state(value: Dictionary) -> Error:
	var role_value: int = value.get("role", -1)
	var position_value: Variant = value.get("position")
	if (
		role_value < 0
		or role_value >= Role.size()
		or typeof(position_value) != TYPE_ARRAY
		or (position_value as Array).size() != 3
	):
		return ERR_INVALID_DATA
	var components: Array = position_value as Array
	for component: Variant in components:
		if typeof(component) != TYPE_INT and typeof(component) != TYPE_FLOAT:
			return ERR_INVALID_DATA
	var next_route_index: int = int(value.get("route_index", 0))
	if next_route_index < 0 or next_route_index >= route.size():
		return ERR_INVALID_DATA
	var next_activity: int = int(value.get("activity", Activity.PATROLLING))
	if next_activity < 0 or next_activity >= Activity.size():
		return ERR_INVALID_DATA
	role = role_value as Role
	skill = clampi(int(value.get("skill", skill)), 1, 5)
	energy = clampf(float(value.get("energy", energy)), 0.0, 100.0)
	morale = clampf(float(value.get("morale", morale)), 0.0, 100.0)
	position = Vector3(float(components[0]), float(components[1]), float(components[2]))
	_route_index = next_route_index
	current_activity = next_activity as Activity
	completed_task_count = maxi(int(value.get("completed_task_count", 0)), 0)
	_apply_role_material()
	_update_status_label()
	return OK


func _register_with_assignment() -> void:
	if _assignment == null:
		return
	match role:
		Role.RIDE_OPERATOR:
			if _assignment is RideStateMachine:
				var ride := _assignment as RideStateMachine
				ride.npc_operator_assigned = false
				var callback: Callable = _on_assigned_ride_state_changed
				if not ride.state_changed.is_connected(callback):
					ride.state_changed.connect(callback)
		Role.VENDOR, Role.CLEANER:
			if _assignment.has_method("assign_staff"):
				_assignment.call("assign_staff", self)


func _reevaluate_assignment() -> void:
	if _assignment == null or not is_instance_valid(_assignment):
		_assignment_needs_service = false
		return
	match role:
		Role.RIDE_OPERATOR, Role.VENDOR:
			_assignment_needs_service = true
		Role.CLEANER:
			_assignment_needs_service = (
				_assignment.has_method("needs_staff_service")
				and bool(_assignment.call("needs_staff_service"))
			)


func _process_operator_duty(delta: float) -> void:
	var target: Vector3 = route[0]
	if not _move_toward_local_position(target, delta):
		_set_activity(Activity.TRAVELING_TO_DUTY)
		_set_on_duty(false)
		return
	_set_on_duty(true)
	_set_activity(Activity.OPERATING_RIDE)
	_face_assignment()
	_drain_energy(balance.working_energy_drain_per_s, delta)


func _process_vendor_duty(delta: float) -> void:
	var target: Vector3 = _assignment_work_position()
	if not _move_toward_local_position(target, delta):
		_set_activity(Activity.TRAVELING_TO_DUTY)
		_set_on_duty(false)
		return
	_set_on_duty(true)
	var has_queue: bool = (
		_assignment.has_method("queue_count")
		and int(_assignment.call("queue_count")) > 0
	)
	_set_activity(Activity.SERVING_GUESTS if has_queue else Activity.AT_COUNTER)
	_face_assignment()
	_drain_energy(balance.working_energy_drain_per_s, delta)


func _process_cleaner_duty(delta: float) -> void:
	if not _assignment_needs_service:
		_set_on_duty(false)
		_process_patrol(delta)
		return
	var target: Vector3 = _assignment_work_position()
	if not _move_toward_local_position(target, delta):
		_set_activity(Activity.TRAVELING_TO_DUTY)
		_set_on_duty(false)
		return
	_set_on_duty(true)
	_set_activity(Activity.CLEANING_TOILET)
	_face_assignment()
	_drain_energy(balance.working_energy_drain_per_s, delta)
	if (
		_assignment.has_method("perform_staff_service")
		and bool(_assignment.call("perform_staff_service", delta, self))
	):
		completed_task_count += 1
		task_completed.emit(role, _assignment, completed_task_count)
		_reevaluate_assignment()


func _process_patrol(delta: float) -> void:
	_set_activity(Activity.PATROLLING)
	if route.size() <= 1:
		_drain_energy(balance.walking_energy_drain_per_s, delta)
		return
	var next_index: int = (_route_index + 1) % route.size()
	if _move_toward_local_position(route[next_index], delta):
		_route_index = next_index


func _move_toward_local_position(target: Vector3, delta: float) -> bool:
	var offset: Vector3 = target - position
	YAW_ONLY_ORIENTATION.apply_local_direction(self, offset)
	if offset.length_squared() <= 0.09:
		position = target
		return true
	var energy_speed_factor: float = (
		balance.low_energy_speed_factor
		if energy < balance.low_energy_threshold
		else 1.0
	)
	var step: float = base_speed_mps * speed_modifier * energy_speed_factor * delta
	position += offset.normalized() * minf(step, offset.length())
	_drain_energy(balance.walking_energy_drain_per_s, delta)
	return false


func _assignment_work_position() -> Vector3:
	if _assignment != null and _assignment.has_method("get_staff_work_world_position"):
		var value: Variant = _assignment.call("get_staff_work_world_position", role)
		if typeof(value) == TYPE_VECTOR3:
			var parent_3d := get_parent() as Node3D
			if parent_3d != null:
				return parent_3d.to_local(value as Vector3)
			return value as Vector3
	return route[0]


func _face_assignment() -> void:
	if _assignment is Node3D:
		var target_3d := _assignment as Node3D
		var local_target: Vector3 = target_3d.global_position
		var parent_3d := get_parent() as Node3D
		if parent_3d != null:
			local_target = parent_3d.to_local(target_3d.global_position)
		YAW_ONLY_ORIENTATION.apply_local_direction(
			self,
			local_target - position
		)


func _set_on_duty(value: bool) -> void:
	if _on_duty == value:
		return
	_on_duty = value
	if _assignment != null and is_instance_valid(_assignment):
		if role == Role.RIDE_OPERATOR and _assignment is RideStateMachine:
			(_assignment as RideStateMachine).npc_operator_assigned = _on_duty
		elif _assignment.has_method("set_staff_on_duty"):
			_assignment.call("set_staff_on_duty", self, _on_duty)
	duty_changed.emit(_on_duty, _assignment)


func _set_activity(value: Activity) -> void:
	if current_activity == value:
		return
	var previous: Activity = current_activity
	current_activity = value
	activity_changed.emit(previous, current_activity)
	_update_status_label()


func _drain_energy(rate_per_s: float, delta: float) -> void:
	energy = maxf(energy - rate_per_s * delta, 0.0)


func _on_assigned_ride_state_changed(
	_previous: RideStateMachine.State,
	current: RideStateMachine.State
) -> void:
	if current != RideStateMachine.State.UNLOADING or not _on_duty:
		return
	completed_task_count += 1
	task_completed.emit(role, _assignment, completed_task_count)


func _apply_role_material() -> void:
	if _visual == null:
		return
	var material := StandardMaterial3D.new()
	match role:
		Role.RIDE_OPERATOR:
			material.albedo_color = Color(0.12, 0.34, 0.72)
		Role.VENDOR:
			material.albedo_color = Color(0.08, 0.62, 0.52)
		Role.CLEANER:
			material.albedo_color = Color(0.94, 0.62, 0.08)
	_visual.material_override = material


func _update_status_label() -> void:
	if _status_label == null:
		return
	_status_label.text = "%s\n%s" % [role_name(), activity_name()]
