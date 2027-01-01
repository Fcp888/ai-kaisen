// Procedural 2D burn-edge dissolve shader for DomainCutin banner exit.
// Reference: gdq3d:Dissolve2DDemo (MIT) — zero external textures, pure procedural value noise.
shader_type canvas_item;
render_mode unshaded;

uniform float dissolve_amount : hint_range(0.0, 1.0) = 0.0;
uniform vec3 burn_color = vec3(1.0, 0.72, 0.25);
uniform float burn_width : hint_range(0.02, 0.35) = 0.14;
uniform float noise_scale : hint_range(8.0, 160.0) = 34.0;
uniform float burn_intensity : hint_range(0.5, 3.5) = 1.75;

varying vec2 v_local_pos;

void vertex() {
	v_local_pos = VERTEX;
}

float hash21(vec2 p) {
	vec2 q = fract(p * vec2(127.1, 311.7));
	q += dot(q, q + 34.53);
	return fract(q.x * q.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm_noise(vec2 p) {
	float n0 = value_noise(p);
	float n1 = value_noise(p * 2.13 + vec2(17.3, 9.2));
	return n0 * 0.68 + n1 * 0.32;
}

void fragment() {
	vec4 base = COLOR;
	if (dissolve_amount > 0.001 && base.a > 0.001) {
		float progress = clamp(dissolve_amount, 0.0, 1.0);
		float scale_px = max(noise_scale, 4.0);
		vec2 sample_p = vec2(v_local_pos.x / (scale_px * 1.35), v_local_pos.y / scale_px);
		float noise_val = fbm_noise(sample_p);

		float bw = max(burn_width, 0.02);
		float threshold = mix(-bw - 0.04, 1.0 + bw + 0.04, progress);
		float delta = noise_val - threshold;

		// All smoothstep(a, b, x) calls strictly enforce a < b.
		float mask = smoothstep(-0.035, 0.035, delta);
		float edge_fade = 1.0 - smoothstep(0.0, bw, delta);
		float core_fade = 1.0 - smoothstep(0.0, bw * 0.45, delta);

		float edge_band = mask * edge_fade;
		float hot_core = mask * core_fade;

		vec3 ember = mix(burn_color, vec3(1.0, 0.96, 0.88), hot_core * 0.65) * burn_intensity;
		vec3 out_rgb = mix(base.rgb, ember, clamp(edge_band * 0.92, 0.0, 1.0));
		COLOR = vec4(out_rgb, base.a * mask);
	}
}
