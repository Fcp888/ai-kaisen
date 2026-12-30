extends CanvasLayer
class_name KeybindPanel
## 通用自定义键位弹窗（大厅与战斗内共用；支持点击替换、添加多键、删除、冲突提示与恢复默认）

signal closed()

const KeybindStore = preload("res://scripts/ui/keybind/KeybindStore.gd")
const KeybindRowBuilder = preload("res://scripts/ui/keybind/KeybindRowBuilder.gd")

const COMBAT_ACTIONS: Array[String] = ["attack", "skill_q", "skill_e", "skill_r", "skill_f", "lock_toggle"]
const NUMPAD: Array[int] = [KEY_KP_4, KEY_KP_5, KEY_KP_7, KEY_KP_6, KEY_KP_8, KEY_KP_9]
const LAPTOP: Array[int] = [KEY_J, KEY_Q, KEY_E, KEY_R, KEY_F, KEY_TAB]

var backdrop: ColorRect = null
var _safe_center: CenterContainer = null
var _card_panel: PanelContainer = null
var rows_box: VBoxContainer = null
var conflict_label: Label = null
var status_label: Label = null
var _note_label: Label = null
var _preset_label: Label = null
var _preset_buttons: Array[Button] = []
var _footer: HFlowContainer = null
var _reset_all: Button = null
var _close_button: Button = null
var _previous_focus: Control = null
var _rows: Dictionary = {}
var _displayed_bindings: Dictionary = {}
var _conflicts: Dictionary = {}
var _key_style: StyleBoxFlat = null
var _listening_style: StyleBoxFlat = null
var _conflict_style: StyleBoxFlat = null
var _listen_revision: int = 0
var _gate_held: bool = false
static var _open_count: int = 0

var listening_action: String = ""
var listening_idx: int = -1
var listen_armed: bool = false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 20
	visible = false
	set_process_input(false)
	if not is_instance_valid(backdrop):
		KeybindRowBuilder.build_ui(self)
	if not visibility_changed.is_connected(_on_panel_visibility_changed):
		visibility_changed.connect(_on_panel_visibility_changed)
	_apply_safe_area()
	var viewport: Viewport = get_viewport()
	if viewport != null and not viewport.size_changed.is_connected(_apply_safe_area):
		viewport.size_changed.connect(_apply_safe_area)
	if not KeybindManager.bindings_changed.is_connected(_rebuild_rows):
		KeybindManager.bindings_changed.connect(_rebuild_rows)

func _exit_tree() -> void:
	_previous_focus = null
	if visible:
		visible = false
	else:
		_end_session()
	if is_instance_valid(KeybindManager) and KeybindManager.bindings_changed.is_connected(_rebuild_rows):
		KeybindManager.bindings_changed.disconnect(_rebuild_rows)
	var viewport: Viewport = get_viewport()
	if is_instance_valid(viewport) and viewport.size_changed.is_connected(_apply_safe_area):
		viewport.size_changed.disconnect(_apply_safe_area)
	request_ready()

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED:
			if not listening_action.is_empty():
				_abort_listen()

func _on_panel_visibility_changed() -> void:
	if not visible:
		_end_session()
		return
	if not is_inside_tree() or _gate_held:
		return
	_gate_held = true
	_open_count += 1
	KeybindManager.is_rebind_open = true
	set_process_input(true)
	_previous_focus = get_viewport().gui_get_focus_owner()
	_note_label.text = KeybindRowBuilder.note_base_text() + KeybindRowBuilder.touch_keybind_hint()
	_rebuild_rows()
	status_label.text = "选择要替换的按键，或点「+ 绑定」追加。Esc 取消监听，再按一次关闭。"
	# CanvasLayer 先发 visibility_changed，再向子控件传播显示状态。
	_focus_panel.call_deferred(_listen_revision)

func _focus_panel(revision: int) -> void:
	if revision == _listen_revision and visible and is_inside_tree() and _close_button.is_visible_in_tree():
		_close_button.grab_focus()

func _end_session() -> void:
	_cancel_listen()
	set_process_input(false)
	if not _gate_held:
		return
	_gate_held = false
	_open_count -= 1
	if is_instance_valid(KeybindManager):
		KeybindManager.is_rebind_open = _open_count > 0
	if is_instance_valid(_previous_focus) and _previous_focus.is_visible_in_tree():
		_previous_focus.grab_focus()
	_previous_focus = null

func open_panel() -> void:
	if not visible and is_inside_tree():
		visible = true

func close_panel() -> void:
	var was_active: bool = visible or not listening_action.is_empty() or listen_armed
	if visible and AudioManager.has_method("play_ui"):
		AudioManager.play_ui("cancel")
	if visible:
		visible = false
	else:
		_end_session()
	if was_active:
		closed.emit()

func _apply_safe_area() -> void:
	KeybindStore.apply_safe_area(self)

func _refresh_preset() -> void:
	KeybindStore.refresh_preset(self)

func _apply_preset(laptop: bool) -> void:
	KeybindStore.apply_preset(self, laptop)

func _on_reset_all() -> void:
	KeybindStore.on_reset_all(self)

func _reset_action(action: String) -> void:
	KeybindStore.reset_action(self, action)

func _remove_binding(action: String, idx: int) -> void:
	KeybindStore.remove_binding(self, action, idx)

func _refresh_conflicts() -> Dictionary:
	return KeybindStore.refresh_conflicts(self)

func _commit_spec(spec: String) -> void:
	KeybindStore.commit_spec(self, spec)

func _cancel_listen() -> void:
	var action: String = listening_action
	var idx: int = listening_idx
	_listen_revision += 1
	listening_action = ""
	listening_idx = -1
	listen_armed = false
	if action.is_empty():
		return
	if is_instance_valid(_reset_all):
		_reset_all.text = "恢复全部默认"
	if _rows.has(action):
		_refresh_key(action, idx)

func _abort_listen() -> void:
	_cancel_listen()
	status_label.text = "已取消修改，键位未变。"

func _start_listen(action: String, idx: int) -> void:
	if not visible or not is_inside_tree() or not _rows.has(action):
		return
	if listening_action == action and listening_idx == idx:
		return
	if idx < -1 or idx >= (_displayed_bindings.get(action, []) as Array).size():
		return
	_cancel_listen()
	_reset_all.text = "取消监听"
	listening_action = action
	listening_idx = idx
	var target: String = "追加绑定" if idx == -1 else "替换 " + KeybindManager.format_spec_full(str(_displayed_bindings[action][idx]))
	status_label.text = "「%s」%s · 按键盘或鼠标键，左键请点空白处。Esc 取消。" % [KeybindManager.get_action_label(action), target]
	_refresh_key(action, idx)
	_arm_listen.call_deferred(_listen_revision)

func _arm_listen(revision: int = -1) -> void:
	if (revision == -1 or revision == _listen_revision) and visible and is_inside_tree() and not listening_action.is_empty():
		listen_armed = true

func _input(event: InputEvent) -> void:
	if not visible or not is_inside_tree():
		return
	if event is InputEventKey and event.pressed and (event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE):
		get_viewport().set_input_as_handled()
		if event.echo:
			return
		if listening_action.is_empty():
			close_panel()
		else:
			_abort_listen()
		return
	if listening_action.is_empty() or not listen_armed:
		return
	if event is InputEventKey:
		var ke: InputEventKey = event as InputEventKey
		if not ke.pressed:
			return
		get_viewport().set_input_as_handled()
		if ke.echo:
			return
		var spec: String = KeybindManager.event_to_spec(ke)
		if spec != "":
			_commit_spec(spec)
		else:
			status_label.text = "该按键无法绑定，请换一个键或按 Esc 取消。"
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		# 触摸模拟的点击交给 GUI，真实鼠标也要能点取消和关闭。
		if not mb.pressed or mb.canceled or mb.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			var hovered: Control = get_viewport().gui_get_hovered_control()
			if _footer.get_global_rect().has_point(mb.position) or (hovered is BaseButton and _card_panel.is_ancestor_of(hovered)):
				return
		var spec: String = KeybindManager.event_to_spec(mb)
		if spec == "":
			return
		get_viewport().set_input_as_handled()
		_commit_spec(spec)

func _rebuild_rows() -> void:
	# 隐藏期间只保留订阅，打开时直接比对最终配置。管理器会原地删除冲突键，须深拷贝。
	if not visible or not is_inside_tree() or rows_box == null:
		return
	var current: Dictionary = KeybindManager.current_bindings
	if not _rows.is_empty() and current == _displayed_bindings:
		return
	if not listening_action.is_empty() and current.get(listening_action) != _displayed_bindings.get(listening_action):
		_abort_listen()
		status_label.text = "当前动作的键位已更新，请重新选择要修改的按键。"
	var previous: Dictionary = _displayed_bindings
	var old_conflicts: Dictionary = _conflicts
	_displayed_bindings = current.duplicate(true)
	_refresh_preset()
	_conflicts = _refresh_conflicts()
	for item: Dictionary in KeybindManager.ACTION_META:
		var aid: String = str(item.id)
		if not _rows.has(aid):
			KeybindRowBuilder.build_row(self, aid, str(item.label))
		elif previous.get(aid) == current.get(aid) and old_conflicts == _conflicts:
			continue
		KeybindRowBuilder.sync_row(self, aid)

func _refresh_key(aid: String, idx: int) -> void:
	KeybindRowBuilder.refresh_key(self, aid, idx)
