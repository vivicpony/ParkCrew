class_name InteractionPoint3D
extends Interactable3D


signal intent_submitted(intent: InteractionIntent)

const RANGE_EPSILON_M: float = 0.0001


@export var point_id: StringName = &""
@export var component_id: StringName = &""
@export var supported_action_ids: Array[StringName] = []
@export_range(0.0, 10.0, 0.1, "or_greater") var interaction_range_m: float = 0.0


func create_intent(
	actor_peer_id: int,
	transaction_id: int,
	expected_revision: int,
	action_id: StringName,
	actor_position: Vector3,
	equipped_tool_id: StringName = &"",
	carried_item_id: StringName = &""
) -> InteractionIntent:
	return InteractionIntent.create(
		actor_peer_id,
		transaction_id,
		expected_revision,
		point_id,
		component_id,
		action_id,
		actor_position,
		equipped_tool_id,
		carried_item_id
	)


func submit_intent(intent: InteractionIntent) -> bool:
	if not accepts_intent_shape(intent):
		return false
	intent_submitted.emit(intent.copy())
	return true


func accepts_intent_shape(intent: InteractionIntent) -> bool:
	return (
		is_enabled
		and intent != null
		and intent.is_structurally_valid()
		and intent.point_id == point_id
		and intent.component_id == component_id
		and supported_action_ids.has(intent.action_id)
	)


func is_within_authoritative_range(authoritative_actor_position: Vector3) -> bool:
	var accepted_range_m: float = interaction_range_m + RANGE_EPSILON_M
	return (
		authoritative_actor_position.is_finite()
		and global_position.distance_squared_to(authoritative_actor_position)
		<= accepted_range_m * accepted_range_m
	)


func configuration_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	if point_id.is_empty():
		errors.append("point_id is required")
	if component_id.is_empty():
		errors.append("component_id is required for point '%s'" % point_id)
	if interaction_range_m <= 0.0:
		errors.append("interaction_range_m must be positive for point '%s'" % point_id)
	if supported_action_ids.is_empty():
		errors.append("point '%s' requires at least one explicit action" % point_id)
	var seen: Dictionary[StringName, bool] = {}
	for action_id: StringName in supported_action_ids:
		if action_id.is_empty():
			errors.append("point '%s' contains an empty action_id" % point_id)
		elif seen.has(action_id):
			errors.append("point '%s' repeats action '%s'" % [point_id, action_id])
		seen[action_id] = true
	return errors
