class_name HgPlayerCarts
extends RefCounted

## Per-player golf carts. Parking defaults are assumptions Phil can change.

const PARK_TERRAIN := ["F", "C", "R", "S", "K"]
const COLORS := [
	Color(0.95, 0.45, 0.70),
	Color(0.25, 0.55, 0.95),
	Color(0.95, 0.82, 0.20),
	Color(0.20, 0.75, 0.45),
	Color(0.85, 0.40, 0.20),
	Color(0.70, 0.40, 0.90),
	Color(0.20, 0.80, 0.85),
	Color(0.90, 0.90, 0.90),
]


static func enabled(config: HgRulesConfig, player_count: int) -> bool:
	var value = config.get_value("player_carts_enabled", "auto")
	if typeof(value) == TYPE_STRING:
		var text := str(value).strip_edges().to_lower()
		if text == "auto" or text == "":
			return player_count > 1
		if text == "true" or text == "1" or text == "yes":
			return true
		if text == "false" or text == "0" or text == "no":
			return false
	return bool(value)


static func color_for(owner: int) -> Color:
	if owner < 0:
		return COLORS[0]
	return COLORS[owner % COLORS.size()]


static func flag_cell(grid: HgGridMap, ball: Vector2i) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_dist := 9999
	for green in grid.green_cells:
		var cell: Vector2i = green
		var dist := grid.chebyshev(ball, cell)
		if best.x < 0 or dist < best_dist or (dist == best_dist and (cell.y < best.y or (cell.y == best.y and cell.x < best.x))):
			best = cell
			best_dist = dist
	return best


static func behind_cell(grid: HgGridMap, ball: Vector2i) -> Vector2i:
	var flag := flag_cell(grid, ball)
	if flag.x < 0:
		return ball
	var step := Vector2i(-signi(flag.x - ball.x), -signi(flag.y - ball.y))
	if step == Vector2i.ZERO:
		return ball
	return ball + step


static func valid_park(grid: HgGridMap, cell: Vector2i, occupied: Array) -> bool:
	if not grid.in_bounds(cell):
		return false
	if occupied.has(cell):
		return false
	if grid.has_npc(cell) or grid.has_cart(cell):
		return false
	if grid.is_tee(cell) or grid.is_current_green(cell) or grid.is_any_green(cell):
		return false
	return PARK_TERRAIN.has(grid.terrain_at(cell))


static func park_cell(grid: HgGridMap, ball: Vector2i, occupied: Array) -> Vector2i:
	var preferred := behind_cell(grid, ball)
	var on_green := grid.is_current_green(ball) or grid.is_any_green(ball)
	if on_green:
		preferred = Vector2i(-1, -1)
	var best := Vector2i(-1, -1)
	var best_dist := 9999
	var best_preferred := false
	for y in range(grid.height):
		for x in range(grid.width):
			var cell := Vector2i(x, y)
			if not valid_park(grid, cell, occupied):
				continue
			var dist := grid.chebyshev(ball, cell)
			var is_preferred := cell == preferred
			var better := best.x < 0 or dist < best_dist
			if not better and dist == best_dist:
				if is_preferred and not best_preferred:
					better = true
				elif is_preferred == best_preferred and (cell.y < best.y or (cell.y == best.y and cell.x < best.x)):
					better = true
			if better:
				best = cell
				best_dist = dist
				best_preferred = is_preferred
	return best


static func park_all(grid: HgGridMap, players: Array) -> void:
	grid.clear_carts()
	var occupied: Array = []
	for player in players:
		occupied.append(player.get("ball", Vector2i(-1, -1)))
	for npc in grid.npcs:
		occupied.append(npc.get("cell", Vector2i(-1, -1)))
	for i in range(players.size()):
		var ball: Vector2i = players[i].get("ball", Vector2i(-1, -1))
		var cell := park_cell(grid, ball, occupied)
		if cell.x < 0:
			continue
		grid.place_cart(i, cell, color_for(i))
		occupied.append(cell)
