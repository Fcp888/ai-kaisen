extends RefCounted
## 领域切入横幅退场程序化溶解控制器（参考 gdq3d:Dissolve2DDemo MIT，零外部贴图）。
## 仅在切入收尾阶段驱动 dissolve_amount 0 -> 1 过渡并在结束时复位为 0.0，无头模式安全跳过渲染副作用。

const DISSOLVE_SHADER: Shader = preload("res://shaders/ui_dissolve.gdshader")
const PARAM_DISSOLVE_AMOUNT: StringName = &"dissolve_amount"
const PARAM_BURN_COLOR: StringName = &"burn_color"
const DEFAULT_BURN_COLOR: Color = Color(1.0, 0.72, 0.25, 1.0)
const CLASH_BURN_COLOR: Color = Color(1.0, 0.84, 0.32, 1.0)

static func is_headless() -> bool:
	return DisplayServer.get_name() == "headless"

static func resolve_burn_color(pri: Color, sec: Color, clash_counter: bool) -> Color:
	if clash_counter:
		return sec.lerp(CLASH_BURN_COLOR, 0.55)
	return sec.lerp(pri.lerp(DEFAULT_BURN_COLOR, 0.60), 0.45)

static func create_material(burn_color: Color) -> ShaderMaterial:
	if is_headless():
		return null
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = DISSOLVE_SHADER
	mat.set_shader_parameter(PARAM_DISSOLVE_AMOUNT, 0.0)
	mat.set_shader_parameter(PARAM_BURN_COLOR, _to_vec3(burn_color))
	return mat

static func apply_progress(mat: ShaderMaterial, amount: float, burn_color: Color) -> void:
	if is_headless() or mat == null or not is_instance_valid(mat):
		return
	mat.set_shader_parameter(PARAM_DISSOLVE_AMOUNT, clampf(amount, 0.0, 1.0))
	mat.set_shader_parameter(PARAM_BURN_COLOR, _to_vec3(burn_color))

static func prepare_target(target: CanvasItem, burn_color: Color) -> ShaderMaterial:
	if is_headless() or target == null or not is_instance_valid(target):
		return null
	var mat: ShaderMaterial = target.material as ShaderMaterial
	if mat == null or mat.shader != DISSOLVE_SHADER:
		mat = create_material(burn_color)
		if mat == null:
			return null
		target.material = mat
	apply_progress(mat, 0.0, burn_color)
	return mat

static func bind_exit_tween(tw: Tween, target: CanvasItem, burn_color: Color, duration: float) -> void:
	if is_headless() or tw == null or not tw.is_valid() or target == null or not is_instance_valid(target):
		return
	var mat: ShaderMaterial = prepare_target(target, burn_color)
	if mat == null:
		return
	var d: float = maxf(duration, 0.01)
	var step_cb: Callable = func(progress: float) -> void:
		apply_progress(mat, progress, burn_color)
	tw.parallel().tween_method(step_cb, 0.0, 1.0, d).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)

static func reset_target(target: CanvasItem) -> void:
	if is_headless() or target == null or not is_instance_valid(target):
		return
	var mat: ShaderMaterial = target.material as ShaderMaterial
	if mat != null and mat.shader == DISSOLVE_SHADER:
		mat.set_shader_parameter(PARAM_DISSOLVE_AMOUNT, 0.0)

static func _to_vec3(col: Color) -> Vector3:
	return Vector3(col.r, col.g, col.b)
