class_name PersistentIdAllocator
extends RefCounted


var save_guid: String
var _counters: Dictionary[String, int] = {}


func _init(initial_save_guid: String = "") -> void:
	save_guid = initial_save_guid.strip_edges().to_upper()


func next_id(category: StringName) -> String:
	var category_text: String = String(category).strip_edges().to_upper()
	assert(not save_guid.is_empty(), "Persistent IDs require a save GUID")
	assert(not category_text.is_empty(), "Persistent IDs require a category")
	assert(not category_text.contains("-"), "Persistent ID categories cannot contain hyphens")
	var next_value: int = _counters.get(category_text, 0) + 1
	_counters[category_text] = next_value
	return "%s-%s-%06d" % [save_guid, category_text, next_value]


func capture_counters() -> Dictionary:
	return _counters.duplicate(true)


func restore_counters(value: Dictionary) -> Error:
	var restored: Dictionary[String, int] = {}
	for key: Variant in value:
		var category: String = String(key).strip_edges().to_upper()
		var counter_value: Variant = value[key]
		if category.is_empty() or category.contains("-") or typeof(counter_value) != TYPE_INT:
			return ERR_INVALID_DATA
		var counter: int = counter_value as int
		if counter < 0:
			return ERR_INVALID_DATA
		restored[category] = counter
	_counters = restored
	return OK
