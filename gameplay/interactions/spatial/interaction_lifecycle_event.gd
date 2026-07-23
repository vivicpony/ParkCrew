class_name InteractionLifecycleEvent
extends RefCounted


enum Stage {
	ANTICIPATION,
	STARTED,
	PROGRESS,
	COMMIT,
	REJECTION,
	RECOVERY,
	AFTERMATH,
}


var stage: Stage = Stage.ANTICIPATION
var actor_peer_id: int = 0
var transaction_id: int = 0
var point_id: StringName = &""
var component_id: StringName = &""
var action_id: StringName = &""
var semantic_event_id: StringName = &""
var state_revision: int = -1
var deterministic_seed: int = 0
var normalized_progress: float = 0.0
var rejection_reason: InteractionIntentOutcome.RejectReason = (
	InteractionIntentOutcome.RejectReason.NONE
)
var locally_predicted: bool = false


static func from_intent(
	intent: InteractionIntent,
	p_stage: Stage,
	p_state_revision: int,
	p_semantic_event_id: StringName = &"",
	p_deterministic_seed: int = 0
) -> InteractionLifecycleEvent:
	var event := InteractionLifecycleEvent.new()
	event.stage = p_stage
	event.actor_peer_id = intent.actor_peer_id
	event.transaction_id = intent.transaction_id
	event.point_id = intent.point_id
	event.component_id = intent.component_id
	event.action_id = intent.action_id
	event.semantic_event_id = p_semantic_event_id
	event.state_revision = p_state_revision
	event.deterministic_seed = p_deterministic_seed
	return event


func is_valid() -> bool:
	if (
		actor_peer_id <= 0
		or transaction_id <= 0
		or point_id.is_empty()
		or component_id.is_empty()
		or action_id.is_empty()
		or state_revision < 0
		or not is_finite(normalized_progress)
		or normalized_progress < 0.0
		or normalized_progress > 1.0
	):
		return false
	if stage == Stage.COMMIT and semantic_event_id.is_empty():
		return false
	if locally_predicted and stage not in [Stage.ANTICIPATION, Stage.STARTED, Stage.PROGRESS]:
		return false
	if stage == Stage.REJECTION:
		return rejection_reason != InteractionIntentOutcome.RejectReason.NONE
	return rejection_reason == InteractionIntentOutcome.RejectReason.NONE


func key() -> String:
	return "%d:%d" % [actor_peer_id, transaction_id]


func copy() -> InteractionLifecycleEvent:
	var event := InteractionLifecycleEvent.new()
	event.stage = stage
	event.actor_peer_id = actor_peer_id
	event.transaction_id = transaction_id
	event.point_id = point_id
	event.component_id = component_id
	event.action_id = action_id
	event.semantic_event_id = semantic_event_id
	event.state_revision = state_revision
	event.deterministic_seed = deterministic_seed
	event.normalized_progress = normalized_progress
	event.rejection_reason = rejection_reason
	event.locally_predicted = locally_predicted
	return event
