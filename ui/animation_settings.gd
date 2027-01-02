class_name HgAnimationSettings
extends RefCounted

## User animation preferences. Stored separately from match and campaign saves.

const DEFAULT_PATH := "user://animation_settings.json"
const SPEEDS := ["0.5x", "1x", "2x", "instant"]

var path: String = DEFAULT_PATH
var speed: String = "1x"
var reduce_motion: bool = false


func _init(p_path: String = DEFAULT_PATH) -> void:
	path = p_path
	load_from_disk()


func load_from_disk() -> void:
	speed = "1x"
	reduce_motion = false
	if not FileAccess.file_exists(path):
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return
	var parsed = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var stored_speed := str(parsed.get("speed", "1x"))
	if SPEEDS.has(stored_speed):
		speed = stored_speed
	reduce_motion = bool(parsed.get("reduce_motion", false))


func save_to_disk() -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify({
		"speed": speed,
		"reduce_motion": reduce_motion,
	}, "\t"))
	return true


func set_speed(value: String) -> void:
	if SPEEDS.has(value):
		speed = value
		save_to_disk()


func set_reduce_motion(value: bool) -> void:
	reduce_motion = value
	save_to_disk()


func is_instant() -> bool:
	return speed == "instant"


func multiplier(config: HgAnimationConfig) -> float:
	if config == null:
		return 1.0
	return config.speed_multiplier(speed)
