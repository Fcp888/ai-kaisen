shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

uniform vec4 u_color : source_color = vec4(0.5, 0.9, 1.0, 1.0);
uniform float u_alpha = 0.55;
uniform float u_mode = 0.0;
uniform float u_glow = 0.0;
uniform float u_pulse = 0.0;

void fragment() {
	if (u_mode > 0.5) {
		float ndv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
		float rim = pow(1.0 - ndv, 2.5);
		float facing = FRONT_FACING ? 1.0 : 0.0;
		ALBEDO = u_color.rgb * 1.25;
		ALPHA = rim * u_alpha * facing;
	} else {
		vec2 p = UV * 2.0 - vec2(1.0);
		float r = length(p);
		float ring_r = 0.76;
		float d = abs(r - ring_r);
		float core = 1.0 - smoothstep(0.008, 0.028, d);
		float halo = (1.0 - smoothstep(0.018, 0.165, d)) * (0.34 + 0.14 * u_glow + 0.10 * u_pulse);
		float inner_fill = smoothstep(0.36, ring_r, r) * (1.0 - smoothstep(ring_r, 0.82, r)) * (0.11 + 0.06 * u_glow);
		float edge_fade = 1.0 - smoothstep(0.90, 1.0, r);
		float mask = clamp(core * 0.86 + halo + inner_fill, 0.0, 1.0) * edge_fade;
		ALBEDO = mix(u_color.rgb, vec3(1.0), core * (0.34 + 0.18 * u_glow));
		ALPHA = mask * u_alpha;
	}
}
