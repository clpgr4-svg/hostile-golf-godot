class_name HgMapBuilder
extends RefCounted

## Hole and course editing, validation, and JSON serialization.
## Saved holes use the same dictionary format as HgGridMap.

const HOLES_DIR := "user://custom_holes"
const COURSES_PATH := "user://custom_courses.json"
const OFFICIAL_HOLE_PATH := "res://data/holes/origin_a_hole_1.json"
const MAX_WIDTH := 180
const MAX_HEIGHT := 140
const TERRAIN := ["P", "U", "F", "C", "R", "T", "S", "W", "B", "K", "G"]
const TERRAIN_NAMES := {
	"P": "Pink tee",
	"U": "Purple tee",
	"F": "Fairway",
	"C": "Fringe",
	"R": "Rough",
	"T": "Tree",
	"S": "Sand",
	"W": "Water",
	"B": "Boundary",
	"K": "Rock",
	"G": "Green",
}
## Bottom to top. Rock, NPCs, and player carts sit above the ground layers.
const RENDER_LAYER_ORDER := ["R", "F", "C", "W", "S", "G", "K", "NPC", "CART"]
const LEGEND := {
	"F": "fairway",
	"C": "fringe",
	"R": "rough",
	"T": "tree",
	"S": "sand",
	"W": "water",
	"K": "rock",
	"G": "green",
	"P": "pink tee",
	"U": "purple tee",
	"B": "boundary",
}

static var pending_play_path: String = ""
static var pending_edit_path: String = ""
static var pending_npcs: Array = []


static func blank_hole(width: int, height: int, fill: String = "R") -> Dictionary:
	var safe_width := clampi(width, 4, MAX_WIDTH)
	var safe_height := clampi(height, 4, MAX_HEIGHT)
	var terrain := fill if TERRAIN.has(fill) else "R"
	var rows: Array = []
	var row := terrain.repeat(safe_width)
	for _y in range(safe_height):
		rows.append(row)
	return normalize_hole({
		"id": _new_id("hole"),
		"name": "Untitled Hole",
		"course": "Custom",
		"map": "Custom",
		"hole": 1,
		"par": 4,
		"width": safe_width,
		"height": safe_height,
		"cell_yards": 10,
		"coordinates": "x east, y south, origin at the north-west cell",
		"legend": LEGEND.duplicate(),
		"rows": rows,
		"tees": {"pink": [], "purple": []},
		"green_cells": [],
		"custom": true,
	})


static func normalize_hole(hole: Dictionary) -> Dictionary:
	var out := hole.duplicate(true)
	var rows: Array = []
	for row in out.get("rows", []):
		rows.append(str(row))
	var height := int(out.get("height", rows.size()))
	var width := int(out.get("width", 0))
	if width <= 0 and rows.size() > 0:
		width = str(rows[0]).length()
	if height <= 0:
		height = rows.size()
	while rows.size() < height:
		rows.append("R".repeat(maxi(width, 1)))
	if rows.size() > height:
		rows.resize(height)
	for y in range(rows.size()):
		var row := str(rows[y])
		if row.length() < width:
			row += "R".repeat(width - row.length())
		elif row.length() > width:
			row = row.substr(0, width)
		rows[y] = row
	out["rows"] = rows
	out["width"] = width
	out["height"] = height
	out["par"] = int(out.get("par", 4))
	out["hole"] = int(out.get("hole", 1))
	out["name"] = str(out.get("name", "Untitled Hole"))
	out["id"] = str(out.get("id", _new_id("hole")))
	out["course"] = str(out.get("course", "Custom"))
	out["map"] = str(out.get("map", "Custom"))
	out["cell_yards"] = int(out.get("cell_yards", 10))
	out["coordinates"] = str(out.get("coordinates", "x east, y south, origin at the north-west cell"))
	out["legend"] = LEGEND.duplicate()
	if typeof(out.get("npc_spawn_zone", [])) != TYPE_ARRAY:
		out["npc_spawn_zone"] = []
	if typeof(out.get("playtest_npcs", [])) != TYPE_ARRAY:
		out["playtest_npcs"] = []
	if out.has("hole_owner"):
		var owners: Array = []
		for row in out.get("hole_owner", []):
			var owner_row := str(row)
			if owner_row.length() < width:
				owner_row += "0".repeat(width - owner_row.length())
			elif owner_row.length() > width:
				owner_row = owner_row.substr(0, width)
			owners.append(owner_row)
		while owners.size() < height:
			owners.append("0".repeat(maxi(width, 1)))
		if owners.size() > height:
			owners.resize(height)
		out["hole_owner"] = owners
		out["active_hole"] = int(out.get("active_hole", out.get("hole", 1)))
	_sync_markers(out)
	return out


static func terrain_at(hole: Dictionary, cell: Vector2i) -> String:
	var rows: Array = hole.get("rows", [])
	if cell.y < 0 or cell.y >= rows.size():
		return "B"
	var row := str(rows[cell.y])
	if cell.x < 0 or cell.x >= row.length():
		return "B"
	return row.substr(cell.x, 1)


static func set_cell(hole: Dictionary, cell: Vector2i, terrain: String) -> bool:
	if not TERRAIN.has(terrain):
		return false
	var width := int(hole.get("width", 0))
	var height := int(hole.get("height", 0))
	if cell.x < 0 or cell.y < 0 or cell.x >= width or cell.y >= height:
		return false
	var rows: Array = hole["rows"]
	var row := str(rows[cell.y])
	var current := row.substr(cell.x, 1)
	if current == terrain:
		return false
	if terrain == "T" and current != "R" and current != "T":
		return false
	rows[cell.y] = row.substr(0, cell.x) + terrain + row.substr(cell.x + 1)
	hole["rows"] = rows
	_sync_markers(hole)
	return true


static func paint_brush(hole: Dictionary, center: Vector2i, terrain: String, brush_size: int) -> int:
	var size := clampi(brush_size, 1, 9)
	var radius := int((size - 1) / 2)
	var changed := 0
	for y in range(center.y - radius, center.y + radius + 1):
		for x in range(center.x - radius, center.x + radius + 1):
			if size % 2 == 0 and (x >= center.x + radius or y >= center.y + radius):
				continue
			if set_cell(hole, Vector2i(x, y), terrain):
				changed += 1
	return changed


static func paint_rect(hole: Dictionary, a: Vector2i, b: Vector2i, terrain: String) -> int:
	var changed := 0
	var min_x := mini(a.x, b.x)
	var max_x := maxi(a.x, b.x)
	var min_y := mini(a.y, b.y)
	var max_y := maxi(a.y, b.y)
	for y in range(min_y, max_y + 1):
		for x in range(min_x, max_x + 1):
			if set_cell(hole, Vector2i(x, y), terrain):
				changed += 1
	return changed


static func flood_fill(hole: Dictionary, start: Vector2i, terrain: String) -> int:
	var target := terrain_at(hole, start)
	if target == "B" and (start.x < 0 or start.y < 0 or start.x >= int(hole.get("width", 0)) or start.y >= int(hole.get("height", 0))):
		return 0
	if target == terrain or not TERRAIN.has(terrain):
		return 0
	var width := int(hole.get("width", 0))
	var height := int(hole.get("height", 0))
	var stack: Array = [start]
	var seen: Dictionary = {}
	var changed := 0
	while not stack.is_empty():
		var cell: Vector2i = stack.pop_back()
		var key := "%d,%d" % [cell.x, cell.y]
		if seen.has(key):
			continue
		seen[key] = true
		if cell.x < 0 or cell.y < 0 or cell.x >= width or cell.y >= height:
			continue
		if terrain_at(hole, cell) != target:
			continue
		if set_cell(hole, cell, terrain):
			changed += 1
		stack.append(Vector2i(cell.x + 1, cell.y))
		stack.append(Vector2i(cell.x - 1, cell.y))
		stack.append(Vector2i(cell.x, cell.y + 1))
		stack.append(Vector2i(cell.x, cell.y - 1))
	return changed


static func validate_hole(hole: Dictionary) -> Dictionary:
	var errors: Array = []
	var warnings: Array = []
	var normalized := normalize_hole(hole)
	var name := str(normalized.get("name", "")).strip_edges()
	if name == "":
		errors.append("Enter a hole name.")
	if int(normalized.get("par", 0)) < 1:
		errors.append("Par must be at least 1.")
	if int(normalized.get("hole", 0)) < 1:
		errors.append("Hole number must be at least 1.")
	var width := int(normalized.get("width", 0))
	var height := int(normalized.get("height", 0))
	if width < 4 or height < 4:
		errors.append("Grid must be at least 4 by 4.")
	var rows: Array = normalized.get("rows", [])
	if rows.size() != height:
		errors.append("Row count does not match the grid height.")
	for y in range(rows.size()):
		var row := str(rows[y])
		if row.length() != width:
			errors.append("Row %d does not match the grid width." % (y + 1))
			break
		for x in range(row.length()):
			if not TERRAIN.has(row.substr(x, 1)):
				errors.append("Unknown terrain '%s' at %d,%d." % [row.substr(x, 1), x, y])
				break
	var pink: Array = normalized.get("tees", {}).get("pink", [])
	var purple: Array = normalized.get("tees", {}).get("purple", [])
	var greens: Array = normalized.get("green_cells", [])
	if pink.is_empty():
		errors.append("Add at least one pink tee.")
	if greens.is_empty():
		errors.append("Add at least one green square.")
	if purple.is_empty():
		warnings.append("No purple tee. Over-par rounds will have nowhere to start from the purple tee.")
	if not _has_terrain(normalized, "F"):
		warnings.append("No fairway squares.")
	if pink.size() > 1:
		warnings.append("More than one pink tee. Play currently uses the first pink tee.")
	if purple.size() > 1:
		warnings.append("More than one purple tee. Play currently uses the first purple tee.")
	for tree_cell in _trees_off_rough(normalized):
		warnings.append("Tree at %d,%d is not on rough." % [tree_cell.x, tree_cell.y])
	return {
		"ok": errors.is_empty(),
		"errors": errors,
		"warnings": warnings,
		"hole": normalized,
	}


static func validate_course(course: Dictionary, holes_by_id: Dictionary) -> Dictionary:
	var errors: Array = []
	var warnings: Array = []
	var name := str(course.get("name", "")).strip_edges()
	if name == "":
		errors.append("Enter a course or map name.")
	var hole_ids: Array = course.get("holes", [])
	if hole_ids.is_empty():
		errors.append("Add at least one hole.")
	var kind := str(course.get("kind", "map"))
	if kind == "map" and hole_ids.size() != 6:
		warnings.append("Maps are usually 6 holes. This map has %d." % hole_ids.size())
	if kind == "course" and hole_ids.size() != 18:
		warnings.append("Courses are usually 18 holes. This course has %d." % hole_ids.size())
	var par_total := 0
	var seen: Dictionary = {}
	for i in range(hole_ids.size()):
		var hole_id := str(hole_ids[i])
		if seen.has(hole_id):
			warnings.append("Hole %s is listed more than once." % hole_id)
		seen[hole_id] = true
		if not holes_by_id.has(hole_id):
			errors.append("Missing hole %s." % hole_id)
			continue
		var hole: Dictionary = holes_by_id[hole_id]
		var check := validate_hole(hole)
		if not check["ok"]:
			errors.append("Hole %d (%s) is not playable." % [i + 1, hole.get("name", hole_id)])
		par_total += int(hole.get("par", 0))
		if int(hole.get("hole", 0)) != i + 1:
			warnings.append("Hole %s is numbered %d but sits in slot %d." % [hole.get("name", hole_id), int(hole.get("hole", 0)), i + 1])
	return {
		"ok": errors.is_empty(),
		"errors": errors,
		"warnings": warnings,
		"par_total": par_total,
		"hole_count": hole_ids.size(),
	}


static func hole_to_grid(hole: Dictionary) -> HgGridMap:
	var grid := HgGridMap.new()
	grid.apply_dict(normalize_hole(hole))
	return grid


static func load_hole_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var parsed = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	return normalize_hole(parsed)


static func save_hole_file(hole: Dictionary, path: String) -> bool:
	_ensure_holes_dir()
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(normalize_hole(hole), "\t"))
	return true


static func custom_hole_path(hole_id: String) -> String:
	return "%s/%s.json" % [HOLES_DIR, hole_id]


static func save_custom_hole(hole: Dictionary) -> bool:
	var normalized := normalize_hole(hole)
	normalized["custom"] = true
	return save_hole_file(normalized, custom_hole_path(str(normalized["id"])))


static func delete_custom_hole(hole_id: String) -> bool:
	var path := custom_hole_path(hole_id)
	if not FileAccess.file_exists(path):
		return false
	return DirAccess.remove_absolute(ProjectSettings.globalize_path(path)) == OK


static func list_custom_holes() -> Array:
	_ensure_holes_dir()
	var holes: Array = []
	var dir := DirAccess.open(HOLES_DIR)
	if dir == null:
		return holes
	dir.list_dir_begin()
	var file_name := dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.ends_with(".json"):
			var hole := load_hole_file("%s/%s" % [HOLES_DIR, file_name])
			if not hole.is_empty():
				hole["custom"] = true
				holes.append(hole)
		file_name = dir.get_next()
	dir.list_dir_end()
	holes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a.get("name", "")) < str(b.get("name", ""))
	)
	return holes


static func list_play_holes() -> Array:
	var holes: Array = []
	var official := load_hole_file(OFFICIAL_HOLE_PATH)
	if not official.is_empty():
		official["custom"] = false
		official["official"] = true
		official["path"] = OFFICIAL_HOLE_PATH
		holes.append(official)
	for hole in list_custom_holes():
		hole["path"] = custom_hole_path(str(hole.get("id", "")))
		hole["official"] = false
		holes.append(hole)
	return holes


static func duplicate_hole(source: Dictionary, new_name: String = "") -> Dictionary:
	var copy := normalize_hole(source)
	copy["id"] = _new_id("hole")
	copy["name"] = new_name if new_name.strip_edges() != "" else "%s copy" % str(source.get("name", "Hole"))
	copy["custom"] = true
	copy["official"] = false
	copy.erase("path")
	return copy


static func load_courses(path: String = COURSES_PATH) -> Array:
	if not FileAccess.file_exists(path):
		return []
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return []
	var parsed = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		return []
	var courses: Array = []
	for item in parsed.get("courses", []):
		if typeof(item) == TYPE_DICTIONARY:
			courses.append(normalize_course(item))
	return courses


static func save_courses(courses: Array, path: String = COURSES_PATH) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	var payload: Array = []
	for course in courses:
		payload.append(normalize_course(course))
	file.store_string(JSON.stringify({"courses": payload}, "\t"))
	return true


static func default_weather_profile() -> Dictionary:
	return {
		"mode": "deck",
		"deck": ["calm", "calm", "calm", "calm", "north", "south", "west", "east"],
		"independent": {
			"calm": 0.5,
			"north": 0.125,
			"south": 0.125,
			"west": 0.125,
			"east": 0.125,
		},
		"theme": "",
	}


static func theme_weather_profile(theme: String) -> Dictionary:
	var profile := default_weather_profile()
	profile["theme"] = theme
	match theme:
		"wetlands":
			profile["deck"] = ["calm", "calm", "calm", "south", "south", "west", "east", "north"]
			profile["independent"] = {"calm": 0.4, "north": 0.1, "south": 0.25, "west": 0.15, "east": 0.1}
		"dunes":
			profile["deck"] = ["calm", "calm", "west", "west", "east", "east", "north", "south"]
			profile["independent"] = {"calm": 0.25, "north": 0.15, "south": 0.15, "west": 0.25, "east": 0.2}
		"quarry":
			profile["deck"] = ["calm", "calm", "calm", "north", "north", "south", "west", "east"]
			profile["independent"] = {"calm": 0.35, "north": 0.25, "south": 0.15, "west": 0.15, "east": 0.1}
		"monsters":
			profile["deck"] = ["calm", "north", "north", "south", "south", "west", "east", "east"]
			profile["independent"] = {"calm": 0.15, "north": 0.25, "south": 0.2, "west": 0.2, "east": 0.2}
		_:
			profile["theme"] = "parkland" if theme == "" or theme == "parkland" else theme
	return profile


static func normalize_weather_profile(profile: Variant) -> Dictionary:
	var out := default_weather_profile()
	if typeof(profile) != TYPE_DICTIONARY:
		return out
	var source: Dictionary = profile
	var mode := str(source.get("mode", "deck"))
	out["mode"] = "independent" if mode == "independent" else "deck"
	out["theme"] = str(source.get("theme", ""))
	var deck: Array = []
	for card in source.get("deck", out["deck"]):
		var weather := str(card)
		if weather == "calm" or weather == "north" or weather == "south" or weather == "west" or weather == "east":
			deck.append(weather)
	if deck.is_empty():
		deck = out["deck"].duplicate()
	out["deck"] = deck
	var independent: Dictionary = out["independent"].duplicate()
	var raw_independent = source.get("independent", {})
	if typeof(raw_independent) == TYPE_DICTIONARY:
		for key in ["calm", "north", "south", "west", "east"]:
			if raw_independent.has(key):
				independent[key] = maxf(0.0, float(raw_independent[key]))
	out["independent"] = independent
	return out


static func draw_weather(profile: Dictionary, rng: HgRng) -> String:
	var normalized := normalize_weather_profile(profile)
	if str(normalized.get("mode", "deck")) == "independent":
		var table: Dictionary = normalized.get("independent", {})
		var total := 0.0
		for key in ["calm", "north", "south", "west", "east"]:
			total += float(table.get(key, 0.0))
		if total <= 0.0:
			return "calm"
		var roll := rng.randf() * total
		var cursor := 0.0
		for key in ["calm", "north", "south", "west", "east"]:
			var weight := float(table.get(key, 0.0))
			if weight <= 0.0:
				continue
			cursor += weight
			if roll <= cursor:
				return key
		return "calm"
	var deck: Array = normalized.get("deck", ["calm"])
	if deck.is_empty():
		return "calm"
	return str(deck[rng.randi_range(0, deck.size() - 1)])


static func normalize_course(course: Dictionary) -> Dictionary:
	var holes: Array = []
	for hole_id in course.get("holes", []):
		holes.append(str(hole_id))
	var out := {
		"id": str(course.get("id", _new_id("course"))),
		"name": str(course.get("name", "Untitled Map")),
		"kind": str(course.get("kind", "map")),
		"holes": holes,
		"custom": true,
		"weather_profile": normalize_weather_profile(course.get("weather_profile", default_weather_profile())),
	}
	if course.has("generator"):
		out["generator"] = course.get("generator")
	if course.has("theme"):
		out["theme"] = str(course.get("theme", ""))
	if course.has("board"):
		out["board"] = course.get("board")
	return out


static func blank_course(kind: String = "map") -> Dictionary:
	var course_kind := "course" if kind == "course" else "map"
	return {
		"id": _new_id("course"),
		"name": "Untitled Course" if course_kind == "course" else "Untitled Map",
		"kind": course_kind,
		"holes": [],
		"custom": true,
		"weather_profile": default_weather_profile(),
	}


static func course_par_total(course: Dictionary, holes_by_id: Dictionary) -> int:
	var total := 0
	for hole_id in course.get("holes", []):
		if holes_by_id.has(str(hole_id)):
			total += int(holes_by_id[str(hole_id)].get("par", 0))
	return total


static func holes_by_id() -> Dictionary:
	var table := {}
	for hole in list_play_holes():
		table[str(hole.get("id", ""))] = hole
	return table


static func upsert_course(course: Dictionary, path: String = COURSES_PATH) -> bool:
	var courses := load_courses(path)
	var normalized := normalize_course(course)
	var replaced := false
	for i in range(courses.size()):
		if str(courses[i].get("id", "")) == str(normalized.get("id", "")):
			courses[i] = normalized
			replaced = true
			break
	if not replaced:
		courses.append(normalized)
	return save_courses(courses, path)


static func delete_course(course_id: String, path: String = COURSES_PATH) -> bool:
	var kept: Array = []
	for course in load_courses(path):
		if str(course.get("id", "")) != course_id:
			kept.append(course)
	return save_courses(kept, path)


static func snapshot(hole: Dictionary) -> Dictionary:
	return hole.duplicate(true)


static func _sync_markers(hole: Dictionary) -> void:
	var pink: Array = []
	var purple: Array = []
	var greens: Array = []
	var rows: Array = hole.get("rows", [])
	for y in range(rows.size()):
		var row := str(rows[y])
		for x in range(row.length()):
			var terrain := row.substr(x, 1)
			if terrain == "P":
				pink.append([x, y])
			elif terrain == "U":
				purple.append([x, y])
			elif terrain == "G":
				greens.append([x, y])
	if hole.has("hole_owner"):
		var active := int(hole.get("active_hole", hole.get("hole", 1)))
		var owners: Array = hole.get("hole_owner", [])
		pink = _owned_markers(pink, owners, active)
		purple = _owned_markers(purple, owners, active)
		greens = _owned_markers(greens, owners, active)
	hole["tees"] = {"pink": pink, "purple": purple}
	hole["green_cells"] = greens


static func _owned_markers(markers: Array, owners: Array, active: int) -> Array:
	var kept: Array = []
	for marker in markers:
		var x := int(marker[0])
		var y := int(marker[1])
		if y < 0 or y >= owners.size():
			continue
		var row := str(owners[y])
		if x < 0 or x >= row.length():
			continue
		if _owner_code(row.substr(x, 1)) == active:
			kept.append(marker)
	return kept


static func _owner_code(code: String) -> int:
	if code >= "0" and code <= "9":
		return int(code)
	if code >= "A" and code <= "I":
		return 10 + (code.unicode_at(0) - "A".unicode_at(0))
	return 0


static func _trees_off_rough(hole: Dictionary) -> Array:
	var width := int(hole.get("width", 0))
	var height := int(hole.get("height", 0))
	var supported: Dictionary = {}
	var stack: Array = []
	for y in range(height):
		for x in range(width):
			var cell := Vector2i(x, y)
			if terrain_at(hole, cell) != "T":
				continue
			if _touches_rough(hole, cell):
				supported[cell] = true
				stack.append(cell)
	while not stack.is_empty():
		var cell: Vector2i = stack.pop_back()
		for oy in range(-1, 2):
			for ox in range(-1, 2):
				if ox == 0 and oy == 0:
					continue
				var next := cell + Vector2i(ox, oy)
				if supported.has(next) or terrain_at(hole, next) != "T":
					continue
				supported[next] = true
				stack.append(next)
	var off: Array = []
	for y in range(height):
		for x in range(width):
			var cell := Vector2i(x, y)
			if terrain_at(hole, cell) == "T" and not supported.has(cell):
				off.append(cell)
	return off


static func _touches_rough(hole: Dictionary, cell: Vector2i) -> bool:
	for oy in range(-1, 2):
		for ox in range(-1, 2):
			if ox == 0 and oy == 0:
				continue
			if terrain_at(hole, cell + Vector2i(ox, oy)) == "R":
				return true
	return false


static func _has_terrain(hole: Dictionary, terrain: String) -> bool:
	for row in hole.get("rows", []):
		if str(row).contains(terrain):
			return true
	return false


static func _ensure_holes_dir() -> void:
	if not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(HOLES_DIR)):
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(HOLES_DIR))


static func _new_id(prefix: String) -> String:
	return "%s_%d_%d" % [prefix, Time.get_unix_time_from_system(), Time.get_ticks_usec()]
