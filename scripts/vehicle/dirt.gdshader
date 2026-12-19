shader_type spatial;
render_mode cull_disabled;
uniform float buildup : hint_range(0,1);
uniform float mud : hint_range(0,1);
varying vec3 local;
void vertex() { local = VERTEX; }
void fragment() {
	vec2 cell = floor(local.zy * vec2(124.,17.));
	float noise = fract(sin(dot(cell,vec2(12.9898,78.233)))*43758.5453);
	if (buildup <= 0.0 || local.y + 0.5 + noise * 0.38 > buildup) discard;
	vec3 tint = mix(vec3(0.33,0.245,0.154),vec3(0.15,0.087,0.048),smoothstep(0.0,0.55,mud));
	ALBEDO = tint * (0.78 + noise * 0.36);
	ROUGHNESS = mix(0.94,0.68,mud);
}
