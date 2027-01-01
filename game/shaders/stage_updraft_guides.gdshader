shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

uniform float u_time = 0.0;
uniform bool low_perf = false;
uniform vec3 inlay = vec3(0.93, 0.70, 0.35);

void vertex() {
	float radius = INSTANCE_CUSTOM.x;
	float dim = INSTANCE_CUSTOM.y;
	float surge = INSTANCE_CUSTOM.z;
	float dist = length(MODELVIEW_MATRIX[3].xyz);
	float far_mix = smoothstep(14.0, 58.0, dist);
	float clear_view = smoothstep(2.8, 9.0, dist);
	float phase = u_time * 0.85 + float(INSTANCE_ID) * 0.37;
	vec3 tint = min(COLOR.rgb, vec3(0.94));
	float opacity = 0.0;
	if (UV.x < 0.5) {
		VERTEX.xz *= radius;
		VERTEX.y = 0.12;
		opacity = 0.72 + 0.09 * sin(phase * 3.0) + surge * 0.35;
	} else if (UV.x < 1.5) {
		float t = fract(phase + UV.y);
		// 断弧的缺口随风旋转，入场淡入、顶端消隐，避免循环瞬间整圈跳亮。
		float turn = phase * 0.82 + UV.y * 1.57;
		vec2 axis = vec2(cos(turn), sin(turn));
		VERTEX.xz = mat2(axis, vec2(-axis.y, axis.x)) * VERTEX.xz;
		VERTEX.y = 0.28 + t * (2.85 + far_mix) + (length(VERTEX.xz) - 0.96);
		VERTEX.xz *= radius * (0.76 + t * 0.20);
		float envelope = smoothstep(0.0, 0.13, t) * (1.0 - smoothstep(0.32, 1.0, t));
		opacity = envelope * (0.12 + clear_view * 0.23 + far_mix * 0.13 + surge);
	} else if (UV.x < 2.5) {
		// 低配将风带收成退化三角形，保留完整的弹跳提示。
		if (low_perf) {
			VERTEX = vec3(0.0);
		} else {
			float c = cos(phase);
			float s = sin(phase);
			VERTEX.xz = mat2(vec2(c, s), vec2(-s, c)) * VERTEX.xz * radius;
			VERTEX.y = 0.20 + UV.y * (2.8 + far_mix);
			opacity = (1.0 - UV.y) * 0.22 * clear_view;
		}
	} else if (UV.x < 3.5) {
		// 只旋转箭头朝向镜头。近景让出角色头顶，远景放大，始终接受场景深度遮挡。
		float lift = 2.84 + far_mix * 1.4 + 0.10 * sin(phase * 4.0);
		vec3 facing = INV_VIEW_MATRIX[0].xyz * VERTEX.x + INV_VIEW_MATRIX[1].xyz * VERTEX.y;
		VERTEX = vec3(0.0, lift, 0.0) + facing * (0.72 + far_mix * 1.08);
		tint = mix(vec3(0.022, 0.045, 0.082), mix(tint, vec3(1.0), 0.22), UV.y);
		opacity = clear_view * (0.58 + 0.31 * far_mix);
	} else {
		VERTEX.xz *= radius;
		VERTEX.y = 0.008;
		tint = mix(tint, inlay, 0.65);
		opacity = 0.21 + surge * 0.48;
	}
	COLOR = vec4(tint, opacity * dim);
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ALPHA = COLOR.a;
}
