class_name CarouselPresentationController
extends Node


const COLOR_SAFE := Color(0.20, 0.95, 0.42)
const COLOR_BLOCKED := Color(1.0, 0.28, 0.16)
const COLOR_WORKING := Color(1.0, 0.72, 0.16)
const COLOR_DORMANT := Color(0.16, 0.22, 0.25)
const COLOR_BELT_FAULT := Color(0.55, 0.12, 0.08)
const COLOR_BELT_TENSIONED := Color(0.94, 0.55, 0.10)
const COLOR_BELT_NEW := Color(0.10, 0.72, 0.32)

const ACTION_SCAN: StringName = &"scan_drive"
const ACTION_KNOCK: StringName = &"knock_diagnose_drive"
const ACTION_JOG_FORWARD: StringName = &"jog_carousel_forward"
const ACTION_JOG_REVERSE: StringName = &"jog_carousel_reverse"
const ACTION_ALIGNMENT_PIN: StringName = &"try_alignment_pin"
const ACTION_RATCHET_PUSH: StringName = &"ratchet_tension_push"
const ACTION_RATCHET_PULL: StringName = &"ratchet_tension_pull"
const ACTION_REPLACE: StringName = &"replace_drive_belt"
const ACTION_TEST: StringName = &"empty_test"
const ACTION_DISPATCH: StringName = &"dispatch_carousel"
const ACTION_EMERGENCY: StringName = &"emergency_stop_or_reset"

@export_group("Dependencies")
@export var controller_path: NodePath = NodePath("../MaintenanceController")
@export var visual_root_path: NodePath = NodePath("../MaintenanceVisuals")
@export var service_disconnect_path: NodePath = NodePath(
	"../MaintenanceVisuals/ServiceDisconnect"
)
@export var left_latch_path: NodePath = NodePath("../MaintenanceVisuals/LeftLatch")
@export var right_latch_path: NodePath = NodePath("../MaintenanceVisuals/RightLatch")
@export var service_hatch_path: NodePath = NodePath("../MaintenanceVisuals/ServiceHatch")
@export var hatch_crossbar_path: NodePath = NodePath(
	"../MaintenanceVisuals/HatchCrossbar"
)
@export var drive_belt_path: NodePath = NodePath("../MaintenanceVisuals/DriveBelt")
@export var jog_wheel_path: NodePath = NodePath("../MaintenanceVisuals/JogWheel")
@export var alignment_pin_path: NodePath = NodePath(
	"../MaintenanceVisuals/AlignmentPin"
)
@export var belt_ratchet_path: NodePath = NodePath(
	"../MaintenanceVisuals/BeltRatchet"
)
@export var replacement_belt_feed_path: NodePath = NodePath(
	"../MaintenanceVisuals/ReplacementBeltFeed"
)
@export var diagnostic_housing_path: NodePath = NodePath(
	"../MaintenanceVisuals/DiagnosticHousing"
)
@export var alignment_gauge_needle_path: NodePath = NodePath(
	"../MaintenanceVisuals/AlignmentGauge/Needle"
)
@export var service_fork_path: NodePath = NodePath(
	"../MaintenanceVisuals/ServiceFork"
)
@export var fault_tag_path: NodePath = NodePath(
	"../RotatingAssembly/FaultTagAnchor"
)
@export var entry_gate_path: NodePath = NodePath("../MaintenanceVisuals/EntryGate")
@export var restraint_bank_path: NodePath = NodePath(
	"../MaintenanceVisuals/RestraintBank"
)
@export var status_lights_path: NodePath = NodePath(
	"../MaintenanceVisuals/StatusLights"
)
@export var fault_beacon_path: NodePath = NodePath(
	"../MaintenanceVisuals/FaultBeacon"
)
@export var progress_indicator_path: NodePath = NodePath(
	"../MaintenanceVisuals/ProgressIndicator"
)
@export var caption_label_path: NodePath = NodePath(
	"../MaintenanceVisuals/CaptionLabel"
)
@export var cue_player_path: NodePath = NodePath("../MaintenanceVisuals/CuePlayer")
@export var program_selector_path: NodePath = NodePath(
	"../MaintenanceController/InteractionPoints/ProgramSelector/Control"
)
@export var empty_test_control_path: NodePath = NodePath(
	"../MaintenanceVisuals/EmptyTestLever"
)
@export var dispatch_control_path: NodePath = NodePath(
	"../MaintenanceController/InteractionPoints/DispatchControl/Control"
)
@export var emergency_control_path: NodePath = NodePath(
	"../MaintenanceController/InteractionPoints/EmergencyStop/Button"
)
@export var seat_sockets_path: NodePath = NodePath(
	"../RotatingAssembly/SeatSockets"
)

@export_group("Component Motion")
@export_range(0.05, 1.0, 0.01) var component_motion_duration_s: float = 0.22
@export var disconnect_isolated_rotation_degrees := Vector3(0.0, 0.0, -48.0)
@export var left_latch_open_rotation_degrees := Vector3(0.0, 0.0, 72.0)
@export var right_latch_open_rotation_degrees := Vector3(0.0, 0.0, -72.0)
@export var hatch_open_rotation_degrees := Vector3(-78.0, 0.0, 0.0)
@export var hatch_crossbar_open_rotation_degrees := Vector3(68.0, 0.0, 0.0)
@export var jog_wheel_detent_rotation_degrees: float = 45.0
@export var alignment_pin_locked_offset := Vector3(-0.28, 0.0, 0.0)
@export var ratchet_push_rotation_degrees := Vector3(-34.0, 0.0, 0.0)
@export var ratchet_pull_rotation_degrees := Vector3(34.0, 0.0, 0.0)
@export var gate_open_offset := Vector3(2.4, 0.0, 0.0)
@export var restraint_locked_rotation_degrees := Vector3(-52.0, 0.0, 0.0)
@export var inspection_key_on_rotation_degrees := Vector3(0.0, 0.0, 70.0)
@export var program_standard_rotation_degrees := Vector3(0.0, 0.0, -70.0)
@export_range(0.0, 1.0, 0.01) var slack_belt_vertical_drop_m: float = 0.32

@export_group("Feedback Budget")
@export_range(0.1, 5.0, 0.1) var caption_duration_s: float = 1.8
@export_range(0.1, 3.0, 0.1) var rejection_cooldown_s: float = 0.65
@export_range(0.05, 1.0, 0.01) var rejection_pulse_duration_s: float = 0.24
@export var reduced_flash_mode: bool = false
@export_range(0.1, 4.0, 0.1) var beacon_pulse_hz: float = 0.8
@export_range(8000, 48000, 1000) var cue_mix_rate_hz: int = 22000
@export_range(0.02, 0.5, 0.01) var cue_duration_s: float = 0.12

var _controller: CarouselMaintenanceController
var _lifecycle: InteractionLifecycle
var _ride: RideStateMachine
var _visual_root: Node
var _service_disconnect: Node3D
var _left_latch: Node3D
var _right_latch: Node3D
var _service_hatch: Node3D
var _hatch_crossbar: Node3D
var _drive_belt: MeshInstance3D
var _jog_wheel: Node3D
var _alignment_pin: Node3D
var _belt_ratchet: Node3D
var _replacement_belt_feed: Node3D
var _diagnostic_housing: Node3D
var _alignment_gauge_needle: Node3D
var _service_fork: Node3D
var _fault_tag: GeometryInstance3D
var _entry_gate: Node3D
var _restraint_bank: Node3D
var _restraint_visuals: Array[Node3D] = []
var _status_lights: Node
var _fault_beacon: GeometryInstance3D
var _progress_indicator: Node3D
var _caption_label: Label3D
var _cue_player: AudioStreamPlayer3D
var _program_selector: Node3D
var _empty_test_control: Node3D
var _dispatch_control: Node3D
var _emergency_control: Node3D
var _seat_sockets: Node3D

var _base_positions: Dictionary[int, Vector3] = {}
var _base_rotations_degrees: Dictionary[int, Vector3] = {}
var _base_scales: Dictionary[int, Vector3] = {}
var _motion_tweens: Dictionary[int, Tween] = {}
var _component_nodes: Dictionary[StringName, Node3D] = {}
var _light_nodes: Dictionary[StringName, GeometryInstance3D] = {}
var _light_materials: Dictionary[StringName, StandardMaterial3D] = {}
var _cue_cache: Dictionary[StringName, AudioStreamWAV] = {}
var _rejection_cooldowns: Dictionary[StringName, float] = {}
var _progress_transactions: Dictionary[String, float] = {}
var _caption_remaining_s: float = 0.0
var _fault_active: bool = false
var _beacon_elapsed_s: float = 0.0
var _fault_beacon_material: StandardMaterial3D
var _latest_snapshot: Dictionary = {}


func _ready() -> void:
	_resolve_dependencies()
	if _controller == null:
		push_warning("CarouselPresentationController could not find MaintenanceController")
		return
	_lifecycle = _controller.lifecycle
	_ride = _controller.ride
	_collect_visual_nodes()
	_connect_signals()
	_apply_snapshot(_controller.semantic_snapshot(), false)
	if _ride != null:
		_on_ride_state_changed(_ride.current_state, _ride.current_state)


func _exit_tree() -> void:
	if _controller != null:
		if _controller.semantic_snapshot_changed.is_connected(_on_semantic_snapshot_changed):
			_controller.semantic_snapshot_changed.disconnect(_on_semantic_snapshot_changed)
		if _controller.component_state_changed.is_connected(_on_component_state_changed):
			_controller.component_state_changed.disconnect(_on_component_state_changed)
		if _controller.guest_reaction_requested.is_connected(_on_guest_reaction_requested):
			_controller.guest_reaction_requested.disconnect(_on_guest_reaction_requested)
	if _lifecycle != null:
		if _lifecycle.action_started.is_connected(_on_action_started):
			_lifecycle.action_started.disconnect(_on_action_started)
		if _lifecycle.action_progressed.is_connected(_on_action_progressed):
			_lifecycle.action_progressed.disconnect(_on_action_progressed)
		if _lifecycle.action_committed.is_connected(_on_action_committed):
			_lifecycle.action_committed.disconnect(_on_action_committed)
		if _lifecycle.action_rejected.is_connected(_on_action_rejected):
			_lifecycle.action_rejected.disconnect(_on_action_rejected)
		if _lifecycle.action_aftermath.is_connected(_on_action_aftermath):
			_lifecycle.action_aftermath.disconnect(_on_action_aftermath)
	if _ride != null and _ride.state_changed.is_connected(_on_ride_state_changed):
		_ride.state_changed.disconnect(_on_ride_state_changed)
	for tween: Tween in _motion_tweens.values():
		if tween != null and tween.is_valid():
			tween.kill()


func _process(delta: float) -> void:
	_caption_remaining_s = maxf(_caption_remaining_s - maxf(delta, 0.0), 0.0)
	if _caption_label != null and is_zero_approx(_caption_remaining_s):
		_caption_label.visible = false
	for component_id: StringName in _rejection_cooldowns.keys():
		var remaining_s: float = maxf(
			_rejection_cooldowns[component_id] - maxf(delta, 0.0),
			0.0
		)
		if is_zero_approx(remaining_s):
			_rejection_cooldowns.erase(component_id)
		else:
			_rejection_cooldowns[component_id] = remaining_s
	_update_fault_beacon(delta)


func _resolve_dependencies() -> void:
	_controller = _resolve_node(
		controller_path,
		&"MaintenanceController"
	) as CarouselMaintenanceController
	_visual_root = _resolve_node(visual_root_path, &"MaintenanceVisuals")


func _collect_visual_nodes() -> void:
	_service_disconnect = _resolve_node(
		service_disconnect_path,
		&"ServiceDisconnect"
	) as Node3D
	_left_latch = _resolve_node(left_latch_path, &"LeftLatch") as Node3D
	_right_latch = _resolve_node(right_latch_path, &"RightLatch") as Node3D
	_service_hatch = _resolve_node(service_hatch_path, &"ServiceHatch") as Node3D
	_hatch_crossbar = _resolve_node(
		hatch_crossbar_path,
		&"HatchCrossbar"
	) as Node3D
	_drive_belt = _resolve_mesh(drive_belt_path, &"DriveBelt")
	_jog_wheel = _resolve_node(jog_wheel_path, &"JogWheel") as Node3D
	_alignment_pin = _resolve_node(
		alignment_pin_path,
		&"AlignmentPin"
	) as Node3D
	_belt_ratchet = _resolve_node(
		belt_ratchet_path,
		&"BeltRatchet"
	) as Node3D
	_replacement_belt_feed = _resolve_node(
		replacement_belt_feed_path,
		&"ReplacementBeltFeed"
	) as Node3D
	_diagnostic_housing = _resolve_node(
		diagnostic_housing_path,
		&"DiagnosticHousing"
	) as Node3D
	_alignment_gauge_needle = _resolve_node(
		alignment_gauge_needle_path,
		&"Needle"
	) as Node3D
	_service_fork = _resolve_node(
		service_fork_path,
		&"ServiceFork"
	) as Node3D
	_fault_tag = _resolve_geometry(fault_tag_path, &"FaultTagAnchor")
	_entry_gate = _resolve_node(entry_gate_path, &"EntryGate") as Node3D
	_restraint_bank = _resolve_node(restraint_bank_path, &"RestraintBank") as Node3D
	_status_lights = _resolve_node(status_lights_path, &"StatusLights")
	_fault_beacon = _resolve_geometry(fault_beacon_path, &"FaultBeacon")
	_progress_indicator = _resolve_node(
		progress_indicator_path,
		&"ProgressIndicator"
	) as Node3D
	_caption_label = _resolve_node(caption_label_path, &"CaptionLabel") as Label3D
	_cue_player = _resolve_node(cue_player_path, &"CuePlayer") as AudioStreamPlayer3D
	_program_selector = _resolve_node(
		program_selector_path,
		&"ProgramSelector"
	) as Node3D
	_empty_test_control = _resolve_node(
		empty_test_control_path,
		&"EmptyTestControl"
	) as Node3D
	_dispatch_control = _resolve_node(
		dispatch_control_path,
		&"DispatchControl"
	) as Node3D
	_emergency_control = _resolve_node(
		emergency_control_path,
		&"EmergencyStop"
	) as Node3D
	_seat_sockets = get_node_or_null(seat_sockets_path) as Node3D
	_register_component(&"service_disconnect", _service_disconnect)
	_register_component(&"left_latch", _left_latch)
	_register_component(&"right_latch", _right_latch)
	_register_component(&"service_hatch", _service_hatch)
	_register_component(&"jog_wheel", _jog_wheel)
	_register_component(&"alignment_pin", _alignment_pin)
	_register_component(&"belt_ratchet", _belt_ratchet)
	_register_component(&"drive_belt", _replacement_belt_feed)
	_register_component(&"drive_diagnostics", _diagnostic_housing)
	_register_component(&"entry_gate", _entry_gate)
	_register_component(&"restraints", _restraint_bank)
	_register_component(&"ride_program", _program_selector)
	_register_component(&"test_control", _empty_test_control)
	_register_component(&"dispatch_control", _dispatch_control)
	_register_component(&"emergency_stop", _emergency_control)
	_collect_restraint_visuals()
	_collect_status_lights()
	for mechanical_visual: Node3D in [
		_hatch_crossbar,
		_belt_ratchet,
		_replacement_belt_feed,
		_diagnostic_housing,
		_alignment_gauge_needle,
		_service_fork,
	]:
		_remember_transform(mechanical_visual)
	if _fault_tag != null:
		_remember_transform(_fault_tag)
	if _fault_beacon != null:
		_remember_transform(_fault_beacon)
		_fault_beacon_material = _material_for_color(COLOR_BLOCKED, true)
		_fault_beacon.material_override = _fault_beacon_material
	_remember_transform(_progress_indicator)
	if _progress_indicator != null:
		_progress_indicator.visible = false
	if _caption_label != null:
		_caption_label.visible = false


func _connect_signals() -> void:
	_controller.semantic_snapshot_changed.connect(_on_semantic_snapshot_changed)
	_controller.component_state_changed.connect(_on_component_state_changed)
	_controller.guest_reaction_requested.connect(_on_guest_reaction_requested)
	_lifecycle.action_started.connect(_on_action_started)
	_lifecycle.action_progressed.connect(_on_action_progressed)
	_lifecycle.action_committed.connect(_on_action_committed)
	_lifecycle.action_rejected.connect(_on_action_rejected)
	_lifecycle.action_aftermath.connect(_on_action_aftermath)
	if _ride != null:
		_ride.state_changed.connect(_on_ride_state_changed)


func _resolve_node(path: NodePath, fallback_name: StringName) -> Node:
	if not path.is_empty():
		var direct: Node = get_node_or_null(path)
		if direct != null:
			return direct
	var scope: Node = _visual_root if _visual_root != null else get_parent()
	if scope == null:
		return null
	if scope.name == fallback_name:
		return scope
	return scope.find_child(String(fallback_name), true, false)


func _resolve_mesh(path: NodePath, fallback_name: StringName) -> MeshInstance3D:
	var node: Node = _resolve_node(path, fallback_name)
	return _first_mesh(node)


func _resolve_geometry(path: NodePath, fallback_name: StringName) -> GeometryInstance3D:
	var node: Node = _resolve_node(path, fallback_name)
	if node is GeometryInstance3D:
		return node as GeometryInstance3D
	if node != null:
		for child: Node in node.get_children():
			var found: GeometryInstance3D = _first_geometry(child)
			if found != null:
				return found
	return null


func _register_component(component_id: StringName, node: Node3D) -> void:
	if node == null:
		return
	_component_nodes[component_id] = node
	_remember_transform(node)


func _remember_transform(node: Node3D) -> void:
	if node == null:
		return
	var instance_id: int = node.get_instance_id()
	if _base_positions.has(instance_id):
		return
	_base_positions[instance_id] = node.position
	_base_rotations_degrees[instance_id] = node.rotation_degrees
	_base_scales[instance_id] = node.scale


func _collect_restraint_visuals() -> void:
	_restraint_visuals.clear()
	if _restraint_bank != null:
		for child: Node in _restraint_bank.get_children():
			if child is Node3D:
				var visual := child as Node3D
				_restraint_visuals.append(visual)
				_remember_transform(visual)
		if _restraint_visuals.is_empty():
			_restraint_visuals.append(_restraint_bank)
	if _seat_sockets == null:
		return
	for seat: Node in _seat_sockets.get_children():
		var restraint: Node = seat.get_node_or_null("Restraint")
		if restraint is Node3D:
			var restraint_visual := restraint as Node3D
			_restraint_visuals.append(restraint_visual)
			_remember_transform(restraint_visual)


func _collect_status_lights() -> void:
	if _status_lights == null:
		return
	var names: Dictionary[StringName, StringName] = {
		&"power": &"PowerLight",
		&"hatch": &"HatchLight",
		&"drive": &"DriveLight",
		&"test": &"TestLight",
		&"gate": &"GateLight",
		&"restraints": &"RestraintLight",
	}
	for light_id: StringName in names:
		var node: Node = _status_lights.find_child(String(names[light_id]), true, false)
		if node is GeometryInstance3D:
			var geometry := node as GeometryInstance3D
			_light_nodes[light_id] = geometry
			_remember_transform(geometry)


func _on_semantic_snapshot_changed(snapshot: Dictionary) -> void:
	_apply_snapshot(snapshot, true)


func _on_component_state_changed(
	component_id: StringName,
	_state_id: StringName,
	_revision: int
) -> void:
	var component: Node3D = _component_nodes.get(component_id)
	if component != null:
		_soft_component_pulse(component)


func _apply_snapshot(snapshot: Dictionary, animate: bool) -> void:
	var previous_alignment_misses: int = int(
		_latest_snapshot.get(
			"alignment_misses",
			_latest_snapshot.get("alignment_pin_miss_count", 0)
		)
	)
	var previous_ratchet_slips: int = int(
		_latest_snapshot.get(
			"ratchet_slips",
			_latest_snapshot.get("ratchet_slip_count", 0)
		)
	)
	_latest_snapshot = snapshot.duplicate(true)
	var duration_s: float = component_motion_duration_s if animate else 0.0
	_animate_rotation_offset(
		_program_selector,
		program_standard_rotation_degrees
			if int(snapshot.get("selected_program", 0))
			== CarouselMaintenanceController.RideProgram.STANDARD
			else Vector3.ZERO,
		duration_s
	)
	_animate_rotation_offset(
		_service_disconnect,
		disconnect_isolated_rotation_degrees
			if bool(snapshot.get("service_power_isolated", false))
			else Vector3.ZERO,
		duration_s
	)
	_animate_rotation_offset(
		_left_latch,
		left_latch_open_rotation_degrees
			if bool(snapshot.get("left_latch_open", false))
			else Vector3.ZERO,
		duration_s
	)
	_animate_rotation_offset(
		_right_latch,
		right_latch_open_rotation_degrees
			if bool(snapshot.get("right_latch_open", false))
			else Vector3.ZERO,
		duration_s
	)
	_animate_rotation_offset(
		_service_hatch,
		hatch_open_rotation_degrees
			if bool(snapshot.get("hatch_open", false))
			else Vector3.ZERO,
		duration_s
	)
	_animate_rotation_offset(
		_hatch_crossbar,
		hatch_crossbar_open_rotation_degrees
			if bool(snapshot.get("hatch_open", false))
			else Vector3.ZERO,
		duration_s
	)
	_animate_position_offset(
		_entry_gate,
		gate_open_offset if bool(snapshot.get("entry_gate_open", false)) else Vector3.ZERO,
		duration_s
	)
	var restraints_locked: bool = bool(snapshot.get("restraints_locked", false))
	for restraint: Node3D in _restraint_visuals:
		_animate_rotation_offset(
			restraint,
			restraint_locked_rotation_degrees if restraints_locked else Vector3.ZERO,
			duration_s
		)
	_apply_belt_state(snapshot, duration_s)
	_apply_alignment_state(snapshot, duration_s)
	_apply_interlock_lights(snapshot)
	var current_alignment_misses: int = int(snapshot.get(
		"alignment_misses",
		snapshot.get("alignment_pin_miss_count", 0)
	))
	var current_ratchet_slips: int = int(snapshot.get(
		"ratchet_slips",
		snapshot.get("ratchet_slip_count", 0)
	))
	if animate and current_alignment_misses > previous_alignment_misses:
		_bounce_alignment_pin()
	if animate and current_ratchet_slips > previous_ratchet_slips:
		_slip_ratchet()


func _apply_alignment_state(snapshot: Dictionary, duration_s: float) -> void:
	var detent_count: int = maxi(int(snapshot.get("alignment_detent_count", 8)), 1)
	var detent: int = posmod(int(snapshot.get("manual_alignment_detent", 0)), detent_count)
	var target: int = posmod(
		int(snapshot.get("alignment_target_detent", 0)),
		detent_count
	)
	_animate_rotation_offset(
		_jog_wheel,
		Vector3(jog_wheel_detent_rotation_degrees * float(detent), 0.0, 0.0),
		duration_s
	)
	_animate_position_offset(
		_alignment_pin,
		alignment_pin_locked_offset
			if bool(snapshot.get("alignment_locked", false))
			else Vector3.ZERO,
		duration_s
	)
	var half_count: float = maxf(float(detent_count) * 0.5, 1.0)
	var signed_delta: float = float(detent - target)
	if signed_delta > half_count:
		signed_delta -= float(detent_count)
	elif signed_delta < -half_count:
		signed_delta += float(detent_count)
	_animate_rotation_offset(
		_alignment_gauge_needle,
		Vector3(clampf(signed_delta / half_count, -1.0, 1.0) * 118.0, 0.0, 0.0),
		duration_s
	)
	var ratchet_direction: int = clampi(
		int(snapshot.get("last_ratchet_direction", 0)),
		-1,
		1
	)
	var ratchet_offset := Vector3.ZERO
	if ratchet_direction > 0:
		ratchet_offset = ratchet_push_rotation_degrees
	elif ratchet_direction < 0:
		ratchet_offset = ratchet_pull_rotation_degrees
	_animate_rotation_offset(_belt_ratchet, ratchet_offset, duration_s)
	if _fault_tag != null:
		_fault_tag.material_override = _material_for_color(
			COLOR_SAFE if bool(snapshot.get("alignment_locked", false)) else COLOR_WORKING,
			bool(snapshot.get("alignment_locked", false))
		)


func _apply_belt_state(snapshot: Dictionary, duration_s: float) -> void:
	if _drive_belt == null:
		return
	var condition: float = clampf(float(snapshot.get("belt_condition", 0.0)), 0.0, 1.0)
	var choice: int = int(snapshot.get("repair_choice", 0))
	var base_position: Vector3 = _base_position(_drive_belt)
	var base_scale: Vector3 = _base_scale(_drive_belt)
	var target_position: Vector3 = base_position + Vector3.DOWN * (
		(1.0 - condition) * slack_belt_vertical_drop_m
	)
	var tautness_scale := Vector3(
		lerpf(1.12, 1.0, condition),
		lerpf(0.62, 1.0, condition),
		1.0
	)
	_animate_node(
		_drive_belt,
		target_position,
		_base_rotation(_drive_belt),
		base_scale * tautness_scale,
		duration_s
	)
	var belt_color: Color = COLOR_BELT_FAULT
	if choice == CarouselMaintenanceController.RepairChoice.TENSION:
		belt_color = COLOR_BELT_TENSIONED
	elif choice == CarouselMaintenanceController.RepairChoice.REPLACE:
		belt_color = COLOR_BELT_NEW
	_drive_belt.material_override = _material_for_color(belt_color, false)


func _apply_interlock_lights(snapshot: Dictionary) -> void:
	var isolated: bool = bool(snapshot.get("service_power_isolated", false))
	var hatch_closed: bool = not bool(snapshot.get("hatch_open", false))
	var latches_closed: bool = (
		not bool(snapshot.get("left_latch_open", false))
		and not bool(snapshot.get("right_latch_open", false))
	)
	var drive_repaired: bool = int(snapshot.get("repair_choice", 0)) != (
		CarouselMaintenanceController.RepairChoice.NONE
	)
	var test_complete: bool = not bool(snapshot.get("test_required", true))
	var gate_closed: bool = not bool(snapshot.get("entry_gate_open", false))
	var restraints_locked: bool = bool(snapshot.get("restraints_locked", false))
	_set_light(&"power", not isolated)
	_set_light(&"hatch", hatch_closed and latches_closed)
	_set_light(&"drive", drive_repaired)
	_set_light(&"test", test_complete)
	_set_light(&"gate", gate_closed)
	_set_light(&"restraints", restraints_locked)


func _set_light(light_id: StringName, safe: bool) -> void:
	var light: GeometryInstance3D = _light_nodes.get(light_id)
	if light == null:
		return
	var base_scale: Vector3 = _base_scale(light)
	# The tall "ready" silhouette and broad "blocked" silhouette keep the
	# state legible without relying on red/green perception alone.
	light.scale = base_scale * (
		Vector3(0.68, 1.32, 0.68) if safe else Vector3(1.18, 0.62, 1.18)
	)
	var state_key: StringName = StringName("%s_%s" % [
		light_id,
		"safe" if safe else "blocked",
	])
	var material: StandardMaterial3D = _light_materials.get(state_key)
	if material == null:
		material = _material_for_color(COLOR_SAFE if safe else COLOR_BLOCKED, true)
		_light_materials[state_key] = material
	light.material_override = material


func _on_action_started(event: InteractionLifecycleEvent) -> void:
	_progress_transactions[event.key()] = 0.0
	_set_progress(event.component_id, 0.04, true)
	_soft_component_pulse(_component_nodes.get(event.component_id))
	_show_caption(_started_caption(event.action_id), caption_duration_s)
	_play_cue(&"contact", event.deterministic_seed)


func _on_action_progressed(event: InteractionLifecycleEvent) -> void:
	var previous_progress: float = _progress_transactions.get(event.key(), 0.0)
	_progress_transactions[event.key()] = event.normalized_progress
	_set_progress(event.component_id, event.normalized_progress, true)
	if previous_progress < 0.5 and event.normalized_progress >= 0.5:
		_play_cue(&"progress", event.deterministic_seed)


func _on_action_committed(event: InteractionLifecycleEvent) -> void:
	_progress_transactions.erase(event.key())
	_set_progress(event.component_id, 1.0, false)
	_show_caption(_commit_caption(event.action_id), caption_duration_s)
	var cue_id: StringName = &"commit"
	if event.action_id in [ACTION_JOG_FORWARD, ACTION_JOG_REVERSE]:
		cue_id = &"detent"
	elif event.action_id == ACTION_ALIGNMENT_PIN:
		cue_id = &"pin"
	elif event.action_id in [ACTION_RATCHET_PUSH, ACTION_RATCHET_PULL]:
		cue_id = &"ratchet"
	elif event.action_id == ACTION_KNOCK:
		cue_id = &"knock"
	_play_cue(cue_id, event.deterministic_seed)


func _on_action_rejected(event: InteractionLifecycleEvent) -> void:
	_progress_transactions.erase(event.key())
	_set_progress(event.component_id, 0.0, false)
	if _rejection_cooldowns.has(event.component_id):
		return
	_rejection_cooldowns[event.component_id] = rejection_cooldown_s
	_rejection_pulse(event.component_id)
	_show_caption(_rejection_caption(event.rejection_reason), caption_duration_s)
	_play_cue(&"reject", event.deterministic_seed)


func _on_action_aftermath(event: InteractionLifecycleEvent) -> void:
	if event.action_id in [ACTION_RATCHET_PUSH, ACTION_RATCHET_PULL, ACTION_REPLACE]:
		_soft_component_pulse(_drive_belt)
	elif event.action_id in [ACTION_JOG_FORWARD, ACTION_JOG_REVERSE]:
		_soft_component_pulse(_jog_wheel)
	elif event.action_id == ACTION_ALIGNMENT_PIN:
		_soft_component_pulse(_service_fork)
	elif event.action_id in [ACTION_SCAN, ACTION_KNOCK]:
		_soft_component_pulse(_diagnostic_housing)
	elif event.action_id == ACTION_DISPATCH:
		_play_cue(&"motor_start", event.deterministic_seed)


func _on_ride_state_changed(
	previous: RideStateMachine.State,
	current: RideStateMachine.State
) -> void:
	_fault_active = (
		(_ride != null and _ride.has_fault)
		or current in [
			RideStateMachine.State.FAULTED,
			RideStateMachine.State.EMERGENCY_STOP,
		]
	)
	if _fault_beacon != null:
		_fault_beacon.visible = _fault_active
	if current == RideStateMachine.State.EMERGENCY_STOP:
		_show_caption("EMERGENCY STOP — ride secured", caption_duration_s * 1.4)
		_play_cue(&"fault", current)
	elif previous == RideStateMachine.State.TESTING and current == RideStateMachine.State.READY:
		_show_caption("TEST COMPLETE — interlocks ready", caption_duration_s * 1.4)
		_play_cue(&"test_success", current)


func _on_guest_reaction_requested(
	reaction_id: StringName,
	_world_position: Vector3,
	deterministic_seed: int
) -> void:
	if reaction_id == &"carousel_temporary_belt_fault":
		_show_caption("BELT RATTLE — service required", caption_duration_s * 1.4)
		_play_cue(&"fault", deterministic_seed)
	elif reaction_id == &"carousel_temporary_belt_warning":
		_show_caption(
			"BELT SQUEAK — temporary repair is wearing out",
			caption_duration_s * 1.4
		)
		_play_cue(&"ratchet_slip", deterministic_seed)
	elif reaction_id == &"carousel_repair_ready_for_test":
		_show_caption("CLUNK — service bay secured", caption_duration_s)
		_play_cue(&"commit", deterministic_seed)
	elif reaction_id in [&"carousel_alignment_missed", &"carousel_alignment_pin_miss"]:
		_show_caption("PING — pin bounced; reverse one detent", caption_duration_s)
		_play_cue(&"pin_miss", deterministic_seed)
		_bounce_alignment_pin()
	elif reaction_id == &"carousel_alignment_locked":
		_show_caption("THUNK — tag caught in service fork", caption_duration_s)
		_play_cue(&"pin", deterministic_seed)
		_soft_component_pulse(_service_fork)
	elif reaction_id in [&"carousel_ratchet_slipped", &"carousel_ratchet_slip"]:
		_show_caption("CLANG — switch ratchet side", caption_duration_s)
		_play_cue(&"ratchet_slip", deterministic_seed)
		_slip_ratchet()
	elif reaction_id == &"carousel_ratchet_advanced":
		_play_cue(&"ratchet", deterministic_seed)
	elif reaction_id == &"carousel_belt_tensioned":
		_show_caption("BELT SINGS — temporary repair holds", caption_duration_s)
		_play_cue(&"test_success", deterministic_seed)
	elif reaction_id == &"carousel_belt_replaced":
		_show_caption("NEW BELT SEATED — full reliability", caption_duration_s)
		_play_cue(&"test_success", deterministic_seed)


func _set_progress(
	component_id: StringName,
	normalized_progress: float,
	visible_after_update: bool
) -> void:
	if _progress_indicator == null:
		return
	var progress: float = clampf(normalized_progress, 0.0, 1.0)
	var base_scale: Vector3 = _base_scale(_progress_indicator)
	_progress_indicator.visible = visible_after_update
	_progress_indicator.scale = Vector3(
		maxf(base_scale.x * progress, base_scale.x * 0.04),
		base_scale.y,
		base_scale.z
	)
	var component: Node3D = _component_nodes.get(component_id)
	if component != null and _progress_indicator.get_parent() is Node3D:
		var indicator_parent := _progress_indicator.get_parent() as Node3D
		_progress_indicator.global_position = (
			component.global_position + Vector3.UP * 0.55
		)
		_progress_indicator.position = indicator_parent.to_local(
			_progress_indicator.global_position
		)


func _rejection_pulse(component_id: StringName) -> void:
	var component: Node3D = _component_nodes.get(component_id)
	if component == null:
		return
	var initial_scale: Vector3 = component.scale
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_SINE)
	tween.tween_property(
		component,
		"scale",
		initial_scale * 1.10,
		rejection_pulse_duration_s * 0.5
	)
	tween.tween_property(
		component,
		"scale",
		initial_scale,
		rejection_pulse_duration_s * 0.5
	)
	var mesh: MeshInstance3D = _first_mesh(component)
	if mesh != null:
		var previous_material: Material = mesh.material_override
		mesh.material_override = _material_for_color(COLOR_BLOCKED, true)
		tween.tween_callback(_restore_material.bind(mesh, previous_material))


func _restore_material(mesh: MeshInstance3D, material: Material) -> void:
	if is_instance_valid(mesh):
		mesh.material_override = material


func _soft_component_pulse(component: Node3D) -> void:
	if component == null:
		return
	var initial_scale: Vector3 = component.scale
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_SINE)
	tween.tween_property(component, "scale", initial_scale * 1.035, 0.07)
	tween.tween_property(component, "scale", initial_scale, 0.11)


func _bounce_alignment_pin() -> void:
	if _alignment_pin == null:
		return
	var resting_position: Vector3 = _base_position(_alignment_pin)
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_BACK)
	tween.tween_property(
		_alignment_pin,
		"position",
		resting_position + Vector3(0.22, 0.1, 0.0),
		0.08
	)
	tween.tween_property(_alignment_pin, "position", resting_position, 0.14)


func _slip_ratchet() -> void:
	if _belt_ratchet == null:
		return
	var resting_rotation: Vector3 = _belt_ratchet.rotation_degrees
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_BOUNCE)
	tween.tween_property(
		_belt_ratchet,
		"rotation_degrees",
		resting_rotation + Vector3(0.0, 0.0, 18.0),
		0.07
	)
	tween.tween_property(
		_belt_ratchet,
		"rotation_degrees",
		resting_rotation,
		0.12
	)


func _animate_rotation_offset(
	node: Node3D,
	offset_degrees: Vector3,
	duration_s: float
) -> void:
	if node == null:
		return
	_animate_node(
		node,
		_base_position(node),
		_base_rotation(node) + offset_degrees,
		_base_scale(node),
		duration_s
	)


func _animate_position_offset(
	node: Node3D,
	offset: Vector3,
	duration_s: float
) -> void:
	if node == null:
		return
	_animate_node(
		node,
		_base_position(node) + offset,
		_base_rotation(node),
		_base_scale(node),
		duration_s
	)


func _animate_node(
	node: Node3D,
	target_position: Vector3,
	target_rotation_degrees: Vector3,
	target_scale: Vector3,
	duration_s: float
) -> void:
	if node == null:
		return
	var instance_id: int = node.get_instance_id()
	var previous_tween: Tween = _motion_tweens.get(instance_id)
	if previous_tween != null and previous_tween.is_valid():
		previous_tween.kill()
	if is_zero_approx(duration_s):
		node.position = target_position
		node.rotation_degrees = target_rotation_degrees
		node.scale = target_scale
		_motion_tweens.erase(instance_id)
		return
	var tween := create_tween()
	tween.set_parallel(true)
	tween.set_trans(Tween.TRANS_SINE)
	tween.set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(node, "position", target_position, duration_s)
	tween.tween_property(node, "rotation_degrees", target_rotation_degrees, duration_s)
	tween.tween_property(node, "scale", target_scale, duration_s)
	_motion_tweens[instance_id] = tween


func _base_position(node: Node3D) -> Vector3:
	if node == null:
		return Vector3.ZERO
	_remember_transform(node)
	return _base_positions.get(node.get_instance_id(), node.position)


func _base_rotation(node: Node3D) -> Vector3:
	if node == null:
		return Vector3.ZERO
	_remember_transform(node)
	return _base_rotations_degrees.get(node.get_instance_id(), node.rotation_degrees)


func _base_scale(node: Node3D) -> Vector3:
	if node == null:
		return Vector3.ONE
	_remember_transform(node)
	return _base_scales.get(node.get_instance_id(), node.scale)


func _first_mesh(node: Node) -> MeshInstance3D:
	if node is MeshInstance3D:
		return node as MeshInstance3D
	if node == null:
		return null
	for child: Node in node.get_children():
		var found: MeshInstance3D = _first_mesh(child)
		if found != null:
			return found
	return null


func _first_geometry(node: Node) -> GeometryInstance3D:
	if node is GeometryInstance3D:
		return node as GeometryInstance3D
	if node == null:
		return null
	for child: Node in node.get_children():
		var found: GeometryInstance3D = _first_geometry(child)
		if found != null:
			return found
	return null


func _material_for_color(
	color: Color,
	emissive: bool
) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	if emissive:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = 1.25
	return material


func _update_fault_beacon(delta: float) -> void:
	if _fault_beacon == null or not _fault_active:
		return
	_beacon_elapsed_s += maxf(delta, 0.0)
	var intensity: float = 0.72
	if not reduced_flash_mode:
		intensity += 0.20 * (
			0.5 + 0.5 * sin(_beacon_elapsed_s * TAU * beacon_pulse_hz)
		)
	var color := COLOR_BLOCKED.lerp(Color.WHITE, intensity * 0.18)
	if _fault_beacon_material == null:
		_fault_beacon_material = _material_for_color(color, true)
		_fault_beacon.material_override = _fault_beacon_material
	_fault_beacon_material.albedo_color = color
	_fault_beacon_material.emission = color
	_fault_beacon_material.emission_energy_multiplier = intensity
	_fault_beacon.scale = _base_scale(_fault_beacon) * (
		Vector3.ONE if reduced_flash_mode else Vector3.ONE * lerpf(0.94, 1.04, intensity)
	)


func _show_caption(text: String, duration_s: float) -> void:
	if _caption_label == null or text.is_empty():
		return
	_caption_label.text = text
	_caption_label.visible = true
	_caption_remaining_s = maxf(duration_s, 0.1)


func _play_cue(cue_id: StringName, deterministic_seed: int) -> void:
	if _cue_player == null:
		return
	var stream: AudioStreamWAV = _cue_cache.get(cue_id)
	if stream == null:
		stream = _generate_cue(cue_id)
		_cue_cache[cue_id] = stream
	_cue_player.stream = stream
	var variation: float = float(posmod(deterministic_seed, 7) - 3) * 0.012
	_cue_player.pitch_scale = 1.0 + variation
	_cue_player.play()


func _generate_cue(cue_id: StringName) -> AudioStreamWAV:
	var frequency_hz: float = 390.0
	var harmonic_ratio: float = 1.5
	var duration_multiplier: float = 1.0
	match cue_id:
		&"contact":
			frequency_hz = 180.0
			harmonic_ratio = 2.25
		&"progress":
			frequency_hz = 520.0
			harmonic_ratio = 1.25
			duration_multiplier = 0.7
		&"commit":
			frequency_hz = 660.0
			harmonic_ratio = 1.5
			duration_multiplier = 1.2
		&"reject":
			frequency_hz = 145.0
			harmonic_ratio = 1.08
		&"fault":
			frequency_hz = 96.0
			harmonic_ratio = 1.7
			duration_multiplier = 1.8
		&"test_success":
			frequency_hz = 740.0
			harmonic_ratio = 1.26
			duration_multiplier = 1.5
		&"motor_start":
			frequency_hz = 120.0
			harmonic_ratio = 2.0
			duration_multiplier = 1.5
		&"detent":
			frequency_hz = 210.0
			harmonic_ratio = 2.7
			duration_multiplier = 0.72
		&"pin":
			frequency_hz = 132.0
			harmonic_ratio = 3.1
			duration_multiplier = 0.82
		&"pin_miss":
			frequency_hz = 360.0
			harmonic_ratio = 1.85
			duration_multiplier = 0.9
		&"ratchet":
			frequency_hz = 270.0
			harmonic_ratio = 2.45
			duration_multiplier = 0.62
		&"ratchet_slip":
			frequency_hz = 118.0
			harmonic_ratio = 4.2
			duration_multiplier = 1.1
		&"knock":
			frequency_hz = 155.0
			harmonic_ratio = 2.9
			duration_multiplier = 0.8
	var sample_count: int = maxi(
		int(float(cue_mix_rate_hz) * cue_duration_s * duration_multiplier),
		8
	)
	var bytes := PackedByteArray()
	bytes.resize(sample_count * 2)
	for sample_index: int in sample_count:
		var t: float = float(sample_index) / float(cue_mix_rate_hz)
		var normalized_time: float = float(sample_index) / float(sample_count - 1)
		var envelope: float = sin(PI * normalized_time)
		envelope *= 1.0 - normalized_time * 0.35
		var sample: float = (
			sin(TAU * frequency_hz * t) * 0.72
			+ sin(TAU * frequency_hz * harmonic_ratio * t) * 0.28
		) * envelope
		bytes.encode_s16(sample_index * 2, int(clampf(sample, -1.0, 1.0) * 19000.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = cue_mix_rate_hz
	stream.stereo = false
	stream.data = bytes
	return stream


func _started_caption(action_id: StringName) -> String:
	match action_id:
		ACTION_SCAN:
			return "SCANNER HUM — reading drive belt"
		ACTION_KNOCK:
			return "KNOCK TEST — listening for the loose drive"
		ACTION_JOG_FORWARD:
			return "JOG FORWARD — watch the striped tag"
		ACTION_JOG_REVERSE:
			return "JOG REVERSE — bringing the tag back"
		ACTION_ALIGNMENT_PIN:
			return "PIN READY — catch the service fork"
		ACTION_RATCHET_PUSH:
			return "RATCHET PUSH — next stroke must pull"
		ACTION_RATCHET_PULL:
			return "RATCHET PULL — next stroke must push"
		ACTION_REPLACE:
			return "NEW BELT — feeding through the pulleys"
		ACTION_TEST:
			return "EMPTY TEST — stand clear"
		ACTION_DISPATCH:
			return "DISPATCH CHECK"
		ACTION_EMERGENCY:
			return "EMERGENCY CONTROL"
	return "MECHANISM MOVING"


func _commit_caption(action_id: StringName) -> String:
	match action_id:
		ACTION_SCAN:
			return "SCAN COMPLETE — belt fault identified"
		ACTION_KNOCK:
			return "CLONK — the loose belt answered"
		ACTION_JOG_FORWARD:
			return "CLICK — carousel advanced one detent"
		ACTION_JOG_REVERSE:
			return "CLICK — carousel reversed one detent"
		ACTION_ALIGNMENT_PIN:
			return "PIN DROPPED — check the fork"
		ACTION_RATCHET_PUSH:
			return "CHUNK — push stroke banked"
		ACTION_RATCHET_PULL:
			return "CHUNK — pull stroke banked"
		ACTION_REPLACE:
			return "NEW BELT INSTALLED — full reliability"
		ACTION_TEST:
			return "TEST STARTED — listen and observe"
		ACTION_DISPATCH:
			return "CLUNK — dispatch interlocks engaged"
		ACTION_EMERGENCY:
			return "EMERGENCY STATE CHANGED"
	return "CLUNK — component secured"


func _rejection_caption(reason: InteractionIntentOutcome.RejectReason) -> String:
	match reason:
		InteractionIntentOutcome.RejectReason.MISSING_ITEM:
			return "BLOCKED — Drive Belt required"
		InteractionIntentOutcome.RejectReason.MISSING_TOOL:
			return "BLOCKED — required tool missing"
		InteractionIntentOutcome.RejectReason.POINT_BUSY:
			return "BLOCKED — teammate using this station"
		InteractionIntentOutcome.RejectReason.OUT_OF_RANGE:
			return "BLOCKED — move closer"
		InteractionIntentOutcome.RejectReason.STALE_REVISION:
			return "BLOCKED — component changed"
		InteractionIntentOutcome.RejectReason.SAFETY_INTERLOCK:
			return "INTERLOCK BLOCKED — inspect safety lamps"
		InteractionIntentOutcome.RejectReason.MISSING_PREREQUISITE:
			return "BLOCKED — inspect the component state"
	return "ACTION REJECTED"
