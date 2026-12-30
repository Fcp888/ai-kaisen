shader_type spatial;
render_mode specular_schlick_ggx;
uniform float arena_radius = 25.5;
uniform float u_ring_scale = 1.0;
uniform float u_time = 0.0;
uniform float u_domain = 0.0;
uniform int u_stage_mode = 0;
uniform bool u_low_perf = false;
varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
			   mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) {
	float v = 0.0; float a = 0.5;
	int octaves = u_low_perf ? 2 : 4;
	for (int i = 0; i < octaves; i++) { v += a * noise(p); p = p * 2.03 + 13.1; a *= 0.5; }
	return v;
}

void fragment() {
	vec2 p = wpos.xz;
	float r = length(p);
	float ang = r > 0.0 ? atan(p.y, p.x) : 0.0;
	float n1 = noise(p * 0.35);
	float n2 = noise(p * 2.3);
	float n3 = fbm(p * 0.13);

	vec3 albedo = vec3(0.0);
	vec3 emission = vec3(0.0);
	float metal = 0.2;
	float rough = 0.5;
	float edge = 1.0 - smoothstep(0.0, 0.34, abs(r - (arena_radius - 0.5)));
	float r_norm = clamp(r / max(arena_radius, 1.0), 0.0, 1.0);
	float center_ground = mix(0.88, 1.0, smoothstep(0.10, 0.72, r_norm));
	float edge_trench = (1.0 - smoothstep(0.0, 0.52, abs(r - (arena_radius - 1.15)))) * 0.22;
	vec3 edge_col = vec3(0.35, 0.75, 1.0);

	if (u_stage_mode == 1) {
		// ---- 浮空仙岛：青玉雕纹石台 + 同心云雷纹 + 温润灵脉裂隙 ----
		float tile_r = abs(fract(r * 0.28) - 0.5);
		float tile_a = abs(fract((ang + 3.14159) * 16.0 / 6.28318) - 0.5);
		float seam = (1.0 - smoothstep(0.0, 0.028, tile_r)) * 0.45
				   + (1.0 - smoothstep(0.0, 0.024, tile_a)) * smoothstep(2.8, 6.0, r) * 0.32;
		vec3 base = mix(vec3(0.095, 0.170, 0.175), vec3(0.165, 0.275, 0.255), n1 * 0.48 + n3 * 0.42 + n2 * 0.10);
		base -= vec3(seam * 0.038);
		float vein = 1.0 - smoothstep(0.0, 0.030, abs(fbm(p * 0.48 + 3.7) - 0.5));
		vec3 jade_vein = vec3(0.18, 0.76, 0.62) * vein * 0.20;
		float cr1 = 1.0 - smoothstep(0.0, 0.09, abs(r - 4.5 * u_ring_scale));
		float cr2 = 1.0 - smoothstep(0.0, 0.08, abs(r - 12.5 * u_ring_scale));
		float cr3 = 1.0 - smoothstep(0.0, 0.09, abs(r - 20.5 * u_ring_scale));
		float fret = (1.0 - smoothstep(0.0, 0.015, abs(sin(ang * 8.0)))) * smoothstep(4.6 * u_ring_scale, 5.4 * u_ring_scale, r) * (1.0 - smoothstep(20.0 * u_ring_scale, 21.0 * u_ring_scale, r)) * 0.36;
		vec3 inlay = vec3(0.86, 0.84, 0.62) * (cr1 + cr2 * 0.75 + cr3 * 0.8 + fret);
		edge_col = vec3(0.28, 0.92, 0.72);
		albedo = base + jade_vein * 0.55 + inlay * 0.32;
		emission = jade_vein * 0.38 + inlay * 0.20 + edge_col * edge * 0.42;
		metal = clamp(cr1 + cr2 + cr3, 0.0, 1.0) * 0.36 + 0.10;
		rough = mix(0.36, 0.58, n2);
	} else if (u_stage_mode == 2) {
		// ---- 霓虹算力塔：拉丝钛合金天台 + PCB 电路总线 + 散热格栅 ----
		vec2 gp = abs(fract(p * 0.45) - 0.5);
		float grid_line = 1.0 - smoothstep(0.0, 0.032, min(gp.x, gp.y));
		vec2 sp_cell = floor(p * 0.45);
		float ch = hash(sp_cell);
		vec3 base = mix(vec3(0.036, 0.044, 0.072), vec3(0.060, 0.070, 0.108), ch * 0.55 + n2 * 0.25);
		// PCB 纵横母线脉冲
		float bus_x = (1.0 - smoothstep(0.0, 0.035, abs(fract(p.x * 0.18) - 0.5))) * step(0.45, fract(p.y * 0.11 + ch));
		float bus_z = (1.0 - smoothstep(0.0, 0.035, abs(fract(p.y * 0.18) - 0.5))) * step(0.48, fract(p.x * 0.11 + ch));
		float pulse = 0.55 + 0.45 * sin(u_time * 2.1 + r * 0.35);
		vec3 pcb = mix(vec3(0.22, 0.84, 1.0), vec3(0.76, 0.30, 1.0), 0.5 + 0.5 * sin(ang * 2.0 + r * 0.1)) * (bus_x + bus_z) * pulse * 0.38;
		// 边缘黄黑警示斜纹带
		float hband = (1.0 - smoothstep(0.0, 0.55, abs(r - (arena_radius - 0.85))));
		float chevron = step(0.5, fract((ang * 14.0 + r * 0.8) * 1.2));
		vec3 hazard = vec3(0.92, 0.62, 0.14) * chevron * hband * 0.34;
		float ring_c = (1.0 - smoothstep(0.0, 0.09, abs(r - 5.2 * u_ring_scale))) + (1.0 - smoothstep(0.0, 0.08, abs(r - 13.8 * u_ring_scale))) * 0.7;
		edge_col = mix(vec3(0.72, 0.30, 1.0), vec3(0.22, 0.90, 1.0), 0.5 + 0.5 * sin(u_time * 1.5 + ang * 3.0));
		albedo = base + vec3(0.022, 0.034, 0.062) * grid_line + hazard;
		emission = pcb + vec3(0.28, 0.78, 1.0) * ring_c * 0.30 + edge_col * edge * 0.52;
		metal = 0.68 - grid_line * 0.18;
		rough = mix(0.28, 0.48, ch);
	} else if (u_stage_mode == 3) {
		// ---- 玄冰剑阁：寒玉冰面石板 + 冰裂纹 + 八方霜剑法阵 ----
		float tile_r = abs(fract(r * 0.30) - 0.5);
		float tile_a = abs(fract((ang + 3.14159) * 16.0 / 6.28318) - 0.5);
		float seam = (1.0 - smoothstep(0.0, 0.026, tile_r)) * 0.44
				   + (1.0 - smoothstep(0.0, 0.022, tile_a)) * smoothstep(2.6, 5.8, r) * 0.32;
		vec3 base = mix(vec3(0.045, 0.082, 0.138), vec3(0.095, 0.158, 0.238), n1 * 0.46 + n3 * 0.38 + n2 * 0.16);
		base -= vec3(seam * 0.034);
		float crack = 1.0 - smoothstep(0.0, 0.028, abs(fbm(p * 0.62 + 2.1) - 0.5));
		vec3 frost_vein = vec3(0.42, 0.84, 1.0) * crack * 0.26;
		float sr1 = 1.0 - smoothstep(0.0, 0.09, abs(r - 4.8 * u_ring_scale));
		float sr2 = 1.0 - smoothstep(0.0, 0.08, abs(r - 12.8 * u_ring_scale));
		float sr3 = 1.0 - smoothstep(0.0, 0.09, abs(r - 20.6 * u_ring_scale));
		float blade = (1.0 - smoothstep(0.0, 0.014, abs(sin(ang * 4.0)))) * smoothstep(4.8 * u_ring_scale, 5.6 * u_ring_scale, r) * (1.0 - smoothstep(19.8 * u_ring_scale, 20.8 * u_ring_scale, r)) * 0.38;
		vec3 inlay = vec3(0.56, 0.86, 1.0) * (sr1 + sr2 * 0.8 + sr3 * 0.85 + blade);
		edge_col = vec3(0.44, 0.88, 1.0);
		albedo = base + frost_vein * 0.48 + inlay * 0.28;
		emission = frost_vein * 0.36 + inlay * 0.24 + edge_col * edge * 0.44;
		metal = 0.36 + clamp(sr1 + sr2 + sr3, 0.0, 1.0) * 0.18;
		rough = mix(0.34, 0.56, n2);
	} else if (u_stage_mode == 4) {
		// ---- 青竹林谷：青苔石板 + 暖阳竹影冷暖对照 + 古铜环道 ----
		vec2 tile = p / vec2(2.4, 1.2);
		tile.x += mod(floor(tile.y), 2.0) * 0.5;
		vec2 joint = abs(fract(tile) - 0.5) * vec2(2.4, 1.2);
		float slab = smoothstep(0.012, 0.052, min(1.2 - joint.x, 0.6 - joint.y));
		float path = abs(mod(r + 3.5, 7.0) - 3.5);
		float gold = 1.0 - smoothstep(0.015, 0.055, abs(path - 1.15));
		float shade = smoothstep(0.40, 0.62, n1 * 0.5 + n2 * 0.32 + n3 * 0.18);
		vec3 moss = mix(vec3(0.068, 0.098, 0.078), vec3(0.115, 0.125, 0.102), 1.0 - smoothstep(0.96, 1.15, path));
		vec3 sun_shadow_tint = mix(vec3(1.12, 1.04, 0.88), vec3(0.66, 0.80, 0.84), shade);
		albedo = moss * (0.64 + 0.36 * slab) * sun_shadow_tint;
		edge_col = vec3(0.42, 0.88, 0.52);
		emission = vec3(0.42, 0.27, 0.08) * gold + edge_col * edge * 0.38;
		metal = 0.06 + gold * 0.42;
		rough = 0.76 + n2 * 0.12;
	} else {
		// ---- 星海神殿：深曜石蓝灰大理石 + 暖金青铜罗盘法阵 ----
		float tile_r = abs(fract(r * 0.32) - 0.5);
		float tile_a = abs(fract((ang + 3.14159) * 20.0 / 6.28318) - 0.5);
		float seam = (1.0 - smoothstep(0.0, 0.030, tile_r)) * 0.50
				   + (1.0 - smoothstep(0.0, 0.022, tile_a)) * smoothstep(2.2, 5.5, r) * 0.35;
		vec3 base = mix(vec3(0.042, 0.054, 0.094), vec3(0.078, 0.092, 0.140),
						n1 * 0.50 + n3 * 0.45 + n2 * 0.12);
		base -= vec3(seam * 0.032);
		float vein = 1.0 - smoothstep(0.0, 0.035, abs(fbm(p * 0.55 + 7.3) - 0.5));
		vec3 lazuli = vec3(0.10, 0.34, 0.55) * vein * 0.28;
		float ring1 = 1.0 - smoothstep(0.0, 0.10, abs(r - 4.0 * u_ring_scale));
		float ring2 = 1.0 - smoothstep(0.0, 0.09, abs(r - 11.0 * u_ring_scale));
		float ring3 = 1.0 - smoothstep(0.0, 0.09, abs(r - 18.0 * u_ring_scale));
		float ring4 = 1.0 - smoothstep(0.0, 0.10, abs(r - 24.5 * u_ring_scale));
		float rings = ring1 + ring2 * 0.85 + ring3 * 0.85 + ring4;
		float spokes = (1.0 - smoothstep(0.0, 0.010, abs(sin(ang * 6.0))))
					 * smoothstep(4.2 * u_ring_scale, 5.0 * u_ring_scale, r) * (1.0 - smoothstep(24.2 * u_ring_scale, 24.9 * u_ring_scale, r)) * 0.55;
		float star_mask = 1.0 - smoothstep(3.92, 4.05, r);
		float star_r = 2.5 + 1.1 * abs(cos(ang * 4.0));
		float star_edge = (1.0 - smoothstep(0.0, 0.10, abs(r - star_r))) * star_mask;
		float star_core = 1.0 - smoothstep(0.0, 0.55, r);
		float rang = ang - u_time * 0.18;
		float rune_seg = floor(rang * 2.549);
		float runes = (1.0 - smoothstep(0.0, 0.06, abs(r - 1.55)))
					* step(0.45, fract(rang * 2.549))
					* (0.65 + 0.35 * sin(u_time * 2.2 + rune_seg * 1.7));
		float ring_inner = 1.0 - smoothstep(0.0, 0.05, abs(r - 0.85));
		vec3 gold = vec3(0.95, 0.72, 0.32);
		vec3 inlay = gold * (rings * 0.85 + spokes + star_edge + ring_inner * 0.9);
		vec3 rune_glow = vec3(1.00, 0.82, 0.45) * (runes * 0.95 + star_core * 0.30);
		edge_col = mix(vec3(0.35, 0.75, 1.0), vec3(0.78, 0.36, 1.0), 0.5 + 0.5 * sin(u_time * 1.6 + ang * 4.0));
		albedo = base + inlay * 0.48 + lazuli;
		emission = inlay * 0.62 + rune_glow + edge_col * edge * (0.68 + 0.28 * sin(u_time * 2.4)) + lazuli * 0.65;
		metal = clamp(rings + spokes + star_edge, 0.0, 1.0) * 0.74 + 0.14;
		rough = mix(0.36, 0.62, n2) - clamp(rings + spokes, 0.0, 1.0) * 0.16;
	}

	albedo *= center_ground * (1.0 - edge_trench);

	if (u_domain > 0.001) {
		vec3 void_base = mix(vec3(0.014, 0.018, 0.032), vec3(0.030, 0.038, 0.062), n1 * 0.55);
		vec3 void_em = edge_col * edge * 0.25;
		albedo = mix(albedo, void_base, u_domain);
		emission = mix(emission, void_em, u_domain);
	}

	if (!u_low_perf) {
		float e = 0.06;
		float nx = noise(p * 2.6 + vec2(e, 0.0)) - noise(p * 2.6 - vec2(e, 0.0));
		float nz = noise(p * 2.6 + vec2(0.0, e)) - noise(p * 2.6 - vec2(0.0, e));
		vec3 wn = normalize(vec3(nx * 1.6, 1.0, nz * 1.6));
		NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	}

	ALBEDO = min(albedo, vec3(0.86));
	METALLIC = metal;
	ROUGHNESS = rough;
	EMISSION = emission;
}
