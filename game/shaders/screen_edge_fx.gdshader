shader_type canvas_item;
render_mode unshaded;
uniform sampler2D frame_tex : hint_screen_texture, repeat_disable, filter_linear;
uniform vec2 focus_uv = vec2(0.5);
uniform float intensity : hint_range(0.0, 16.0) = 0.0;
uniform float streaks : hint_range(0.0, 1.0) = 0.0;
uniform float progress : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 pixel = max(SCREEN_PIXEL_SIZE, vec2(0.000001));
	vec2 p = (SCREEN_UV - clamp(focus_uv, vec2(0.25), vec2(0.75))) * vec2(pixel.y / pixel.x, 1.0);
	vec2 direction = p / max(length(p), 0.0001);
	vec2 border = abs(SCREEN_UV * 2.0 - 1.0);
	float edge = smoothstep(0.53, 1.0, max(border.x, border.y));
	vec2 split = direction * pixel * clamp(intensity, 0.0, 16.0) * edge;
	vec3 base = texture(frame_tex, SCREEN_UV).rgb;
	base.r = texture(frame_tex, clamp(SCREEN_UV + split, vec2(0.0), vec2(1.0))).r;
	base.b = texture(frame_tex, clamp(SCREEN_UV - split, vec2(0.0), vec2(1.0))).b;
	// 按角度固定分束，随脉冲向外掠过。中心和准星区域不做分色或提亮。
	float angle = atan(p.y, abs(p.x) < 0.00001 ? 0.00001 : p.x);
	float sector = (angle / 6.2831853 + 0.5) * 112.0;
	float seed = fract(sin(floor(sector) * 91.173) * 4375.13);
	float ray = 1.0 - smoothstep(0.012, 0.075, abs(fract(sector) - 0.5));
	float trail = smoothstep(0.02, 0.21, edge - seed * 0.48 - clamp(progress, 0.0, 1.0) * 0.42);
	float alpha = ray * trail * edge * (0.35 + 0.65 * seed) * clamp(streaks, 0.0, 1.0);
	COLOR = vec4(mix(base, vec3(0.84, 0.94, 1.0), alpha * 0.30), 1.0);
}
