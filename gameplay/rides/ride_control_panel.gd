class_name RideControlPanel
extends Interactable3D


@export var ride_path: NodePath

@onready var ride: RideStateMachine = get_node(ride_path) as RideStateMachine


func can_interact(_interactor: Node) -> bool:
	return ride.current_state not in [RideStateMachine.State.RUNNING, RideStateMachine.State.UNLOADING]


func interaction_prompt(_interactor: Node) -> String:
	return "[E] %s" % ride.context_action_name()


func interact(interactor: Node) -> bool:
	if not can_interact(interactor):
		return false
	var changed: bool
	if ride.current_state == RideStateMachine.State.FAULTED:
		match ride.repair_stage:
			RideStateMachine.RepairStage.UNIDENTIFIED:
				changed = ride.request_fault_scan()
			RideStateMachine.RepairStage.IDENTIFIED:
				changed = ride.request_fault_part_install(ride.required_repair_part)
			RideStateMachine.RepairStage.PART_INSTALLED:
				changed = ride.request_context_action()
			_:
				changed = false
	else:
		changed = ride.request_context_action()
	if changed:
		interaction_completed.emit(interactor)
	return changed
