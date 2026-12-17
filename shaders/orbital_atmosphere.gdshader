shader_type spatial;
render_mode unshaded, cull_front, blend_add, depth_draw_never;

uniform vec3 color : source_color;
uniform float energy = 0.72;
uniform float rim_power = 3.2;
uniform vec3 sun_direction = vec3(-0.34, 0.58, 0.74);

varying vec3 v_world_normal;
varying vec3 v_world_pos;

void vertex() {
	v_world_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 normal = normalize(v_world_normal);
	vec3 view_dir = normalize(CAMERA_POSITION_WORLD - v_world_pos);
	float limb = pow(1.0 - clamp(abs(dot(normal, view_dir)), 0.0, 1.0), rim_power);
	float sun_facing = smoothstep(-0.25, 0.45, dot(normal, normalize(sun_direction)));
	float amount = clamp(limb * mix(0.16, 1.0, sun_facing) * energy, 0.0, 1.0);
	ALBEDO = color;
	ALPHA = amount;
}
