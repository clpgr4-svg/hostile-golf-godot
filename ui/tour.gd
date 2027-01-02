extends Control

## Tour campaign screens. Rules live in HgCampaignRun.

var run: HgCampaignRun
var screen: String = "home"
var selected_golfer: int = 0
var golfers: Array = []
var selected_uid: String = ""
var selected_slot: String = "driver"
var selected_skill: String = "power"
var replace_uid: String = ""
var status: String = "Start a Tour season."

var root: VBoxContainer
var body: HBoxContainer
var left: VBoxContainer
var right: VBoxContainer
var info: RichTextLabel
var sponsor_row: HBoxContainer
var map_view: Control


func _ready() -> void:
	golfers = HgCampaignCatalog.starting_golfers()
	_build_shell()
	var demo := OS.get_environment("HG_TOUR_DEMO")
	if demo != "":
		_start_demo(demo)
	elif HgCampaignRun.active != null:
		run = HgCampaignRun.active
		screen = str(run.data.get("screen", "map"))
	else:
		screen = "home"
	_refresh()
	if OS.get_environment("HG_CAPTURE") != "":
		_capture_and_quit()


func _capture_and_quit() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	var image := get_viewport().get_texture().get_image()
	image.save_png(OS.get_environment("HG_CAPTURE"))
	get_tree().quit()


func _start_demo(demo: String) -> void:
	run = HgCampaignRun.new()
	var golfer: HgGolfer = golfers[0] if golfers.size() > 0 else null
	if golfer == null:
		return
	run.start_new(golfer, 2027, 1)
	# Seed a few clubs so the bag screen shows replacements beside printed stars.
	run.bag.add_catalog_club("ding_boom_driver")
	run.bag.add_catalog_club("ding_5_wood")
	run.bag.add_catalog_club("kalloweigh_7_wood")
	run.bag.add_catalog_club("muzina_6_iron")
	var ding_driver := ""
	var ding_wood := ""
	var muzina_iron := ""
	for card in run.bag.clubs:
		if str(card.get("catalog_id", "")) == "ding_boom_driver":
			ding_driver = str(card.get("uid", ""))
		elif str(card.get("catalog_id", "")) == "ding_5_wood":
			ding_wood = str(card.get("uid", ""))
		elif str(card.get("catalog_id", "")) == "muzina_6_iron":
			muzina_iron = str(card.get("uid", ""))
	run.bag.set_lineup_slot("driver", ding_driver)
	run.bag.set_lineup_slot("wood", ding_wood)
	run.bag.set_lineup_slot("long_iron", muzina_iron)
	status = "Season ready."
	if demo == "bag":
		screen = "bag"
		run.data["screen"] = "bag"
	elif demo == "leaderboard":
		var node := {}
		for item in run.available_nodes():
			if str(item.get("type", "")) in ["tournament", "major"]:
				node = item
				break
		if node.is_empty():
			node = run.available_nodes()[0]
			run.enter_node(str(node.get("id", "")))
			# Force a tournament if the opening node was not one.
		if str(run.data.get("screen", "")) != "prehole":
			for item in run.data.get("map", {}).get("nodes", []):
				if str(item.get("type", "")) == "tournament":
					run.data["available"] = [item["id"]]
					run.enter_node(str(item["id"]))
					break
		else:
			run.enter_node(str(node.get("id", "")))
		run.confirm_prehole()
		var hole := HgGridMap.load_json(str(run.data.get("hole_path", HgMapBuilder.OFFICIAL_HOLE_PATH)))
		var sim := HgCampaignAi.simulate_hole(run.play_golfer(), hole, 99, str(run.data.get("tournament", {}).get("weather", "calm")))
		run.finish_player_hole(int(sim.get("strokes", 6)), 0, false)
		screen = "leaderboard"
		run.data["screen"] = "leaderboard"
	else:
		screen = "map"
		run.data["screen"] = "map"
	HgCampaignRun.active = run


func _build_shell() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.07, 0.1, 0.08)
	bg.set_anchors_preset(PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	root = VBoxContainer.new()
	root.set_anchors_preset(PRESET_FULL_RECT)
	root.offset_left = 16
	root.offset_top = 12
	root.offset_right = -16
	root.offset_bottom = -12
	add_child(root)

	var title := Label.new()
	title.text = "Hostile Golf  ·  Tour Campaign"
	title.add_theme_font_size_override("font_size", 28)
	root.add_child(title)

	info = RichTextLabel.new()
	info.custom_minimum_size = Vector2(0, 72)
	info.fit_content = false
	info.scroll_active = true
	root.add_child(info)

	sponsor_row = HBoxContainer.new()
	sponsor_row.add_theme_constant_override("separation", 8)
	root.add_child(sponsor_row)

	body = HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(body)

	var left_scroll := ScrollContainer.new()
	left_scroll.custom_minimum_size = Vector2(860, 0)
	left_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(left_scroll)
	left = VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_scroll.add_child(left)

	var right_scroll := ScrollContainer.new()
	right_scroll.custom_minimum_size = Vector2(460, 0)
	right_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(right_scroll)
	right = VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_scroll.add_child(right)


func _refresh() -> void:
	_clear(left)
	_clear(right)
	if run != null:
		screen = str(run.data.get("screen", screen)) if screen != "bag" and screen != "meta" else screen
		if OS.get_environment("HG_TOUR_DEMO") == "bag":
			screen = "bag"
		if OS.get_environment("HG_TOUR_DEMO") == "leaderboard":
			screen = "leaderboard"
		if OS.get_environment("HG_TOUR_DEMO") == "map":
			screen = "map"
	_write_info()
	match screen:
		"home":
			_screen_home()
		"golfer":
			_screen_golfer()
		"map":
			_screen_map()
		"bag", "lineup":
			_screen_bag()
		"shop":
			_screen_shop()
		"practice":
			_screen_practice()
		"event":
			_screen_event()
		"clubhouse":
			_screen_clubhouse()
		"sponsor":
			_screen_sponsor()
		"caddie":
			_screen_caddie()
		"prehole":
			_screen_prehole()
		"leaderboard":
			_screen_leaderboard()
		"results":
			_screen_results()
		"season":
			_screen_season()
		"meta":
			_screen_meta()
		"play":
			_screen_play_wait()
		_:
			_screen_home()
	queue_redraw()


func _write_info() -> void:
	var lines: Array = [status]
	if run != null:
		var golfer: Dictionary = run.data.get("golfer", {})
		lines.append("%s   $%d   strikes %d   Act %d   Level %d  %s" % [
			golfer.get("name", ""),
			int(run.data.get("money", 0)),
			int(run.data.get("strikes", 0)),
			int(run.data.get("act", 1)),
			run.bag.effective_level(),
			str(run.bag.effective_tier().get("label", "P")),
		])
		lines.append(str(run.data.get("status", "")))
		var note := str(run.data.get("hole_note", ""))
		if note != "":
			lines.append(note)
	info.text = "\n".join(lines)
	_refresh_sponsor_badge()


func _screen_home() -> void:
	_label(left, "A season starts as a Pawn. Clubs are the only way the golfer improves.")
	_button(left, "New season", func() -> void:
		screen = "golfer"
		_refresh()
	)
	if HgCampaignRun.has_save():
		_button(left, "Resume saved season", func() -> void:
			run = HgCampaignRun.new()
			var loaded := run.load_save()
			if loaded.get("ok", false):
				screen = str(run.data.get("screen", "map"))
				status = "Season resumed."
			else:
				status = str(loaded.get("error", "Could not resume."))
			_refresh()
		)
	_button(left, "Tour Reputation and unlocks", func() -> void:
		screen = "meta"
		_refresh()
	)
	_button(left, "Back to solo play", func() -> void:
		get_tree().change_scene_to_file("res://scenes/main.tscn")
	)
	_label(right, HgCampaignCatalog.official_hole_note())


func _screen_golfer() -> void:
	_label(left, "Choose a Pawn. Custom Pawns from the player creator are included.")
	var box := OptionButton.new()
	for i in range(golfers.size()):
		var golfer: HgGolfer = golfers[i]
		var mark := "  [custom]" if golfer.custom else ""
		box.add_item("%s%s  L%d  %s" % [golfer.golfer_name, mark, golfer.level, golfer.ability_name], i)
	box.item_selected.connect(func(index: int) -> void:
		selected_golfer = index
	)
	left.add_child(box)
	_button(left, "Start season", func() -> void:
		if golfers.is_empty():
			status = "No Pawn golfers are available."
			_refresh()
			return
		run = HgCampaignRun.new()
		var started := run.start_new(golfers[selected_golfer], int(Time.get_unix_time_from_system()), int(run.meta.get("tour_level", 1)))
		if not started.get("ok", false):
			status = str(started.get("error", ""))
		else:
			HgCampaignRun.active = run
			screen = "map"
			status = "Season started."
		_refresh()
	)
	_button(left, "Back", func() -> void:
		screen = "home"
		_refresh()
	)


func _screen_map() -> void:
	_label(left, "Tour map  ·  pick one stop. Lines show the routes ahead.")
	var hole_note := str(run.data.get("hole_note", ""))
	if hole_note != "":
		_label(left, hole_note)
	map_view = Control.new()
	map_view.custom_minimum_size = Vector2(820, 520)
	map_view.draw.connect(_draw_map)
	left.add_child(map_view)
	map_view.queue_redraw()
	_label(right, "Available stops")
	for node in run.available_nodes():
		var bits := "%s  ·  %s" % [node.get("name", ""), node.get("type", "")]
		if int(node.get("holes", 0)) > 0:
			bits += "  ·  %d holes  ·  cut %d" % [int(node.get("holes", 0)), int(node.get("cut", 0))]
		if str(node.get("tier_min", "")) != "":
			bits += "  ·  min %s" % node.get("tier_min", "")
		if str(node.get("tier_max", "")) != "":
			bits += "  ·  max %s" % node.get("tier_max", "")
		if bool(node.get("limited_bag", false)):
			bits += "  ·  Limited Bag"
		if str(node.get("condition", "")) != "":
			bits += "  ·  %s" % node.get("condition", "")
		var node_id := str(node.get("id", ""))
		_button(right, bits, func() -> void:
			var result := run.enter_node(node_id)
			status = str(result.get("error", run.data.get("status", "")))
			screen = str(run.data.get("screen", "map"))
			_refresh()
		)
	_button(right, "Bag and lineup", func() -> void:
		screen = "bag"
		_refresh()
	)
	_button(right, "Save season", func() -> void:
		run.save()
		status = "Season saved."
		_refresh()
	)
	_nav_buttons()


func _draw_map() -> void:
	if run == null or map_view == null:
		return
	var nodes: Array = run.data.get("map", {}).get("nodes", [])
	var positions := {}
	for node in nodes:
		var step := int(node.get("step", 0))
		var column: Array = []
		for other in nodes:
			if int(other.get("step", 0)) == step:
				column.append(other)
		var index := 0
		for i in range(column.size()):
			if str(column[i].get("id", "")) == str(node.get("id", "")):
				index = i
		var x := 40 + step * 140
		var y := 50 + index * 140
		positions[str(node.get("id", ""))] = Vector2(x, y)
	for node in nodes:
		var from: Vector2 = positions.get(str(node.get("id", "")), Vector2.ZERO)
		for next_id in node.get("next", []):
			var to: Vector2 = positions.get(str(next_id), from)
			map_view.draw_line(from + Vector2(54, 22), to + Vector2(0, 22), Color(0.55, 0.7, 0.5), 2.0)
	var available: Array = run.data.get("available", [])
	for node in nodes:
		var pos: Vector2 = positions.get(str(node.get("id", "")), Vector2.ZERO)
		var rect := Rect2(pos, Vector2(118, 52))
		var color := Color(0.18, 0.28, 0.2)
		if available.has(str(node.get("id", ""))):
			color = Color(0.28, 0.5, 0.3)
		if str(node.get("type", "")) == "major" or str(node.get("type", "")) == "championship":
			color = color.lightened(0.12)
		map_view.draw_rect(rect, color)
		map_view.draw_rect(rect, Color(0.8, 0.85, 0.7), false, 1.5)
		map_view.draw_string(ThemeDB.fallback_font, pos + Vector2(6, 20), str(node.get("name", "")), HORIZONTAL_ALIGNMENT_LEFT, 108, 12, Color(0.95, 0.95, 0.9))
		map_view.draw_string(ThemeDB.fallback_font, pos + Vector2(6, 38), str(node.get("type", "")), HORIZONTAL_ALIGNMENT_LEFT, 108, 11, Color(0.8, 0.85, 0.75))


func _screen_bag() -> void:
	_label(left, "Bag and lineup. Stock clubs use the printed row. Other clubs set that row.")
	var printed: Dictionary = run.bag.printed
	var stars: Dictionary = run.bag.lineup_stars()
	for slot in HgCampaignBag.CLUBS:
		var card := run.bag.lineup_card(slot)
		var printed_row: Dictionary = printed.get(slot, {})
		var live: Dictionary = stars.get(slot, {})
		_brand_label(left, str(card.get("brand", "")), "%s: %s   printed %s   lineup %s" % [
			slot,
			card.get("name", ""),
			_star_text(printed_row),
			_star_text(live),
		])
	_label(left, "Effective Level %d, tier %s. Bag clubs do not add stars." % [run.bag.effective_level(), run.bag.effective_tier().get("name", "")])
	_label(left, "Active set bonuses")
	for bonus in run.bag.active_bonuses():
		_brand_label(left, str(bonus.get("brand", "")), "[%s] %s" % [str(bonus.get("scope", "")).to_upper(), bonus.get("text", "")])
	_label(right, "Clubs in the bag")
	for card in run.bag.clubs:
		var uid := str(card.get("uid", ""))
		_brand_button(right, str(card.get("brand", "")), "%s  %s  %s" % [card.get("name", ""), card.get("type", ""), _star_text(HgCampaignCatalog.star_array_to_dict(card.get("stars", [1, 1, 1, 1])))], func() -> void:
			selected_uid = uid
			status = "Selected %s." % card.get("name", "")
			_refresh()
		)
	var slot_box := OptionButton.new()
	for slot in HgCampaignBag.CLUBS:
		slot_box.add_item(slot)
	slot_box.item_selected.connect(func(index: int) -> void:
		selected_slot = HgCampaignBag.CLUBS[index]
	)
	right.add_child(slot_box)
	_button(right, "Put selected club in slot", func() -> void:
		var result: Dictionary
		if str(run.data.get("screen", "")) == "prehole" or screen == "lineup":
			result = run.change_lineup(selected_slot, selected_uid)
		else:
			result = run.bag.set_lineup_slot(selected_slot, selected_uid)
			run.save()
		status = "Lineup updated." if result.get("ok", false) else str(result.get("error", ""))
		_refresh()
	)
	if str(run.data.get("screen", "")) == "prehole" or str(run.data.get("pending_enter", "")) != "":
		_button(right, "Confirm lineup", func() -> void:
			if str(run.data.get("pending_enter", "")) != "":
				var node_id := str(run.data.get("pending_enter", ""))
				run.data["pending_enter"] = ""
				run.data["available"] = [node_id]
				run.enter_node(node_id)
			screen = str(run.data.get("screen", "map"))
			_refresh()
		)
	_button(right, "Back", func() -> void:
		screen = str(run.data.get("screen", "map"))
		if screen == "bag":
			screen = "map"
		_refresh()
	)


func _screen_shop() -> void:
	_label(left, "Pro Shop")
	var offers: Dictionary = run.data.get("offers", {})
	for card in offers.get("clubs", []):
		var club_id := str(card.get("id", ""))
		_brand_button(left, str(card.get("brand", "")), "Buy %s  $%d  %s" % [card.get("name", ""), run.shop_price("clubs", club_id), card.get("text", "")], func() -> void:
			var result := run.buy_item("clubs", club_id)
			status = "Bought %s." % card.get("name", "") if result.get("ok", false) else str(result.get("error", ""))
			_refresh()
		)
	for kind in ["balls", "accessories", "consumables"]:
		for card in offers.get(kind, []):
			var item_id := str(card.get("id", ""))
			_brand_button(left, str(card.get("brand", "")), "Buy %s  $%d" % [card.get("name", ""), run.shop_price(kind, item_id)], func() -> void:
				var result := run.buy_item(kind, item_id)
				status = "Bought %s." % card.get("name", "") if result.get("ok", false) else str(result.get("error", ""))
				_refresh()
			)
	_label(right, "Sell or trade a club. Keep one of each type.")
	for card in run.bag.clubs:
		var uid := str(card.get("uid", ""))
		_brand_button(right, str(card.get("brand", "")), "Sell %s  $%d" % [card.get("name", ""), run.bag.sell_value(card)], func() -> void:
			var result := run.sell_club(uid)
			status = "Sold for $%d." % int(result.get("value", 0)) if result.get("ok", false) else str(result.get("error", ""))
			_refresh()
		)
		_brand_button(right, str(card.get("brand", "")), "Trade %s" % card.get("name", ""), func() -> void:
			var result := run.trade_club(uid)
			status = "Traded." if result.get("ok", false) else str(result.get("error", ""))
			run.save()
			_refresh()
		)
	_button(right, "Leave shop", func() -> void:
		run.leave_node()
		screen = "map"
		_refresh()
	)


func _screen_practice() -> void:
	_label(left, "Practice Range. Services left: %d" % int(run.data.get("practice_left", 0)))
	for card in run.bag.clubs:
		var uid := str(card.get("uid", ""))
		_brand_button(left, str(card.get("brand", "")), str(card.get("name", "")), func() -> void:
			selected_uid = uid
			_refresh()
		)
	var skill_box := OptionButton.new()
	for skill in HgCampaignBag.SKILLS:
		skill_box.add_item(skill)
	skill_box.item_selected.connect(func(index: int) -> void:
		selected_skill = HgCampaignBag.SKILLS[index]
	)
	left.add_child(skill_box)
	_button(left, "Tune selected skill", func() -> void:
		var result := run.use_practice("tune", selected_uid, selected_skill)
		status = "Tuned." if result.get("ok", false) else str(result.get("error", ""))
		_refresh()
	)
	_button(left, "Reroll selected club", func() -> void:
		var result := run.use_practice("reroll", selected_uid)
		status = "Choose a reroll, or keep the club." if result.get("ok", false) else str(result.get("error", ""))
		_refresh()
	)
	_button(left, "Remove drawback", func() -> void:
		var result := run.use_practice("drawback", selected_uid)
		status = "Drawback removed." if result.get("ok", false) else str(result.get("error", ""))
		_refresh()
	)
	for card in run.data.get("offers", {}).get("reroll", []):
		var club_id := str(card.get("id", ""))
		_brand_button(right, str(card.get("brand", "")), "Take %s" % card.get("name", ""), func() -> void:
			run.accept_reroll(club_id)
			run.save()
			status = "Club replaced."
			_refresh()
		)
	_button(right, "Keep original / leave", func() -> void:
		run.leave_node()
		screen = "map"
		_refresh()
	)


func _screen_event() -> void:
	var event: Dictionary = run.data.get("offers", {}).get("event", {})
	_label(left, str(event.get("name", "Event")))
	_label(left, str(event.get("text", "")))
	for choice in event.get("choices", []):
		var choice_id := str(choice.get("id", ""))
		_button(left, str(choice.get("label", choice_id)), func() -> void:
			var result := run.resolve_event(choice_id)
			status = str(result.get("error", run.data.get("status", "")))
			screen = str(run.data.get("screen", "map"))
			_refresh()
		)


func _screen_clubhouse() -> void:
	_label(left, "Clubhouse")
	_button(left, "Take $150", func() -> void:
		run.clubhouse_choice("money")
		screen = "map"
		_refresh()
	)
	for card in run.data.get("offers", {}).get("consumables", []):
		var item_id := str(card.get("id", ""))
		_button(left, "Take %s" % card.get("name", ""), func() -> void:
			run.clubhouse_choice(item_id)
			screen = "map"
			_refresh()
		)


func _screen_sponsor() -> void:
	_label(left, "Choose one sponsor. A new deal ends the current one.")
	for card in run.data.get("offers", {}).get("sponsors", []):
		var sponsor_id := str(card.get("id", ""))
		_button(left, "%s  ·  %s" % [card.get("name", ""), card.get("text", "")], func() -> void:
			run.sign_sponsor(sponsor_id)
			screen = "map"
			_refresh()
		)
	_button(left, "Decline", func() -> void:
		run.leave_node()
		screen = "map"
		_refresh()
	)


func _screen_caddie() -> void:
	_label(left, "Hire one caddie for the rest of the season.")
	for card in run.data.get("offers", {}).get("caddies", []):
		var caddie_id := str(card.get("id", ""))
		_button(left, "%s  $%d  ·  %s" % [card.get("name", ""), int(card.get("fee", 0)), card.get("text", "")], func() -> void:
			var result := run.hire_caddie(caddie_id)
			status = str(result.get("error", "Caddie hired."))
			screen = str(run.data.get("screen", "map"))
			_refresh()
		)
	_button(left, "Decline", func() -> void:
		run.leave_node()
		screen = "map"
		_refresh()
	)


func _screen_prehole() -> void:
	var tour: Dictionary = run.data.get("tournament", {})
	_label(left, "%s   hole %d / %d" % [tour.get("node", {}).get("name", "Event"), int(tour.get("hole_index", 0)) + 1, tour.get("holes", []).size()])
	_label(left, "Weather: %s" % str(tour.get("weather", "calm")))
	if str(tour.get("next_weather", "")) != "":
		_label(left, "Next hole weather: %s" % tour.get("next_weather", ""))
	_label(left, "Hole: %s" % str(run.data.get("hole_name", "")))
	_label(left, "Lineup Level %d  tier %s" % [run.bag.effective_level(), run.bag.effective_tier().get("label", "")])
	_button(left, "Change lineup", func() -> void:
		screen = "bag"
		_refresh()
	)
	_label(right, "Ball in play")
	_button(right, "Basic ball", func() -> void:
		run.choose_ball("basic")
		_refresh()
	)
	for ball_id in run.data.get("balls", []):
		var id := str(ball_id)
		_button(right, id, func() -> void:
			run.choose_ball(id)
			_refresh()
		)
	_label(right, "Current ball: %s" % str(run.data.get("ball_in_play", "basic")))
	_button(right, "Play hole", func() -> void:
		var result := run.confirm_prehole()
		if not result.get("ok", false):
			status = str(result.get("error", ""))
			_refresh()
			return
		get_tree().change_scene_to_file("res://scenes/main.tscn")
	)
	_button(right, "Simulate this hole", func() -> void:
		var check := run.confirm_prehole()
		if not check.get("ok", false):
			status = str(check.get("error", ""))
			_refresh()
			return
		var hole := HgGridMap.load_json(str(run.data.get("hole_path", "")))
		var sim := HgCampaignAi.simulate_hole(run.play_golfer(), hole, int(Time.get_unix_time_from_system()), str(tour.get("weather", "")))
		run.finish_player_hole(int(sim.get("strokes", 6)), 0, false)
		screen = str(run.data.get("screen", "leaderboard"))
		status = "Hole simulated in %d strokes." % int(sim.get("strokes", 0))
		_refresh()
	)


func _screen_leaderboard() -> void:
	_label(left, "Leaderboard")
	var board: Array = run.data.get("tournament", {}).get("leaderboard", [])
	var place := 1
	for row in board:
		var mark := "  (you)" if bool(row.get("player", false)) else ""
		_label(left, "%d. %s%s   %d" % [place, row.get("name", ""), mark, int(row.get("strokes", 0))])
		place += 1
	_button(right, "Next hole", func() -> void:
		run.data["screen"] = "prehole"
		run.save()
		screen = "prehole"
		_refresh()
	)


func _screen_results() -> void:
	var tour: Dictionary = run.data.get("tournament", {})
	_label(left, "Finish: place %d   purse $%d   %s" % [
		int(tour.get("place", 0)),
		int(tour.get("purse", 0)),
		"made the cut" if tour.get("made_cut", false) else "missed the cut",
	])
	_label(left, "Draft 1 club, or skip for $75. Bag %d / 14." % run.bag.clubs.size())
	for card in run.data.get("offers", {}).get("draft", []):
		var club_id := str(card.get("id", ""))
		_brand_button(left, str(card.get("brand", "")), "%s  %s  %s" % [card.get("name", ""), card.get("rarity", ""), card.get("text", "")], func() -> void:
			var result := run.take_draft(club_id, replace_uid)
			status = str(result.get("error", "Draft complete."))
			screen = str(run.data.get("screen", "map"))
			replace_uid = ""
			_refresh()
		)
	_button(left, "Skip draft  +$75", func() -> void:
		run.take_draft("")
		screen = "map"
		_refresh()
	)
	if run.bag.clubs.size() >= 14:
		_label(right, "Bag full. Select a club to replace.")
		for card in run.bag.clubs:
			var uid := str(card.get("uid", ""))
			_brand_button(right, str(card.get("brand", "")), "Replace %s" % card.get("name", ""), func() -> void:
				replace_uid = uid
				status = "Next draft pick replaces %s." % card.get("name", "")
				_refresh()
			)
	for card in run.data.get("consumable_reward", []):
		var item_id := str(card.get("id", ""))
		_button(right, "Take reward %s" % card.get("name", ""), func() -> void:
			run.take_consumable_reward(item_id)
			_refresh()
		)


func _screen_season() -> void:
	_label(left, str(run.data.get("season_result", "Season over.")))
	_label(left, "Reputation this season: %d" % int(run.data.get("reputation_run", 0)))
	_button(left, "Tour unlocks", func() -> void:
		screen = "meta"
		_refresh()
	)
	_button(left, "New season", func() -> void:
		run.clear_save()
		HgCampaignRun.active = null
		run = null
		screen = "golfer"
		_refresh()
	)
	_button(left, "Main menu", func() -> void:
		get_tree().change_scene_to_file("res://scenes/main.tscn")
	)


func _screen_meta() -> void:
	var meta := HgCampaignRun.load_meta()
	_label(left, "Tour Reputation: %d" % int(meta.get("reputation", 0)))
	_label(left, "Unlocked Tour Level: %d" % int(meta.get("unlocked_tour_level", 1)))
	_label(left, "Career: %s" % str(meta.get("career", {})))
	for item in HgCampaignCatalog.data().get("unlocks", []):
		var unlock_id := str(item.get("id", ""))
		var owned: bool = meta.get("unlocks", []).has(unlock_id)
		_button(left, "%s  $rep %d  %s" % [item.get("name", ""), int(item.get("cost", 0)), "owned" if owned else item.get("text", "")], func() -> void:
			var temp := run if run != null else HgCampaignRun.new()
			var result := temp.buy_unlock(unlock_id)
			status = "Unlocked." if result.get("ok", false) else str(result.get("error", ""))
			_refresh()
		)
	_button(left, "Back", func() -> void:
		screen = "season" if run != null and run.data.get("season_over", false) else "home"
		_refresh()
	)


func _screen_play_wait() -> void:
	_label(left, "The hole is ready in the play scene.")
	_button(left, "Open hole", func() -> void:
		HgCampaignRun.pending_play = true
		get_tree().change_scene_to_file("res://scenes/main.tscn")
	)


func _nav_buttons() -> void:
	_button(right, "Main menu", func() -> void:
		if run != null:
			run.save()
		get_tree().change_scene_to_file("res://scenes/main.tscn")
	)


func _star_text(stars: Dictionary) -> String:
	return "%d/%d/%d/%d" % [int(stars.get("power", 0)), int(stars.get("accuracy", 0)), int(stars.get("shaping", 0)), int(stars.get("approach", 0))]


func _label(parent: Control, text: String) -> void:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)


func _refresh_sponsor_badge() -> void:
	if sponsor_row == null:
		return
	_clear(sponsor_row)
	if run == null:
		return
	var brand_id := str(run.data.get("ability_sponsor", ""))
	var caption := Label.new()
	caption.text = "Sponsor"
	sponsor_row.add_child(caption)
	if brand_id == "" or brand_id == "free_agent" or not bool(run.data.get("sponsor_unlocked", false)):
		sponsor_row.add_child(_brand_badge(""))
		var free := Label.new()
		free.text = run.ability_sponsor_label()
		sponsor_row.add_child(free)
		return
	sponsor_row.add_child(_brand_badge(brand_id))


func _brand_badge(brand_id: String) -> Control:
	var badge := PanelContainer.new()
	badge.custom_minimum_size = Vector2(78, 22)
	var style := StyleBoxFlat.new()
	if brand_id == "" or HgBrands.info(brand_id).is_empty():
		style.bg_color = Color(0.22, 0.24, 0.22)
		style.border_color = Color(0.4, 0.42, 0.4)
	else:
		style.bg_color = HgBrands.color(brand_id, "main")
		style.border_color = HgBrands.color(brand_id, "dark")
	style.set_border_width_all(2)
	style.set_content_margin_all(3)
	badge.add_theme_stylebox_override("panel", style)
	var label := Label.new()
	label.text = HgBrands.display_name(brand_id)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", HgBrands.text_color(brand_id) if brand_id != "" else Color(0.9, 0.9, 0.88))
	label.add_theme_font_size_override("font_size", 11)
	badge.add_child(label)
	return badge


func _brand_label(parent: Control, brand_id: String, text: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.add_child(_brand_badge(brand_id))
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if brand_id != "":
		label.add_theme_color_override("font_color", HgBrands.color(brand_id, "light"))
	row.add_child(label)
	parent.add_child(row)


func _brand_button(parent: Control, brand_id: String, text: String, callback: Callable) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.add_child(_brand_badge(brand_id))
	var button := Button.new()
	button.text = text
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	if brand_id != "" and not HgBrands.info(brand_id).is_empty():
		var normal := StyleBoxFlat.new()
		normal.bg_color = HgBrands.color(brand_id, "dark")
		normal.set_content_margin_all(6)
		var hover := StyleBoxFlat.new()
		hover.bg_color = HgBrands.color(brand_id, "main")
		hover.set_content_margin_all(6)
		button.add_theme_stylebox_override("normal", normal)
		button.add_theme_stylebox_override("hover", hover)
		button.add_theme_stylebox_override("pressed", hover)
		button.add_theme_color_override("font_color", HgBrands.text_color(brand_id))
		button.add_theme_color_override("font_hover_color", HgBrands.text_color(brand_id))
		button.add_theme_color_override("font_pressed_color", HgBrands.text_color(brand_id))
	button.pressed.connect(callback)
	row.add_child(button)
	parent.add_child(row)


func _button(parent: Control, text: String, callback: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.pressed.connect(callback)
	parent.add_child(button)


func _clear(node: Node) -> void:
	for child in node.get_children():
		child.queue_free()
