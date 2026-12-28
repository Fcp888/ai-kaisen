extends CanvasLayer
class_name ScreenFxLayer
## 第三批精选全屏后处理脉冲层：冲击波 / 径向模糊 / 色散 / 故障抖动（batch3 MIT 着色器）。
## layer=35：位于 3D 画面与常规 HUD 之上、DomainCutin(40) 之下；全程 MOUSE_FILTER_IGNORE 不阻挡点击。
## 闲时 visible=false 且 _process 关闭 → 0 GPU 开销；无头 / 低配自动跳过渲染，
## 但全部公开方法仍可安全调用（逻辑脉冲照常计时衰减，供 QA 断言触发与自然归零）。
## 计时统一由 _process(delta) 驱动，绝不创建 Tween；重复触发只重置脉冲，不叠加爆炸。

const SHADER_PATHS := {
	"shockwave": "res://assets/vfx_shaders/batch3/shockwave.gdshader",
	"radial_blur": "res://assets/vfx_shaders/batch3/radial_blur.gdshader",
	"chromatic": "res://assets/vfx_shaders/batch3/chromatic.gdshader",
	"glitch": "res://assets/vfx_shaders/batch3/glitch.gdshader",
}
## 绘制顺序即合成顺序：每个 ColorRect 前挂一个 BackBufferCopy，后一级采样前一级的合成结果。
const EFFECT_ORDER: Array[String] = ["shockwave", "radial_blur", "chromatic", "glitch"]

## 低配探针：由 ArenaMain 注入 _is_low_perf（真实源为 SettingsPanel.perf_mode_enabled）。
var low_perf_probe: Callable = Callable()

var _root: Control = null
var _copies: Dictionary = {}
var _rects: Dictionary = {}
var _mats: Dictionary = {}
var _pulses: Dictionary = {}
var _headless := false

func _ready() -> void:
	layer = 35
	_headless = DisplayServer.get_name() == "headless"
	_build_nodes()
	visible = false
	set_process(false)

func _build_nodes() -> void:
	_root = Control.new()
	_root.name = "ScreenFxRoot"
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	for key: String in EFFECT_ORDER:
		var path: String = str(SHADER_PATHS.get(key, ""))
		if not ResourceLoader.exists(path):
			continue
		var shader := load(path) as Shader
		if shader == null:
			continue
		var copy := BackBufferCopy.new()
		copy.name = "%s_copy" % key
		copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
		copy.visible = false
		_root.add_child(copy)
		var rect := ColorRect.new()
		rect.name = "%s_rect" % key
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var mat := ShaderMaterial.new()
		mat.shader = shader
		rect.material = mat
		rect.visible = false
		_root.add_child(rect)
		_copies[key] = copy
		_rects[key] = rect
		_mats[key] = mat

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
	if not _mats.has("chromatic"):
		return
	_pulses["chromatic"] = {
		"t": 0.0,
		"dur": _safe_f(duration, 0.30, 0.06, 1.5),
		"peak": _safe_f(peak_px, 7.5, 0.0, 16.0),
	}
	_wake()

func trigger_glitch(peak_strength: float = 0.26, duration: float = 0.24) -> void:
	if not _mats.has("glitch"):
		return
	_pulses["glitch"] = {
		"t": 0.0,
		"dur": _safe_f(duration, 0.24, 0.06, 1.5),
		"peak": _safe_f(peak_strength, 0.26, 0.0, 0.6),
		"seed": randf() * 100.0,
	}
	_wake()

## 回合重置 / 退树时立刻清空全部脉冲并隐藏。
func clear_all() -> void:
	_pulses.clear()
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
			# 瞬时拉出红蓝边缘色散再回落至 0。
			mat.set_shader_parameter("intensity", float(p.get("peak", 7.5)) * pow(1.0 - t01, 1.5))
		"glitch":
			# 短促横向切片干扰，尾段快速回零。
			var g_fade: float = 1.0 - smoothstep(0.55, 1.0, t01)
			mat.set_shader_parameter("strength", float(p.get("peak", 0.26)) * g_fade)
			mat.set_shader_parameter("time_offset", float(p.get("seed", 0.0)))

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
	clear_all()
	_copies.clear()
	_rects.clear()
	_mats.clear()
	_root = null
	low_perf_probe = Callable()