extends RefCounted
## 触控层尺寸变更与逐帧动画辅助（无状态静态函数，不反向引用 MobileTouchControls）。

const TouchLayout = preload("res://scripts/ui/touch/TouchLayout.gd")

static func handle_resized(tc: Variant) -> void:
	var ctrl_size: Vector2 = tc.size
	var last_rects: Dictionary = tc._last_disc_rects
	var circles: Dictionary = tc._skill_hit_circles
	var action_layer: Node2D = tc._action_layer as Node2D
	var disc_layer: Node2D = tc._disc_layer as Node2D
	if not ctrl_size.is_finite() or ctrl_size.x <= 0.0 or ctrl_size.y <= 0.0:
		last_rects.clear()
		circles.clear()
		tc._touch_area = Rect2()
		tc.reset_touches()
		if is_instance_valid(action_layer):
			action_layer.queue_redraw()
			disc_layer.queue_redraw()
		return
	var area: Rect2 = tc._get_touch_area()
	last_rects.clear()
	# HUD 下一次延迟同步之前，按右下锚点平移旧热区，避免一帧内点到旧位置。
	var next_scale: float = TouchLayout.layout_scale_for(area.size)
	if not is_equal_approx(float(tc._layout_scale), next_scale):
		circles.clear()
	tc._layout_scale = next_scale
	var prev_area: Rect2 = tc._touch_area
	var shift: Vector2 = area.end - prev_area.end
	for info: Dictionary in circles.values():
		var center: Vector2 = info["center"]
		info["center"] = center + shift
	tc._touch_area = area
	tc.reset_touches()
	tc._rebuild_aux_layout()
	if is_instance_valid(disc_layer):
		disc_layer.queue_redraw()

static func step_process(tc: Variant, delta: float, press_duration: float) -> void:
	if delta <= 0.0 or not tc._input_enabled():
		return
	var finished: bool = false
	if bool(tc._returning_stick):
		var home: Vector2 = tc.get_stick_center()
		var cur_center: Vector2 = tc._dynamic_stick_center
		var next_center: Vector2 = cur_center.lerp(home, clampf(delta * 14.0, 0.0, 1.0))
		if next_center.distance_squared_to(home) < 0.25:
			next_center = home
			tc._returning_stick = false
			finished = true
		tc._dynamic_stick_center = next_center
		tc.queue_redraw()
	var skill_circles: Dictionary = tc._skill_hit_circles
	var redraw_discs: bool = bool(tc._ult_ready) and skill_circles.has("skill_f")
	if redraw_discs:
		tc._ult_pulse_time = float(tc._ult_pulse_time) + delta
	var pulses: Dictionary = tc._action_pulses
	if not pulses.is_empty():
		var redraw_aux: bool = false
		var decay: float = delta / press_duration
		var expired: Array[String] = tc._expired_pulses
		for action: Variant in pulses:
			if skill_circles.has(action):
				redraw_discs = true
			else:
				redraw_aux = true
			var pulse: float = float(pulses[action]) - decay
			if pulse <= 0.0:
				expired.append(str(action))
			else:
				pulses[action] = pulse
		for action: String in expired:
			pulses.erase(action)
		expired.clear()
		if redraw_aux:
			var action_layer: Node2D = tc._action_layer as Node2D
			action_layer.queue_redraw()
		finished = finished or pulses.is_empty()
	if redraw_discs:
		var disc_layer: Node2D = tc._disc_layer as Node2D
		disc_layer.queue_redraw()
	if finished:
		tc._sync_processing()
