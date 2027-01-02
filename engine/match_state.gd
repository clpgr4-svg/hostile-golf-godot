class_name HgMatchState
extends RefCounted

## Solo and hot-seat match flow. The UI talks only to this object.
## Up to 8 seats, no stroke limit, shared ties.

var config: HgRulesConfig
var grid: HgGridMap
var rng: HgRng
var engine: HgShotEngine

var players: Array = []
var current_index: int = 0
var phase: String = "setup"
var weather: String = "calm"
var weather_deck: Array = []
var weather_profile: Dictionary = {}
var hole_number: int = 1
var log_lines: Array = []
var pending_shot: Dictionary = {}
var awaiting_fringe: bool = false
var awaiting_deadeye: bool = false
var campaign = null
var force_player_carts: bool = false
var allow_purple_at_even: bool = false
var mulligan_snapshot: Dictionary = {}
var last_shot_request: Dictionary = {}
var last_shot_lost_ball: bool = false


func _init(p_config: HgRulesConfig = null, p_seed: int = 1) -> void:
	config = p_config if p_config != null else HgRulesConfig.new()
	rng = HgRng.new(p_seed)
	_refill_weather_deck()


func start_solo(golfer: HgGolfer, hole: HgGridMap, tee_color: String = "pink") -> Dictionary:
	return start_match([golfer], hole, [tee_color])


func start_match(golfers: Array, hole: HgGridMap, tee_colors: Array = []) -> Dictionary:
	if golfers.is_empty() or golfers.size() > int(config.get_value("max_players", 8)):
		return {"ok": false, "error": "Choose between 1 and 8 golfers."}
	grid = hole
	engine = HgShotEngine.new(config, grid, rng)
	if campaign != null:
		engine.campaign = campaign
	players.clear()
	if hole != null and hole.raw.has("weather_profile"):
		weather_profile = HgMapBuilder.normalize_weather_profile(hole.raw.get("weather_profile"))
	weather = _draw_weather()
	if campaign != null:
		weather = campaign.effective_weather(weather)
	for i in range(golfers.size()):
		var golfer: HgGolfer = golfers[i]
		var color := "pink"
		if i < tee_colors.size():
			color = str(tee_colors[i])
		var tee_check := _tee_for(golfer, color, 0)
		if not tee_check["ok"]:
			return tee_check
		players.append({
			"golfer": golfer,
			"ball": tee_check["cell"],
			"tee_color": color,
			"strokes": 0,
			"penalties": 0,
			"putt_distance": 0,
			"putting": false,
			"holed": false,
			"score_to_par": int(config.get_value("starting_score_to_par", 0)),
			"hole_scores": [],
		})
	current_index = 0
	phase = "field"
	pending_shot = {}
	awaiting_fringe = false
	awaiting_deadeye = false
	log_lines = ["%s. Weather: %s." % [grid.hole_name, weather_label()]]
	_place_hole_npcs()
	_park_player_carts()
	_skip_finished_field_players()
	return {"ok": true}


func current() -> Dictionary:
	if players.is_empty():
		return {}
	return players[current_index]


func weather_label() -> String:
	match weather:
		"north":
			return "Northerly wind, ignore N"
		"south":
			return "Southerly wind, ignore S"
		"west":
			return "Westerly wind, ignore W"
		"east":
			return "Easterly wind, ignore E"
		_:
			return "Calm, no wind"


func preview_shot(request: Dictionary) -> Dictionary:
	var player := current()
	if phase != "field" or player.get("putting", false) or player.get("holed", false):
		return {"ok": false, "error": "No field shot is available."}
	_park_player_carts()
	return engine.preview(player["golfer"], player["ball"], request, _shot_weather())


func commit_shot(request: Dictionary) -> Dictionary:
	var player := current()
	var plan := preview_shot(request)
	if not plan.get("ok", false):
		return plan
	_park_player_carts()
	_store_mulligan_snapshot(player)
	last_shot_request = request.duplicate(true)
	last_shot_lost_ball = false
	player["strokes"] = int(player["strokes"]) + 1
	var committed := request.duplicate(true)
	committed["commit"] = true
	var result := engine.resolve(player["golfer"], player["ball"], committed, _shot_weather())
	result["strokes"] = player["strokes"]
	_log_shot(player, result)
	if result.get("needs_deadeye", false):
		pending_shot = result
		awaiting_deadeye = true
		return result
	return _apply_shot_result(player, result)


func resolve_deadeye(reroll_mask: Array) -> Dictionary:
	if not awaiting_deadeye:
		return {"ok": false, "error": "No Deadeye reroll is pending."}
	var player := current()
	var result := engine.apply_deadeye(pending_shot, reroll_mask)
	awaiting_deadeye = false
	pending_shot = {}
	_log_line("%s Deadeye approach: %s." % [player["golfer"].golfer_name, str(result.get("approach_faces", []))])
	return _apply_shot_result(player, result)


func decline_deadeye() -> Dictionary:
	if not awaiting_deadeye:
		return {"ok": false, "error": "No Deadeye reroll is pending."}
	var player := current()
	var result := engine.decline_deadeye(pending_shot)
	awaiting_deadeye = false
	pending_shot = {}
	return _apply_shot_result(player, result)


func declare_fringe_putt(accept: bool) -> Dictionary:
	if not awaiting_fringe:
		return {"ok": false, "error": "No fringe putt decision is pending."}
	var player := current()
	awaiting_fringe = false
	if accept:
		player["putting"] = true
		var fringe_distance := 3
		if campaign != null:
			fringe_distance = campaign.fringe_distance("wedge")
		player["putt_distance"] = fringe_distance
		_log_line("%s declares a fringe putt from %d-putt distance." % [player["golfer"].golfer_name, fringe_distance])
		_advance_after_field_action()
	else:
		_log_line("%s plays on from the fringe." % player["golfer"].golfer_name)
		_advance_after_field_action()
	return {"ok": true, "accepted": accept}


func putt(skip_two: bool = false) -> Dictionary:
	var player := current()
	if phase != "putting" or not player.get("putting", false) or player.get("holed", false):
		return {"ok": false, "error": "No putt is available."}
	var distance := int(player["putt_distance"])
	var outcome: Dictionary
	if skip_two:
		if distance != 2:
			return {"ok": false, "error": "Only a 2-putt may skip the roll."}
		outcome = HgPutting.skip_two_putt()
	else:
		var roll := HgDice.roll_d20(rng)
		outcome = HgPutting.resolve(distance, roll, player["golfer"].ability == "closer", config)
		if campaign != null:
			var bonus: int = campaign.putting_bonus(distance)
			if bonus != 0:
				outcome = HgPutting.resolve(distance, mini(20, roll + bonus), player["golfer"].ability == "closer", config)
				outcome["roll"] = roll
				outcome["campaign_bonus"] = bonus
			campaign.mark_putt()
			if not outcome.get("holed", false) and campaign.bag != null and campaign.bag.has_bonus("totalist_4") and campaign.can_use_once("totalist_putt") and bool(campaign.shot_flags.get("putt_reroll", false)):
				var reroll := HgDice.roll_d20(rng)
				var second := HgPutting.resolve(distance, mini(20, reroll + campaign.putting_bonus(distance)), player["golfer"].ability == "closer", config)
				if bool(second.get("holed", false)) or int(second.get("to", 3)) < int(outcome.get("to", 3)):
					outcome = second
					outcome["roll"] = reroll
				campaign.hole_flags["totalist_putt"] = true
				campaign.shot_flags["putt_reroll"] = false
	player["strokes"] = int(player["strokes"]) + 1
	player["putt_distance"] = int(outcome["to"])
	if outcome["holed"]:
		player["holed"] = true
		player["putting"] = false
		_log_line("%s putts from %d and holes out. Roll %s." % [player["golfer"].golfer_name, distance, str(outcome.get("roll", "skip"))])
	else:
		_log_line("%s putts from %d to %d. Roll %s." % [player["golfer"].golfer_name, distance, int(outcome["to"]), str(outcome.get("roll", "skip"))])
	outcome["strokes"] = player["strokes"]
	outcome["ok"] = true
	_advance_putting()
	return outcome


func scorecard() -> Array:
	var rows: Array = []
	for player in players:
		var strokes := int(player["strokes"])
		rows.append({
			"name": player["golfer"].golfer_name,
			"strokes": strokes,
			"to_par": strokes - grid.par,
			"holed": player["holed"],
			"penalties": player["penalties"],
		})
	return rows


func leaders() -> Array:
	var finished: Array = []
	for player in players:
		if player["holed"]:
			finished.append(player)
	if finished.is_empty():
		return []
	var best := 999
	for player in finished:
		best = min(best, int(player["strokes"]))
	var names: Array = []
	for player in finished:
		if int(player["strokes"]) == best:
			names.append(player["golfer"].golfer_name)
	return names


func _apply_shot_result(player: Dictionary, result: Dictionary) -> Dictionary:
	if result.get("outcome", "") == "ob":
		last_shot_lost_ball = true
		if campaign != null and str(campaign.pending_consumable) == "provisional_ball":
			player["ball"] = result["ball"]
			result["penalty"] = 0
			result["summary"] = "Provisional ball: no penalty stroke. Reshoot from the original space."
			result["strokes"] = player["strokes"]
			last_shot_lost_ball = false
			campaign.pending_consumable = ""
			return result
		player["penalties"] = int(player["penalties"]) + 1
		player["strokes"] = int(player["strokes"]) + 1
		player["ball"] = result["ball"]
		result["strokes"] = player["strokes"]
		# Immediate reshoot: same player stays current.
		_park_player_carts()
		return result
	player["ball"] = result["ball"]
	_park_player_carts()
	if result.get("holed", false):
		player["holed"] = true
		player["putting"] = false
		_advance_after_field_action()
		return result
	if result.get("outcome", "") == "green":
		player["putting"] = true
		player["putt_distance"] = int(result["putt_distance"])
		_advance_after_field_action()
		return result
	if result.get("fringe_available", false):
		awaiting_fringe = true
		pending_shot = result
		return result
	_advance_after_field_action()
	return result


func _advance_after_field_action() -> void:
	if _all_done_with_field():
		_begin_putting_or_finish()
		return
	_advance_seat()
	_skip_finished_field_players()


func _begin_putting_or_finish() -> void:
	if _all_holed():
		phase = "complete"
		_finish_hole_hazards()
		_log_line("Hole complete.")
		return
	phase = "putting"
	current_index = 0
	_skip_finished_putters()
	_log_line("Putting phase.")


func _advance_putting() -> void:
	if _all_holed():
		phase = "complete"
		_finish_hole_hazards()
		_log_line("Hole complete.")
		return
	_advance_seat()
	_skip_finished_putters()


func _skip_finished_field_players() -> void:
	var guard := 0
	while guard < players.size() and (current().get("putting", false) or current().get("holed", false)):
		_advance_seat()
		guard += 1
	if _all_done_with_field():
		_begin_putting_or_finish()


func _skip_finished_putters() -> void:
	var guard := 0
	while guard < players.size() and current().get("holed", false):
		_advance_seat()
		guard += 1


func _advance_seat() -> void:
	current_index = (current_index + 1) % players.size()


func _all_done_with_field() -> bool:
	for player in players:
		if not player["putting"] and not player["holed"]:
			return false
	return true


func _all_holed() -> bool:
	for player in players:
		if not player["holed"]:
			return false
	return true


func _tee_for(_golfer: HgGolfer, color: String, score_to_par: int) -> Dictionary:
	var limit := int(config.get_value("pink_tee_required_when_score_to_par_at_most", 0))
	if score_to_par <= limit and color != "pink" and not allow_purple_at_even:
		return {"ok": false, "error": "A score of par or better must tee off from the pink tee."}
	var cells: Array = grid.pink_tees if color == "pink" else grid.purple_tees
	if cells.is_empty():
		return {"ok": false, "error": "This hole has no %s tee." % color}
	return {"ok": true, "cell": cells[0]}


func _refill_weather_deck() -> void:
	if not weather_profile.is_empty():
		weather_deck = HgMapBuilder.normalize_weather_profile(weather_profile).get("deck", ["calm"]).duplicate()
	else:
		weather_deck = config.get_value("weather_deck", ["calm"]).duplicate()
	rng.shuffle(weather_deck)


func _draw_weather() -> String:
	var mode := str(config.get_value("weather_mode", "deck"))
	var table: Dictionary = config.get_value("weather_independent", {})
	if not weather_profile.is_empty():
		var profile := HgMapBuilder.normalize_weather_profile(weather_profile)
		mode = str(profile.get("mode", "deck"))
		table = profile.get("independent", table)
	if mode == "independent":
		var pick := rng.randf()
		var cursor := 0.0
		var total := 0.0
		for key in ["calm", "north", "south", "west", "east"]:
			total += float(table.get(key, 0.0))
		if total > 0.0 and not weather_profile.is_empty():
			pick *= total
		for key in ["calm", "north", "south", "west", "east"]:
			var weight := float(table.get(key, 0.0))
			if weight <= 0.0:
				continue
			cursor += weight
			if pick <= cursor:
				return key
		return "calm"
	if weather_deck.is_empty():
		_refill_weather_deck()
	return str(weather_deck.pop_back())


func _log_shot(player: Dictionary, result: Dictionary) -> void:
	var name: String = player["golfer"].golfer_name
	_log_line("%s hits %s toward %s." % [name, result.get("club", "?"), str(result.get("aim_point", ""))])
	if result.get("tree_triggered", false):
		_log_line("TREE %s -> %s" % [str(result.get("tree_faces", [])), "hit" if result.get("tree_hit", false) else "clear"])
	_log_line("SCATTER %s offset (%s, %s)" % [str(result.get("scatter_faces", [])), str(result.get("scatter", {}).get("dx", 0)), str(result.get("scatter", {}).get("dy", 0))])
	if result.get("rock_bounces", []).size() > 0:
		if result.get("cart_bounce", false):
			_log_line("CART bounces: %d" % result["rock_bounces"].size())
		elif result.get("npc_bounce", false):
			_log_line("NPC bounces: %d" % result["rock_bounces"].size())
		else:
			_log_line("ROCK bounces: %d" % result["rock_bounces"].size())
	if result.get("approach_faces", []).size() > 0:
		_log_line("APPROACH %s" % str(result.get("approach_faces", [])))
	_log_line(str(result.get("summary", "")))


func _log_line(text: String) -> void:
	log_lines.append(text)


func _place_hole_npcs() -> void:
	grid.clear_npcs()
	if HgMapBuilder.pending_npcs.size() > 0:
		for item in HgMapBuilder.pending_npcs:
			var cell := Vector2i(int(item.get("x", -1)), int(item.get("y", -1)))
			if cell.x < 0 and item.get("cell", null) is Vector2i:
				cell = item["cell"]
			grid.place_npc(str(item.get("kind", "cart_girl")), cell)
		HgMapBuilder.pending_npcs = []
		_log_line("Playtest NPCs placed.")
		return
	var drawn := HgNpcHazards.draw_event(grid, rng, config, HgNpcHazards.occupied_cells(players))
	if drawn.get("spawned", false):
		_log_line("%s is on the hole at %s." % [HgNpcHazards.label(str(drawn.get("kind", ""))), str(drawn.get("cell", ""))])


func _finish_hole_npcs() -> void:
	_finish_hole_hazards()


func _finish_hole_hazards() -> void:
	if grid != null:
		grid.clear_npcs()
		grid.clear_carts()


func _park_player_carts() -> void:
	if grid == null:
		return
	if not force_player_carts and not HgPlayerCarts.enabled(config, players.size()):
		grid.clear_carts()
		return
	HgPlayerCarts.park_all(grid, players)


func _shot_weather() -> String:
	if campaign != null:
		return campaign.effective_weather(weather)
	return weather


func _store_mulligan_snapshot(player: Dictionary) -> void:
	mulligan_snapshot = {
		"ball": player["ball"],
		"strokes": player["strokes"],
		"penalties": player["penalties"],
		"putting": player["putting"],
		"putt_distance": player["putt_distance"],
		"holed": player["holed"],
		"phase": phase,
		"lost_ball": last_shot_lost_ball,
	}


func use_mulligan() -> Dictionary:
	if mulligan_snapshot.is_empty():
		return {"ok": false, "error": "No shot to replay."}
	var player := current()
	player["ball"] = mulligan_snapshot["ball"]
	player["strokes"] = mulligan_snapshot["strokes"]
	player["penalties"] = mulligan_snapshot["penalties"]
	player["putting"] = mulligan_snapshot["putting"]
	player["putt_distance"] = mulligan_snapshot["putt_distance"]
	player["holed"] = mulligan_snapshot["holed"]
	phase = "field"
	awaiting_fringe = false
	awaiting_deadeye = false
	pending_shot = {}
	last_shot_lost_ball = false
	mulligan_snapshot = {}
	_park_player_carts()
	_log_line("%s takes a Mulligan and replays the shot." % player["golfer"].golfer_name)
	return {"ok": true}
