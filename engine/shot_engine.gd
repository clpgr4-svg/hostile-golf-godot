class_name HgShotEngine
extends RefCounted

var config: HgRulesConfig
var grid: HgGridMap
var rng: HgRng
var campaign = null


func _init(p_config: HgRulesConfig, p_grid: HgGridMap, p_rng: HgRng) -> void:
	config = p_config
	grid = p_grid
	rng = p_rng


func preview(golfer: HgGolfer, start: Vector2i, request: Dictionary, weather: String) -> Dictionary:
	var plan := _plan(golfer, start, request, weather)
	plan["weather"] = weather
	if plan.get("ok", false):
		plan["landing_odds"] = HgScatterOdds.for_plan(plan, grid, weather)
	return plan


func plan_only(golfer: HgGolfer, start: Vector2i, request: Dictionary, weather: String) -> Dictionary:
	var plan := _plan(golfer, start, request, weather)
	plan["weather"] = weather
	return plan


func resolve(golfer: HgGolfer, start: Vector2i, request: Dictionary, weather: String) -> Dictionary:
	var plan := _plan(golfer, start, request, weather)
	if not plan.get("ok", false):
		return plan

	var result := plan.duplicate(true)
	result["tree_faces"] = []
	result["tree_hit"] = false
	result["scatter_faces"] = []
	result["scatter"] = {}
	result["rock_bounces"] = []
	result["approach_faces"] = []
	result["approach_distance"] = -1
	result["holed"] = false
	result["penalty"] = 0
	result["needs_deadeye"] = false

	var scatter_origin: Vector2i = plan["aim_point"]
	if plan["tree_triggered"]:
		var tree_faces := HgDice.roll_tree(rng, int(plan["tree_dice"]))
		result["tree_faces"] = tree_faces
		result["tree_hit"] = HgDice.tree_hit(tree_faces)
		if result["tree_hit"]:
			scatter_origin = plan["first_tree"]
			result["tree_failed"] = true
		else:
			result["tree_failed"] = false
	else:
		result["tree_failed"] = false

	var scatter_faces := HgDice.roll_scatter(rng, int(plan["scatter_dice"]))
	if campaign != null and campaign.bag != null and campaign.bag.has_bonus("kalloweigh_4") and campaign.can_use_once("kalloweigh_scatter") and bool(campaign.shot_flags.get("scatter_reroll", false)):
		var second := HgDice.roll_scatter(rng, int(plan["scatter_dice"]))
		var first_off := HgDice.scatter_offset(scatter_faces, weather)
		var second_off := HgDice.scatter_offset(second, weather)
		var first_miss: int = absi(int(first_off.get("dx", 0))) + absi(int(first_off.get("dy", 0)))
		var second_miss: int = absi(int(second_off.get("dx", 0))) + absi(int(second_off.get("dy", 0)))
		if second_miss < first_miss:
			scatter_faces = second
		campaign.hole_flags["kalloweigh_scatter"] = true
		campaign.shot_flags["scatter_reroll"] = false
	var scatter := HgDice.scatter_offset(scatter_faces, weather)
	result["scatter_faces"] = scatter_faces
	result["scatter"] = scatter
	result["scatter_origin"] = scatter_origin
	var landing := Vector2i(scatter_origin.x + int(scatter["dx"]), scatter_origin.y + int(scatter["dy"]))
	result["landing_before_rock"] = landing

	var rock := _resolve_rocks(landing, plan["shot_direction"], weather)
	result["rock_bounces"] = rock["bounces"]
	landing = rock["cell"]
	result["landing"] = landing

	if not grid.in_bounds(landing) or grid.terrain_at(landing) == "W" or grid.terrain_at(landing) == "B":
		result["outcome"] = "ob"
		result["penalty"] = 1
		result["ball"] = start
		result["summary"] = "Out of bounds or water. Penalty stroke, reshoot from the original space."
		return result

	if grid.is_current_green(landing):
		var approach_faces := HgDice.roll_approach(rng, int(plan["approach_dice"]))
		if campaign != null and bool(campaign.shot_flags.get("approach_reroll", false)):
			var club_id := str(plan.get("club", ""))
			var card: Dictionary = campaign.bag.lineup_card(club_id) if campaign.bag != null else {}
			var wedge_reroll := false
			for effect in card.get("effects", []):
				if bool(effect.get("approach_reroll", false)):
					wedge_reroll = true
			if campaign.bag != null and campaign.bag.has_bonus("totalist_4") and campaign.can_use_once("totalist_approach"):
				approach_faces = HgDice.roll_approach(rng, int(plan["approach_dice"]))
				campaign.hole_flags["totalist_approach"] = true
			elif wedge_reroll and campaign.can_use_once("wedge_approach"):
				approach_faces = HgDice.roll_approach(rng, int(plan["approach_dice"]))
				campaign.hole_flags["wedge_approach"] = true
			campaign.shot_flags["approach_reroll"] = false
		if campaign != null:
			campaign.mark_approach()
		result["approach_faces"] = approach_faces
		result["approach_distance"] = HgDice.approach_distance(approach_faces)
		if golfer.ability == "deadeye" and approach_faces.size() >= int(config.get_value("deadeye_minimum_approach_dice", 3)):
			result["needs_deadeye"] = true
			result["outcome"] = "deadeye"
			result["ball"] = landing
			result["summary"] = "On the green. Deadeye may reroll approach dice."
			return result
		return _finish_green(result)

	result["outcome"] = "lie"
	result["ball"] = landing
	result["fringe_available"] = grid.can_fringe_putt(landing, config)
	result["summary"] = "Ball finished on %s." % grid.terrain_at(landing)
	return result


func apply_deadeye(result: Dictionary, reroll_mask: Array) -> Dictionary:
	if not result.get("needs_deadeye", false):
		return result
	var faces: Array = result["approach_faces"].duplicate()
	for i in range(faces.size()):
		if i < reroll_mask.size() and bool(reroll_mask[i]):
			faces[i] = HgDice.APPROACH_FACES[rng.randi_range(0, 5)]
	result["approach_faces_before_deadeye"] = result["approach_faces"]
	result["approach_faces"] = faces
	result["approach_distance"] = HgDice.approach_distance(faces)
	result["needs_deadeye"] = false
	result["deadeye_mask"] = reroll_mask
	return _finish_green(result)


func decline_deadeye(result: Dictionary) -> Dictionary:
	if not result.get("needs_deadeye", false):
		return result
	result["needs_deadeye"] = false
	return _finish_green(result)


func _finish_green(result: Dictionary) -> Dictionary:
	var distance := int(result["approach_distance"])
	if distance <= 0:
		result["outcome"] = "holed"
		result["holed"] = true
		result["putt_distance"] = 0
		result["summary"] = "Approach found the hole."
	else:
		result["outcome"] = "green"
		result["holed"] = false
		result["putt_distance"] = distance
		result["summary"] = "On the green, %d-putt distance." % distance
	result["ball"] = result["landing"]
	return result


func _plan(golfer: HgGolfer, start: Vector2i, request: Dictionary, weather: String = "calm") -> Dictionary:
	var club_id := str(request.get("club", ""))
	var target := Vector2i(int(request.get("target_x", -1)), int(request.get("target_y", -1)))
	var shape := str(request.get("shape", "straight"))
	var shape_spaces := int(request.get("shape_spaces", 0))
	var scrambler_tree_dice := int(request.get("scrambler_tree_dice", -1))
	var strategist := bool(request.get("strategist", false))

	if not grid.is_field_lie(start, config) and not _strategist_lie_ok(golfer, start, strategist):
		return _fail("Ball is not on a field lie.")
	if club_id == "" or not golfer.clubs.has(club_id):
		return _fail("Choose a club.")
	if not grid.in_bounds(target):
		return _fail("Target must be on the map.")

	var tee_shot := _is_tee_shot(golfer, start, strategist)
	if club_id == "driver" and bool(config.get_value("driver_tee_only", true)) and not tee_shot:
		return _fail("Driver may only be used from a tee.")

	var direction := grid.direction_between(start, target)
	if direction == Vector2i.ZERO:
		return _fail("Target must be on a straight line: up, down, left, right, or diagonal.")

	var lie := grid.lie_kind(start, config)
	if tee_shot:
		lie = "smooth"
	var original_lie := lie
	if campaign != null:
		weather = campaign.effective_weather(weather)
		lie = campaign.effective_lie(lie, club_id, start, grid)
	var club: Dictionary = golfer.club(club_id)
	var base_range := int(club.get("range", 0))
	var effective_range := base_range
	if lie == "rough" and club.get("range_rough", null) != null:
		effective_range = int(club.get("range_rough"))
	elif lie == "sand" and club.get("range_sand", null) != null:
		effective_range = int(club.get("range_sand"))
	elif lie == "rough" or lie == "sand":
		effective_range = max(0, base_range - config.range_penalty(club_id, lie))

	var shape_dir := Vector2i.ZERO
	if shape == "hook":
		shape_dir = grid.left_of(direction)
	elif shape == "slice":
		shape_dir = grid.right_of(direction)
	elif shape != "straight":
		return _fail("Shape must be straight, hook, or slice.")

	if shape == "straight":
		shape_spaces = 0
	var shape_check := _shape_allowed(golfer, club_id, shape, shape_spaces)
	if not shape_check["ok"]:
		return shape_check

	var aim_point := target + shape_dir * shape_spaces
	if bool(config.get_value("target_must_be_on_map", true)) and not grid.in_bounds(aim_point):
		return _fail("Hook or slice would leave the map.")

	var distance := grid.chebyshev(start, target)
	var range_cost := distance + shape_spaces
	var big_hitter_clubs: Array = config.get_value("big_hitter_clubs", [])
	var big_hitter: bool = golfer.ability == "big_hitter" and big_hitter_clubs.has(club_id)
	var over_range: int = max(0, range_cost - effective_range)
	if over_range > 0 and not big_hitter and campaign == null:
		return _fail("That target is beyond this club's range.")

	var path: Array = grid.trajectory(start, target, shape_dir, shape_spaces)
	var first_tree := grid.first_tree_on_path(path)
	var tree_triggered := first_tree.x >= 0
	var printed_tree := int(club.get("tree", 0))
	var tree_dice := config.min_dice(printed_tree) if tree_triggered else 0
	var scrambler_avoided := 0
	if tree_triggered and golfer.ability == "scrambler":
		if scrambler_tree_dice < 0:
			scrambler_tree_dice = tree_dice
		if scrambler_tree_dice < 1 or scrambler_tree_dice > tree_dice:
			return _fail("Scrambler must roll between 1 and the normal TREE dice count.")
		scrambler_avoided = tree_dice - scrambler_tree_dice
		tree_dice = scrambler_tree_dice

	var printed_scatter = _printed_scatter(club, lie)
	if printed_scatter == null:
		return _fail("This club has no scatter value for that lie.")
	var scatter_dice := config.min_dice(int(printed_scatter))
	scatter_dice += over_range
	scatter_dice += int(shape_check.get("extra_scatter", 0))
	scatter_dice += scrambler_avoided * int(config.get_value("scrambler_scatter_per_avoided_tree_die", 3))

	var approach_dice := config.min_dice(int(club.get("approach", 0)))

	var plan := {
		"ok": true,
		"club": club_id,
		"start": start,
		"target": target,
		"direction": direction,
		"shot_direction": direction,
		"shape": shape,
		"shape_spaces": shape_spaces,
		"shape_dir": shape_dir,
		"aim_point": aim_point,
		"distance": distance,
		"range_cost": range_cost,
		"effective_range": effective_range,
		"lie": lie,
		"tee_shot": tee_shot,
		"path": path,
		"tree_triggered": tree_triggered,
		"first_tree": first_tree,
		"tree_dice": tree_dice,
		"scatter_dice": scatter_dice,
		"approach_dice": approach_dice,
		"over_range": over_range,
		"scrambler_avoided": scrambler_avoided,
		"original_lie": original_lie,
	}
	if campaign != null:
		if bool(request.get("commit", false)):
			campaign.note_sand_shot(original_lie)
		campaign.apply_to_plan(plan, golfer, grid, weather, request)
	return plan


func _printed_scatter(club: Dictionary, lie: String) -> Variant:
	var scatter: Dictionary = club.get("scatter", {})
	if lie == "smooth":
		return scatter.get("smooth", null)
	if lie == "rough":
		return scatter.get("rough", null)
	if lie == "sand":
		return scatter.get("sand", null)
	return null


func _shape_allowed(golfer: HgGolfer, club_id: String, shape: String, spaces: int) -> Dictionary:
	if shape == "straight":
		return {"ok": true, "extra_scatter": 0}
	if spaces <= 0:
		return _fail("Hook or slice needs a positive distance, or choose straight.")
	var span := golfer.hook_span(club_id) if shape == "hook" else golfer.slice_span(club_id)
	var free_extra := 0
	if campaign != null:
		var rule: Dictionary = campaign.shape_rule(club_id, shape, span)
		if not rule.get("ok", false):
			return _fail(str(rule.get("error", "That shape is not allowed.")))
		span = rule.get("span", span)
		free_extra = int(rule.get("free_extra", 0))
	var extra := 0
	if spaces >= span.x and spaces <= span.y:
		extra = 0
		if free_extra > 0 and spaces > span.y - free_extra:
			extra = 0
	elif shape == "hook" and golfer.ability == "unconventional_stance":
		var max_extra := int(config.get_value("unconventional_stance_extra_hook", 3))
		if spaces > span.y and spaces <= span.y + max_extra:
			extra = spaces - span.y
		else:
			return _fail("That hook distance is not allowed.")
	else:
		return _fail("That hook or slice distance is not on the player card.")
	return {"ok": true, "extra_scatter": extra}


func _is_tee_shot(golfer: HgGolfer, start: Vector2i, strategist: bool) -> bool:
	if grid.is_tee(start):
		return true
	return _strategist_lie_ok(golfer, start, strategist)


func _strategist_lie_ok(golfer: HgGolfer, start: Vector2i, strategist: bool) -> bool:
	if not strategist or golfer.ability != "strategist":
		return false
	if not grid.is_field_lie(start, config):
		return false
	var radius := int(config.get_value("strategist_tee_radius", 1))
	for tee in grid.pink_tees + grid.purple_tees:
		if grid.chebyshev(start, tee) <= radius and start != tee:
			return true
	# Standing on the tee itself is already a tee shot.
	for tee in grid.pink_tees + grid.purple_tees:
		if start == tee:
			return true
	return false


func _resolve_rocks(landing: Vector2i, shot_direction: Vector2i, weather: String) -> Dictionary:
	var bounces: Array = []
	var cell := landing
	var max_bounces := int(config.get_value("rock_max_bounces", 12))
	var bounce_spaces := int(config.get_value("rock_bounce_spaces", 3))
	while grid.in_bounds(cell) and grid.terrain_at(cell) == "K" and bounces.size() < max_bounces:
		var faces := HgDice.roll_scatter(rng, 1)
		var face: String = faces[0]
		var ignored := HgDice.ignored_face_for_weather(weather)
		var direction := shot_direction
		var used_fallback := face == "blank" or (ignored != "" and face == ignored)
		if not used_fallback:
			direction = _face_direction(face)
		var next := cell + direction * bounce_spaces
		bounces.append({
			"from": cell,
			"face": face,
			"fallback": used_fallback,
			"to": next,
		})
		cell = next
	if grid.in_bounds(cell) and grid.terrain_at(cell) == "K":
		# Loop fallback: keep stepping in the original shot direction.
		var guard := 0
		while grid.in_bounds(cell) and grid.terrain_at(cell) == "K" and guard < 64:
			cell += shot_direction * bounce_spaces
			bounces.append({
				"from": bounces.back()["to"] if bounces.size() > 0 else landing,
				"face": "fallback",
				"fallback": true,
				"to": cell,
			})
			guard += 1
	return {"cell": cell, "bounces": bounces}


func _face_direction(face: String) -> Vector2i:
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


func _fail(message: String) -> Dictionary:
	return {"ok": false, "error": message}
