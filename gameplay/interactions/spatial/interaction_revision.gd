class_name InteractionRevision
extends RefCounted


var _current: int = 0


func current() -> int:
	return _current


func matches(expected_revision: int) -> bool:
	return expected_revision >= 0 and expected_revision == _current


func commit(expected_revision: int) -> int:
	if not matches(expected_revision):
		return -1
	_current += 1
	return _current


func restore(authoritative_revision: int) -> bool:
	if authoritative_revision < 0:
		return false
	_current = authoritative_revision
	return true


func apply_if_newer(authoritative_revision: int) -> bool:
	if authoritative_revision <= _current:
		return false
	_current = authoritative_revision
	return true
