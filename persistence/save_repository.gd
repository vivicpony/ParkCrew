class_name SaveRepository
extends RefCounted


const AUTOSAVE_SLOT_COUNT: int = 3
const MANUAL_SLOT_COUNT: int = 5

var storage_root: String
var last_error: String = ""


func _init(root_path: String = "user://saves") -> void:
	storage_root = root_path.trim_suffix("/")


func save_slot(slot_name: String, document: Dictionary) -> Error:
	last_error = ""
	if not _is_valid_slot_name(slot_name):
		last_error = "Invalid save slot name: %s" % slot_name
		return ERR_INVALID_PARAMETER
	var normalized: Dictionary = SaveMigrations.normalize(document)
	if not normalized.get("ok", false):
		last_error = normalized.get("error", "Save schema validation failed")
		return ERR_INVALID_DATA
	var normalized_document: Dictionary = normalized["document"] as Dictionary
	normalized_document["saved_at_unix"] = int(Time.get_unix_time_from_system())
	# Godot JSON has a single numeric type. from_native/to_native preserves the
	# distinction between gameplay ints and floats across the text format.
	var encoded: String = JSON.stringify(JSON.from_native(normalized_document), "\t")
	return _atomic_write(slot_path(slot_name), encoded)


func load_slot(slot_name: String) -> Dictionary:
	last_error = ""
	if not _is_valid_slot_name(slot_name):
		return _load_failure("Invalid save slot name: %s" % slot_name)
	var path: String = slot_path(slot_name)
	if not FileAccess.file_exists(path):
		return _load_failure("Save slot does not exist: %s" % slot_name)
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _load_failure("Unable to open save: %s" % error_string(FileAccess.get_open_error()))
	var json_text: String = file.get_as_text()
	file.close()
	var json := JSON.new()
	var parse_error: Error = json.parse(json_text)
	if parse_error != OK:
		return _load_failure(
			"Invalid JSON at line %d: %s" % [json.get_error_line(), json.get_error_message()]
		)
	var native_value: Variant = JSON.to_native(json.data)
	var normalized: Dictionary = SaveMigrations.normalize(native_value)
	if not normalized.get("ok", false):
		last_error = normalized.get("error", "Save schema validation failed")
	return normalized


func save_rotating_autosave(document: Dictionary) -> Dictionary:
	var slot_name: String = _oldest_autosave_slot()
	var save_error: Error = save_slot(slot_name, document)
	return {
		"ok": save_error == OK,
		"slot": slot_name,
		"error": last_error,
	}


func save_manual_slot(slot_index: int, document: Dictionary) -> Error:
	if slot_index < 0 or slot_index >= MANUAL_SLOT_COUNT:
		last_error = "Manual slot index must be in the range 0..%d" % (MANUAL_SLOT_COUNT - 1)
		return ERR_INVALID_PARAMETER
	return save_slot("manual_%d" % slot_index, document)


func slot_path(slot_name: String) -> String:
	return "%s/%s.json" % [storage_root, slot_name]


func _oldest_autosave_slot() -> String:
	var selected_index: int = 0
	var oldest_modified_time: int = 9223372036854775807
	for index: int in AUTOSAVE_SLOT_COUNT:
		var path: String = slot_path("autosave_%d" % index)
		if not FileAccess.file_exists(path):
			return "autosave_%d" % index
		var modified_time: int = FileAccess.get_modified_time(path)
		if modified_time < oldest_modified_time:
			oldest_modified_time = modified_time
			selected_index = index
	return "autosave_%d" % selected_index


func _atomic_write(path: String, contents: String) -> Error:
	var absolute_directory: String = ProjectSettings.globalize_path(path.get_base_dir())
	var directory_error: Error = DirAccess.make_dir_recursive_absolute(absolute_directory)
	if directory_error != OK and directory_error != ERR_ALREADY_EXISTS:
		last_error = "Unable to create save directory: %s" % error_string(directory_error)
		return directory_error
	var temporary_path: String = "%s.tmp" % path
	var backup_path: String = "%s.bak" % path
	var file := FileAccess.open(temporary_path, FileAccess.WRITE)
	if file == null:
		var open_error: Error = FileAccess.get_open_error()
		last_error = "Unable to create temporary save: %s" % error_string(open_error)
		return open_error
	file.store_string(contents)
	file.flush()
	file.close()
	var absolute_path: String = ProjectSettings.globalize_path(path)
	var absolute_temporary_path: String = ProjectSettings.globalize_path(temporary_path)
	var absolute_backup_path: String = ProjectSettings.globalize_path(backup_path)
	if FileAccess.file_exists(backup_path):
		DirAccess.remove_absolute(absolute_backup_path)
	var had_previous_save: bool = FileAccess.file_exists(path)
	if had_previous_save:
		var backup_error: Error = DirAccess.rename_absolute(absolute_path, absolute_backup_path)
		if backup_error != OK:
			DirAccess.remove_absolute(absolute_temporary_path)
			last_error = "Unable to preserve previous save: %s" % error_string(backup_error)
			return backup_error
	var commit_error: Error = DirAccess.rename_absolute(absolute_temporary_path, absolute_path)
	if commit_error != OK:
		if had_previous_save and FileAccess.file_exists(backup_path):
			DirAccess.rename_absolute(absolute_backup_path, absolute_path)
		last_error = "Unable to commit save: %s" % error_string(commit_error)
		return commit_error
	if FileAccess.file_exists(backup_path):
		DirAccess.remove_absolute(absolute_backup_path)
	return OK


func _is_valid_slot_name(slot_name: String) -> bool:
	if slot_name.is_empty():
		return false
	for index: int in slot_name.length():
		var codepoint: int = slot_name.unicode_at(index)
		var is_letter: bool = (
			(codepoint >= 65 and codepoint <= 90)
			or (codepoint >= 97 and codepoint <= 122)
		)
		var is_digit: bool = codepoint >= 48 and codepoint <= 57
		if not is_letter and not is_digit and codepoint != 45 and codepoint != 95:
			return false
	return true


func _load_failure(message: String) -> Dictionary:
	last_error = message
	return {
		"ok": false,
		"document": {},
		"error": message,
		"incompatible_major": false,
	}
