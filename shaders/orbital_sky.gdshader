shader_type sky;

uniform vec3 deep_color : source_color;
uniform vec3 horizon_color : source_color;
uniform vec3 star_color : source_color;
uniform vec3 star_bright_color : source_color;
uniform float star_scale = 74.0;
uniform float star_density = 0.018;
uniform float star_bright_density = 0.0022;
uniform float star_brightness = 1.25;
uniform float twinkle_strength = 0.16;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

vec3 hash33(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx);
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float horizon_band = exp(-abs(dir.y) * 3.4);
	vec3 col = mix(deep_color, horizon_color, horizon_band * 0.78);

	vec3 p = dir * star_scale;
	vec3 cell = floor(p);
	vec3 local = fract(p) - 0.5;
	vec3 jitter = hash33(cell) - 0.5;
	float radius = length(local + jitter * 0.52);
	float hash_value = hash13(cell);
	float seed_twinkle = 0.5 + 0.5 * sin(TIME * 1.1 + hash_value * 43.0);
	float twinkle = 1.0 - twinkle_strength * seed_twinkle;

	float star = 0.0;
	if (hash_value > 1.0 - star_density) {
		float size = mix(0.10, 0.18, hash13(cell + 17.3));
		star = smoothstep(size, size * 0.12, radius) * (0.55 + 0.45 * hash13(cell + 7.1));
	}

	float bright = 0.0;
	if (hash_value > 1.0 - star_bright_density) {
		float bright_size = mix(0.19, 0.29, hash13(cell + 53.2));
		bright = smoothstep(bright_size, 0.0, radius);
	}

	col += star_color * star_brightness * star * twinkle;
	col += star_bright_color * star_brightness * 1.55 * bright * twinkle;
	COLOR = col;
}
