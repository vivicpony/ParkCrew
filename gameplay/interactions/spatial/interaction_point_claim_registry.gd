class_name InteractionPointClaimRegistry
extends RefCounted


signal claim_acquired(claim: InteractionPointClaim, registry_revision: int)
signal claim_renewed(claim: InteractionPointClaim, registry_revision: int)
signal claim_released(
	point_id: StringName,
	actor_peer_id: int,
	transaction_id: int,
	registry_revision: int
)


enum ClaimResult {
	ACQUIRED,
	ALREADY_OWNED,
	BUSY,
	INVALID,
}


var _claims: Dictionary[StringName, InteractionPointClaim] = {}
var _registry_revision: int = 0


func try_claim(
	point_id: StringName,
	actor_peer_id: int,
	transaction_id: int,
	semantic_revision: int,
	now_tick: int,
	lease_ticks: int
) -> ClaimResult:
	if (
		point_id.is_empty()
		or actor_peer_id <= 0
		or transaction_id <= 0
		or semantic_revision < 0
		or now_tick < 0
		or lease_ticks <= 0
	):
		return ClaimResult.INVALID
	_expire_point_if_needed(point_id, now_tick)
	var current: InteractionPointClaim = _claims.get(point_id)
	if current != null:
		if current.matches(actor_peer_id, transaction_id):
			return ClaimResult.ALREADY_OWNED
		return ClaimResult.BUSY
	var claim := InteractionPointClaim.create(
		point_id,
		actor_peer_id,
		transaction_id,
		semantic_revision,
		now_tick,
		lease_ticks
	)
	_claims[point_id] = claim
	_registry_revision += 1
	claim_acquired.emit(claim.copy(), _registry_revision)
	return ClaimResult.ACQUIRED


func renew(
	point_id: StringName,
	actor_peer_id: int,
	transaction_id: int,
	now_tick: int,
	lease_ticks: int
) -> bool:
	if now_tick < 0 or lease_ticks <= 0:
		return false
	_expire_point_if_needed(point_id, now_tick)
	var claim: InteractionPointClaim = _claims.get(point_id)
	if claim == null or not claim.matches(actor_peer_id, transaction_id):
		return false
	claim.expires_at_tick = now_tick + lease_ticks
	_registry_revision += 1
	claim_renewed.emit(claim.copy(), _registry_revision)
	return true


func release(point_id: StringName, actor_peer_id: int, transaction_id: int) -> bool:
	var claim: InteractionPointClaim = _claims.get(point_id)
	if claim == null or not claim.matches(actor_peer_id, transaction_id):
		return false
	_claims.erase(point_id)
	_registry_revision += 1
	claim_released.emit(point_id, actor_peer_id, transaction_id, _registry_revision)
	return true


func release_peer(actor_peer_id: int) -> int:
	var point_ids: Array[StringName] = []
	for point_id: StringName in _claims:
		var claim: InteractionPointClaim = _claims[point_id]
		if claim.actor_peer_id == actor_peer_id:
			point_ids.append(point_id)
	point_ids.sort()
	for point_id: StringName in point_ids:
		var claim: InteractionPointClaim = _claims[point_id]
		_claims.erase(point_id)
		_registry_revision += 1
		claim_released.emit(
			point_id,
			claim.actor_peer_id,
			claim.transaction_id,
			_registry_revision
		)
	return point_ids.size()


func expire_claims(now_tick: int) -> int:
	if now_tick < 0:
		return 0
	var expired_point_ids: Array[StringName] = []
	for point_id: StringName in _claims:
		var claim: InteractionPointClaim = _claims[point_id]
		if claim.is_expired(now_tick):
			expired_point_ids.append(point_id)
	expired_point_ids.sort()
	for point_id: StringName in expired_point_ids:
		var claim: InteractionPointClaim = _claims[point_id]
		_claims.erase(point_id)
		_registry_revision += 1
		claim_released.emit(
			point_id,
			claim.actor_peer_id,
			claim.transaction_id,
			_registry_revision
		)
	return expired_point_ids.size()


func claim_for(point_id: StringName, now_tick: int) -> InteractionPointClaim:
	_expire_point_if_needed(point_id, now_tick)
	var claim: InteractionPointClaim = _claims.get(point_id)
	return claim.copy() if claim != null else null


func is_claimed_by(
	point_id: StringName,
	actor_peer_id: int,
	transaction_id: int,
	now_tick: int
) -> bool:
	var claim: InteractionPointClaim = claim_for(point_id, now_tick)
	return claim != null and claim.matches(actor_peer_id, transaction_id)


func active_claim_count() -> int:
	return _claims.size()


func registry_revision() -> int:
	return _registry_revision


func _expire_point_if_needed(point_id: StringName, now_tick: int) -> void:
	var claim: InteractionPointClaim = _claims.get(point_id)
	if claim == null or not claim.is_expired(now_tick):
		return
	_claims.erase(point_id)
	_registry_revision += 1
	claim_released.emit(
		point_id,
		claim.actor_peer_id,
		claim.transaction_id,
		_registry_revision
	)
