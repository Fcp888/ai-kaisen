extends CanvasLayer
class_name ScreenFxLayer
## 全屏脉冲层：冲击波 / 径向模糊 / 故障抖动（batch3 MIT），边缘色散、速度线与对顶光带。
## layer=0：位于 3D 画面之上、常规 HUD(1) 与 DomainCutin(40) 之下；全程 MOUSE_FILTER_IGNORE 不阻挡点击。
## 闲时 visible=false 且 _process 关闭 → 0 GPU 开销；无头 / 低配自动跳过渲染，
## 但全部公开方法仍可安全调用（逻辑脉冲照常计时衰减，供 QA 断言触发与自然归零）。
## 计时统一由 _process(delta) 驱动，绝不创建 Tween；重复触发只重置脉冲，不叠加爆炸。

const SHADER_PATHS := {
	"shockwave": "res://assets/vfx_shaders/batch3/shockwave.gdshader",
	"radial_blur": "res://assets/vfx_shaders/batch3/radial_blur.gdshader",
	"glitch": "res://assets/vfx_shaders/batch3/glitch.gdshader",
	"invert": "res://shaders/impact_invert.gdshader",
}
## 速度线和色散共享一次屏幕拷贝。对顶细边只做透明叠绘，无需抓取屏幕。
const EFFECT_ORDER: Array[String] = ["shockwave", "radial_blur", "chromatic", "glitch", "clash", "invert"]
const EDGE_SHADER := """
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
"""
const CLASH_SHADER := """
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
"""

## 低配探针：由 ArenaMain 注入 _is_low_perf（真实源为 SettingsPanel.perf_mode_enabled）。
var low_perf_probe: Callable = Callable()

var _root: Control = null
var _copies: Dictionary = {}
var _rects: Dictionary = {}
var _mats: Dictionary = {}
var _pulses: Dictionary = {}
var _headless := false
var _last_dashes := 0
var _was_dodging := false
var _was_clash: bool = false
var _was_ko: bool = false
var _pulse_wait := 0.0
var _launch_stamps: Dictionary = {}

func _ready() -> void:
	layer = 0
	_headless = DisplayServer.get_name() == "headless"
	_build_nodes()
	visible = false
	set_process(false)
	var arena := get_parent() as ArenaMain
	if arena != null:
		for fighter in arena.fighters:
			if not ArenaMain._live(fighter):
				continue
			fighter.combo_changed.connect(_on_combo_changed)
			if fighter.is_local_player:
				_last_dashes = fighter.air_dashes_left
				fighter.air_charges_changed.connect(_on_air_charges)

func _build_nodes() -> void:
	_root = Control.new()
	_root.name = "ScreenFxRoot"
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	for key: String in EFFECT_ORDER:
		var shader: Shader
		if key == "chromatic" or key == "clash":
			shader = Shader.new()
			shader.code = EDGE_SHADER if key == "chromatic" else CLASH_SHADER
		else:
			var path: String = str(SHADER_PATHS.get(key, ""))
			if ResourceLoader.exists(path):
				shader = load(path) as Shader
		if shader == null:
			continue
		if key != "clash":
			var copy := BackBufferCopy.new()
			copy.name = "%s_copy" % key
			copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
			copy.visible = false
			_root.add_child(copy)
			_copies[key] = copy
		var rect := ColorRect.new()
		rect.name = "%s_rect" % key
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var mat := ShaderMaterial.new()
		mat.shader = shader
		rect.material = mat
		rect.visible = false
		_root.add_child(rect)
		_rects[key] = rect
		_mats[key] = mat

# 相机装配后本层才接收表现事件。信号捕获同一物理帧内的闪避跳取消，避免按速度误判击退或风柱。
func _on_combo_changed(count: int) -> void:
	if count > 0 and is_instance_valid(AudioManager):
		AudioManager.note_melee_combo(count)

func _on_air_charges(_jumps: int, _max_jumps: int, dashes: int, _max_dashes: int) -> void:
	var arena := get_parent() as ArenaMain
	if not ArenaMain._live(arena):
		return
	var me := arena.get_local_fighter()
	if not ArenaMain._live(me):
		return
	var dash := me.state_name == "dodge" and dashes < _last_dashes
	var cancel := _was_dodging and me.state_name == "jump" and me.takeoff_timer > 0.0
	_last_dashes = dashes
	_was_dodging = me.state_name == "dodge"
	if not arena.is_match_running() or me.is_dead or not (dash or cancel):
		return
	ArenaMain.CameraRig.trigger_fov_impulse(arena, 1.4 if cancel else 2.0, 19.0)
	AudioManager.play_air_dash(cancel)
	var strength := 0.45 if cancel else 0.70
	if GameState.camera_view_mode == GameState.CameraViewMode.FIRST_PERSON:
		strength *= 0.5
	trigger_speed_lines(Vector2(0.5, 0.48), strength, 0.18, strength * 3.0)

## 复用竞技场每帧镜头调度。未触发屏效时本节点仍不处理 _process，不在 draw 中播音。
func sync_combat(arena: ArenaMain, me: FighterController, delta: float) -> void:
	if not ArenaMain._live(arena) or not ArenaMain._live(me):
		return
	var fighting := arena.is_match_running()
	var clash := fighting and arena.is_clash_active()
	var is_ko: bool = arena.match_state == "ko"
	var cutin := fighting and ArenaMain._live(arena.domain_cutin) and arena.domain_cutin.is_playing_cutin()
	AudioManager.set_domain_mix(cutin, clash)
	if clash:
		trigger_domain_clash(arena.domain_overlay.clash_balance)
	elif _was_clash and fighting:
		trigger_impact_invert(0.07, 0.78)
	if is_ko and not _was_ko:
		trigger_impact_invert(0.075, 0.72)
	_was_clash = clash
	_was_ko = is_ko
	if not fighting or me.is_dead or me.state_name != "dodge":
		_was_dodging = false
	var hp_ratio := me.hp / maxf(me.max_hp, 1.0)
	if fighting and not me.is_dead and hp_ratio > 0.0 and hp_ratio < 0.25 and not cutin:
		_pulse_wait -= _safe_f(delta, 0.0, 0.0, 0.25)
		if _pulse_wait <= 0.0:
			var urgency := clampf(1.0 - hp_ratio * 4.0, 0.0, 1.0)
			AudioManager.play_low_hp_pulse(urgency)
			_pulse_wait = lerpf(1.48, 0.84, urgency)
	else:
		_pulse_wait = 0.0
	if not fighting:
		return
	# hp_changed 早于 last_hit_kind。等结算完成再取挑飞类型，连打或多人同帧只补一次上扫。
	for fighter in arena.fighters:
		if not ArenaMain._live(fighter) or fighter.is_dead or fighter.hitstun_timer <= 0.0 \
				or fighter.last_hit_kind != ArenaMain.Feel.HIT_KIND_LAUNCH:
			continue
		var id := fighter.get_instance_id()
		if int(_launch_stamps.get(id, -1)) != fighter._flash_until_usec:
			_launch_stamps[id] = fighter._flash_until_usec
			AudioManager.play_launch()

# ====================== 公开触发接口（全参数 is_finite + clampf 防护） ======================

func trigger_shockwave(origin_uv: Vector2 = Vector2(0.5, 0.5), duration: float = 0.62, width: float = 0.055, strength: float = 0.032) -> void:
	if not _mats.has("shockwave"):
		return
	_pulses["shockwave"] = {
		"t": 0.0,
		"dur": _safe_f(duration, 0.62, 0.08, 2.0),
		"origin": _safe_uv(origin_uv),
		"width": _safe_f(width, 0.055, 0.02, 0.12),
		"strength": _safe_f(strength, 0.032, 0.0, 0.08),
	}
	_wake()

func trigger_radial_blur(center_uv: Vector2 = Vector2(0.5, 0.5), peak_strength: float = 0.055, duration: float = 0.48) -> void:
	if not _mats.has("radial_blur"):
		return
	_pulses["radial_blur"] = {
		"t": 0.0,
		"dur": _safe_f(duration, 0.48, 0.08, 2.0),
		"center": _safe_uv(center_uv),
		"peak": _safe_f(peak_strength, 0.055, 0.0, 0.12),
	}
	_wake()

func trigger_chromatic(peak_px: float = 7.5, duration: float = 0.30) -> void:
	var px := _safe_f(peak_px, 7.5, 0.0, 16.0)
	# ArenaHitFeedback 的重击与旧领域接口都走这里，沿用原脉冲时长，不新增一条尾巴。
	trigger_speed_lines(Vector2(0.5, 0.5), minf(px * 0.15, 0.78), duration, px)

func trigger_speed_lines(center_uv: Vector2 = Vector2(0.5, 0.5), strength: float = 0.65,
		duration: float = 0.18, peak_px: float = 2.0) -> void:
	if not _mats.has("chromatic"):
		return
	var peak := _safe_f(peak_px, 2.0, 0.0, 16.0)
	var lines := _safe_f(strength, 0.65, 0.0, 1.0)
	if _pulses.has("chromatic"):
		var prev: Dictionary = _pulses["chromatic"]
		var remaining := 1.0 - clampf(float(prev.t) / maxf(float(prev.dur), 0.06), 0.0, 1.0)
		if float(prev.peak) * remaining * remaining > peak and float(prev.lines) * remaining > lines:
			return
	_pulses["chromatic"] = {
		"t": 0.0,
		"dur": _safe_f(duration, 0.30, 0.06, 1.5),
		"peak": peak, "lines": lines, "center": _safe_uv(center_uv),
	}
	_wake()

func trigger_domain_clash(balance: float = 0.0, strength: float = 0.82, duration: float = 0.32) -> void:
	if not _mats.has("clash"):
		return
	# 对顶期间只刷新保持时间和占比，不重置流光相位；结束后自然淡出。
	var pulse: Dictionary = _pulses.get("clash", {})
	pulse["t"] = 0.0
	pulse["dur"] = _safe_f(duration, 0.32, 0.08, 1.5)
	pulse["peak"] = _safe_f(strength, 0.82, 0.0, 1.0)
	pulse["balance"] = _safe_f(balance, 0.0, -1.0, 1.0)
	_pulses["clash"] = pulse
	_wake()

func trigger_glitch(peak_strength: float = 0.26, duration: float = 0.24) -> void:
	if not _mats.has("glitch"):
		return
	_pulses["glitch"] = {
		"t": 0.0,
		"dur": _safe_f(duration, 0.24, 0.06, 1.5),
		"peak": _safe_f(peak_strength, 0.26, 0.0, 0.6),
		"seed": float(Time.get_ticks_msec() % 10000) * 0.01,
	}
	_wake()

func trigger_impact_invert(duration: float = 0.075, strength: float = 0.85) -> void:
	if not _mats.has("invert"):
		return
	_pulses["invert"] = {
		"t": 0.0,
		"dur": _safe_f(duration, 0.075, 0.05, 0.25),
		"peak": _safe_f(strength, 0.85, 0.0, 1.0),
	}
	_wake()

## 回合重置 / 退树时立刻清空全部脉冲并隐藏。
func clear_all() -> void:
	_pulses.clear()
	_launch_stamps.clear()
	_pulse_wait = 0.0
	_was_dodging = false
	_was_clash = false
	_was_ko = false
	_hush()

## 当前活跃特效名（按绘制顺序），供自动化 QA 断言触发与自然衰减归零。
func get_active_effects() -> Array[String]:
	var out: Array[String] = []
	for key: String in EFFECT_ORDER:
		if _pulses.has(key):
			out.append(key)
	return out

# ====================== 内部计时与渲染 ======================

func _process(delta: float) -> void:
	if _pulses.is_empty():
		_hush()
		return
	# KO 慢动作（Engine.time_scale=0.22）不拉伸脉冲的真实时长；同时夹逼异常跳帧（如手机切后台恢复）避免脉冲瞬间跳空。
	var safe_delta: float = delta if is_finite(delta) and delta > 0.0 else 0.0
	var step: float = safe_delta
	if Engine.time_scale > 0.01:
		step = safe_delta / Engine.time_scale
	step = minf(step, 0.25)
	var render: bool = _render_allowed()
	for key: String in _pulses.keys():
		var p: Dictionary = _pulses[key]
		var t: float = float(p.get("t", 0.0)) + step
		var dur: float = maxf(0.05, float(p.get("dur", 0.5)))
		if t >= dur:
			_pulses.erase(key)
			_set_pair_visible(key, false)
			continue
		p["t"] = t
		if key == "clash":
			p["phase"] = fposmod(float(p.get("phase", 0.0)) + step * 8.0, TAU)
		_apply_uniforms(key, p, clampf(t / dur, 0.0, 1.0))
		_set_pair_visible(key, render)
	visible = render and not _pulses.is_empty()
	if _pulses.is_empty():
		_hush()

func _apply_uniforms(key: String, p: Dictionary, t01: float) -> void:
	var mat: ShaderMaterial = _mats.get(key)
	if mat == null:
		return
	match key:
		"shockwave":
			# 半径 0.02 → 1.18 缓出扩散；强度尾段平滑淡出到 0，避免突然跳变闪屏。
			var ease_out: float = 1.0 - (1.0 - t01) * (1.0 - t01)
			var tail_fade: float = 1.0 - smoothstep(0.62, 1.0, t01)
			mat.set_shader_parameter("origin_uv", p.get("origin", Vector2(0.5, 0.5)))
			mat.set_shader_parameter("radius", lerpf(0.02, 1.18, ease_out))
			mat.set_shader_parameter("width", float(p.get("width", 0.055)))
			mat.set_shader_parameter("strength", float(p.get("strength", 0.032)) * tail_fade)
			mat.set_shader_parameter("falloff", 6.0)
		"radial_blur":
			# 前 22% 急升至峰值，后 78% 平滑衰减回 0（领域爆发瞬间的径向拉伸压迫感）。
			var peak: float = float(p.get("peak", 0.055))
			var s: float = peak * (t01 / 0.22) if t01 < 0.22 else peak * (1.0 - smoothstep(0.22, 1.0, t01))
			mat.set_shader_parameter("center_uv", p.get("center", Vector2(0.5, 0.5)))
			mat.set_shader_parameter("strength", s)
			mat.set_shader_parameter("samples", 6 if OS.has_feature("mobile") else 8)
		"chromatic":
			mat.set_shader_parameter("intensity", float(p.get("peak", 7.5)) * pow(1.0 - t01, 1.5))
			mat.set_shader_parameter("focus_uv", p.get("center", Vector2(0.5, 0.5)))
			mat.set_shader_parameter("progress", t01)
			mat.set_shader_parameter("streaks", float(p.get("lines", 0.0)) * (1.0 - smoothstep(0.12, 1.0, t01)))
		"clash":
			mat.set_shader_parameter("balance", float(p.balance))
			mat.set_shader_parameter("phase", float(p.phase))
			mat.set_shader_parameter("power_level", float(p.peak) * (1.0 - smoothstep(0.15, 1.0, t01)))
		"glitch":
			# 短促横向切片干扰，尾段快速回零。
			var g_fade: float = 1.0 - smoothstep(0.55, 1.0, t01)
			mat.set_shader_parameter("strength", float(p.get("peak", 0.26)) * g_fade)
			mat.set_shader_parameter("time_offset", float(p.get("seed", 0.0)))
		"invert":
			var inv_fade: float = 1.0 - smoothstep(0.45, 1.0, t01)
			mat.set_shader_parameter("strength", float(p.get("peak", 0.85)) * inv_fade)

func _wake() -> void:
	set_process(true)
	visible = _render_allowed()

func _hush() -> void:
	for key: String in EFFECT_ORDER:
		_set_pair_visible(key, false)
	visible = false
	set_process(false)

func _set_pair_visible(key: String, on: bool) -> void:
	var copy: BackBufferCopy = _copies.get(key)
	if copy != null and is_instance_valid(copy):
		copy.visible = on
	var rect: ColorRect = _rects.get(key)
	if rect != null and is_instance_valid(rect):
		rect.visible = on

func _render_allowed() -> bool:
	if _headless:
		return false
	if low_perf_probe.is_valid():
		var v: Variant = low_perf_probe.call()
		if v == true:
			return false
	return true

static func _safe_f(v: float, fallback: float, lo: float, hi: float) -> float:
	var x: float = v if is_finite(v) else fallback
	return clampf(x, lo, hi)

static func _safe_uv(uv: Vector2) -> Vector2:
	var x: float = uv.x if is_finite(uv.x) else 0.5
	var y: float = uv.y if is_finite(uv.y) else 0.5
	return Vector2(clampf(x, 0.12, 0.88), clampf(y, 0.12, 0.88))

func _exit_tree() -> void:
	# 清零全部脉冲与缓存材质引用；子节点由父节点递归销毁，无 Tween、无 ObjectDB 泄漏。
	var arena := get_parent() as ArenaMain
	if is_instance_valid(arena):
		for fighter in arena.fighters:
			if not is_instance_valid(fighter):
				continue
			if fighter.combo_changed.is_connected(_on_combo_changed):
				fighter.combo_changed.disconnect(_on_combo_changed)
			if fighter.air_charges_changed.is_connected(_on_air_charges):
				fighter.air_charges_changed.disconnect(_on_air_charges)
		if is_instance_valid(AudioManager):
			AudioManager.reset_combat_mix()
	clear_all()
	_copies.clear()
	_rects.clear()
	_mats.clear()
	_root = null
	low_perf_probe = Callable()
