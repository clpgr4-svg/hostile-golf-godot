class_name HgShotAnimator
extends RefCounted

## Plays a resolved shot as presentation only. Never reads or writes HgRng.

signal finished

var config: HgAnimationConfig
var settings: HgAnimationSettings
var art: HgPlaceholderArt
var timeline: Array = []
var playing: bool = false
var completed: bool = false
var elapsed: float = 0.0
var step_index: int = 0
var step_time: float = 0.0
var visual: Dictionary = {}
var last_result: Dictionary = {}
var pin_cell: Vector2i = Vector2i(-1, -1)


func _init(p_config: HgAnimationConfig = null, p_settings: HgAnimationSettings = null) -> void:
	config = p_config if p_config != null else HgAnimationConfig.new()
	settings = p_settings if p_settings != null else HgAnimationSettings.new()
	art = HgPlaceholderArt.new(config)
	_reset_visual()


func play_shot(result: Dictionary, grid: HgGridMap, weather: String, pin: Vector2i = Vector2i(-1, -1)) -> void:
	last_result = result.duplicate(true)
	pin_cell = pin
	timeline = HgShotTimeline.build_shot(result, grid, weather, config)
	_begin(result.get("start", Vector2i.ZERO))


func play_putt(outcome: Dictionary, ball: Vector2i, pin: Vector2i) -> void:
	last_result = outcome.duplicate(true)
	pin_cell = pin
	timeline = HgShotTimeline.build_putt(outcome, ball, pin, config)
	_begin(ball)


func play_effect(kind: String, cell: Vector2i) -> void:
	last_result = {"ok": true, "effect": kind, "cell": cell}
	timeline = HgShotTimeline.build_effect(kind, cell, config)
	_begin(cell)


func play_timeline(steps: Array, start_cell: Vector2i) -> void:
	timeline = steps.duplicate(true)
	_begin(start_cell)


func tick(delta: float) -> void:
	if not playing:
		return
	if settings != null and settings.is_instant():
		skip()
		return
	var speed := 1.0
	if settings != null:
		speed = maxf(settings.multiplier(config), 0.001)
	elapsed += delta * speed
	var remain := delta * speed
	while playing and remain > 0.0:
		if step_index >= timeline.size():
			_complete()
			return
		var step: Dictionary = timeline[step_index]
		var duration: float = maxf(float(step.get("duration", 0.0)), 0.0001)
		var left: float = duration - step_time
		if remain < left:
			step_time += remain
			remain = 0.0
			_apply_step(step, step_time / duration)
		else:
			remain -= left
			_apply_step(step, 1.0)
			step_index += 1
			step_time = 0.0
			if step_index >= timeline.size():
				_complete()
				return


func skip() -> void:
	if timeline.is_empty() and not playing:
		completed = true
		playing = false
		return
	if timeline.size() > 0:
		step_index = timeline.size() - 1
		_apply_step(timeline[step_index], 1.0)
	_complete()


func is_playing() -> bool:
	return playing


func current_kind() -> String:
	if not playing or step_index < 0 or step_index >= timeline.size():
		return ""
	return str(timeline[step_index].get("kind", ""))


func draw_overlay(canvas: CanvasItem, origin: Vector2, cell: float, dice_origin: Vector2 = Vector2.INF) -> void:
	if visual.is_empty():
		return
	var ball_cell: Vector2 = visual.get("ball_cell", Vector2.ZERO)
	var ball_pos := origin + Vector2((ball_cell.x + 0.5) * cell, (ball_cell.y + 0.5) * cell)
	ball_pos += visual.get("ball_offset", Vector2.ZERO)
	var height := float(visual.get("ball_height", 0.0))
	if bool(visual.get("show_golfer", false)):
		var golfer_cell: Vector2i = visual.get("golfer_cell", Vector2i.ZERO)
		var golfer_pos := origin + Vector2((golfer_cell.x + 0.5) * cell - 7.0, (golfer_cell.y + 0.5) * cell + 2.0)
		var facing: Vector2i = visual.get("facing", Vector2i(1, 0))
		art.draw_golfer(
			canvas,
			golfer_pos,
			int(visual.get("golfer_frame", 0)),
			Vector2(facing),
			visual.get("squash", Vector2.ONE)
		)
	if bool(visual.get("show_shadow", false)):
		art.draw_shadow(canvas, ball_pos, height)
	if bool(visual.get("show_ball", false)):
		art.draw_ball(canvas, ball_pos, height)
	for effect in visual.get("effects", []):
		var effect_cell: Vector2i = effect.get("cell", Vector2i.ZERO)
		var effect_pos := origin + Vector2((effect_cell.x + 0.5) * cell, (effect_cell.y + 0.5) * cell)
		art.draw_effect(canvas, str(effect.get("kind", "")), effect_pos, float(effect.get("t", 0.0)))
		if str(effect.get("popup", "")) != "":
			art.draw_popup(canvas, str(effect.get("popup", "")), effect_pos, float(effect.get("t", 0.0)))
	if float(visual.get("penalty", 0.0)) > 0.0:
		var flash := config.color("effects.penalty", Color(0.95, 0.22, 0.18, 0.55))
		flash.a *= float(visual.get("penalty", 0.0))
		var flash_cell: Vector2 = visual.get("ball_cell", Vector2.ZERO)
		var flash_pos := origin + Vector2(flash_cell.x * cell, flash_cell.y * cell)
		canvas.draw_rect(Rect2(flash_pos - Vector2(cell, cell), Vector2(cell, cell) * 3.0), flash)
	var faces: Array = visual.get("dice_faces", [])
	if faces.size() > 0:
		var dice_pos := dice_origin if dice_origin != Vector2.INF else origin + Vector2(0, -22)
		art.draw_dice(
			canvas,
			dice_pos,
			faces,
			bool(visual.get("dice_tumbling", false)),
			int(visual.get("dice_tick", 0))
		)


func hides_static_ball() -> bool:
	return playing


func final_ball_cell() -> Vector2:
	return visual.get("ball_cell", Vector2.ZERO)


func _begin(start_cell) -> void:
	_reset_visual()
	var cell := _as_cell(start_cell)
	visual["ball_cell"] = Vector2(cell)
	visual["golfer_cell"] = cell
	visual["show_ball"] = true
	visual["show_shadow"] = true
	playing = true
	completed = false
	elapsed = 0.0
	step_index = 0
	step_time = 0.0
	if timeline.is_empty() or (settings != null and settings.is_instant()):
		skip()
		return
	_apply_step(timeline[0], 0.0)


func _complete() -> void:
	playing = false
	completed = true
	visual["dice_tumbling"] = false
	visual["show_golfer"] = false
	visual["penalty"] = 0.0
	visual["effects"] = []
	visual["ball_height"] = 0.0
	visual["ball_offset"] = Vector2.ZERO
	finished.emit()


func _apply_step(step: Dictionary, t: float) -> void:
	var kind := str(step.get("kind", ""))
	var u := clampf(t, 0.0, 1.0)
	visual["effects"] = []
	visual["penalty"] = 0.0
	visual["dice_tumbling"] = false
	match kind:
		"swing":
			var frames := int(step.get("frames", 4))
			var frame := clampi(int(floor(u * float(frames))), 0, frames - 1)
			visual["show_golfer"] = true
			visual["golfer_frame"] = frame
			visual["squash"] = art.swing_squash(frame, frames)
			visual["facing"] = step.get("facing", Vector2i(1, 0))
			visual["golfer_cell"] = step.get("from", Vector2i.ZERO)
			visual["ball_cell"] = Vector2(_as_cell(step.get("from", Vector2i.ZERO)))
			visual["ball_height"] = 0.0
			visual["show_ball"] = true
		"flight":
			_apply_flight(step, u)
		"dice":
			visual["show_golfer"] = false
			visual["dice_faces"] = step.get("faces", [])
			visual["dice_tumbling"] = u < 0.82
			visual["dice_tick"] = int(elapsed * 24.0)
			visual["show_ball"] = true
		"tree", "tree_fail":
			visual["ball_cell"] = Vector2(_as_cell(step.get("cell", Vector2i.ZERO)))
			visual["ball_height"] = 0.0
			visual["show_ball"] = true
			visual["effects"] = [{
				"kind": "tree_fail" if kind == "tree_fail" or bool(step.get("failed", false)) else "leaf",
				"cell": step.get("cell", Vector2i.ZERO),
				"t": u,
			}]
		"bounce":
			_apply_hop(step, u, float(step.get("apex", 10.0)))
		"land":
			visual["show_golfer"] = false
			visual["ball_cell"] = Vector2(_as_cell(step.get("cell", Vector2i.ZERO)))
			visual["show_ball"] = str(step.get("effect", "")) != "splash" and str(step.get("effect", "")) != "ob"
			var effect := str(step.get("effect", "fairway"))
			var height := 0.0
			if effect == "fairway" or effect == "rough":
				height = sin(u * PI) * 4.0
			visual["ball_height"] = height
			visual["effects"] = [{
				"kind": effect,
				"cell": step.get("cell", Vector2i.ZERO),
				"t": u,
				"popup": str(step.get("popup", "")),
			}]
		"roll":
			var dir: Vector2i = step.get("dir", Vector2i(1, 0))
			var cell := Vector2(_as_cell(step.get("cell", Vector2i.ZERO)))
			visual["ball_cell"] = cell
			visual["ball_offset"] = Vector2(dir) * (u * 3.0)
			visual["ball_height"] = 0.0
			visual["show_ball"] = true
		"return":
			_apply_flight({
				"from": step.get("from", Vector2i.ZERO),
				"to": step.get("to", Vector2i.ZERO),
				"apex": 6.0,
				"curve": 0.0,
				"shape_dir": Vector2i.ZERO,
			}, u)
			visual["show_ball"] = true
		"penalty":
			visual["ball_cell"] = Vector2(_as_cell(step.get("cell", Vector2i.ZERO)))
			visual["ball_offset"] = Vector2.ZERO
			visual["show_ball"] = true
			visual["penalty"] = 1.0 - u
		"putt":
			_apply_putt(step, u)
		"cup_drop":
			visual["ball_cell"] = Vector2(_as_cell(step.get("cell", Vector2i.ZERO)))
			visual["ball_height"] = -u * 4.0
			visual["show_ball"] = u < 0.85
			visual["effects"] = [{
				"kind": "cup",
				"cell": step.get("cell", Vector2i.ZERO),
				"t": u,
			}]
		_:
			pass
	if kind != "roll":
		if kind != "flight" and kind != "bounce" and kind != "return" and kind != "putt":
			visual["ball_offset"] = visual.get("ball_offset", Vector2.ZERO) if kind == "land" else Vector2.ZERO


func _apply_flight(step: Dictionary, t: float) -> void:
	var ease := HgAnimationConfig.ease(config.easing("flight", "linear"), t)
	var from_cell := Vector2(_as_cell(step.get("from", Vector2i.ZERO)))
	var to_cell := Vector2(_as_cell(step.get("to", Vector2i.ZERO)))
	var pos := from_cell.lerp(to_cell, ease)
	visual["ball_cell"] = pos
	visual["show_golfer"] = false
	visual["show_ball"] = true
	visual["show_shadow"] = true
	var apex := float(step.get("apex", 12.0))
	visual["ball_height"] = 4.0 * apex * t * (1.0 - t)
	var curve := float(step.get("curve", 0.0))
	var shape_dir: Vector2i = step.get("shape_dir", Vector2i.ZERO)
	var bend := sin(t * PI) * curve
	visual["ball_offset"] = Vector2(shape_dir) * bend


func _apply_hop(step: Dictionary, t: float, apex: float) -> void:
	var ease := HgAnimationConfig.ease(config.easing("bounce", "ease_out"), t)
	var from_cell := Vector2(_as_cell(step.get("from", Vector2i.ZERO)))
	var to_cell := Vector2(_as_cell(step.get("to", Vector2i.ZERO)))
	visual["ball_cell"] = from_cell.lerp(to_cell, ease)
	visual["ball_height"] = 4.0 * apex * t * (1.0 - t)
	visual["ball_offset"] = Vector2.ZERO
	visual["show_ball"] = true
	visual["show_shadow"] = true
	visual["show_golfer"] = false


func _apply_putt(step: Dictionary, t: float) -> void:
	var ease := HgAnimationConfig.ease(config.easing("putt", "ease_out"), t)
	var from_cell := Vector2(_as_cell(step.get("from", Vector2i.ZERO)))
	var pin := Vector2(_as_cell(step.get("to", from_cell)))
	var holed := bool(step.get("holed", false))
	var target := pin if holed else from_cell.lerp(pin, 0.55)
	if not holed and int(step.get("to_distance", 1)) >= int(step.get("from_distance", 1)):
		target = from_cell.lerp(pin, 0.25)
	visual["ball_cell"] = from_cell.lerp(target, ease)
	visual["ball_height"] = 0.0
	visual["ball_offset"] = Vector2.ZERO
	visual["show_ball"] = true
	visual["show_shadow"] = true
	visual["show_golfer"] = false


func _reset_visual() -> void:
	visual = {
		"ball_cell": Vector2.ZERO,
		"ball_offset": Vector2.ZERO,
		"ball_height": 0.0,
		"show_ball": false,
		"show_shadow": false,
		"show_golfer": false,
		"golfer_frame": 0,
		"squash": Vector2.ONE,
		"facing": Vector2i(1, 0),
		"golfer_cell": Vector2i.ZERO,
		"effects": [],
		"dice_faces": [],
		"dice_tumbling": false,
		"dice_tick": 0,
		"penalty": 0.0,
	}


func _as_cell(value) -> Vector2i:
	if value is Vector2i:
		return value
	if value is Vector2:
		return Vector2i(int(round(value.x)), int(round(value.y)))
	return Vector2i.ZERO
