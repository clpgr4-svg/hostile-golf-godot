class_name HgShotTimeline
extends RefCounted

## Builds a presentation timeline from an already resolved shot or putt.
## This never rolls dice and never mutates match state.


static func build_shot(result: Dictionary, grid: HgGridMap, weather: String, config: HgAnimationConfig) -> Array:
	var steps: Array = []
	if not result.get("ok", false) or config == null:
		return steps

	var start := _cell(result.get("start", Vector2i.ZERO))
	var club := str(result.get("club", "wedge"))
	var shape := str(result.get("shape", "straight"))
	var shape_spaces := int(result.get("shape_spaces", 0))
	var shape_dir := _cell(result.get("shape_dir", Vector2i.ZERO))
	var aim := _cell(result.get("aim_point", result.get("target", start)))
	var scatter_origin := _cell(result.get("scatter_origin", aim))
	var landing_before := _cell(result.get("landing_before_rock", result.get("landing", start)))
	var landing := _cell(result.get("landing", landing_before))
	var tree_triggered := bool(result.get("tree_triggered", false))
	var first_tree := _cell(result.get("first_tree", Vector2i(-1, -1)))
	var tree_failed := bool(result.get("tree_failed", false))

	steps.append({
		"kind": "swing",
		"duration": config.duration("swing", 0.28),
		"from": start,
		"facing": _cell(result.get("direction", Vector2i(1, 0))),
		"frames": int(config.get_value("swing_frames", 4)),
	})

	if tree_triggered and first_tree.x >= 0:
		steps.append(_flight_step(config, start, first_tree, club, shape, shape_spaces, shape_dir, "tree"))
		if result.get("tree_faces", []).size() > 0:
			steps.append({
				"kind": "dice",
				"duration": config.duration("dice", 0.42),
				"dice_kind": "tree",
				"faces": result.get("tree_faces", []).duplicate(),
			})
		steps.append({
			"kind": "tree",
			"duration": config.duration("tree", 0.32),
			"cell": first_tree,
			"failed": tree_failed,
		})
		if tree_failed:
			steps.append({
				"kind": "tree_fail",
				"duration": config.duration("tree_fail", 0.22),
				"cell": first_tree,
			})
		if result.get("scatter_faces", []).size() > 0:
			steps.append({
				"kind": "dice",
				"duration": config.duration("dice", 0.42),
				"dice_kind": "scatter",
				"faces": result.get("scatter_faces", []).duplicate(),
			})
		steps.append(_flight_step(config, scatter_origin, landing_before, club, "straight", 0, Vector2i.ZERO, "scatter"))
	else:
		if result.get("scatter_faces", []).size() > 0:
			steps.append({
				"kind": "dice",
				"duration": config.duration("dice", 0.42),
				"dice_kind": "scatter",
				"faces": result.get("scatter_faces", []).duplicate(),
			})
		steps.append(_flight_step(config, start, landing_before, club, shape, shape_spaces, shape_dir, "aimed"))

	for bounce in result.get("rock_bounces", []):
		var bounce_from := _cell(bounce.get("from", landing_before))
		var bounce_to := _cell(bounce.get("to", bounce_from))
		steps.append({
			"kind": "bounce",
			"duration": config.duration("bounce", 0.22),
			"from": bounce_from,
			"to": bounce_to,
			"face": str(bounce.get("face", "")),
			"apex": config.arc_height("bounce"),
		})
		if str(bounce.get("face", "")) != "":
			steps.append({
				"kind": "dice",
				"duration": config.duration("dice", 0.42) * 0.55,
				"dice_kind": "bounce",
				"faces": [str(bounce.get("face", ""))],
			})

	steps.append_array(_landing_steps(result, grid, landing, start, config))

	if result.get("approach_faces", []).size() > 0:
		steps.append({
			"kind": "dice",
			"duration": config.duration("dice", 0.42),
			"dice_kind": "approach",
			"faces": result.get("approach_faces", []).duplicate(),
		})

	if bool(result.get("holed", false)):
		steps.append({
			"kind": "cup_drop",
			"duration": config.duration("cup_drop", 0.22),
			"cell": landing,
		})

	# weather is recorded so ambient and flag direction stay aligned with the shot.
	if steps.size() > 0:
		steps[0]["weather"] = weather
	return steps


static func build_putt(outcome: Dictionary, ball: Vector2i, pin: Vector2i, config: HgAnimationConfig) -> Array:
	var steps: Array = []
	if config == null or not outcome.get("ok", true):
		return steps
	if outcome.has("roll") and not bool(outcome.get("skipped", false)):
		steps.append({
			"kind": "dice",
			"duration": config.duration("dice", 0.42),
			"dice_kind": "d20",
			"faces": [int(outcome.get("roll", 0))],
		})
	steps.append({
		"kind": "putt",
		"duration": config.duration("putt_roll", 0.4),
		"from": ball,
		"to": pin,
		"holed": bool(outcome.get("holed", false)),
		"from_distance": int(outcome.get("from", 1)),
		"to_distance": int(outcome.get("to", 0)),
	})
	if bool(outcome.get("holed", false)):
		steps.append({
			"kind": "cup_drop",
			"duration": config.duration("cup_drop", 0.22),
			"cell": pin,
		})
	return steps


static func build_effect(kind: String, cell: Vector2i, config: HgAnimationConfig) -> Array:
	var duration_key := kind
	match kind:
		"fairway", "rough":
			duration_key = "land_bounce"
		"sand":
			duration_key = "sand_puff"
		"water", "splash":
			duration_key = "splash"
		"ob":
			duration_key = "ob_poof"
		"green":
			duration_key = "green_land"
		"tree":
			duration_key = "tree"
		_:
			duration_key = "popup"
	return [{
		"kind": "land",
		"effect": kind,
		"duration": config.duration(duration_key, 0.28),
		"cell": cell,
	}]


static func kinds(steps: Array) -> Array:
	var out: Array = []
	for step in steps:
		out.append(str(step.get("kind", "")))
	return out


static func total_duration(steps: Array) -> float:
	var total := 0.0
	for step in steps:
		total += float(step.get("duration", 0.0))
	return total


static func _flight_step(config: HgAnimationConfig, from_cell: Vector2i, to_cell: Vector2i, club: String, shape: String, shape_spaces: int, shape_dir: Vector2i, tag: String) -> Dictionary:
	var cells: int = maxi(1, maxi(absi(to_cell.x - from_cell.x), absi(to_cell.y - from_cell.y)))
	var duration := clampf(
		float(cells) * config.duration("flight_per_cell", 0.045),
		config.duration("flight_min", 0.28),
		config.duration("flight_max", 0.95)
	)
	var curve := 0.0
	if shape == "hook" or shape == "slice":
		curve = minf(
			float(config.nested("shape_curve.max_pixels", 18.0)),
			float(shape_spaces) * float(config.nested("shape_curve.pixels_per_space", 5.0))
		)
		if shape == "hook":
			curve = -curve
	return {
		"kind": "flight",
		"duration": duration,
		"from": from_cell,
		"to": to_cell,
		"club": club,
		"apex": config.arc_height(club),
		"shape": shape,
		"shape_dir": shape_dir,
		"curve": curve,
		"tag": tag,
	}


static func _landing_steps(result: Dictionary, grid: HgGridMap, landing: Vector2i, start: Vector2i, config: HgAnimationConfig) -> Array:
	var steps: Array = []
	var outcome := str(result.get("outcome", ""))
	var terrain := "B"
	if grid != null:
		terrain = grid.terrain_at(landing)
	if outcome == "ob" or terrain == "W" or terrain == "B" or (grid != null and not grid.in_bounds(landing)):
		var water := terrain == "W"
		steps.append({
			"kind": "land",
			"effect": "splash" if water else "ob",
			"duration": config.duration("splash" if water else "ob_poof", 0.32),
			"cell": landing,
			"popup": "" if water else "OB",
		})
		steps.append({
			"kind": "return",
			"duration": config.duration("return_ball", 0.28),
			"from": landing,
			"to": start,
		})
		steps.append({
			"kind": "penalty",
			"duration": config.duration("penalty_flash", 0.32),
			"cell": start,
		})
		return steps

	var effect := "fairway"
	match terrain:
		"R", "T":
			effect = "rough"
		"S":
			effect = "sand"
		"G":
			effect = "green"
		"F", "C", "P", "U":
			effect = "fairway"
		_:
			effect = "fairway"
	var duration_key := "land_bounce"
	if effect == "sand":
		duration_key = "sand_puff"
	elif effect == "green":
		duration_key = "green_land"
	steps.append({
		"kind": "land",
		"effect": effect,
		"duration": config.duration(duration_key, 0.22),
		"cell": landing,
	})
	if effect == "fairway" or effect == "rough":
		steps.append({
			"kind": "roll",
			"duration": config.duration("land_roll", 0.2),
			"cell": landing,
			"dir": _cell(result.get("shot_direction", result.get("direction", Vector2i(1, 0)))),
		})
	return steps


static func _cell(value) -> Vector2i:
	if value is Vector2i:
		return value
	if value is Vector2:
		return Vector2i(int(value.x), int(value.y))
	return Vector2i.ZERO
