shader_type spatial;
render_mode unshaded;
uniform float u_dim = 1.0;
varying vec3 guide;
varying float pulse;
void vertex() {
	guide = mix(vec3(0.03, 0.78, 0.90), vec3(0.90, 0.08, 0.62), INSTANCE_CUSTOM.y) * u_dim;
	pulse = 0.32 + 0.16 * sin(INSTANCE_CUSTOM.x - TIME * 2.1);
}
void fragment() {
	ALBEDO = guide * 0.52;
	EMISSION = guide * pulse;
}
