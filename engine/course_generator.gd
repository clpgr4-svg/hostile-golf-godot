class_name HgCourseGenerator
extends RefCounted

## Builds 9-hole, 18-hole, and custom courses on one shared board.


static func generate(options: Dictionary = {}) -> Dictionary:
	var parsed := _resolve_options(options)
	if not parsed.get("ok", false):
		return parsed
	var hole_count := int(parsed.get("hole_count", 18))
	var master := int(parsed.get("master", 1))
	var tier := int(parsed.get("tier", 3))
	var theme := str(parsed.get("theme", "parkland"))
	var seed_text := str(parsed.get("seed", ""))
	var attempts: Array = parsed.get("attempts", [])
	while attempts.size() < hole_count:
		attempts.append(0)
	var specs := _hole_specs(hole_count, master, tier, theme, options)
	var holes: Array = []
	for i in range(hole_count):
		var spec: Dictionary = specs[i]
		var hole_seed := HgCourseSeed.child_seed(master, i + 1, int(attempts[i]))
		var hole := HgHoleGenerator.generate({
			"seed": hole_seed,
			"seed_text": seed_text,
			"tier": tier,
			"theme": theme,
			"par": int(spec.get("par", 4)),
			"archetype": str(spec.get("archetype", "straight")),
			"packed": hole_count > 1,
			"hole_index": i + 1,
			"id": "gen_%s_%d" % [seed_text.replace("-", "_").to_lower(), i + 1],
			"name": "Hole %d" % (i + 1),
			"course": str(options.get("name", "Generated Course")),
		})
		if bool(options.get("qc", true)):
			var checked: Dictionary = HgHoleQc.review(hole, {
				"tier": tier,
				"theme": theme,
				"master": master,
				"hole_index": i + 1,
				"attempt": int(attempts[i]),
				"sims": int(options.get("sims", 4)),
				"seed_text": seed_text,
				"par": int(spec.get("par", 4)),
				"archetype": str(spec.get("archetype", "straight")),
				"packed": hole_count > 1,
				"id": str(hole.get("id", "")),
				"name": str(hole.get("name", "")),
				"course": str(hole.get("course", "")),
			})
			hole = checked.get("hole", hole)
			attempts[i] = int(checked.get("attempt", attempts[i]))
		hole["weather_profile"] = HgMapBuilder.theme_weather_profile(theme)
		holes.append(hole)
	var board := _pack_board(holes)
	var course := HgMapBuilder.blank_course("course" if hole_count >= 18 else "map")
	course["id"] = "course_%s" % seed_text.replace("-", "_").to_lower()
	course["name"] = str(options.get("name", "Generated %d" % hole_count))
	course["kind"] = "course" if hole_count >= 18 else "map"
	course["theme"] = theme
	course["weather_profile"] = HgMapBuilder.theme_weather_profile(theme)
	course["generator"] = {
		"version": HgCourseSeed.VERSION,
		"seed": seed_text,
		"tier": tier,
		"theme": theme,
		"attempts": attempts,
	}
	var hole_ids: Array = []
	for hole in holes:
		hole_ids.append(str(hole.get("id", "")))
	course["holes"] = hole_ids
	course["board"] = board
	return {
		"ok": true,
		"seed": seed_text,
		"course": course,
		"holes": holes,
		"board": board,
		"par_total": _par_total(holes),
	}


static func reroll_hole(course_result: Dictionary, hole_index: int, options: Dictionary = {}) -> Dictionary:
	var course: Dictionary = course_result.get("course", {})
	var generator: Dictionary = course.get("generator", {})
	var attempts: Array = generator.get("attempts", []).duplicate()
	if hole_index < 1 or hole_index > attempts.size():
		return {"ok": false, "error": "That hole is not on this course."}
	attempts[hole_index - 1] = int(attempts[hole_index - 1]) + 1
	var next := options.duplicate(true)
	next["seed"] = str(generator.get("seed", course_result.get("seed", "")))
	next["attempts"] = attempts
	next["tier"] = int(generator.get("tier", 3))
	next["theme"] = str(generator.get("theme", "parkland"))
	return generate(next)


static func save_result(result: Dictionary) -> bool:
	if not result.get("ok", false):
		return false
	for hole in result.get("holes", []):
		if not HgMapBuilder.save_custom_hole(hole):
			return false
	return HgMapBuilder.upsert_course(result.get("course", {}))


static func _resolve_options(options: Dictionary) -> Dictionary:
	var seed_text := str(options.get("seed", "")).strip_edges()
	var scope := str(options.get("scope", "18"))
	var tier := int(options.get("tier", 3))
	var theme := str(options.get("theme", "parkland"))
	var master := int(options.get("master", 0))
	if seed_text != "":
		var parsed := HgCourseSeed.parse(seed_text)
		if not parsed.get("ok", false):
			return parsed
		scope = str(parsed.get("scope", scope))
		tier = int(parsed.get("tier", tier))
		theme = str(parsed.get("theme", theme))
		master = int(parsed.get("master", 1))
		seed_text = str(parsed.get("text", seed_text))
	else:
		if master <= 0:
			master = HgCourseSeed.random_master()
		seed_text = HgCourseSeed.format_seed(scope, tier, theme, master)
	var hole_count := 18
	if scope == "hole":
		hole_count = 1
	elif scope.is_valid_int():
		hole_count = int(scope)
	hole_count = clampi(int(options.get("hole_count", hole_count)), 1, 36)
	return {
		"ok": true,
		"seed": seed_text,
		"master": master,
		"tier": tier,
		"theme": theme,
		"hole_count": hole_count,
		"attempts": options.get("attempts", []),
	}


static func _hole_specs(hole_count: int, master: int, tier: int, theme: String, options: Dictionary) -> Array:
	var rng := HgRng.new(HgCourseSeed.child_seed(master, 0, 0))
	var pars := _par_list(hole_count, rng)
	if int(options.get("par", 0)) >= 3 and hole_count == 1:
		pars = [int(options.get("par", 4))]
	var archetypes: Array = []
	var left := 0
	var right := 0
	for i in range(hole_count):
		var par := int(pars[i])
		var forced := str(options.get("archetype", "auto"))
		var archetype := forced
		if hole_count > 1 or forced == "" or forced == "auto":
			archetype = _pick_archetype(rng, par, tier, theme, archetypes, i, hole_count, left, right)
		if archetype == "dogleg_left":
			left += 1
		elif archetype == "dogleg_right":
			right += 1
		archetypes.append(archetype)
	var guard := 0
	while absi(left - right) > 1 and guard < 12:
		guard += 1
		if left > right:
			var flip := archetypes.find("dogleg_left")
			if flip < 0:
				break
			archetypes[flip] = "dogleg_right"
			left -= 1
			right += 1
		else:
			var flop := archetypes.find("dogleg_right")
			if flop < 0:
				break
			archetypes[flop] = "dogleg_left"
			right -= 1
			left += 1
	var specs: Array = []
	for i in range(hole_count):
		specs.append({"par": pars[i], "archetype": archetypes[i]})
	return specs


static func _par_list(hole_count: int, rng: HgRng) -> Array:
	var table: Dictionary = HgHoleGenerator.presets()
	if hole_count == 18:
		var mix: Array = table.get("par_mix_18", []).duplicate()
		if rng.randi_range(0, 4) == 0:
			mix[2] = 3
			mix[3] = 4
		return mix
	if hole_count == 9:
		return table.get("par_mix_9", []).duplicate()
	var pars: Array = []
	for i in range(hole_count):
		var roll := rng.randi_range(1, 10)
		var par := 4
		if roll <= 2:
			par = 3
		elif roll >= 9:
			par = 5
		if i > 0 and i + 1 < hole_count and pars.size() >= 2 and int(pars[pars.size() - 1]) == par and int(pars[pars.size() - 2]) == par:
			par = 4 if par != 4 else 3
		pars.append(par)
	return pars


static func _pick_archetype(rng: HgRng, par: int, tier: int, theme: String, previous: Array, index: int, hole_count: int, left: int, right: int) -> String:
	var pool: Array = ["straight", "dogleg_left", "dogleg_right"]
	if par >= 4:
		pool.append("cape")
	if par == 5:
		pool.append("double_dogleg")
	if par == 3 and tier >= 2:
		pool.append("island")
	if index == 0 or index == 9:
		pool = ["straight", "dogleg_left", "dogleg_right"]
	if index == hole_count - 1 or index == 8:
		pool = ["cape", "island", "straight"] if par == 3 else ["cape", "double_dogleg", "dogleg_left"]
	var choice := str(pool[rng.randi_range(0, pool.size() - 1)])
	if previous.size() > 0 and str(previous[previous.size() - 1]) == choice:
		choice = str(pool[(pool.find(choice) + 1) % pool.size()])
	if choice == "dogleg_left" and left > right + 1:
		choice = "dogleg_right"
	elif choice == "dogleg_right" and right > left + 1:
		choice = "dogleg_left"
	if par == 3 and choice == "double_dogleg":
		choice = "straight"
	if par < 4 and choice == "cape":
		choice = "straight"
	return choice


static func _pack_board(holes: Array) -> Dictionary:
	if holes.is_empty():
		return {}
	if holes.size() == 1:
		var only: Dictionary = holes[0]
		return {
			"width": int(only.get("width", 0)),
			"height": int(only.get("height", 0)),
			"rows": only.get("rows", []),
			"hole_owner": _owner_fill(int(only.get("width", 0)), int(only.get("height", 0)), 1),
		}
	var buffer := 3
	var board_w := 4
	var board_h := 4
	var placements: Array = []
	var x := 2
	var y := 2
	var row_h := 0
	for hole in holes:
		var width := int(hole.get("width", 0))
		var height := int(hole.get("height", 0))
		if x + width + 2 > HgMapBuilder.MAX_WIDTH:
			x = 2
			y += row_h + buffer
			row_h = 0
		placements.append(Vector2i(x, y))
		x += width + buffer
		row_h = maxi(row_h, height)
		board_w = maxi(board_w, x + 1)
		board_h = maxi(board_h, y + height + 2)
	board_w = mini(board_w, HgMapBuilder.MAX_WIDTH)
	board_h = mini(board_h, HgMapBuilder.MAX_HEIGHT)
	var rows: Array = []
	var owners: Array = []
	for _y in range(board_h):
		rows.append("R".repeat(board_w))
		owners.append("0".repeat(board_w))
	for i in range(holes.size()):
		var hole: Dictionary = holes[i]
		var origin: Vector2i = placements[i]
		var hole_rows: Array = hole.get("rows", [])
		for local_y in range(hole_rows.size()):
			var dest_y := origin.y + local_y
			if dest_y < 0 or dest_y >= board_h:
				continue
			var source := str(hole_rows[local_y])
			var row := str(rows[dest_y])
			var owner := str(owners[dest_y])
			for local_x in range(source.length()):
				var dest_x := origin.x + local_x
				if dest_x < 0 or dest_x >= board_w:
					continue
				var terrain := source.substr(local_x, 1)
				if terrain == "B" and local_x > 0 and local_y > 0 and local_x < source.length() - 1 and local_y < hole_rows.size() - 1:
					terrain = "R"
				row = row.substr(0, dest_x) + terrain + row.substr(dest_x + 1)
				owner = owner.substr(0, dest_x) + _owner_char(i + 1) + owner.substr(dest_x + 1)
			rows[dest_y] = row
			owners[dest_y] = owner
	for y_b in range(board_h):
		var border := str(rows[y_b])
		if y_b == 0 or y_b == board_h - 1:
			rows[y_b] = "B".repeat(board_w)
		else:
			rows[y_b] = "B" + border.substr(1, board_w - 2) + "B"
	return {"width": board_w, "height": board_h, "rows": rows, "hole_owner": owners, "placements": _placement_dicts(placements)}


static func _placement_dicts(placements: Array) -> Array:
	var out: Array = []
	for point in placements:
		out.append([point.x, point.y])
	return out


static func _owner_fill(width: int, height: int, hole_number: int) -> Array:
	var rows: Array = []
	var code := _owner_char(hole_number)
	for _y in range(height):
		rows.append(code.repeat(width))
	return rows


static func _owner_char(hole_number: int) -> String:
	if hole_number >= 1 and hole_number <= 9:
		return str(hole_number)
	if hole_number >= 10 and hole_number <= 18:
		return char(65 + hole_number - 10)
	return "0"


static func _par_total(holes: Array) -> int:
	var total := 0
	for hole in holes:
		total += int(hole.get("par", 0))
	return total
