class_name HgCampaignEffects
extends RefCounted

## Applies club conditionals, set bonuses, and items after lineup stars are read.
## Stars themselves are never changed here.

var bag: HgCampaignBag
var ball_id: String = "basic"
var glove: String = ""
var accessory: String = ""
var caddie: String = ""
var condition: String = ""
var rain_check: bool = false
var sand_glove_used: bool = false
var first_approach_used: bool = false
var first_putt_used: bool = false
var hole_flags: Dictionary = {}
var shot_flags: Dictionary = {}
var pending_consumable: String = ""


func setup(p_bag: HgCampaignBag) -> void:
	bag = p_bag


func begin_hole() -> void:
	sand_glove_used = false
	first_approach_used = false
	first_putt_used = false
	rain_check = false
	hole_flags = {
		"ding_trees": false,
		"kalloweigh_scatter": false,
		"totalist_approach": false,
		"totalist_putt": false,
		"wedge_approach": false,
		"muzina_late": false,
		"wesley_late": false,
	}
	shot_flags = {}
	pending_consumable = ""


func effective_weather(weather: String) -> String:
	if rain_check:
		return "calm"
	return weather


func effective_lie(lie: String, club_id: String, start: Vector2i, grid: HgGridMap) -> String:
	var card := bag.lineup_card(club_id) if bag != null else {}
	var sand_rough := _has_effect(card, "sand_as_rough")
	if lie == "sand" and sand_rough:
		return "rough"
	if lie == "sand" and glove == "sand_glove" and not sand_glove_used:
		return "rough"
	return lie


func note_sand_shot(original_lie: String) -> void:
	if original_lie == "sand" and glove == "sand_glove":
		sand_glove_used = true


func shape_rule(club_id: String, shape: String, span: Vector2i) -> Dictionary:
	var card := bag.lineup_card(club_id) if bag != null else {}
	var drawback := _drawback(card)
	if shape == "hook" and (bool(drawback.get("no_hook", false)) or bool(drawback.get("no_shape", false))):
		return {"ok": false, "error": "This club cannot hook."}
	if shape == "slice" and (bool(drawback.get("no_slice", false)) or bool(drawback.get("no_shape", false))):
		return {"ok": false, "error": "This club cannot slice."}
	var extra_max := 0
	if shape == "hook":
		extra_max += _effect_int(card, "hook_extra")
		if bag != null and bag.has_bonus("muzina_2"):
			extra_max += 1
	elif shape == "slice":
		extra_max += _effect_int(card, "slice_extra")
		if bag != null and bag.has_bonus("wesley_2"):
			extra_max += 1
	return {"ok": true, "span": Vector2i(span.x, span.y + extra_max), "free_extra": extra_max}


func apply_to_plan(plan: Dictionary, golfer: HgGolfer, grid: HgGridMap, weather: String, request: Dictionary) -> void:
	if bag == null or not plan.get("ok", false):
		return
	var club_id := str(plan.get("club", ""))
	var card := bag.lineup_card(club_id)
	var lie := str(plan.get("lie", "smooth"))
	var shape := str(plan.get("shape", "straight"))
	var tee_shot := bool(plan.get("tee_shot", false))
	var windy := weather != "calm"
	var target: Vector2i = plan.get("target", Vector2i.ZERO)
	var target_green := grid.is_current_green(target)
	var trees := bool(plan.get("tree_triggered", false))
	var start: Vector2i = plan.get("start", Vector2i.ZERO)
	var terrain := grid.terrain_at(start)

	var range_delta := 0
	var scatter_delta := 0
	var tree_delta := 0
	var approach_delta := 0

	range_delta += _conditional_delta(card, "range", lie, windy, tee_shot, shape, trees, target_green)
	scatter_delta += _conditional_delta(card, "scatter", lie, windy, tee_shot, shape, trees, target_green)
	tree_delta += _conditional_delta(card, "tree", lie, windy, tee_shot, shape, trees, target_green)
	approach_delta += _conditional_delta(card, "approach", lie, windy, tee_shot, shape, trees, target_green)

	var drawback := _drawback(card)
	var drawback_when := str(drawback.get("when", ""))
	if drawback_when == "" or _when_matches(drawback_when, lie, windy, tee_shot, shape, trees, target_green):
		if drawback.has("range"):
			range_delta += int(drawback.get("range", 0))
		if drawback.has("scatter"):
			scatter_delta += int(drawback.get("scatter", 0))

	if bag.has_bonus("ding_2"):
		range_delta += 1
	if bag.has_bonus("ding_4"):
		scatter_delta += 1
		if bool(shot_flags.get("ignore_trees", false)) and trees:
			plan["tree_dice"] = 0
			plan["tree_triggered"] = false
			hole_flags["ding_trees"] = true
	if bag.has_bonus("kalloweigh_3"):
		scatter_delta -= 1
		if lie == "rough" or lie == "sand":
			scatter_delta -= 1
	if bag.has_bonus("totalist_3"):
		approach_delta -= 1

	if ball_id == "ding_long_flight":
		scatter_delta += 1
		if club_id == "driver" or club_id == "wood":
			range_delta += 2
	elif ball_id == "kalloweigh_low_drift":
		scatter_delta += -3 if windy else -1
	elif ball_id == "totalist_soft":
		if lie == "sand":
			scatter_delta += 1
		if target_green and not first_approach_used:
			approach_delta -= 1

	if glove == "firm_grip_glove" and (lie == "rough" or terrain == "T" or trees):
		scatter_delta -= 2
	if accessory == "spiked_shoes" and (lie == "rough" or lie == "sand"):
		var club: Dictionary = golfer.club(club_id)
		var smooth := int(club.get("range", 0))
		var restored := mini(smooth, int(plan.get("effective_range", 0)) + 2)
		plan["effective_range"] = restored
	if caddie == "steady_veteran":
		scatter_delta -= 1
	if condition == "rain" and lie == "rough":
		scatter_delta += 1
	if condition == "firm_greens":
		approach_delta += 1
	if pending_consumable == "club_polish" or bool(shot_flags.get("club_polish", false)):
		scatter_delta -= 2

	var new_range := maxi(1, int(plan.get("effective_range", 1)) + range_delta)
	plan["effective_range"] = new_range
	var range_cost := int(plan.get("range_cost", 0))
	var over := maxi(0, range_cost - new_range)
	var big_hitter_clubs: Array = ["driver", "wood"]
	var big_hitter: bool = golfer.ability == "big_hitter" and big_hitter_clubs.has(club_id)
	if over > 0 and not big_hitter:
		plan["ok"] = false
		plan["error"] = "That target is beyond this club's range."
		return
	var scatter := int(plan.get("scatter_dice", 1)) - int(plan.get("over_range", 0)) + over + scatter_delta
	plan["over_range"] = over
	plan["scatter_dice"] = _floor_dice(scatter, true)
	if int(plan.get("tree_dice", 0)) > 0:
		plan["tree_dice"] = _floor_dice(int(plan.get("tree_dice", 0)) + tree_delta, true)
	plan["approach_dice"] = _floor_dice(int(plan.get("approach_dice", 1)) + approach_delta, true)
	plan["campaign_notes"] = "Range %d, scatter %d." % [new_range, int(plan["scatter_dice"])]


func fringe_distance(club_id: String) -> int:
	var card := bag.lineup_card(club_id) if bag != null else {}
	if _has_effect(card, "fringe_two_putt"):
		return 2
	return 3


func putting_bonus(distance: int) -> int:
	var bonus := 0
	if bag != null and bag.has_bonus("totalist_3") and distance == 2:
		bonus += 1
	if accessory == "putting_visor" and not first_putt_used:
		bonus += 1
	return bonus


func mark_putt() -> void:
	first_putt_used = true


func mark_approach() -> void:
	first_approach_used = true


func can_use_once(flag: String) -> bool:
	return not bool(hole_flags.get(flag, false))


func _drawback(card: Dictionary) -> Dictionary:
	if card.is_empty() or bool(card.get("drawback_removed", false)):
		return {}
	return card.get("drawback", {})


func _has_effect(card: Dictionary, key: String) -> bool:
	for effect in card.get("effects", []):
		if bool(effect.get(key, false)):
			return true
	return false


func _effect_int(card: Dictionary, key: String) -> int:
	var total := 0
	for effect in card.get("effects", []):
		total += int(effect.get(key, 0))
	return total


func _conditional_delta(card: Dictionary, key: String, lie: String, windy: bool, tee_shot: bool, shape: String, trees: bool, target_green: bool) -> int:
	var total := 0
	for effect in card.get("effects", []):
		if not effect.has(key):
			continue
		var when := str(effect.get("when", ""))
		if when == "" or _when_matches(when, lie, windy, tee_shot, shape, trees, target_green):
			total += int(effect.get(key, 0))
	return total


func _when_matches(when: String, lie: String, windy: bool, tee_shot: bool, shape: String, trees: bool, target_green: bool) -> bool:
	match when:
		"calm":
			return not windy
		"wind":
			return windy
		"rough":
			return lie == "rough"
		"sand":
			return lie == "sand"
		"smooth":
			return lie == "smooth"
		"rough_or_sand":
			return lie == "rough" or lie == "sand"
		"tee":
			return tee_shot
		"hook":
			return shape == "hook"
		"slice":
			return shape == "slice"
		"trees":
			return trees
		"target_green":
			return target_green
		_:
			return false


func _floor_dice(value: int, required: bool) -> int:
	if not required:
		return maxi(0, value)
	return maxi(1, value)
