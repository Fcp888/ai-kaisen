extends RefCounted
## 主菜单快捷键分发与 3D 展示台拖拽/轻点手势状态机。

const MenuShowcase3D = preload("res://scripts/ui/menu/MenuShowcase3D.gd")

const STAGE_TAP_SLOP := 10.0
const STAGE_DRAG_YAW := 0.011

var stage_touch_finger: int = -1
var _stage_press_pos: Vector2 = Vector2.ZERO
var _stage_tap_until: float = -1.0
var drag_last_x: float = 0.0

func cancel_stage_drag(showcase: MenuShowcase3D) -> void:
	showcase.is_dragging_stage = false
	stage_touch_finger = -1
	_stage_tap_until = -1.0
	showcase.drag_vel = 0.0

func handle_input(
		menu: Node3D,
		event: InputEvent,
		showcase: MenuShowcase3D,
		keybind_panel: CanvasLayer,
		settings_panel: CanvasLayer,
		history_overlay: ColorRect,
		guide_overlay: ColorRect,
		is_home: bool,
		is_roster: bool,
		roster_cta_disabled: bool,
		blocking_panels: Array,
		on_close_history: Callable,
		on_toggle_guide: Callable,
		on_start_roster: Callable,
		on_go_home: Callable,
		on_stage_tap: Callable
) -> void:
	var escape: bool = (
		event is InputEventKey
		and event.pressed
		and not event.echo
		and (event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE)
	)
	if (is_instance_valid(keybind_panel) and keybind_panel.visible) or (is_instance_valid(settings_panel) and settings_panel.visible):
		cancel_stage_drag(showcase)
		return
	if is_instance_valid(history_overlay):
		cancel_stage_drag(showcase)
		if escape:
			on_close_history.call()
			menu.get_viewport().set_input_as_handled()
		return
	if guide_overlay != null and guide_overlay.visible:
		cancel_stage_drag(showcase)
		if escape:
			on_toggle_guide.call()
			menu.get_viewport().set_input_as_handled()
		return
	if is_roster and event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_ENTER, KEY_KP_ENTER] and not roster_cta_disabled:
			var focus: Control = menu.get_viewport().gui_get_focus_owner()
			if focus is LineEdit or focus is TextEdit or focus is Button:
				return
			menu.get_viewport().set_input_as_handled()
			on_start_roster.call()
			return
	if escape:
		if not is_home:
			AudioManager.play("ui_click", -2.0)
			on_go_home.call()
			menu.get_viewport().set_input_as_handled()
			return
	# 只处理真实指针，模拟鼠标事件仍交给 Control 处理按钮。
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventScreenTouch:
		stage_pointer(menu, showcase, blocking_panels, event.position, event.index, event.pressed, event.canceled, on_stage_tap)
	elif event is InputEventScreenDrag:
		update_stage_drag(menu, showcase, event.position, event.index, event.velocity.x)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		stage_pointer(menu, showcase, blocking_panels, event.position, -1, event.pressed, event.canceled, on_stage_tap)
	elif event is InputEventMouseMotion:
		update_stage_drag(menu, showcase, event.position, -1, event.velocity.x)

func can_start_stage_drag(menu: Node3D, turntable: Node3D, panels: Array, pos: Vector2) -> bool:
	if not menu.is_inside_tree() or not is_instance_valid(turntable) or not turntable.is_inside_tree():
		return false
	# 窄屏上展示区与滚动面板可能共用横坐标，优先让按钮和滚动区接收手势。
	for panel in panels:
		if is_instance_valid(panel) and (panel as Control).visible and (panel as Control).get_global_rect().has_point(pos):
			return false
	var bounds: Rect2 = menu.get_viewport().get_visible_rect()
	return bounds.has_point(pos) and pos.x >= maxf(540.0, bounds.size.x * 0.44) and pos.y >= 72.0

func stage_pointer(
		menu: Node3D,
		showcase: MenuShowcase3D,
		panels: Array,
		pos: Vector2,
		finger: int,
		pressed: bool,
		canceled: bool,
		on_tap: Callable
) -> void:
	if not pos.is_finite():
		if showcase.is_dragging_stage and finger == stage_touch_finger:
			cancel_stage_drag(showcase)
		return
	if pressed and not canceled:
		if showcase.is_dragging_stage or not can_start_stage_drag(menu, showcase.turntable, panels, pos):
			return
		showcase.is_dragging_stage = true
		stage_touch_finger = finger
		_stage_press_pos = pos
		_stage_tap_until = showcase.menu_time + 0.42
		drag_last_x = pos.x
		showcase.drag_vel = 0.0
	elif not showcase.is_dragging_stage or finger != stage_touch_finger:
		return
	elif canceled:
		cancel_stage_drag(showcase)
	else:
		var tap: bool = (
			showcase.menu_time <= _stage_tap_until
			and pos.distance_to(_stage_press_pos) <= STAGE_TAP_SLOP
			and can_start_stage_drag(menu, showcase.turntable, panels, pos)
		)
		showcase.is_dragging_stage = false
		stage_touch_finger = -1
		_stage_tap_until = -1.0
		if tap:
			on_tap.call()
		else:
			showcase.drag_idle_cooldown = 2.4
	menu.get_viewport().set_input_as_handled()

func update_stage_drag(menu: Node3D, showcase: MenuShowcase3D, pos: Vector2, finger: int, velocity_x: float) -> void:
	if not showcase.is_dragging_stage or finger != stage_touch_finger or not is_instance_valid(showcase.turntable):
		return
	menu.get_viewport().set_input_as_handled()
	if not pos.is_finite() or not is_finite(velocity_x):
		cancel_stage_drag(showcase)
		return
	if _stage_tap_until >= 0.0 and pos.distance_to(_stage_press_pos) <= STAGE_TAP_SLOP:
		return
	_stage_tap_until = -1.0 # 拖回起点也不触发轻点
	showcase.turntable.rotation.y += (pos.x - drag_last_x) * STAGE_DRAG_YAW
	drag_last_x = pos.x
	showcase.drag_vel = clampf(velocity_x * STAGE_DRAG_YAW, -4.5, 4.5)
