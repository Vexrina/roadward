shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

// A projected strip stays continuous when the physical cable is thinner
// than a pixel. Coverage drops with distance instead of flickering on turns.
varying float opacity;

void vertex() {
	vec4 view = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	vec4 clip = PROJECTION_MATRIX * view;
	vec4 tangent = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(NORMAL, 0.0);
	vec2 d = (tangent.xy * clip.w - clip.xy * tangent.w) * VIEWPORT_SIZE;
	vec2 normal = vec2(-d.y, d.x) / max(length(d), 0.00001);
	float px = 0.032 * PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y / max(0.1, clip.w);
	clip.xy += normal * (UV.x * 2.0 - 1.0) * max(2.15, px + 1.0) * clip.w / VIEWPORT_SIZE;
	POSITION = clip;
	opacity = clamp(px, 0.46, 1.0) * (1.0 - smoothstep(120.0, 245.0, -view.z));
}

void fragment() {
	ALBEDO = OUTPUT_IS_SRGB ? vec3(0.15, 0.135, 0.12) : vec3(0.02, 0.016, 0.012);
	ALPHA = opacity * (1.0 - smoothstep(0.48, 1.0, abs(UV.x * 2.0 - 1.0)));
}
