shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;

uniform float u_dim = 1.0;

varying float strength;

void vertex() {
	float sway = sin(TIME * 0.21 + INSTANCE_CUSTOM.x);
	VERTEX.x *= 1.32 - VERTEX.y * 0.68;
	VERTEX.x += VERTEX.y * 1.55 + 0.07 * sway;
	strength = (0.075 + 0.012 * sway) * INSTANCE_CUSTOM.y * u_dim;
}

void fragment() {
	vec2 p = abs(UV * 2.0 - 1.0);
	float edge = 1.0 - smoothstep(0.04, 1.0, p.x);
	ALBEDO = mix(vec3(0.96, 0.76, 0.35), vec3(0.74, 0.82, 0.50), UV.y);
	ALPHA = strength * edge * (1.0 - smoothstep(0.18, 1.0, p.y));
}
