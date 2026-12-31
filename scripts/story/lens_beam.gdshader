shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, blend_add;

// A faint shaft in the maritime haze. The cone and the ground illumination
// share the same rotating light. Keep depth testing for the rails and eaves.
varying float distance_along;

void vertex() {
	distance_along = .5 - VERTEX.y / 72.;
}

void fragment() {
	float fade = max(0., 1. - distance_along);
	float rim = smoothstep(0., .84, abs(dot(VIEW, NORMAL)));
	ALBEDO = vec3(1.,.73,.39);
	ALPHA = (.095 + .29 * rim) * fade * fade;
}
