class_name HgGridMap
extends RefCounted

var id: String = ""
var hole_name: String = ""
var par: int = 4
var width: int = 0
var height: int = 0
var rows: PackedStringArray = PackedStringArray()
var pink_tees: Array = []
var purple_tees: Array = []
var green_cells: Array = []
var raw: Dictionary = {}
var npcs: Array = []
var npc_spawn_zone: Array = []
var carts: Array = []
var hole_owner: PackedStringArray = PackedStringArray()
var active_hole: int = 0


static func load_json(path: String) -> HgGridMap:
	var grid := HgGridMap.new()
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("Missing hole file: %s" % path)
		return grid
	var parsed = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Hole file is not an object: %s" % path)
		return grid
	grid.apply_dict(parsed)
	return grid


static func from_rows(p_rows: PackedStringArray, p_par: int = 4, p_green: Array = [], p_pink: Array = [], p_purple: Array = []) -> HgGridMap:
	var grid := HgGridMap.new()
	grid.rows = p_rows
	grid.height = p_rows.size()
	grid.width = p_rows[0].length() if p_rows.size() > 0 else 0
	grid.par = p_par
	grid.green_cells = p_green
	grid.pink_tees = p_pink
	grid.purple_tees = p_purple
	grid.id = "test"
	grid.hole_name = "Test Hole"
	return grid


func apply_dict(parsed: Dictionary) -> void:
	raw = parsed
	id = str(parsed.get("id", ""))
	hole_name = str(parsed.get("name", id))
	par = int(parsed.get("par", 4))
	width = int(parsed.get("width", 0))
	height = int(parsed.get("height", 0))
	rows = PackedStringArray()
	for row in parsed.get("rows", []):
		rows.append(str(row))
	if height == 0:
		height = rows.size()
	if width == 0 and rows.size() > 0:
		width = rows[0].length()
	var tees: Dictionary = parsed.get("tees", {})
	pink_tees = _cells(tees.get("pink", []))
	purple_tees = _cells(tees.get("purple", []))
	green_cells = _cells(parsed.get("green_cells", []))
	npc_spawn_zone = _cells(parsed.get("npc_spawn_zone", []))
	npcs = []
	carts = []
	hole_owner = PackedStringArray()
	for row in parsed.get("hole_owner", []):
		hole_owner.append(str(row))
	active_hole = int(parsed.get("active_hole", parsed.get("hole", 0)))
	if not hole_owner.is_empty() and active_hole > 0:
		var owned_green: Array = []
		for cell in green_cells:
			if owner_at(cell) == active_hole:
				owned_green.append(cell)
		green_cells = owned_green
		var owned_pink: Array = []
		for cell in pink_tees:
			if owner_at(cell) == active_hole:
				owned_pink.append(cell)
		if not owned_pink.is_empty():
			pink_tees = owned_pink
		var owned_purple: Array = []
		for cell in purple_tees:
			if owner_at(cell) == active_hole:
				owned_purple.append(cell)
		if not owned_purple.is_empty():
			purple_tees = owned_purple
	for item in parsed.get("playtest_npcs", []):
		if typeof(item) == TYPE_DICTIONARY:
			npcs.append({
				"kind": str(item.get("kind", "cart_girl")),
				"cell": Vector2i(int(item.get("x", 0)), int(item.get("y", 0))),
			})


func _cells(values: Array) -> Array:
	var out: Array = []
	for value in values:
		out.append(Vector2i(int(value[0]), int(value[1])))
	return out


func in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < width and cell.y < height


func terrain_at(cell: Vector2i) -> String:
	if not in_bounds(cell):
		return "B"
	return rows[cell.y].substr(cell.x, 1)


func is_current_green(cell: Vector2i) -> bool:
	return green_cells.has(cell)


func is_any_green(cell: Vector2i) -> bool:
	return terrain_at(cell) == "G"


func lie_kind(cell: Vector2i, config: HgRulesConfig) -> String:
	var terrain := terrain_at(cell)
	match terrain:
		"P", "U", "F", "C":
			return "smooth"
		"G":
			if is_current_green(cell):
				return "green"
			if bool(config.get_value("other_hole_green_is_smooth", true)):
				return "smooth"
			return "green"
		"R", "T":
			return "rough"
		"S":
			return "sand"
		_:
			return "blocked"


func is_field_lie(cell: Vector2i, config: HgRulesConfig) -> bool:
	var kind := lie_kind(cell, config)
	return kind == "smooth" or kind == "rough" or kind == "sand"


func is_tee(cell: Vector2i) -> bool:
	var terrain := terrain_at(cell)
	return terrain == "P" or terrain == "U"


func chebyshev(a: Vector2i, b: Vector2i) -> int:
	return max(absi(a.x - b.x), absi(a.y - b.y))


func direction_between(start: Vector2i, target: Vector2i) -> Vector2i:
	var dx := target.x - start.x
	var dy := target.y - start.y
	if dx == 0 and dy == 0:
		return Vector2i.ZERO
	if dx != 0 and dy != 0 and absi(dx) != absi(dy):
		return Vector2i.ZERO
	return Vector2i(signi(dx), signi(dy))


func left_of(direction: Vector2i) -> Vector2i:
	# Screen/map y grows south. Left of north (0,-1) is west (-1,0).
	return Vector2i(direction.y, -direction.x)


func right_of(direction: Vector2i) -> Vector2i:
	return Vector2i(-direction.y, direction.x)


func ray_cells(start: Vector2i, direction: Vector2i, steps: int) -> Array:
	var cells: Array = []
	var cursor := start
	for _i in range(steps):
		cursor += direction
		cells.append(cursor)
	return cells


func trajectory(start: Vector2i, target: Vector2i, shape_dir: Vector2i, shape_steps: int) -> Array:
	var direction := direction_between(start, target)
	var cells: Array = []
	if direction == Vector2i.ZERO:
		return cells
	cells.append_array(ray_cells(start, direction, chebyshev(start, target)))
	if shape_steps > 0:
		cells.append_array(ray_cells(target, shape_dir, shape_steps))
	return cells


func first_tree_on_path(path: Array) -> Vector2i:
	for cell in path:
		if in_bounds(cell) and terrain_at(cell) == "T":
			return cell
	return Vector2i(-1, -1)


func adjacent_to_current_green(cell: Vector2i, eight: bool) -> bool:
	for green in green_cells:
		var dx := absi(cell.x - green.x)
		var dy := absi(cell.y - green.y)
		if dx == 0 and dy == 0:
			continue
		if eight:
			if max(dx, dy) == 1:
				return true
		elif dx + dy == 1:
			return true
	return false


func npc_at(cell: Vector2i) -> Dictionary:
	for npc in npcs:
		if npc.get("cell", Vector2i(-1, -1)) == cell:
			return npc
	return {}


func has_npc(cell: Vector2i) -> bool:
	return not npc_at(cell).is_empty()


func cart_at(cell: Vector2i) -> Dictionary:
	for cart in carts:
		if cart.get("cell", Vector2i(-1, -1)) == cell:
			return cart
	return {}


func has_cart(cell: Vector2i) -> bool:
	return not cart_at(cell).is_empty()


func is_bounce_surface(cell: Vector2i) -> bool:
	if not in_bounds(cell):
		return false
	return terrain_at(cell) == "K" or has_npc(cell) or has_cart(cell)


func place_cart(owner: int, cell: Vector2i, color: Color) -> void:
	clear_cart_at(cell)
	carts.append({"owner": owner, "cell": cell, "color": color})


func clear_cart_at(cell: Vector2i) -> void:
	var kept: Array = []
	for cart in carts:
		if cart.get("cell", Vector2i(-1, -1)) != cell:
			kept.append(cart)
	carts = kept


func clear_carts() -> void:
	carts.clear()


func place_npc(kind: String, cell: Vector2i) -> void:
	clear_npc_at(cell)
	npcs.append({"kind": kind, "cell": cell})


func clear_npc_at(cell: Vector2i) -> void:
	var kept: Array = []
	for npc in npcs:
		if npc.get("cell", Vector2i(-1, -1)) != cell:
			kept.append(npc)
	npcs = kept


func clear_npcs() -> void:
	npcs.clear()


func owner_at(cell: Vector2i) -> int:
	if hole_owner.is_empty() or cell.y < 0 or cell.y >= hole_owner.size():
		return 0
	var row := hole_owner[cell.y]
	if cell.x < 0 or cell.x >= row.length():
		return 0
	var code := row.substr(cell.x, 1)
	if code < "0" or code > "9":
		if code >= "A" and code <= "I":
			return 10 + (code.unicode_at(0) - "A".unicode_at(0))
		return 0
	return int(code)


func crosses_other_hole(cell: Vector2i) -> bool:
	if hole_owner.is_empty() or active_hole <= 0:
		return false
	var owner := owner_at(cell)
	if owner <= 0 or owner == active_hole:
		return false
	return terrain_at(cell) != "G"


func can_fringe_putt(cell: Vector2i, config: HgRulesConfig) -> bool:
	var surfaces: Array = config.get_value("fringe_surfaces", ["F", "R", "C"])
	if terrain_at(cell) == "C" and adjacent_to_current_green(cell, str(config.get_value("fringe_adjacency", "eight")) == "eight"):
		return true
	if not surfaces.has(terrain_at(cell)):
		return false
	var eight := str(config.get_value("fringe_adjacency", "eight")) == "eight"
	return adjacent_to_current_green(cell, eight)
