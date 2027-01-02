extends Control

## Animation Playground. Phil can fire canned shot results and tweak timings live.
## Presentation only: canned results never write back into a live match.

const CELL := 28
const MAP_ORIGIN := Vector2(20, 52)

var config: HgAnimationConfig
var settings: HgAnimationSettings
var animator: HgShotAnimator
var ambient: HgAmbientAnimator
var grid: HgGridMap
var weather: String = "west"
var last_action: String = "fairway"
var status: String = "Pick a shot or landing, then Replay."

var water_layer: HgWaterLayer
var overlay: HgAnimOverlay
var status_label: Label
var speed_box: OptionButton
var reduce_box: CheckBox
var weather_box: OptionButton
var slider_box: VBoxContainer
var sliders: Dictionary = {}


func _ready() -> void:
	config = HgAnimationConfig.new()
	settings = HgAnimationSettings.new()
	animator = HgShotAnimator.new(config, settings)
	ambient = HgAmbientAnimator.new(config)
	grid = _test_hole()
	ambient.bind_grid(grid)
	ambient.weather = weather
	ambient.reduce_motion = settings.reduce_motion
	_build_ui()
	_sync_layers()
	if OS.get_environment("HG_PLAYGROUND_DEMO") != "":
		_fire(OS.get_environment("HG_PLAYGROUND_DEMO"))
	if OS.get_environment("HG_CAPTURE") != "":
		_capture_and_quit()
	if OS.get_environment("HG_CAPTURE_FRAMES") != "":
		_capture_frames_and_quit()


func _process(delta: float) -> void:
	ambient.reduce_motion = settings.reduce_motion
	ambient.weather = weather
	ambient.tick(delta)
	if animator.is_playing():
		animator.tick(delta)
	queue_redraw()
	if overlay != null:
		overlay.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_SPACE or event.keycode == KEY_ESCAPE:
			animator.skip()
			status = "Skipped."
			_refresh_status()
		elif event.keycode == KEY_F8:
			get_tree().change_scene_to_file("res://scenes/main.tscn")


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if animator.is_playing():
			animator.skip()
			status = "Skipped."
			_refresh_status()


func draw_play_overlay(canvas: CanvasItem) -> void:
	ambient.draw_pin(canvas, MAP_ORIGIN, CELL)
	var ball := Vector2(1, 3)
	if animator.completed or animator.playing:
		animator.draw_overlay(canvas, MAP_ORIGIN, CELL, MAP_ORIGIN + Vector2(0, grid.height * CELL + 10))
	else:
		var pos := MAP_ORIGIN + Vector2((ball.x + 0.5) * CELL, (ball.y + 0.5) * CELL)
		animator.art.draw_ball(canvas, pos, 0.0)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.08, 0.12, 0.09))
	for y in range(grid.height):
		for x in range(grid.width):
			var cell := Vector2i(x, y)
			var terrain := grid.terrain_at(cell)
			var rect := Rect2(MAP_ORIGIN + Vector2(x * CELL, y * CELL), Vector2(CELL - 1, CELL - 1))
			ambient.draw_terrain_cell(self, rect, terrain, cell, _terrain_color(terrain))
	_draw_marker(grid.npcs, "C")
	_draw_carts()
	draw_string(ThemeDB.fallback_font, Vector2(20, 28), "Space or click the map to skip  ·  F8 returns to the menu", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.9, 0.92, 0.86))


func _draw_marker(items: Array, _fallback: String) -> void:
	for npc in items:
		var cell: Vector2i = npc.get("cell", Vector2i(-1, -1))
		if not grid.in_bounds(cell):
			continue
		var rect := Rect2(MAP_ORIGIN + Vector2(cell.x * CELL, cell.y * CELL), Vector2(CELL - 1, CELL - 1))
		draw_rect(rect, Color(0.55, 0.55, 0.58))
		draw_string(ThemeDB.fallback_font, rect.position + Vector2(3, 12), HgNpcHazards.marker(str(npc.get("kind", ""))), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.08, 0.08, 0.08))


func _draw_carts() -> void:
	for cart in grid.carts:
		var cell: Vector2i = cart.get("cell", Vector2i(-1, -1))
		var rect := Rect2(MAP_ORIGIN + Vector2(cell.x * CELL, cell.y * CELL), Vector2(CELL - 1, CELL - 1))
		draw_rect(rect, Color(0.55, 0.55, 0.58))
		draw_rect(rect.grow(-2), cart.get("color", Color(0.9, 0.3, 0.3)))


func _build_ui() -> void:
	water_layer = HgWaterLayer.new()
	water_layer.set_anchors_preset(PRESET_FULL_RECT)
	add_child(water_layer)

	overlay = HgAnimOverlay.new()
	overlay.host = self
	overlay.set_anchors_preset(PRESET_FULL_RECT)
	add_child(overlay)

	var scroll := ScrollContainer.new()
	scroll.position = Vector2(540, 12)
	scroll.size = Vector2(840, 836)
	add_child(scroll)

	var panel := VBoxContainer.new()
	panel.custom_minimum_size = Vector2(800, 0)
	scroll.add_child(panel)

	var title := Label.new()
	title.text = "Animation Playground"
	title.add_theme_font_size_override("font_size", 26)
	panel.add_child(title)

	status_label = Label.new()
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(status_label)

	var back := Button.new()
	back.text = "Back to menu"
	back.pressed.connect(func() -> void:
		get_tree().change_scene_to_file("res://scenes/main.tscn")
	)
	panel.add_child(back)

	speed_box = OptionButton.new()
	for speed_id in HgAnimationSettings.SPEEDS:
		speed_box.add_item(speed_id)
		if speed_id == settings.speed:
			speed_box.select(speed_box.item_count - 1)
	speed_box.item_selected.connect(func(index: int) -> void:
		settings.set_speed(HgAnimationSettings.SPEEDS[index])
	)
	panel.add_child(speed_box)

	reduce_box = CheckBox.new()
	reduce_box.text = "Reduce motion (freeze ambient)"
	reduce_box.button_pressed = settings.reduce_motion
	reduce_box.toggled.connect(func(pressed: bool) -> void:
		settings.set_reduce_motion(pressed)
		ambient.reduce_motion = pressed
		if water_layer != null:
			water_layer.set_reduce_motion(pressed)
	)
	panel.add_child(reduce_box)

	weather_box = OptionButton.new()
	for item in ["calm", "north", "south", "west", "east"]:
		weather_box.add_item(item)
	weather_box.select(3)
	weather_box.item_selected.connect(func(index: int) -> void:
		weather = ["calm", "north", "south", "west", "east"][index]
		ambient.weather = weather
	)
	panel.add_child(weather_box)

	var shots := [
		["Driver straight / fairway", "fairway"],
		["Hook curve", "hook"],
		["Slice curve", "slice"],
		["Rough land", "rough"],
		["Sand puff", "sand"],
		["Water splash + penalty", "water"],
		["OB poof", "ob"],
		["Rock bounce chain", "rock"],
		["Cart bounce", "cart"],
		["NPC bounce", "npc"],
		["Tree clear", "tree_clear"],
		["Tree fail deflect", "tree_fail"],
		["Green soft land", "green"],
		["Approach hole-out", "holed"],
		["Putt roll + cup drop", "putt"],
		["Dice tumble", "dice"],
	]
	var row := HFlowContainer.new()
	panel.add_child(row)
	for item in shots:
		var button := Button.new()
		button.text = str(item[0])
		var action := str(item[1])
		button.pressed.connect(func() -> void:
			_fire(action)
		)
		row.add_child(button)

	var replay := Button.new()
	replay.text = "Replay last"
	replay.pressed.connect(func() -> void:
		_fire(last_action)
	)
	panel.add_child(replay)

	var skip := Button.new()
	skip.text = "Skip current animation"
	skip.pressed.connect(func() -> void:
		animator.skip()
		status = "Skipped."
		_refresh_status()
	)
	panel.add_child(skip)

	var tune := Label.new()
	tune.text = "Live tunables (applied on next fire / replay)"
	panel.add_child(tune)

	slider_box = VBoxContainer.new()
	panel.add_child(slider_box)
	for key in config.playground_tunables():
		_add_slider(str(key))

	_refresh_status()


func _add_slider(key: String) -> void:
	var wrap := VBoxContainer.new()
	var label := Label.new()
	var value := float(config.nested(key, 0.2))
	label.text = "%s  %.3f" % [key, value]
	wrap.add_child(label)
	var slider := HSlider.new()
	slider.min_value = 0.02
	slider.max_value = 2.5 if key.begins_with("durations") or key.begins_with("ambient.water") else 36.0
	if key.begins_with("ambient.tree"):
		slider.max_value = 6.0
	slider.step = 0.01
	slider.value = value
	slider.custom_minimum_size = Vector2(280, 16)
	slider.value_changed.connect(func(next: float) -> void:
		config.set_nested(key, next)
		label.text = "%s  %.3f" % [key, next]
	)
	wrap.add_child(slider)
	slider_box.add_child(wrap)
	sliders[key] = slider


func _fire(action: String) -> void:
	last_action = action
	animator.art.reload_sheets()
	match action:
		"putt":
			animator.play_putt({
				"ok": true,
				"roll": 14,
				"from": 2,
				"to": 0,
				"holed": true,
			}, Vector2i(14, 4), ambient.pin_cell)
		"dice":
			animator.play_timeline([{
				"kind": "dice",
				"duration": config.duration("dice", 0.42),
				"dice_kind": "scatter",
				"faces": ["N", "blank", "E"],
			}], Vector2i(1, 3))
		"fairway", "hook", "slice", "rough", "sand", "water", "ob", "rock", "cart", "npc", "tree_clear", "tree_fail", "green", "holed":
			animator.play_shot(_canned(action), grid, weather, ambient.pin_cell)
		_:
			animator.play_effect(action, Vector2i(6, 3))
	status = "Playing %s." % action
	_refresh_status()


func _canned(action: String) -> Dictionary:
	var start := Vector2i(1, 3)
	var result := {
		"ok": true,
		"club": "driver",
		"start": start,
		"target": Vector2i(8, 3),
		"direction": Vector2i(1, 0),
		"shot_direction": Vector2i(1, 0),
		"shape": "straight",
		"shape_spaces": 0,
		"shape_dir": Vector2i.ZERO,
		"aim_point": Vector2i(8, 3),
		"path": [Vector2i(2, 3), Vector2i(3, 3), Vector2i(4, 3), Vector2i(5, 3), Vector2i(6, 3), Vector2i(7, 3), Vector2i(8, 3)],
		"tree_triggered": false,
		"first_tree": Vector2i(-1, -1),
		"tree_faces": [],
		"tree_hit": false,
		"tree_failed": false,
		"scatter_faces": ["blank", "E"],
		"scatter": {"dx": 1, "dy": 0},
		"scatter_origin": Vector2i(8, 3),
		"landing_before_rock": Vector2i(9, 3),
		"rock_bounces": [],
		"landing": Vector2i(9, 3),
		"approach_faces": [],
		"approach_distance": -1,
		"holed": false,
		"penalty": 0,
		"outcome": "lie",
		"ball": Vector2i(9, 3),
	}
	match action:
		"hook":
			result["club"] = "wood"
			result["shape"] = "hook"
			result["shape_spaces"] = 2
			result["shape_dir"] = Vector2i(0, -1)
			result["aim_point"] = Vector2i(8, 1)
			result["landing_before_rock"] = Vector2i(8, 1)
			result["landing"] = Vector2i(8, 1)
			result["ball"] = Vector2i(8, 1)
		"slice":
			result["club"] = "long_iron"
			result["shape"] = "slice"
			result["shape_spaces"] = 2
			result["shape_dir"] = Vector2i(0, 1)
			result["aim_point"] = Vector2i(8, 5)
			result["landing_before_rock"] = Vector2i(8, 5)
			result["landing"] = Vector2i(8, 5)
			result["ball"] = Vector2i(8, 5)
		"rough":
			result["club"] = "short_iron"
			result["landing_before_rock"] = Vector2i(3, 6)
			result["landing"] = Vector2i(3, 6)
			result["ball"] = Vector2i(3, 6)
		"sand":
			result["club"] = "wedge"
			result["landing_before_rock"] = Vector2i(10, 2)
			result["landing"] = Vector2i(10, 2)
			result["ball"] = Vector2i(10, 2)
		"water":
			result["landing_before_rock"] = Vector2i(13, 2)
			result["landing"] = Vector2i(13, 2)
			result["outcome"] = "ob"
			result["penalty"] = 1
			result["ball"] = start
		"ob":
			result["landing_before_rock"] = Vector2i(18, 3)
			result["landing"] = Vector2i(18, 3)
			result["outcome"] = "ob"
			result["penalty"] = 1
			result["ball"] = start
		"rock":
			result["landing_before_rock"] = Vector2i(12, 3)
			result["rock_bounces"] = [
				{"from": Vector2i(12, 3), "face": "E", "fallback": false, "to": Vector2i(15, 3)},
				{"from": Vector2i(15, 3), "face": "S", "fallback": false, "to": Vector2i(15, 6)},
			]
			result["landing"] = Vector2i(15, 6)
			result["ball"] = Vector2i(15, 6)
		"cart":
			result["landing_before_rock"] = Vector2i(6, 6)
			result["rock_bounces"] = [
				{"from": Vector2i(6, 6), "face": "N", "fallback": false, "to": Vector2i(6, 3)},
			]
			result["cart_bounce"] = true
			result["landing"] = Vector2i(6, 3)
			result["ball"] = Vector2i(6, 3)
		"npc":
			result["landing_before_rock"] = Vector2i(4, 6)
			result["rock_bounces"] = [
				{"from": Vector2i(4, 6), "face": "E", "fallback": false, "to": Vector2i(7, 6)},
			]
			result["npc_bounce"] = true
			result["landing"] = Vector2i(7, 6)
			result["ball"] = Vector2i(7, 6)
		"tree_clear":
			result["club"] = "wood"
			result["tree_triggered"] = true
			result["first_tree"] = Vector2i(6, 4)
			result["tree_faces"] = ["blank", "blank"]
			result["tree_hit"] = false
			result["scatter_origin"] = Vector2i(8, 3)
			result["landing_before_rock"] = Vector2i(9, 3)
			result["landing"] = Vector2i(9, 3)
		"tree_fail":
			result["club"] = "wood"
			result["tree_triggered"] = true
			result["first_tree"] = Vector2i(6, 4)
			result["tree_faces"] = ["hit"]
			result["tree_hit"] = true
			result["tree_failed"] = true
			result["scatter_origin"] = Vector2i(6, 4)
			result["landing_before_rock"] = Vector2i(5, 5)
			result["landing"] = Vector2i(5, 5)
			result["ball"] = Vector2i(5, 5)
		"green":
			result["club"] = "wedge"
			result["landing_before_rock"] = Vector2i(14, 4)
			result["landing"] = Vector2i(14, 4)
			result["approach_faces"] = [1, 0, 1]
			result["approach_distance"] = 1
			result["outcome"] = "green"
			result["ball"] = Vector2i(14, 4)
		"holed":
			result["club"] = "wedge"
			result["landing_before_rock"] = Vector2i(14, 4)
			result["landing"] = Vector2i(14, 4)
			result["approach_faces"] = [0, 0]
			result["approach_distance"] = 0
			result["outcome"] = "holed"
			result["holed"] = true
			result["ball"] = Vector2i(14, 4)
	return result


func _test_hole() -> HgGridMap:
	var rows := PackedStringArray([
		"BBBBBBBBBBBBBBBBBB",
		"BTTTTFFFFFSSWWWWBB",
		"BRRRRFFFFFSSWWWWBB",
		"BPFFFFFFFFFFKKKGBB",
		"BRRRRRTFFFFFKKGGBB",
		"BFFFFFTFFFFGGGGGBB",
		"BRRRRRRRRRRRRRRRBB",
		"BUUFFFFFFFFFFFFFBB",
		"BBBBBBBBBBBBBBBBBB",
	])
	var green := [Vector2i(15, 3), Vector2i(14, 4), Vector2i(15, 4), Vector2i(12, 5), Vector2i(13, 5), Vector2i(14, 5), Vector2i(15, 5)]
	var hole := HgGridMap.from_rows(rows, 4, green, [Vector2i(1, 3)], [Vector2i(1, 7)])
	hole.hole_name = "Animation Test Hole"
	hole.place_npc("cart_girl", Vector2i(4, 6))
	hole.place_cart(0, Vector2i(6, 6), Color(0.9, 0.25, 0.25))
	return hole


func _sync_layers() -> void:
	if water_layer != null:
		water_layer.setup(grid, MAP_ORIGIN, CELL, config)
		water_layer.set_reduce_motion(settings.reduce_motion)
	if overlay != null:
		overlay.queue_redraw()


func _refresh_status() -> void:
	if status_label != null:
		status_label.text = status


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


func _capture_and_quit() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if not animator.playing and not animator.completed:
		_fire("hook")
	for _i in range(18):
		await get_tree().process_frame
	var image := get_viewport().get_texture().get_image()
	image.save_png(OS.get_environment("HG_CAPTURE"))
	get_tree().quit()


func _capture_frames_and_quit() -> void:
	var folder := OS.get_environment("HG_CAPTURE_FRAMES")
	DirAccess.make_dir_recursive_absolute(folder)
	_fire("rock")
	for i in range(12):
		await get_tree().process_frame
		await get_tree().process_frame
		var image := get_viewport().get_texture().get_image()
		image.save_png("%s/frame_%02d.png" % [folder, i])
	get_tree().quit()
