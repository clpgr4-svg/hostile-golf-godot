class_name HgPlaceholderArt
extends RefCounted

## Procedural SNES / Game Boy Color stand-ins.
## If animation_config sprites.* paths point at a sheet, those textures are used instead.

var config: HgAnimationConfig
var golfer_sheet: Texture2D
var ball_sheet: Texture2D
var effects_sheet: Texture2D


func _init(p_config: HgAnimationConfig = null) -> void:
	config = p_config if p_config != null else HgAnimationConfig.new()
	reload_sheets()


func reload_sheets() -> void:
	golfer_sheet = _load_sheet(config.sprite_path("golfer_sheet"))
	ball_sheet = _load_sheet(config.sprite_path("ball_sheet"))
	effects_sheet = _load_sheet(config.sprite_path("effects_sheet"))


func using_placeholders() -> bool:
	return golfer_sheet == null and ball_sheet == null and effects_sheet == null


func draw_golfer(canvas: CanvasItem, pos: Vector2, frame: int, facing: Vector2, squash: Vector2) -> void:
	if golfer_sheet != null:
		_draw_sheet_frame(canvas, golfer_sheet, pos, frame, squash)
		return
	var body := config.color("golfer.body", Color(0.92, 0.78, 0.42))
	var shirt := config.color("golfer.shirt", Color(0.86, 0.22, 0.28))
	var club := config.color("golfer.club", Color(0.82, 0.82, 0.86))
	var outline := config.color("golfer.outline", Color(0.12, 0.1, 0.08))
	var sx := squash.x
	var sy := squash.y
	var dir := facing.normalized() if facing.length() > 0.01 else Vector2.RIGHT
	canvas.draw_set_transform(pos, 0.0, Vector2(sx, sy))
	canvas.draw_rect(Rect2(Vector2(-3, -2), Vector2(6, 7)), shirt)
	canvas.draw_rect(Rect2(Vector2(-3, -2), Vector2(6, 7)), outline, false, 1.0)
	canvas.draw_circle(Vector2(0, -5), 2.4, body)
	canvas.draw_circle(Vector2(0, -5), 2.4, outline, false, 1.0)
	var club_angle := _club_angle(frame, dir)
	var club_end := Vector2(cos(club_angle), sin(club_angle)) * 8.0
	canvas.draw_line(Vector2(2, 0), club_end, club, 1.4)
	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func draw_ball(canvas: CanvasItem, pos: Vector2, height: float = 0.0) -> void:
	var radius := float(config.nested("ball.radius", 4.5))
	var fill := config.color("ball.fill", Color(0.96, 0.96, 0.94))
	var outline := config.color("ball.outline", Color(0.12, 0.12, 0.12))
	if ball_sheet != null:
		_draw_sheet_frame(canvas, ball_sheet, pos + Vector2(0, -height), 0, Vector2.ONE)
		return
	var draw_pos := pos + Vector2(0, -height)
	var scale := 1.0 + height * 0.012
	canvas.draw_circle(draw_pos, radius * scale, fill)
	canvas.draw_circle(draw_pos, radius * scale, outline, false, 1.2)


func draw_shadow(canvas: CanvasItem, pos: Vector2, height: float) -> void:
	var shadow := config.color("ball.shadow", Color(0.05, 0.08, 0.05, 0.45))
	var radius := float(config.nested("ball.radius", 4.5))
	var stretch := 1.0 + height * 0.03
	canvas.draw_set_transform(pos + Vector2(1, 2), 0.0, Vector2(stretch, 0.45))
	canvas.draw_circle(Vector2.ZERO, radius, shadow)
	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func draw_effect(canvas: CanvasItem, kind: String, pos: Vector2, t: float) -> void:
	var u := clampf(t, 0.0, 1.0)
	match kind:
		"sand":
			_puff(canvas, pos, u, config.color("effects.sand", Color(0.9, 0.78, 0.42, 0.85)))
		"splash":
			_ring(canvas, pos, u, config.color("effects.splash", Color(0.55, 0.82, 0.98, 0.9)))
		"ob":
			_puff(canvas, pos, u, config.color("effects.ob", Color(0.92, 0.92, 0.95, 0.9)))
		"leaf":
			_leaves(canvas, pos, u, config.color("effects.leaf", Color(0.28, 0.62, 0.22, 0.95)))
		"tree_fail":
			_leaves(canvas, pos, u, config.color("effects.tree_fail", Color(0.72, 0.28, 0.18, 0.95)))
		"green":
			_ring(canvas, pos, u * 0.7, Color(0.7, 0.95, 0.7, 0.55))
		"cup":
			canvas.draw_circle(pos, 3.0 + u * 1.5, config.color("effects.cup", Color(0.08, 0.08, 0.08)))
		_:
			_puff(canvas, pos, u, Color(1, 1, 1, 0.7))


func draw_popup(canvas: CanvasItem, text: String, pos: Vector2, t: float) -> void:
	var rise := (1.0 - clampf(t, 0.0, 1.0)) * 8.0
	var color := config.color("effects.popup", Color(0.98, 0.92, 0.35))
	color.a = 1.0 - clampf(t, 0.0, 1.0) * 0.35
	canvas.draw_string(ThemeDB.fallback_font, pos + Vector2(-8, -10 - rise), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, color)


func draw_dice(canvas: CanvasItem, origin: Vector2, faces: Array, tumbling: bool, tick: int) -> void:
	var size := float(config.nested("dice.size", 16.0))
	var face_color := config.color("dice.face", Color(0.94, 0.9, 0.72))
	var pip := config.color("dice.pip", Color(0.18, 0.12, 0.1))
	var hit := config.color("dice.hit", Color(0.72, 0.18, 0.16))
	for i in range(faces.size()):
		var shown = faces[i]
		if tumbling:
			shown = _tumble_face(shown, tick + i * 3)
		var rect := Rect2(origin + Vector2(i * (size + 3), 0), Vector2(size, size))
		canvas.draw_rect(rect, face_color)
		canvas.draw_rect(rect, pip, false, 1.0)
		var label := str(shown)
		var ink := hit if label == "hit" else pip
		canvas.draw_string(ThemeDB.fallback_font, rect.position + Vector2(3, size - 4), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, ink)


func swing_squash(frame: int, frames: int) -> Vector2:
	var last: int = maxi(frames - 1, 1)
	var t := float(clampi(frame, 0, last)) / float(last)
	if t < 0.34:
		return Vector2(1.15, 0.82)
	if t < 0.67:
		return Vector2(0.86, 1.18)
	return Vector2(1.08, 0.92)


func _club_angle(frame: int, facing: Vector2) -> float:
	var base := facing.angle()
	match frame:
		0:
			return base - 2.2
		1:
			return base - 1.1
		2:
			return base + 0.15
		_:
			return base + 0.9


func _puff(canvas: CanvasItem, pos: Vector2, t: float, color: Color) -> void:
	var fade := color
	fade.a *= 1.0 - t
	for i in range(5):
		var angle := float(i) * TAU / 5.0 + t * 1.4
		var dist := 2.0 + t * 9.0
		canvas.draw_circle(pos + Vector2(cos(angle), sin(angle)) * dist, 2.2 + t, fade)


func _ring(canvas: CanvasItem, pos: Vector2, t: float, color: Color) -> void:
	var fade := color
	fade.a *= 1.0 - t * 0.7
	canvas.draw_arc(pos, 3.0 + t * 12.0, 0.0, TAU, 16, fade, 1.6)
	canvas.draw_arc(pos, 1.5 + t * 7.0, 0.0, TAU, 12, fade, 1.2)


func _leaves(canvas: CanvasItem, pos: Vector2, t: float, color: Color) -> void:
	var fade := color
	fade.a *= 1.0 - t * 0.6
	for i in range(6):
		var angle := float(i) * 0.9 + t * 2.0
		var dist := 2.0 + t * 11.0
		var leaf := pos + Vector2(cos(angle), sin(angle) * 0.7) * dist
		canvas.draw_rect(Rect2(leaf, Vector2(2, 3)), fade)


func _tumble_face(final_face, tick: int):
	# Cosmetic cycle only. Never touches HgRng.
	if typeof(final_face) == TYPE_INT or str(final_face).is_valid_int():
		return (tick % 20) + 1
	var labels := ["blank", "N", "S", "E", "W", "hit"]
	return labels[tick % labels.size()]


func _load_sheet(path: String) -> Texture2D:
	if path == "" or not ResourceLoader.exists(path):
		return null
	var loaded = load(path)
	if loaded is Texture2D:
		return loaded
	return null


func _draw_sheet_frame(canvas: CanvasItem, sheet: Texture2D, pos: Vector2, frame: int, squash: Vector2) -> void:
	var size_arr: Array = config.nested("sprites.frame_size", [16, 16])
	var fw := float(size_arr[0]) if size_arr.size() > 0 else 16.0
	var fh := float(size_arr[1]) if size_arr.size() > 1 else 16.0
	var src := Rect2(Vector2(float(frame) * fw, 0), Vector2(fw, fh))
	var dest := Rect2(pos - Vector2(fw, fh) * 0.5 * squash, Vector2(fw, fh) * squash)
	canvas.draw_texture_rect_region(sheet, dest, src)
