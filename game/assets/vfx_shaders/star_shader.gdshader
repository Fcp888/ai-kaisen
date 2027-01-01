shader_type spatial;

uniform vec3 albedo : source_color = vec3(1.0);
uniform float specular : hint_range(0.0, 1.0, 0.1) = 0.65;
uniform float roughness : hint_range(0.0, 1.0, 0.1) = 0.65;
uniform float metallic : hint_range(0.0, 1.0, 0.1) = 0.65;

uniform vec2 uv_scale = vec2(1.0);

group_uniforms glitter;
uniform float noise_density : hint_range(4.0, 128.0, 1.0) = 48.0;
uniform float glitter_glow_intensity = 1.0;

group_uniforms shimmer;
uniform float shimmer_glow_intensity : hint_range(0.0, 2.0, 0.1) = 1.0;
uniform float fresnel_power : hint_range(0.5, 4.0, 0.1) = 2.0;

float fresnel(vec3 normal, vec3 view, float amount) {
	return pow(1.0 - clamp(dot(normal, view), 0.0, 1.0), amount);
}

vec3 hash23(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yxz + 33.33);
	return fract((p3.xxy + p3.yzz) * p3.zyx);
}

vec3 value_noise3(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	vec3 a = hash23(i);
	vec3 b = hash23(i + vec2(1.0, 0.0));
	vec3 c = hash23(i + vec2(0.0, 1.0));
	vec3 d = hash23(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

vec3 hsv2rgb(vec3 c) {
	vec4 K = vec4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
	vec3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
	return c.z * mix(K.xxx, clamp(p - K.xxx, 0.0, 1.0), c.y);
}

void fragment() {
	float f = fresnel(NORMAL, VIEW, fresnel_power);
	float t = mod(TIME * 0.25, 1.0);
	vec3 raw_noise = value_noise3(UV * uv_scale * noise_density);
	vec3 directions = smoothstep(vec3(0.15), vec3(0.85), raw_noise);

	vec3 world_normal = NORMAL * mat3(INV_VIEW_MATRIX);
	float glitter_mask = clamp(dot(directions - 0.85, 1.0 - world_normal), 0.0, 1.0);
	vec3 shimmer = hsv2rgb(vec3(NORMAL.z + NORMAL.y + t, 0.6, 0.8));

	ALBEDO = albedo;
	EMISSION = shimmer * f * shimmer_glow_intensity;
	SPECULAR = specular;
	ROUGHNESS = roughness;
	METALLIC = metallic;
	// Add glitters
	EMISSION += shimmer * ((1.0 - f) * glitter_mask) * glitter_glow_intensity;
}
