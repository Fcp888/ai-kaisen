extends RefCounted
## 血量与资源槽共享同一套有限值保护和基础样式。

const HudStyle = preload("res://scripts/ui/hud/HudStyle.gd")

const STAMINA_MINT := Color("#4FE6B0")
const STAMINA_AMBER := Color("#FFD166")
const STAMINA_CORAL := Color("#FF5D6C")

static func meter_max(limit: float) -> float:
	return limit if is_finite(limit) and limit > 0.0 else 1.0

static func meter_value(amount: float, limit: float) -> float:
	if not is_finite(amount) or not is_finite(limit) or limit <= 0.0:
		return 0.0
	return clampf(amount, 0.0, limit)

static func set_meter(bar: ProgressBar, amount: float, limit: float) -> void:
	bar.max_value = meter_max(limit)
	bar.value = meter_value(amount, limit)

## 两种自绘斜槽仍通过 fill.bg_color 接收配色，关闭原生的背景和填充。
static func init_custom_styles(bar: ProgressBar, fill: Color) -> void:
	bar.show_percentage = false
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.clip_contents = false
	var background := HudStyle.flat(Color(0.0, 0.0, 0.0, 0.0), 0)
	background.draw_center = false
	background.set_border_width_all(0)
	var foreground := HudStyle.flat(fill, 0)
	foreground.draw_center = false
	foreground.set_border_width_all(0)
	bar.add_theme_stylebox_override("background", background)
	bar.add_theme_stylebox_override("fill", foreground)

static func make_bar(bg_col: Color, fill_col: Color, size: Vector2, radius: int = 6, border_alpha: float = 0.28) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.custom_minimum_size = size
	bar.show_percentage = false
	bar.add_theme_stylebox_override("background", HudStyle.frame(bg_col, Color(1, 1, 1, border_alpha), 1, radius))
	bar.add_theme_stylebox_override("fill", HudStyle.flat(fill_col, radius))
	return bar

static func make_ghost_bar(fill_col: Color, fill_radius: int = 6) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.add_theme_stylebox_override("background", HudStyle.flat(Color(0, 0, 0, 0), 6))
	bar.add_theme_stylebox_override("fill", HudStyle.flat(fill_col, fill_radius))
	return bar

static func make_stamina_bar(root: Control) -> ProgressBar:
	# 攀岩体力细条（满体力时自动隐藏；中下方低存在感贴底位置，不挡人物与左右操作区）
	var stamina_bar := make_bar(Color(0.04, 0.06, 0.12, 0.62), STAMINA_MINT, Vector2(200, 8))
	stamina_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	stamina_bar.offset_left = -100; stamina_bar.offset_right = 100
	stamina_bar.offset_top = -36; stamina_bar.offset_bottom = -28
	stamina_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stamina_bar.max_value = 100.0; stamina_bar.value = 100.0
	stamina_bar.visible = false
	root.add_child(stamina_bar)
	return stamina_bar

static func update_stamina(bar: ProgressBar, fill: StyleBoxFlat, stamina: float) -> void:
	bar.visible = stamina < 99.0
	if not bar.visible:
		return
	bar.value = stamina
	var tint := STAMINA_MINT
	if stamina < 25.0:
		tint = STAMINA_CORAL
	elif stamina < 45.0:
		tint = STAMINA_AMBER
	if fill.bg_color != tint:
		fill.bg_color = tint
