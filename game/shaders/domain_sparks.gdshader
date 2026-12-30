shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled;
uniform vec4 pigment : source_color;
uniform float opacity;
void fragment() {
	vec2 p = abs(UV * 2.0 - 1.0);
	float d = p.x + p.y;
	float aa = clamp(fwidth(d) * 0.5, 0.01, 0.22);
	float edge = smoothstep(0.68 - aa, 0.68 + aa, d);
	ALBEDO = min(mix(pigment.rgb, vec3(0.95, 0.76, 0.32), edge), vec3(0.95));
	ALPHA = opacity * (1.0 - smoothstep(1.0 - aa, 1.0 + aa, d));
}
