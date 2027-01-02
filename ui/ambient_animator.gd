class_name HgAmbientAnimator
extends RefCounted

## Cheap ambient motion for trees, water, and the pin flag.
## Reduce motion freezes every ambient cycle.

var config: HgAnimationConfig
var time: float = 0.0
var reduce_motion: bool = false
var weather: String = "calm"
var tree_cells: Array = []
var water_cells: Array = []
var pin_cell: Vector2i = Vector2i(-1, -1)


func _init(p_config: HgAnimationConfig = null) -> void:
	config = p_config if p_config != null else HgAnimationConfig.new()


func bind_grid(grid: HgGridMap) -> void:
	tree_cells.clear()
	water_cells.clear()
	pin_cell = Vector2i(-1, -1)
	if grid == null:
		return
	for y in range(grid.height):
		for x in range(grid.width):
			var cell := Vector2i(x, y)
			var terrain := grid.terrain_at(cell)
			if terrain == "T":
				tree_cells.append(cell)
			elif terrain == "W":
				water_cells.append(cell)
	pin_cell = pin_from_green(grid)


func tick(delta: float) -> void:
	if reduce_motion:
		return
	time += delta


func wind_vector() -> Vector2:
	match weather:
		"north":
			return Vector2(0, 1)
		"south":
			return Vector2(0, -1)
		"west":
			return Vector2(1, 0)
		"east":
			return Vector2(-1, 0)
		_:
			return Vector2(0.25, 0)


func wind_intensity() -> float:
	if weather == "calm" or weather == "":
		return 0.35
	return 1.0


func tree_offset(cell: Vector2i) -> Vector2:
	if reduce_motion:
		return Vector2.ZERO
	var frames: int = maxi(int(config.nested("ambient.tree_frames", 3)), 2)
	var speed := float(config.nested("ambient.tree_speed", 2.4))
	var phase := float((cell.x * 13 + cell.y * 7) % 17) / 17.0
	var cycle := fmod(time * speed + phase, 1.0)
	var frame := int(floor(cycle * float(frames))) % frames
	var amp := float(config.nested("ambient.tree_amp_calm", 0.6))
	if wind_intensity() > 0.5:
		amp = float(config.nested("ambient.tree_amp_wind", 1.8))
	var sway := -1.0 if frame == 0 else (1.0 if frame == frames - 1 else 0.0)
	return wind_vector() * sway * amp + Vector2(sway * amp * 0.35, 0)


func water_color(cell: Vector2i, base: Color) -> Color:
	if reduce_motion:
		return base
	var palette := config.palette("ambient.water_palette")
	if palette.is_empty():
		return base
	var speed := float(config.nested("ambient.water_cycle_speed", 1.6))
	var idx := int(floor(time * speed + float(cell.x + cell.y) * 0.35)) % palette.size()
	return palette[idx]


func draw_terrain_cell(canvas: CanvasItem, rect: Rect2, terrain: String, cell: Vector2i, base: Color) -> void:
	if terrain == "W":
		canvas.draw_rect(rect, water_color(cell, base))
		return
	canvas.draw_rect(rect, base)
	if terrain == "T":
		var offset := tree_offset(cell)
		var canopy := Rect2(rect.position + Vector2(2, 1) + offset, rect.size - Vector2(4, 5))
		canvas.draw_rect(canopy, Color(0.12, 0.42, 0.16))
		canvas.draw_rect(Rect2(rect.position + Vector2(rect.size.x * 0.45, rect.size.y * 0.55), Vector2(2, rect.size.y * 0.4)), Color(0.28, 0.18, 0.08))


func draw_pin(canvas: CanvasItem, origin: Vector2, cell_size: float) -> void:
	if pin_cell.x < 0:
		return
	var base := origin + Vector2((pin_cell.x + 0.5) * cell_size, (pin_cell.y + 0.85) * cell_size)
	var pole := config.color("ambient.flag_pole", Color(0.88, 0.88, 0.82))
	var flag := config.color("ambient.flag", Color(0.92, 0.18, 0.22))
	canvas.draw_line(base, base + Vector2(0, -11), pole, 1.2)
	var wind := wind_vector()
	var amp := float(config.nested("ambient.flag_amp_calm", 1.2))
	if wind_intensity() > 0.5:
		amp = float(config.nested("ambient.flag_amp_wind", 3.4))
	var flutter := 0.0
	if not reduce_motion:
		flutter = sin(time * float(config.nested("ambient.flag_flutter", 3.2))) * amp
	var tip := base + Vector2(0, -11) + wind * (5.0 + amp) + Vector2(0, flutter * 0.35)
	var low := base + Vector2(0, -6) + wind * (4.0 + amp * 0.6) + Vector2(0, -flutter * 0.2)
	canvas.draw_colored_polygon(PackedVector2Array([base + Vector2(0, -11), tip, low]), flag)


static func pin_from_green(grid: HgGridMap) -> Vector2i:
	if grid == null or grid.green_cells.is_empty():
		return Vector2i(-1, -1)
	var sx := 0
	var sy := 0
	for cell in grid.green_cells:
		sx += cell.x
		sy += cell.y
	var centroid := Vector2(float(sx) / float(grid.green_cells.size()), float(sy) / float(grid.green_cells.size()))
	var best: Vector2i = grid.green_cells[0]
	var best_d := 9999.0
	for cell in grid.green_cells:
		var d := centroid.distance_to(Vector2(cell))
		if d < best_d:
			best_d = d
			best = cell
	return best
