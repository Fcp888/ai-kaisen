// Anime impact invert flash frame (inspired by GDQuest InvertedColorsDemo, MIT).
// Driven by ScreenFxLayer for 1~3 frame bursts on domain shatter / KO finish.
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D SCREEN_TEXTURE : hint_screen_texture, repeat_disable, filter_linear;
uniform float strength : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec4 src = texture(SCREEN_TEXTURE, SCREEN_UV);
	float s = clamp(strength, 0.0, 1.0);
	// Keep central reticle zone slightly softer so crosshair readability stays intact.
	float dist_center = length(SCREEN_UV - vec2(0.5));
	float reticle_guard = mix(0.72, 1.0, smoothstep(0.02, 0.14, dist_center));
	float k = s * reticle_guard;
	// Crisp inverted tone + subtle high-contrast lift (restrained so it never blinds).
	vec3 inv = vec3(1.0) - src.rgb;
	vec3 contrasted = clamp((inv - vec3(0.5)) * 1.18 + vec3(0.54), vec3(0.0), vec3(1.0));
	vec3 out_rgb = mix(src.rgb, contrasted, k);
	COLOR = vec4(out_rgb, 1.0);
}
