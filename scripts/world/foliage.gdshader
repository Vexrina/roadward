shader_type spatial;

uniform vec4 seasons = vec4(1.0, 0.0, 0.0, 0.0);
uniform float daylight : hint_range(0.0, 1.0) = 1.0;
uniform bool rooted = false;

void vertex() {
	bool crown = COLOR.a > 0.5;
	float night = clamp((COLOR.a - (crown ? 0.55 : 0.0)) / 0.45, 0.0, 1.0);
	float growth = dot(seasons, INSTANCE_CUSTOM) * mix(night, 1.0, daylight);
	if (rooted) {
		// GLB colours are linear. Shrubs grow from the root, while the
		// evergreen trunk stays in contact with its original collider.
		COLOR.rgb = pow(COLOR.rgb, vec3(1.0 / 2.2));
		if (!crown) {
			VERTEX *= mix(0.46, 1.0, growth);
		} else {
			COLOR.rgb *= mix(0.78, 1.0, growth);
		}
	} else if (crown) {
		VERTEX *= mix(0.56, 1.0, growth);
	} else {
		// Stable thresholds make individual tufts emerge gradually across the patch.
		vec2 cell = fract(MODEL_MATRIX[3].xz * vec2(0.1031, 0.0973));
		float roll = fract(dot(cell, cell.yx + 19.19) * (cell.x + cell.y));
		float onset = roll * 0.82;
		float size = smoothstep(onset, onset + 0.18, growth);
		VERTEX = (VERTEX + vec3(0.0, 0.5, 0.0)) * size - vec3(0.0, 0.5, 0.0);
	}
	float seasonal = 1.0 - INSTANCE_CUSTOM.z;
	COLOR.rgb = mix(COLOR.rgb, vec3(0.81, 0.46, 0.16), seasons.y * seasonal * 0.78);
	COLOR.rgb = mix(COLOR.rgb, vec3(0.47, 0.40, 0.34), seasons.z * seasonal);
}

void fragment() {
	ALBEDO = OUTPUT_IS_SRGB ? COLOR.rgb : pow(COLOR.rgb, vec3(2.2));
	ROUGHNESS = 1.0;
}
