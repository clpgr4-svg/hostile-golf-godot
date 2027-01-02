shader_type canvas_item;

// Lightweight palette cycle for placeholder water. TIME is frozen by setting cycle_speed to 0.
uniform vec4 color_a : source_color = vec4(0.16, 0.38, 0.74, 1.0);
uniform vec4 color_b : source_color = vec4(0.22, 0.50, 0.86, 1.0);
uniform vec4 color_c : source_color = vec4(0.34, 0.62, 0.92, 1.0);
uniform float cycle_speed = 1.6;

void fragment() {
	float wave = sin(UV.x * 22.0 + UV.y * 9.0 + TIME * cycle_speed) * 0.5 + 0.5;
	float band = sin((UV.x - UV.y) * 14.0 - TIME * cycle_speed * 0.65) * 0.5 + 0.5;
	vec4 pal = mix(color_a, color_b, wave);
	pal = mix(pal, color_c, band * 0.4);
	COLOR = pal * COLOR;
}
