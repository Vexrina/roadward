shader_type spatial;
render_mode diffuse_burley;
uniform float wetness : hint_range(0.0,1.0) = 0.0;

varying vec3 world_p;
varying vec3 world_n;

void vertex() {
	world_p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_n = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

float grain(vec2 p) {
	vec2 cell = fract(floor(p) * vec2(0.1031, 0.0973));
	return fract(dot(cell, cell.yx + 19.19) * (cell.x + cell.y));
}

void fragment() {
	vec3 blend = abs(normalize(world_n));
	blend /= max(0.001, dot(blend, vec3(1.0)));
	vec3 p = world_p * 10.0;
	float fleck = dot(blend, vec3(grain(p.yz), grain(p.xz), grain(p.xy)));
	// Blend toward the mean before a grain cell falls below a screen pixel.
	float detail = (1.0 - smoothstep(0.42, 1.6, length(fwidth(p))))
		* (1.0 - smoothstep(22.0, 85.0, length(VERTEX)));
	fleck = mix(0.5, fleck, detail);
	float edge = smoothstep(0.30, 0.50, abs(UV.x - 0.5));
	float lane = 1.0 - smoothstep(0.025, 0.11, abs(abs(UV.x - 0.5) - 0.26));
	vec3 base = COLOR.rgb;
	if (!OUTPUT_IS_SRGB) { base = pow(base, vec3(2.2)); }
	ALBEDO = base * (0.97 + 0.06 * fleck - 0.035 * lane) + edge * vec3(0.016, 0.013, 0.009);
	ROUGHNESS = .92;
	if (wetness > 0.0) {
		// Smooth, world-anchored depressions pool first. Brown gravel darkens to mud.
		vec2 cell = world_p.xz * vec2(.37,.26);
		vec2 w = smoothstep(vec2(0),vec2(1),fract(cell));
		vec2 k = floor(cell);
		float hollows = mix(mix(grain(k),grain(k+vec2(1,0)),w.x),
			mix(grain(k+vec2(0,1)),grain(k+vec2(1)),w.x),w.y);
		float film = wetness * smoothstep(1.04-wetness*.5,1.05-wetness*.34,hollows);
		film = mix(film, wetness * wetness * 0.33, smoothstep(0.12, 0.85, length(fwidth(cell))));
		float earth = smoothstep(.02,.12,COLOR.r-COLOR.b);
		ALBEDO *= 1.0-wetness*(.06+.14*earth);
		ALBEDO = mix(ALBEDO, mix(vec3(.16,.23,.26), vec3(.19,.14,.09),earth),film*.63);
		ROUGHNESS = mix(.92,.2,film);
	}
}
