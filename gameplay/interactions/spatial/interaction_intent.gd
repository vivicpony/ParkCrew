class_name InteractionIntent
extends RefCounted


var actor_peer_id: int = 0
var transaction_id: int = 0
var expected_revision: int = -1
var point_id: StringName = &""
var component_id: StringName = &""
var action_id: StringName = &""
var actor_position: Vector3 = Vector3.ZERO
var equipped_tool_id: StringName = &""
var carried_item_id: StringName = &""


static func create(
	p_actor_peer_id: int,
	p_transaction_id: int,
	p_expected_revision: int,
	p_point_id: StringName,
	p_component_id: StringName,
	p_action_id: StringName,
	p_actor_position: Vector3,
	p_equipped_tool_id: StringName = &"",
	p_carried_item_id: StringName = &""
) -> InteractionIntent:
	var intent := InteractionIntent.new()
	intent.actor_peer_id = p_actor_peer_id
	intent.transaction_id = p_transaction_id
	intent.expected_revision = p_expected_revision
	intent.point_id = p_point_id
	intent.component_id = p_component_id
	intent.action_id = p_action_id
	intent.actor_position = p_actor_position
	intent.equipped_tool_id = p_equipped_tool_id
	intent.carried_item_id = p_carried_item_id
	return intent


func is_structurally_valid() -> bool:
	return (
		actor_peer_id > 0
		and transaction_id > 0
		and expected_revision >= 0
		and not point_id.is_empty()
		and not component_id.is_empty()
		and not action_id.is_empty()
		and actor_position.is_finite()
	)


func key() -> String:
	return "%d:%d" % [actor_peer_id, transaction_id]


func copy() -> InteractionIntent:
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
