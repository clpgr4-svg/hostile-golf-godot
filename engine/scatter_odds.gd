class_name HgScatterOdds
extends RefCounted

## Exact scatter landing odds. Each die is convolved; this is not a Monte Carlo sample.

static var _offset_cache: Dictionary = {}


static func tree_hit_chance(tree_dice: int) -> float:
	if tree_dice <= 0:
		return 0.0
	return 1.0 - pow(5.0 / 6.0, float(tree_dice))


static func face_steps(weather: String) -> Array:
	var ignored := HgDice.ignored_face_for_weather(weather)
	var steps: Array = []
	var blank_weight := 0.0
	for face in HgDice.SCATTER_FACES:
		if face == "blank" or (ignored != "" and face == ignored):
			blank_weight += 1.0 / 6.0
		else:
			steps.append({"delta": _face_delta(face), "p": 1.0 / 6.0})
	steps.append({"delta": Vector2i.ZERO, "p": blank_weight})
	return steps


static func offset_distribution(dice_count: int, weather: String) -> Dictionary:
	var cache_key := "%d|%s" % [dice_count, weather]
	if _offset_cache.has(cache_key):
		return _offset_cache[cache_key]
	var dist: Dictionary = {Vector2i.ZERO: 1.0}
	var steps := face_steps(weather)
	for _i in range(maxi(dice_count, 0)):
		var next: Dictionary = {}
		for key in dist.keys():
			var offset: Vector2i = key
			var probability: float = dist[key]
			for step in steps:
				var delta: Vector2i = step["delta"]
				var landed: Vector2i = offset + delta
				next[landed] = float(next.get(landed, 0.0)) + probability * float(step["p"])
		dist = next
	_offset_cache[cache_key] = dist
	return dist


static func chance_exact(dist: Dictionary) -> float:
	return float(dist.get(Vector2i.ZERO, 0.0))


static func chance_within(dist: Dictionary, radius: int) -> float:
	var total := 0.0
	for key in dist.keys():
		var offset: Vector2i = key
		if maxi(absi(offset.x), absi(offset.y)) <= radius:
			total += float(dist[key])
	return total


static func mean_offset(dist: Dictionary) -> Vector2:
	var mean_x := 0.0
	var mean_y := 0.0
	for key in dist.keys():
		var offset: Vector2i = key
		var probability: float = dist[key]
		mean_x += float(offset.x) * probability
		mean_y += float(offset.y) * probability
	return Vector2(mean_x, mean_y)


static func distribution_mass(dist: Dictionary) -> float:
	var total := 0.0
	for key in dist.keys():
		total += float(dist[key])
	return total


static func for_plan(plan: Dictionary, grid: HgGridMap, weather: String) -> Dictionary:
	var scatter_dice := int(plan.get("scatter_dice", 0))
	var tree_dice := int(plan.get("tree_dice", 0))
	var aim: Vector2i = plan.get("aim_point", Vector2i.ZERO)
	var tree_triggered := bool(plan.get("tree_triggered", false))
	var first_tree: Vector2i = plan.get("first_tree", Vector2i(-1, -1))
	var hit_chance := tree_hit_chance(tree_dice) if tree_triggered else 0.0
	var miss_chance := 1.0 - hit_chance
	var offsets := offset_distribution(scatter_dice, weather)

	var cells: Dictionary = {}
	var off_map := 0.0
	_accumulate(cells, offsets, aim, miss_chance, grid)
	if hit_chance > 0.0:
		_accumulate(cells, offsets, first_tree, hit_chance, grid)
	var bounce := _resolve_bounce_odds(cells, grid, weather, plan.get("shot_direction", Vector2i.ZERO))
	cells = bounce["cells"]
	var bounce_off_map := float(bounce.get("off_map", 0.0))

	var on_target := 0.0
	var within_1 := 0.0
	var green := 0.0
	var water_ob := 0.0
	var sand := 0.0
	var rough := 0.0
	var rock := 0.0
	var npc := 0.0
	var cart := 0.0
	var other := 0.0
	var peak := 0.0

	for key in offsets.keys():
		var offset: Vector2i = key
		var probability: float = offsets[key]
		var miss_cell: Vector2i = aim + offset
		on_target += probability * miss_chance * (1.0 if miss_cell == aim else 0.0)
		within_1 += probability * miss_chance * (1.0 if _chebyshev(miss_cell, aim) <= 1 else 0.0)
		if hit_chance > 0.0:
			var hit_cell: Vector2i = first_tree + offset
			on_target += probability * hit_chance * (1.0 if hit_cell == aim else 0.0)
			within_1 += probability * hit_chance * (1.0 if _chebyshev(hit_cell, aim) <= 1 else 0.0)

	for key in cells.keys():
		var cell: Vector2i = key
		var probability: float = cells[key]
		peak = maxf(peak, probability)
		var terrain := grid.terrain_at(cell)
		if grid.is_current_green(cell):
			green += probability
		elif terrain == "W" or terrain == "B":
			water_ob += probability
		elif terrain == "S":
			sand += probability
		elif terrain == "R" or terrain == "T":
			rough += probability
		elif grid.has_npc(cell):
			npc += probability
		elif grid.has_cart(cell):
			cart += probability
		elif terrain == "K":
			rock += probability
		else:
			other += probability

	# Off-map landings are stored separately because they have no grid square.
	for key in offsets.keys():
		var offset: Vector2i = key
		var probability: float = offsets[key]
		if not grid.in_bounds(aim + offset):
			off_map += probability * miss_chance
		if hit_chance > 0.0 and not grid.in_bounds(first_tree + offset):
			off_map += probability * hit_chance
	off_map += bounce_off_map
	water_ob += off_map

	return {
		"ok": true,
		"scatter_dice": scatter_dice,
		"tree_dice": tree_dice if tree_triggered else 0,
		"tree_hit_chance": hit_chance,
		"aim_point": aim,
		"first_tree": first_tree,
		"cells": cells,
		"off_map": off_map,
		"peak": peak,
		"summary": {
			"on_target": on_target,
			"within_1": within_1,
			"green": green,
			"water_ob": water_ob,
			"sand": sand,
			"rough": rough,
			"rock": rock,
			"npc": npc,
			"cart": cart,
			"other": other,
		},
	}


static func _resolve_bounce_odds(cells: Dictionary, grid: HgGridMap, weather: String, shot_direction: Vector2i) -> Dictionary:
	var settled: Dictionary = {}
	var pending: Dictionary = {}
	var off_map := 0.0
	for key in cells.keys():
		var cell: Vector2i = key
		if grid.is_bounce_surface(cell):
			pending[cell] = float(cells[key])
		else:
			settled[cell] = float(cells[key])
	var faces := ["blank", "blank", "N", "S", "E", "W"]
	var ignored := HgDice.ignored_face_for_weather(weather)
	var guard := 0
	while not pending.is_empty() and guard < 64:
		guard += 1
		var next_pending: Dictionary = {}
		for key in pending.keys():
			var cell: Vector2i = key
			var probability := float(pending[key])
			for face in faces:
				var direction := shot_direction
				if face != "blank" and face != ignored:
					direction = _face_delta(face)
				var dest: Vector2i = cell + direction * 3
				var share := probability / 6.0
				if not grid.in_bounds(dest):
					off_map += share
				elif grid.is_bounce_surface(dest):
					next_pending[dest] = float(next_pending.get(dest, 0.0)) + share
				else:
					settled[dest] = float(settled.get(dest, 0.0)) + share
		pending = next_pending
	for key in pending.keys():
		var cell: Vector2i = key
		settled[cell] = float(settled.get(cell, 0.0)) + float(pending[key])
	return {"cells": settled, "off_map": off_map}


static func _accumulate(cells: Dictionary, offsets: Dictionary, origin: Vector2i, weight: float, grid: HgGridMap) -> void:
	if weight <= 0.0:
		return
	for key in offsets.keys():
		var offset: Vector2i = key
		var cell: Vector2i = origin + offset
		if not grid.in_bounds(cell):
			continue
		cells[cell] = float(cells.get(cell, 0.0)) + float(offsets[key]) * weight


static func _face_delta(face: String) -> Vector2i:
	match face:
		"N":
			return Vector2i(0, -1)
		"S":
			return Vector2i(0, 1)
		"E":
			return Vector2i(1, 0)
		"W":
			return Vector2i(-1, 0)
		_:
			return Vector2i.ZERO


static func _chebyshev(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))
