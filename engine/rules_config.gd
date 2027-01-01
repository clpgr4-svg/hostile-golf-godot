class_name HgRulesConfig
extends RefCounted

var data: Dictionary = {}


func _init(path: String = "res://data/rules_config.json") -> void:
	data = _read_json(path)


func _read_json(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("Missing rules config: %s" % path)
		return {}
	var parsed = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Rules config is not an object: %s" % path)
		return {}
	return parsed


func get_value(key: String, fallback = null):
	if data.has(key):
		return data[key]
	return fallback


func range_penalty(club: String, lie: String) -> int:
	var table: Dictionary = data.get("range_penalty", {})
	var club_table: Dictionary = table.get(club, {})
	if lie == "rough" or lie == "sand":
		return int(club_table.get(lie, 0))
	return 0


func min_dice(printed: int) -> int:
	var minimum := int(data.get("minimum_dice_on_trigger", 1))
	return max(minimum, printed)
