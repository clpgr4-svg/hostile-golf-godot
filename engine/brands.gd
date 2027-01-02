class_name HgBrands
extends RefCounted

## Single source of truth for brand colors. Values live in data/brands.json.

const PATH := "res://data/brands.json"
const IDS := ["ding", "muzina", "wesley", "kalloweigh", "totalist"]

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		_data = _read(PATH)
	return _data


static func reload() -> void:
	_data = _read(PATH)


static func _read(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("Missing brand colors: %s" % path)
		return {}
	var parsed = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Brand colors are not an object: %s" % path)
		return {}
	return parsed


static func info(brand_id: String) -> Dictionary:
	return data().get(brand_id, {})


static func display_name(brand_id: String) -> String:
	var named := str(info(brand_id).get("name", ""))
	if named != "":
		return named
	if brand_id == "":
		return "Unbranded"
	return brand_id.capitalize()


static func hex(brand_id: String, role: String = "main") -> String:
	return str(info(brand_id).get(role, ""))


static func color(brand_id: String, role: String = "main") -> Color:
	var value := hex(brand_id, role)
	if value == "":
		return Color(0.45, 0.45, 0.45)
	return Color.html(value)


static func text_color(brand_id: String) -> Color:
	var value := hex(brand_id, "accent")
	if value == "":
		return Color(1, 1, 1)
	return Color.html(value)
