shader_type spatial;

void fragment() {
	// Blender exports linear vertex colours, including the enamel and glass.
	ALBEDO = OUTPUT_IS_SRGB ? pow(COLOR.rgb, vec3(1.0 / 2.2)) : COLOR.rgb;
	ROUGHNESS = 0.91;
}
