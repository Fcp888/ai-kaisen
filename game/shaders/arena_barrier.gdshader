shader_type spatial;
render_mode cull_disabled, blend_add, unshaded, depth_draw_never;
uniform float u_time = 0.0;
uniform vec3 u_accent = vec3(0.25, 0.68, 1.0);
uniform float u_band_repeat = 24.0;
uniform int u_stage_mode = 0;
void fragment() {
	float h = clamp(UV.y, 0.0, 1.0);
	float fade = pow(1.0 - h, 2.2) * 0.42;
	float band = 1.0 - smoothstep(0.0, 0.08, abs(fract(UV.x * u_band_repeat) - 0.5));
	float scan = 0.65 + 0.35 * sin(h * 26.0 - u_time * 3.0);
	vec3 top_col = (u_stage_mode == 1) ? vec3(0.84, 0.94, 0.72) : ((u_stage_mode == 2) ? vec3(0.76, 0.32, 1.0) : ((u_stage_mode == 3) ? vec3(0.56, 0.84, 1.0) : vec3(0.82, 0.35, 1.0)));
	if (u_stage_mode == 4) { top_col = vec3(0.92, 0.72, 0.34); }
	vec3 col = mix(u_accent, top_col, h);
	ALBEDO = min(col * (0.4 + 0.6 * band) * scan, vec3(0.90));
	ALPHA = clamp(fade * (0.36 + 0.56 * band), 0.0, 0.42);
}
