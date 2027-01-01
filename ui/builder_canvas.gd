extends Control

## Draws the hole grid, optional underlay, and forwards paint input.

var host: Control


func _draw() -> void:
	if host != null and host.has_method("draw_canvas"):
		host.draw_canvas(self)


func _gui_input(event: InputEvent) -> void:
	if host != null and host.has_method("canvas_input"):
		host.canvas_input(event)
