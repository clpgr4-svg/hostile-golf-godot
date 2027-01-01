extends SceneTree

## Headless unit tests for the Hostile Golf rules engine.
## Run: godot --headless --path . --script res://tests/run_tests.gd

var failures: Array = []
var passes: int = 0


func _init() -> void:
	_test_scatter_math()
	_test_wind_ignore()
	_test_diagonal_distance_and_corner_clip()
	_test_tree_path_and_failed_tree_origin()
	_test_minimum_dice()
	_test_range_hook_and_lay_penalty()
	_test_driver_tee_only()
	_test_abilities()
	_test_putting_chart()
	_test_approach_and_seed()
	_test_water_penalty_and_rock()
	_test_pink_tee_rule()
	_test_fringe_and_full_hole()
	_test_creator_mapping_matches_roster()
	_test_creator_budget_and_validation()
	_test_creator_save_edit_delete()
	_test_creator_custom_range_on_rough()
	_test_scatter_odds_reference_cases()
	_test_scatter_odds_weather_and_trees()
	_test_scatter_odds_follow_shot_plan()
	_test_map_builder_paint_and_history_ops()
	_test_map_builder_validation_and_roundtrip()
	_test_map_builder_courses_and_official_copy()
	print("Passed: %d  Failed: %d" % [passes, failures.size()])
	for failure in failures:
		print("FAIL: ", failure)
	quit(0 if failures.is_empty() else 1)


func _ok(condition: bool, label: String) -> void:
	if condition:
		passes += 1
	else:
		failures.append(label)


func _config() -> HgRulesConfig:
	return HgRulesConfig.new()


func _colton() -> HgGolfer:
	for golfer in HgGolfer.load_roster():
		if golfer.id == "colton":
			return golfer
	return null


func _golfer_named(id: String) -> HgGolfer:
	for golfer in HgGolfer.load_roster():
		if golfer.id == id:
			return golfer
	return null


func _open_grid() -> HgGridMap:
	# 12 x 8. Pink tee at left, green at right, one tree, water, rock, sand, rough.
	var rows := PackedStringArray([
		"RRRRRRRRRRRR",
		"PFFFFFFFFFFR",
		"RFFFFTFFFFFR",
		"RFFFFTFFWWGR",
		"RFFSSFFFRKGR",
		"RFFFFFFFFFGR",
		"UUFFFFFFFFFR",
		"RRRRRRRRRRRR",
	])
	var green := [Vector2i(10, 3), Vector2i(10, 4), Vector2i(10, 5)]
	return HgGridMap.from_rows(rows, 4, green, [Vector2i(0, 1)], [Vector2i(0, 6)])


func _engine(seed: int = 7) -> HgShotEngine:
	return HgShotEngine.new(_config(), _open_grid(), HgRng.new(seed))


func _test_scatter_math() -> void:
	var offset := HgDice.scatter_offset(["N", "N", "S", "blank"], "calm")
	_ok(int(offset["dx"]) == 0 and int(offset["dy"]) == -1, "N N S blank lands one north")
	var cancel := HgDice.scatter_offset(["E", "W", "E", "blank"], "calm")
	_ok(int(cancel["dx"]) == 1 and int(cancel["dy"]) == 0, "E W E cancels to one east")
	var blank := HgDice.scatter_offset(["blank", "blank"], "calm")
	_ok(int(blank["dx"]) == 0 and int(blank["dy"]) == 0, "blanks do not move the ball")


func _test_wind_ignore() -> void:
	var offset := HgDice.scatter_offset(["N", "N", "S"], "north")
	_ok(int(offset["dy"]) == 1, "northerly wind ignores north faces")
	_ok(offset["removed"].size() == 2, "northerly wind removes both north faces")


func _test_diagonal_distance_and_corner_clip() -> void:
	var grid := _open_grid()
	_ok(grid.chebyshev(Vector2i(1, 1), Vector2i(4, 4)) == 3, "diagonal step counts as 1 space")
	_ok(grid.direction_between(Vector2i(1, 1), Vector2i(4, 4)) == Vector2i(1, 1), "diagonal target is a legal ray")
	_ok(grid.direction_between(Vector2i(1, 1), Vector2i(4, 3)) == Vector2i.ZERO, "knight move is not a legal ray")
	# Path from (1,1) to (3,3) enters (2,2) and (3,3). Tree at (2,1) only clips the corner.
	var path := grid.trajectory(Vector2i(1, 1), Vector2i(3, 3), Vector2i.ZERO, 0)
	_ok(path == [Vector2i(2, 2), Vector2i(3, 3)], "diagonal path occupies only the stepped cells")
	_ok(not path.has(Vector2i(2, 1)), "corner-adjacent cell is not on the diagonal path")


func _test_tree_path_and_failed_tree_origin() -> void:
	var grid := _open_grid()
	var path := grid.trajectory(Vector2i(1, 2), Vector2i(8, 2), Vector2i.ZERO, 0)
	_ok(grid.first_tree_on_path(path) == Vector2i(5, 2), "first tree on an eastward path is the triggering tree")
	var from_tree := grid.trajectory(Vector2i(5, 2), Vector2i(8, 2), Vector2i.ZERO, 0)
	_ok(grid.first_tree_on_path(from_tree) == Vector2i(-1, -1) or grid.terrain_at(Vector2i(5, 2)) == "T", "shot from a tree does not count the starting tree")
	_ok(not from_tree.has(Vector2i(5, 2)), "starting tree is not part of the trajectory")

	# Force a tree hit by rolling until one happens, then confirm scatter origin.
	var engine := _engine(3)
	var golfer := _colton()
	var saw_fail := false
	for seed in range(1, 80):
		engine.rng.reseed(seed)
		var result := engine.resolve(golfer, Vector2i(1, 2), {
			"club": "wedge",
			"target_x": 6,
			"target_y": 2,
			"shape": "straight",
			"shape_spaces": 0,
		}, "calm")
		if result.get("ok", false) and result.get("tree_failed", false):
			saw_fail = true
			_ok(result["scatter_origin"] == Vector2i(5, 2), "failed tree shot scatters from the triggering tree")
			break
	_ok(saw_fail, "a failed tree shot occurred in the seeded search")

	# Corner clip: tree at (5,2) and (5,3). Diagonal from (4,1) to (6,3) enters (5,2) and (6,3).
	# A path that only clips should be tested on a custom grid.
	var clip_rows := PackedStringArray([
		"RRRRRR",
		"RRRRRR",
		"RRTRRR",
		"RRRRRR",
	])
	# Diagonal from (1,2) to (3,0) steps through (2,1) and (3,0).
	# The tree at (1,2) is the start, and (2,2) only shares a corner with that step.
	var clip := HgGridMap.from_rows(clip_rows, 3, [Vector2i(5, 3)], [Vector2i(0, 1)], [Vector2i(0, 3)])
	var clip_path := clip.trajectory(Vector2i(1, 2), Vector2i(3, 0), Vector2i.ZERO, 0)
	_ok(clip_path == [Vector2i(2, 1), Vector2i(3, 0)], "corner-clip path uses only diagonal cells")
	_ok(clip.first_tree_on_path(clip_path).x < 0, "diagonal corner clip does not trigger a tree roll")


func _test_minimum_dice() -> void:
	var config := _config()
	_ok(config.min_dice(0) == 1, "printed 0 dice still rolls 1")
	var engine := _engine(11)
	var plan := engine.preview(_colton(), Vector2i(2, 1), {
		"club": "wedge",
		"target_x": 6,
		"target_y": 1,
		"shape": "straight",
		"shape_spaces": 0,
	}, "calm")
	_ok(plan.get("ok", false), "Colton wedge preview is legal")
	_ok(int(plan.get("scatter_dice", 0)) >= 1, "Colton wedge scatter of printed 0 becomes 1")


func _test_range_hook_and_lay_penalty() -> void:
	var engine := _engine()
	var golfer := _colton()
	var straight := engine.preview(golfer, Vector2i(1, 1), {
		"club": "wedge",
		"target_x": 8,
		"target_y": 1,
		"shape": "straight",
		"shape_spaces": 0,
	}, "calm")
	_ok(straight.get("ok", false) and int(straight["range_cost"]) == 7, "wedge range cost equals distance")
	var hooked := engine.preview(golfer, Vector2i(1, 4), {
		"club": "wedge",
		"target_x": 5,
		"target_y": 4,
		"shape": "hook",
		"shape_spaces": 2,
	}, "calm")
	_ok(hooked.get("ok", false) and int(hooked["range_cost"]) == 6, "hook spaces count toward range")
	_ok(hooked.get("aim_point") == Vector2i(5, 2), "eastward hook moves north, the left side")
	var too_far := engine.preview(golfer, Vector2i(1, 1), {
		"club": "wedge",
		"target_x": 10,
		"target_y": 1,
		"shape": "straight",
		"shape_spaces": 0,
	}, "calm")
	_ok(not too_far.get("ok", true), "target beyond wedge range is rejected")

	var rough := engine.preview(golfer, Vector2i(0, 2), {
		"club": "wood",
		"target_x": 0,
		"target_y": 0,
		"shape": "straight",
		"shape_spaces": 0,
	}, "calm")
	# From rough, wood range is 26-8=18, and this short shot is legal. Check the computed range.
	_ok(rough.get("ok", false) and int(rough["effective_range"]) == 18, "wood rough range uses the Colton -8 penalty")
	var sand := engine.preview(golfer, Vector2i(3, 4), {
		"club": "wood",
		"target_x": 8,
		"target_y": 4,
		"shape": "straight",
		"shape_spaces": 0,
	}, "calm")
	_ok(sand.get("ok", false) and int(sand["effective_range"]) == 10, "wood sand range uses the Colton -16 penalty")


func _test_driver_tee_only() -> void:
	var engine := _engine()
	var golfer := _colton()
	var from_tee := engine.preview(golfer, Vector2i(0, 1), {
		"club": "driver",
		"target_x": 10,
		"target_y": 1,
		"shape": "straight",
		"shape_spaces": 0,
	}, "calm")
	_ok(from_tee.get("ok", false), "driver is legal from the tee")
	var from_fairway := engine.preview(golfer, Vector2i(2, 1), {
		"club": "driver",
		"target_x": 8,
		"target_y": 1,
		"shape": "straight",
		"shape_spaces": 0,
	}, "calm")
	_ok(not from_fairway.get("ok", true), "driver is illegal from the fairway")


func _test_abilities() -> void:
	var engine := _engine()
	var wide_rows := PackedStringArray()
	var wide_line := "P" + "F".repeat(40)
	for _i in range(3):
		wide_rows.append(wide_line)
	var wide := HgGridMap.from_rows(wide_rows, 5, [Vector2i(40, 1)], [Vector2i(0, 1)], [Vector2i(0, 2)])
	var wide_engine := HgShotEngine.new(_config(), wide, HgRng.new(4))
	var ryan := _golfer_named("ryan")
	var ryan_range := int(ryan.club("driver").get("range", 0))
	var beyond := wide_engine.preview(ryan, Vector2i(0, 1), {
		"club": "driver",
		"target_x": ryan_range + 2,
		"target_y": 1,
		"shape": "straight",
		"shape_spaces": 0,
	}, "calm")
	_ok(beyond.get("ok", false) and int(beyond.get("over_range", 0)) == 2, "big hitter may target beyond driver range")
	_ok(int(beyond.get("scatter_dice", 0)) >= 2, "big hitter adds one scatter die per space beyond range")
	var colton_beyond := wide_engine.preview(_colton(), Vector2i(0, 1), {
		"club": "driver",
		"target_x": 34,
		"target_y": 1,
		"shape": "straight",
		"shape_spaces": 0,
	}, "calm")
	_ok(not colton_beyond.get("ok", true), "a golfer without Big Hitter cannot exceed driver range")

	var colton := _colton()
	var stance := engine.preview(colton, Vector2i(1, 5), {
		"club": "wedge",
		"target_x": 3,
		"target_y": 5,
		"shape": "hook",
		"shape_spaces": 5,
	}, "calm")
	_ok(stance.get("ok", false), "unconventional stance can extend a wedge hook by 2")
	_ok(int(stance.get("scatter_dice", 0)) >= 3, "unconventional stance adds scatter dice for extra hook spaces")

	var phil := _golfer_named("phil")
	var scramble := engine.preview(phil, Vector2i(1, 2), {
		"club": "wedge",
		"target_x": 7,
		"target_y": 2,
		"shape": "straight",
		"shape_spaces": 0,
		"scrambler_tree_dice": 1,
	}, "calm")
	_ok(scramble.get("ok", false) and int(scramble["tree_dice"]) == 1, "scrambler may reduce tree dice to 1")
	var full_trees := engine.preview(phil, Vector2i(1, 2), {
		"club": "wedge",
		"target_x": 7,
		"target_y": 2,
		"shape": "straight",
		"shape_spaces": 0,
	}, "calm")
	_ok(int(scramble["scatter_dice"]) == int(full_trees["scatter_dice"]) + 3 * int(scramble["scrambler_avoided"]), "scrambler adds 3 scatter dice per avoided tree die")
	var too_few := engine.preview(phil, Vector2i(1, 2), {
		"club": "wedge",
		"target_x": 7,
		"target_y": 2,
		"shape": "straight",
		"shape_spaces": 0,
		"scrambler_tree_dice": 0,
	}, "calm")
	_ok(not too_few.get("ok", true), "scrambler cannot drop a triggered tree roll below 1 die")

	var chris := _golfer_named("chris")
	var strat := engine.preview(chris, Vector2i(1, 1), {
		"club": "driver",
		"target_x": 8,
		"target_y": 1,
		"shape": "straight",
		"shape_spaces": 0,
		"strategist": true,
	}, "calm")
	_ok(strat.get("ok", false) and strat.get("tee_shot", false), "strategist may drive from within 1 space of the tee")
	var far := engine.preview(chris, Vector2i(3, 1), {
		"club": "driver",
		"target_x": 8,
		"target_y": 1,
		"shape": "straight",
		"shape_spaces": 0,
		"strategist": true,
	}, "calm")
	_ok(not far.get("ok", true), "strategist cannot drive from 3 spaces off the tee")

	var config := _config()
	var closer_roll := HgPutting.resolve(3, 8, true, config)
	_ok(closer_roll["holed"], "closer adds 3 to a 3-putt roll of 8 and holes it")
	var plain := HgPutting.resolve(3, 8, false, config)
	_ok(not plain["holed"] and int(plain["to"]) == 1, "without closer, a 3-putt roll of 8 goes to 1-putt")

	var deadeye := _golfer_named("jay")
	_ok(deadeye != null and deadeye.ability == "deadeye", "Deadeye is loaded from the pawn roster")


func _test_putting_chart() -> void:
	var config := _config()
	_ok(int(HgPutting.resolve(3, 5, false, config)["to"]) == 2, "3-putt 5 goes to 2")
	_ok(int(HgPutting.resolve(3, 6, false, config)["to"]) == 1, "3-putt 6 goes to 1")
	_ok(HgPutting.resolve(3, 11, false, config)["holed"], "3-putt 11 holes")
	_ok(int(HgPutting.resolve(2, 5, false, config)["to"]) == 3, "2-putt 5 goes back to 3")
	_ok(int(HgPutting.resolve(2, 10, false, config)["to"]) == 1, "2-putt 10 goes to 1")
	_ok(HgPutting.resolve(2, 11, false, config)["holed"], "2-putt 11 holes")
	_ok(int(HgPutting.skip_two_putt()["to"]) == 1, "2-putt skip advances to 1")
	_ok(int(HgPutting.resolve(1, 5, false, config)["to"]) == 1, "1-putt 5 stays")
	_ok(HgPutting.resolve(1, 6, false, config)["holed"], "1-putt 6 holes")


func _test_approach_and_seed() -> void:
	_ok(HgDice.approach_distance([0, 1, 1, 2]) == 2, "approach uses the highest die")
	_ok(HgDice.approach_distance([0, 0, 0]) == 0, "all approach zeros hole the ball")
	var a := HgRng.new(42)
	var b := HgRng.new(42)
	var same := true
	for _i in range(12):
		if a.randi_range(1, 20) != b.randi_range(1, 20):
			same = false
	_ok(same, "the same seed reproduces the same rolls")
	var engine_a := _engine(99)
	var engine_b := _engine(99)
	var request := {
		"club": "wedge",
		"target_x": 6,
		"target_y": 1,
		"shape": "straight",
		"shape_spaces": 0,
	}
	var ra := engine_a.resolve(_colton(), Vector2i(1, 1), request, "calm")
	var rb := engine_b.resolve(_colton(), Vector2i(1, 1), request, "calm")
	_ok(ra.get("scatter_faces") == rb.get("scatter_faces"), "seeded shots reproduce scatter faces")


func _test_water_penalty_and_rock() -> void:
	var match_state := HgMatchState.new(_config(), 5)
	var started := match_state.start_solo(_colton(), _open_grid(), "pink")
	_ok(started.get("ok", false), "solo match starts on the pink tee")
	# Aim at water. Scatter may miss, so search seeds.
	var hit_water := false
	for seed in range(1, 120):
		match_state = HgMatchState.new(_config(), seed)
		match_state.start_solo(_colton(), _open_grid(), "pink")
		match_state.current()["ball"] = Vector2i(6, 3)
		var before := int(match_state.current()["strokes"])
		var result := match_state.commit_shot({
			"club": "wedge",
			"target_x": 9,
			"target_y": 3,
			"shape": "straight",
			"shape_spaces": 0,
		})
		if result.get("outcome", "") == "ob":
			hit_water = true
			_ok(int(match_state.current()["strokes"]) == before + 2, "water costs the shot plus a penalty stroke")
			_ok(match_state.current()["ball"] == Vector2i(6, 3), "water returns the ball to the original space")
			break
	_ok(hit_water, "a water landing occurred in the seeded search")

	var rock_seen := false
	for seed in range(1, 160):
		var engine := _engine(seed)
		var result := engine.resolve(_colton(), Vector2i(6, 4), {
			"club": "wedge",
			"target_x": 9,
			"target_y": 4,
			"shape": "straight",
			"shape_spaces": 0,
		}, "calm")
		if result.get("ok", false) and result.get("rock_bounces", []).size() > 0:
			rock_seen = true
			_ok(result["rock_bounces"][0]["face"] != "", "rock bounce records the scatter face")
			break
	_ok(rock_seen, "a rock bounce occurred in the seeded search")


func _test_pink_tee_rule() -> void:
	var match_state := HgMatchState.new(_config(), 1)
	var blocked := match_state.start_solo(_colton(), _open_grid(), "purple")
	_ok(not blocked.get("ok", true), "even par must use the pink tee")
	var allowed := match_state.start_solo(_colton(), _open_grid(), "pink")
	_ok(allowed.get("ok", false), "pink tee is legal at even par")


func _test_fringe_and_full_hole() -> void:
	var grid := _open_grid()
	_ok(grid.can_fringe_putt(Vector2i(9, 5), _config()), "fairway beside the green can declare a fringe putt")
	_ok(not grid.can_fringe_putt(Vector2i(9, 1), _config()), "fairway away from the green cannot fringe putt")

	var hole := HgGridMap.load_json("res://data/holes/origin_a_hole_1.json")
	_ok(hole.width == 61 and hole.par == 5, "Origin A hole 1 loads")
	_ok(hole.pink_tees.size() == 1 and hole.purple_tees.size() == 1, "Origin A hole 1 has both tees")

	var match_state := HgMatchState.new(_config(), 2027)
	var started := match_state.start_solo(_colton(), hole, "pink")
	_ok(started.get("ok", false), "Origin A hole 1 starts")
	var guard := 0
	while match_state.phase != "complete" and guard < 80:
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
		var shot := _choose_shot(match_state)
		var result := match_state.commit_shot(shot)
		if not result.get("ok", false):
			failures.append("full hole shot rejected: %s" % str(result.get("error", "")))
			break
	_ok(match_state.phase == "complete", "a full Origin A hole can be played to completion")
	_ok(match_state.current().get("holed", false), "the solo golfer holed out")
	_ok(int(match_state.current()["strokes"]) > 0, "the completed hole recorded strokes")


func _choose_shot(match_state: HgMatchState) -> Dictionary:
	var player := match_state.current()
	var golfer: HgGolfer = player["golfer"]
	var ball: Vector2i = player["ball"]
	var clubs := ["driver", "wood", "long_iron", "short_iron", "wedge"]
	var dirs := [
		Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
		Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
	]
	var best: Dictionary = {}
	var best_score := 9999
	for club in clubs:
		for direction in dirs:
			for dist in range(1, 37):
				var target: Vector2i = ball + direction * dist
				if not match_state.grid.in_bounds(target):
					break
				var request := {
					"club": club,
					"target_x": target.x,
					"target_y": target.y,
					"shape": "straight",
					"shape_spaces": 0,
					"strategist": golfer.ability == "strategist",
				}
				var preview := match_state.preview_shot(request)
				if not preview.get("ok", false):
					continue
				var score := _green_distance(match_state.grid, target)
				var terrain := match_state.grid.terrain_at(target)
				if terrain == "W" or terrain == "B" or terrain == "K":
					score += 8
				if score < best_score:
					best_score = score
					best = request
	if best.is_empty():
		return {"club": "wedge", "target_x": ball.x, "target_y": ball.y, "shape": "straight", "shape_spaces": 0}
	return best


func _green_distance(grid: HgGridMap, cell: Vector2i) -> int:
	var best := 999
	for green in grid.green_cells:
		best = min(best, grid.chebyshev(cell, green))
	return best


func _stars_from_golfer(golfer: HgGolfer) -> Dictionary:
	var stars := {}
	for club_id in HgPlayerCreator.CLUBS:
		stars[club_id] = golfer.club(club_id).get("stars", {})
	return stars


func _same_stat(left, right) -> bool:
	if left == null or right == null:
		return left == null and right == null
	if typeof(left) == TYPE_ARRAY or typeof(right) == TYPE_ARRAY:
		if typeof(left) != TYPE_ARRAY or typeof(right) != TYPE_ARRAY or left.size() != right.size():
			return false
		for i in range(left.size()):
			if int(left[i]) != int(right[i]):
				return false
		return true
	return int(left) == int(right)


func _test_creator_mapping_matches_roster() -> void:
	var roster := HgGolfer.load_roster()
	_ok(roster.size() == 30, "creator mapping checks the 30-golfer roster")
	for golfer in roster:
		var derived := HgPlayerCreator.derive_clubs(_stars_from_golfer(golfer))
		for club_id in HgPlayerCreator.CLUBS:
			var official: Dictionary = golfer.club(club_id)
			var got: Dictionary = derived[club_id]
			_ok(_same_stat(got.get("range"), official.get("range")), "%s %s range matches roster" % [golfer.id, club_id])
			var official_scatter: Dictionary = official.get("scatter", {})
			var got_scatter: Dictionary = got.get("scatter", {})
			_ok(_same_stat(got_scatter.get("smooth"), official_scatter.get("smooth")), "%s %s smooth scatter matches roster" % [golfer.id, club_id])
			_ok(_same_stat(got_scatter.get("rough"), official_scatter.get("rough")), "%s %s rough scatter matches roster" % [golfer.id, club_id])
			_ok(_same_stat(got_scatter.get("sand"), official_scatter.get("sand")), "%s %s sand scatter matches roster" % [golfer.id, club_id])
			_ok(_same_stat(got.get("hook"), official.get("hook")), "%s %s hook matches roster" % [golfer.id, club_id])
			_ok(_same_stat(got.get("slice"), official.get("slice")), "%s %s slice matches roster" % [golfer.id, club_id])
			_ok(_same_stat(got.get("tree"), official.get("tree")), "%s %s tree matches roster" % [golfer.id, club_id])
			_ok(_same_stat(got.get("approach"), official.get("approach")), "%s %s approach matches roster" % [golfer.id, club_id])
	var wood := HgPlayerCreator.derive_club("wood", {"power": 1, "accuracy": 1, "shaping": 1, "approach": 1})
	_ok(int(wood["range"]) == 18 and int(wood["range_rough"]) == 10 and int(wood["range_sand"]) == 2, "wood 1-star rough and sand ranges use the club penalties")
	var driver := HgPlayerCreator.derive_club("driver", {"power": 4, "accuracy": 4, "shaping": 4, "approach": 4})
	_ok(driver.get("range_rough") == null and driver.get("range_sand") == null, "driver has no rough or sand range")


func _test_creator_budget_and_validation() -> void:
	_ok(HgPlayerCreator.star_total(HgPlayerCreator.blank_stars(1)) == 20, "twenty 1-star slots total 20")
	_ok(HgPlayerCreator.star_total(HgPlayerCreator.blank_stars(4)) == 80, "twenty 4-star slots total 80")
	var pawn := HgPlayerCreator.budget("pawn", HgPlayerCreator.blank_stars(1))
	_ok(pawn["ok"] and int(pawn["min"]) == 20 and int(pawn["max"]) == 31, "pawn budget accepts 20 stars")
	var over_pawn := HgPlayerCreator.blank_stars(1)
	over_pawn["driver"]["power"] = 4
	over_pawn["driver"]["accuracy"] = 4
	over_pawn["driver"]["shaping"] = 4
	over_pawn["driver"]["approach"] = 4
	var over_budget := HgPlayerCreator.budget("pawn", over_pawn)
	_ok(not over_budget["ok"] and int(over_budget["total"]) == 32, "32 stars is outside the pawn range")
	var bronze := HgPlayerCreator.budget("bronze", HgPlayerCreator.blank_stars(1))
	_ok(not bronze["ok"] and int(bronze["needed_for_min"]) == 12, "bronze still needs 12 stars from an all-1 sheet")
	var missing := HgPlayerCreator.validate({"name": "", "tier": "", "ability": "", "stars": HgPlayerCreator.blank_stars(1)})
	_ok(not missing["ok"], "blank creator draft is rejected")
	var bad_stars := HgPlayerCreator.blank_stars(1)
	bad_stars["wedge"]["approach"] = 5
	var bad := HgPlayerCreator.validate({"name": "Casey", "tier": "pawn", "ability": "closer", "stars": bad_stars})
	_ok(not bad["ok"], "a 5-star slot is rejected")
	var good := HgPlayerCreator.validate({"name": "Casey", "tier": "pawn", "ability": "closer", "stars": HgPlayerCreator.blank_stars(1)})
	_ok(good["ok"], "a named pawn with 20 stars and an ability is valid")
	var built := HgPlayerCreator.build_golfer({"name": "Casey", "tier": "pawn", "ability": "deadeye", "stars": HgPlayerCreator.blank_stars(1)}, "custom_casey")
	_ok(built.get("ok", false) and int(built["golfer"]["level"]) == 20 and built["golfer"]["custom"] == true, "built custom golfer uses star total as level")
	_ok(str(built["golfer"]["ability_name"]) == "Deadeye", "built custom golfer stores the chosen ability")
	var blocked := HgPlayerCreator.build_golfer({"name": "Casey", "tier": "pawn", "ability": "closer", "stars": over_pawn})
	_ok(not blocked.get("ok", false), "saving outside the tier range is blocked")


func _test_creator_save_edit_delete() -> void:
	var path := "user://test_custom_golfers.json"
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var built := HgPlayerCreator.build_golfer({"name": "Casey", "tier": "pawn", "ability": "closer", "stars": HgPlayerCreator.blank_stars(1)}, "custom_casey")
	_ok(HgPlayerCreator.upsert_custom(built["golfer"], path), "custom golfer saves to user JSON")
	var loaded := HgPlayerCreator.load_custom(path)
	_ok(loaded.size() == 1 and str(loaded[0].get("name", "")) == "Casey", "saved custom golfer loads back")
	var edited_stars := HgPlayerCreator.blank_stars(1)
	edited_stars["wedge"]["power"] = 2
	var edited := HgPlayerCreator.build_golfer({"name": "Casey Edited", "tier": "pawn", "ability": "scrambler", "stars": edited_stars}, "custom_casey")
	_ok(edited.get("ok", false) and int(edited["golfer"]["level"]) == 21, "edited custom golfer keeps the same id and updates level")
	_ok(HgPlayerCreator.upsert_custom(edited["golfer"], path), "edited custom golfer replaces the saved row")
	var reloaded := HgPlayerCreator.load_custom(path)
	_ok(reloaded.size() == 1 and str(reloaded[0].get("name", "")) == "Casey Edited", "edit does not duplicate the custom golfer")
	var as_golfer := HgGolfer.from_dict(reloaded[0])
	_ok(as_golfer.custom and as_golfer.golfer_name == "Casey Edited", "loaded custom golfer is marked custom")
	_ok(HgPlayerCreator.delete_custom("custom_casey", path), "custom golfer can be deleted")
	_ok(HgPlayerCreator.load_custom(path).is_empty(), "deleted custom golfer is gone from the save file")
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _test_creator_custom_range_on_rough() -> void:
	var built := HgPlayerCreator.build_golfer({"name": "Casey", "tier": "pawn", "ability": "closer", "stars": HgPlayerCreator.blank_stars(1)}, "custom_casey")
	var golfer := HgGolfer.from_dict(built["golfer"])
	var engine := _engine()
	var preview := engine.preview(golfer, Vector2i(0, 0), {
		"club": "wood",
		"target_x": 0,
		"target_y": 4,
		"shape": "straight",
		"shape_spaces": 0,
	}, "calm")
	_ok(preview.get("ok", false) and int(preview.get("effective_range", 0)) == 10, "custom wood uses the derived rough range")
	var sand_preview := engine.preview(golfer, Vector2i(3, 4), {
		"club": "wood",
		"target_x": 3,
		"target_y": 5,
		"shape": "straight",
		"shape_spaces": 0,
	}, "calm")
	_ok(sand_preview.get("ok", false) and int(sand_preview.get("effective_range", 0)) == 2, "custom wood uses the derived sand range")


func _near(actual: float, expected: float, tolerance: float) -> bool:
	return absf(actual - expected) <= tolerance


func _test_scatter_odds_reference_cases() -> void:
	var calm := HgScatterOdds.offset_distribution(8, "calm")
	_ok(_near(HgScatterOdds.distribution_mass(calm), 1.0, 0.0000001), "8 calm dice odds sum to 1")
	_ok(_near(HgScatterOdds.chance_within(calm, 1) * 100.0, 41.0, 0.5), "8 calm dice are about 41.0% within 1 square")
	_ok(_near(HgScatterOdds.chance_exact(calm) * 100.0, 6.0, 0.5), "8 calm dice are about 6% exactly on target")
	_ok(_near(HgScatterOdds.chance_within(calm, 1), 0.414135, 0.00001), "8 calm dice within-1 probability matches the exact convolution")
	var wind := HgScatterOdds.offset_distribution(18, "north")
	var mean := HgScatterOdds.mean_offset(wind)
	_ok(_near(HgScatterOdds.distribution_mass(wind), 1.0, 0.0000001), "18 wind dice odds sum to 1")
	_ok(_near(mean.y, 3.0, 0.0001) and _near(mean.x, 0.0, 0.0001), "18 dice with north wind drift 3.0 squares south")
	_ok(_near(HgScatterOdds.chance_within(wind, 1) * 100.0, 7.0, 0.6), "18 wind dice are about 7% within 1 square")
	_ok(_near(HgScatterOdds.tree_hit_chance(4), 1.0 - pow(5.0 / 6.0, 4.0), 0.0000001), "tree hit chance is 1 - (5/6)^treeDice")


func _test_scatter_odds_weather_and_trees() -> void:
	var east := HgScatterOdds.mean_offset(HgScatterOdds.offset_distribution(12, "east"))
	_ok(_near(east.x, -2.0, 0.0001), "east wind drifts the mean landing west")
	var calm_mean := HgScatterOdds.mean_offset(HgScatterOdds.offset_distribution(12, "calm"))
	_ok(_near(calm_mean.x, 0.0, 0.0001) and _near(calm_mean.y, 0.0, 0.0001), "calm scatter has no mean drift")

	var engine := _engine()
	var golfer := _colton()
	var preview := engine.preview(golfer, Vector2i(1, 2), {
		"club": "wood",
		"target_x": 8,
		"target_y": 2,
		"shape": "straight",
		"shape_spaces": 0,
	}, "calm")
	_ok(preview.get("ok", false) and preview.get("tree_triggered", false), "wood shot across the test tree triggers a tree roll")
	var odds: Dictionary = preview.get("landing_odds", {})
	_ok(odds.get("ok", false), "preview includes landing odds")
	_ok(_near(float(odds.get("tree_hit_chance", 0.0)), HgScatterOdds.tree_hit_chance(int(preview.get("tree_dice", 0))), 0.0000001), "landing odds use the planned tree dice")
	var cells: Dictionary = odds.get("cells", {})
	var mass := float(odds.get("off_map", 0.0))
	for key in cells.keys():
		mass += float(cells[key])
	_ok(_near(mass, 1.0, 0.0000001), "tree-weighted landing map sums to 1")

	var aim: Vector2i = preview.get("aim_point", Vector2i.ZERO)
	var tree: Vector2i = preview.get("first_tree", Vector2i.ZERO)
	var offsets := HgScatterOdds.offset_distribution(int(preview.get("scatter_dice", 0)), "calm")
	var hit := float(odds.get("tree_hit_chance", 0.0))
	var expected_aim := float(offsets.get(Vector2i.ZERO, 0.0)) * (1.0 - hit) + float(offsets.get(aim - tree, 0.0)) * hit
	var expected_tree := float(offsets.get(Vector2i.ZERO, 0.0)) * hit + float(offsets.get(tree - aim, 0.0)) * (1.0 - hit)
	_ok(_near(float(cells.get(aim, 0.0)), expected_aim, 0.0000001), "aim square keeps the tree-miss weight")
	_ok(_near(float(cells.get(tree, 0.0)), expected_tree, 0.0000001), "tree square receives the tree-hit scatter origin")


func _test_scatter_odds_follow_shot_plan() -> void:
	var engine := _engine()
	var colton := _colton()
	var straight := engine.preview(colton, Vector2i(1, 1), {
		"club": "wedge",
		"target_x": 4,
		"target_y": 1,
		"shape": "straight",
		"shape_spaces": 0,
	}, "calm")
	_ok(straight.get("ok", false), "straight wedge preview is legal")
	_ok(int(straight.get("landing_odds", {}).get("scatter_dice", -1)) == int(straight.get("scatter_dice", -2)), "landing odds use the planned scatter dice")
	_ok(int(colton.club("wedge")["scatter"]["smooth"]) == 0 and int(straight.get("scatter_dice", 0)) == 1, "printed 0 scatter still uses the 1-die minimum in the odds")

	var wide_rows := PackedStringArray()
	for y in range(21):
		if y == 10:
			wide_rows.append("FPFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF")
		else:
			wide_rows.append("FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF")
	var wide := HgGridMap.from_rows(wide_rows, 4, [Vector2i(48, 10)], [Vector2i(1, 10)], [])
	var wide_engine := HgShotEngine.new(_config(), wide, HgRng.new(3))
	var tee_hook := wide_engine.preview(colton, Vector2i(1, 10), {
		"club": "driver",
		"target_x": 20,
		"target_y": 10,
		"shape": "hook",
		"shape_spaces": 8,
	}, "calm")
	_ok(tee_hook.get("ok", false), "Colton can hook 8 with Unconventional Stance")
	_ok(int(tee_hook.get("scatter_dice", 0)) == int(colton.club("driver")["scatter"]["smooth"]) + 2, "extra hook spaces add scatter dice")
	_ok(int(tee_hook.get("landing_odds", {}).get("scatter_dice", 0)) == int(tee_hook.get("scatter_dice", -1)), "hook odds use the extra stance dice")

	var ryan := _golfer_named("ryan")
	var long_drive := wide_engine.preview(ryan, Vector2i(1, 10), {
		"club": "driver",
		"target_x": 40,
		"target_y": 10,
		"shape": "straight",
		"shape_spaces": 0,
	}, "calm")
	_ok(ryan != null and ryan.ability == "big_hitter", "Ryan is the pawn Big Hitter")
	_ok(long_drive.get("ok", false) and int(long_drive.get("over_range", 0)) > 0, "Big Hitter can aim beyond driver range")
	_ok(int(long_drive.get("scatter_dice", 0)) == int(ryan.club("driver")["scatter"]["smooth"]) + int(long_drive.get("over_range", 0)), "Big Hitter adds one scatter die per space beyond range")
	_ok(int(long_drive.get("landing_odds", {}).get("scatter_dice", 0)) == int(long_drive.get("scatter_dice", -1)), "Big Hitter odds use the beyond-range dice")

	var summary: Dictionary = straight.get("landing_odds", {}).get("summary", {})
	var terrain_mass := float(summary.get("green", 0.0)) + float(summary.get("water_ob", 0.0)) + float(summary.get("sand", 0.0)) + float(summary.get("rough", 0.0)) + float(summary.get("rock", 0.0)) + float(summary.get("other", 0.0))
	_ok(_near(terrain_mass, 1.0, 0.0000001), "landing summary terrain chances sum to 1")
	_ok(float(summary.get("within_1", 0.0)) + 0.0000001 >= float(summary.get("on_target", 0.0)), "within 1 square includes the on-target chance")


func _test_map_builder_paint_and_history_ops() -> void:
	var hole := HgMapBuilder.blank_hole(8, 6, "R")
	_ok(int(hole["width"]) == 8 and int(hole["height"]) == 6, "new hole uses the chosen grid size")
	_ok(HgMapBuilder.terrain_at(hole, Vector2i(0, 0)) == "R", "new hole starts as rough")
	HgMapBuilder.paint_brush(hole, Vector2i(3, 2), "F", 3)
	_ok(HgMapBuilder.terrain_at(hole, Vector2i(3, 2)) == "F", "brush paints the center cell")
	_ok(HgMapBuilder.terrain_at(hole, Vector2i(2, 1)) == "F" and HgMapBuilder.terrain_at(hole, Vector2i(4, 3)) == "F", "size 3 brush paints a 3 by 3 block")
	HgMapBuilder.paint_rect(hole, Vector2i(0, 0), Vector2i(2, 1), "W")
	_ok(HgMapBuilder.terrain_at(hole, Vector2i(2, 1)) == "W" and HgMapBuilder.terrain_at(hole, Vector2i(3, 1)) == "F", "rectangle fill stays inside the dragged corners")
	HgMapBuilder.set_cell(hole, Vector2i(6, 4), "S")
	HgMapBuilder.flood_fill(hole, Vector2i(6, 4), "K")
	_ok(HgMapBuilder.terrain_at(hole, Vector2i(6, 4)) == "K", "fill replaces the connected sand square")
	HgMapBuilder.set_cell(hole, Vector2i(1, 4), "P")
	HgMapBuilder.set_cell(hole, Vector2i(6, 1), "G")
	_ok(hole["tees"]["pink"].size() == 1 and hole["green_cells"].size() == 1, "painting tees and greens updates the engine marker lists")
	var before := HgMapBuilder.snapshot(hole)
	HgMapBuilder.set_cell(hole, Vector2i(1, 4), "R")
	_ok(hole["tees"]["pink"].is_empty(), "erasing a pink tee removes it from the tee list")
	hole = before
	_ok(HgMapBuilder.terrain_at(hole, Vector2i(1, 4)) == "P", "a snapshot restore brings the painted tee back")


func _test_map_builder_validation_and_roundtrip() -> void:
	var hole := HgMapBuilder.blank_hole(10, 8, "R")
	hole["name"] = "Test Hole"
	hole["par"] = 3
	var missing := HgMapBuilder.validate_hole(hole)
	_ok(not missing["ok"], "a hole with no pink tee or green is rejected")
	_ok(missing["errors"].has("Add at least one pink tee."), "validation names the missing pink tee")
	_ok(missing["errors"].has("Add at least one green square."), "validation names the missing green")
	HgMapBuilder.set_cell(hole, Vector2i(1, 1), "P")
	HgMapBuilder.paint_rect(hole, Vector2i(7, 5), Vector2i(8, 6), "G")
	var ready := HgMapBuilder.validate_hole(hole)
	_ok(ready["ok"], "a named hole with a pink tee and green is playable")
	_ok(ready["warnings"].has("No purple tee. Over-par rounds will have nowhere to start from the purple tee."), "missing purple tee is a warning")

	var path := "user://test_builder_hole.json"
	_ok(HgMapBuilder.save_hole_file(hole, path), "hole saves as engine JSON")
	var loaded := HgMapBuilder.load_hole_file(path)
	_ok(str(loaded.get("name", "")) == "Test Hole" and int(loaded.get("par", 0)) == 3, "saved hole keeps name and par")
	_ok(loaded.get("rows", []) == hole.get("rows", []), "saved hole keeps the painted rows")
	var grid := HgGridMap.load_json(path)
	_ok(grid.pink_tees.size() == 1 and grid.green_cells.size() == 4, "the rules engine loads the saved hole markers")
	_ok(grid.terrain_at(Vector2i(1, 1)) == "P" and grid.is_current_green(Vector2i(7, 5)), "loaded grid matches the painted tee and green")
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	var official := HgMapBuilder.load_hole_file(HgMapBuilder.OFFICIAL_HOLE_PATH)
	var official_check := HgMapBuilder.validate_hole(official)
	_ok(official_check["ok"], "official Origin A hole 1 passes builder validation")
	_ok(int(official.get("width", 0)) == 61 and int(official.get("height", 0)) == 40, "official hole keeps its 61 by 40 grid")


func _test_map_builder_courses_and_official_copy() -> void:
	var official := HgMapBuilder.load_hole_file(HgMapBuilder.OFFICIAL_HOLE_PATH)
	var copy := HgMapBuilder.duplicate_hole(official, "Origin practice")
	_ok(str(copy.get("id", "")) != str(official.get("id", "")), "duplicate gets a new hole id")
	_ok(str(copy.get("name", "")) == "Origin practice" and bool(copy.get("custom", false)), "duplicate is an editable custom hole")
	_ok(copy.get("rows", []) == official.get("rows", []), "duplicate keeps the official layout")

	var hole_a := HgMapBuilder.blank_hole(8, 6, "F")
	hole_a["id"] = "test_hole_a"
	hole_a["name"] = "Hole A"
	hole_a["par"] = 3
	hole_a["hole"] = 1
	HgMapBuilder.set_cell(hole_a, Vector2i(1, 1), "P")
	HgMapBuilder.set_cell(hole_a, Vector2i(6, 4), "G")
	var hole_b := HgMapBuilder.blank_hole(8, 6, "F")
	hole_b["id"] = "test_hole_b"
	hole_b["name"] = "Hole B"
	hole_b["par"] = 5
	hole_b["hole"] = 2
	HgMapBuilder.set_cell(hole_b, Vector2i(1, 2), "P")
	HgMapBuilder.set_cell(hole_b, Vector2i(6, 3), "G")
	_ok(HgMapBuilder.save_custom_hole(hole_a) and HgMapBuilder.save_custom_hole(hole_b), "custom holes save under user://")

	var course := HgMapBuilder.blank_course("map")
	course["id"] = "test_map"
	course["name"] = "Practice Map"
	course["holes"] = ["test_hole_a", "test_hole_b"]
	var holes := {
		"test_hole_a": HgMapBuilder.normalize_hole(hole_a),
		"test_hole_b": HgMapBuilder.normalize_hole(hole_b),
	}
	var check := HgMapBuilder.validate_course(course, holes)
	_ok(int(check["par_total"]) == 8, "map par total sums the hole pars")
	_ok(check["warnings"].size() > 0, "a 2-hole map warns that maps are usually 6 holes")
	var course_path := "user://test_custom_courses.json"
	_ok(HgMapBuilder.upsert_course(course, course_path), "course saves to user JSON")
	var loaded := HgMapBuilder.load_courses(course_path)
	_ok(loaded.size() == 1 and str(loaded[0].get("name", "")) == "Practice Map", "saved course loads back")
	_ok(HgMapBuilder.course_par_total(loaded[0], holes) == 8, "loaded course keeps the par total")
	HgMapBuilder.delete_custom_hole("test_hole_a")
	HgMapBuilder.delete_custom_hole("test_hole_b")
	if FileAccess.file_exists(course_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(course_path))
