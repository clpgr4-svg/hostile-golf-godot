class_name HgGolfer
extends RefCounted

var id: String = ""
var golfer_name: String = ""
var tier: String = ""
var level: int = 0
var ability: String = ""
var ability_name: String = ""
var ability_text: String = ""
var clubs: Dictionary = {}
var custom: bool = false
var stars: Dictionary = {}


static func load_roster(path: String = "res://data/golfers.json") -> Array:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("Missing golfer file: %s" % path)
		return []
	var parsed = JSON.parse_string(file.get_as_text())
	var roster: Array = []
	if typeof(parsed) != TYPE_DICTIONARY:
		return roster
	for item in parsed.get("golfers", []):
		roster.append(HgGolfer.from_dict(item))
	return roster


static func from_dict(item: Dictionary) -> HgGolfer:
	var golfer := HgGolfer.new()
	golfer.id = str(item.get("id", ""))
	golfer.golfer_name = str(item.get("name", ""))
	golfer.tier = str(item.get("tier", ""))
	golfer.level = int(item.get("level", 0))
	golfer.ability = str(item.get("ability", ""))
	golfer.ability_name = str(item.get("ability_name", ""))
	golfer.ability_text = str(item.get("ability_text", ""))
	golfer.clubs = item.get("clubs", {})
	golfer.custom = bool(item.get("custom", false))
	golfer.stars = item.get("stars", {})
	return golfer


func club(club_id: String) -> Dictionary:
	return clubs.get(club_id, {})


func hook_span(club_id: String) -> Vector2i:
	return _span(club(club_id).get("hook", [0, 0]))


func slice_span(club_id: String) -> Vector2i:
	return _span(club(club_id).get("slice", [0, 0]))


func _span(value) -> Vector2i:
	if typeof(value) != TYPE_ARRAY or value.size() < 2:
		return Vector2i.ZERO
	return Vector2i(int(value[0]), int(value[1]))
