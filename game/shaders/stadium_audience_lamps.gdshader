shader_type spatial;
render_mode unshaded, cull_disabled;

varying float v_phase;
varying vec3 v_col;

void vertex() {
	v_phase = INSTANCE_CUSTOM.x;
	v_col = COLOR.rgb;
}

void fragment() {
	float pulse = 0.55 + 0.45 * sin(TIME * (1.1 + v_phase) + v_phase * 40.0);
	ALBEDO = v_col * (0.45 + pulse * 0.9);
}
