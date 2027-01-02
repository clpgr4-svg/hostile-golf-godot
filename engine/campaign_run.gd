class_name HgCampaignRun
extends RefCounted

## One tour season: map, bag, economy, events, save/resume.

const SAVE_PATH := "user://tour_run.json"
const META_PATH := "user://tour_meta.json"
const CLUBS := ["driver", "wood", "long_iron", "short_iron", "wedge"]

static var active: HgCampaignRun = null
static var pending_play: bool = false

var catalog: Dictionary = {}
var meta: Dictionary = {}
var rng: HgRng
var bag: HgCampaignBag
var effects: HgCampaignEffects
var data: Dictionary = {}


func _init() -> void:
	catalog = HgCampaignCatalog.data()
	meta = load_meta()
	bag = HgCampaignBag.new()
	effects = HgCampaignEffects.new()
	effects.setup(bag)
	rng = HgRng.new(1)


static func load_meta(path: String = META_PATH) -> Dictionary:
	var fallback := {
		"reputation": 0,
		"tour_level": 1,
		"unlocked_tour_level": 1,
		"unlocks": [],
		"career": {"seasons": 0, "events_won": 0, "cuts_made": 0, "championships": 0},
	}
	if not FileAccess.file_exists(path):
		return fallback
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return fallback
	var parsed = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		return fallback
	for key in fallback.keys():
		if not parsed.has(key):
			parsed[key] = fallback[key]
	return parsed


static func save_meta(meta_data: Dictionary, path: String = META_PATH) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(meta_data, "\t"))
	return true


static func has_save(path: String = SAVE_PATH) -> bool:
	return FileAccess.file_exists(path)


func start_new(golfer: HgGolfer, seed: int, tour_level: int = 1) -> Dictionary:
	if not HgCampaignCatalog.is_pawn(golfer):
		return {"ok": false, "error": "The Tour starts as a Pawn. Choose a golfer with 20-31 stars."}
	rng = HgRng.new(seed)
	bag.setup_stock(golfer)
	effects.setup(bag)
	var level_info := _tour_level(tour_level)
	var strikes := int(level_info.get("starting_strikes", catalog.get("starting_strikes", 3)))
	data = {
		"version": 1,
		"seed": seed,
		"tour_level": tour_level,
		"golfer": _golfer_dict(golfer),
		"money": int(catalog.get("starting_money", 500)),
		"strikes": strikes,
		"act": 1,
		"screen": "map",
		"status": "Choose a path on the tour map.",
		"map": generate_act_map(1, seed),
		"current_node": "",
		"available": [],
		"balls": ["ding_long_flight", "kalloweigh_low_drift"],
		"ball_in_play": "basic",
		"glove": "",
		"accessory": "",
		"spares": [],
		"consumables": [],
		"caddie": "",
		"sponsor": "",
		"sponsor_act": 0,
		"ability_sponsor": "",
		"sponsor_unlocked": false,
		"practice_half_used": false,
		"bag_rat_used": false,
		"lineup_lock": "",
		"locked_lineup": {},
		"tournament": {},
		"offers": {},
		"reputation_run": 0,
		"season_over": false,
		"season_result": "",
		"hole_note": HgCampaignCatalog.official_hole_note(),
		"ding_every_hole": true,
		"penalties_event": 0,
		"consumable_reward": [],
	}
	_set_available_from_start()
	effects.bag = bag
	save()
	return {"ok": true}


func base_golfer() -> HgGolfer:
	return HgGolfer.from_dict(data.get("golfer", {}))


func play_golfer() -> HgGolfer:
	return bag.effective_golfer(base_golfer())


func generate_act_map(act: int, seed: int) -> Dictionary:
	var local := HgRng.new(seed + act * 997)
	var steps := 5
	var nodes: Array = []
	var columns: Array = []
	for step in range(steps):
		var count := 2 if step == 0 or step == steps - 1 else 3
		var column: Array = []
		for i in range(count):
			var node := _make_node(act, step, i, local, steps)
			nodes.append(node)
			column.append(node["id"])
		columns.append(column)
	for step in range(steps - 1):
		var left: Array = columns[step]
		var right: Array = columns[step + 1]
		for i in range(left.size()):
			var from_id: String = left[i]
			var links: Array = []
			var primary: String = right[mini(i, right.size() - 1)]
			links.append(primary)
			if right.size() > 1 and local.randi_range(0, 1) == 1:
				var other: String = right[local.randi_range(0, right.size() - 1)]
				if not links.has(other):
					links.append(other)
			_node(nodes, from_id)["next"] = links
		# Ensure every next-step node is reachable.
		for right_id in right:
			var reached := false
			for left_id in left:
				if _node(nodes, left_id)["next"].has(right_id):
					reached = true
			if not reached:
				var donor: String = left[local.randi_range(0, left.size() - 1)]
				_node(nodes, donor)["next"].append(right_id)
	if act == 3:
		var champ := {
			"id": "champ",
			"act": 3,
			"step": 5,
			"type": "championship",
			"name": "Tour Championship",
			"holes": int(catalog.get("championship_holes", 18)),
			"cut": 0,
			"major": true,
			"purse_mult": 1.5,
			"tier_min": "",
			"tier_max": "",
			"limited_bag": false,
			"condition": "",
			"generated": true,
			"theme": "monsters",
			"tier": 5,
			"next": [],
		}
		nodes.append(champ)
		for node_id in columns[steps - 1]:
			_node(nodes, node_id)["next"] = ["champ"]
	return {"act": act, "nodes": nodes, "columns": columns, "start": columns[0]}


func _make_node(act: int, step: int, index: int, local: HgRng, steps: int) -> Dictionary:
	var node_type := "tournament"
	var name := "Tour stop"
	if step == 0:
		node_type = "tournament"
		name = str(catalog.get("qualifier_name", "Q-Skull")) if act == 1 else "Opening event"
	elif step == steps - 1:
		node_type = "major" if act >= 2 else "tournament"
		name = "Act Major" if act >= 2 else "Act finale"
	else:
		var palette := ["shop", "practice", "event", "tournament", "clubhouse", "sponsor", "caddie"]
		if act >= 2:
			palette.append("major")
		node_type = str(palette[(step + index + local.randi_range(0, 2)) % palette.size()])
		name = _node_name(node_type)
	var act_info := _act(act)
	var holes := int(act_info.get("holes", 3))
	var cut := int(act_info.get("cut", 6))
	if int(data.get("tour_level", 1)) >= 4 and act == 1:
		cut = 4
	var tier_min := ""
	var tier_max := ""
	var limited := false
	var condition := ""
	if node_type == "tournament" and act == 1 and index == 1 and step == 2:
		tier_max = "bronze"
		name = "Underdog event"
	if node_type == "major":
		holes = int(act_info.get("holes", 6))
		cut = maxi(3, cut - 1)
		if act >= 2:
			tier_min = "bronze" if act == 2 else "silver"
			name = "Invitational Major"
	if act >= 2 and node_type in ["tournament", "major"] and local.randi_range(0, 2) == 0:
		var conditions: Array = catalog.get("tour_conditions", [])
		if conditions.size() > 0:
			var picked: Dictionary = conditions[local.randi_range(0, conditions.size() - 1)]
			condition = str(picked.get("id", ""))
			if condition == "locked_round":
				limited = true
	if node_type == "major" and act == 3 and local.randi_range(0, 1) == 0:
		limited = true
		name = "Limited Bag Major"
	return {
		"id": "a%ds%dn%d" % [act, step, index],
		"act": act,
		"step": step,
		"type": node_type,
		"name": name,
		"holes": holes if node_type in ["tournament", "major"] else 0,
		"cut": cut if node_type in ["tournament", "major"] else 0,
		"major": node_type == "major",
		"purse_mult": 1.5 if node_type == "major" else 1.0,
		"tier_min": tier_min,
		"tier_max": tier_max,
		"limited_bag": limited,
		"condition": condition,
		"qualifier": act == 1 and step == 0,
		"generated": node_type in ["tournament", "major"] and not (act == 1 and step == 0) and local.randi_range(0, 1) == 0,
		"theme": _theme_for_act(act),
		"tier": 1 if act == 1 and step == 0 else (2 if act == 1 else (3 if act == 2 else 4)),
		"next": [],
	}


func _theme_for_act(act: int) -> String:
	if act >= 3:
		return "monsters"
	if act == 2:
		return "dunes"
	return "parkland"


func _node_name(node_type: String) -> String:
	match node_type:
		"shop":
			return "Pro Shop"
		"practice":
			return "Practice Range"
		"event":
			return "Random event"
		"clubhouse":
			return "Clubhouse"
		"sponsor":
			return "Sponsor"
		"caddie":
			return "Caddie"
		"major":
			return "Major"
		"tournament":
			return "Tournament"
		_:
			return node_type


func available_nodes() -> Array:
	var ids: Array = data.get("available", [])
	var out: Array = []
	for node_id in ids:
		out.append(node_by_id(str(node_id)))
	return out


func node_by_id(node_id: String) -> Dictionary:
	return _node(data.get("map", {}).get("nodes", []), node_id)


func enter_node(node_id: String) -> Dictionary:
	if data.get("season_over", false):
		return {"ok": false, "error": "The season is over."}
	if not data.get("available", []).has(node_id):
		return {"ok": false, "error": "That stop is not on your current path."}
	var node := node_by_id(node_id)
	if node.is_empty():
		return {"ok": false, "error": "Unknown stop."}
	var tier_check := bag.validate_lineup(str(node.get("tier_min", "")), str(node.get("tier_max", "")))
	if node.get("type", "") in ["tournament", "major", "championship"] and not tier_check.get("ok", false):
		data["screen"] = "lineup"
		data["pending_enter"] = node_id
		data["status"] = str(tier_check.get("error", "Adjust the lineup for this event."))
		save()
		return {"ok": true, "screen": "lineup"}
	data["current_node"] = node_id
	data["available"] = []
	match str(node.get("type", "")):
		"tournament", "major", "championship":
			return start_tournament(node)
		"shop":
			data["offers"] = _shop_offers()
			data["screen"] = "shop"
			data["status"] = "Pro Shop. Buy, sell, trade, or discard."
		"practice":
			data["practice_left"] = 2
			data["screen"] = "practice"
			data["status"] = "Practice Range. Two services this visit."
		"event":
			var events: Array = catalog.get("events", [])
			data["offers"] = {"event": events[rng.randi_range(0, events.size() - 1)]}
			data["screen"] = "event"
			data["status"] = "A tour event."
		"clubhouse":
			data["offers"] = {"consumables": _pick_consumables(3)}
			data["screen"] = "clubhouse"
			data["status"] = "Clubhouse. Take $150 or one consumable."
		"sponsor":
			data["offers"] = {"sponsors": _pick_two("sponsors")}
			data["screen"] = "sponsor"
			data["status"] = "Choose a sponsor deal."
		"caddie":
			data["offers"] = {"caddies": _pick_two("caddies")}
			data["screen"] = "caddie"
			data["status"] = "Hire a caddie."
		_:
			data["screen"] = "map"
	save()
	return {"ok": true, "screen": data["screen"]}


func start_tournament(node: Dictionary) -> Dictionary:
	var field := _build_field(node)
	var holes := _event_holes(int(node.get("holes", 3)), node)
	data["tournament"] = {
		"node": node.duplicate(true),
		"field": field,
		"holes": holes,
		"hole_index": 0,
		"phase": "prehole",
		"leaderboard": [],
		"made_cut": false,
		"place": 0,
		"purse": 0,
		"player_scores": [],
	}
	data["bag_rat_used"] = false
	data["penalties_event"] = 0
	data["ding_every_hole"] = true
	data["lineup_lock"] = "event" if bool(node.get("limited_bag", false)) else ("round" if str(data.get("caddie", "")) == "steady_veteran" or str(node.get("condition", "")) == "locked_round" else "")
	if str(data.get("lineup_lock", "")) != "":
		data["locked_lineup"] = bag.lineup.duplicate(true)
	if bag.has_bonus("kalloweigh_2") and data["balls"].size() < 6:
		data["balls"].append("kalloweigh_low_drift")
	_prepare_hole()
	data["screen"] = "prehole"
	data["status"] = "Weather is in. Set the lineup and ball, then play."
	save()
	return {"ok": true, "screen": "prehole"}


func _prepare_hole() -> void:
	var tour: Dictionary = data["tournament"]
	var hole_info: Dictionary = tour["holes"][int(tour["hole_index"])]
	var weather := _draw_weather(str(tour.get("node", {}).get("condition", "")), hole_info)
	tour["weather"] = weather
	tour["next_weather"] = ""
	if str(data.get("caddie", "")) == "local_forecaster" and int(tour["hole_index"]) + 1 < tour["holes"].size():
		var next_info: Dictionary = tour["holes"][int(tour["hole_index"]) + 1]
		tour["next_weather"] = _peek_weather(str(tour.get("node", {}).get("condition", "")), next_info)
	tour["lineup_changed"] = false
	tour["phase"] = "prehole"
	data["tournament"] = tour
	effects.begin_hole()
	effects.ball_id = str(data.get("ball_in_play", "basic"))
	effects.glove = str(data.get("glove", ""))
	effects.accessory = str(data.get("accessory", ""))
	effects.caddie = str(data.get("caddie", ""))
	effects.condition = str(tour.get("node", {}).get("condition", ""))
	data["hole_path"] = hole_info.get("path", HgMapBuilder.OFFICIAL_HOLE_PATH)
	data["hole_name"] = hole_info.get("name", "Hole")


func confirm_prehole() -> Dictionary:
	var node: Dictionary = data.get("tournament", {}).get("node", {})
	var check := bag.validate_lineup(str(node.get("tier_min", "")), str(node.get("tier_max", "")))
	if not check.get("ok", false):
		return check
	if _ding_lineup_count() < 2:
		data["ding_every_hole"] = false
	data["screen"] = "play"
	HgCampaignRun.pending_play = true
	HgCampaignRun.active = self
	save()
	return {"ok": true}


func change_lineup(slot: String, uid: String) -> Dictionary:
	var tour: Dictionary = data.get("tournament", {})
	var lock := str(data.get("lineup_lock", ""))
	if lock != "" and bool(tour.get("lineup_changed", false)) == false and data.get("screen", "") == "prehole":
		# First hole of a locked event may still set the locked lineup.
		if int(tour.get("hole_index", 0)) > 0 or lock == "event" and int(tour.get("hole_index", 0)) > 0:
			return {"ok": false, "error": "The lineup is locked."}
	if lock != "" and int(tour.get("hole_index", 0)) > 0:
		return {"ok": false, "error": "The lineup is locked for this event."}
	if data.get("screen", "") == "prehole" and bool(tour.get("lineup_changed", false)):
		return {"ok": false, "error": "The lineup can change only once per hole."}
	var previous: Dictionary = bag.lineup.duplicate(true)
	var result := bag.set_lineup_slot(slot, uid)
	if not result.get("ok", false):
		return result
	var node: Dictionary = tour.get("node", {})
	var check := bag.validate_lineup(str(node.get("tier_min", "")), str(node.get("tier_max", "")))
	if data.get("screen", "") == "prehole" and not check.get("ok", false):
		bag.lineup = previous
		return check
	if data.get("screen", "") == "prehole":
		tour["lineup_changed"] = true
		data["tournament"] = tour
	if lock != "" and int(tour.get("hole_index", 0)) == 0:
		data["locked_lineup"] = bag.lineup.duplicate(true)
	save()
	return {"ok": true, "level": bag.effective_level(), "tier": bag.effective_tier()}


func bag_rat_swap(slot: String, uid: String) -> Dictionary:
	if str(data.get("caddie", "")) != "bag_rat":
		return {"ok": false, "error": "Bag Rat is not hired."}
	if bool(data.get("bag_rat_used", false)):
		return {"ok": false, "error": "Bag Rat has already swapped a club this event."}
	var result := bag.set_lineup_slot(slot, uid)
	if result.get("ok", false):
		data["bag_rat_used"] = true
		save()
	return result


func choose_ball(ball_id: String) -> Dictionary:
	if ball_id != "basic" and not data.get("balls", []).has(ball_id):
		return {"ok": false, "error": "That ball is not in the pouch."}
	data["ball_in_play"] = ball_id
	effects.ball_id = ball_id
	save()
	return {"ok": true}


func finish_player_hole(strokes: int, penalties: int, lost_ball: bool) -> Dictionary:
	var tour: Dictionary = data.get("tournament", {})
	if tour.is_empty():
		return {"ok": false, "error": "No event is underway."}
	var hole_info: Dictionary = tour["holes"][int(tour["hole_index"])]
	var hole := HgGridMap.load_json(str(hole_info.get("path", "")))
	var weather := str(tour.get("weather", "calm"))
	var scores: Array = []
	scores.append({"id": "player", "name": str(data.get("golfer", {}).get("name", "You")), "strokes": strokes, "player": true})
	var seed := int(data.get("seed", 1)) + int(tour.get("hole_index", 0)) * 17 + int(data.get("act", 1)) * 100
	for i in range(tour.get("field", []).size()):
		var ai: Dictionary = tour["field"][i]
		var golfer := HgGolfer.from_dict(ai.get("golfer", {}))
		var sim := HgCampaignAi.simulate_hole(golfer, hole, seed + i * 13, weather)
		var total := int(ai.get("strokes", 0)) + int(sim.get("strokes", hole.par + 2))
		ai["strokes"] = total
		tour["field"][i] = ai
		scores.append({"id": ai.get("id", ""), "name": ai.get("name", ""), "strokes": total, "player": false})
	var player_total := 0
	for prev in tour.get("player_scores", []):
		player_total += int(prev)
	player_total += strokes
	var player_scores: Array = tour.get("player_scores", [])
	player_scores.append(strokes)
	tour["player_scores"] = player_scores
	tour["player_total"] = player_total
	scores[0]["strokes"] = player_total
	scores.sort_custom(func(a, b): return int(a["strokes"]) < int(b["strokes"]))
	tour["leaderboard"] = scores
	data["penalties_event"] = int(data.get("penalties_event", 0)) + penalties
	if lost_ball and str(data.get("ball_in_play", "basic")) != "basic":
		_lose_ball(str(data.get("ball_in_play", "")))
		data["ball_in_play"] = "basic"
	tour["hole_index"] = int(tour["hole_index"]) + 1
	data["tournament"] = tour
	HgCampaignRun.pending_play = false
	if int(tour["hole_index"]) >= tour["holes"].size():
		return finish_tournament()
	_prepare_hole()
	data["screen"] = "leaderboard"
	data["status"] = "Hole complete. Review the leaderboard, then play the next hole."
	save()
	return {"ok": true, "screen": "leaderboard"}


func finish_tournament() -> Dictionary:
	var tour: Dictionary = data.get("tournament", {})
	var board: Array = tour.get("leaderboard", [])
	var place := 8
	var player_strokes := int(tour.get("player_total", 999))
	var tied := 0
	for i in range(board.size()):
		if int(board[i].get("strokes", 0)) < player_strokes:
			place = i + 2
		if int(board[i].get("strokes", 0)) == player_strokes:
			tied += 1
	# place is 1-based rank with ties sharing the best place
	place = 1
	for row in board:
		if not bool(row.get("player", false)) and int(row.get("strokes", 0)) < player_strokes:
			place += 1
	var node: Dictionary = tour.get("node", {})
	var cut := int(node.get("cut", 0))
	var championship := str(node.get("type", "")) == "championship"
	var made := championship or place <= cut
	tour["place"] = place
	tour["made_cut"] = made
	tour["tied"] = tied
	var purse := 0
	if made and not championship:
		purse = purse_for(int(data.get("act", 1)), place, bool(node.get("major", false)), tied, board, player_strokes)
		if bool(node.get("limited_bag", false)):
			purse = int(round(float(purse) * 1.5))
		if str(data.get("sponsor", "")) == "indie_store":
			purse = int(floor(float(purse) * 0.9))
	tour["purse"] = purse
	data["money"] = int(data.get("money", 0)) + purse
	if made:
		_add_reputation(int(catalog.get("reputation", {}).get("make_cut", 10)))
		data["meta_cuts"] = true
		meta["career"]["cuts_made"] = int(meta.get("career", {}).get("cuts_made", 0)) + 1
		if place == 1:
			_add_reputation(int(catalog.get("reputation", {}).get("win_event", 25)))
			meta["career"]["events_won"] = int(meta.get("career", {}).get("events_won", 0)) + 1
		if str(data.get("caddie", "")) == "steady_veteran":
			data["money"] = int(data.get("money", 0)) + 100
		if bag.has_bonus("wesley_3") and place <= 3:
			data["money"] = int(data.get("money", 0)) + 100
	else:
		data["strikes"] = int(data.get("strikes", 0)) - 1
		if str(data.get("sponsor", "")) == "totalist_greens":
			data["money"] = maxi(0, int(data.get("money", 0)) - 100)
	_apply_sponsor(made, place, player_strokes, tour)
	_maybe_unlock_ability_sponsor(node, made, place)
	if str(data.get("sponsor", "")) == "indie_store":
		data["money"] = int(data.get("money", 0)) + 100
	data["tournament"] = tour
	if int(data.get("strikes", 0)) <= 0:
		return end_season("Tour Card lost. Three missed cuts ended the season.")
	if championship:
		return _finish_championship(place, player_strokes, board)
	data["offers"] = {"draft": build_draft(made, bool(node.get("major", false)))}
	if place == 1:
		data["consumable_reward"] = _pick_consumables(2)
	else:
		data["consumable_reward"] = []
	data["screen"] = "results"
	data["status"] = "Made the cut. Collect the purse and draft a club." if made else "Missed the cut. One strike, and a smaller draft."
	save_meta(meta)
	save()
	return {"ok": true, "screen": "results", "made_cut": made, "place": place, "purse": purse}


func purse_for(act: int, place: int, major: bool, tied: int, board: Array, player_strokes: int) -> int:
	var act_info := _act(act)
	var table: Array = act_info.get("purse", [])
	if place < 1 or place > table.size():
		return 0
	var total := 0
	var last := place + maxi(0, tied - 1)
	for slot in range(place, last + 1):
		if slot >= 1 and slot <= table.size():
			total += int(table[slot - 1])
	var share := int(floor(float(total) / float(maxi(1, tied))))
	if major:
		share = int(round(float(share) * float(catalog.get("major_purse_multiplier", 1.5))))
	return share


func build_draft(made_cut: bool, major: bool) -> Array:
	var count := 3 if made_cut else 2
	if _is_free_agent():
		count = 4
	var act := int(data.get("act", 1))
	var pool := _draft_pool(act, made_cut, major)
	var offers: Array = []
	var types := {}
	var guard := 0
	while offers.size() < count and guard < 80 and pool.size() > 0:
		guard += 1
		var card: Dictionary = pool[rng.randi_range(0, pool.size() - 1)]
		var already := false
		for offer in offers:
			if str(offer.get("id", "")) == str(card.get("id", "")):
				already = true
		if already:
			continue
		offers.append(card)
		types[str(card.get("type", ""))] = true
	if types.size() < 2 and pool.size() > 1:
		for card in pool:
			if not types.has(str(card.get("type", ""))):
				if offers.size() > 0:
					offers[offers.size() - 1] = card
				break
	# Prefer a brand already in the bag.
	var bag_brand := _bag_brand()
	if bag_brand != "":
		var has_brand := false
		for offer in offers:
			if str(offer.get("brand", "")) == bag_brand:
				has_brand = true
		if not has_brand:
			for card in pool:
				if str(card.get("brand", "")) == bag_brand:
					offers[0] = card
					break
	_guarantee_sponsor_card(offers, pool)
	return offers


func take_draft(catalog_id: String, replace_uid: String = "") -> Dictionary:
	if catalog_id == "":
		data["money"] = int(data.get("money", 0)) + int(catalog.get("draft_skip_money", 75))
		return leave_node()
	if bag.clubs.size() >= 14 and replace_uid == "":
		return {"ok": false, "error": "The bag is full. Replace a club or skip."}
	if replace_uid != "":
		var removed := bag.remove_club(replace_uid)
		if not removed.get("ok", false):
			return removed
	var added := bag.add_catalog_club(catalog_id)
	if not added.get("ok", false):
		return added
	return leave_node()


func leave_node() -> Dictionary:
	var node := node_by_id(str(data.get("current_node", "")))
	data["available"] = node.get("next", []).duplicate()
	data["current_node"] = ""
	data["tournament"] = {}
	data["lineup_lock"] = ""
	data["screen"] = "map"
	data["status"] = "Choose the next stop."
	if data.get("available", []).is_empty():
		return _advance_act_or_finish()
	save()
	return {"ok": true, "screen": "map"}


func buy_item(kind: String, item_id: String) -> Dictionary:
	var price := shop_price(kind, item_id)
	if int(data.get("money", 0)) < price:
		return {"ok": false, "error": "Not enough money."}
	if kind == "clubs":
		var added := bag.add_catalog_club(item_id)
		if not added.get("ok", false):
			return added
	elif kind == "balls":
		if data.get("balls", []).size() >= 6:
			return {"ok": false, "error": "The ball pouch holds 6 special balls."}
		data["balls"].append(item_id)
	elif kind == "accessories":
		var card := HgCampaignCatalog.item("accessories", item_id)
		var slot := str(card.get("slot", "other"))
		if slot == "glove":
			if str(data.get("glove", "")) != "":
				if data.get("spares", []).size() >= 2:
					return {"ok": false, "error": "No spare accessory slot."}
				data["spares"].append(data["glove"])
			data["glove"] = item_id
		else:
			if str(data.get("accessory", "")) != "":
				if data.get("spares", []).size() >= 2:
					return {"ok": false, "error": "No spare accessory slot."}
				data["spares"].append(data["accessory"])
			data["accessory"] = item_id
	elif kind == "consumables":
		if data.get("consumables", []).size() >= 3:
			return {"ok": false, "error": "You can carry 3 consumables."}
		data["consumables"].append(item_id)
	else:
		return {"ok": false, "error": "Unknown item."}
	data["money"] = int(data.get("money", 0)) - price
	save()
	return {"ok": true}


func shop_price(kind: String, item_id: String) -> int:
	var price := 0
	if kind == "clubs":
		price = HgCampaignCatalog.price_for(str(HgCampaignCatalog.club_card(item_id).get("rarity", "tour")))
		if bag.has_bonus("ding_3") and str(HgCampaignCatalog.club_card(item_id).get("brand", "")) == "ding":
			price = int(round(float(price) * 0.8))
	else:
		price = int(HgCampaignCatalog.item(kind, item_id).get("price", 0))
		if kind == "balls" and bag.has_bonus("ding_3") and str(HgCampaignCatalog.item("balls", item_id).get("brand", "")) == "ding":
			price = int(round(float(price) * 0.8))
	var markup := float(_tour_level(int(data.get("tour_level", 1))).get("shop_markup", 0.0))
	if markup > 0.0:
		price = int(round(float(price) * (1.0 + markup)))
	return price


func sell_club(uid: String) -> Dictionary:
	var card := bag.club_by_uid(uid)
	var check := bag.can_remove(uid)
	if not check.get("ok", false):
		return check
	var value := bag.sell_value(card)
	var removed := bag.remove_club(uid)
	if not removed.get("ok", false):
		return removed
	data["money"] = int(data.get("money", 0)) + value
	save()
	return {"ok": true, "value": value}


func trade_club(uid: String) -> Dictionary:
	var card := bag.club_by_uid(uid)
	if card.is_empty() or bool(card.get("stock", false)):
		return {"ok": false, "error": "Trade a drafted or bought club."}
	var pool := _cards_of(str(card.get("type", "")), str(card.get("rarity", "tour")))
	if pool.is_empty():
		return {"ok": false, "error": "No trade offer."}
	var pick: Dictionary = pool[rng.randi_range(0, pool.size() - 1)]
	return bag.replace_with_card(uid, str(pick.get("id", "")))


func practice_cost(service: String, uid: String, skill: String = "") -> int:
	var cost := 0
	if service == "tune":
		var card := bag.club_by_uid(uid)
		var stars: Array = card.get("stars", [1, 1, 1, 1])
		if bool(card.get("stock", false)):
			stars = bag._row_array(bag.printed.get(str(card.get("type", "")), {}))
		var index := HgCampaignBag.SKILLS.find(skill)
		var next_star := int(stars[index]) + 1 if index >= 0 else 2
		cost = int(catalog.get("tune_costs", {}).get(str(next_star), 150))
		if bag.has_bonus("totalist_2"):
			cost = maxi(50, cost - 50)
	elif service == "reroll":
		var rarity := str(bag.club_by_uid(uid).get("rarity", "tour"))
		cost = 150 if rarity == "signature" else 100
	elif service == "drawback":
		cost = 200
	if bag.has_bonus("muzina_3"):
		cost = int(round(float(cost) * 0.75))
	if str(data.get("caddie", "")) == "practice_partner" and not bool(data.get("practice_half_used", false)):
		cost = int(ceil(float(cost) / 2.0))
	return cost


func use_practice(service: String, uid: String, skill: String = "") -> Dictionary:
	if int(data.get("practice_left", 0)) <= 0:
		return {"ok": false, "error": "No Practice Range services left this visit."}
	var cost := practice_cost(service, uid, skill)
	if int(data.get("money", 0)) < cost:
		return {"ok": false, "error": "Not enough money."}
	var result := {"ok": false, "error": "Unknown service."}
	if service == "tune":
		result = bag.tune(uid, skill)
	elif service == "drawback":
		result = bag.remove_drawback(uid)
	elif service == "reroll":
		var card := bag.club_by_uid(uid)
		var pool := _cards_of(str(card.get("type", "")), str(card.get("rarity", "tour")))
		var offers: Array = []
		for item in pool:
			if str(item.get("id", "")) != str(card.get("catalog_id", "")):
				offers.append(item)
			if offers.size() >= 2:
				break
		data["offers"] = {"reroll_uid": uid, "reroll": offers}
		result = {"ok": true, "offers": offers}
	if not result.get("ok", false):
		return result
	data["money"] = int(data.get("money", 0)) - cost
	data["practice_left"] = int(data.get("practice_left", 0)) - 1
	if str(data.get("caddie", "")) == "practice_partner":
		data["practice_half_used"] = true
	save()
	return result


func accept_reroll(catalog_id: String) -> Dictionary:
	var uid := str(data.get("offers", {}).get("reroll_uid", ""))
	if catalog_id == "":
		return {"ok": true}
	return bag.replace_with_card(uid, catalog_id)


func resolve_event(choice: String) -> Dictionary:
	var event: Dictionary = data.get("offers", {}).get("event", {})
	var event_id := str(event.get("id", ""))
	if event_id == "club_fitting":
		if choice == "cash":
			data["money"] = int(data.get("money", 0)) + 50
		elif choice == "tune":
			data["practice_left"] = 1
			data["screen"] = "practice"
			data["status"] = "Free fitting. Tune one skill."
			save()
			return {"ok": true}
	elif event_id == "lost_club":
		if choice == "pay":
			if int(data.get("money", 0)) < 80:
				return {"ok": false, "error": "Not enough money."}
			data["money"] = int(data.get("money", 0)) - 80
		elif choice == "drop":
			var dropped := false
			for card in bag.clubs:
				if bag.can_remove(str(card.get("uid", ""))).get("ok", false):
					bag.remove_club(str(card.get("uid", "")))
					dropped = true
					break
			if not dropped:
				return {"ok": false, "error": "No spare club to drop."}
	elif event_id == "rain_practice":
		if choice == "safe":
			_add_consumable("rain_check")
		elif choice == "risk":
			if rng.randi_range(1, 2) == 1:
				data["strikes"] = int(data.get("strikes", 0)) - 1
				if int(data.get("strikes", 0)) <= 0:
					return end_season("The rainy practice cost the last strike.")
			else:
				var pros := _rarity_pool("pro")
				if pros.size() > 0 and bag.clubs.size() < 14:
					bag.add_catalog_club(str(pros[rng.randi_range(0, pros.size() - 1)].get("id", "")))
	return leave_node()


func clubhouse_choice(choice: String) -> Dictionary:
	if choice == "money":
		data["money"] = int(data.get("money", 0)) + int(catalog.get("clubhouse_money", 150))
	else:
		_add_consumable(choice)
	return leave_node()


func sign_sponsor(sponsor_id: String) -> Dictionary:
	var card := HgCampaignCatalog.item("sponsors", sponsor_id)
	data["sponsor"] = sponsor_id
	data["sponsor_act"] = int(data.get("act", 1))
	data["money"] = int(data.get("money", 0)) + int(card.get("sign_money", 0))
	return leave_node()


func hire_caddie(caddie_id: String) -> Dictionary:
	var card := HgCampaignCatalog.item("caddies", caddie_id)
	var fee := int(card.get("fee", 0))
	if int(data.get("money", 0)) < fee:
		return {"ok": false, "error": "Not enough money for the hiring fee."}
	data["money"] = int(data.get("money", 0)) - fee
	data["caddie"] = caddie_id
	return leave_node()


func take_consumable_reward(item_id: String) -> Dictionary:
	if item_id != "":
		_add_consumable(item_id)
	data["consumable_reward"] = []
	save()
	return {"ok": true}


func use_consumable(item_id: String) -> Dictionary:
	if not data.get("consumables", []).has(item_id):
		return {"ok": false, "error": "That consumable is not in the bag."}
	if item_id == "rain_check":
		effects.rain_check = true
	effects.pending_consumable = item_id
	return {"ok": true}


func consume_pending() -> void:
	var item_id := str(effects.pending_consumable)
	if item_id == "":
		return
	var kept: Array = []
	var removed := false
	for item in data.get("consumables", []):
		if not removed and str(item) == item_id:
			removed = true
			continue
		kept.append(item)
	data["consumables"] = kept
	effects.pending_consumable = ""
	save()


func end_season(reason: String) -> Dictionary:
	data["season_over"] = true
	data["season_result"] = reason
	data["screen"] = "season"
	_add_reputation(int(catalog.get("reputation", {}).get("finish_season", 15)))
	meta["career"]["seasons"] = int(meta.get("career", {}).get("seasons", 0)) + 1
	save_meta(meta)
	save()
	return {"ok": true, "screen": "season"}


func buy_unlock(unlock_id: String) -> Dictionary:
	var chosen := {}
	for item in catalog.get("unlocks", []):
		if str(item.get("id", "")) == unlock_id:
			chosen = item
	if chosen.is_empty():
		return {"ok": false, "error": "Unknown unlock."}
	if meta.get("unlocks", []).has(unlock_id):
		return {"ok": false, "error": "Already unlocked."}
	var cost := int(chosen.get("cost", 0))
	if int(meta.get("reputation", 0)) < cost:
		return {"ok": false, "error": "Not enough Tour Reputation."}
	meta["reputation"] = int(meta.get("reputation", 0)) - cost
	meta["unlocks"].append(unlock_id)
	save_meta(meta)
	return {"ok": true}


func save(path: String = SAVE_PATH) -> bool:
	var payload := data.duplicate(true)
	payload["bag"] = bag.to_dict()
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(payload, "\t"))
	return true


func load_save(path: String = SAVE_PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "error": "No saved season."}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"ok": false, "error": "Could not read the saved season."}
	var parsed = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"ok": false, "error": "The saved season is unreadable."}
	data = parsed
	_normalize_sponsor_save()
	bag.from_dict(data.get("bag", {}))
	effects.setup(bag)
	rng = HgRng.new(int(data.get("seed", 1)))
	HgCampaignRun.active = self
	return {"ok": true}


func clear_save(path: String = SAVE_PATH) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _finish_championship(place: int, player_strokes: int, board: Array) -> Dictionary:
	var ties: Array = []
	for row in board:
		if int(row.get("strokes", 0)) == player_strokes:
			ties.append(row)
	if ties.size() > 1:
		var hole_info: Dictionary = _event_holes(1)[0]
		var hole := HgGridMap.load_json(str(hole_info.get("path", HgMapBuilder.OFFICIAL_HOLE_PATH)))
		var playoff: Array = []
		for row in ties:
			var strokes := 6
			if bool(row.get("player", false)):
				var sim := HgCampaignAi.simulate_hole(play_golfer(), hole, int(data.get("seed", 1)) + 909, "calm")
				strokes = int(sim.get("strokes", 6))
			else:
				for member in data.get("tournament", {}).get("field", []):
					if str(member.get("id", "")) == str(row.get("id", "")):
						var sim := HgCampaignAi.simulate_hole(HgGolfer.from_dict(member.get("golfer", {})), hole, int(data.get("seed", 1)) + 919, "calm")
						strokes = int(sim.get("strokes", 6))
			playoff.append({"name": row.get("name", ""), "strokes": strokes, "player": row.get("player", false)})
		playoff.sort_custom(func(a, b): return int(a["strokes"]) < int(b["strokes"]))
		data["playoff"] = playoff
		place = 1
		var player_playoff := 99
		for row in playoff:
			if bool(row.get("player", false)):
				player_playoff = int(row.get("strokes", 99))
		for row in playoff:
			if not bool(row.get("player", false)) and int(row.get("strokes", 0)) < player_playoff:
				place += 1
	var won := place == 1
	if won:
		_add_reputation(int(catalog.get("reputation", {}).get("win_championship", 50)))
		meta["career"]["championships"] = int(meta.get("career", {}).get("championships", 0)) + 1
		meta["unlocked_tour_level"] = maxi(int(meta.get("unlocked_tour_level", 1)), int(data.get("tour_level", 1)) + 1)
	return end_season("Tour Championship finished in place %d." % place)


func _advance_act_or_finish() -> Dictionary:
	var act := int(data.get("act", 1))
	if act >= 3:
		data["screen"] = "map"
		save()
		return {"ok": true}
	act += 1
	data["act"] = act
	data["practice_half_used"] = false
	if int(data.get("sponsor_act", 0)) != act:
		data["sponsor"] = ""
	data["map"] = generate_act_map(act, int(data.get("seed", 1)))
	_set_available_from_start()
	data["screen"] = "map"
	data["status"] = "Act %d. Choose a path." % act
	save()
	return {"ok": true, "screen": "map"}


func _set_available_from_start() -> void:
	data["available"] = data.get("map", {}).get("start", []).duplicate()


func _build_field(node: Dictionary) -> Array:
	var act_info := _act(int(node.get("act", data.get("act", 1))))
	var tiers: Array = act_info.get("ai_tiers", ["pawn"])
	if bool(node.get("major", false)) or str(node.get("type", "")) == "championship":
		if int(data.get("act", 1)) == 1:
			tiers = ["bronze", "silver"]
		elif int(data.get("act", 1)) == 2:
			tiers = ["silver", "gold"]
		else:
			tiers = ["gold", "emerald"]
	var primary: Array = []
	var secondary: Array = []
	for golfer in HgGolfer.load_roster():
		if golfer.id == str(data.get("golfer", {}).get("id", "")):
			continue
		if golfer.tier == str(tiers[0]):
			primary.append(golfer)
		elif tiers.has(golfer.tier):
			secondary.append(golfer)
	var field: Array = []
	_fill_field(field, primary, 5 if str(tiers[0]) == "pawn" else 4)
	_fill_field(field, secondary, 7)
	_fill_field(field, primary, 7)
	return field


func _fill_field(field: Array, pool: Array, limit: int) -> void:
	var guard := 0
	while field.size() < limit and pool.size() > 0 and guard < 40:
		guard += 1
		var pick: HgGolfer = pool[rng.randi_range(0, pool.size() - 1)]
		var used := false
		for member in field:
			if str(member.get("id", "")) == pick.id:
				used = true
		if used:
			continue
		field.append({"id": pick.id, "name": pick.golfer_name, "golfer": _golfer_dict(pick), "strokes": 0})


func _event_holes(count: int, node: Dictionary = {}) -> Array:
	if bool(node.get("generated", false)):
		var generated := _generated_event_holes(count, node)
		if not generated.is_empty():
			return generated
	var rotation := HgCampaignCatalog.tour_holes()
	var curated: Array = []
	for hole in rotation:
		if not str(hole.get("id", "")).begins_with("gen_"):
			curated.append(hole)
	if curated.is_empty():
		curated = rotation
	if curated.is_empty():
		curated = [{"path": HgMapBuilder.OFFICIAL_HOLE_PATH, "name": "Origin A Hole 1", "par": 5}]
	var holes: Array = []
	for i in range(count):
		holes.append(curated[i % curated.size()])
	return holes


func _generated_event_holes(count: int, node: Dictionary) -> Array:
	var scope := str(count)
	if count >= 18:
		scope = "18"
	elif count == 9:
		scope = "9"
	var tier := int(node.get("tier", 3))
	var theme := str(node.get("theme", "parkland"))
	var master := absi(int(data.get("seed", 1)) + str(node.get("id", "")).hash()) & 0xFFFFFFFFFF
	var seed_text := HgCourseSeed.format_seed(scope, tier, theme, master)
	var result := HgCourseGenerator.generate({
		"seed": seed_text,
		"hole_count": count,
		"tier": tier,
		"theme": theme,
		"qc": true,
		"sims": 1,
		"name": str(node.get("name", "Generated Event")),
	})
	if not result.get("ok", false):
		return []
	HgCourseGenerator.save_result(result)
	var holes: Array = []
	var profile := HgMapBuilder.theme_weather_profile(theme)
	for hole in result.get("holes", []):
		holes.append({
			"path": HgMapBuilder.custom_hole_path(str(hole.get("id", ""))),
			"name": str(hole.get("name", "Hole")),
			"par": int(hole.get("par", 4)),
			"id": str(hole.get("id", "")),
			"weather_profile": profile,
			"generated": true,
		})
	if count < holes.size():
		holes.resize(count)
	return holes


func _draw_weather(condition: String, hole_info: Dictionary = {}) -> String:
	var profile := HgMapBuilder.default_weather_profile()
	if hole_info.has("weather_profile"):
		profile = HgMapBuilder.normalize_weather_profile(hole_info.get("weather_profile"))
	elif str(hole_info.get("path", "")) != "":
		var hole := HgMapBuilder.load_hole_file(str(hole_info.get("path", "")))
		if hole.has("weather_profile"):
			profile = HgMapBuilder.normalize_weather_profile(hole.get("weather_profile"))
	var weather := HgMapBuilder.draw_weather(profile, rng)
	if condition == "wind_every_hole" and weather == "calm":
		weather = str(["north", "south", "west", "east"][rng.randi_range(0, 3)])
	return weather


func _peek_weather(condition: String, hole_info: Dictionary = {}) -> String:
	return _draw_weather(condition, hole_info)


func _shop_offers() -> Dictionary:
	return {
		"clubs": _pick_cards(4),
		"balls": catalog.get("balls", []),
		"accessories": catalog.get("accessories", []),
		"consumables": catalog.get("consumables", []),
	}


func _pick_cards(count: int) -> Array:
	var pool := _available_cards()
	var out: Array = []
	var guard := 0
	while out.size() < count and pool.size() > 0 and guard < 30:
		guard += 1
		var card: Dictionary = pool[rng.randi_range(0, pool.size() - 1)]
		var seen := false
		for item in out:
			if str(item.get("id", "")) == str(card.get("id", "")):
				seen = true
		if not seen:
			out.append(card)
	return out


func _available_cards() -> Array:
	var unlocks: Array = meta.get("unlocks", [])
	var out: Array = []
	for card in catalog.get("clubs", []):
		var need := int(card.get("unlock_reputation", 0))
		if need > 0 and not unlocks.has(str(card.get("id", ""))):
			continue
		out.append(card)
	return out


func _draft_pool(act: int, made_cut: bool, major: bool) -> Array:
	var rarities: Array = ["tour"]
	if not made_cut:
		rarities = ["tour"]
	elif act == 1:
		rarities = ["tour", "tour", "tour", "pro"]
	elif act == 2:
		rarities = ["pro", "pro", "tour"]
	else:
		rarities = ["pro", "signature", "pro"]
	if major and act >= 3:
		rarities = ["signature", "pro", "signature"]
	elif major:
		rarities = ["pro", "pro", "signature"]
	var pool: Array = []
	for card in _available_cards():
		if rarities.has(str(card.get("rarity", ""))):
			pool.append(card)
			var brand := str(card.get("brand", ""))
			if brand == "muzina" and bag.has_bonus("muzina_3"):
				pool.append(card)
			if brand == "wesley" and bag.has_bonus("wesley_3"):
				pool.append(card)
	return pool


func _cards_of(club_type: String, rarity: String) -> Array:
	var out: Array = []
	for card in _available_cards():
		if str(card.get("rarity", "")) == rarity and (str(card.get("type", "")) == club_type or str(card.get("alt_type", "")) == club_type):
			out.append(card)
	return out


func _rarity_pool(rarity: String) -> Array:
	var out: Array = []
	for card in _available_cards():
		if str(card.get("rarity", "")) == rarity:
			out.append(card)
	return out


func _pick_two(kind: String) -> Array:
	var pool: Array = catalog.get(kind, []).duplicate()
	var out: Array = []
	while out.size() < 2 and pool.size() > 0:
		var index := rng.randi_range(0, pool.size() - 1)
		out.append(pool[index])
		pool.remove_at(index)
	return out


func _pick_consumables(count: int) -> Array:
	var pool: Array = catalog.get("consumables", []).duplicate()
	var out: Array = []
	while out.size() < count and pool.size() > 0:
		var index := rng.randi_range(0, pool.size() - 1)
		out.append(pool[index])
		pool.remove_at(index)
	return out


func sponsor_brand_for_ability(ability: String) -> String:
	match ability:
		"big_hitter":
			return "ding"
		"unconventional_stance":
			return "muzina"
		"scrambler":
			return "wesley"
		"deadeye":
			return "kalloweigh"
		"closer":
			return "totalist"
		_:
			return ""


func ability_sponsor_label() -> String:
	if not bool(data.get("sponsor_unlocked", false)):
		return "Unsponsored"
	var brand_id := str(data.get("ability_sponsor", ""))
	if brand_id == "free_agent" or brand_id == "":
		if str(data.get("golfer", {}).get("ability", "")) == "strategist":
			return "Free agent"
		return "Unsponsored"
	return HgBrands.display_name(brand_id)


func _is_free_agent() -> bool:
	return bool(data.get("sponsor_unlocked", false)) and str(data.get("golfer", {}).get("ability", "")) == "strategist"


func _is_qualifier(node: Dictionary) -> bool:
	if bool(node.get("qualifier", false)):
		return true
	return int(node.get("act", 0)) == 1 and int(node.get("step", -1)) == 0 and str(node.get("type", "")) == "tournament"


func _maybe_unlock_ability_sponsor(node: Dictionary, made: bool, place: int) -> void:
	if bool(data.get("sponsor_unlocked", false)):
		return
	if not _is_qualifier(node):
		return
	var rule := str(catalog.get("sponsor_unlock", "make_cut"))
	var unlocked := made
	if rule == "top3":
		unlocked = made and place <= 3
	if not unlocked:
		return
	data["sponsor_unlocked"] = true
	var ability := str(data.get("golfer", {}).get("ability", ""))
	if ability == "strategist":
		data["ability_sponsor"] = "free_agent"
	else:
		data["ability_sponsor"] = sponsor_brand_for_ability(ability)


func _guarantee_sponsor_card(offers: Array, pool: Array) -> void:
	if not bool(data.get("sponsor_unlocked", false)) or _is_free_agent():
		return
	var brand_id := str(data.get("ability_sponsor", ""))
	if brand_id == "" or brand_id == "free_agent" or offers.is_empty():
		return
	for offer in offers:
		if str(offer.get("brand", "")) == brand_id:
			return
	var sponsor_pool: Array = []
	for card in pool:
		if str(card.get("brand", "")) == brand_id:
			sponsor_pool.append(card)
	if sponsor_pool.is_empty():
		return
	var pick: Dictionary = sponsor_pool[rng.randi_range(0, sponsor_pool.size() - 1)]
	offers[offers.size() - 1] = pick


func _normalize_sponsor_save() -> void:
	if not data.has("ability_sponsor"):
		data["ability_sponsor"] = ""
	if not data.has("sponsor_unlocked"):
		data["sponsor_unlocked"] = false


func _apply_sponsor(made: bool, place: int, player_strokes: int, tour: Dictionary) -> void:
	var sponsor := str(data.get("sponsor", ""))
	if sponsor == "ding_power" and made and place <= 3 and bool(data.get("ding_every_hole", false)):
		var ding: Array = []
		for card in _available_cards():
			if str(card.get("brand", "")) == "ding":
				ding.append(card)
		data["offers_sponsor_clubs"] = ding.slice(0, mini(2, ding.size()))
	elif sponsor == "kalloweigh_accuracy" and made and int(data.get("penalties_event", 0)) == 0:
		data["money"] = int(data.get("money", 0)) + 250
		for _i in range(2):
			if data["balls"].size() < 6:
				data["balls"].append("kalloweigh_low_drift")
	elif sponsor == "totalist_greens" and made:
		var par := 0
		for hole in tour.get("holes", []):
			par += int(hole.get("par", 4))
		if player_strokes < par:
			data["money"] = int(data.get("money", 0)) + 300


func _ding_lineup_count() -> int:
	return bag.brand_count("ding", "lineup")


func _bag_brand() -> String:
	for brand_id in ["ding", "muzina", "wesley", "kalloweigh", "totalist"]:
		if bag.brand_count(brand_id, "bag") > 0:
			return brand_id
	return ""


func _add_consumable(item_id: String) -> void:
	if item_id == "" or data.get("consumables", []).size() >= 3:
		return
	data["consumables"].append(item_id)


func _lose_ball(ball_id: String) -> void:
	var kept: Array = []
	var removed := false
	for item in data.get("balls", []):
		if not removed and str(item) == ball_id:
			removed = true
			continue
		kept.append(item)
	data["balls"] = kept


func _add_reputation(amount: int) -> void:
	data["reputation_run"] = int(data.get("reputation_run", 0)) + amount
	meta["reputation"] = int(meta.get("reputation", 0)) + amount


func _act(act: int) -> Dictionary:
	for item in catalog.get("acts", []):
		if int(item.get("act", 0)) == act:
			return item
	return {}


func _tour_level(level: int) -> Dictionary:
	for item in catalog.get("tour_levels", []):
		if int(item.get("level", 0)) == level:
			return item
	return {}


func _golfer_dict(golfer: HgGolfer) -> Dictionary:
	return {
		"id": golfer.id,
		"name": golfer.golfer_name,
		"tier": golfer.tier,
		"level": golfer.level,
		"ability": golfer.ability,
		"ability_name": golfer.ability_name,
		"ability_text": golfer.ability_text,
		"clubs": golfer.clubs,
		"custom": golfer.custom,
		"stars": HgCampaignCatalog.printed_stars(golfer),
	}


func _node(nodes: Array, node_id: String) -> Dictionary:
	for node in nodes:
		if str(node.get("id", "")) == node_id:
			return node
	return {}
