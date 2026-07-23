class_name InteractionTransactionLedger
extends RefCounted


enum Classification {
	INVALID,
	NEW,
	DUPLICATE,
	STALE,
}


var max_cached_outcomes: int = 256
var _latest_by_peer: Dictionary[int, int] = {}
var _outcomes: Dictionary[String, InteractionIntentOutcome] = {}
var _record_order: Array[String] = []


func classify(actor_peer_id: int, transaction_id: int) -> Classification:
	if actor_peer_id <= 0 or transaction_id <= 0:
		return Classification.INVALID
	var key := _key(actor_peer_id, transaction_id)
	if _outcomes.has(key):
		return Classification.DUPLICATE
	var latest: int = _latest_by_peer.get(actor_peer_id, 0)
	if transaction_id <= latest:
		return Classification.STALE
	return Classification.NEW


func record(outcome: InteractionIntentOutcome) -> bool:
	if outcome == null or not outcome.is_valid():
		return false
	if classify(outcome.actor_peer_id, outcome.transaction_id) != Classification.NEW:
		return false
	var key := _key(outcome.actor_peer_id, outcome.transaction_id)
	_latest_by_peer[outcome.actor_peer_id] = outcome.transaction_id
	_outcomes[key] = outcome.copy()
	_record_order.append(key)
	_trim()
	return true


func outcome_for(actor_peer_id: int, transaction_id: int) -> InteractionIntentOutcome:
	var outcome: InteractionIntentOutcome = _outcomes.get(_key(actor_peer_id, transaction_id))
	return outcome.copy() if outcome != null else null


func latest_transaction(actor_peer_id: int) -> int:
	return _latest_by_peer.get(actor_peer_id, 0)


func clear_peer(actor_peer_id: int) -> void:
	_latest_by_peer.erase(actor_peer_id)
	var prefix := "%d:" % actor_peer_id
	var retained_order: Array[String] = []
	for key: String in _record_order:
		if key.begins_with(prefix):
			_outcomes.erase(key)
		else:
			retained_order.append(key)
	_record_order = retained_order


func cached_outcome_count() -> int:
	return _outcomes.size()


func _trim() -> void:
	var limit: int = maxi(max_cached_outcomes, 1)
	while _record_order.size() > limit:
		var oldest_key: String = _record_order.pop_front()
		_outcomes.erase(oldest_key)


func _key(actor_peer_id: int, transaction_id: int) -> String:
	return "%d:%d" % [actor_peer_id, transaction_id]
