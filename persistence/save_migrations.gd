class_name SaveMigrations
extends RefCounted


static func normalize(raw_value: Variant) -> Dictionary:
	if typeof(raw_value) != TYPE_DICTIONARY:
		return _failure("Save root must be a dictionary")
	var document: Dictionary = (raw_value as Dictionary).duplicate(true)
	var version_value: Variant = document.get("schema_version")
	if typeof(version_value) != TYPE_STRING:
		return _failure("Save has no schema_version")
	var version: String = version_value as String
	var major: int = SaveSchema.version_major(version)
	if major < 0:
		return _failure("Invalid semantic schema version: %s" % version)
	if major != SaveSchema.CURRENT_MAJOR:
		return _failure(
			"Incompatible save major version %d (runtime supports %d)" % [
				major,
				SaveSchema.CURRENT_MAJOR,
			],
			true
		)
	while version != SaveSchema.CURRENT_VERSION:
		var step_result: Dictionary = _apply_next_step(version, document)
		if not step_result.get("ok", false):
			return step_result
		document = step_result["document"] as Dictionary
		version = document["schema_version"] as String
	var validation_error: String = SaveSchema.validate_document(document)
	if not validation_error.is_empty():
		return _failure(validation_error)
	return {
		"ok": true,
		"document": document,
		"error": "",
		"incompatible_major": false,
	}


static func _apply_next_step(version: String, _document: Dictionary) -> Dictionary:
	# Sequential migrations are added here when the schema advances. Unknown minor
	# versions are never guessed because semantic state must not be silently lost.
	return _failure("No sequential migration registered from schema %s" % version)


static func _failure(message: String, incompatible_major: bool = false) -> Dictionary:
	return {
		"ok": false,
		"document": {},
		"error": message,
		"incompatible_major": incompatible_major,
	}
