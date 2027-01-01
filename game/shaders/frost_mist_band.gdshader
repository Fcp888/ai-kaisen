shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never;

varying vec3 local_pos;

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	float a = atan(local_pos.z, local_pos.x);
	float wave = sin(7.0 * a - TIME * 0.23);
	float ripple = sin(13.0 * a + TIME * 0.17);
	float y = local_pos.y - 0.06 * wave - 0.035 * ripple;
	ALBEDO = vec3(0.15, 0.26, 0.39);
	ALPHA = (0.11 + 0.02 * wave + 0.01 * ripple) * (1.0 - smoothstep(0.04, 0.40, abs(y)));
}
