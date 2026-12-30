extends Control
class_name MobileTouchControls
## 手机端多指虚拟摇杆与动作触控层（对标《火影忍者手游》《异人之下手游》）
## - 严格按 touch event.index 多指隔离：左手摇杆 + 右手普攻/技能/跳/闪/锁 + 右半屏拖动视角可同时触发
## - PC 在「触控模式：始终开启」下可用鼠标拖拽摇杆、点击技能，空白区保留战斗输入
## - 零外部贴图依赖，纯抗锯齿矢量绘制，无糊眼外发光

const TouchLayout = preload("res://scripts/ui/touch/TouchLayout.gd")
const TouchVisualDraw = preload("res://scripts/ui/touch/TouchVisualDraw.gd")

signal move_vector_changed(vec: Vector2)
signal action_triggered(action: String)
signal camera_dragged(delta: Vector2)

const STICK_RADIUS: float = 64.0
const STICK_HIT_RADIUS: float = 108.0
const STICK_KNOB_RADIUS: float = 26.0
const STICK_DEADZONE: float = TouchLayout.STICK_DEADZONE
const MOUSE_FINGER_ID: int = TouchLayout.MOUSE_FINGER_ID
const TOP_RESERVED: float = TouchLayout.TOP_RESERVED
const AUX_HIT_PADDING: float = TouchLayout.AUX_HIT_PADDING
const LOOK_DEADZONE: float = TouchLayout.LOOK_DEADZONE
const PRESS_DURATION: float = 0.21
const TICK_DIRS: Array[Vector2] = [Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP]
const UNAVAILABLE_INK: Color = TouchVisualDraw.UNAVAILABLE_INK

var controls_active: bool = false
var training_panel: Control
var _app_paused: bool = false
var _focus_lost: bool = false
var _window_unfocused: bool = false
var _layout_scale: float = 1.0
var _locked_visual: bool = true
var _show_cycle_target: bool = false

# 多指状态（按 finger_index 严格隔离）
var _stick_finger: int = -1
var _stick_vec: Vector2 = Vector2.ZERO
var _stick_origin: Vector2 = Vector2.ZERO
var _cam_finger: int = -1
var _cam_last_pos: Vector2 = Vector2.ZERO
var _cam_origin: Vector2 = Vector2.ZERO
var _cam_committed: bool = false
var _cam_speed: float = 0.0
var _cam_sample_us: int = 0
var _cam_drag_dist: float = 0.0
var _cam_down_ms: int = 0
var _last_cam_tap_ms: int = 0
var _last_cam_tap_pos: Vector2 = Vector2.ZERO
var _button_fingers: Dictionary = {}   # finger_index -> action_id
var _held_counts: Dictionary = {}      # 同一动作可由多指同时按住
var _action_pulses: Dictionary = {}    # action_id -> remaining flash [0..1]
var _expired_pulses: Array[String] = []
var _returning_stick: bool = false
var _action_layer: Node2D
var _disc_layer: Node2D
var _jumps: int = 2
var _dashes: int = 1
var _can_jump: bool = true
var _can_dodge: bool = true
var _airborne: bool = false

# 领域（skill_f）满能外圈提示：仅在触控激活且就绪时推进呼吸相位并重绘
var _ult_ready: bool = false
var _ult_critical: bool = false
var _ult_pulse_time: float = 0.0

# 手感偏好：尺寸、透明度与浮动摇杆（固定模式下始终使用 get_stick_center()，逻辑与原版一致）
var _touch_scale: float = 1.0
var _floating_stick_enabled: bool = false
var _dynamic_stick_center: Vector2 = Vector2.ZERO
var _touch_area: Rect2 = Rect2()

# 由 HUD 同步过来的右下角 5 个 SkillDisc 圆形热区（{action: {"center": Vector2, "radius": float}}）
var _skill_hit_circles: Dictionary = {}
var _last_disc_rects: Dictionary = {}
# 副动作按钮布局（闪避 / 跳跃 / 锁敌 / 切目标）
var _aux_buttons: Array[Dictionary] = []

func _enter_tree() -> void:
	_app_paused = false
	_focus_lost = false
	_window_unfocused = false
	if not GameState.touch_prefs_changed.is_connected(_sync_touch_prefs):
		GameState.touch_prefs_changed.connect(_sync_touch_prefs)
	_sync_touch_prefs()
	_on_controls_resized()
	_sync_processing()

func _ready() -> void:
	if not is_instance_valid(_action_layer):
		name = "MobileTouchControls"
		set_anchors_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		visible = controls_active
		# 摇杆、跳闪等辅助键、技能盘反馈各自保留绘制指令。连击和呼吸环不再重画文字。
		_action_layer = Node2D.new()
		_action_layer.draw.connect(_draw_actions)
		add_child(_action_layer)
		_disc_layer = Node2D.new()
		_disc_layer.draw.connect(_draw_disc_feedback)
		add_child(_disc_layer)
	if not resized.is_connected(_on_controls_resized):
		resized.connect(_on_controls_resized)
	if not visibility_changed.is_connected(_on_visibility_changed):
		visibility_changed.connect(_on_visibility_changed)
	if _touch_area != _get_touch_area():
		_on_controls_resized()
	_sync_processing()

func _exit_tree() -> void:
	reset_touches()
	set_process(false)
	set_process_input(false)
	if GameState.touch_prefs_changed.is_connected(_sync_touch_prefs):
		GameState.touch_prefs_changed.disconnect(_sync_touch_prefs)

func _on_visibility_changed() -> void:
	if not controls_active or not is_visible_in_tree():
		reset_touches()
	else:
		_sync_processing()

func _input_enabled() -> bool:
	return controls_active and is_visible_in_tree() and not (_app_paused or _focus_lost or _window_unfocused) and can_process()

func _sync_processing() -> void:
	var enabled: bool = _input_enabled()
	set_process_input(enabled)
	set_process(enabled and (_returning_stick or not _action_pulses.is_empty()
			or (_ult_ready and _skill_hit_circles.has("skill_f"))))

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED:
			_app_paused = true
			reset_touches()
		NOTIFICATION_APPLICATION_RESUMED:
			_app_paused = false
			_sync_processing()
		NOTIFICATION_WM_WINDOW_FOCUS_OUT:
			_window_unfocused = true
			reset_touches()
		NOTIFICATION_WM_WINDOW_FOCUS_IN:
			_window_unfocused = false
			_sync_processing()
		NOTIFICATION_APPLICATION_FOCUS_OUT:
			_focus_lost = true
			reset_touches()
		NOTIFICATION_APPLICATION_FOCUS_IN:
			_focus_lost = false
			_sync_processing()
		NOTIFICATION_PAUSED:
			reset_touches()
		NOTIFICATION_UNPAUSED:
			_sync_processing()
		NOTIFICATION_THEME_CHANGED:
			if is_instance_valid(_action_layer) and is_visible_in_tree():
				_action_layer.queue_redraw()

func _get_touch_area() -> Rect2:
	return TouchLayout.get_touch_area(self)

# 以右下锚点同时缩放技能扇面与副按键，保留顶部按钮带和左右手分界。
static func layout_scale_for(area_size: Vector2) -> float:
	return TouchLayout.layout_scale_for(area_size)

func _on_controls_resized() -> void:
	if not size.is_finite() or size.x <= 0.0 or size.y <= 0.0:
		_last_disc_rects.clear()
		_skill_hit_circles.clear()
		_touch_area = Rect2()
		reset_touches()
		if is_instance_valid(_action_layer):
			_action_layer.queue_redraw()
			_disc_layer.queue_redraw()
		return
	var area: Rect2 = _get_touch_area()
	_last_disc_rects.clear()
	# HUD 下一次延迟同步之前，按右下锚点平移旧热区，避免一帧内点到旧位置。
	var next_scale: float = layout_scale_for(area.size)
	if not is_equal_approx(_layout_scale, next_scale):
		_skill_hit_circles.clear()
	_layout_scale = next_scale
	var shift: Vector2 = area.end - _touch_area.end
	for info: Dictionary in _skill_hit_circles.values():
		var center: Vector2 = info["center"]
		info["center"] = center + shift
	_touch_area = area
	reset_touches()
	_rebuild_aux_layout()
	if is_instance_valid(_disc_layer):
		_disc_layer.queue_redraw()

func set_controls_active(active: bool) -> void:
	if controls_active == active and visible == active:
		return
	controls_active = active
	if visible != active:
		visible = active
	else:
		_on_visibility_changed()

func set_lock_state(locked: bool) -> void:
	if _locked_visual != locked:
		_locked_visual = locked
		if controls_active and is_visible_in_tree():
			_action_layer.queue_redraw()

## 只改变显示。落指仍立即透传给战斗输入缓冲，绝不依据上一帧的状态挡掉取消动作。
func set_movement_state(jumps: int, dashes: int, jump_ok: bool, dodge_ok: bool, airborne: bool) -> void:
	if _jumps == jumps and _dashes == dashes and _can_jump == jump_ok and _can_dodge == dodge_ok and _airborne == airborne:
		return
	# 地面不显示空闪余量，状态照常同步，等离地再更新圆点。
	var changed: bool = airborne or _airborne or _jumps != jumps or _can_jump != jump_ok or _can_dodge != dodge_ok
	_jumps = jumps
	_dashes = dashes
	_can_jump = jump_ok
	_can_dodge = dodge_ok
	_airborne = airborne
	if changed and controls_active and is_visible_in_tree():
		_action_layer.queue_redraw()

## 由 HUD 同步领域就绪/濒死反杀状态；controls_active=false 或稳态 ready=false 时不触发任何重绘
func set_ult_ready_state(ready: bool, critical: bool = false) -> void:
	var next_critical: bool = ready and critical
	if _ult_ready == ready and _ult_critical == next_critical:
		return
	if ready:
		_ult_pulse_time = 0.0
	_ult_ready = ready
	_ult_critical = next_critical
	_sync_processing()
	if controls_active and is_visible_in_tree() and _skill_hit_circles.has("skill_f"):
		_disc_layer.queue_redraw()

func set_target_switch_visible(show_btn: bool) -> void:
	if _show_cycle_target != show_btn:
		_show_cycle_target = show_btn
		if not show_btn:
			for finger: Variant in _button_fingers.keys():
				if _button_fingers[finger] == "cycle_target":
					_handle_pointer_up(int(finger), true)
			_action_pulses.erase("cycle_target")
			_sync_processing()
		_rebuild_aux_layout()

## HUD 已将各技能盘的矩形转换到本节点的局部坐标。
func set_skill_disc_rects(rects: Dictionary) -> void:
	if _touch_area != _get_touch_area():
		_on_controls_resized()
	elif rects == _last_disc_rects and (not rects.is_empty() or _skill_hit_circles.is_empty()):
		return
	_last_disc_rects = rects.duplicate()
	var circles: Dictionary = TouchLayout.build_skill_hit_circles(rects, _touch_area, _layout_scale)
	if circles == _skill_hit_circles:
		return
	var had_feedback: bool = not _held_counts.is_empty() or not _action_pulses.is_empty()
	# HUD 移除热区时只释放对应技能，另一只手的摇杆和视角不受影响。
	for action: Variant in _skill_hit_circles:
		if circles.has(action):
			continue
		if _held_counts.has(action):
			for finger: Variant in _button_fingers.keys():
				if _button_fingers[finger] == action:
					_handle_pointer_up(int(finger), true)
		_action_pulses.erase(action)
	var ult_changed: bool = _skill_hit_circles.get("skill_f") != circles.get("skill_f")
	_skill_hit_circles = circles
	_sync_processing()
	if controls_active and is_visible_in_tree() and (had_feedback or (ult_changed and _ult_ready)):
		_disc_layer.queue_redraw()

func reset_touches() -> void:
	var had_stick: bool = _stick_vec != Vector2.ZERO or _stick_finger != -1
	var dirty_stick: bool = had_stick or _returning_stick
	var dirty_actions: bool = not _button_fingers.is_empty() or not _action_pulses.is_empty()
	_stick_finger = -1
	_stick_vec = Vector2.ZERO
	_stick_origin = Vector2.ZERO
	_returning_stick = false
	_dynamic_stick_center = get_stick_center()
	_clear_look()
	_last_cam_tap_ms = 0
	_last_cam_tap_pos = Vector2.ZERO
	_button_fingers.clear()
	_held_counts.clear()
	_action_pulses.clear()
	_sync_processing()
	if had_stick:
		move_vector_changed.emit(Vector2.ZERO)
	if dirty_stick and is_visible_in_tree():
		queue_redraw()
	if dirty_actions and is_visible_in_tree() and is_instance_valid(_action_layer):
		_action_layer.queue_redraw()
		_disc_layer.queue_redraw()

func _stick_radius() -> float:
	return STICK_RADIUS * _touch_scale * _layout_scale

func _stick_hit_radius() -> float:
	return STICK_HIT_RADIUS * _touch_scale * _layout_scale

func _stick_knob_radius() -> float:
	return STICK_KNOB_RADIUS * _touch_scale * _layout_scale

func get_stick_center() -> Vector2:
	return TouchLayout.get_stick_center(_touch_area, _touch_scale, _layout_scale)

func _sync_touch_prefs() -> void:
	var alpha: float = GameState.get_touch_opacity_alpha()
	if not is_equal_approx(modulate.a, alpha):
		modulate.a = alpha
	var next_scale: float = GameState.get_touch_scale_factor()
	if _touch_scale == next_scale and _floating_stick_enabled == GameState.touch_floating_stick:
		return
	_touch_scale = next_scale
	_floating_stick_enabled = GameState.touch_floating_stick
	reset_touches()
	_rebuild_aux_layout()

func _get_active_stick_center() -> Vector2:
	return _dynamic_stick_center if _floating_stick_enabled else get_stick_center()

func _clamp_dynamic_stick_center(pos: Vector2) -> Vector2:
	return TouchLayout.clamp_dynamic_stick_center(pos, _touch_area, _stick_hit_radius())

func get_stick_vector() -> Vector2:
	return _stick_vec

func _rebuild_aux_layout() -> void:
	_aux_buttons = TouchLayout.build_aux_buttons(_touch_area, _touch_scale, _layout_scale, _show_cycle_target)
	if is_visible_in_tree():
		queue_redraw()
		if is_instance_valid(_action_layer):
			_action_layer.queue_redraw()

func _process(delta: float) -> void:
	if delta <= 0.0 or not _input_enabled():
		return
	var finished: bool = false
	if _returning_stick:
		var home: Vector2 = get_stick_center()
		_dynamic_stick_center = _dynamic_stick_center.lerp(home, clampf(delta * 14.0, 0.0, 1.0))
		if _dynamic_stick_center.distance_squared_to(home) < 0.25:
			_dynamic_stick_center = home
			_returning_stick = false
			finished = true
		queue_redraw()
	var redraw_discs: bool = _ult_ready and _skill_hit_circles.has("skill_f")
	if redraw_discs:
		_ult_pulse_time += delta
	if not _action_pulses.is_empty():
		var redraw_aux: bool = false
		var decay: float = delta / PRESS_DURATION
		for action: Variant in _action_pulses:
			if _skill_hit_circles.has(action):
				redraw_discs = true
			else:
				redraw_aux = true
			var pulse: float = float(_action_pulses[action]) - decay
			if pulse <= 0.0:
				_expired_pulses.append(str(action))
			else:
				_action_pulses[action] = pulse
		for action: String in _expired_pulses:
			_action_pulses.erase(action)
		_expired_pulses.clear()
		if redraw_aux:
			_action_layer.queue_redraw()
		finished = finished or _action_pulses.is_empty()
	if redraw_discs:
		_disc_layer.queue_redraw()
	if finished:
		_sync_processing()

func _input(event: InputEvent) -> void:
	TouchLayout.route_input(self, event)

func _to_local_pos(vp_pos: Vector2, canvas: Transform2D = get_global_transform_with_canvas()) -> Vector2:
	return canvas.affine_inverse() * vp_pos

func _hit_test_action(pos: Vector2) -> String:
	return TouchLayout.hit_test_action(pos, _aux_buttons, _skill_hit_circles)

func _handle_pointer_down(finger_id: int, pos: Vector2, is_mouse: bool = false) -> bool:
	return TouchLayout.handle_pointer_down(self, finger_id, pos, is_mouse)

func _clear_look() -> void:
	_cam_finger = -1
	_cam_origin = Vector2.ZERO
	_cam_last_pos = Vector2.ZERO
	_cam_drag_dist = 0.0
	_cam_down_ms = 0
	_cam_sample_us = 0
	_cam_speed = 0.0
	_cam_committed = false

static func look_gain(speed: float) -> float:
	return TouchLayout.look_gain(speed)

func _handle_pointer_drag(finger_id: int, pos: Vector2, relative: Vector2, velocity: Vector2 = Vector2.ZERO) -> bool:
	return TouchLayout.handle_pointer_drag(self, finger_id, pos, relative, velocity)

func _handle_pointer_up(finger_id: int, canceled: bool = false) -> bool:
	return TouchLayout.handle_pointer_up(self, finger_id, canceled)

func _redraw_action(action: String) -> void:
	if _skill_hit_circles.has(action):
		_disc_layer.queue_redraw()
	else:
		_action_layer.queue_redraw()

func _update_stick_from_pos(pos: Vector2, just_pressed: bool = false) -> void:
	var next_vec: Vector2 = TouchLayout.compute_stick_vector(pos, _stick_origin, _stick_radius())
	if not next_vec.is_equal_approx(_stick_vec):
		_stick_vec = next_vec
		move_vector_changed.emit(_stick_vec)
	elif not just_pressed:
		return
	queue_redraw()

func _trigger_haptic(action: String) -> void:
	TouchLayout.trigger_haptic(action)

func _draw() -> void:
	if not controls_active or not size.is_finite() or size.x <= 0.0 or size.y <= 0.0:
		return
	TouchVisualDraw.draw_stick(self, _get_active_stick_center(), _stick_radius(), _stick_knob_radius(), _touch_scale, _stick_vec, _stick_finger != -1)

func _draw_disc_feedback() -> void:
	if not controls_active or not _touch_area.has_area():
		return
	TouchVisualDraw.draw_disc_feedback(_disc_layer, _skill_hit_circles, _held_counts, _action_pulses, _layout_scale, _ult_ready, _ult_critical, _ult_pulse_time)

func _draw_actions() -> void:
	if not controls_active or not _touch_area.has_area():
		return
	TouchVisualDraw.draw_actions(
		_action_layer,
		get_theme_default_font(),
		_aux_buttons,
		_held_counts,
		_action_pulses,
		_locked_visual,
		_jumps,
		_dashes,
		_can_jump,
		_can_dodge,
		_airborne,
		FighterController.MAX_JUMPS,
		FighterController.MAX_AIR_DASHES,
		AUX_HIT_PADDING,
	)
