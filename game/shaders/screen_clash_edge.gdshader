shader_type canvas_item;
render_mode unshaded;
uniform float power_level : hint_range(0.0, 1.0) = 0.0;
uniform float balance : hint_range(-1.0, 1.0) = 0.0;
uniform float phase = 0.0;

void fragment() {
	vec2 dist = min(UV, vec2(1.0) - UV) / max(SCREEN_PIXEL_SIZE, vec2(0.000001));
	float edge = min(dist.x, dist.y);
	float seam = 0.50 + 0.40 * clamp(balance, -1.0, 1.0);
	float side = smoothstep(-0.04, 0.04, UV.x - seam);
	float wave = sin((abs(UV.x - seam) + 0.38 * UV.y) * 29.0 - phase);
	float glint = 1.0 - smoothstep(0.4, 2.6, abs(edge - 4.5 - 1.8 * wave));
	float halo = 1.0 - smoothstep(0.0, 27.0, edge);
	vec3 tint = mix(vec3(0.30, 0.89, 1.0), vec3(1.0, 0.53, 0.24), side);
	float a = (glint * 0.43 + halo * 0.13) * (0.78 + 0.22 * wave);
	COLOR = vec4(tint, clamp(a * power_level, 0.0, 0.56));
}
