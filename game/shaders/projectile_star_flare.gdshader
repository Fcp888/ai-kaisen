shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

uniform float u_time = 0.0;
uniform vec4 u_col : source_color = vec4(0.82, 0.48, 1.0, 1.0);

void vertex() {
	mat4 bb = mat4(
		vec4(normalize(INV_VIEW_MATRIX[0].xyz), 0.0),
		vec4(normalize(INV_VIEW_MATRIX[1].xyz), 0.0),
		vec4(normalize(INV_VIEW_MATRIX[2].xyz), 0.0),
		MODEL_MATRIX[3]
	);
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * bb;
	MODELVIEW_MATRIX[0].xyz *= sx;
	MODELVIEW_MATRIX[1].xyz *= sy;
}

void fragment() {
	vec2 c = UV - 0.5;
	float d = length(c);
	float core = exp(-d * 9.0);
	float flare = max(exp(-abs(c.x) * 26.0), exp(-abs(c.y) * 26.0)) * exp(-d * 4.5);
	float tw = 0.85 + 0.15 * sin(u_time * 10.0);
	float a = clamp((core * 1.1 + flare * 0.9) * tw, 0.0, 1.0);
	vec3 col = mix(u_col.rgb, vec3(1.0, 0.85, 1.0), core * 0.7);
	ALBEDO = col * 0.94;
	ALPHA = a * u_col.a * 0.82;
}
