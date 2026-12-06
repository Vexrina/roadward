shader_type canvas_item;
render_mode unshaded;

uniform float closed : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	float edge = UV.x * 2.0 - 1.0;
	float opening = 0.63 * (1.0 - closed) * (1.0 - 0.22 * edge * edge);
	float distance_from_lids = abs(UV.y - 0.51) - opening;
	COLOR = vec4(0.065, 0.040, 0.035, smoothstep(-0.027, 0.006, distance_from_lids));
}
