class_name InteractionPointClaim
extends RefCounted


var point_id: StringName = &""
var actor_peer_id: int = 0
var transaction_id: int = 0
var semantic_revision: int = -1
var acquired_tick: int = 0
var expires_at_tick: int = 0


static func create(
	p_point_id: StringName,
	p_actor_peer_id: int,
	p_transaction_id: int,
	p_semantic_revision: int,
	p_acquired_tick: int,
	lease_ticks: int
) -> InteractionPointClaim:
	var claim := InteractionPointClaim.new()
	claim.point_id = p_point_id
	claim.actor_peer_id = p_actor_peer_id
	claim.transaction_id = p_transaction_id
	claim.semantic_revision = p_semantic_revision
	claim.acquired_tick = p_acquired_tick
	claim.expires_at_tick = p_acquired_tick + lease_ticks
	return claim


func is_valid() -> bool:
	return (
		not point_id.is_empty()
		and actor_peer_id > 0
		and transaction_id > 0
		and semantic_revision >= 0
		and acquired_tick >= 0
		and expires_at_tick > acquired_tick
	)


func is_expired(now_tick: int) -> bool:
	return now_tick >= expires_at_tick


func matches(actor_id: int, requested_transaction_id: int) -> bool:
	return actor_peer_id == actor_id and transaction_id == requested_transaction_id


func copy() -> InteractionPointClaim:
	var claim := InteractionPointClaim.new()
	claim.point_id = point_id
	claim.actor_peer_id = actor_peer_id
	claim.transaction_id = transaction_id
	claim.semantic_revision = semantic_revision
	claim.acquired_tick = acquired_tick
	claim.expires_at_tick = expires_at_tick
	return claim
