class_name HgCampaignAi
extends RefCounted

## Fast AI hole simulation using the rules engine and a shot-choice heuristic.

const CLUBS := ["driver", "wood", "long_iron", "short_iron", "wedge"]
const DIRS := [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
]


static func simulate_hole(golfer: HgGolfer, hole: HgGridMap, seed: int, weather: String = "", tee_color: String = "pink", hazards: bool = false) -> Dictionary:
	var match_state := HgMatchState.new(HgRulesConfig.new(), seed)
	match_state.force_player_carts = hazards
	match_state.allow_purple_at_even = tee_color == "purple"
	var started := match_state.start_solo(golfer, hole, tee_color)
	if not started.get("ok", false):
		return {"ok": false, "strokes": hole.par + 4, "holed": false, "penalties": 0, "error": started.get("error", "")}
	if weather != "":
		match_state.weather = weather
	var guard := 0
	while match_state.phase != "complete" and guard < 40:
		guard += 1
		if match_state.awaiting_deadeye:
			match_state.decline_deadeye()
			continue
		if match_state.awaiting_fringe:
			match_state.declare_fringe_putt(true)
			continue
		if match_state.phase == "putting":
			var distance := int(match_state.current()["putt_distance"])
			match_state.putt(distance == 2)
			continue
		var shot := choose_shot(match_state)
		var result := match_state.commit_shot(shot)
		if not result.get("ok", false):
			# Nudge toward the green with a wedge if the chosen shot was rejected.
			var fallback := _fallback_shot(match_state)
			result = match_state.commit_shot(fallback)
			if not result.get("ok", false):
				break
	var strokes := int(match_state.current().get("strokes", hole.par + 3))
	if match_state.phase != "complete":
		strokes = maxi(strokes, hole.par + 3)
	return {
		"ok": true,
		"strokes": strokes,
		"to_par": strokes - hole.par,
		"holed": match_state.phase == "complete",
		"penalties": int(match_state.current().get("penalties", 0)),
		"weather": match_state.weather,
		"turns": guard,
	}


static func choose_shot(match_state: HgMatchState) -> Dictionary:
	var player := match_state.current()
	var golfer: HgGolfer = player["golfer"]
	var ball: Vector2i = player["ball"]
	var best: Dictionary = {}
	var best_score := 99999
	var engine := match_state.engine
	var ball_green := _green_distance(match_state.grid, ball)
	for club in CLUBS:
		if not golfer.clubs.has(club):
			continue
		var club_range := int(golfer.club(club).get("range", 8))
		var distances: Array = []
		for dist in range(1, club_range + 1):
			if dist == 1 or dist == club_range or dist % 2 == 0:
				distances.append(dist)
		for direction in DIRS:
			for dist in distances:
				var target: Vector2i = ball + direction * int(dist)
				if not match_state.grid.in_bounds(target):
					continue
				var request := {
					"club": club,
					"target_x": target.x,
					"target_y": target.y,
					"shape": "straight",
					"shape_spaces": 0,
					"strategist": golfer.ability == "strategist",
				}
				var plan := engine.plan_only(golfer, ball, request, match_state.weather)
				if not plan.get("ok", false):
					continue
				var remain := _green_distance(match_state.grid, target)
				var score := remain * 12
				if remain >= ball_green:
					score += 18
				var terrain := match_state.grid.terrain_at(target)
				if terrain == "W" or terrain == "B":
					score += 40
				elif terrain == "K":
					score += 16
				elif terrain == "T":
					score += 10
				elif terrain == "S":
					score += 5
				elif terrain == "G":
					score -= 8
				score += int(plan.get("scatter_dice", 0))
				if score < best_score:
					best_score = score
					best = request
	if best.is_empty():
		return _fallback_shot(match_state)
	return best


static func _fallback_shot(match_state: HgMatchState) -> Dictionary:
	var player := match_state.current()
	var ball: Vector2i = player["ball"]
	var golfer: HgGolfer = player["golfer"]
	var club := "wedge"
	if match_state.grid.is_tee(ball):
		club = "driver"
	for direction in DIRS:
		var target: Vector2i = ball + direction
		if not match_state.grid.in_bounds(target):
			continue
		var request := {
			"club": club,
			"target_x": target.x,
			"target_y": target.y,
			"shape": "straight",
			"shape_spaces": 0,
			"strategist": golfer.ability == "strategist",
		}
		if match_state.engine.plan_only(golfer, ball, request, match_state.weather).get("ok", false):
			return request
	return {"club": club, "target_x": ball.x, "target_y": ball.y, "shape": "straight", "shape_spaces": 0}


static func _green_distance(grid: HgGridMap, cell: Vector2i) -> int:
	var best := 999
	for green in grid.green_cells:
		best = mini(best, grid.chebyshev(cell, green))
	return best
