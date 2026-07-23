class_name InteractionLifecycle
extends Node


signal action_anticipated(event: InteractionLifecycleEvent)
signal action_started(event: InteractionLifecycleEvent)
signal action_progressed(event: InteractionLifecycleEvent)
signal action_committed(event: InteractionLifecycleEvent)
signal action_rejected(event: InteractionLifecycleEvent)
signal recovery_completed(event: InteractionLifecycleEvent)
signal action_aftermath(event: InteractionLifecycleEvent)


enum State {
	NONE,
	ANTICIPATED,
	STARTED,
	PROGRESSING,
	COMMITTED,
	REJECTED,
	RECOVERED,
	AFTERMATH,
}


var _states: Dictionary[String, State] = {}
var _progress_by_key: Dictionary[String, float] = {}
var _identity_by_key: Dictionary[String, String] = {}


func publish_anticipation(event: InteractionLifecycleEvent) -> bool:
	if not _accept_event(event, InteractionLifecycleEvent.Stage.ANTICIPATION):
		return false
	var key: String = event.key()
	if state_for(event.actor_peer_id, event.transaction_id) != State.NONE:
		return false
	_remember_identity(event)
	_states[key] = State.ANTICIPATED
	action_anticipated.emit(event.copy())
	return true


func publish_started(event: InteractionLifecycleEvent) -> bool:
	if not _accept_event(event, InteractionLifecycleEvent.Stage.STARTED):
		return false
	var key: String = event.key()
	var state: State = state_for(event.actor_peer_id, event.transaction_id)
	if state not in [State.NONE, State.ANTICIPATED]:
		return false
	_remember_identity(event)
	_states[key] = State.STARTED
	_progress_by_key[key] = 0.0
	action_started.emit(event.copy())
	return true


func publish_progress(event: InteractionLifecycleEvent) -> bool:
	if not _accept_event(event, InteractionLifecycleEvent.Stage.PROGRESS):
		return false
	var key: String = event.key()
	var state: State = state_for(event.actor_peer_id, event.transaction_id)
	if state not in [State.STARTED, State.PROGRESSING]:
		return false
	var previous_progress: float = _progress_by_key.get(key, 0.0)
	if event.normalized_progress < previous_progress:
		return false
	_remember_identity(event)
	_states[key] = State.PROGRESSING
	_progress_by_key[key] = event.normalized_progress
	action_progressed.emit(event.copy())
	return true


func publish_commit(event: InteractionLifecycleEvent) -> bool:
	if not _accept_event(event, InteractionLifecycleEvent.Stage.COMMIT):
		return false
	var key: String = event.key()
	var state: State = state_for(event.actor_peer_id, event.transaction_id)
	if state not in [State.STARTED, State.PROGRESSING]:
		return false
	_remember_identity(event)
	_states[key] = State.COMMITTED
	_progress_by_key[key] = 1.0
	action_committed.emit(event.copy())
	return true


func publish_rejection(event: InteractionLifecycleEvent) -> bool:
	if not _accept_event(event, InteractionLifecycleEvent.Stage.REJECTION):
		return false
	var key: String = event.key()
	var state: State = state_for(event.actor_peer_id, event.transaction_id)
	if state not in [State.NONE, State.ANTICIPATED, State.STARTED, State.PROGRESSING]:
		return false
	_remember_identity(event)
	_states[key] = State.REJECTED
	action_rejected.emit(event.copy())
	return true


func publish_recovery(event: InteractionLifecycleEvent) -> bool:
	if not _accept_event(event, InteractionLifecycleEvent.Stage.RECOVERY):
		return false
	var key: String = event.key()
	if state_for(event.actor_peer_id, event.transaction_id) != State.REJECTED:
		return false
	_remember_identity(event)
	_states[key] = State.RECOVERED
	recovery_completed.emit(event.copy())
	return true


func publish_aftermath(event: InteractionLifecycleEvent) -> bool:
	if not _accept_event(event, InteractionLifecycleEvent.Stage.AFTERMATH):
		return false
	var key: String = event.key()
	var state: State = state_for(event.actor_peer_id, event.transaction_id)
	if state not in [State.COMMITTED, State.RECOVERED]:
		return false
	_remember_identity(event)
	_states[key] = State.AFTERMATH
	action_aftermath.emit(event.copy())
	return true


func state_for(actor_peer_id: int, transaction_id: int) -> State:
	return _states.get("%d:%d" % [actor_peer_id, transaction_id], State.NONE)


func progress_for(actor_peer_id: int, transaction_id: int) -> float:
	return _progress_by_key.get("%d:%d" % [actor_peer_id, transaction_id], 0.0)


func forget(actor_peer_id: int, transaction_id: int) -> void:
	var key := "%d:%d" % [actor_peer_id, transaction_id]
	_states.erase(key)
	_progress_by_key.erase(key)
	_identity_by_key.erase(key)


func forget_peer(actor_peer_id: int) -> void:
	var prefix := "%d:" % actor_peer_id
	for key: String in _states.keys():
		if key.begins_with(prefix):
			_states.erase(key)
			_progress_by_key.erase(key)
			_identity_by_key.erase(key)


func _accept_event(
	event: InteractionLifecycleEvent,
	expected_stage: InteractionLifecycleEvent.Stage
) -> bool:
	if event == null or event.stage != expected_stage or not event.is_valid():
		return false
	var existing_identity: String = _identity_by_key.get(event.key(), "")
	return existing_identity.is_empty() or existing_identity == _event_identity(event)


func _remember_identity(event: InteractionLifecycleEvent) -> void:
	_identity_by_key[event.key()] = _event_identity(event)


func _event_identity(event: InteractionLifecycleEvent) -> String:
	return "%s|%s|%s" % [event.point_id, event.component_id, event.action_id]
