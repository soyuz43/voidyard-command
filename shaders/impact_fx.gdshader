shader_type spatial;
render_mode unshaded, cull_back, blend_mix;

uniform vec3 hot_color : source_color;
uniform float emission_energy = 1.1;
uniform float heat_mix = 0.68;

varying vec4 v_instance_color;
varying float v_heat;
varying float v_fade;

void vertex() {
	v_instance_color = COLOR;
	v_heat = clamp(INSTANCE_CUSTOM.x, 0.0, 1.0);
	v_fade = clamp(INSTANCE_CUSTOM.y, 0.0, 1.0);
}

void fragment() {
	vec3 base = v_instance_color.rgb;
	vec3 lit = mix(base, hot_color, v_heat * heat_mix);
	ALBEDO = lit;
	EMISSION = hot_color * (v_heat * emission_energy) + base * 0.08;
	ALPHA = clamp(v_instance_color.a * v_fade, 0.0, 1.0);
}
