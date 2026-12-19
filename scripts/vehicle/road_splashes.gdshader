shader_type spatial;
render_mode cull_disabled;
uniform float buildup : hint_range(0,1);
uniform float mud : hint_range(0,1);
void fragment() {
	if (UV.x > buildup + 0.3 * mud || buildup <= 0.0) discard;
	vec3 tint = mix(vec3(0.39,0.27,0.15), vec3(0.083,0.045,0.019), smoothstep(0.0,0.55,mud));
	ALBEDO = tint * (0.72 + UV.y * 0.45);
	ROUGHNESS = mix(0.98,0.58,mud);
}
