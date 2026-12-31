shader_type spatial;

uniform bool metal = false;
uniform bool backlit = false;

void vertex() {
	// glTF stores linear RGB. The Compatibility renderer shades in sRGB.
	if (OUTPUT_IS_SRGB) {
		vec3 c = COLOR.rgb;
		COLOR.rgb = mix(12.92 * c, 1.055 * pow(c,vec3(1.0 / 2.4)) - 0.055, step(vec3(.0031308), c));
	}
}

void fragment() {
	ALBEDO = backlit ? vec3(0.0) : COLOR.rgb;
	EMISSION = backlit ? COLOR.rgb : vec3(0.0);
	SPECULAR = backlit ? 0.0 : 0.5;
	METALLIC = metal ? 0.29 : 0.02;
	ROUGHNESS = metal ? 0.34 : 0.68;
}
