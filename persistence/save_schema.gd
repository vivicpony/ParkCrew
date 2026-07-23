class_name SaveSchema
extends RefCounted


const CURRENT_VERSION: String = "1.0.0"
const CURRENT_MAJOR: int = 1


static func create_document(save_guid: String, park_seed: int) -> Dictionary:
	return {
		"schema_version": CURRENT_VERSION,
		"save_guid": save_guid,
		"saved_at_unix": int(Time.get_unix_time_from_system()),
		"snapshot_kind": "full",
		"park_seed": park_seed,
		"id_counters": {},
		"campaign": {
			"act": 1,
			"day": 1,
			"objectives": [],
		},
		"economy": {
			"cash": 8000,
			"loan": 0,
			"reputation": 0.0,
			"research_points": 0,
		},
		"objects": [],
		"paths": [],
		"terrain_edits": [],
		"inventory": {
			"park": {},
			"players": [],
		},
		"staff": [],
		"prices": {},
		"policies": {},
		"orders": [],
		"forecast": {},
		"cosmetics": {},
		"player_permissions": {},
		"players": [],
		"guest_aggregates": {},
		"power_grid": {},
		"finance_ledger": {},
		"active_incidents": [],
		"daily_reports": [],
	}


static func generate_save_guid() -> String:
	var crypto := Crypto.new()
	return crypto.generate_random_bytes(4).hex_encode().to_upper()


static func version_major(version: String) -> int:
	var components: PackedStringArray = version.split(".")
	if components.size() != 3:
		return -1
	for component: String in components:
		if not component.is_valid_int() or component.to_int() < 0:
			return -1
	return components[0].to_int()


static func validate_document(document: Dictionary) -> String:
	var version: Variant = document.get("schema_version")
	if typeof(version) != TYPE_STRING or version_major(version as String) < 0:
		return "Missing or invalid schema_version"
	var save_guid: Variant = document.get("save_guid")
	if typeof(save_guid) != TYPE_STRING or (save_guid as String).is_empty():
		return "Missing save_guid"
	var required_dictionaries: PackedStringArray = [
		"campaign",
		"economy",
		"id_counters",
		"inventory",
		"prices",
		"policies",
		"forecast",
		"cosmetics",
		"player_permissions",
		"power_grid",
		"finance_ledger",
	]
	for key: String in required_dictionaries:
		if typeof(document.get(key)) != TYPE_DICTIONARY:
			return "Missing dictionary: %s" % key
	var required_arrays: PackedStringArray = [
		"objects",
		"paths",
		"terrain_edits",
		"staff",
		"orders",
		"players",
		"active_incidents",
		"daily_reports",
	]
	for key: String in required_arrays:
		if typeof(document.get(key)) != TYPE_ARRAY:
			return "Missing array: %s" % key
	return ""
