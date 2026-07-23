class_name InteractionIntentOutcome
extends RefCounted


enum RejectReason {
	NONE,
	INVALID_INTENT,
	UNKNOWN_POINT,
	UNKNOWN_ACTION,
	OUT_OF_RANGE,
	STALE_REVISION,
	MISSING_PREREQUISITE,
	MISSING_TOOL,
	MISSING_ITEM,
	POINT_BUSY,
	PERMISSION_DENIED,
	SAFETY_INTERLOCK,
	CANCELLED,
}


var actor_peer_id: int = 0
var transaction_id: int = 0
var accepted: bool = false
var reject_reason: RejectReason = RejectReason.NONE
var resulting_revision: int = -1
var semantic_event_id: StringName = &""
var deterministic_seed: int = 0


static func accept(
	intent: InteractionIntent,
	p_resulting_revision: int,
	p_semantic_event_id: StringName,
	p_deterministic_seed: int
) -> InteractionIntentOutcome:
	var outcome := InteractionIntentOutcome.new()
	outcome.actor_peer_id = intent.actor_peer_id
	outcome.transaction_id = intent.transaction_id
	outcome.accepted = true
	outcome.reject_reason = RejectReason.NONE
	outcome.resulting_revision = p_resulting_revision
	outcome.semantic_event_id = p_semantic_event_id
	outcome.deterministic_seed = p_deterministic_seed
	return outcome


static func reject(
	intent: InteractionIntent,
	reason: RejectReason,
	p_resulting_revision: int
) -> InteractionIntentOutcome:
	var outcome := InteractionIntentOutcome.new()
	outcome.actor_peer_id = intent.actor_peer_id
	outcome.transaction_id = intent.transaction_id
	outcome.accepted = false
	outcome.reject_reason = reason
	outcome.resulting_revision = p_resulting_revision
	return outcome


func is_valid() -> bool:
	if actor_peer_id <= 0 or transaction_id <= 0 or resulting_revision < 0:
		return false
	if accepted:
		return reject_reason == RejectReason.NONE and not semantic_event_id.is_empty()
	return reject_reason != RejectReason.NONE and semantic_event_id.is_empty()


func copy() -> InteractionIntentOutcome:
	var outcome := InteractionIntentOutcome.new()
	outcome.actor_peer_id = actor_peer_id
	outcome.transaction_id = transaction_id
	outcome.accepted = accepted
	outcome.reject_reason = reject_reason
	outcome.resulting_revision = resulting_revision
	outcome.semantic_event_id = semantic_event_id
	outcome.deterministic_seed = deterministic_seed
	return outcome
