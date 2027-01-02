class_name HgAnimOverlay
extends Control

## Draws the ball, pin, and shot animation above the water shader layer.

var host: Control


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(PRESET_FULL_RECT)


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if host != null and host.has_method("draw_play_overlay"):
		host.draw_play_overlay(self)
