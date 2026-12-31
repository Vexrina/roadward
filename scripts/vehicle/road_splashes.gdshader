shader_type spatial;
render_mode cull_disabled;
uniform float buildup : hint_range(0,1);
uniform float mud : hint_range(0,1);
uniform vec4 door_angles = vec4(0.0);

void vertex() {
	// UV2 stores the door number and hinge depth. Fixed panels use zero.
	if (UV2.x > 0.5) {
		float angle = door_angles[int(UV2.x) - 1];
		float c = cos(angle);
		float s = sin(angle);
		mat2 turn = mat2(vec2(c, -s), vec2(s, c));
		vec2 hinge = vec2(sign(VERTEX.x) * 0.925, UV2.y);
		VERTEX.xz = hinge + turn * (VERTEX.xz - hinge);
		NORMAL.xz = turn * NORMAL.xz;
	}
}

void fragment() {
	if (UV.x > buildup + 0.3 * mud || buildup <= 0.0) discard;
	vec3 tint = mix(vec3(0.39,0.27,0.15), vec3(0.083,0.045,0.019), smoothstep(0.0,0.55,mud));
	ALBEDO = tint * (0.72 + UV.y * 0.45);
	ROUGHNESS = mix(0.98,0.58,mud);
}
