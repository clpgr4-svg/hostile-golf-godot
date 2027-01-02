class_name HgHoleQc
extends RefCounted

## Structural, landing-odds, Monte Carlo, and tee-fairness gate for generated holes.


static func review(hole: Dictionary, options: Dictionary = {}) -> Dictionary:
	var attempt := int(options.get("attempt", 0))
	var best_hole := hole
	var best_report := evaluate(hole, options)
	var best_loss := float(best_report.get("loss", 999.0))
	while attempt < 7 and not bool(best_report.get("accept", false)):
		attempt += 1
		var master := int(options.get("master", 1))
		var hole_index := int(options.get("hole_index", 1))
		var regenerated := HgHoleGenerator.generate({
			"seed": HgCourseSeed.child_seed(master, hole_index, attempt),
			"seed_text": str(options.get("seed_text", "")),
			"tier": int(options.get("tier", 3)),
			"theme": str(options.get("theme", "parkland")),
			"par": int(options.get("par", hole.get("par", 4))),
			"archetype": str(options.get("archetype", hole.get("archetype", "straight"))),
			"packed": bool(options.get("packed", false)),
			"hole_index": hole_index,
			"id": str(options.get("id", hole.get("id", ""))),
			"name": str(options.get("name", hole.get("name", ""))),
			"course": str(options.get("course", hole.get("course", ""))),
		})
		var report := evaluate(regenerated, options)
		var loss := float(report.get("loss", 999.0))
		if bool(report.get("hard_ok", false)) and (not bool(best_report.get("hard_ok", false)) or loss < best_loss):
			best_hole = regenerated
			best_report = report
			best_loss = loss
		if bool(report.get("accept", false)):
			best_hole = regenerated
			best_report = report
			break
	best_hole["qc"] = best_report
	return {"hole": best_hole, "report": best_report, "attempt": attempt}


static func evaluate(hole: Dictionary, options: Dictionary = {}) -> Dictionary:
	var tier := clampi(int(options.get("tier", 3)), 1, 5)
	var errors: Array = []
	var warnings: Array = []
	var check := HgMapBuilder.validate_hole(hole)
	if not check.get("ok", false):
		errors.append_array(check.get("errors", []))
	for warning in check.get("warnings", []):
		if str(warning).contains("not on rough"):
			errors.append(str(warning))
		else:
			warnings.append(str(warning))
	var normalized: Dictionary = check.get("hole", hole)
	if normalized.get("tees", {}).get("pink", []).size() != 1:
		errors.append("Generated holes need exactly one pink tee.")
	if normalized.get("tees", {}).get("purple", []).size() != 1:
		errors.append("Generated holes need exactly one purple tee.")
	var green_count := int(normalized.get("green_cells", []).size())
	var green_span: Array = HgHoleGenerator.presets().get("tiers", {}).get(str(tier), {}).get("green_size", [14, 30])
	if green_count < int(green_span[0]) - 4 or green_count > int(green_span[1]) + 8:
		warnings.append("Green size %d is outside the tier band." % green_count)
	if not _reachable(normalized):
		errors.append("Green is not reachable from the pink tee.")
	if normalized.get("npc_spawn_zone", []).is_empty():
		errors.append("NPC spawn zone is empty.")

	var odds := _tee_odds(normalized, tier)
	if not bool(odds.get("ok", false)):
		errors.append(str(odds.get("error", "No safe tee shot.")))

	var hard_ok := errors.is_empty()
	var sims := evaluate_sims(normalized, options) if hard_ok and bool(options.get("sims_enabled", true)) else {
		"softlock_rate": 0.0,
		"mean_to_par": 0.0,
		"penalty_rate": 0.0,
		"purple_delta": 0.7,
		"sims": 0,
	}
	var loss := 0.0
	if float(sims.get("softlock_rate", 0.0)) > 0.0:
		errors.append("AI simulation softlocked.")
		loss += 10.0
	var mean_to_par := float(sims.get("mean_to_par", 0.0))
	var par_high := 2.5 if tier <= 1 else (1.5 if tier >= 5 else 1.2)
	if mean_to_par < -0.3 or mean_to_par > par_high:
		warnings.append("Target-tier mean score is outside the QC band.")
		loss += absf(mean_to_par - 0.4)
	var penalty_cap := 0.6 if tier <= 2 else (1.0 if tier == 3 else 1.5)
	if float(sims.get("penalty_rate", 0.0)) > penalty_cap:
		warnings.append("Penalty rate is above the tier cap.")
		loss += float(sims.get("penalty_rate", 0.0))
	var purple_delta := float(sims.get("purple_delta", 0.0))
	if int(sims.get("sims", 0)) > 0 and (purple_delta < 0.3 or purple_delta > 1.5):
		warnings.append("Purple tee relief is outside the fairness band.")
		loss += absf(purple_delta - 0.7)

	hard_ok = errors.is_empty()
	var accept := hard_ok and warnings.is_empty()
	return {
		"ok": hard_ok,
		"accept": accept,
		"hard_ok": hard_ok,
		"errors": errors,
		"warnings": warnings,
		"loss": loss,
		"odds": odds,
		"sims": sims,
		"summary": _summary(hard_ok, mean_to_par, purple_delta, float(sims.get("softlock_rate", 0.0))),
	}


static func evaluate_sims(hole: Dictionary, options: Dictionary = {}) -> Dictionary:
	var grid := HgGridMap.new()
	grid.apply_dict(hole)
	var tier := clampi(int(options.get("tier", 3)), 1, 5)
	var golfers := _golfers_for_tier(tier)
	var sim_count := clampi(int(options.get("sims", 4)), 1, 30)
	var theme := str(options.get("theme", "parkland"))
	var profile := HgMapBuilder.theme_weather_profile(theme)
	var weather_rng := HgRng.new(int(options.get("master", 1)) + int(options.get("hole_index", 1)))
	var weather := HgMapBuilder.draw_weather(profile, weather_rng)
	var softlocks := 0
	var total := 0
	var stroke_sum := 0.0
	var penalty_sum := 0.0
	var pink_sum := 0.0
	var purple_sum := 0.0
	var pairs := 0
	for golfer in golfers:
		for i in range(sim_count):
			var seed: int = int(options.get("master", 1)) + int(options.get("hole_index", 1)) * 97 + i * 13 + int(golfer.level)
			var pink := HgCampaignAi.simulate_hole(golfer, grid, seed, weather, "pink", true)
			var purple := HgCampaignAi.simulate_hole(golfer, grid, seed, weather, "purple", true)
			total += 1
			if not bool(pink.get("holed", false)):
				softlocks += 1
			stroke_sum += float(pink.get("to_par", 0))
			penalty_sum += float(pink.get("penalties", 0))
			pink_sum += float(pink.get("strokes", 0))
			purple_sum += float(purple.get("strokes", 0))
			pairs += 1
	var mean_to_par := stroke_sum / float(maxi(total, 1))
	return {
		"softlock_rate": float(softlocks) / float(maxi(total, 1)),
		"mean_to_par": mean_to_par,
		"penalty_rate": penalty_sum / float(maxi(total, 1)),
		"purple_delta": (pink_sum - purple_sum) / float(maxi(pairs, 1)),
		"sims": total,
		"weather": weather,
	}


static func _reachable(hole: Dictionary) -> bool:
	var grid := HgGridMap.new()
	grid.apply_dict(hole)
	if grid.pink_tees.is_empty() or grid.green_cells.is_empty():
		return false
	var start: Vector2i = grid.pink_tees[0]
	var step := 18
	var seen := {start: true}
	var queue: Array = [start]
	while not queue.is_empty():
		var cell: Vector2i = queue.pop_front()
		if grid.is_current_green(cell):
			return true
		for direction in HgHoleGenerator.DIRS:
			for dist in range(1, step + 1):
				var next: Vector2i = cell + direction * dist
				if not grid.in_bounds(next) or seen.has(next):
					continue
				var terrain := grid.terrain_at(next)
				if terrain == "W" or terrain == "B":
					continue
				seen[next] = true
				queue.append(next)
	return false


static func _tee_odds(hole: Dictionary, tier: int) -> Dictionary:
	var grid := HgGridMap.new()
	grid.apply_dict(hole)
	var golfer := _golfer_named("scott")
	if golfer == null or grid.pink_tees.is_empty():
		return {"ok": false, "error": "Missing baseline golfer or pink tee."}
	var engine := HgShotEngine.new(HgRulesConfig.new(), grid, HgRng.new(3))
	var start: Vector2i = grid.pink_tees[0]
	var cap := 0.45 if tier >= 4 and str(hole.get("archetype", "")) == "island" else 0.30
	var best := 1.0
	var found := false
	for club in ["driver", "wood", "long_iron", "short_iron"]:
		if not golfer.clubs.has(club):
			continue
		var club_range := int(golfer.club(club).get("range", 8))
		for direction in HgHoleGenerator.DIRS:
			var target: Vector2i = start + direction * mini(club_range, 12)
			if not grid.in_bounds(target):
				continue
			var plan := engine.plan_only(golfer, start, {
				"club": club,
				"target_x": target.x,
				"target_y": target.y,
				"shape": "straight",
				"shape_spaces": 0,
			}, "calm")
			if not plan.get("ok", false):
				continue
			var odds := HgScatterOdds.for_plan(plan, grid, "calm")
			var summary: Dictionary = odds.get("summary", {})
			var water_ob := float(summary.get("water_ob", 1.0))
			best = minf(best, water_ob)
			if water_ob < cap:
				found = true
	if not found:
		return {"ok": false, "error": "No tee shot stays under the water/OB cap.", "best_water_ob": best}
	return {"ok": true, "best_water_ob": best}


static func _golfers_for_tier(tier: int) -> Array:
	var ids: Array = ["scott", "colton"]
	if tier >= 4:
		ids = ["colton", "jackson"]
	elif tier == 3:
		ids = ["phil", "colton"]
	var out: Array = []
	for id in ids:
		var golfer := _golfer_named(id)
		if golfer != null:
			out.append(golfer)
	return out


static func _golfer_named(id: String) -> HgGolfer:
	for golfer in HgGolfer.load_roster():
		if golfer.id == id:
			return golfer
	return null


static func _summary(hard_ok: bool, mean_to_par: float, purple_delta: float, softlock_rate: float) -> String:
	if not hard_ok:
		return "Fail"
	return "Pass — Est. %+0.1f, P−U: %0.1f, %d%% softlock" % [mean_to_par, purple_delta, int(round(softlock_rate * 100.0))]
