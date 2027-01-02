class_name HgWaterLayer
extends Control

## Draws cached water cells and runs the palette-cycle shader.

var grid: HgGridMap
var origin: Vector2 = Vector2.ZERO
var cell_size: float = 14.0
var reduce_motion: bool = false
var config: HgAnimationConfig
var water_cells: Array = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_apply_shader()


func setup(p_grid: HgGridMap, p_origin: Vector2, p_cell: float, p_config: HgAnimationConfig) -> void:
	grid = p_grid
	origin = p_origin
	cell_size = p_cell
	config = p_config
	water_cells.clear()
	if grid != null:
		for y in range(grid.height):
			for x in range(grid.width):
				if grid.terrain_at(Vector2i(x, y)) == "W":
					water_cells.append(Vector2i(x, y))
	_apply_shader()
	queue_redraw()


func set_reduce_motion(value: bool) -> void:
	reduce_motion = value
	_apply_shader()
	queue_redraw()


func _process(_delta: float) -> void:
	if not reduce_motion:
		queue_redraw()


func _draw() -> void:
	for cell in water_cells:
		var rect := Rect2(origin + Vector2(cell.x * cell_size, cell.y * cell_size), Vector2(cell_size - 1, cell_size - 1))
		draw_rect(rect, Color.WHITE)


func _apply_shader() -> void:
	var shader := load("res://shaders/water_shimmer.gdshader")
	if shader == null:
		material = null
		return
	var mat := ShaderMaterial.new()
	mat.shader = shader
	var palette: Array = []
	if config != null:
		palette = config.palette("ambient.water_palette")
	if palette.size() >= 1:
		mat.set_shader_parameter("color_a", palette[0])
	if palette.size() >= 2:
		mat.set_shader_parameter("color_b", palette[1])
	if palette.size() >= 3:
		mat.set_shader_parameter("color_c", palette[2])
	var speed := 0.0
	if not reduce_motion:
		speed = float(config.nested("ambient.water_cycle_speed", 1.6) if config != null else 1.6)
	mat.set_shader_parameter("cycle_speed", speed)
	material = mat
