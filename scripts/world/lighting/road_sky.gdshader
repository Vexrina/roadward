shader_type sky;

uniform sampler2D cloud_noise : repeat_enable, filter_linear_mipmap;
uniform vec4 zenith : source_color;
uniform vec4 horizon : source_color;
uniform vec4 sunlight : source_color;
uniform vec4 cloud_top : source_color;
uniform vec4 cloud_base : source_color;
uniform vec3 solar_direction;
uniform vec3 lunar_direction;
uniform vec2 phase_light;
uniform vec2 wind_offset;
uniform vec2 cirrus_offset;
uniform vec2 detail_offset;
uniform vec2 front_direction = vec2(0.0, -1.0);
uniform float front_strength : hint_range(0.0, 1.0);
uniform float cirrus_amount = 0.0;
uniform float front_spread = 0.0;
uniform float rain_amount = 0.0;
uniform float storm_amount = 0.0;
uniform float distant_flash = 0.0;
uniform float overcast : hint_range(0.0, 1.0);
uniform float night : hint_range(0.0, 1.0);
uniform int detail = 1;

float hash_cell(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

void sky() {
	vec3 ray = EYEDIR;
	float h = max(0.0, ray.y);
	vec3 color = mix(horizon.rgb, zenith.rgb, sqrt(smoothstep(0.0, 0.86, h)));
	float solar = max(0.0, dot(ray, solar_direction));
	color += sunlight.rgb * smoothstep(-0.04, 0.02, solar_direction.y)
		* (0.25 * pow(solar, 14.0) + 0.60 * pow(solar, 230.0)
		+ 1.3 * smoothstep(0.99980, 0.99993, solar));

	if (AT_CUBEMAP_PASS && detail == 0) {
		color = mix(color, cloud_base.rgb, overcast * 0.5);
	} else if (ray.y > 0.0) {
		if (night > 0.0) {
			vec3 cell = ray * 178.0;
			float star = smoothstep(0.974, 0.997, hash_cell(floor(cell)));
			star *= 1.0 - smoothstep(0.14, 0.42, length(fract(cell)-0.5));
			color += vec3(0.52, 0.60, 0.75) * star * night * smoothstep(0.0, 0.18, h);
			vec3 east = normalize(cross(vec3(0.0, 1.0, 0.0), lunar_direction));
			vec3 up = cross(lunar_direction, east);
			vec2 disc = vec2(dot(ray, east), dot(ray, up)) / 0.029;
			float radius2 = dot(disc, disc);
			if (radius2 < 1.0 && dot(ray, lunar_direction) > 0.0) {
				float lit = smoothstep(-0.035, 0.035,
					dot(vec2(disc.x, sqrt(1.0-radius2)), phase_light));
				color = mix(color, vec3(0.79, 0.84, 0.93), night * lit * (1.0-smoothstep(0.91, 1.0, radius2)));
			}
		}
		vec2 plane = ray.xz / (h + 0.16);
		float facing = mix(smoothstep(0.1, 0.83, dot(ray.xz, front_direction)), 1.0, front_spread);
		float front = front_strength * facing;
		if (detail > 0) {
			float cirrus = texture(cloud_noise, plane * vec2(0.065, 0.38) + cirrus_offset).r;
			color = mix(color, cloud_top.rgb, smoothstep(0.45 - cirrus_amount * facing * 0.13, 0.69, cirrus) * (0.27 + 0.56 * cirrus_amount * facing) * smoothstep(0.0, 0.11, h));
		}
		vec2 uv = plane * 0.32 + wind_offset;
		float shape = texture(cloud_noise, uv).r;
		if (detail > 0) {
			vec2 detail_uv = plane * 0.864 + detail_offset + 0.34;
			float footprint = length(fwidth(detail_uv) * vec2(textureSize(cloud_noise, 0)));
			float amount = smoothstep(0.035, 0.20, h) * (1.0 - smoothstep(1.0, 4.0, footprint));
			shape += (texture(cloud_noise, detail_uv).r - 0.5) * (0.18 * amount);
		}
		float edge = 0.59 - 0.19 * overcast - 0.28 * front;
		float cloud = smoothstep(edge, edge + 0.07, shape) * smoothstep(0.0, 0.042, h);
		vec3 lower = mix(cloud_top.rgb, cloud_base.rgb, clamp(0.60 - 1.5*(shape-edge) + 0.42*front + 0.22*overcast, 0.0, 1.0));
		lower *= 1.0 - front * 0.32 - storm_amount * 0.15;
		color = mix(color, lower, cloud * 0.94);
		color = mix(color, cloud_base.rgb, front * (1.0-smoothstep(0.02, 0.24, h)) * 0.77);
		if (detail > 0 && storm_amount > 0.001) {
			float tower_shape = texture(cloud_noise, ray.xz * 1.8 + wind_offset * 0.3).r;
			float tower_height = 0.1 + 0.48 * smoothstep(0.39, 0.72, tower_shape);
			float tower = storm_amount * facing * (1.0 - smoothstep(tower_height - 0.04, tower_height, h));
			color = mix(color, mix(cloud_base.rgb * 0.65, cloud_top.rgb, smoothstep(tower_height - 0.10, tower_height, h)), tower * 0.60);
		}
		float curtain = rain_amount * (0.32 + 0.68 * facing) * (1.0 - smoothstep(0.03, 0.20, h));
		color = mix(color, cloud_base.rgb * 0.70, curtain * 0.52);
		color += distant_flash * facing * cloud * vec3(0.44, 0.49, 0.60);
		// The bottom of a thunderhead must meet the same haze as the ground.
		color = mix(horizon.rgb, color, smoothstep(0.0, 0.065, h));
	} else {
		color = horizon.rgb * (1.0 - 0.48 * smoothstep(0.15, 0.57, -ray.y));
	}
	COLOR = color;
}
