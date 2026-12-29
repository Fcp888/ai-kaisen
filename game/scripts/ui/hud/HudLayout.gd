extends RefCounted
## 视口安全区、弹窗缩放和观战提示避让，统一使用逻辑像素。

const HudStyle = preload("res://scripts/ui/hud/HudStyle.gd")

## 使用 DisplayServer.get_display_safe_area() 与 DisplayServer.window_get_size() 换算为逻辑像素内缩
## （left/top/right/bottom）。PC 窗口（无刘海/挖孔/手势条）恒为全 0，零变化；手机横屏下自动安全避让。
static func safe_insets(host: Node) -> Vector4:
	if not (OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios")):
		return Vector4.ZERO
	if host.get_viewport() != host.get_tree().root or DisplayServer.get_name() == "headless":
		return Vector4.ZERO
	var win_size := DisplayServer.window_get_size()
	if win_size.x <= 0 or win_size.y <= 0:
		return Vector4.ZERO
	var safe := Rect2i(DisplayServer.window_get_position(), win_size).intersection(DisplayServer.get_display_safe_area())
	if safe.size.x <= 0 or safe.size.y <= 0:
		return Vector4.ZERO
	var screen_idx := DisplayServer.window_get_current_screen()
	var screen_rect := Rect2i(Vector2i.ZERO, DisplayServer.screen_get_size(screen_idx))
	if screen_rect.size.x <= 0 or screen_rect.size.y <= 0 or safe == screen_rect:
		return Vector4.ZERO
	var win_pos := DisplayServer.window_get_position()
	var left_px := maxi(0, safe.position.x - win_pos.x)
	var top_px := maxi(0, safe.position.y - win_pos.y)
	var right_px := maxi(0, (win_pos.x + win_size.x) - (safe.position.x + safe.size.x))
	var bottom_px := maxi(0, (win_pos.y + win_size.y) - (safe.position.y + safe.size.y))
	# 物理像素 -> 逻辑像素（canvas_items 拉伸下与 viewport 可见区一致）
	var logical := Vector2(win_size)
	var vp := host.get_viewport()
	if vp != null:
		var vis := vp.get_visible_rect().size
		if vis.x > 1.0 and vis.y > 1.0:
			logical = vis
	var sx := logical.x / float(win_size.x)
	var sy := logical.y / float(win_size.y)
	var l := clampf(float(left_px) * sx, 0.0, logical.x * 0.2)
	var t := clampf(float(top_px) * sy, 0.0, logical.y * 0.2)
	var r := clampf(float(right_px) * sx, 0.0, logical.x * 0.2)
	var b := clampf(float(bottom_px) * sy, 0.0, logical.y * 0.2)
	return Vector4(l, t, r, b)

static func fit_modals(modal_root: Control, help_card: PanelContainer, result_panel: PanelContainer) -> void:
	if not is_instance_valid(modal_root):
		return
	var available := (modal_root.size - Vector2(16, 16)).max(Vector2.ONE)
	for panel: Control in [help_card, result_panel]:
		if is_instance_valid(panel) and panel.size.x > 0 and panel.size.y > 0:
			panel.pivot_offset = panel.size * 0.5
			panel.scale = Vector2.ONE * minf(1.0, minf(available.x / panel.size.x, available.y / panel.size.y))

static func make_spectator_hint(root: Control) -> Label:
	# 观战轻量胶囊（计时器正下方 y≈104，默认隐藏；MOUSE_FILTER_IGNORE，自动避让 _stage_intro 与雷达/摇杆）
	var hint := Label.new()
	hint.name = "SpectatorHint"
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hint.clip_text = true
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color(1.0, 0.91, 0.70, 0.98))
	var sh_st := HudStyle.frame(Color(0.028, 0.038, 0.068, 0.88), Color(0.68, 0.54, 0.25, 0.92), 1, 11, 12, 3)
	hint.add_theme_stylebox_override("normal", sh_st)
	hint.set_anchors_preset(Control.PRESET_CENTER_TOP)
	hint.offset_left = -120.0; hint.offset_right = 120.0
	hint.offset_top = 104.0; hint.offset_bottom = 128.0
	hint.visible = false
	root.add_child(hint)
	return hint

## 自动避让布局：默认居中于顶部计时器正下方（y≈104），与 _stage_intro 重叠时下移避让，与雷达/摇杆重叠时侧移或下移避让
static func layout_spectator_hint(hint: Label, safe_root: Control, stage_intro: Label, minimap: Control, touch_controls: MobileTouchControls) -> void:
	var font := hint.get_theme_font("font")
	var fs := hint.get_theme_font_size("font_size")
	var tw := font.get_string_size(hint.text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fs).x if font != null else float(hint.text.length() * fs)
	var w := clampf(tw + 28.0, 96.0, 420.0)
	var h := maxf(24.0, hint.get_minimum_size().y)

	var obstacles: Array[Dictionary] = []
	if is_instance_valid(stage_intro) and stage_intro.is_visible_in_tree() and stage_intro.modulate.a > 0.02:
		obstacles.append({"rect": stage_intro.get_global_rect(), "down": true})
	if minimap != null and minimap.is_visible_in_tree():
		obstacles.append({"rect": minimap.get_global_rect(), "down": false})
	if touch_controls != null and touch_controls.is_visible_in_tree() and touch_controls.controls_active:
		var sc: Vector2 = touch_controls.get_global_transform_with_canvas() * touch_controls.get_stick_center()
		var sr := MobileTouchControls.STICK_RADIUS + 12.0
		obstacles.append({"rect": Rect2(sc - Vector2(sr, sr), Vector2(sr * 2.0, sr * 2.0)), "down": false})

	var parent_rect := safe_root.get_global_rect()
	var gx := parent_rect.get_center().x - w * 0.5
	var gy := parent_rect.position.y + 104.0
	var margin := 6.0
	for _pass in range(8):
		var hit_any := false
		for ob in obstacles:
			var r: Rect2 = ob["rect"]
			if Rect2(gx, gy, w, h).grow(margin).intersects(r):
				hit_any = true
				if bool(ob["down"]) or r.get_center().y < gy + h:
					gy = maxf(gy, r.end.y + margin)
				elif r.get_center().x < gx + w * 0.5:
					gx = r.end.x + margin
				else:
					gx = r.position.x - margin - w
		gx = clampf(gx, parent_rect.position.x + 8.0, maxf(parent_rect.position.x + 8.0, parent_rect.end.x - w - 8.0))
		if not hit_any:
			break

	var local_tl: Vector2 = safe_root.get_global_transform().affine_inverse() * Vector2(gx, gy)
	hint.offset_left = local_tl.x - safe_root.size.x * 0.5
	hint.offset_right = hint.offset_left + w
	hint.offset_top = local_tl.y
	hint.offset_bottom = local_tl.y + h
