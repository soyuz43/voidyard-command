shader_type spatial;
render_mode unshaded, cull_back;

uniform vec3 surface_color : source_color;
uniform vec3 highland_color : source_color;
uniform vec3 cloud_color : source_color;
uniform vec3 night_color : source_color;
uniform vec3 atmosphere_color : source_color;
uniform vec3 sun_direction = vec3(-0.34, 0.58, 0.74);
uniform float surface_noise_scale = 2.2;
uniform float mottling_scale = 7.5;
uniform float cloud_scale = 4.1;
uniform float cloud_strength = 0.46;
uniform float terminator_softness = 0.24;

varying vec3 v_world_normal;
varying vec3 v_world_pos;
varying vec3 v_local_dir;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float value_noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
	float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash13(i + vec3(1.0, 1.0, 1.0));
	float nx00 = mix(n000, n100, f.x);
	float nx10 = mix(n010, n110, f.x);
	float nx01 = mix(n001, n101, f.x);
	float nx11 = mix(n011, n111, f.x);
	float nxy0 = mix(nx00, nx10, f.y);
	float nxy1 = mix(nx01, nx11, f.y);
	return mix(nxy0, nxy1, f.z);
}

float fbm(vec3 p) {
	float total = 0.0;
	float amplitude = 0.55;
	float frequency = 1.0;
	for (int i = 0; i < 4; i++) {
		total += value_noise(p * frequency) * amplitude;
		p += vec3(1.7, 9.2, 3.1);
		frequency *= 2.03;
		amplitude *= 0.5;
	}
	return total;
}

void vertex() {
	v_local_dir = normalize(VERTEX);
	v_world_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 p = v_local_dir;
	float terrain = fbm(p * surface_noise_scale + vec3(4.1, 2.7, 8.3));
	float mottle = fbm(p * mottling_scale + vec3(11.2, 5.6, 1.9));
	float cloud = fbm(p * cloud_scale + vec3(2.3, 7.1, 13.7));
	float land = smoothstep(0.48, 0.62, terrain);
	vec3 base = mix(surface_color, highland_color, land * (0.52 + 0.48 * mottle));
	base *= 0.82 + 0.36 * mottle;
	float cloud_amount = smoothstep(0.55, 0.76, cloud) * cloud_strength;
	base = mix(base, cloud_color, cloud_amount);

	vec3 normal = normalize(v_world_normal);
	vec3 to_sun = normalize(sun_direction);
	float ndl = dot(normal, to_sun);
	float day = smoothstep(-terminator_softness, terminator_softness, ndl);
	float direct = pow(max(ndl, 0.0), 0.85);
	vec3 lit = base * (0.17 + 1.23 * direct);
	vec3 shadow = night_color * (0.65 + 0.45 * mottle);
	vec3 color = mix(shadow, lit, day);

	vec3 view_dir = normalize(CAMERA_POSITION_WORLD - v_world_pos);
	float fresnel = pow(1.0 - clamp(abs(dot(normal, view_dir)), 0.0, 1.0), 3.0);
	color += atmosphere_color * fresnel * 0.30 * day;
	ALBEDO = color;
}
