shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

varying vec4 v_instance_color;
varying float v_fade;
varying float v_heat;

void vertex() {
	v_instance_color = COLOR;
	v_fade = clamp(INSTANCE_CUSTOM.y, 0.0, 1.0);
	v_heat = clamp(INSTANCE_CUSTOM.x, 0.0, 1.0);
}

void fragment() {
	vec2 centered = UV * 2.0 - 1.0;
	float radius = dot(centered, centered);
	float soft = clamp(1.0 - radius, 0.0, 1.0);
	float alpha = v_instance_color.a * v_fade * soft * soft;
	ALBEDO = v_instance_color.rgb;
	EMISSION = v_instance_color.rgb * (0.08 + v_heat * 0.25);
	ALPHA = clamp(alpha, 0.0, 1.0);
}
