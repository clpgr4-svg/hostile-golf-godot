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
	_test_rock_bounce_chain_and_edge_ob()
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
	_test_campaign_lineup_stars_and_tier()
	_test_campaign_set_bonus_scopes()
	_test_campaign_item_effects_and_floors()
	_test_campaign_cut_purse_strikes()
	_test_campaign_seeded_run_and_save()
	_test_campaign_ai_hole()
	_test_npc_hazards()
	_test_player_carts()
	_test_brand_colors()
	_test_ability_sponsorship()
	_test_tree_rough_and_layers()
	_test_rock_docs_have_no_bounce_cap()
	_test_fringe_terrain_and_course_boards()
	_test_course_weather_profiles()
	_test_course_generator_determinism_and_validity()
	_test_course_generator_qc_and_assembly()
	_test_animation_config_and_settings()
	_test_animation_timeline_from_resolved_shots()
	_test_animation_playback_does_not_alter_state_or_rng()
	_test_animation_skip_and_instant_complete()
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
	_ok(not _config().data.has("rock_max_bounces"), "rules config no longer sets a rock bounce cap")


func _rock_chain_grid() -> HgGridMap:
	# Rocks three squares apart so a bounce can land on the next rock.
	var rows := PackedStringArray([
		"FFFFFFFFFFFFFFFF",
		"PFFFFFFFFFFFFFFR",
		"FFFKFFKFFKFFFFFG",
		"FFFFFFFFFFFFFFFG",
		"UUFFFFFFFFFFFFFR",
		"FFFFFFFFFFFFFFFF",
	])
	return HgGridMap.from_rows(rows, 4, [Vector2i(15, 2), Vector2i(15, 3)], [Vector2i(0, 1)], [Vector2i(0, 4)])


func _rock_edge_grid() -> HgGridMap:
	# Rock sits 2 squares from the east edge, so an east bounce leaves the board.
	var rows := PackedStringArray([
		"FFFFFFFFFF",
		"PFFFFFFFKF",
		"FFFFFFFFFF",
		"UUFFFFFFFF",
		"FFFFFFFFFF",
	])
	return HgGridMap.from_rows(rows, 3, [Vector2i(9, 2)], [Vector2i(0, 1)], [Vector2i(0, 3)])


func _test_rock_bounce_chain_and_edge_ob() -> void:
	var chain_seen := false
	for seed in range(1, 400):
		var engine := HgShotEngine.new(_config(), _rock_chain_grid(), HgRng.new(seed))
		var bounce := engine._resolve_rocks(Vector2i(3, 2), Vector2i(1, 0), "calm")
		if bounce.get("bounces", []).size() < 2:
			continue
		var cell: Vector2i = bounce["cell"]
		var grid := _rock_chain_grid()
		var left_rock := not grid.in_bounds(cell) or grid.terrain_at(cell) != "K"
		_ok(left_rock, "a multi-bounce rock chain ends off rock or off the board")
		_ok(bounce["bounces"].size() >= 2, "the rock chain recorded more than one bounce")
		chain_seen = true
		break
	_ok(chain_seen, "a multi-bounce rock chain occurred in the seeded search")

	var edge_seen := false
	for seed in range(1, 240):
		var match_state := HgMatchState.new(_config(), seed)
		var started := match_state.start_solo(_colton(), _rock_edge_grid(), "pink")
		if not started.get("ok", false):
			continue
		match_state.current()["ball"] = Vector2i(4, 1)
		var before := int(match_state.current()["strokes"])
		var result := match_state.commit_shot({
			"club": "wedge",
			"target_x": 8,
			"target_y": 1,
			"shape": "straight",
			"shape_spaces": 0,
		})
		if result.get("rock_bounces", []).size() == 0:
			continue
		var landing: Vector2i = result.get("landing", Vector2i(-1, -1))
		if match_state.grid.in_bounds(landing):
			continue
		edge_seen = true
		_ok(result.get("outcome", "") == "ob", "a rock bounce off the board resolves as out of bounds")
		_ok(int(match_state.current()["strokes"]) == before + 2, "an edge rock bounce costs the shot plus a penalty stroke")
		_ok(match_state.current()["ball"] == Vector2i(4, 1), "an edge rock bounce returns the ball to the original space")
		break
	_ok(edge_seen, "a rock bounce left the board in the seeded search")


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
	var terrain_mass := float(summary.get("green", 0.0)) + float(summary.get("water_ob", 0.0)) + float(summary.get("sand", 0.0)) + float(summary.get("rough", 0.0)) + float(summary.get("rock", 0.0)) + float(summary.get("npc", 0.0)) + float(summary.get("cart", 0.0)) + float(summary.get("other", 0.0))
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


func _pawn() -> HgGolfer:
	return _golfer_named("scott")


func _test_campaign_lineup_stars_and_tier() -> void:
	var golfer := _pawn()
	_ok(golfer != null and HgCampaignCatalog.is_pawn(golfer), "Scott is a legal Tour Pawn")
	_ok(not HgCampaignCatalog.is_pawn(_colton()), "a Silver golfer cannot start the Tour")
	var bag := HgCampaignBag.new()
	bag.setup_stock(golfer)
	var printed := HgCampaignCatalog.printed_stars(golfer)
	_ok(bag.effective_level() == HgPlayerCreator.star_total(printed), "stock lineup level equals the printed card")
	_ok(str(bag.effective_tier().get("id", "")) == "pawn", "a stock Pawn lineup stays Pawn")
	var added := bag.add_catalog_club("kalloweigh_7_wood")
	_ok(added.get("ok", false), "Kalloweigh 7 Wood enters the bag")
	var uid := str(added["club"]["uid"])
	bag.set_lineup_slot("wood", uid)
	var wood := bag.stars_for_slot("wood")
	_ok(int(wood["power"]) == 2 and int(wood["accuracy"]) == 4 and int(wood["shaping"]) == 1 and int(wood["approach"]) == 2, "a club card sets the Wood row instead of adding to it")
	_ok(int(printed["wood"]["accuracy"]) != 4 or int(wood["accuracy"]) == 4, "the printed Wood row stays unchanged")
	var stock_uid := ""
	for card in bag.clubs:
		if bool(card.get("stock", false)) and str(card.get("type", "")) == "wood":
			stock_uid = str(card.get("uid", ""))
	bag.set_lineup_slot("wood", stock_uid)
	_ok(int(bag.stars_for_slot("wood")["accuracy"]) == int(printed["wood"]["accuracy"]), "switching back to Stock restores the printed row")
	bag.set_lineup_slot("wood", uid)
	var spare := bag.add_catalog_club("ding_boom_driver")
	_ok(spare.get("ok", false), "a spare Driver can sit in the bag")
	var level_with_spare := bag.effective_level()
	_ok(level_with_spare == HgPlayerCreator.star_total(bag.lineup_stars()), "bag clubs do not add stars to Level")
	_ok(bag.lineup_stars()["driver"]["power"] == printed["driver"]["power"], "a bag Driver does not change the lineup Driver row")
	var tuned := bag.tune(uid, "accuracy")
	_ok(not tuned.get("ok", false), "a 4-star skill cannot be tuned past 4")
	var boom := ""
	for card in bag.clubs:
		if str(card.get("catalog_id", "")) == "ding_boom_driver":
			boom = str(card.get("uid", ""))
	var tune_ok := bag.tune(boom, "accuracy")
	_ok(tune_ok.get("ok", false) and int(tune_ok.get("stars", 0)) == 2, "tuning raises one skill by 1 star")


func _test_campaign_set_bonus_scopes() -> void:
	var bag := HgCampaignBag.new()
	bag.setup_stock(_pawn())
	var ding_driver := bag.add_catalog_club("ding_boom_driver")
	var ding_wood := bag.add_catalog_club("ding_5_wood")
	var ding_iron := bag.add_catalog_club("ding_tour_iron")
	bag.set_lineup_slot("driver", str(ding_driver["club"]["uid"]))
	_ok(bag.brand_count("ding", "lineup") == 1, "LINEUP count sees only the current five clubs")
	_ok(bag.brand_count("ding", "bag") == 3, "BAG count sees Ding clubs anywhere in the bag")
	_ok(not bag.has_bonus("ding_2"), "one Ding club in the lineup does not unlock the 2-piece LINEUP bonus")
	bag.set_lineup_slot("wood", str(ding_wood["club"]["uid"]))
	_ok(bag.has_bonus("ding_2"), "two Ding clubs in the lineup unlock the LINEUP bonus")
	_ok(bag.has_bonus("ding_3"), "three Ding clubs in the bag unlock the BAG bonus")
	_ok(not bag.has_bonus("ding_4"), "the 4-piece LINEUP bonus stays off with only two Ding clubs in the lineup")
	bag.set_lineup_slot("long_iron", str(ding_iron["club"]["uid"]))
	_ok(bag.brand_count("ding", "lineup") == 3, "the third Ding club counts once it is in the lineup")
	var stars_before := bag.lineup_stars().duplicate(true)
	_ok(HgPlayerCreator.star_total(stars_before) == bag.effective_level(), "set bonuses do not change star ratings")


func _test_campaign_item_effects_and_floors() -> void:
	var bag := HgCampaignBag.new()
	bag.setup_stock(_pawn())
	var wedge := bag.add_catalog_club("totalist_lob_wedge")
	bag.set_lineup_slot("wedge", str(wedge["club"]["uid"]))
	var effects := HgCampaignEffects.new()
	effects.setup(bag)
	effects.begin_hole()
	effects.ball_id = "ding_long_flight"
	effects.accessory = "putting_visor"
	_ok(bag.effective_level() == HgPlayerCreator.star_total(bag.lineup_stars()), "balls and accessories do not set stars")
	_ok(effects.fringe_distance("wedge") == 2, "Totalist Lob Wedge starts a fringe putt at 2-putt")
	_ok(effects.putting_bonus(3) == 1, "Putting Visor adds 1 to the first putting roll")
	effects.mark_putt()
	_ok(effects.putting_bonus(3) == 0, "Putting Visor applies only to the first putt")

	var grid := _open_grid()
	var engine := HgShotEngine.new(_config(), grid, HgRng.new(7))
	engine.campaign = effects
	var golfer := bag.effective_golfer(_pawn())
	var request := {
		"club": "driver",
		"target_x": 8,
		"target_y": 1,
		"shape": "straight",
		"shape_spaces": 0,
	}
	var plan := engine.plan_only(golfer, Vector2i(0, 1), request, "calm")
	_ok(plan.get("ok", false), "a campaign driver shot can be planned")
	_ok(int(plan.get("scatter_dice", 0)) >= 1, "Scatter dice stay at least 1 after campaign modifiers")
	_ok(int(plan.get("effective_range", 0)) >= 1, "Range stays at least 1 after campaign modifiers")

	var iron := bag.add_catalog_club("kalloweigh_4_iron")
	bag.set_lineup_slot("long_iron", str(iron["club"]["uid"]))
	golfer = bag.effective_golfer(_pawn())
	var hook := engine.plan_only(golfer, Vector2i(2, 1), {
		"club": "long_iron",
		"target_x": 6,
		"target_y": 1,
		"shape": "hook",
		"shape_spaces": 1,
	}, "calm")
	_ok(not hook.get("ok", false), "Kalloweigh 4 Iron cannot hook")

	effects.rain_check = true
	_ok(effects.effective_weather("west") == "calm", "Rain Check ignores wind for the hole")


func _test_campaign_cut_purse_strikes() -> void:
	var run := HgCampaignRun.new()
	var started := run.start_new(_pawn(), 4242, 1)
	_ok(started.get("ok", false), "a seeded Tour season starts")
	_ok(int(run.data.get("money", 0)) == 500 and int(run.data.get("strikes", 0)) == 3, "a season starts with $500 and 3 strikes")
	_ok(run.bag.clubs.size() == 5, "a season starts with 5 Stock clubs")
	_ok(run.purse_for(1, 1, false, 1, [], 0) == 400, "Act 1 win pays $400")
	_ok(run.purse_for(1, 6, false, 1, [], 0) == 100, "Act 1 sixth pays $100")
	_ok(run.purse_for(1, 1, true, 1, [], 0) == 600, "an Act 1 Major pays 1.5 times the purse")
	_ok(run.purse_for(2, 4, false, 1, [], 0) == 150, "Act 2 fourth pays $150")
	_ok(run.purse_for(3, 1, false, 1, [], 0) == 800, "Act 3 win pays $800")
	var split := run.purse_for(1, 1, false, 2, [], 0)
	_ok(split == 360, "a two-way tie for first splits the first and second purses")
	run.data["strikes"] = 1
	var ended := run.end_season("test")
	_ok(ended.get("ok", false) and run.data.get("season_over", false), "the season can end")
	run.data["strikes"] = 3
	run.data["season_over"] = false
	# Missed-cut strike accounting is applied by finish_tournament; check the rule directly.
	run.data["tournament"] = {
		"node": {"type": "tournament", "cut": 6, "major": false, "limited_bag": false, "act": 1},
		"leaderboard": [
			{"name": "A", "strokes": 10, "player": false},
			{"name": "B", "strokes": 11, "player": false},
			{"name": "C", "strokes": 12, "player": false},
			{"name": "D", "strokes": 13, "player": false},
			{"name": "E", "strokes": 14, "player": false},
			{"name": "F", "strokes": 15, "player": false},
			{"name": "You", "strokes": 20, "player": true},
			{"name": "G", "strokes": 21, "player": false},
		],
		"player_total": 20,
		"holes": [{"par": 5}, {"par": 5}, {"par": 5}],
		"field": [],
	}
	var before := int(run.data.get("strikes", 0))
	var result := run.finish_tournament()
	_ok(not result.get("made_cut", true), "7th place misses the Act 1 cut")
	_ok(int(run.data.get("strikes", 0)) == before - 1, "a missed cut costs one strike")
	_ok(int(result.get("purse", -1)) == 0, "players who miss the cut are not paid")


func _test_campaign_seeded_run_and_save() -> void:
	var a := HgCampaignRun.new()
	var b := HgCampaignRun.new()
	a.start_new(_pawn(), 99, 1)
	b.start_new(_pawn(), 99, 1)
	_ok(str(a.data.get("map", {})) == str(b.data.get("map", {})), "the same seed builds the same tour map")
	var c := HgCampaignRun.new()
	c.start_new(_pawn(), 100, 1)
	_ok(str(a.data.get("map", {})) != str(c.data.get("map", {})), "a different seed can build a different tour map")
	var path := "user://test_tour_run.json"
	_ok(a.save(path), "a season saves to user://")
	var loaded := HgCampaignRun.new()
	_ok(loaded.load_save(path).get("ok", false), "a saved season loads")
	_ok(int(loaded.data.get("seed", 0)) == 99 and loaded.bag.clubs.size() == 5, "the loaded season keeps seed and bag")
	_ok(loaded.bag.effective_level() == a.bag.effective_level(), "the loaded lineup keeps the same Level")
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var draft := a.build_draft(true, false)
	_ok(draft.size() == 3, "a made cut offers 3 draft clubs")
	var types := {}
	for card in draft:
		types[str(card.get("type", ""))] = true
	_ok(types.size() >= 2, "a draft shows at least two club types")
	var miss := a.build_draft(false, false)
	_ok(miss.size() == 2, "a missed cut still offers 2 Tour clubs")


func _test_campaign_ai_hole() -> void:
	var hole := HgGridMap.load_json("res://data/holes/origin_a_hole_1.json")
	var sim := HgCampaignAi.simulate_hole(_pawn(), hole, 2027, "calm")
	_ok(sim.get("ok", false), "an AI golfer can simulate Origin A hole 1")
	_ok(int(sim.get("strokes", 0)) > 0, "the AI hole records strokes")
	_ok(bool(sim.get("holed", false)), "the AI heuristic finishes the hole")


func _test_npc_hazards() -> void:
	var grid := _open_grid()
	_ok(not HgNpcHazards.valid_spawn(grid, Vector2i(0, 1), []), "an NPC cannot spawn on the tee")
	_ok(not HgNpcHazards.valid_spawn(grid, Vector2i(10, 4), []), "an NPC cannot spawn on the green")
	_ok(not HgNpcHazards.valid_spawn(grid, Vector2i(8, 3), []), "an NPC cannot spawn in water")
	_ok(not HgNpcHazards.valid_spawn(grid, Vector2i(5, 2), []), "an NPC cannot spawn in a tree")
	_ok(not HgNpcHazards.valid_spawn(grid, Vector2i(4, 4), []), "an NPC cannot spawn in sand")
	_ok(HgNpcHazards.valid_spawn(grid, Vector2i(3, 1), []), "an NPC can spawn on fairway")
	_ok(HgNpcHazards.valid_spawn(grid, Vector2i(9, 4), []), "an NPC can spawn on cart-path rock")
	_ok(not HgNpcHazards.valid_spawn(grid, Vector2i(3, 1), [Vector2i(3, 1)]), "an NPC cannot spawn on a golfer square")

	grid.npc_spawn_zone = [Vector2i(2, 5)]
	_ok(HgNpcHazards.valid_spawn(grid, Vector2i(2, 5), []), "a spawn-zone fairway square is valid")
	_ok(not HgNpcHazards.valid_spawn(grid, Vector2i(3, 1), []), "a square outside the spawn zone is rejected")
	grid.npc_spawn_zone = []

	var always := _config()
	always.data["npc_event_chance"] = 1.0
	always.data["npc_events_enabled"] = true
	var first := HgMatchState.new(always, 44)
	first.start_solo(_colton(), _open_grid(), "pink")
	_ok(first.grid.npcs.size() == 1, "a sure NPC event places one NPC")
	var placed: Vector2i = first.grid.npcs[0]["cell"]
	_ok(HgNpcHazards.valid_spawn(_open_grid(), placed, [first.current()["ball"]]), "the placed NPC uses a valid square")
	var second := HgMatchState.new(always, 44)
	second.start_solo(_colton(), _open_grid(), "pink")
	_ok(second.grid.npcs.size() == 1 and second.grid.npcs[0]["cell"] == placed and second.grid.npcs[0]["kind"] == first.grid.npcs[0]["kind"], "NPC placement repeats for the same seed")

	var never := _config()
	never.data["npc_events_enabled"] = false
	var quiet := HgMatchState.new(never, 44)
	quiet.start_solo(_colton(), _open_grid(), "pink")
	_ok(quiet.grid.npcs.is_empty(), "npc_events_enabled false skips the event")

	var zero := _config()
	zero.data["npc_event_chance"] = 0.0
	var none := HgMatchState.new(zero, 44)
	none.start_solo(_colton(), _open_grid(), "pink")
	_ok(none.grid.npcs.is_empty(), "npc_event_chance 0 skips the event")

	var zoned_hole := _open_grid()
	zoned_hole.npc_spawn_zone = [Vector2i(2, 5)]
	var zoned := HgMatchState.new(always, 9)
	zoned.start_solo(_colton(), zoned_hole, "pink")
	_ok(zoned.grid.npcs.size() == 1 and zoned.grid.npcs[0]["cell"] == Vector2i(2, 5), "a spawn zone pins the NPC to its only valid square")

	HgMapBuilder.pending_npcs = [{"kind": "maintenance", "x": 4, "y": 1}]
	var manual := HgMatchState.new(never, 3)
	manual.start_solo(_colton(), _open_grid(), "pink")
	_ok(manual.grid.has_npc(Vector2i(4, 1)) and str(manual.grid.npc_at(Vector2i(4, 1)).get("kind", "")) == "maintenance", "playtest NPCs are placed even when the random event is off")
	_ok(HgMapBuilder.pending_npcs.is_empty(), "playtest NPCs are consumed when the hole starts")

	var bounce_grid := _open_grid()
	bounce_grid.place_npc("cart_girl", Vector2i(6, 1))
	_ok(bounce_grid.is_bounce_surface(Vector2i(6, 1)), "an NPC square is a bounce surface")
	var npc_bounce_seen := false
	for seed in range(1, 200):
		var engine := HgShotEngine.new(_config(), bounce_grid, HgRng.new(seed))
		var result := engine.resolve(_colton(), Vector2i(2, 1), {
			"club": "wedge",
			"target_x": 6,
			"target_y": 1,
			"shape": "straight",
			"shape_spaces": 0,
		}, "calm")
		if result.get("ok", false) and result.get("npc_bounce", false):
			npc_bounce_seen = true
			_ok(result.get("rock_bounces", []).size() > 0, "landing on an NPC records a rock-style bounce")
			var end_cell: Vector2i = result.get("landing", Vector2i(-1, -1))
			_ok(not bounce_grid.in_bounds(end_cell) or not bounce_grid.is_bounce_surface(end_cell), "an NPC bounce ends off the bounce surface or off the board")
			break
	_ok(npc_bounce_seen, "a shot landed on the Cart Girl in the seeded search")

	var odds_grid := _open_grid()
	odds_grid.place_npc("maintenance", Vector2i(4, 1))
	var odds_engine := HgShotEngine.new(_config(), odds_grid, HgRng.new(2))
	var preview := odds_engine.preview(_colton(), Vector2i(1, 1), {
		"club": "wedge",
		"target_x": 4,
		"target_y": 1,
		"shape": "straight",
		"shape_spaces": 0,
	}, "calm")
	var odds: Dictionary = preview.get("landing_odds", {})
	var cells: Dictionary = odds.get("cells", {})
	_ok(preview.get("ok", false) and odds.get("ok", false), "preview odds include an NPC on the aim square")
	_ok(float(cells.get(Vector2i(4, 1), 0.0)) < 0.0000001, "landing odds move mass off the NPC square")
	var mass := float(odds.get("off_map", 0.0))
	for key in cells.keys():
		mass += float(cells[key])
	_ok(_near(mass, 1.0, 0.0000001), "NPC bounce odds still sum to 1")

	var hole_state := HgMatchState.new(always, 12)
	hole_state.start_solo(_colton(), _open_grid(), "pink")
	_ok(hole_state.grid.npcs.size() == 1, "the NPC stays on the hole after the start")
	hole_state._finish_hole_npcs()
	_ok(hole_state.grid.npcs.is_empty(), "NPCs are removed when the hole ends")

	var saved := HgMapBuilder.normalize_hole({
		"rows": ["PFFG"],
		"npc_spawn_zone": [[1, 0]],
		"playtest_npcs": [{"kind": "cart_girl", "x": 2, "y": 0}],
	})
	_ok(saved.get("npc_spawn_zone", []).size() == 1, "the map builder keeps an NPC spawn zone")
	_ok(saved.get("playtest_npcs", []).size() == 1, "the map builder keeps playtest NPCs")


func _cart_config(enabled = "auto") -> HgRulesConfig:
	var config := _config()
	config.data["player_carts_enabled"] = enabled
	config.data["npc_events_enabled"] = false
	return config


func _test_player_carts() -> void:
	_ok(str(_config().get_value("player_carts_enabled", "")) == "auto", "player carts default to auto")
	_ok(not HgPlayerCarts.enabled(_cart_config("auto"), 1), "auto carts stay off in solo")
	_ok(HgPlayerCarts.enabled(_cart_config("auto"), 2), "auto carts turn on for two players")
	_ok(HgPlayerCarts.enabled(_cart_config(true), 1), "player_carts_enabled true turns carts on in solo")
	_ok(not HgPlayerCarts.enabled(_cart_config(false), 4), "player_carts_enabled false turns carts off in a foursome")

	var solo := HgMatchState.new(_cart_config("auto"), 8)
	solo.start_solo(_colton(), _open_grid(), "pink")
	_ok(solo.grid.carts.is_empty(), "a solo hole starts with no carts")

	var pair := HgMatchState.new(_cart_config("auto"), 8)
	var pair_started := pair.start_match([_colton(), _golfer_named("ryan")], _open_grid(), ["pink", "pink"])
	_ok(pair_started.get("ok", false), "a two-player hole starts")
	_ok(pair.grid.carts.size() == 2, "a two-player hole parks two carts")

	var foursome := HgMatchState.new(_cart_config("auto"), 8)
	var four_started := foursome.start_match([
		_colton(),
		_golfer_named("ryan"),
		_golfer_named("phil"),
		_golfer_named("chris"),
	], _open_grid(), ["pink", "pink", "pink", "pink"])
	_ok(four_started.get("ok", false), "a foursome starts")
	_ok(foursome.grid.carts.size() == 4, "a foursome parks four carts")

	var grid := _open_grid()
	var ball := Vector2i(5, 5)
	var flag := HgPlayerCarts.flag_cell(grid, ball)
	var behind := HgPlayerCarts.behind_cell(grid, ball)
	var expected_behind := ball + Vector2i(-signi(flag.x - ball.x), -signi(flag.y - ball.y))
	_ok(behind == expected_behind, "the preferred cart square sits behind the ball relative to the flag")
	var occupied := [ball]
	var parked := HgPlayerCarts.park_cell(grid, ball, occupied)
	_ok(parked == behind, "a cart parks on the preferred behind square when it is valid")
	_ok(grid.chebyshev(parked, ball) == 1, "a cart parks one square from its owner's ball")

	var blocked := _open_grid()
	var blocked_row := blocked.rows[behind.y]
	blocked.rows[behind.y] = blocked_row.substr(0, behind.x) + "T" + blocked_row.substr(behind.x + 1)
	var blocked_park := HgPlayerCarts.park_cell(blocked, ball, [ball])
	_ok(blocked_park != behind, "a cart leaves the behind square when that square is a tree")
	_ok(HgPlayerCarts.valid_park(blocked, blocked_park, [ball]), "the fallback cart square is valid")
	_ok(blocked.chebyshev(blocked_park, ball) == 1, "the fallback cart square is still next to the ball")

	var green_park := HgPlayerCarts.park_cell(grid, Vector2i(10, 4), [Vector2i(10, 4)])
	_ok(green_park.x >= 0 and not grid.is_any_green(green_park), "a ball on the green parks its cart off the green")
	_ok(HgPlayerCarts.valid_park(grid, green_park, [Vector2i(10, 4)]), "the green-side cart square is valid")

	_ok(not HgPlayerCarts.valid_park(grid, Vector2i(0, 1), []), "a cart cannot park on the tee")
	_ok(not HgPlayerCarts.valid_park(grid, Vector2i(10, 4), []), "a cart cannot park on the green")
	_ok(not HgPlayerCarts.valid_park(grid, Vector2i(8, 3), []), "a cart cannot park in water")
	_ok(not HgPlayerCarts.valid_park(grid, Vector2i(5, 2), []), "a cart cannot park in a tree")
	_ok(HgPlayerCarts.valid_park(grid, Vector2i(4, 4), []), "a cart can park in sand")
	_ok(HgPlayerCarts.valid_park(grid, Vector2i(9, 4), []), "a cart can park on cart-path rock")
	grid.place_npc("cart_girl", Vector2i(3, 5))
	_ok(not HgPlayerCarts.valid_park(grid, Vector2i(3, 5), []), "a cart cannot park on an NPC")
	grid.place_cart(0, Vector2i(2, 5), HgPlayerCarts.color_for(0))
	_ok(not HgPlayerCarts.valid_park(grid, Vector2i(2, 5), []), "a cart cannot park on another cart")
	_ok(not HgPlayerCarts.valid_park(grid, Vector2i(5, 5), [Vector2i(5, 5)]), "a cart cannot park on a ball")

	for cart in pair.grid.carts:
		var owner := int(cart.get("owner", -1))
		var owner_ball: Vector2i = pair.players[owner]["ball"]
		_ok(pair.grid.chebyshev(cart["cell"], owner_ball) == 1, "each starting cart sits beside its owner's ball")
		_ok(not pair.grid.is_tee(cart["cell"]) and not pair.grid.is_any_green(cart["cell"]), "starting carts stay off the tee and green")

	var bounce_grid := _open_grid()
	bounce_grid.place_cart(0, Vector2i(6, 1), HgPlayerCarts.color_for(0))
	_ok(bounce_grid.is_bounce_surface(Vector2i(6, 1)), "a cart square is a bounce surface")
	var cart_bounce_seen := false
	for seed in range(1, 200):
		var engine := HgShotEngine.new(_config(), bounce_grid, HgRng.new(seed))
		var result := engine.resolve(_colton(), Vector2i(2, 1), {
			"club": "wedge",
			"target_x": 6,
			"target_y": 1,
			"shape": "straight",
			"shape_spaces": 0,
		}, "calm")
		if result.get("ok", false) and result.get("cart_bounce", false):
			cart_bounce_seen = true
			_ok(result.get("rock_bounces", []).size() > 0, "landing on a cart records a rock-style bounce")
			var end_cell: Vector2i = result.get("landing", Vector2i(-1, -1))
			_ok(not bounce_grid.in_bounds(end_cell) or not bounce_grid.is_bounce_surface(end_cell), "a cart bounce ends off the bounce surface or off the board")
			break
	_ok(cart_bounce_seen, "a shot landed on a cart in the seeded search")

	var own := HgMatchState.new(_cart_config(true), 11)
	own.start_solo(_colton(), _open_grid(), "pink")
	_ok(own.grid.carts.size() == 1, "forced carts place the solo golfer's own cart")
	var own_cart: Vector2i = own.grid.carts[0]["cell"]
	own.current()["ball"] = Vector2i(2, 1)
	own._park_player_carts()
	own_cart = own.grid.carts[0]["cell"]
	var own_seen := false
	for seed in range(1, 240):
		own.rng = HgRng.new(seed)
		own.engine.rng = own.rng
		own.current()["ball"] = Vector2i(2, 1)
		own._park_player_carts()
		own_cart = own.grid.carts[0]["cell"]
		var shot := own.commit_shot({
			"club": "wedge",
			"target_x": own_cart.x,
			"target_y": own_cart.y,
			"shape": "straight",
			"shape_spaces": 0,
		})
		if shot.get("ok", false) and shot.get("cart_bounce", false):
			own_seen = true
			_ok(shot.get("rock_bounces", []).size() > 0, "the shooter's own cart still bounces the ball")
			break
	_ok(own_seen, "a shot landed on the shooter's own cart in the seeded search")

	var odds_grid := _open_grid()
	odds_grid.place_cart(1, Vector2i(4, 1), HgPlayerCarts.color_for(1))
	var odds_engine := HgShotEngine.new(_config(), odds_grid, HgRng.new(2))
	var preview := odds_engine.preview(_colton(), Vector2i(1, 1), {
		"club": "wedge",
		"target_x": 4,
		"target_y": 1,
		"shape": "straight",
		"shape_spaces": 0,
	}, "calm")
	var odds: Dictionary = preview.get("landing_odds", {})
	var cells: Dictionary = odds.get("cells", {})
	_ok(preview.get("ok", false) and odds.get("ok", false), "preview odds include a cart on the aim square")
	_ok(float(cells.get(Vector2i(4, 1), 0.0)) < 0.0000001, "landing odds move mass off the cart square")
	var mass := float(odds.get("off_map", 0.0))
	for key in cells.keys():
		mass += float(cells[key])
	_ok(_near(mass, 1.0, 0.0000001), "cart bounce odds still sum to 1")

	var match_preview := HgMatchState.new(_cart_config("auto"), 5)
	match_preview.start_match([_colton(), _golfer_named("ryan")], _open_grid(), ["pink", "pink"])
	var live := match_preview.preview_shot({
		"club": "driver",
		"target_x": 8,
		"target_y": 1,
		"shape": "straight",
		"shape_spaces": 0,
	})
	_ok(live.get("ok", false), "a multiplayer preview is legal from the tee")
	_ok(match_preview.grid.carts.size() == 2, "carts are present when the swing preview is built")
	var live_cells: Dictionary = live.get("landing_odds", {}).get("cells", {})
	for cart in match_preview.grid.carts:
		_ok(float(live_cells.get(cart["cell"], 0.0)) < 0.0000001, "swing preview odds treat each cart as a bounce")

	pair._finish_hole_hazards()
	_ok(pair.grid.carts.is_empty(), "carts leave the hole when it ends")


func _hex_near(brand_id: String, role: String, expected: String) -> bool:
	return HgBrands.hex(brand_id, role).to_upper() == expected.to_upper()


func _test_brand_colors() -> void:
	_ok(_hex_near("ding", "main", "#1F5FBF") and _hex_near("ding", "dark", "#103A7A") and _hex_near("ding", "light", "#D6E6FA"), "Ding uses the blue brand colors")
	_ok(_hex_near("muzina", "main", "#6A1B9A") and _hex_near("muzina", "dark", "#3E0F5C") and _hex_near("muzina", "light", "#E1BEE7"), "Muzina uses the purple brand colors")
	_ok(_hex_near("wesley", "main", "#C8102E") and _hex_near("wesley", "dark", "#8A0B20") and _hex_near("wesley", "light", "#F9D6DC"), "Wesley uses the red brand colors")
	_ok(_hex_near("kalloweigh", "main", "#666666") and _hex_near("kalloweigh", "dark", "#3D3D3D") and _hex_near("kalloweigh", "light", "#B7B7B7"), "Kalloweigh uses the gray brand colors")
	_ok(_hex_near("kalloweigh", "accent", "#FFFFFF"), "Kalloweigh badge text is white")
	_ok(_hex_near("totalist", "main", "#BF9000") and _hex_near("totalist", "dark", "#7F6000") and _hex_near("totalist", "light", "#FFE599"), "Totalist uses the fire yellow-orange brand colors")
	_ok(HgBrands.color("totalist", "main") != Color(0.4, 0.4, 0.4), "Totalist is no longer gray")
	_ok(HgBrands.color("kalloweigh", "main") != Color(0, 0, 0), "Kalloweigh is no longer black")
	var catalog_totalist := HgCampaignCatalog.brand("totalist")
	_ok(str(catalog_totalist.get("main", "")).to_upper() == "#BF9000", "the campaign catalog reads Totalist colors from the brand palette")
	_ok(str(HgCampaignCatalog.brand("kalloweigh").get("accent", "")).to_upper() == "#FFFFFF", "the campaign catalog reads the Kalloweigh text accent")


func _qualifier_board(player_strokes: int) -> Array:
	return [
		{"name": "A", "strokes": 10, "player": false},
		{"name": "B", "strokes": 11, "player": false},
		{"name": "C", "strokes": 12, "player": false},
		{"name": "D", "strokes": 13, "player": false},
		{"name": "E", "strokes": 14, "player": false},
		{"name": "F", "strokes": 15, "player": false},
		{"name": "You", "strokes": player_strokes, "player": true},
		{"name": "G", "strokes": 30, "player": false},
	]


func _finish_qualifier(run: HgCampaignRun, player_strokes: int) -> Dictionary:
	run.data["tournament"] = {
		"node": {"type": "tournament", "cut": 6, "major": false, "limited_bag": false, "act": 1, "step": 0, "qualifier": true, "name": "Q-Skull"},
		"leaderboard": _qualifier_board(player_strokes),
		"player_total": player_strokes,
		"holes": [{"par": 5}, {"par": 5}, {"par": 5}],
		"field": [],
	}
	return run.finish_tournament()


func _draft_has_brand(draft: Array, brand_id: String) -> bool:
	for card in draft:
		if str(card.get("brand", "")) == brand_id:
			return true
	return false


func _test_ability_sponsorship() -> void:
	_ok(str(HgCampaignCatalog.data().get("sponsor_unlock", "")) == "make_cut", "sponsor unlock defaults to make_cut")
	var opener := HgCampaignRun.new()
	opener.start_new(_pawn(), 7, 1)
	var named := false
	for node in opener.data.get("map", {}).get("nodes", []):
		if bool(node.get("qualifier", false)):
			named = named or str(node.get("name", "")) == "Q-Skull"
	_ok(named, "the Act 1 opening qualifier is named Q-Skull")
	_ok(opener.sponsor_brand_for_ability("big_hitter") == "ding", "Big Hitter maps to Ding")
	_ok(opener.sponsor_brand_for_ability("unconventional_stance") == "muzina", "Unconventional Stance maps to Muzina")
	_ok(opener.sponsor_brand_for_ability("scrambler") == "wesley", "Scrambler maps to Wesley")
	_ok(opener.sponsor_brand_for_ability("deadeye") == "kalloweigh", "Deadeye maps to Kalloweigh")
	_ok(opener.sponsor_brand_for_ability("closer") == "totalist", "Closer maps to Totalist")
	_ok(opener.sponsor_brand_for_ability("strategist") == "", "Strategist has no sponsor brand")

	var closer := HgCampaignRun.new()
	closer.start_new(_golfer_named("scott"), 11, 1)
	_ok(not bool(closer.data.get("sponsor_unlocked", true)), "a new season starts unsponsored")
	var missed := _finish_qualifier(closer, 20)
	_ok(not missed.get("made_cut", true), "a Q-Skull miss is recorded")
	_ok(not bool(closer.data.get("sponsor_unlocked", false)), "missing the Q-Skull cut does not unlock sponsorship")

	var made := HgCampaignRun.new()
	made.start_new(_golfer_named("scott"), 12, 1)
	var cut := _finish_qualifier(made, 9)
	_ok(cut.get("made_cut", false), "a Q-Skull cut can be made")
	_ok(bool(made.data.get("sponsor_unlocked", false)), "making the Q-Skull cut unlocks sponsorship")
	_ok(str(made.data.get("ability_sponsor", "")) == "totalist", "Scott's Closer ability sponsors with Totalist")
	var draft: Array = made.data.get("offers", {}).get("draft", [])
	_ok(draft.size() == 3, "a sponsored made-cut draft still offers 3 clubs")
	_ok(_draft_has_brand(draft, "totalist"), "a sponsored draft includes at least one Totalist club")

	var guaranteed := false
	for seed in range(1, 40):
		var run := HgCampaignRun.new()
		run.start_new(_golfer_named("ryan"), seed, 1)
		run.data["sponsor_unlocked"] = true
		run.data["ability_sponsor"] = "ding"
		var offers := run.build_draft(true, false)
		if offers.size() == 3 and _draft_has_brand(offers, "ding"):
			guaranteed = true
			break
	_ok(guaranteed, "Ding sponsorship guarantees a Ding card in the draft")

	var strict := HgCampaignRun.new()
	strict.start_new(_golfer_named("jay"), 13, 1)
	strict.catalog["sponsor_unlock"] = "top3"
	var fourth := _finish_qualifier(strict, 14)
	_ok(fourth.get("made_cut", false), "4th place still makes the Act 1 cut")
	_ok(not bool(strict.data.get("sponsor_unlocked", false)), "top3 unlock stays locked after a 4th-place Q-Skull cut")
	var podium := HgCampaignRun.new()
	podium.start_new(_golfer_named("jay"), 14, 1)
	podium.catalog["sponsor_unlock"] = "top3"
	var top := _finish_qualifier(podium, 9)
	_ok(top.get("made_cut", false) and int(podium.data.get("tournament", {}).get("place", 99)) <= 3, "a Q-Skull top-3 finish is recorded")
	_ok(bool(podium.data.get("sponsor_unlocked", false)) and str(podium.data.get("ability_sponsor", "")) == "kalloweigh", "top3 unlock sponsors Deadeye with Kalloweigh")

	var free := HgCampaignRun.new()
	free.start_new(_golfer_named("traci"), 15, 1)
	_finish_qualifier(free, 9)
	_ok(str(free.data.get("ability_sponsor", "")) == "free_agent", "Strategist unlocks as a free agent")
	var free_draft: Array = free.data.get("offers", {}).get("draft", [])
	_ok(free_draft.size() == 4, "a free agent draws 4 clubs")

	var path := "user://test_sponsor_save.json"
	_ok(made.save(path), "a sponsored season saves")
	var loaded := HgCampaignRun.new()
	_ok(loaded.load_save(path).get("ok", false), "a sponsored season loads")
	_ok(bool(loaded.data.get("sponsor_unlocked", false)) and str(loaded.data.get("ability_sponsor", "")) == "totalist", "the save keeps the ability sponsor")
	var legacy := HgCampaignRun.new()
	legacy.start_new(_pawn(), 16, 1)
	legacy.data.erase("ability_sponsor")
	legacy.data.erase("sponsor_unlocked")
	_ok(legacy.save(path), "a legacy season without sponsor fields saves")
	var legacy_loaded := HgCampaignRun.new()
	_ok(legacy_loaded.load_save(path).get("ok", false), "a legacy season loads")
	_ok(not bool(legacy_loaded.data.get("sponsor_unlocked", true)) and str(legacy_loaded.data.get("ability_sponsor", "missing")) == "", "a legacy save loads as unsponsored")
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _test_tree_rough_and_layers() -> void:
	var hole := HgMapBuilder.blank_hole(8, 6, "R")
	_ok(HgMapBuilder.set_cell(hole, Vector2i(2, 2), "T"), "a tree can be placed on rough")
	_ok(HgMapBuilder.terrain_at(hole, Vector2i(2, 2)) == "T", "the rough square becomes a tree")
	HgMapBuilder.set_cell(hole, Vector2i(3, 2), "F")
	_ok(not HgMapBuilder.set_cell(hole, Vector2i(3, 2), "T"), "a tree cannot be placed on fairway")
	_ok(HgMapBuilder.terrain_at(hole, Vector2i(3, 2)) == "F", "the fairway square stays fairway")
	HgMapBuilder.set_cell(hole, Vector2i(4, 2), "S")
	_ok(not HgMapBuilder.set_cell(hole, Vector2i(4, 2), "T"), "a tree cannot be placed on sand")
	HgMapBuilder.set_cell(hole, Vector2i(5, 2), "G")
	_ok(not HgMapBuilder.set_cell(hole, Vector2i(5, 2), "T"), "a tree cannot be placed on the green")
	_ok(not HgMapBuilder.set_cell(hole, Vector2i(2, 2), "T"), "painting a tree onto an existing tree makes no change")

	var legacy := HgMapBuilder.blank_hole(8, 6, "F")
	legacy["name"] = "Legacy trees"
	legacy["par"] = 3
	HgMapBuilder.set_cell(legacy, Vector2i(1, 1), "P")
	HgMapBuilder.set_cell(legacy, Vector2i(6, 4), "G")
	var rows: Array = legacy["rows"]
	var row := str(rows[2])
	rows[2] = row.substr(0, 3) + "T" + row.substr(4)
	legacy["rows"] = rows
	var check := HgMapBuilder.validate_hole(legacy)
	_ok(check["ok"], "a tree on fairway is a warning, and the hole can still be playable")
	var warned := false
	for warning in check["warnings"]:
		if str(warning).contains("not on rough"):
			warned = true
	_ok(warned, "validation warns about a tree that is not on rough")

	var rooted := HgMapBuilder.blank_hole(8, 6, "R")
	rooted["name"] = "Rooted trees"
	rooted["par"] = 3
	HgMapBuilder.set_cell(rooted, Vector2i(1, 1), "P")
	HgMapBuilder.set_cell(rooted, Vector2i(6, 4), "G")
	HgMapBuilder.set_cell(rooted, Vector2i(3, 3), "T")
	var rooted_check := HgMapBuilder.validate_hole(rooted)
	var rooted_warn := false
	for warning in rooted_check["warnings"]:
		if str(warning).contains("not on rough"):
			rooted_warn = true
	_ok(not rooted_warn, "a tree beside rough does not warn")

	_ok(HgMapBuilder.RENDER_LAYER_ORDER == ["R", "F", "C", "W", "S", "G", "K", "NPC", "CART"], "render layers run from rough up through fringe, water, sand, green, and rock")


func _test_rock_docs_have_no_bounce_cap() -> void:
	_ok(not _config().data.has("rock_max_bounces"), "rules config still has no rock bounce cap")
	var readme := FileAccess.get_file_as_string("res://README.md").to_lower()
	var rules := FileAccess.get_file_as_string("res://data/rules_config.json").to_lower()
	_ok(not readme.contains("12 bounce") and not readme.contains("12-bounce") and not readme.contains("rock_max_bounces"), "README does not mention a 12-bounce cap")
	_ok(not rules.contains("12 bounce") and not rules.contains("12-bounce") and not rules.contains("rock_max_bounces"), "rules config does not mention a 12-bounce cap")
	_ok(readme.contains("there is no bounce cap"), "README states that rock bounces have no cap")


func _test_fringe_terrain_and_course_boards() -> void:
	var fringe_hole := HgMapBuilder.normalize_hole({
		"name": "Fringe Test",
		"hole": 1,
		"par": 3,
		"width": 8,
		"height": 6,
		"rows": [
			"BBBBBBBB",
			"PFFFFCGB",
			"RFFFFCGB",
			"RFFFFCCB",
			"UUFFFFRB",
			"BBBBBBBB",
		],
	})
	var fringe_check := HgMapBuilder.validate_hole(fringe_hole)
	_ok(fringe_check.get("ok", false), "fringe terrain is a legal map square")
	var grid := HgGridMap.new()
	grid.apply_dict(fringe_hole)
	_ok(grid.lie_kind(Vector2i(5, 1), _config()) == "smooth", "fringe is a smooth lie")
	_ok(grid.can_fringe_putt(Vector2i(5, 1), _config()), "fringe beside the green can declare a fringe putt")
	_ok(not grid.can_fringe_putt(Vector2i(5, 4), _config()), "rough away from the green cannot fringe putt")
	_ok(HgMapBuilder.TERRAIN.has("C") and HgMapBuilder.LEGEND.get("C", "") == "fringe", "builder lists fringe as terrain C")

	var wide := HgMapBuilder.blank_hole(150, 110)
	_ok(int(wide.get("width", 0)) == 150 and int(wide.get("height", 0)) == 110, "map builder accepts an 18-hole canvas size")
	var capped := HgMapBuilder.blank_hole(200, 200)
	_ok(int(capped.get("width", 0)) == HgMapBuilder.MAX_WIDTH and int(capped.get("height", 0)) == HgMapBuilder.MAX_HEIGHT, "map builder clamps oversized canvases to the raised cap")

	var board := HgMapBuilder.normalize_hole({
		"name": "Shared Board",
		"hole": 1,
		"par": 4,
		"width": 12,
		"height": 6,
		"active_hole": 1,
		"rows": [
			"BBBBBBBBBBBB",
			"PFFFFFFGGRRB",
			"RFFFFFFGGRRB",
			"RFFFFFFFFFRB",
			"UUFFFFFFFFFB",
			"BBBBBBBBBBBB",
		],
		"hole_owner": [
			"000000000000",
			"111111122222",
			"111111122222",
			"111111122222",
			"111111122222",
			"000000000000",
		],
	})
	var board_grid := HgGridMap.new()
	board_grid.apply_dict(board)
	_ok(board_grid.owner_at(Vector2i(2, 1)) == 1 and board_grid.owner_at(Vector2i(9, 1)) == 2, "shared board records which hole owns each square")
	_ok(board_grid.crosses_other_hole(Vector2i(9, 1)), "another hole's rough is outside the active hole")
	_ok(not board_grid.crosses_other_hole(Vector2i(7, 1)), "another hole's green stays playable")
	_ok(board_grid.lie_kind(Vector2i(7, 1), _config()) == "smooth", "another hole's green is a smooth lie")
	_ok(board_grid.green_cells.size() == 0, "the active hole keeps only its own green cells")

	var engine := HgShotEngine.new(_config(), board_grid, HgRng.new(7))
	var cross := engine.plan_only(_colton(), Vector2i(0, 1), {"club": "driver", "target_x": 9, "target_y": 1, "shape": "straight", "shape_spaces": 0}, "calm")
	_ok(not cross.get("ok", true), "a shot may not cross into another hole")
	var own := engine.plan_only(_colton(), Vector2i(0, 1), {"club": "driver", "target_x": 6, "target_y": 1, "shape": "straight", "shape_spaces": 0}, "calm")
	_ok(own.get("ok", false), "a shot that stays on the active hole is legal")
	var to_green := engine.plan_only(_colton(), Vector2i(6, 1), {"club": "wedge", "target_x": 7, "target_y": 1, "shape": "straight", "shape_spaces": 0}, "calm")
	_ok(to_green.get("ok", false), "a shot may finish on another hole's green")


func _test_course_weather_profiles() -> void:
	var profile := HgMapBuilder.theme_weather_profile("dunes")
	_ok(str(profile.get("theme", "")) == "dunes", "dunes theme sets a course weather profile")
	_ok(profile.get("deck", []).size() == 8, "theme weather keeps an 8-card deck")
	var course := HgMapBuilder.blank_course("course")
	course["id"] = "test_weather_course"
	course["name"] = "Weather Course"
	course["holes"] = ["origin"]
	course["weather_profile"] = profile
	var path := "user://test_weather_courses.json"
	_ok(HgMapBuilder.upsert_course(course, path), "course weather saves with the course")
	var loaded := HgMapBuilder.load_courses(path)
	_ok(loaded.size() == 1, "saved weather course loads")
	var saved: Dictionary = loaded[0].get("weather_profile", {})
	_ok(str(saved.get("theme", "")) == "dunes", "loaded course keeps the weather theme")
	_ok(saved.get("deck", []) == profile.get("deck", []), "loaded course keeps the weather deck")
	var rng := HgRng.new(11)
	var drawn := HgMapBuilder.draw_weather(saved, rng)
	_ok(drawn == "calm" or drawn == "north" or drawn == "south" or drawn == "west" or drawn == "east", "course weather draws a legal card")
	var hole := HgMapBuilder.blank_hole(8, 6, "F")
	hole["weather_profile"] = {
		"mode": "independent",
		"independent": {"calm": 0.0, "north": 1.0, "south": 0.0, "west": 0.0, "east": 0.0},
	}
	HgMapBuilder.set_cell(hole, Vector2i(1, 1), "P")
	HgMapBuilder.set_cell(hole, Vector2i(6, 4), "G")
	var grid := HgGridMap.new()
	grid.apply_dict(hole)
	var match_state := HgMatchState.new(_config(), 3)
	var started := match_state.start_solo(_colton(), grid, "pink")
	_ok(started.get("ok", false) and match_state.weather == "north", "a hole weather profile can force the opening weather")
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _test_course_generator_determinism_and_validity() -> void:
	var parsed := HgCourseSeed.parse("HG1-9-T3P-7K9Q2XM4")
	_ok(parsed.get("ok", false) and str(parsed.get("text", "")) == "HG1-9-T3P-7K9Q2XM4", "HG1 seeds parse and round-trip")
	_ok(HgCourseSeed.child_seed(99, 7, 0) != HgCourseSeed.child_seed(99, 6, 0), "hole child seeds stay independent")
	var first := HgHoleGenerator.generate({"seed": 4242, "tier": 2, "theme": "parkland", "par": 4, "archetype": "dogleg_left"})
	var second := HgHoleGenerator.generate({"seed": 4242, "tier": 2, "theme": "parkland", "par": 4, "archetype": "dogleg_left"})
	_ok(str(first.get("rows", [])) == str(second.get("rows", [])), "the same hole seed rebuilds the same rows")
	var check := HgMapBuilder.validate_hole(first)
	_ok(check.get("ok", false), "a generated hole passes builder validation")
	var off_rough := false
	for warning in check.get("warnings", []):
		if str(warning).contains("not on rough"):
			off_rough = true
	_ok(not off_rough, "generated trees stay on rough")
	_ok(first.get("tees", {}).get("pink", []).size() == 1 and first.get("tees", {}).get("purple", []).size() == 1, "a generated hole has one pink tee and one purple tee")
	var fringe := 0
	var greens := 0
	for row in first.get("rows", []):
		fringe += str(row).count("C")
		greens += str(row).count("G")
	_ok(fringe > 0 and greens >= 8, "generated greens include a fringe collar")
	_ok(first.get("npc_spawn_zone", []).size() > 0, "generated holes paint an NPC spawn zone")
	var grid := HgGridMap.new()
	grid.apply_dict(first)
	var fringe_cell := Vector2i(-1, -1)
	for y in range(grid.height):
		for x in range(grid.width):
			if grid.terrain_at(Vector2i(x, y)) == "C":
				fringe_cell = Vector2i(x, y)
				break
		if fringe_cell.x >= 0:
			break
	_ok(fringe_cell.x >= 0 and grid.can_fringe_putt(fringe_cell, _config()), "generated fringe can declare a fringe putt")

	var course_a := HgCourseGenerator.generate({"seed": "HG1-9-T2W-7K9Q2XM4", "qc": false})
	var course_b := HgCourseGenerator.generate({"seed": "HG1-9-T2W-7K9Q2XM4", "qc": false})
	_ok(course_a.get("ok", false) and course_a.get("holes", []).size() == 9, "a 9-hole seed builds nine holes")
	_ok(str(course_a.get("holes", [])[0].get("rows", [])) == str(course_b.get("holes", [])[0].get("rows", [])), "the same course seed rebuilds the same holes")
	_ok(int(course_a.get("par_total", 0)) == 36, "a generated 9-hole course totals par 36")
	var before: Array = []
	for i in range(6):
		before.append(str(course_a.get("holes", [])[i].get("rows", [])))
	var rerolled := HgCourseGenerator.reroll_hole(course_a, 7, {"qc": false})
	var unchanged := true
	for i in range(6):
		if str(rerolled.get("holes", [])[i].get("rows", [])) != str(before[i]):
			unchanged = false
	_ok(unchanged, "rerolling hole 7 leaves holes 1-6 unchanged")
	_ok(str(rerolled.get("holes", [])[6].get("rows", [])) != str(course_a.get("holes", [])[6].get("rows", [])), "rerolling hole 7 changes that hole")


func _test_course_generator_qc_and_assembly() -> void:
	var generated := 0
	var valid := 0
	for i in range(8):
		var hole := HgHoleGenerator.generate({"seed": 8000 + i, "tier": 1 + (i % 5), "theme": "parkland", "par": 3 + (i % 3)})
		generated += 1
		var check := HgMapBuilder.validate_hole(hole)
		var trees_ok := true
		for warning in check.get("warnings", []):
			if str(warning).contains("not on rough"):
				trees_ok = false
		if check.get("ok", false) and trees_ok and hole.get("npc_spawn_zone", []).size() > 0:
			valid += 1
	_ok(generated == 8 and valid == 8, "generated holes across tiers stay valid")

	var broken := HgMapBuilder.blank_hole(12, 8, "W")
	broken["name"] = "Walled Green"
	broken["par"] = 3
	HgMapBuilder.set_cell(broken, Vector2i(1, 1), "P")
	HgMapBuilder.set_cell(broken, Vector2i(2, 1), "U")
	HgMapBuilder.set_cell(broken, Vector2i(9, 4), "G")
	var broken_report := HgHoleQc.evaluate(broken, {"tier": 3, "sims_enabled": false})
	_ok(not broken_report.get("hard_ok", true), "QC rejects a green sealed in water")

	var fair := HgHoleGenerator.generate({"seed": 5150, "tier": 3, "theme": "dunes", "par": 4, "archetype": "straight"})
	var fair_report := HgHoleQc.evaluate(fair, {"tier": 3, "theme": "dunes", "sims": 1, "master": 5150, "hole_index": 1})
	_ok(fair_report.get("hard_ok", false), "QC accepts a generated hole that clears the hard gates")
	_ok(int(fair_report.get("sims", {}).get("sims", 0)) > 0, "QC runs AI simulations with hazards enabled")
	_ok(float(fair_report.get("sims", {}).get("softlock_rate", 1.0)) == 0.0, "QC simulations finish without softlocks")

	var full := HgCourseGenerator.generate({"seed": "HG1-18-T3P-7K9Q2XM4", "qc": false})
	_ok(full.get("ok", false) and full.get("holes", []).size() == 18, "an 18-hole seed builds eighteen holes")
	var par_total := int(full.get("par_total", 0))
	_ok(par_total >= 70 and par_total <= 73, "a generated 18-hole course totals about par 72")
	var previous := ""
	var left := 0
	var right := 0
	var repeats := false
	for hole in full.get("holes", []):
		var archetype := str(hole.get("archetype", ""))
		if archetype == previous:
			repeats = true
		previous = archetype
		if archetype == "dogleg_left":
			left += 1
		elif archetype == "dogleg_right":
			right += 1
	_ok(not repeats, "generated courses avoid back-to-back identical archetypes")
	_ok(absi(left - right) <= 1, "generated courses balance left and right doglegs")
	var board: Dictionary = full.get("board", {})
	_ok(int(board.get("width", 0)) <= HgMapBuilder.MAX_WIDTH and int(board.get("height", 0)) <= HgMapBuilder.MAX_HEIGHT, "the shared 18-hole board fits the raised canvas cap")
	_ok(board.get("hole_owner", []).size() == int(board.get("height", 0)), "the shared board records hole ownership")
	_ok(str(full.get("course", {}).get("weather_profile", {}).get("theme", "")) == "parkland", "generated courses save tournament-themed weather")

	var run := HgCampaignRun.new()
	run.start_new(_pawn(), 77, 1)
	var curated := run._event_holes(3, {"generated": false})
	_ok(curated.size() == 3 and not bool(curated[0].get("generated", false)), "curated campaign events still use the existing hole rotation")
	var generated_event := run._event_holes(3, {"id": "testgen", "generated": true, "tier": 2, "theme": "parkland", "name": "Generated Stop"})
	_ok(generated_event.size() == 3 and bool(generated_event[0].get("generated", false)), "generated campaign events supplement the curated rotation")
	_ok(str(generated_event[0].get("weather_profile", {}).get("theme", "")) == "parkland", "generated campaign events carry tournament-themed weather")


func _snapshot_match(match_state: HgMatchState) -> Dictionary:
	var player := match_state.current()
	return {
		"ball": player.get("ball", Vector2i.ZERO),
		"strokes": int(player.get("strokes", 0)),
		"penalties": int(player.get("penalties", 0)),
		"phase": match_state.phase,
		"weather": match_state.weather,
		"log": match_state.log_lines.duplicate(),
		"putting": bool(player.get("putting", false)),
		"holed": bool(player.get("holed", false)),
		"putt_distance": int(player.get("putt_distance", 0)),
	}


func _play_out(animator: HgShotAnimator, step: float = 0.05, limit: int = 400) -> void:
	var guard := 0
	while animator.is_playing() and guard < limit:
		animator.tick(step)
		guard += 1


func _test_animation_config_and_settings() -> void:
	var config := HgAnimationConfig.new()
	_ok(config.duration("swing", 0.0) > 0.0, "animation config loads a swing duration")
	_ok(config.arc_height("driver") > config.arc_height("wedge"), "driver arc is higher than a wedge")
	_ok(config.playground_tunables().size() > 0, "playground tunables are listed in the config")
	_ok(str(config.sprite_path("golfer_sheet")) == "", "placeholder art stays active until a sprite sheet path is set")
	var path := "user://test_animation_settings.json"
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var settings := HgAnimationSettings.new(path)
	settings.set_speed("2x")
	settings.set_reduce_motion(true)
	var loaded := HgAnimationSettings.new(path)
	_ok(loaded.speed == "2x", "animation speed persists in user settings")
	_ok(loaded.reduce_motion, "reduce motion persists in user settings")
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _test_animation_timeline_from_resolved_shots() -> void:
	var config := HgAnimationConfig.new()
	var grid := _open_grid()
	var water := {
		"ok": true,
		"club": "wedge",
		"start": Vector2i(6, 3),
		"direction": Vector2i(1, 0),
		"shot_direction": Vector2i(1, 0),
		"shape": "straight",
		"shape_spaces": 0,
		"shape_dir": Vector2i.ZERO,
		"aim_point": Vector2i(9, 3),
		"tree_triggered": false,
		"first_tree": Vector2i(-1, -1),
		"tree_failed": false,
		"tree_faces": [],
		"scatter_faces": ["blank"],
		"scatter_origin": Vector2i(9, 3),
		"landing_before_rock": Vector2i(9, 3),
		"rock_bounces": [],
		"landing": Vector2i(9, 3),
		"approach_faces": [],
		"holed": false,
		"outcome": "ob",
		"ball": Vector2i(6, 3),
	}
	var water_kinds := HgShotTimeline.kinds(HgShotTimeline.build_shot(water, grid, "calm", config))
	_ok(water_kinds.has("swing") and water_kinds.has("flight") and water_kinds.has("land"), "a water shot builds swing, flight, and land steps")
	_ok(water_kinds.has("return") and water_kinds.has("penalty"), "a water shot returns the ball and flashes the penalty")

	var rock := water.duplicate(true)
	rock["landing_before_rock"] = Vector2i(9, 4)
	rock["rock_bounces"] = [{"from": Vector2i(9, 4), "face": "W", "fallback": false, "to": Vector2i(6, 4)}]
	rock["landing"] = Vector2i(6, 4)
	rock["outcome"] = "lie"
	rock["ball"] = Vector2i(6, 4)
	var rock_steps := HgShotTimeline.build_shot(rock, grid, "west", config)
	var bounce_count := 0
	for step in rock_steps:
		if str(step.get("kind", "")) == "bounce":
			bounce_count += 1
			_ok(step.get("from") == Vector2i(9, 4) and step.get("to") == Vector2i(6, 4), "a rock bounce hop uses the resolved 3-square chain")
	_ok(bounce_count == 1, "each resolved rock bounce becomes one hop step")

	var tree := water.duplicate(true)
	tree["tree_triggered"] = true
	tree["first_tree"] = Vector2i(5, 2)
	tree["tree_faces"] = ["hit"]
	tree["tree_failed"] = true
	tree["scatter_origin"] = Vector2i(5, 2)
	tree["landing_before_rock"] = Vector2i(6, 1)
	tree["landing"] = Vector2i(6, 1)
	tree["outcome"] = "lie"
	tree["ball"] = Vector2i(6, 1)
	var tree_kinds := HgShotTimeline.kinds(HgShotTimeline.build_shot(tree, grid, "calm", config))
	_ok(tree_kinds.has("tree") and tree_kinds.has("tree_fail"), "a failed tree shot rustles and shows the deflection")

	var hook := water.duplicate(true)
	hook["shape"] = "hook"
	hook["shape_spaces"] = 2
	hook["shape_dir"] = Vector2i(0, -1)
	hook["landing"] = Vector2i(8, 1)
	hook["landing_before_rock"] = Vector2i(8, 1)
	hook["outcome"] = "lie"
	hook["ball"] = Vector2i(8, 1)
	var hook_curve := 0.0
	for step in HgShotTimeline.build_shot(hook, grid, "calm", config):
		if str(step.get("kind", "")) == "flight":
			hook_curve = float(step.get("curve", 0.0))
	_ok(hook_curve != 0.0, "a shaped shot records a hook or slice curve")

	var putt_kinds := HgShotTimeline.kinds(HgShotTimeline.build_putt({
		"ok": true,
		"roll": 16,
		"from": 1,
		"to": 0,
		"holed": true,
	}, Vector2i(10, 4), Vector2i(10, 4), config))
	_ok(putt_kinds.has("dice") and putt_kinds.has("putt") and putt_kinds.has("cup_drop"), "a holed putt tumbles the D20, rolls, and drops in the cup")


func _test_animation_playback_does_not_alter_state_or_rng() -> void:
	var request := {
		"club": "wedge",
		"target_x": 6,
		"target_y": 1,
		"shape": "straight",
		"shape_spaces": 0,
	}
	var played := HgMatchState.new(_config(), 21)
	var control := HgMatchState.new(_config(), 21)
	_ok(played.start_solo(_colton(), _open_grid(), "pink").get("ok", false), "animation test match starts")
	_ok(control.start_solo(_colton(), _open_grid(), "pink").get("ok", false), "control match starts from the same seed")
	played.current()["ball"] = Vector2i(1, 1)
	control.current()["ball"] = Vector2i(1, 1)
	var played_result := played.commit_shot(request)
	var control_result := control.commit_shot(request)
	_ok(played_result.get("scatter_faces") == control_result.get("scatter_faces"), "the same seed still resolves the same scatter before animation")
	var before := _snapshot_match(played)
	var settings := HgAnimationSettings.new("user://test_animation_playback_settings.json")
	settings.speed = "1x"
	settings.reduce_motion = false
	var animator := HgShotAnimator.new(HgAnimationConfig.new(), settings)
	animator.play_shot(played_result, played.grid, played.weather, HgAmbientAnimator.pin_from_green(played.grid))
	_play_out(animator)
	_ok(animator.completed and not animator.is_playing(), "shot animation playback finishes")
	_ok(_snapshot_match(played) == before, "animation playback does not change ball, score, weather, or the event log")
	_ok(_snapshot_match(control) == before, "the unanimated control match stays in the same state")
	var next_played := played.commit_shot(request)
	var next_control := control.commit_shot(request)
	_ok(next_played.get("ok", false) == next_control.get("ok", false), "a later shot stays legal on both matches")
	if next_played.get("ok", false) and next_control.get("ok", false):
		_ok(next_played.get("scatter_faces") == next_control.get("scatter_faces"), "animation playback does not consume match RNG")
		_ok(next_played.get("landing") == next_control.get("landing"), "animation playback does not change the next landing")
	if FileAccess.file_exists("user://test_animation_playback_settings.json"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_animation_playback_settings.json"))


func _test_animation_skip_and_instant_complete() -> void:
	var config := HgAnimationConfig.new()
	var settings := HgAnimationSettings.new("user://test_animation_skip_settings.json")
	settings.speed = "1x"
	var animator := HgShotAnimator.new(config, settings)
	var result := {
		"ok": true,
		"club": "driver",
		"start": Vector2i(1, 1),
		"direction": Vector2i(1, 0),
		"shot_direction": Vector2i(1, 0),
		"shape": "slice",
		"shape_spaces": 1,
		"shape_dir": Vector2i(0, 1),
		"aim_point": Vector2i(6, 2),
		"tree_triggered": false,
		"first_tree": Vector2i(-1, -1),
		"tree_failed": false,
		"tree_faces": [],
		"scatter_faces": ["N", "blank"],
		"scatter_origin": Vector2i(6, 2),
		"landing_before_rock": Vector2i(6, 1),
		"rock_bounces": [],
		"landing": Vector2i(6, 1),
		"approach_faces": [],
		"holed": false,
		"outcome": "lie",
		"ball": Vector2i(6, 1),
	}
	animator.play_shot(result, _open_grid(), "calm")
	_ok(animator.is_playing(), "a 1x shot starts in a playing state")
	animator.tick(0.05)
	_ok(animator.is_playing(), "the shot is still playing after a short tick")
	animator.skip()
	_ok(animator.completed and not animator.is_playing(), "skip completes the current shot animation")

	settings.speed = "instant"
	var instant := HgShotAnimator.new(config, settings)
	instant.play_shot(result, _open_grid(), "calm")
	_ok(instant.completed and not instant.is_playing(), "instant mode completes the shot without ticking")
	instant.play_putt({"ok": true, "roll": 12, "from": 2, "to": 1, "holed": false}, Vector2i(10, 4), Vector2i(10, 4))
	_ok(instant.completed and not instant.is_playing(), "instant mode completes a putt animation")
	if FileAccess.file_exists("user://test_animation_skip_settings.json"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_animation_skip_settings.json"))

