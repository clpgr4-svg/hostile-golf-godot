class_name HgAnimationConfig
extends RefCounted

## Presentation tunables. Game rules never read this file.

const DEFAULT_PATH := "res://data/animation_config.json"

var path: String = DEFAULT_PATH
var data: Dictionary = {}


func _init(p_path: String = DEFAULT_PATH) -> void:
	path = p_path
	reload()


func reload() -> void:
	data = _read_json(path)


func get_value(key: String, fallback = null):
	if data.has(key):
		return data[key]
	return fallback


func nested(path_key: String, fallback = null):
	var cursor = data
	for part in path_key.split("."):
		if typeof(cursor) != TYPE_DICTIONARY or not cursor.has(part):
			return fallback
		cursor = cursor[part]
	return cursor


func set_nested(path_key: String, value) -> void:
	var parts := path_key.split(".")
	if parts.is_empty():
		return
	var cursor: Dictionary = data
	for i in range(parts.size() - 1):
		var part := str(parts[i])
		if not cursor.has(part) or typeof(cursor[part]) != TYPE_DICTIONARY:
			cursor[part] = {}
		cursor = cursor[part]
	cursor[str(parts[parts.size() - 1])] = value


func duration(name: String, fallback: float = 0.2) -> float:
	return float(nested("durations.%s" % name, fallback))


func arc_height(club: String) -> float:
	var table: Dictionary = data.get("arc_height", {})
	if table.has(club):
		return float(table[club])
	return float(table.get("default", 14.0))


func easing(name: String, fallback: String = "linear") -> String:
	return str(nested("easing.%s" % name, fallback))


func color(path_key: String, fallback: Color = Color.WHITE) -> Color:
	var value = nested(path_key, null)
	return _to_color(value, fallback)


func palette(path_key: String) -> Array:
	var value = nested(path_key, [])
	var colors: Array = []
	if typeof(value) != TYPE_ARRAY:
		return colors
	for item in value:
		colors.append(_to_color(item, Color.WHITE))
	return colors


func sprite_path(name: String) -> String:
	return str(nested("sprites.%s" % name, ""))


func speed_multiplier(speed_id: String) -> float:
	var table: Dictionary = data.get("speed_multipliers", {})
	if table.has(speed_id):
		return float(table[speed_id])
	return 1.0


func playground_tunables() -> Array:
	return data.get("playground_tunables", [])


static func ease(kind: String, t: float) -> float:
	var u := clampf(t, 0.0, 1.0)
	match kind:
		"ease_in":
			return u * u
		"ease_out":
			return 1.0 - (1.0 - u) * (1.0 - u)
		"ease_in_out":
			return u * u * (3.0 - 2.0 * u)
		_:
			return u


static func _to_color(value, fallback: Color) -> Color:
	if typeof(value) == TYPE_ARRAY and value.size() >= 3:
		var alpha := 1.0
		if value.size() >= 4:
			alpha = float(value[3])
		return Color(float(value[0]), float(value[1]), float(value[2]), alpha)
	return fallback


func _read_json(file_path: String) -> Dictionary:
	var file := FileAccess.open(file_path, FileAccess.READ)
	if file == null:
		push_error("Missing animation config: %s" % file_path)
		return {}
	var parsed = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Animation config is not an object: %s" % file_path)
		return {}
	return parsed
