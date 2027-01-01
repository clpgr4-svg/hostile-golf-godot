extends Control

## Player creator screen. Validation and stat derivation live in HgPlayerCreator.

var tier_id: String = ""
var ability: String = "closer"
var stars: Dictionary = HgPlayerCreator.blank_stars(1)
var edit_id: String = ""
var star_spins: Dictionary = {}

var name_edit: LineEdit
var tier_box: OptionButton
var ability_box: OptionButton
var budget_label: Label
var error_label: Label
var preview: RichTextLabel
var save_button: Button
var custom_box: OptionButton


func _ready() -> void:
	stars = HgPlayerCreator.blank_stars(1)
	_build_ui()
	if HgPlayerCreator.pending_edit_id != "":
		_load_custom(HgPlayerCreator.pending_edit_id)
		HgPlayerCreator.pending_edit_id = ""
	elif OS.get_environment("HG_CREATOR_DEMO") == "1":
		_apply_demo()
	_refresh()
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
	root.offset_left = 16
	root.offset_top = 12
	root.offset_right = -16
	root.offset_bottom = -12
	root.add_theme_constant_override("separation", 18)
	add_child(root)

	var left_scroll := ScrollContainer.new()
	left_scroll.custom_minimum_size = Vector2(760, 820)
	left_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(left_scroll)

	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(740, 0)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 8)
	left_scroll.add_child(left)

	var title := Label.new()
	title.text = "Player Creator"
	title.add_theme_font_size_override("font_size", 28)
	left.add_child(title)

	var back := Button.new()
	back.text = "Back to golfer select"
	back.custom_minimum_size = Vector2(720, 36)
	back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	back.pressed.connect(func() -> void:
		get_tree().change_scene_to_file("res://scenes/main.tscn")
	)
	left.add_child(back)

	tier_box = OptionButton.new()
	tier_box.add_item("Choose a tier", 0)
	var tier_index := 1
	for tier in HgPlayerCreator.TIERS:
		tier_box.add_item("%s  %s  %d-%d stars" % [tier["label"], tier["name"], tier["min"], tier["max"]], tier_index)
		tier_index += 1
	tier_box.item_selected.connect(_on_tier_selected)
	tier_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_child(tier_box)

	name_edit = LineEdit.new()
	name_edit.placeholder_text = "Golfer name"
	name_edit.text_changed.connect(func(_text: String) -> void: _refresh())
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_child(name_edit)

	ability_box = OptionButton.new()
	var ability_ids: Array = HgPlayerCreator.ABILITIES.keys()
	ability_ids.sort()
	for ability_id in ability_ids:
		ability_box.add_item(HgPlayerCreator.ABILITIES[ability_id]["name"])
		ability_box.set_item_metadata(ability_box.item_count - 1, ability_id)
	ability_box.item_selected.connect(func(index: int) -> void:
		ability = str(ability_box.get_item_metadata(index))
		_refresh()
	)
	ability_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_child(ability_box)
	_select_ability("closer")

	budget_label = Label.new()
	budget_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(budget_label)

	var grid := GridContainer.new()
	grid.columns = 5
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 6)
	left.add_child(grid)
	grid.add_child(_header("Club"))
	for skill in HgPlayerCreator.SKILLS:
		grid.add_child(_header(HgPlayerCreator.SKILL_LABELS[skill]))
	for club_id in HgPlayerCreator.CLUBS:
		var club_label := Label.new()
		club_label.text = HgPlayerCreator.CLUB_LABELS[club_id]
		club_label.custom_minimum_size = Vector2(110, 32)
		grid.add_child(club_label)
		star_spins[club_id] = {}
		for skill in HgPlayerCreator.SKILLS:
			var spin := SpinBox.new()
			spin.min_value = 1
			spin.max_value = 4
			spin.step = 1
			spin.value = 1
			spin.custom_minimum_size = Vector2(130, 32)
			spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			spin.value_changed.connect(_on_star_changed.bind(club_id, skill))
			grid.add_child(spin)
			star_spins[club_id][skill] = spin

	save_button = Button.new()
	save_button.text = "Save custom golfer"
	save_button.custom_minimum_size = Vector2(720, 36)
	save_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save_button.pressed.connect(_save)
	left.add_child(save_button)

	error_label = Label.new()
	error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(error_label)

	custom_box = OptionButton.new()
	custom_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_child(custom_box)
	_reload_custom_box()

	var edit_button := Button.new()
	edit_button.text = "Edit selected custom golfer"
	edit_button.custom_minimum_size = Vector2(720, 36)
	edit_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit_button.pressed.connect(_edit_selected)
	left.add_child(edit_button)

	var delete_button := Button.new()
	delete_button.text = "Delete selected custom golfer"
	delete_button.custom_minimum_size = Vector2(720, 36)
	delete_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	delete_button.pressed.connect(_delete_selected)
	left.add_child(delete_button)

	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(540, 820)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(right)

	var preview_title := Label.new()
	preview_title.text = "Player sheet preview"
	preview_title.add_theme_font_size_override("font_size", 22)
	right.add_child(preview_title)

	preview = RichTextLabel.new()
	preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview.scroll_active = true
	right.add_child(preview)


func _header(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.custom_minimum_size = Vector2(130, 24)
	return label


func _on_tier_selected(index: int) -> void:
	if index <= 0:
		tier_id = ""
	else:
		tier_id = str(HgPlayerCreator.TIERS[index - 1]["id"])
		_fill_to_tier_minimum()
	_refresh()


func _fill_to_tier_minimum() -> void:
	var tier := HgPlayerCreator.tier_by_id(tier_id)
	if tier.is_empty():
		return
	# Start from the current allocation and add stars until the tier minimum is met.
	var guard := 0
	while HgPlayerCreator.star_total(stars) < int(tier["min"]) and guard < 80:
		var placed := false
		for club_id in HgPlayerCreator.CLUBS:
			for skill in HgPlayerCreator.SKILLS:
				if int(stars[club_id][skill]) < 4 and HgPlayerCreator.star_total(stars) < int(tier["min"]):
					stars[club_id][skill] = int(stars[club_id][skill]) + 1
					placed = true
		if not placed:
			break
		guard += 1
	_sync_spins()


func _on_star_changed(value: float, club_id: String, skill: String) -> void:
	stars[club_id][skill] = int(value)
	_refresh()


func _sync_spins() -> void:
	for club_id in HgPlayerCreator.CLUBS:
		for skill in HgPlayerCreator.SKILLS:
			var spin: SpinBox = star_spins[club_id][skill]
			spin.set_value_no_signal(int(stars[club_id][skill]))


func _draft() -> Dictionary:
	return {
		"name": name_edit.text,
		"tier": tier_id,
		"ability": ability,
		"stars": stars,
	}


func _refresh() -> void:
	var draft := _draft()
	var check := HgPlayerCreator.validate(draft)
	var budget: Dictionary = check["budget"]
	if tier_id == "":
		budget_label.text = "Choose a tier to see the star budget."
	else:
		budget_label.text = "Stars %d. Tier needs %d-%d. %d left before the maximum. %d still needed to reach the minimum." % [
			int(budget["total"]),
			int(budget["min"]),
			int(budget["max"]),
			int(budget["remaining_to_max"]),
			int(budget["needed_for_min"]),
		]
	save_button.disabled = not check["ok"]
	error_label.text = "Ready to save." if check["ok"] else "\n".join(check["errors"])
	preview.text = _preview_text()


func _preview_text() -> String:
	var lines: Array = []
	var total := HgPlayerCreator.star_total(stars)
	var tier := HgPlayerCreator.tier_by_id(tier_id)
	var tier_text := "no tier" if tier.is_empty() else "%s %s" % [tier["label"], tier["name"]]
	lines.append("%s" % (name_edit.text.strip_edges() if name_edit.text.strip_edges() != "" else "Unnamed golfer"))
	lines.append("Level %d    Tier %s" % [total, tier_text])
	var ability_info: Dictionary = HgPlayerCreator.ABILITIES.get(ability, {})
	lines.append("%s: %s" % [ability_info.get("name", ""), ability_info.get("text", "")])
	lines.append("")
	var clubs := HgPlayerCreator.derive_clubs(stars)
	for club_id in HgPlayerCreator.CLUBS:
		var club: Dictionary = clubs[club_id]
		var star_line: Dictionary = club["stars"]
		lines.append("%s  Range %d  Acc %d  Shape %d  App %d" % [
			HgPlayerCreator.CLUB_LABELS[club_id],
			int(star_line["power"]),
			int(star_line["accuracy"]),
			int(star_line["shaping"]),
			int(star_line["approach"]),
		])
		var rough = club.get("range_rough", null)
		var sand = club.get("range_sand", null)
		if rough == null:
			lines.append("  Range %d (tee only)" % int(club["range"]))
		else:
			lines.append("  Range %d, rough %d, sand %d" % [int(club["range"]), int(rough), int(sand)])
		var scatter: Dictionary = club["scatter"]
		lines.append("  Scatter %s / %s / %s" % [str(scatter["smooth"]), str(scatter["rough"]), str(scatter["sand"])])
		lines.append("  Hook %s  Slice %s  Tree %d  Approach %d" % [
			_span_text(club["hook"]),
			_span_text(club["slice"]),
			int(club["tree"]),
			int(club["approach"]),
		])
	return "\n".join(lines)


func _span_text(span: Array) -> String:
	if int(span[0]) == int(span[1]):
		return str(int(span[0]))
	return "%d-%d" % [int(span[0]), int(span[1])]


func _save() -> void:
	var built := HgPlayerCreator.build_golfer(_draft(), edit_id)
	if not built.get("ok", false):
		error_label.text = "\n".join(built.get("errors", []))
		return
	if not HgPlayerCreator.upsert_custom(built["golfer"]):
		error_label.text = "Could not save the custom golfer."
		return
	edit_id = str(built["golfer"]["id"])
	error_label.text = "Saved %s." % built["golfer"]["name"]
	_reload_custom_box()
	_refresh()


func _reload_custom_box() -> void:
	custom_box.clear()
	custom_box.add_item("Custom golfers")
	for item in HgPlayerCreator.load_custom():
		custom_box.add_item("%s  L%d" % [item.get("name", ""), int(item.get("level", 0))])
		custom_box.set_item_metadata(custom_box.item_count - 1, str(item.get("id", "")))


func _selected_custom_id() -> String:
	var index := custom_box.selected
	if index <= 0:
		return ""
	return str(custom_box.get_item_metadata(index))


func _edit_selected() -> void:
	var golfer_id := _selected_custom_id()
	if golfer_id == "":
		error_label.text = "Choose a custom golfer to edit."
		return
	_load_custom(golfer_id)


func _load_custom(golfer_id: String) -> void:
	for item in HgPlayerCreator.load_custom():
		if str(item.get("id", "")) != golfer_id:
			continue
		edit_id = golfer_id
		name_edit.text = str(item.get("name", ""))
		tier_id = str(item.get("tier", ""))
		ability = str(item.get("ability", "closer"))
		stars = HgPlayerCreator.copy_stars(item.get("stars", HgPlayerCreator.blank_stars(1)))
		_select_tier(tier_id)
		_select_ability(ability)
		_sync_spins()
		_refresh()
		return


func _delete_selected() -> void:
	var golfer_id := _selected_custom_id()
	if golfer_id == "":
		error_label.text = "Choose a custom golfer to delete."
		return
	HgPlayerCreator.delete_custom(golfer_id)
	if edit_id == golfer_id:
		edit_id = ""
	_reload_custom_box()
	error_label.text = "Deleted custom golfer."


func _select_tier(wanted: String) -> void:
	for i in range(HgPlayerCreator.TIERS.size()):
		if str(HgPlayerCreator.TIERS[i]["id"]) == wanted:
			tier_box.select(i + 1)
			return
	tier_box.select(0)


func _select_ability(wanted: String) -> void:
	for i in range(ability_box.item_count):
		if str(ability_box.get_item_metadata(i)) == wanted:
			ability_box.select(i)
			ability = wanted
			return


func _apply_demo() -> void:
	name_edit.text = "Casey"
	tier_id = "silver"
	ability = "deadeye"
	stars = HgPlayerCreator.blank_stars(2)
	stars["driver"]["power"] = 3
	stars["driver"]["accuracy"] = 3
	stars["driver"]["shaping"] = 3
	stars["driver"]["approach"] = 3
	stars["wood"]["power"] = 3
	stars["wood"]["accuracy"] = 3
	stars["wood"]["shaping"] = 3
	stars["wood"]["approach"] = 3
	stars["long_iron"]["power"] = 3
	stars["long_iron"]["accuracy"] = 3
	stars["wedge"]["power"] = 4
	_select_tier("silver")
	_select_ability("deadeye")
	_sync_spins()


func _capture_and_quit() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	var image := get_viewport().get_texture().get_image()
	var path := OS.get_environment("HG_CAPTURE")
	image.save_png(path)
	get_tree().quit()
