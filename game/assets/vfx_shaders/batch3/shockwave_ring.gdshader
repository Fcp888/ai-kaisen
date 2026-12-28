// Source: https://godotshaders.com/shader/shockwave-ring-shader-expanding-ground-blast/
// License: MIT (godotshaders.com)
// Shockwave Ring Shader (Expanding Ground Blast) for Godot 4
// MIT License. Copyright (c) 2026 gennai (https://gennai.itch.io)
//
// An expanding ring of force for ground slams, explosions, landings and boss attacks. Put it
// on a flat PlaneMesh lying on the ground (or a QuadMesh turned to face up), slightly above
// the floor, and animate progress from 0 to 1 over about 0.6 to 1.2 seconds. The ring starts
// thick and bright, thins out as it travels, leaves a fading glow behind it, and shoots
// short streaks outward. The size of the ring is the size of the mesh: a 10 x 10 plane gives
// a ring that ends 5 metres from the middle.
//
// Change ring_color and trail_color for the look. Raise intensity above 1 to bloom with Glow.
// seed changes the streaks. It is additive, so it needs a dark enough floor. No textures: the
// noise is computed in the shader, so it looks the same on every renderer.
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

group_uniforms wave;
// 0 = the blast starts, 1 = the ring is gone. Animate this.
uniform float progress : hint_range(0.0, 1.0) = 0.3;
// How wide the ring is at the start, as a fraction of the radius.
uniform float thickness : hint_range(0.01, 0.4) = 0.12;
// How long the glow behind the ring is.
uniform float trail : hint_range(0.0, 1.0) = 0.5;
// Streaks that shoot outward from the ring.
uniform float streaks : hint_range(0.0, 1.0) = 0.6;
uniform float streak_count : hint_range(8.0, 120.0) = 48.0;
uniform float seed : hint_range(0.0, 100.0) = 0.0;

group_uniforms look;
uniform vec4 ring_color : source_color = vec4(1.0, 0.95, 0.8, 1.0);
uniform vec4 trail_color : source_color = vec4(1.0, 0.45, 0.1, 1.0);
uniform float intensity : hint_range(0.0, 8.0) = 3.0;

float sw_hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float sw_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(sw_hash(i), sw_hash(i + vec2(1.0, 0.0)), f.x),
			mix(sw_hash(i + vec2(0.0, 1.0)), sw_hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	float a = atan(p.y, p.x);
	float e = 1.0 - pow(1.0 - progress, 2.6);
	float rr = e * 0.96;
	float th = thickness * (1.0 - 0.8 * progress) + 0.004;
	float d = r - rr;
	// Rough edge so the ring is not a perfect circle.
	float ang = a * 3.0 + seed;
	float wob = (sw_noise(vec2(ang * 2.0, progress * 3.0 + seed)) - 0.5) * 0.05 * (0.3 + progress);
	d += wob;
	float ringcore = exp(-pow(d / th, 2.0));
	float behind = d < 0.0 ? exp(d / (0.05 + trail * 0.35)) : 0.0;
	behind *= smoothstep(0.0, 0.1, r);
	float cell = floor((a / 6.2832 + 0.5) * streak_count);
	float sr = sw_hash(vec2(cell, seed));
	float len = (0.06 + sr * 0.3) * streaks;
	float st = (d < 0.0 && d > -len) ? (1.0 + d / len) : 0.0;
	st *= step(0.45, sr) * (0.5 + 0.5 * sw_hash(vec2(cell, 9.0))) * streaks;
	float fade = (1.0 - progress * progress) * (1.0 - smoothstep(0.8, 1.0, r));
	vec3 c = ring_color.rgb * ringcore + trail_color.rgb * (behind * 0.7 + st * 0.9);
	ALBEDO = c * intensity * fade;
	ALPHA = clamp(ringcore + behind * 0.7 + st, 0.0, 1.0) * fade;
}
