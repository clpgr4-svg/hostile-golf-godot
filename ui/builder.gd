extends Control

## In-game hole and course editor. Editing rules live in HgMapBuilder.

const TERRAIN_COLORS := {
	"F": Color(0.28, 0.62, 0.28),
	"C": Color(0.42, 0.78, 0.38),
	"R": Color(0.62, 0.74, 0.48),
	"T": Color(0.08, 0.28, 0.12),
	"S": Color(0.82, 0.68, 0.28),
	"W": Color(0.18, 0.42, 0.78),
	"K": Color(0.45, 0.45, 0.45),
	"G": Color(0.08, 0.42, 0.16),
	"P": Color(0.95, 0.45, 0.7),
	"U": Color(0.62, 0.22, 0.82),
	"B": Color(0.05, 0.05, 0.05),
}

var hole: Dictionary = {}
var course: Dictionary = {}
var read_only: bool = false
var tool: String = "brush"
var terrain: String = "F"
var brush_size: int = 1
var cell_size: int = 14
var painting: bool = false
var rect_start: Vector2i = Vector2i(-1, -1)
var rect_end: Vector2i = Vector2i(-1, -1)
var undo_stack: Array = []
var redo_stack: Array = []
var underlay: Texture2D
var underlay_path: String = ""
var underlay_opacity: float = 0.45
var underlay_offset: Vector2 = Vector2.ZERO
var underlay_scale: float = 1.0

var canvas: Control
var status_label: Label
var warning_label: Label
var name_edit: LineEdit
var hole_spin: SpinBox
var par_spin: SpinBox
var width_spin: SpinBox
var height_spin: SpinBox
var brush_spin: SpinBox
var hole_box: OptionButton
var course_box: OptionButton
var course_name: LineEdit
var course_kind: OptionButton
var course_holes: ItemList
var opacity_slider: HSlider
var offset_x: SpinBox
var offset_y: SpinBox
var scale_spin: SpinBox
var file_dialog: FileDialog
var weather_mode: OptionButton
var weather_theme: OptionButton
var weather_spins: Dictionary = {}
var gen_mode: OptionButton
var gen_par: OptionButton
var gen_archetype: OptionButton
var gen_tier: OptionButton
var gen_theme: OptionButton
var gen_count: SpinBox
var gen_seed: LineEdit
var gen_badge: Label
var generated_result: Dictionary = {}


func _ready() -> void:
	_build_ui()
	if HgMapBuilder.pending_edit_path != "":
		_load_path(HgMapBuilder.pending_edit_path)
		HgMapBuilder.pending_edit_path = ""
	elif OS.get_environment("HG_BUILDER_DEMO") == "1":
		_load_demo()
	else:
		_new_hole()
	_refresh_lists()
	_refresh_form()
	_refresh_warnings()
	if OS.get_environment("HG_CAPTURE") != "":
		_capture_and_quit()


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.08, 0.12, 0.09)
	bg.set_anchors_preset(PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var root := HBoxContainer.new()
	root.set_anchors_preset(PRESET_FULL_RECT)
	root.offset_left = 10
	root.offset_top = 10
	root.offset_right = -10
	root.offset_bottom = -10
	root.add_theme_constant_override("separation", 12)
	add_child(root)

	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(left)

	var title := Label.new()
	title.text = "Map Builder"
	title.add_theme_font_size_override("font_size", 26)
	left.add_child(title)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(scroll)

	canvas = Control.new()
	canvas.set_script(load("res://ui/builder_canvas.gd"))
	canvas.host = self
	canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	scroll.add_child(canvas)

	status_label = Label.new()
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(status_label)

	var right_scroll := ScrollContainer.new()
	right_scroll.custom_minimum_size = Vector2(430, 820)
	right_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(right_scroll)

	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(410, 0)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 6)
	right_scroll.add_child(right)

	right.add_child(_button("Back to play menu", func() -> void:
		get_tree().change_scene_to_file("res://scenes/main.tscn")
	))

	hole_box = OptionButton.new()
	hole_box.item_selected.connect(_on_hole_selected)
	right.add_child(hole_box)
	right.add_child(_button("New hole", _new_hole))
	right.add_child(_button("Duplicate selected to edit", _duplicate_selected))

	width_spin = _spin(4, HgMapBuilder.MAX_WIDTH, 24, "Width ")
	height_spin = _spin(4, HgMapBuilder.MAX_HEIGHT, 16, "Height ")
	right.add_child(width_spin)
	right.add_child(height_spin)
	right.add_child(_button("Create grid", _create_grid))

	name_edit = LineEdit.new()
	name_edit.placeholder_text = "Hole name"
	name_edit.text_changed.connect(func(text: String) -> void:
		if read_only:
			return
		hole["name"] = text
		_refresh_warnings()
	)
	right.add_child(name_edit)
	hole_spin = _spin(1, 18, 1, "Hole ")
	par_spin = _spin(1, 8, 4, "Par ")
	hole_spin.value_changed.connect(func(value: float) -> void:
		if not read_only:
			hole["hole"] = int(value)
			_refresh_warnings()
	)
	par_spin.value_changed.connect(func(value: float) -> void:
		if not read_only:
			hole["par"] = int(value)
			_refresh_warnings()
	)
	right.add_child(hole_spin)
	right.add_child(par_spin)

	warning_label = Label.new()
	warning_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(warning_label)

	right.add_child(_label("Palette"))
	var palette := GridContainer.new()
	palette.columns = 2
	right.add_child(palette)
	for code in HgMapBuilder.TERRAIN:
		var button := Button.new()
		button.text = "%s  %s" % [code, HgMapBuilder.TERRAIN_NAMES[code]]
		button.pressed.connect(_choose_terrain.bind(code))
		palette.add_child(button)

	right.add_child(_label("NPC hazards"))
	right.add_child(_button("Paint NPC spawn zone", func() -> void:
		tool = "npc_zone"
		status_label.text = "Click squares to allow NPC spawns. Empty zone means anywhere valid."
	))
	right.add_child(_button("Clear NPC spawn zone", func() -> void:
		if read_only:
			status_label.text = "Official holes are read-only. Duplicate one to edit."
			return
		_push_undo()
		hole["npc_spawn_zone"] = []
		canvas.queue_redraw()
	))
	right.add_child(_button("Place Cart Girl for playtest", func() -> void:
		tool = "npc_cart"
		status_label.text = "Click a valid square to place the Cart Girl for playtest."
	))
	right.add_child(_button("Place Maintenance Guy for playtest", func() -> void:
		tool = "npc_maintenance"
		status_label.text = "Click a valid square to place the Maintenance Guy for playtest."
	))
	right.add_child(_button("Clear playtest NPCs", func() -> void:
		hole["playtest_npcs"] = []
		canvas.queue_redraw()
	))

	right.add_child(_label("Tools"))
	var tools := HBoxContainer.new()
	right.add_child(tools)
	for tool_name in ["brush", "fill", "rect", "eraser"]:
		var button := Button.new()
		button.text = tool_name.capitalize()
		button.pressed.connect(_choose_tool.bind(tool_name))
		tools.add_child(button)
	brush_spin = _spin(1, 9, 1, "Brush ")
	brush_spin.value_changed.connect(func(value: float) -> void:
		brush_size = int(value)
	)
	right.add_child(brush_spin)
	var zoom := _spin(8, 24, 14, "Zoom ")
	zoom.value_changed.connect(func(value: float) -> void:
		cell_size = int(value)
		_resize_canvas()
	)
	right.add_child(zoom)

	var edit_row := HBoxContainer.new()
	right.add_child(edit_row)
	edit_row.add_child(_button("Undo", _undo))
	edit_row.add_child(_button("Redo", _redo))

	right.add_child(_button("Save hole", _save_hole))
	right.add_child(_button("Playtest this hole", _playtest))
	right.add_child(_button("Delete custom hole", _delete_hole))

	right.add_child(_label("Underlay"))
	right.add_child(_button("Load background image", func() -> void:
		file_dialog.popup_centered()
	))
	right.add_child(_button("Clear background", _clear_underlay))
	opacity_slider = HSlider.new()
	opacity_slider.min_value = 0.05
	opacity_slider.max_value = 1.0
	opacity_slider.step = 0.05
	opacity_slider.value = underlay_opacity
	opacity_slider.value_changed.connect(func(value: float) -> void:
		underlay_opacity = value
		canvas.queue_redraw()
	)
	right.add_child(opacity_slider)
	offset_x = _spin(-2000, 2000, 0, "Offset X ")
	offset_y = _spin(-2000, 2000, 0, "Offset Y ")
	scale_spin = _spin(0.1, 8.0, 1.0, "Scale ")
	scale_spin.step = 0.05
	offset_x.value_changed.connect(func(value: float) -> void:
		underlay_offset.x = value
		canvas.queue_redraw()
	)
	offset_y.value_changed.connect(func(value: float) -> void:
		underlay_offset.y = value
		canvas.queue_redraw()
	)
	scale_spin.value_changed.connect(func(value: float) -> void:
		underlay_scale = value
		canvas.queue_redraw()
	)
	right.add_child(offset_x)
	right.add_child(offset_y)
	right.add_child(scale_spin)

	right.add_child(_label("Maps and courses"))
	course_box = OptionButton.new()
	course_box.item_selected.connect(_on_course_selected)
	right.add_child(course_box)
	course_name = LineEdit.new()
	course_name.placeholder_text = "Map or course name"
	right.add_child(course_name)
	course_kind = OptionButton.new()
	course_kind.add_item("Map (usually 6 holes)")
	course_kind.add_item("Course (usually 18 holes)")
	right.add_child(course_kind)
	right.add_child(_button("New map", func() -> void: _new_course("map")))
	right.add_child(_button("New course", func() -> void: _new_course("course")))
	right.add_child(_button("Add current hole", _add_hole_to_course))
	right.add_child(_button("Remove selected course hole", _remove_course_hole))
	course_holes = ItemList.new()
	course_holes.custom_minimum_size = Vector2(0, 110)
	right.add_child(course_holes)
	right.add_child(_button("Save map/course", _save_course))
	right.add_child(_button("Delete map/course", _delete_course))

	right.add_child(_label("Course weather"))
	weather_mode = OptionButton.new()
	weather_mode.add_item("Deck")
	weather_mode.add_item("Independent")
	right.add_child(weather_mode)
	weather_theme = OptionButton.new()
	for theme_name in ["Custom", "Parkland", "Wetlands", "Dunes", "Quarry", "Monsters"]:
		weather_theme.add_item(theme_name)
	weather_theme.item_selected.connect(_on_weather_theme)
	right.add_child(weather_theme)
	for key in ["calm", "north", "south", "west", "east"]:
		var spin := _spin(0, 12, 1 if key != "calm" else 4, key.capitalize() + " ")
		weather_spins[key] = spin
		right.add_child(spin)

	right.add_child(_label("Generator"))
	gen_mode = OptionButton.new()
	for mode_name in ["Single Hole", "9-Hole Course", "18-Hole Course", "Custom Hole Count"]:
		gen_mode.add_item(mode_name)
	right.add_child(gen_mode)
	gen_count = _spin(1, 36, 9, "Holes ")
	right.add_child(gen_count)
	gen_par = OptionButton.new()
	for par_name in ["Par Auto", "Par 3", "Par 4", "Par 5"]:
		gen_par.add_item(par_name)
	right.add_child(gen_par)
	gen_archetype = OptionButton.new()
	for shape_name in ["Archetype Auto", "Straight", "Dogleg Left", "Dogleg Right", "Double Dogleg", "Island Green", "Risk-Reward Cape"]:
		gen_archetype.add_item(shape_name)
	right.add_child(gen_archetype)
	gen_tier = OptionButton.new()
	for tier_name in ["Q-Skull", "Tier 2", "Tier 3", "Tier 4", "The Monsters"]:
		gen_tier.add_item(tier_name)
	gen_tier.select(2)
	right.add_child(gen_tier)
	gen_theme = OptionButton.new()
	for theme_name in ["Parkland", "Wetlands", "Dunes", "Quarry", "Monsters"]:
		gen_theme.add_item(theme_name)
	right.add_child(gen_theme)
	gen_seed = LineEdit.new()
	gen_seed.placeholder_text = "HG1-9-T3P-7K9Q2XM4"
	right.add_child(gen_seed)
	right.add_child(_button("Randomize seed", _randomize_seed))
	right.add_child(_button("Copy seed", _copy_seed))
	right.add_child(_button("Generate", _generate_course))
	right.add_child(_button("Reroll this hole", _reroll_hole))
	gen_badge = _label("QC: not run")
	right.add_child(gen_badge)

	file_dialog = FileDialog.new()
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	file_dialog.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp ; Images"])
	file_dialog.file_selected.connect(_load_underlay)
	add_child(file_dialog)


func _button(text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.pressed.connect(callback)
	return button


func _label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	return label


func _spin(minimum: float, maximum: float, value: float, prefix: String) -> SpinBox:
	var spin := SpinBox.new()
	spin.min_value = minimum
	spin.max_value = maximum
	spin.value = value
	spin.prefix = prefix
	return spin


func _choose_terrain(code: String) -> void:
	terrain = code
	if tool == "eraser":
		tool = "brush"
	status_label.text = "Painting %s." % HgMapBuilder.TERRAIN_NAMES[code]


func _choose_tool(tool_name: String) -> void:
	tool = tool_name
	status_label.text = "Tool: %s." % tool_name


func _new_hole() -> void:
	read_only = false
	hole = HgMapBuilder.blank_hole(int(width_spin.value) if width_spin != null else 24, int(height_spin.value) if height_spin != null else 16)
	_clear_history()
	_refresh_form()
	_refresh_warnings()
	_resize_canvas()
	status_label.text = "New hole. Paint a pink tee and a green before playtest."


func _create_grid() -> void:
	if read_only:
		status_label.text = "Official holes are read-only. Duplicate one to edit."
		return
	_push_undo()
	var rebuilt := HgMapBuilder.blank_hole(int(width_spin.value), int(height_spin.value))
	rebuilt["id"] = hole.get("id", rebuilt["id"])
	rebuilt["name"] = hole.get("name", rebuilt["name"])
	rebuilt["par"] = hole.get("par", 4)
	rebuilt["hole"] = hole.get("hole", 1)
	hole = rebuilt
	_refresh_form()
	_refresh_warnings()
	_resize_canvas()


func _load_demo() -> void:
	read_only = false
	hole = HgMapBuilder.blank_hole(28, 16, "R")
	hole["name"] = "Trace Hole"
	hole["par"] = 4
	hole["hole"] = 1
	HgMapBuilder.paint_rect(hole, Vector2i(2, 6), Vector2i(20, 9), "F")
	HgMapBuilder.paint_rect(hole, Vector2i(21, 5), Vector2i(25, 10), "G")
	HgMapBuilder.set_cell(hole, Vector2i(3, 7), "P")
	HgMapBuilder.set_cell(hole, Vector2i(3, 8), "U")
	HgMapBuilder.paint_rect(hole, Vector2i(10, 4), Vector2i(12, 5), "S")
	HgMapBuilder.paint_rect(hole, Vector2i(14, 10), Vector2i(17, 12), "W")
	HgMapBuilder.set_cell(hole, Vector2i(8, 5), "T")
	HgMapBuilder.set_cell(hole, Vector2i(9, 11), "T")
	HgMapBuilder.paint_rect(hole, Vector2i(0, 0), Vector2i(27, 0), "B")
	HgMapBuilder.paint_rect(hole, Vector2i(0, 15), Vector2i(27, 15), "B")
	_clear_history()
	_resize_canvas()
	status_label.text = "Demo hole ready for tracing and playtest."


func _load_path(path: String) -> void:
	var loaded := HgMapBuilder.load_hole_file(path)
	if loaded.is_empty():
		_new_hole()
		status_label.text = "Could not load that hole."
		return
	hole = loaded
	read_only = path.begins_with("res://")
	_restore_underlay()
	_clear_history()
	_refresh_form()
	_refresh_warnings()
	_resize_canvas()
	status_label.text = "Loaded %s%s." % [hole.get("name", ""), " (read-only)" if read_only else ""]


func _on_hole_selected(index: int) -> void:
	if index < 0:
		return
	var path := str(hole_box.get_item_metadata(index))
	if path != "":
		_load_path(path)


func _duplicate_selected() -> void:
	var source := hole
	if hole_box.selected >= 0:
		var path := str(hole_box.get_item_metadata(hole_box.selected))
		var loaded := HgMapBuilder.load_hole_file(path)
		if not loaded.is_empty():
			source = loaded
	hole = HgMapBuilder.duplicate_hole(source)
	read_only = false
	_clear_history()
	if not HgMapBuilder.save_custom_hole(hole):
		status_label.text = "Could not save the duplicate."
		return
	_refresh_lists()
	_refresh_form()
	_refresh_warnings()
	_resize_canvas()
	status_label.text = "Duplicated to an editable custom hole."


func _save_hole() -> void:
	if read_only:
		status_label.text = "Official holes are read-only. Duplicate one to edit."
		return
	_store_underlay()
	hole["name"] = name_edit.text
	hole["hole"] = int(hole_spin.value)
	hole["par"] = int(par_spin.value)
	var check := HgMapBuilder.validate_hole(hole)
	hole = check["hole"]
	if not HgMapBuilder.save_custom_hole(hole):
		status_label.text = "Could not save the hole."
		return
	_refresh_lists()
	_refresh_warnings()
	status_label.text = "Saved %s." % hole.get("name", "")


func _delete_hole() -> void:
	if read_only or not bool(hole.get("custom", true)):
		status_label.text = "Only custom holes can be deleted."
		return
	HgMapBuilder.delete_custom_hole(str(hole.get("id", "")))
	_refresh_lists()
	_new_hole()
	status_label.text = "Deleted custom hole."


func _playtest() -> void:
	var check := HgMapBuilder.validate_hole(hole)
	if not check["ok"]:
		status_label.text = "Playtest needs a valid hole.\n" + "\n".join(check["errors"])
		_refresh_warnings()
		return
	var path := HgMapBuilder.OFFICIAL_HOLE_PATH if read_only else HgMapBuilder.custom_hole_path(str(hole.get("id", "")))
	if not read_only:
		_save_hole()
		path = HgMapBuilder.custom_hole_path(str(hole.get("id", "")))
	HgMapBuilder.pending_play_path = path
	HgMapBuilder.pending_npcs = hole.get("playtest_npcs", []).duplicate(true)
	get_tree().change_scene_to_file("res://scenes/main.tscn")


func draw_canvas(target: Control) -> void:
	target.draw_rect(Rect2(Vector2.ZERO, target.size), Color(0.05, 0.07, 0.06))
	if underlay != null:
		var image_size := underlay.get_size() * underlay_scale
		target.draw_texture_rect(underlay, Rect2(underlay_offset, image_size), false, Color(1, 1, 1, underlay_opacity))
	var width := int(hole.get("width", 0))
	var height := int(hole.get("height", 0))
	var terrain_alpha := 0.72 if underlay != null else 1.0
	for y in range(height):
		for x in range(width):
			var color: Color = TERRAIN_COLORS.get(HgMapBuilder.terrain_at(hole, Vector2i(x, y)), Color(0.2, 0.2, 0.2))
			color.a = terrain_alpha
			target.draw_rect(Rect2(Vector2(x * cell_size, y * cell_size), Vector2(cell_size - 1, cell_size - 1)), color)
	for zone in hole.get("npc_spawn_zone", []):
		var zone_cell := Vector2i(int(zone[0]), int(zone[1]))
		var zone_rect := Rect2(Vector2(zone_cell.x * cell_size, zone_cell.y * cell_size), Vector2(cell_size - 1, cell_size - 1))
		target.draw_rect(zone_rect, Color(0.3, 0.85, 0.95, 0.35))
	for npc in hole.get("playtest_npcs", []):
		var npc_cell := Vector2i(int(npc.get("x", 0)), int(npc.get("y", 0)))
		var npc_rect := Rect2(Vector2(npc_cell.x * cell_size, npc_cell.y * cell_size), Vector2(cell_size - 1, cell_size - 1))
		target.draw_rect(npc_rect, Color(0.55, 0.55, 0.58))
		target.draw_string(ThemeDB.fallback_font, npc_rect.position + Vector2(2, 11), HgNpcHazards.marker(str(npc.get("kind", ""))), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.05, 0.05, 0.05))
	if tool == "rect" and rect_start.x >= 0 and rect_end.x >= 0:
		var min_x := mini(rect_start.x, rect_end.x)
		var min_y := mini(rect_start.y, rect_end.y)
		var max_x := maxi(rect_start.x, rect_end.x)
		var max_y := maxi(rect_start.y, rect_end.y)
		var rect := Rect2(Vector2(min_x * cell_size, min_y * cell_size), Vector2((max_x - min_x + 1) * cell_size, (max_y - min_y + 1) * cell_size))
		target.draw_rect(rect, Color(1, 1, 1, 0.8), false, 2.0)


func canvas_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var cell := _cell_at(event.position)
		if event.pressed:
			_begin_stroke(cell)
		else:
			_end_stroke(cell)
	elif event is InputEventMouseMotion and painting:
		var cell := _cell_at(event.position)
		if tool == "rect":
			rect_end = cell
			canvas.queue_redraw()
		elif tool == "brush" or tool == "eraser" or tool == "npc_zone":
			_apply_brush(cell)


func _begin_stroke(cell: Vector2i) -> void:
	if tool == "npc_cart" or tool == "npc_maintenance":
		_place_playtest_npc(cell, "cart_girl" if tool == "npc_cart" else "maintenance")
		return
	if tool == "npc_zone":
		if read_only:
			status_label.text = "Official holes are read-only. Duplicate one to edit."
			return
		_push_undo()
		_toggle_spawn_zone(cell)
		painting = true
		canvas.queue_redraw()
		return
	if read_only:
		status_label.text = "Official holes are read-only. Duplicate one to edit."
		return
	if cell.x < 0:
		return
	painting = true
	_push_undo()
	if tool == "fill":
		var blocked := _tree_paint_blocked(cell)
		HgMapBuilder.flood_fill(hole, cell, _paint_terrain())
		painting = false
		_after_edit()
		if blocked:
			status_label.text = "Trees can only be placed on rough."
	elif tool == "rect":
		rect_start = cell
		rect_end = cell
		canvas.queue_redraw()
	else:
		_apply_brush(cell)


func _end_stroke(cell: Vector2i) -> void:
	if not painting:
		return
	painting = false
	if tool == "rect" and rect_start.x >= 0:
		var end_cell := cell if cell.x >= 0 else rect_end
		var blocked := _paint_terrain() == "T" and (_tree_paint_blocked(rect_start) or _tree_paint_blocked(end_cell))
		HgMapBuilder.paint_rect(hole, rect_start, end_cell, _paint_terrain())
		rect_start = Vector2i(-1, -1)
		rect_end = Vector2i(-1, -1)
		_after_edit()
		if blocked:
			status_label.text = "Trees can only be placed on rough."


func _apply_brush(cell: Vector2i) -> void:
	if cell.x < 0:
		return
	if tool == "npc_zone":
		_toggle_spawn_zone(cell)
		canvas.queue_redraw()
		return
	var blocked := _tree_paint_blocked(cell)
	HgMapBuilder.paint_brush(hole, cell, _paint_terrain(), brush_size)
	_after_edit()
	if blocked:
		status_label.text = "Trees can only be placed on rough."


func _paint_terrain() -> String:
	return "R" if tool == "eraser" else terrain


func _tree_paint_blocked(cell: Vector2i) -> bool:
	if cell.x < 0 or _paint_terrain() != "T":
		return false
	var current := HgMapBuilder.terrain_at(hole, cell)
	return current != "R" and current != "T"


func _cell_at(pos: Vector2) -> Vector2i:
	var cell := Vector2i(int(floor(pos.x / cell_size)), int(floor(pos.y / cell_size)))
	if cell.x < 0 or cell.y < 0 or cell.x >= int(hole.get("width", 0)) or cell.y >= int(hole.get("height", 0)):
		return Vector2i(-1, -1)
	return cell


func _after_edit() -> void:
	canvas.queue_redraw()
	_refresh_warnings()


func _push_undo() -> void:
	undo_stack.append(HgMapBuilder.snapshot(hole))
	if undo_stack.size() > 80:
		undo_stack.pop_front()
	redo_stack.clear()


func _undo() -> void:
	if read_only or undo_stack.is_empty():
		return
	redo_stack.append(HgMapBuilder.snapshot(hole))
	hole = undo_stack.pop_back()
	_refresh_form()
	_after_edit()


func _redo() -> void:
	if read_only or redo_stack.is_empty():
		return
	undo_stack.append(HgMapBuilder.snapshot(hole))
	hole = redo_stack.pop_back()
	_refresh_form()
	_after_edit()


func _clear_history() -> void:
	undo_stack.clear()
	redo_stack.clear()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.ctrl_pressed:
		if event.keycode == KEY_Z:
			_undo()
		elif event.keycode == KEY_Y:
			_redo()


func _refresh_form() -> void:
	if name_edit == null or hole.is_empty():
		return
	name_edit.text = str(hole.get("name", ""))
	hole_spin.set_value_no_signal(int(hole.get("hole", 1)))
	par_spin.set_value_no_signal(int(hole.get("par", 4)))
	width_spin.set_value_no_signal(int(hole.get("width", 24)))
	height_spin.set_value_no_signal(int(hole.get("height", 16)))
	name_edit.editable = not read_only


func _refresh_warnings() -> void:
	if warning_label == null or hole.is_empty():
		return
	var check := HgMapBuilder.validate_hole(hole)
	var lines: Array = []
	if check["ok"]:
		lines.append("Hole is playable.")
	else:
		lines.append("Needs attention:")
		lines.append_array(check["errors"])
	if not check["warnings"].is_empty():
		lines.append("Warnings:")
		lines.append_array(check["warnings"])
	if read_only:
		lines.append("Official Origin data is read-only.")
	warning_label.text = "\n".join(lines)


func _refresh_lists() -> void:
	if hole_box == null:
		return
	hole_box.clear()
	for item in HgMapBuilder.list_play_holes():
		var mark := "  [official]" if item.get("official", false) else "  [custom]"
		hole_box.add_item("%s%s" % [item.get("name", ""), mark])
		hole_box.set_item_metadata(hole_box.item_count - 1, str(item.get("path", "")))
	var current_id := str(hole.get("id", ""))
	var listed := false
	for item in HgMapBuilder.list_play_holes():
		if str(item.get("id", "")) == current_id:
			listed = true
			break
	if not listed and current_id != "":
		hole_box.add_item("%s  [unsaved]" % hole.get("name", "Untitled Hole"))
		hole_box.set_item_metadata(hole_box.item_count - 1, "")
		hole_box.select(hole_box.item_count - 1)
	course_box.clear()
	course_box.add_item("Maps and courses")
	for item in HgMapBuilder.load_courses():
		var holes_by_id := HgMapBuilder.holes_by_id()
		var par_total := HgMapBuilder.course_par_total(item, holes_by_id)
		course_box.add_item("%s  %s  %d holes  par %d" % [item.get("name", ""), item.get("kind", "map"), item.get("holes", []).size(), par_total])
		course_box.set_item_metadata(course_box.item_count - 1, str(item.get("id", "")))
	_refresh_course_holes()


func _new_course(kind: String) -> void:
	course = HgMapBuilder.blank_course(kind)
	course_name.text = str(course["name"])
	course_kind.select(1 if kind == "course" else 0)
	_load_weather_form()
	_refresh_course_holes()
	status_label.text = "New %s. Add holes, then save." % kind


func _on_course_selected(index: int) -> void:
	if index <= 0:
		return
	var course_id := str(course_box.get_item_metadata(index))
	for item in HgMapBuilder.load_courses():
		if str(item.get("id", "")) == course_id:
			course = item
			course_name.text = str(course.get("name", ""))
			course_kind.select(1 if str(course.get("kind", "")) == "course" else 0)
			_load_weather_form()
			_refresh_course_holes()
			return


func _add_hole_to_course() -> void:
	if course.is_empty():
		_new_course("map")
	if read_only:
		status_label.text = "Duplicate the official hole before adding it to a custom map."
		return
	_save_hole()
	var holes: Array = course.get("holes", [])
	holes.append(str(hole.get("id", "")))
	course["holes"] = holes
	_refresh_course_holes()


func _remove_course_hole() -> void:
	if course.is_empty():
		return
	var selected := course_holes.get_selected_items()
	if selected.is_empty():
		return
	var holes: Array = course.get("holes", [])
	holes.remove_at(selected[0])
	course["holes"] = holes
	_refresh_course_holes()


func _refresh_course_holes() -> void:
	if course_holes == null:
		return
	course_holes.clear()
	if course.is_empty():
		return
	var holes_by_id := HgMapBuilder.holes_by_id()
	var index := 1
	for hole_id in course.get("holes", []):
		var label := str(hole_id)
		if holes_by_id.has(str(hole_id)):
			var item: Dictionary = holes_by_id[str(hole_id)]
			label = "%d. %s  par %d" % [index, item.get("name", hole_id), int(item.get("par", 0))]
		course_holes.add_item(label)
		index += 1
	var check := HgMapBuilder.validate_course(course, holes_by_id)
	status_label.text = "%s par %d. %s" % [
		course.get("name", "Map"),
		int(check.get("par_total", 0)),
		"Ready." if check["ok"] else " ".join(check["errors"]),
	]


func _save_course() -> void:
	if course.is_empty():
		_new_course("map")
	course["name"] = course_name.text
	course["kind"] = "course" if course_kind.selected == 1 else "map"
	course["weather_profile"] = _weather_from_form()
	var check := HgMapBuilder.validate_course(course, HgMapBuilder.holes_by_id())
	if not HgMapBuilder.upsert_course(course):
		status_label.text = "Could not save the map or course."
		return
	_refresh_lists()
	status_label.text = "Saved %s, par %d." % [course.get("name", ""), int(check.get("par_total", 0))]


func _delete_course() -> void:
	if course.is_empty():
		return
	HgMapBuilder.delete_course(str(course.get("id", "")))
	course = {}
	_refresh_lists()
	status_label.text = "Deleted map or course."


func _on_weather_theme(index: int) -> void:
	if index <= 0:
		return
	var themes := ["", "parkland", "wetlands", "dunes", "quarry", "monsters"]
	var profile := HgMapBuilder.theme_weather_profile(str(themes[index]))
	_apply_weather_profile(profile)


func _load_weather_form() -> void:
	if weather_mode == null:
		return
	var profile := HgMapBuilder.normalize_weather_profile(course.get("weather_profile", HgMapBuilder.default_weather_profile()))
	_apply_weather_profile(profile)


func _apply_weather_profile(profile: Dictionary) -> void:
	weather_mode.select(1 if str(profile.get("mode", "deck")) == "independent" else 0)
	var theme := str(profile.get("theme", ""))
	var themes := ["", "parkland", "wetlands", "dunes", "quarry", "monsters"]
	var theme_index := themes.find(theme)
	weather_theme.select(theme_index if theme_index >= 0 else 0)
	var counts := {"calm": 0, "north": 0, "south": 0, "west": 0, "east": 0}
	if str(profile.get("mode", "deck")) == "independent":
		var table: Dictionary = profile.get("independent", {})
		for key in counts.keys():
			counts[key] = int(round(float(table.get(key, 0.0)) * 8.0))
	else:
		for card in profile.get("deck", []):
			if counts.has(str(card)):
				counts[str(card)] = int(counts[str(card)]) + 1
	for key in weather_spins.keys():
		weather_spins[key].set_value_no_signal(int(counts.get(key, 0)))


func _weather_from_form() -> Dictionary:
	var profile := HgMapBuilder.default_weather_profile()
	profile["mode"] = "independent" if weather_mode != null and weather_mode.selected == 1 else "deck"
	var themes := ["", "parkland", "wetlands", "dunes", "quarry", "monsters"]
	if weather_theme != null and weather_theme.selected >= 0 and weather_theme.selected < themes.size():
		profile["theme"] = str(themes[weather_theme.selected])
	var deck: Array = []
	var independent := {}
	var total := 0
	for key in ["calm", "north", "south", "west", "east"]:
		var count := int(weather_spins[key].value) if weather_spins.has(key) else 0
		total += count
		independent[key] = float(count)
		for _i in range(count):
			deck.append(key)
	if deck.is_empty():
		deck = ["calm"]
		total = 1
		independent["calm"] = 1.0
	profile["deck"] = deck
	for key in independent.keys():
		independent[key] = float(independent[key]) / float(total)
	profile["independent"] = independent
	return HgMapBuilder.normalize_weather_profile(profile)


func _load_underlay(path: String) -> void:
	var image := Image.new()
	var err := image.load(path)
	if err != OK:
		status_label.text = "Could not load that image."
		return
	underlay = ImageTexture.create_from_image(image)
	underlay_path = path
	canvas.queue_redraw()
	status_label.text = "Background loaded. Adjust opacity, offset, and scale to line up the grid."


func _clear_underlay() -> void:
	underlay = null
	underlay_path = ""
	canvas.queue_redraw()


func _store_underlay() -> void:
	if underlay_path == "":
		hole.erase("builder_underlay")
		return
	hole["builder_underlay"] = {
		"path": underlay_path,
		"opacity": underlay_opacity,
		"offset_x": underlay_offset.x,
		"offset_y": underlay_offset.y,
		"scale": underlay_scale,
	}


func _restore_underlay() -> void:
	_clear_underlay()
	var data: Dictionary = hole.get("builder_underlay", {})
	if data.is_empty():
		return
	underlay_opacity = float(data.get("opacity", 0.45))
	underlay_offset = Vector2(float(data.get("offset_x", 0.0)), float(data.get("offset_y", 0.0)))
	underlay_scale = float(data.get("scale", 1.0))
	if opacity_slider != null:
		opacity_slider.set_value_no_signal(underlay_opacity)
		offset_x.set_value_no_signal(underlay_offset.x)
		offset_y.set_value_no_signal(underlay_offset.y)
		scale_spin.set_value_no_signal(underlay_scale)
	var path := str(data.get("path", ""))
	if path != "":
		_load_underlay(path)


func _resize_canvas() -> void:
	if canvas == null:
		return
	canvas.custom_minimum_size = Vector2(int(hole.get("width", 1)) * cell_size + 2, int(hole.get("height", 1)) * cell_size + 2)
	canvas.queue_redraw()


func _toggle_spawn_zone(cell: Vector2i) -> void:
	if cell.x < 0:
		return
	var zone: Array = hole.get("npc_spawn_zone", [])
	var kept: Array = []
	var found := false
	for item in zone:
		var zone_cell := Vector2i(int(item[0]), int(item[1]))
		if zone_cell == cell:
			found = true
			continue
		kept.append([zone_cell.x, zone_cell.y])
	if not found:
		kept.append([cell.x, cell.y])
	hole["npc_spawn_zone"] = kept


func _place_playtest_npc(cell: Vector2i, kind: String) -> void:
	if read_only:
		status_label.text = "Official holes are read-only. Duplicate one to edit."
		return
	if cell.x < 0:
		return
	var grid := HgMapBuilder.hole_to_grid(hole)
	grid.npc_spawn_zone = []
	for item in hole.get("playtest_npcs", []):
		grid.place_npc(str(item.get("kind", "cart_girl")), Vector2i(int(item.get("x", 0)), int(item.get("y", 0))))
	if not HgNpcHazards.valid_spawn(grid, cell, []):
		status_label.text = "NPCs need a fairway, rough, or cart-path rock square that is free."
		return
	_push_undo()
	var kept: Array = []
	for item in hole.get("playtest_npcs", []):
		if Vector2i(int(item.get("x", 0)), int(item.get("y", 0))) != cell:
			kept.append(item)
	kept.append({"kind": kind, "x": cell.x, "y": cell.y})
	hole["playtest_npcs"] = kept
	status_label.text = "%s placed for playtest." % HgNpcHazards.label(kind)
	canvas.queue_redraw()


func _capture_and_quit() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	var image := get_viewport().get_texture().get_image()
	image.save_png(OS.get_environment("HG_CAPTURE"))
	get_tree().quit()


func _generator_options() -> Dictionary:
	var scopes := ["hole", "9", "18", "custom"]
	var scope := str(scopes[gen_mode.selected]) if gen_mode != null else "9"
	var hole_count := 1
	if scope == "9":
		hole_count = 9
	elif scope == "18":
		hole_count = 18
	elif scope == "custom":
		hole_count = int(gen_count.value)
		scope = str(hole_count)
	var themes := ["parkland", "wetlands", "dunes", "quarry", "monsters"]
	var archetypes := ["auto", "straight", "dogleg_left", "dogleg_right", "double_dogleg", "island", "cape"]
	var par := 0
	if gen_par != null and gen_par.selected > 0:
		par = gen_par.selected + 2
	var seed_text := gen_seed.text.strip_edges() if gen_seed != null else ""
	return {
		"seed": seed_text,
		"scope": scope,
		"hole_count": hole_count,
		"tier": (gen_tier.selected + 1) if gen_tier != null else 3,
		"theme": str(themes[gen_theme.selected]) if gen_theme != null else "parkland",
		"par": par,
		"archetype": str(archetypes[gen_archetype.selected]) if gen_archetype != null else "auto",
		"qc": true,
		"sims": 2,
		"name": "Generated Course",
	}


func _randomize_seed() -> void:
	var options := _generator_options()
	var master := HgCourseSeed.random_master()
	gen_seed.text = HgCourseSeed.format_seed(str(options.get("scope", "9")), int(options.get("tier", 3)), str(options.get("theme", "parkland")), master)


func _copy_seed() -> void:
	if gen_seed != null and gen_seed.text.strip_edges() != "":
		DisplayServer.clipboard_set(gen_seed.text.strip_edges())
		status_label.text = "Copied seed %s." % gen_seed.text.strip_edges()


func _generate_course() -> void:
	var options := _generator_options()
	if str(options.get("seed", "")) == "":
		_randomize_seed()
		options = _generator_options()
	status_label.text = "Generating %s..." % options.get("seed", "")
	generated_result = HgCourseGenerator.generate(options)
	if not generated_result.get("ok", false):
		status_label.text = str(generated_result.get("error", "Generation failed."))
		return
	gen_seed.text = str(generated_result.get("seed", ""))
	_show_generated_result()


func _reroll_hole() -> void:
	if generated_result.is_empty():
		status_label.text = "Generate a course before rerolling a hole."
		return
	_push_undo()
	var hole_index := int(hole.get("hole", 1))
	generated_result = HgCourseGenerator.reroll_hole(generated_result, hole_index, _generator_options())
	if not generated_result.get("ok", false):
		status_label.text = str(generated_result.get("error", "Reroll failed."))
		return
	_show_generated_result()


func _show_generated_result() -> void:
	var holes: Array = generated_result.get("holes", [])
	if holes.is_empty():
		return
	var board: Dictionary = generated_result.get("board", {})
	if holes.size() == 1:
		hole = holes[0]
	else:
		hole = HgMapBuilder.normalize_hole({
			"id": str(generated_result.get("course", {}).get("id", "generated_board")),
			"name": str(generated_result.get("course", {}).get("name", "Generated Course")),
			"hole": 1,
			"par": int(holes[0].get("par", 4)),
			"width": int(board.get("width", 24)),
			"height": int(board.get("height", 16)),
			"rows": board.get("rows", []),
			"hole_owner": board.get("hole_owner", []),
			"active_hole": 1,
			"custom": true,
		})
	course = generated_result.get("course", {})
	course_name.text = str(course.get("name", ""))
	course_kind.select(1 if str(course.get("kind", "")) == "course" else 0)
	_apply_weather_profile(HgMapBuilder.normalize_weather_profile(course.get("weather_profile", {})))
	read_only = false
	_refresh_form()
	_refresh_warnings()
	_resize_canvas()
	var badge := "QC: generated"
	if holes[0].has("qc"):
		badge = str(holes[0].get("qc", {}).get("summary", badge))
	gen_badge.text = badge
	status_label.text = "Generated %s, par %d. Save writes a normal course." % [generated_result.get("seed", ""), int(generated_result.get("par_total", 0))]
	if not HgCourseGenerator.save_result(generated_result):
		status_label.text = "Generated the course, but saving failed."
	_refresh_lists()
