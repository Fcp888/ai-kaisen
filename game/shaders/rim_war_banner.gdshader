shader_type spatial;
render_mode cull_disabled;

uniform vec4 banner_color : source_color = vec4(0.75, 0.18, 0.22, 1.0);
uniform vec4 accent_color : source_color = vec4(0.95, 0.80, 0.45, 1.0);
uniform float u_phase = 0.0;

varying float v_shade;

void vertex() {
	float amp = UV.y * UV.y;
	float w1 = sin(TIME * 1.7 + u_phase + UV.y * 4.5 + UV.x * 2.0);
	float w2 = sin(TIME * 2.9 + u_phase * 1.7 + UV.y * 8.0) * 0.35;
	VERTEX.z += (w1 * 0.28 + w2 * 0.12) * amp;
	VERTEX.x += sin(TIME * 1.1 + u_phase) * 0.06 * amp;
	v_shade = 0.82 + 0.18 * cos(TIME * 1.7 + u_phase + UV.y * 4.5 + UV.x * 2.0);
}

void fragment() {
	float border = step(UV.x, 0.07) + step(0.93, UV.x) + step(0.90, UV.y);
	vec2 c = UV - vec2(0.5, 0.36);
	float sigil = 1.0 - smoothstep(0.0, 0.030, abs(length(c * vec2(1.0, 1.45)) - 0.16));
	vec3 col = banner_color.rgb * v_shade;
	col = mix(col, accent_color.rgb, clamp(border * 0.85 + sigil, 0.0, 1.0));
	ALBEDO = col;
	ROUGHNESS = 0.75;
	EMISSION = accent_color.rgb * sigil * 0.55;
}
