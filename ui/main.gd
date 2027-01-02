extends Control

## Minimal solo scene. Rules live in HgMatchState; this file only draws and collects input.

const CELL := 14
const MAP_ORIGIN := Vector2(16, 48)

var roster: Array = []
var match_state: HgMatchState
var selected_golfer: int = 0
var selected_hole_path: String = HgMapBuilder.OFFICIAL_HOLE_PATH
var tee_color: String = "pink"
var club: String = "driver"
var shape: String = "straight"
var shape_spaces: int = 0
var target: Vector2i = Vector2i(-1, -1)
var strategist: bool = false
var scrambler_tree_dice: int = -1
var status: String = "Choose a golfer and start the hole."
var preview: Dictionary = {}
var last_result: Dictionary = {}
var show_landing_odds: bool = true
var tour_mode: bool = false
var tour_lost_ball: bool = false

var golfer_box: OptionButton
var hole_box: OptionButton
var course_box: OptionButton
var tee_box: OptionButton
var club_box: OptionButton
var shape_box: OptionButton
var shape_spin: SpinBox
var info: RichTextLabel
var log_label: RichTextLabel
var score_label: Label
var odds_label: Label
var anim_config: HgAnimationConfig
var anim_settings: HgAnimationSettings
var animator: HgShotAnimator
var ambient: HgAmbientAnimator
var water_layer: HgWaterLayer
var anim_overlay: HgAnimOverlay
var speed_box: OptionButton
var reduce_box: CheckBox
var pending_deadeye_anim: bool = false


func _ready() -> void:
	roster = HgPlayerCreator.load_all_golfers()
	anim_config = HgAnimationConfig.new()
	anim_settings = HgAnimationSettings.new()
	animator = HgShotAnimator.new(anim_config, anim_settings)
	ambient = HgAmbientAnimator.new(anim_config)
	ambient.reduce_motion = anim_settings.reduce_motion
	_build_ui()
	if OS.get_environment("HG_OPEN_CREATOR") == "1":
		get_tree().change_scene_to_file("res://scenes/creator.tscn")
		return
	if OS.get_environment("HG_OPEN_BUILDER") == "1":
		get_tree().change_scene_to_file("res://scenes/builder.tscn")
		return
	if OS.get_environment("HG_OPEN_TOUR") == "1":
		get_tree().change_scene_to_file("res://scenes/tour.tscn")
		return
	if OS.get_environment("HG_OPEN_PLAYGROUND") == "1":
		get_tree().change_scene_to_file("res://scenes/playground.tscn")
		return
	if HgCampaignRun.pending_play and HgCampaignRun.active != null:
		_start_tour_hole()
		_refresh()
		return
	if HgMapBuilder.pending_play_path != "":
		selected_hole_path = HgMapBuilder.pending_play_path
		HgMapBuilder.pending_play_path = ""
		_select_hole_path(selected_hole_path)
		_start_hole()
		status = "Playtesting %s." % _selected_hole_name()
	if OS.get_environment("HG_AUTOSTART") == "1":
		_start_hole()
		# Aim a legal driver shot so the preview overlay is visible.
		target = Vector2i(40, 35)
		club = "driver"
		_update_preview()
		status = "Demo hole started. White cells are the shot preview."
	_refresh()
	if OS.get_environment("HG_CAPTURE") != "":
		for i in range(roster.size()):
			var item: HgGolfer = roster[i]
			if item.custom:
				selected_golfer = i
				golfer_box.select(i)
				break
		_refresh_text()
		_capture_and_quit()


func _capture_and_quit() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	var image := get_viewport().get_texture().get_image()
	image.save_png(OS.get_environment("HG_CAPTURE"))
	get_tree().quit()


func _build_ui() -> void:
	var scroll := ScrollContainer.new()
	scroll.position = Vector2(890, 12)
	scroll.size = Vector2(500, 836)
	add_child(scroll)

	var panel := VBoxContainer.new()
	panel.custom_minimum_size = Vector2(480, 0)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(panel)

	var title := Label.new()
	title.text = "Hostile Golf"
	title.add_theme_font_size_override("font_size", 28)
	panel.add_child(title)

	var tour_button := Button.new()
	tour_button.text = "Tour Campaign"
	tour_button.pressed.connect(func() -> void:
		get_tree().change_scene_to_file("res://scenes/tour.tscn")
	)
	panel.add_child(tour_button)

	golfer_box = OptionButton.new()
	for i in range(roster.size()):
		var golfer: HgGolfer = roster[i]
		var custom_mark := "  [custom]" if golfer.custom else ""
		golfer_box.add_item("%s%s  %s  L%d  %s" % [golfer.golfer_name, custom_mark, golfer.tier, golfer.level, golfer.ability_name], i)
	golfer_box.item_selected.connect(func(index: int) -> void:
		selected_golfer = index
		_refresh()
	)
	panel.add_child(golfer_box)

	var creator_button := Button.new()
	creator_button.text = "Player Creator"
	creator_button.pressed.connect(func() -> void:
		HgPlayerCreator.pending_edit_id = ""
		get_tree().change_scene_to_file("res://scenes/creator.tscn")
	)
	panel.add_child(creator_button)

	var edit_custom := Button.new()
	edit_custom.text = "Edit selected custom golfer"
	edit_custom.pressed.connect(func() -> void:
		if selected_golfer < 0 or selected_golfer >= roster.size():
			return
		var golfer: HgGolfer = roster[selected_golfer]
		if not golfer.custom:
			status = "Only custom golfers can be edited."
			_refresh_text()
			return
		HgPlayerCreator.pending_edit_id = golfer.id
		get_tree().change_scene_to_file("res://scenes/creator.tscn")
	)
	panel.add_child(edit_custom)

	var delete_custom := Button.new()
	delete_custom.text = "Delete selected custom golfer"
	delete_custom.pressed.connect(_delete_selected_custom)
	panel.add_child(delete_custom)

	hole_box = OptionButton.new()
	hole_box.item_selected.connect(func(index: int) -> void:
		selected_hole_path = str(hole_box.get_item_metadata(index))
		queue_redraw()
	)
	panel.add_child(hole_box)
	_reload_hole_box()

	course_box = OptionButton.new()
	course_box.item_selected.connect(_on_course_selected)
	panel.add_child(course_box)
	_reload_course_box()

	var builder_button := Button.new()
	builder_button.text = "Map Builder"
	builder_button.pressed.connect(func() -> void:
		HgMapBuilder.pending_edit_path = selected_hole_path
		get_tree().change_scene_to_file("res://scenes/builder.tscn")
	)
	panel.add_child(builder_button)

	var playground_button := Button.new()
	playground_button.text = "Animation Playground"
	playground_button.pressed.connect(func() -> void:
		get_tree().change_scene_to_file("res://scenes/playground.tscn")
	)
	panel.add_child(playground_button)

	speed_box = OptionButton.new()
	for speed_id in HgAnimationSettings.SPEEDS:
		speed_box.add_item("Animation %s" % speed_id)
		if speed_id == anim_settings.speed:
			speed_box.select(speed_box.item_count - 1)
	speed_box.item_selected.connect(func(index: int) -> void:
		anim_settings.set_speed(HgAnimationSettings.SPEEDS[index])
	)
	panel.add_child(speed_box)

	reduce_box = CheckBox.new()
	reduce_box.text = "Reduce motion"
	reduce_box.button_pressed = anim_settings.reduce_motion
	reduce_box.toggled.connect(func(pressed: bool) -> void:
		anim_settings.set_reduce_motion(pressed)
		if ambient != null:
			ambient.reduce_motion = pressed
		if water_layer != null:
			water_layer.set_reduce_motion(pressed)
	)
	panel.add_child(reduce_box)

	var skip_hint := Label.new()
	skip_hint.text = "Space or click the map to skip a shot animation. F8 opens the playground."
	skip_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(skip_hint)

	tee_box = OptionButton.new()
	tee_box.add_item("Pink tee", 0)
	tee_box.add_item("Purple tee", 1)
	tee_box.item_selected.connect(func(index: int) -> void:
		tee_color = "pink" if index == 0 else "purple"
	)
	panel.add_child(tee_box)

	var start := Button.new()
	start.text = "Start selected hole"
	start.pressed.connect(_start_hole)
	panel.add_child(start)

	club_box = OptionButton.new()
	for club_id in ["driver", "wood", "long_iron", "short_iron", "wedge"]:
		club_box.add_item(club_id.replace("_", " "))
	club_box.item_selected.connect(func(index: int) -> void:
		club = ["driver", "wood", "long_iron", "short_iron", "wedge"][index]
		_update_preview()
	)
	panel.add_child(club_box)

	shape_box = OptionButton.new()
	shape_box.add_item("Straight")
	shape_box.add_item("Hook")
	shape_box.add_item("Slice")
	shape_box.item_selected.connect(func(index: int) -> void:
		shape = ["straight", "hook", "slice"][index]
		_update_preview()
	)
	panel.add_child(shape_box)

	shape_spin = SpinBox.new()
	shape_spin.min_value = 0
	shape_spin.max_value = 10
	shape_spin.value = 0
	shape_spin.prefix = "Hook/slice spaces "
	shape_spin.value_changed.connect(func(value: float) -> void:
		shape_spaces = int(value)
		_update_preview()
	)
	panel.add_child(shape_spin)

	var swing := Button.new()
	swing.text = "Swing"
	swing.pressed.connect(_swing)
	panel.add_child(swing)

	var odds_toggle := CheckBox.new()
	odds_toggle.text = "Landing odds heat map"
	odds_toggle.button_pressed = true
	odds_toggle.toggled.connect(func(pressed: bool) -> void:
		show_landing_odds = pressed
		queue_redraw()
		_refresh_text()
	)
	panel.add_child(odds_toggle)

	odds_label = Label.new()
	odds_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	odds_label.text = "Landing odds appear after you aim."
	panel.add_child(odds_label)

	var fringe_yes := Button.new()
	fringe_yes.text = "Declare fringe putt"
	fringe_yes.pressed.connect(func() -> void:
		if _animation_busy():
			return
		if match_state != null and match_state.awaiting_fringe:
			match_state.declare_fringe_putt(true)
			status = "Fringe putt declared."
			_refresh()
	)
	panel.add_child(fringe_yes)

	var fringe_no := Button.new()
	fringe_no.text = "Play on from fringe"
	fringe_no.pressed.connect(func() -> void:
		if _animation_busy():
			return
		if match_state != null and match_state.awaiting_fringe:
			match_state.declare_fringe_putt(false)
			status = "Playing on."
			_refresh()
	)
	panel.add_child(fringe_no)

	var deadeye := Button.new()
	deadeye.text = "Deadeye: keep approach"
	deadeye.pressed.connect(func() -> void:
		if _animation_busy():
			return
		if match_state != null and match_state.awaiting_deadeye:
			var kept := match_state.decline_deadeye()
			status = "Approach kept."
			_play_deadeye_followup(kept)
			_refresh()
	)
	panel.add_child(deadeye)

	var deadeye_reroll := Button.new()
	deadeye_reroll.text = "Deadeye: reroll all approach dice"
	deadeye_reroll.pressed.connect(func() -> void:
		if _animation_busy():
			return
		if match_state != null and match_state.awaiting_deadeye:
			var faces: Array = match_state.pending_shot.get("approach_faces", [])
			var mask: Array = []
			for _i in range(faces.size()):
				mask.append(true)
			var rerolled := match_state.resolve_deadeye(mask)
			status = "Approach dice rerolled."
			_play_deadeye_followup(rerolled)
			_refresh()
	)
	panel.add_child(deadeye_reroll)

	var putt := Button.new()
	putt.text = "Putt"
	putt.pressed.connect(func() -> void:
		if _animation_busy():
			_skip_animation()
			return
		if match_state != null and match_state.phase == "putting":
			var ball: Vector2i = match_state.current().get("ball", Vector2i.ZERO)
			var outcome := match_state.putt(false)
			status = "Putt result: %s" % str(outcome)
			if outcome.get("ok", false):
				_play_putt_animation(outcome, ball)
			_refresh()
	)
	panel.add_child(putt)

	var skip := Button.new()
	skip.text = "2-putt: skip roll and go to 1"
	skip.pressed.connect(func() -> void:
		if _animation_busy():
			return
		if match_state != null and match_state.phase == "putting":
			var ball: Vector2i = match_state.current().get("ball", Vector2i.ZERO)
			var outcome := match_state.putt(true)
			status = "Skipped to 1-putt." if outcome.get("ok", false) else str(outcome.get("error", ""))
			if outcome.get("ok", false):
				_play_putt_animation(outcome, ball)
			_refresh()
	)
	panel.add_child(skip)

	var mulligan := Button.new()
	mulligan.text = "Use Mulligan"
	mulligan.pressed.connect(_use_mulligan)
	panel.add_child(mulligan)

	var rain := Button.new()
	rain.text = "Use Rain Check"
	rain.pressed.connect(func() -> void:
		_use_tour_consumable("rain_check")
	)
	panel.add_child(rain)

	var polish := Button.new()
	polish.text = "Use Club Polish"
	polish.pressed.connect(func() -> void:
		_use_tour_consumable("club_polish")
	)
	panel.add_child(polish)

	var provisional := Button.new()
	provisional.text = "Arm Provisional Ball"
	provisional.pressed.connect(func() -> void:
		_use_tour_consumable("provisional_ball")
	)
	panel.add_child(provisional)

	var trees := Button.new()
	trees.text = "Ding set: ignore trees this shot"
	_tint_brand_button(trees, "ding")
	trees.pressed.connect(func() -> void:
		if HgCampaignRun.active != null:
			HgCampaignRun.active.effects.shot_flags["ignore_trees"] = true
			status = "Next shot ignores Tree dice."
			_refresh()
	)
	panel.add_child(trees)

	var scatter_reroll := Button.new()
	scatter_reroll.text = "Kalloweigh set: reroll scatter"
	_tint_brand_button(scatter_reroll, "kalloweigh")
	scatter_reroll.pressed.connect(func() -> void:
		if HgCampaignRun.active != null:
			HgCampaignRun.active.effects.shot_flags["scatter_reroll"] = true
			status = "Next shot rerolls Scatter and keeps the better miss."
			_refresh()
	)
	panel.add_child(scatter_reroll)

	var approach_reroll := Button.new()
	approach_reroll.text = "Reroll approach this shot"
	_tint_brand_button(approach_reroll, "totalist")
	approach_reroll.pressed.connect(func() -> void:
		if HgCampaignRun.active != null:
			HgCampaignRun.active.effects.shot_flags["approach_reroll"] = true
			status = "Next approach may be rerolled."
			_refresh()
	)
	panel.add_child(approach_reroll)

	var finish_tour := Button.new()
	finish_tour.text = "Finish hole and return to tour"
	finish_tour.pressed.connect(_finish_tour_hole)
	panel.add_child(finish_tour)

	score_label = Label.new()
	score_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(score_label)

	info = RichTextLabel.new()
	info.custom_minimum_size = Vector2(460, 180)
	info.fit_content = false
	info.scroll_active = true
	panel.add_child(info)

	log_label = RichTextLabel.new()
	log_label.custom_minimum_size = Vector2(460, 220)
	log_label.scroll_active = true
	panel.add_child(log_label)

	water_layer = HgWaterLayer.new()
	water_layer.set_anchors_preset(PRESET_FULL_RECT)
	add_child(water_layer)

	anim_overlay = HgAnimOverlay.new()
	anim_overlay.host = self
	add_child(anim_overlay)


func _delete_selected_custom() -> void:
	if selected_golfer < 0 or selected_golfer >= roster.size():
		return
	var golfer: HgGolfer = roster[selected_golfer]
	if not golfer.custom:
		status = "Only custom golfers can be deleted."
		_refresh_text()
		return
	HgPlayerCreator.delete_custom(golfer.id)
	roster = HgPlayerCreator.load_all_golfers()
	golfer_box.clear()
	for i in range(roster.size()):
		var item: HgGolfer = roster[i]
		var custom_mark := "  [custom]" if item.custom else ""
		golfer_box.add_item("%s%s  %s  L%d  %s" % [item.golfer_name, custom_mark, item.tier, item.level, item.ability_name], i)
	selected_golfer = 0
	if roster.size() > 0:
		golfer_box.select(0)
	status = "Deleted custom golfer."
	_refresh()


func _reload_hole_box() -> void:
	if hole_box == null:
		return
	hole_box.clear()
	var selected := 0
	var holes := HgMapBuilder.list_play_holes()
	for i in range(holes.size()):
		var item: Dictionary = holes[i]
		var mark := "  [official]" if item.get("official", false) else "  [custom]"
		hole_box.add_item("%s%s  par %d" % [item.get("name", ""), mark, int(item.get("par", 0))], i)
		hole_box.set_item_metadata(i, str(item.get("path", "")))
		if str(item.get("path", "")) == selected_hole_path:
			selected = i
	if holes.size() > 0:
		hole_box.select(selected)
		selected_hole_path = str(hole_box.get_item_metadata(selected))


func _reload_course_box() -> void:
	if course_box == null:
		return
	course_box.clear()
	course_box.add_item("Courses and maps")
	var holes_by_id := HgMapBuilder.holes_by_id()
	for course in HgMapBuilder.load_courses():
		var par_total := HgMapBuilder.course_par_total(course, holes_by_id)
		course_box.add_item("%s  %d holes  par %d" % [course.get("name", ""), course.get("holes", []).size(), par_total])
		course_box.set_item_metadata(course_box.item_count - 1, str(course.get("id", "")))


func _on_course_selected(index: int) -> void:
	if index <= 0:
		return
	var course_id := str(course_box.get_item_metadata(index))
	for course in HgMapBuilder.load_courses():
		if str(course.get("id", "")) != course_id:
			continue
		var hole_ids: Array = course.get("holes", [])
		if hole_ids.is_empty():
			status = "That map has no holes."
			_refresh_text()
			return
		var first_id := str(hole_ids[0])
		var path := HgMapBuilder.custom_hole_path(first_id)
		if first_id == "origin_a_hole_1":
			path = HgMapBuilder.OFFICIAL_HOLE_PATH
		selected_hole_path = path
		_select_hole_path(path)
		status = "Selected %s. Starting hole: %s." % [course.get("name", ""), first_id]
		_refresh()
		return


func _select_hole_path(path: String) -> void:
	if hole_box == null:
		return
	for i in range(hole_box.item_count):
		if str(hole_box.get_item_metadata(i)) == path:
			hole_box.select(i)
			selected_hole_path = path
			return


func _selected_hole_name() -> String:
	var hole := HgMapBuilder.load_hole_file(selected_hole_path)
	return str(hole.get("name", selected_hole_path))


func _start_tour_hole() -> void:
	var run := HgCampaignRun.active
	if run == null:
		return
	tour_mode = true
	tour_lost_ball = false
	selected_hole_path = str(run.data.get("hole_path", HgMapBuilder.OFFICIAL_HOLE_PATH))
	var hole := HgGridMap.load_json(selected_hole_path)
	match_state = HgMatchState.new(HgRulesConfig.new(), int(run.data.get("seed", 1)) + int(run.data.get("tournament", {}).get("hole_index", 0)))
	run.effects.bag = run.bag
	run.effects.ball_id = str(run.data.get("ball_in_play", "basic"))
	run.effects.glove = str(run.data.get("glove", ""))
	run.effects.accessory = str(run.data.get("accessory", ""))
	run.effects.caddie = str(run.data.get("caddie", ""))
	run.effects.condition = str(run.data.get("tournament", {}).get("node", {}).get("condition", ""))
	match_state.campaign = run.effects
	match_state.weather = str(run.data.get("tournament", {}).get("weather", "calm"))
	var started := match_state.start_solo(run.play_golfer(), hole, "pink")
	match_state.weather = run.effects.effective_weather(str(run.data.get("tournament", {}).get("weather", match_state.weather)))
	if not started.get("ok", false):
		status = str(started.get("error", "Could not start the tour hole."))
		match_state = null
	else:
		target = Vector2i(-1, -1)
		preview = {}
		last_result = {}
		status = "Tour hole. Level %d. Weather %s." % [run.bag.effective_level(), match_state.weather_label()]
		club = "driver"
		if club_box != null:
			club_box.select(0)
		_bind_ambient()


func _finish_tour_hole() -> void:
	if not tour_mode or match_state == null or HgCampaignRun.active == null:
		status = "No tour hole is underway."
		_refresh()
		return
	if match_state.phase != "complete":
		status = "Finish the hole before returning to the tour."
		_refresh()
		return
	var player := match_state.current()
	HgCampaignRun.active.finish_player_hole(int(player.get("strokes", 0)), int(player.get("penalties", 0)), tour_lost_ball)
	HgCampaignRun.pending_play = false
	get_tree().change_scene_to_file("res://scenes/tour.tscn")


func _use_mulligan() -> void:
	if not tour_mode or match_state == null or HgCampaignRun.active == null:
		status = "Mulligan is a tour consumable."
		_refresh()
		return
	var run := HgCampaignRun.active
	if not run.data.get("consumables", []).has("mulligan"):
		status = "No Mulligan in the bag."
		_refresh()
		return
	var result := match_state.use_mulligan()
	if result.get("ok", false):
		run.effects.pending_consumable = "mulligan"
		run.consume_pending()
		tour_lost_ball = false
		status = "Mulligan used. Replay the shot."
	else:
		status = str(result.get("error", ""))
	_refresh()


func _use_tour_consumable(item_id: String) -> void:
	if not tour_mode or HgCampaignRun.active == null:
		status = "That item is used during a tour hole."
		_refresh()
		return
	var run := HgCampaignRun.active
	var result := run.use_consumable(item_id)
	if not result.get("ok", false):
		status = str(result.get("error", ""))
		_refresh()
		return
	if item_id == "club_polish":
		run.effects.shot_flags["club_polish"] = true
	if item_id == "rain_check" and match_state != null:
		match_state.weather = "calm"
	if item_id != "provisional_ball":
		run.consume_pending()
	status = "Ready: %s." % item_id
	_refresh()


func _start_hole() -> void:
	if roster.is_empty():
		status = "No golfers loaded."
		return
	tour_mode = false
	var hole := HgGridMap.load_json(selected_hole_path)
	match_state = HgMatchState.new(HgRulesConfig.new(), int(Time.get_unix_time_from_system()))
	var golfer: HgGolfer = roster[selected_golfer]
	var started := match_state.start_solo(golfer, hole, tee_color)
	if not started.get("ok", false):
		status = str(started.get("error", "Could not start."))
		match_state = null
	else:
		target = Vector2i(-1, -1)
		preview = {}
		last_result = {}
		status = "Hole started. Click a target on a straight line from the ball."
		club = "driver"
		club_box.select(0)
		_bind_ambient()
	_refresh()


func _swing() -> void:
	if _animation_busy():
		_skip_animation()
		return
	if match_state == null:
		status = "Start a hole first."
		_refresh()
		return
	if match_state.phase != "field":
		status = "The field phase is over."
		_refresh()
		return
	var result := match_state.commit_shot(_request())
	last_result = result
	if not result.get("ok", false):
		status = str(result.get("error", "Illegal shot."))
	else:
		status = str(result.get("summary", "Shot resolved."))
		if tour_mode and match_state.last_shot_lost_ball:
			tour_lost_ball = true
		if tour_mode and HgCampaignRun.active != null and str(HgCampaignRun.active.effects.pending_consumable) == "provisional_ball":
			HgCampaignRun.active.consume_pending()
		if tour_mode and HgCampaignRun.active != null:
			HgCampaignRun.active.effects.shot_flags["club_polish"] = false
			HgCampaignRun.active.effects.pending_consumable = ""
		pending_deadeye_anim = bool(result.get("needs_deadeye", false))
		_play_shot_animation(result)
	_refresh()


func _request() -> Dictionary:
	return {
		"club": club,
		"target_x": target.x,
		"target_y": target.y,
		"shape": shape,
		"shape_spaces": shape_spaces if shape != "straight" else 0,
		"strategist": strategist,
		"scrambler_tree_dice": scrambler_tree_dice,
	}


func _update_preview() -> void:
	preview = {}
	if match_state == null or match_state.phase != "field" or target.x < 0:
		queue_redraw()
		return
	var golfer: HgGolfer = match_state.current()["golfer"]
	strategist = golfer.ability == "strategist"
	preview = match_state.preview_shot(_request())
	queue_redraw()
	_refresh_text()


func _process(delta: float) -> void:
	if ambient != null:
		ambient.reduce_motion = anim_settings.reduce_motion if anim_settings != null else false
		if match_state != null:
			ambient.weather = match_state.weather
		ambient.tick(delta)
	if animator != null and animator.is_playing():
		animator.tick(delta)
		if not animator.is_playing():
			pending_deadeye_anim = false
			queue_redraw()
			if anim_overlay != null:
				anim_overlay.queue_redraw()
	elif ambient != null and not ambient.reduce_motion:
		queue_redraw()
		if anim_overlay != null:
			anim_overlay.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F8:
			get_tree().change_scene_to_file("res://scenes/playground.tscn")
		elif event.keycode == KEY_SPACE and _animation_busy():
			_skip_animation()


func _gui_input(event: InputEvent) -> void:
	if _animation_busy():
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_skip_animation()
		return
	if match_state == null or match_state.phase != "field":
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var cell := _cell_at(event.position)
		if match_state.grid.in_bounds(cell):
			target = cell
			_update_preview()
			if preview.get("ok", false):
				status = "Preview ready. Range cost %d / %d. Scatter dice %d." % [
					int(preview.get("range_cost", 0)),
					int(preview.get("effective_range", 0)),
					int(preview.get("scatter_dice", 0)),
				]
			else:
				status = str(preview.get("error", "Illegal target."))
			_refresh_text()


func _cell_at(pos: Vector2) -> Vector2i:
	var local := pos - MAP_ORIGIN
	return Vector2i(int(floor(local.x / CELL)), int(floor(local.y / CELL)))


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.08, 0.12, 0.09))
	var hole := HgGridMap.load_json(selected_hole_path)
	if match_state != null:
		hole = match_state.grid
	for y in range(hole.height):
		for x in range(hole.width):
			var cell := Vector2i(x, y)
			var terrain := hole.terrain_at(cell)
			var rect := Rect2(MAP_ORIGIN + Vector2(x * CELL, y * CELL), Vector2(CELL - 1, CELL - 1))
			if ambient != null:
				ambient.draw_terrain_cell(self, rect, terrain, cell, _terrain_color(terrain))
			else:
				draw_rect(rect, _terrain_color(terrain))
	_draw_npcs(hole)
	_draw_carts(hole)
	if show_landing_odds and preview.get("ok", false) and not _animation_busy():
		_draw_landing_odds(hole)
	if preview.get("ok", false) and not _animation_busy():
		for cell in preview.get("path", []):
			if hole.in_bounds(cell):
				var rect := Rect2(MAP_ORIGIN + Vector2(cell.x * CELL, cell.y * CELL), Vector2(CELL - 1, CELL - 1))
				draw_rect(rect, Color(1, 1, 1, 0.28))
		var aim: Vector2i = preview.get("aim_point", target)
		if hole.in_bounds(aim):
			draw_rect(Rect2(MAP_ORIGIN + Vector2(aim.x * CELL, aim.y * CELL), Vector2(CELL - 1, CELL - 1)), Color(1, 0.9, 0.2, 0.8), false, 2.0)
	if target.x >= 0 and hole.in_bounds(target) and not _animation_busy():
		draw_rect(Rect2(MAP_ORIGIN + Vector2(target.x * CELL, target.y * CELL), Vector2(CELL - 1, CELL - 1)), Color(1, 1, 1), false, 2.0)
	if last_result.get("landing", null) is Vector2i and not _animation_busy():
		var landing: Vector2i = last_result["landing"]
		if hole.in_bounds(landing):
			draw_rect(Rect2(MAP_ORIGIN + Vector2(landing.x * CELL, landing.y * CELL), Vector2(CELL - 1, CELL - 1)), Color(1, 0.3, 0.2), false, 2.0)
	if show_landing_odds and preview.get("ok", false) and not _animation_busy():
		_draw_odds_legend(hole)


func draw_play_overlay(canvas: CanvasItem) -> void:
	var hole := HgGridMap.load_json(selected_hole_path)
	if match_state != null:
		hole = match_state.grid
	if ambient != null:
		ambient.draw_pin(canvas, MAP_ORIGIN, CELL)
	if animator != null and animator.is_playing():
		animator.draw_overlay(canvas, MAP_ORIGIN, CELL, MAP_ORIGIN + Vector2(0, -22))
		return
	if match_state != null:
		var ball: Vector2i = match_state.current().get("ball", Vector2i.ZERO)
		var center := MAP_ORIGIN + Vector2(ball.x * CELL + CELL * 0.5, ball.y * CELL + CELL * 0.5)
		canvas.draw_circle(center, 5.0, Color(0.95, 0.95, 0.95))
		canvas.draw_circle(center, 5.0, Color(0.1, 0.1, 0.1), false, 1.5)
	elif hole != null:
		pass


func _draw_landing_odds(hole: HgGridMap) -> void:
	var odds: Dictionary = preview.get("landing_odds", {})
	if not odds.get("ok", false):
		return
	var cells: Dictionary = odds.get("cells", {})
	var peak := float(odds.get("peak", 0.0))
	for key in cells.keys():
		var cell: Vector2i = key
		if not hole.in_bounds(cell):
			continue
		var probability := float(cells[key])
		if probability <= 0.0005:
			continue
		var rect := Rect2(MAP_ORIGIN + Vector2(cell.x * CELL, cell.y * CELL), Vector2(CELL - 1, CELL - 1))
		draw_rect(rect, _odds_color(probability, peak))


func _draw_odds_legend(hole: HgGridMap) -> void:
	var origin := MAP_ORIGIN + Vector2(0, hole.height * CELL + 10)
	draw_string(ThemeDB.fallback_font, origin + Vector2(0, 12), "Landing odds", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.9, 0.92, 0.88))
	for i in range(8):
		var t := float(i) / 7.0
		var rect := Rect2(origin + Vector2(110 + i * 18, 0), Vector2(16, 14))
		draw_rect(rect, _odds_color(t, 1.0))
	draw_string(ThemeDB.fallback_font, origin + Vector2(110, 28), "low", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.75, 0.8, 0.76))
	draw_string(ThemeDB.fallback_font, origin + Vector2(230, 28), "high", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.75, 0.8, 0.76))


func _odds_color(probability: float, peak: float) -> Color:
	var t := 0.0
	if peak > 0.0:
		t = clampf(probability / peak, 0.0, 1.0)
	t = sqrt(t)
	var low := Color(0.18, 0.52, 0.98, 0.28)
	var mid := Color(0.98, 0.82, 0.16, 0.48)
	var high := Color(0.96, 0.22, 0.12, 0.66)
	if t < 0.5:
		return low.lerp(mid, t * 2.0)
	return mid.lerp(high, (t - 0.5) * 2.0)


func _draw_carts(hole: HgGridMap) -> void:
	for cart in hole.carts:
		var cell: Vector2i = cart.get("cell", Vector2i(-1, -1))
		if not hole.in_bounds(cell):
			continue
		var rect := Rect2(MAP_ORIGIN + Vector2(cell.x * CELL, cell.y * CELL), Vector2(CELL - 1, CELL - 1))
		draw_rect(rect, Color(0.55, 0.55, 0.58))
		var inset := rect.grow(-2)
		var color: Color = cart.get("color", Color(0.9, 0.9, 0.9))
		draw_rect(inset, color)
		draw_rect(rect, Color(0.12, 0.12, 0.13), false, 1.5)
		draw_string(ThemeDB.fallback_font, rect.position + Vector2(3, 11), "T", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.08, 0.08, 0.08))


func _draw_npcs(hole: HgGridMap) -> void:
	for npc in hole.npcs:
		var cell: Vector2i = npc.get("cell", Vector2i(-1, -1))
		if not hole.in_bounds(cell):
			continue
		var rect := Rect2(MAP_ORIGIN + Vector2(cell.x * CELL, cell.y * CELL), Vector2(CELL - 1, CELL - 1))
		draw_rect(rect, Color(0.55, 0.55, 0.58))
		draw_rect(rect, Color(0.15, 0.15, 0.16), false, 1.5)
		draw_string(ThemeDB.fallback_font, rect.position + Vector2(3, 11), HgNpcHazards.marker(str(npc.get("kind", ""))), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.08, 0.08, 0.08))


func _tint_brand_button(button: Button, brand_id: String) -> void:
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


func _terrain_color(terrain: String) -> Color:
	match terrain:
		"F":
			return Color(0.28, 0.62, 0.28)
		"C":
			return Color(0.42, 0.78, 0.38)
		"R":
			return Color(0.62, 0.74, 0.48)
		"T":
			return Color(0.08, 0.28, 0.12)
		"S":
			return Color(0.82, 0.68, 0.28)
		"W":
			return Color(0.18, 0.42, 0.78)
		"K":
			return Color(0.45, 0.45, 0.45)
		"G":
			return Color(0.08, 0.42, 0.16)
		"P":
			return Color(0.95, 0.45, 0.7)
		"U":
			return Color(0.62, 0.22, 0.82)
		_:
			return Color(0.05, 0.05, 0.05)


func _odds_summary_lines(odds: Dictionary) -> Array:
	if not odds.get("ok", false):
		return []
	var summary: Dictionary = odds.get("summary", {})
	var lines: Array = [
		"Landing odds  %d scatter dice" % int(odds.get("scatter_dice", 0)),
		"On target %s   Within 1 %s" % [_pct(summary.get("on_target", 0.0)), _pct(summary.get("within_1", 0.0))],
		"Green %s   Water/OB %s   Sand %s" % [
			_pct(summary.get("green", 0.0)),
			_pct(summary.get("water_ob", 0.0)),
			_pct(summary.get("sand", 0.0)),
		],
		"Rough %s   Rock bounce %s   Other %s" % [
			_pct(summary.get("rough", 0.0)),
			_pct(summary.get("rock", 0.0)),
			_pct(summary.get("other", 0.0)),
		],
	]
	if float(odds.get("tree_hit_chance", 0.0)) > 0.0:
		lines.append("Tree hit %s, then scatter from the triggering tree." % _pct(odds.get("tree_hit_chance", 0.0)))
	if float(odds.get("off_map", 0.0)) > 0.0:
		lines.append("Off map %s, counted as OB." % _pct(odds.get("off_map", 0.0)))
	return lines


func _pct(value) -> String:
	return "%.1f%%" % (float(value) * 100.0)


func _refresh() -> void:
	_bind_ambient()
	queue_redraw()
	if anim_overlay != null:
		anim_overlay.queue_redraw()
	_refresh_text()


func _bind_ambient() -> void:
	var hole := HgGridMap.load_json(selected_hole_path)
	if match_state != null:
		hole = match_state.grid
		if ambient != null:
			ambient.weather = match_state.weather
	if ambient != null:
		ambient.bind_grid(hole)
		ambient.reduce_motion = anim_settings.reduce_motion if anim_settings != null else false
	if water_layer != null:
		water_layer.setup(hole, MAP_ORIGIN, CELL, anim_config)
		water_layer.set_reduce_motion(anim_settings.reduce_motion if anim_settings != null else false)


func _animation_busy() -> bool:
	return animator != null and animator.is_playing()


func _skip_animation() -> void:
	if animator != null:
		animator.skip()
	pending_deadeye_anim = false
	status = "Animation skipped."
	_refresh()


func _play_shot_animation(result: Dictionary) -> void:
	if animator == null or match_state == null:
		return
	var pin := HgAmbientAnimator.pin_from_green(match_state.grid)
	animator.play_shot(result, match_state.grid, match_state.weather, pin)


func _play_putt_animation(outcome: Dictionary, ball: Vector2i) -> void:
	if animator == null or match_state == null:
		return
	var pin := HgAmbientAnimator.pin_from_green(match_state.grid)
	animator.play_putt(outcome, ball, pin)


func _play_deadeye_followup(result: Dictionary) -> void:
	if animator == null or not result.get("ok", false):
		return
	var steps: Array = []
	if result.get("approach_faces", []).size() > 0:
		steps.append({
			"kind": "dice",
			"duration": anim_config.duration("dice", 0.42),
			"dice_kind": "approach",
			"faces": result.get("approach_faces", []).duplicate(),
		})
	if bool(result.get("holed", false)):
		steps.append({
			"kind": "cup_drop",
			"duration": anim_config.duration("cup_drop", 0.22),
			"cell": result.get("landing", result.get("ball", Vector2i.ZERO)),
		})
	if steps.is_empty():
		return
	animator.play_timeline(steps, result.get("ball", Vector2i.ZERO))


func _refresh_text() -> void:
	if info == null:
		return
	var golfer: HgGolfer = roster[selected_golfer] if roster.size() > 0 else null
	var lines: Array = []
	if golfer != null:
		lines.append("%s — %s" % [golfer.golfer_name, golfer.ability_text])
	lines.append(status)
	if tour_mode and HgCampaignRun.active != null:
		lines.append("Tour hole. Consumables: %s" % str(HgCampaignRun.active.data.get("consumables", [])))
	if match_state != null and match_state.grid != null and match_state.grid.npcs.size() > 0:
		for npc in match_state.grid.npcs:
			lines.append("%s at %s. Landing there bounces like rock." % [HgNpcHazards.label(str(npc.get("kind", ""))), str(npc.get("cell", ""))])
	if match_state != null and match_state.grid != null and match_state.grid.carts.size() > 0:
		for cart in match_state.grid.carts:
			lines.append("Cart %d at %s. Landing there bounces like rock." % [int(cart.get("owner", 0)) + 1, str(cart.get("cell", ""))])
	if match_state != null:
		lines.append(match_state.weather_label())
		lines.append("Phase: %s" % match_state.phase)
		var player := match_state.current()
		lines.append("Ball %s  strokes %d  penalties %d" % [str(player.get("ball", "")), int(player.get("strokes", 0)), int(player.get("penalties", 0))])
		if player.get("putting", false):
			lines.append("Putt distance: %d" % int(player.get("putt_distance", 0)))
	if preview.get("ok", false):
		lines.append("Preview path %d cells. Trees: %s. Tree dice %d. Approach dice %d." % [
			preview.get("path", []).size(),
			"yes" if preview.get("tree_triggered", false) else "no",
			int(preview.get("tree_dice", 0)),
			int(preview.get("approach_dice", 0)),
		])
		if show_landing_odds:
			lines.append_array(_odds_summary_lines(preview.get("landing_odds", {})))
	if last_result.get("ok", false):
		lines.append("TREE %s" % str(last_result.get("tree_faces", [])))
		lines.append("SCATTER %s" % str(last_result.get("scatter_faces", [])))
		lines.append("APPROACH %s" % str(last_result.get("approach_faces", [])))
	info.text = "\n".join(lines)
	if odds_label != null:
		if show_landing_odds and preview.get("ok", false):
			odds_label.text = "\n".join(_odds_summary_lines(preview.get("landing_odds", {})))
		elif show_landing_odds:
			odds_label.text = "Landing odds appear after you aim."
		else:
			odds_label.text = "Landing odds heat map is off."
	if match_state != null:
		var card := match_state.scorecard()
		var bits: Array = []
		for row in card:
			bits.append("%s: %d (%+d) par %d" % [row["name"], row["strokes"], row["to_par"], match_state.grid.par])
		score_label.text = "Scorecard\n" + "\n".join(bits)
		log_label.text = "\n".join(match_state.log_lines)
	else:
		score_label.text = "Scorecard"
		log_label.text = ""
