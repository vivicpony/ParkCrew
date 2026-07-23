class_name CarouselInteractionPoint
extends InteractionPoint3D


@export var action_id: StringName = &""
@export var alternate_action_id: StringName = &""
@export var tool_primary_action_id: StringName = &""
@export var tool_secondary_action_id: StringName = &""
@export var interact_action_candidates: Array[StringName] = []
@export var alternate_action_candidates: Array[StringName] = []
@export var tool_primary_action_candidates: Array[StringName] = []
@export var tool_secondary_action_candidates: Array[StringName] = []
@export var controller_path: NodePath

@onready var _controller: CarouselMaintenanceController = (
	get_node(controller_path) as CarouselMaintenanceController
)

var _active_actor_peer_id: int = 0
var _active_transaction_id: int = 0


func _ready() -> void:
	for semantic_action_id: StringName in all_action_ids():
		if not supported_action_ids.has(semantic_action_id):
			supported_action_ids.append(semantic_action_id)
	assert(_controller != null, "CarouselInteractionPoint requires its feature controller")
	assert(configuration_errors().is_empty(), "; ".join(configuration_errors()))


func can_interact(interactor: Node) -> bool:
	return (
		is_enabled
		and interactor is PlayerController
		and _controller != null
		and not (interactor as PlayerController).is_ride_passenger()
	)


func interaction_prompt(interactor: Node) -> String:
	if not can_interact(interactor):
		return "Unavailable"
	var clauses := PackedStringArray()
	for input_action: StringName in activation_actions(interactor):
		var semantic_action_id: StringName = action_id_for_input(input_action)
		clauses.append("[%s] %s" % [
			InputBootstrap.action_label(input_action),
			_controller.prompt_for(
				point_id,
				semantic_action_id,
				interactor as PlayerController
			),
		])
	return "  ·  ".join(clauses)


func activation_actions(_interactor: Node) -> Array[StringName]:
	var result: Array[StringName] = []
	for input_action: StringName in InputBootstrap.interaction_actions():
		if not action_id_for_input(input_action).is_empty():
			result.append(input_action)
	return result


func action_id_for_input(input_action: StringName) -> StringName:
	var candidates: Array[StringName] = _candidate_action_ids(input_action)
	if candidates.is_empty():
		return &""
	if candidates.size() == 1:
		return candidates[0]
	if _controller != null:
		return _controller.contextual_component_action(point_id, candidates)
	return candidates[0]


func _configured_primary_action_id(input_action: StringName) -> StringName:
	match input_action:
		InputBootstrap.ACTION_INTERACT:
			return action_id
		InputBootstrap.ACTION_ALTERNATE_INTERACT:
			return alternate_action_id
		InputBootstrap.ACTION_TOOL_PRIMARY:
			return tool_primary_action_id
		InputBootstrap.ACTION_TOOL_SECONDARY:
			return tool_secondary_action_id
	return &""


func _configured_action_candidates(
	input_action: StringName
) -> Array[StringName]:
	match input_action:
		InputBootstrap.ACTION_INTERACT:
			return interact_action_candidates
		InputBootstrap.ACTION_ALTERNATE_INTERACT:
			return alternate_action_candidates
		InputBootstrap.ACTION_TOOL_PRIMARY:
			return tool_primary_action_candidates
		InputBootstrap.ACTION_TOOL_SECONDARY:
			return tool_secondary_action_candidates
	return []


func _candidate_action_ids(input_action: StringName) -> Array[StringName]:
	var result: Array[StringName] = []
	var primary_action_id: StringName = _configured_primary_action_id(input_action)
	if not primary_action_id.is_empty():
		result.append(primary_action_id)
	for candidate_action_id: StringName in _configured_action_candidates(input_action):
		if not candidate_action_id.is_empty() and not result.has(candidate_action_id):
			result.append(candidate_action_id)
	return result


# Integration alias: activation is the player-facing input, while action_id is
# the host-authoritative semantic verb.
func action_id_for_activation(input_action: StringName) -> StringName:
	return action_id_for_input(input_action)


func input_action_for_action(semantic_action_id: StringName) -> StringName:
	if semantic_action_id.is_empty():
		return &""
	for input_action: StringName in InputBootstrap.interaction_actions():
		if _candidate_action_ids(input_action).has(semantic_action_id):
			return input_action
	return &""


func has_action_id(semantic_action_id: StringName) -> bool:
	return not input_action_for_action(semantic_action_id).is_empty()


func all_action_ids() -> Array[StringName]:
	var result: Array[StringName] = []
	for input_action: StringName in InputBootstrap.interaction_actions():
		for semantic_action_id: StringName in _candidate_action_ids(input_action):
			if not result.has(semantic_action_id):
				result.append(semantic_action_id)
	return result


func requires_hold(_interactor: Node) -> bool:
	if _controller == null:
		return false
	for semantic_action_id: StringName in all_action_ids():
		if _controller.action_requires_hold(semantic_action_id):
			return true
	return false


func activation_requires_hold(
	_interactor: Node,
	input_action: StringName
) -> bool:
	var semantic_action_id: StringName = action_id_for_input(input_action)
	return (
		_controller != null
		and not semantic_action_id.is_empty()
		and _controller.action_requires_hold(semantic_action_id)
	)


func remains_in_hold_range(interactor: Node3D) -> bool:
	return (
		interactor != null
		and interactor.global_position.distance_to(global_position)
		<= interaction_range_m
	)


func remains_in_activation_range(
	interactor: Node3D,
	input_action: StringName
) -> bool:
	return (
		not action_id_for_input(input_action).is_empty()
		and remains_in_hold_range(interactor)
	)


func activate(interactor: Node, input_action: StringName) -> bool:
	var semantic_action_id: StringName = action_id_for_input(input_action)
	if semantic_action_id.is_empty() or not can_activate(interactor, input_action):
		return false
	var player := interactor as PlayerController
	var intent: InteractionIntent = create_intent(
		_controller.local_actor_peer_id(),
		_controller.take_local_transaction_id(),
		_controller.point_revision(point_id),
		semantic_action_id,
		player.global_position,
		_controller.equipped_tool_for(semantic_action_id),
		_controller.carried_item_for(semantic_action_id)
	)
	if not submit_intent(intent):
		return false
	var submitted: bool = _controller.submit_local_intent(intent)
	if submitted:
		if activation_requires_hold(player, input_action):
			_active_actor_peer_id = intent.actor_peer_id
			_active_transaction_id = intent.transaction_id
		interaction_completed.emit(interactor)
	return submitted


func interact(interactor: Node) -> bool:
	return activate(interactor, InputBootstrap.ACTION_INTERACT)


func cancel_activation(interactor: Node, input_action: StringName) -> bool:
	if (
		not interactor is PlayerController
		or action_id_for_input(input_action).is_empty()
		or _active_actor_peer_id <= 0
		or _active_transaction_id <= 0
	):
		return false
	var cancelled: bool = _controller.cancel_local_action(
		point_id,
		_active_actor_peer_id,
		_active_transaction_id
	)
	_active_actor_peer_id = 0
	_active_transaction_id = 0
	return cancelled


func cancel_interaction(interactor: Node) -> bool:
	return cancel_activation(interactor, InputBootstrap.ACTION_INTERACT)
