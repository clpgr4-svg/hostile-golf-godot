class_name HgHoleGenerator
extends RefCounted

## Seeded 8-step hole synthesis. Output is a normal HgMapBuilder hole dictionary.

const PRESETS_PATH := "res://data/course_gen_presets.json"
const DIRS := [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
]
const LAYER_RANK := {"R": 0, "F": 1, "C": 2, "W": 3, "S": 4, "G": 5, "K": 6}

static var _presets: Dictionary = {}


static func presets() -> Dictionary:
	if _presets.is_empty():
		var file := FileAccess.open(PRESETS_PATH, FileAccess.READ)
		if file != null:
			var parsed = JSON.parse_string(file.get_as_text())
			if typeof(parsed) == TYPE_DICTIONARY:
				_presets = parsed
	return _presets


static func generate(options: Dictionary = {}) -> Dictionary:
	var seed_value := int(options.get("seed", 1))
	var rng := HgRng.new(seed_value)
	var tier := clampi(int(options.get("tier", 3)), 1, 5)
	var theme := str(options.get("theme", "parkland"))
	var par := int(options.get("par", 0))
	if par < 3 or par > 5:
		par = _choose_par(rng, tier)
	var archetype := str(options.get("archetype", "auto"))
	if archetype == "" or archetype == "auto":
		archetype = _choose_archetype(rng, par, tier, theme)
	var packed := bool(options.get("packed", false))
	var hole := _synthesize(rng, par, archetype, tier, theme, packed, options)
	var attempt := 0
	while attempt < 7 and not _structurally_ok(hole):
		attempt += 1
		rng = HgRng.new(HgCourseSeed.child_seed(seed_value, int(options.get("hole_index", 1)), attempt))
		hole = _synthesize(rng, par, archetype, tier, theme, packed, options)
	hole["generator"] = {
		"version": HgCourseSeed.VERSION,
		"seed": str(options.get("seed_text", "")),
		"hole_seed": seed_value,
		"attempt": attempt,
		"archetype": archetype,
		"tier": tier,
		"theme": theme,
	}
	hole["archetype"] = archetype
	return HgMapBuilder.normalize_hole(hole)


static func _synthesize(rng: HgRng, par: int, archetype: String, tier: int, theme: String, packed: bool, options: Dictionary) -> Dictionary:
	var table: Dictionary = presets()
	var par_info: Dictionary = table.get("pars", {}).get(str(par), {})
	var tier_info: Dictionary = table.get("tiers", {}).get(str(tier), {})
	var theme_info: Dictionary = table.get("themes", {}).get(theme, {})
	var grid_size: Array = par_info.get("pack" if packed else "grid", [36, 24])
	var width := int(grid_size[0])
	var height := int(grid_size[1])
	var pink_span: Array = par_info.get("pink", [32, 40])
	var length := rng.randi_range(int(pink_span[0]), int(pink_span[1]))
	if packed:
		length = mini(length, width - 8)
	var fairway_span: Array = tier_info.get("fairway_width", [6, 8])
	var fairway_width := rng.randi_range(int(fairway_span[0]), int(fairway_span[1]))
	fairway_width = maxi(3, int(round(float(fairway_width) * float(theme_info.get("fairway", 1.0)))))
	var green_span: Array = tier_info.get("green_size", [18, 24])
	var green_target := rng.randi_range(int(green_span[0]), int(green_span[1]))

	var cells := _blank(width, height, "R")
	var pink := Vector2i(3, int(height / 2))
	var path := _control_path(rng, archetype, pink, length, width, height)
	var green_center: Vector2i = path[path.size() - 1]
	_paint_fairway(cells, path, fairway_width, rng, archetype)
	var green_cells := _paint_green(cells, green_center, green_target, path, rng)
	_paint_fringe(cells, green_cells, rng)
	_paint_hazards(cells, path, green_cells, pink, rng, tier_info, theme_info, archetype, par)
	_fill_and_border(cells)
	_place_tees(cells, pink, path, length, float(tier_info.get("tee_separation", 0.22)), rng)
	var rows := _rows_from_cells(cells, width, height)
	var hole := {
		"id": str(options.get("id", "gen_%d" % seed_from_rng_hint(rng, pink))),
		"name": str(options.get("name", "Generated Hole")),
		"course": str(options.get("course", "Generated")),
		"map": str(options.get("course", "Generated")),
		"hole": int(options.get("hole_index", 1)),
		"par": par,
		"width": width,
		"height": height,
		"cell_yards": 10,
		"rows": rows,
		"custom": true,
		"npc_spawn_zone": [],
	}
	hole = HgMapBuilder.normalize_hole(hole)
	hole["npc_spawn_zone"] = _spawn_zone(hole)
	hole["length"] = length
	return hole


static func seed_from_rng_hint(rng: HgRng, pink: Vector2i) -> int:
	return absi(rng.seed_value) + pink.x + pink.y


static func _choose_par(rng: HgRng, tier: int) -> int:
	var roll := rng.randi_range(1, 10)
	if tier <= 2:
		if roll <= 3:
			return 3
		if roll <= 8:
			return 4
		return 5
	if roll <= 2:
		return 3
	if roll <= 7:
		return 4
	return 5


static func _choose_archetype(rng: HgRng, par: int, tier: int, theme: String) -> String:
	var pool: Array = ["straight", "dogleg_left", "dogleg_right"]
	if par >= 4:
		pool.append("cape")
	if par == 5:
		pool.append("double_dogleg")
	if par == 3 or (par == 4 and tier >= 4):
		pool.append("island")
	if tier <= 1:
		pool = ["straight", "dogleg_left", "dogleg_right"]
	if theme == "wetlands" and par >= 3:
		pool.append("cape")
		if par == 3:
			pool.append("island")
	return str(pool[rng.randi_range(0, pool.size() - 1)])


static func _control_path(rng: HgRng, archetype: String, pink: Vector2i, length: int, width: int, height: int) -> Array:
	var path: Array = [pink]
	var cursor := pink
	var remaining := length
	match archetype:
		"dogleg_left":
			var first := int(remaining * 0.55)
			cursor = _walk(path, cursor, Vector2i(1, 0), first, width, height)
			remaining -= first
			cursor = _walk(path, cursor, Vector2i(1, -1), remaining, width, height)
		"dogleg_right":
			var first_r := int(remaining * 0.55)
			cursor = _walk(path, cursor, Vector2i(1, 0), first_r, width, height)
			remaining -= first_r
			cursor = _walk(path, cursor, Vector2i(1, 1), remaining, width, height)
		"double_dogleg":
			var leg := int(remaining / 3)
			cursor = _walk(path, cursor, Vector2i(1, 0), leg, width, height)
			cursor = _walk(path, cursor, Vector2i(1, -1), leg, width, height)
			cursor = _walk(path, cursor, Vector2i(1, 1), remaining - leg * 2, width, height)
		"cape":
			var bend := int(remaining * 0.4)
			cursor = _walk(path, cursor, Vector2i(1, 1), bend, width, height)
			cursor = _walk(path, cursor, Vector2i(1, -1), remaining - bend, width, height)
		_:
			var jog := 0
			if archetype != "island" and rng.randi_range(0, 2) == 0:
				jog = rng.randi_range(-1, 1)
			cursor = _walk(path, cursor, Vector2i(1, jog), remaining, width, height)
	if path.size() < 2:
		path.append(Vector2i(mini(width - 4, pink.x + length), pink.y))
	return path


static func _walk(path: Array, start: Vector2i, direction: Vector2i, steps: int, width: int, height: int) -> Vector2i:
	var cursor := start
	for _i in range(maxi(1, steps)):
		var next := cursor + direction
		next.x = clampi(next.x, 2, width - 3)
		next.y = clampi(next.y, 2, height - 3)
		if next == cursor:
			break
		cursor = next
		path.append(cursor)
	return cursor


static func _paint_fairway(cells: Dictionary, path: Array, fairway_width: int, rng: HgRng, archetype: String) -> void:
	var radius := maxi(1, int(fairway_width / 2))
	for i in range(path.size()):
		var center: Vector2i = path[i]
		var local_radius := radius
		if i > 8 and i < path.size() - 6 and rng.randi_range(0, 4) == 0:
			local_radius += 1
		if i >= 22 and i <= 30:
			local_radius += 1
		if archetype == "cape" and i > int(path.size() * 0.35) and i < int(path.size() * 0.55):
			continue
		_stamp(cells, center, local_radius, "F")
	if archetype == "cape":
		var land: Vector2i = path[mini(path.size() - 1, int(path.size() * 0.7))]
		_stamp(cells, land + Vector2i(0, 3), radius, "F")


static func _paint_green(cells: Dictionary, center: Vector2i, target: int, path: Array, rng: HgRng) -> Array:
	var approach := Vector2i(1, 0)
	if path.size() >= 2:
		var prev: Vector2i = path[path.size() - 2]
		approach = center - prev
		if approach == Vector2i.ZERO:
			approach = Vector2i(1, 0)
	var greens: Array = []
	var radius_x := 3 if target >= 22 else 2
	var radius_y := 2 if target < 24 else 3
	if absi(approach.x) >= absi(approach.y):
		var swap := radius_x
		radius_x = radius_y
		radius_y = swap
	for y in range(center.y - radius_y - 1, center.y + radius_y + 2):
		for x in range(center.x - radius_x - 1, center.x + radius_x + 2):
			var cell := Vector2i(x, y)
			if not cells.has(cell):
				continue
			var dx := absi(x - center.x)
			var dy := absi(y - center.y)
			if dx * dx * 2 + dy * dy * 2 <= radius_x * radius_x * 2 + radius_y * radius_y * 2 + rng.randi_range(0, 1):
				_paint(cells, cell, "G")
				greens.append(cell)
	if greens.is_empty():
		_paint(cells, center, "G")
		greens.append(center)
	while greens.size() < mini(target, 16):
		var grow: Vector2i = greens[rng.randi_range(0, greens.size() - 1)]
		var next: Vector2i = grow + DIRS[rng.randi_range(0, DIRS.size() - 1)]
		if cells.has(next) and not greens.has(next):
			_paint(cells, next, "G")
			greens.append(next)
	while greens.size() > target and greens.size() > 8:
		var drop: Vector2i = greens.pop_back()
		if drop != center:
			cells[drop] = "C"
		else:
			greens.push_front(drop)
			break
	return greens


static func _paint_fringe(cells: Dictionary, green_cells: Array, rng: HgRng) -> void:
	var ring := 2 if rng.randi_range(0, 1) == 1 else 1
	for green in green_cells:
		for oy in range(-ring, ring + 1):
			for ox in range(-ring, ring + 1):
				if ox == 0 and oy == 0:
					continue
				var cell: Vector2i = green + Vector2i(ox, oy)
				if not cells.has(cell):
					continue
				var terrain := str(cells[cell])
				if terrain == "G" or terrain == "B":
					continue
				if maxi(absi(ox), absi(oy)) == 1 or terrain == "F" or terrain == "R":
					if terrain != "G":
						_paint(cells, cell, "C")


static func _paint_hazards(cells: Dictionary, path: Array, green_cells: Array, pink: Vector2i, rng: HgRng, tier_info: Dictionary, theme_info: Dictionary, archetype: String, par: int) -> void:
	var bunker_span: Array = tier_info.get("bunker_count", [1, 3])
	var bunkers := rng.randi_range(int(bunker_span[0]), int(bunker_span[1]))
	bunkers = maxi(1, int(round(float(bunkers) * float(theme_info.get("bunkers", 1.0)))))
	var green_center: Vector2i = path[path.size() - 1]
	for i in range(bunkers):
		var anchor: Vector2i = green_center + DIRS[i % DIRS.size()] * 3
		if i >= 2 and path.size() > 20:
			anchor = path[mini(path.size() - 1, 24 + i)]
			anchor += Vector2i(0, 3 if i % 2 == 0 else -3)
		_blob(cells, anchor, rng.randi_range(3, 7), "S", rng)
	var water_chance := float(tier_info.get("water_chance", 0.3)) * float(theme_info.get("water", 1.0))
	if archetype == "island" or archetype == "cape" or rng.randf() < water_chance:
		if archetype == "island":
			_island_moat(cells, green_cells)
		elif archetype == "cape":
			var mid: Vector2i = path[int(path.size() / 2)]
			_blob(cells, mid + Vector2i(0, -4), 10, "W", rng)
		elif par >= 4 and path.size() > 28:
			_creek(cells, path[int(path.size() * 0.55)], rng)
		else:
			_blob(cells, green_center + Vector2i(-4, 3), 8, "W", rng)
	var tree_density := float(tier_info.get("tree_density", 0.3)) * float(theme_info.get("trees", 1.0))
	_paint_trees(cells, path, tree_density, rng)
	if rng.randf() < float(tier_info.get("rock_path_chance", 0.2)) * float(theme_info.get("rock", 1.0)):
		_paint_rock(cells, pink, path, rng)


static func _island_moat(cells: Dictionary, green_cells: Array) -> void:
	for green in green_cells:
		for oy in range(-3, 4):
			for ox in range(-3, 4):
				var cell: Vector2i = green + Vector2i(ox, oy)
				if not cells.has(cell):
					continue
				if str(cells[cell]) == "G":
					continue
				if maxi(absi(ox), absi(oy)) >= 2:
					_paint(cells, cell, "W")
	for green in green_cells:
		for oy in range(-1, 2):
			for ox in range(-1, 2):
				var cell: Vector2i = green + Vector2i(ox, oy)
				if cells.has(cell) and str(cells[cell]) != "G" and str(cells[cell]) != "W":
					_paint(cells, cell, "C")


static func _creek(cells: Dictionary, center: Vector2i, rng: HgRng) -> void:
	var y := center.y - 6
	while y <= center.y + 6:
		for x in range(center.x - 1, center.x + 2):
			var cell := Vector2i(x + rng.randi_range(-1, 1), y)
			if cells.has(cell) and str(cells[cell]) != "G" and str(cells[cell]) != "P" and str(cells[cell]) != "U":
				_paint(cells, cell, "W")
		y += 1


static func _paint_trees(cells: Dictionary, path: Array, density: float, rng: HgRng) -> void:
	var keys: Array = cells.keys()
	for cell in keys:
		if str(cells[cell]) != "R":
			continue
		var near_path := false
		for point in path:
			if maxi(absi(cell.x - point.x), absi(cell.y - point.y)) <= 8:
				near_path = true
				break
		if not near_path:
			continue
		if rng.randf() < density * 0.08:
			cells[cell] = "T"
	# Keep a rough neighbor so tree clusters stay legal.
	for cell in cells.keys():
		if str(cells[cell]) != "T":
			continue
		var supported := false
		for direction in DIRS:
			var neighbor: Vector2i = cell + direction
			if cells.has(neighbor) and str(cells[neighbor]) == "R":
				supported = true
				break
		if not supported:
			cells[cell] = "R"


static func _paint_rock(cells: Dictionary, pink: Vector2i, path: Array, rng: HgRng) -> void:
	var start := pink + Vector2i(2, 4 if rng.randi_range(0, 1) == 0 else -4)
	var length := rng.randi_range(4, 10)
	var cursor := start
	for _i in range(length):
		if cells.has(cursor) and str(cells[cursor]) != "G" and str(cells[cursor]) != "W":
			_paint(cells, cursor, "K")
		cursor += Vector2i(1, 0)
	if path.size() > 12:
		var side: Vector2i = path[12] + Vector2i(0, 5)
		for _j in range(rng.randi_range(4, 8)):
			if cells.has(side) and str(cells[side]) != "G":
				_paint(cells, side, "K")
			side += Vector2i(0, 1)


static func _place_tees(cells: Dictionary, pink: Vector2i, path: Array, length: int, separation: float, rng: HgRng) -> void:
	_force(cells, pink, "P")
	var closer := clampi(int(round(float(length) * separation)), 3, 10)
	var purple := pink
	if path.size() > closer:
		purple = path[closer]
	else:
		purple = pink + Vector2i(closer, 0)
	if purple == pink:
		purple = pink + Vector2i(3, 0)
	if rng.randi_range(0, 2) == 0:
		purple += Vector2i(0, rng.randi_range(-1, 1))
	if not cells.has(purple) or str(cells[purple]) == "B" or str(cells[purple]) == "W" or str(cells[purple]) == "G":
		purple = pink + Vector2i(closer, 0)
	_force(cells, purple, "U")


static func _spawn_zone(hole: Dictionary) -> Array:
	var zone: Array = []
	var width := int(hole.get("width", 0))
	var height := int(hole.get("height", 0))
	var tees: Array = []
	for cell in hole.get("tees", {}).get("pink", []):
		tees.append(Vector2i(int(cell[0]), int(cell[1])))
	for cell in hole.get("tees", {}).get("purple", []):
		tees.append(Vector2i(int(cell[0]), int(cell[1])))
	var greens: Array = []
	for cell in hole.get("green_cells", []):
		greens.append(Vector2i(int(cell[0]), int(cell[1])))
	for y in range(1, height - 1):
		for x in range(1, width - 1):
			var cell := Vector2i(x, y)
			var terrain := HgMapBuilder.terrain_at(hole, cell)
			if terrain != "F" and terrain != "R" and terrain != "K":
				continue
			if _near_any(cell, tees, 4) or _near_any(cell, greens, 4):
				continue
			if x <= 1 or y <= 1 or x >= width - 2 or y >= height - 2:
				continue
			zone.append([x, y])
	if zone.size() > 48:
		var trimmed: Array = []
		var step := maxi(1, int(zone.size() / 36))
		for i in range(0, zone.size(), step):
			trimmed.append(zone[i])
			if trimmed.size() >= 36:
				break
		zone = trimmed
	return zone


static func _near_any(cell: Vector2i, points: Array, distance: int) -> bool:
	for point in points:
		if maxi(absi(cell.x - point.x), absi(cell.y - point.y)) < distance:
			return true
	return false


static func _structurally_ok(hole: Dictionary) -> bool:
	var check := HgMapBuilder.validate_hole(hole)
	if not check.get("ok", false):
		return false
	for warning in check.get("warnings", []):
		if str(warning).contains("not on rough"):
			return false
	var greens: Array = hole.get("green_cells", [])
	return greens.size() >= 8


static func _blank(width: int, height: int, fill: String) -> Dictionary:
	var cells := {}
	for y in range(height):
		for x in range(width):
			cells[Vector2i(x, y)] = fill
	return cells


static func _stamp(cells: Dictionary, center: Vector2i, radius: int, terrain: String) -> void:
	for y in range(center.y - radius, center.y + radius + 1):
		for x in range(center.x - radius, center.x + radius + 1):
			var cell := Vector2i(x, y)
			if cells.has(cell) and maxi(absi(x - center.x), absi(y - center.y)) <= radius:
				_paint(cells, cell, terrain)


static func _blob(cells: Dictionary, center: Vector2i, size: int, terrain: String, rng: HgRng) -> void:
	var frontier: Array = [center]
	var painted := 0
	while not frontier.is_empty() and painted < size:
		var cell: Vector2i = frontier.pop_back()
		if not cells.has(cell):
			continue
		var current := str(cells[cell])
		if current == "G" or current == "P" or current == "U" or current == "B":
			continue
		_paint(cells, cell, terrain)
		painted += 1
		var direction: Vector2i = DIRS[rng.randi_range(0, DIRS.size() - 1)]
		frontier.append(cell + direction)
		if rng.randi_range(0, 1) == 0:
			frontier.append(cell + DIRS[rng.randi_range(0, 3)])


static func _paint(cells: Dictionary, cell: Vector2i, terrain: String) -> void:
	if not cells.has(cell):
		return
	var current := str(cells[cell])
	if current == "B" or current == "P" or current == "U":
		return
	if terrain == "T" and current != "R":
		return
	var current_rank := int(LAYER_RANK.get(current, 0))
	var next_rank := int(LAYER_RANK.get(terrain, 0))
	if current == "T":
		current_rank = 0
	if next_rank >= current_rank or terrain == "C" and current == "F":
		cells[cell] = terrain


static func _force(cells: Dictionary, cell: Vector2i, terrain: String) -> void:
	if cells.has(cell):
		cells[cell] = terrain


static func _fill_and_border(cells: Dictionary) -> void:
	var max_x := 0
	var max_y := 0
	for cell in cells.keys():
		max_x = maxi(max_x, cell.x)
		max_y = maxi(max_y, cell.y)
	for y in range(max_y + 1):
		for x in range(max_x + 1):
			var cell := Vector2i(x, y)
			if x == 0 or y == 0 or x == max_x or y == max_y:
				cells[cell] = "B"
			elif str(cells[cell]) == "":
				cells[cell] = "R"


static func _rows_from_cells(cells: Dictionary, width: int, height: int) -> Array:
	var rows: Array = []
	for y in range(height):
		var row := ""
		for x in range(width):
			row += str(cells.get(Vector2i(x, y), "R"))
		rows.append(row)
	return rows
