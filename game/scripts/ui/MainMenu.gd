extends Node3D
class_name MainMenu
## 3D 大厅入口。负责页面路由、输入、外部信号和整个菜单的生命周期。

enum Page { HOME, ROSTER, LAN }

const MenuStyle = preload("res://scripts/ui/menu/MenuStyle.gd")
const MenuShowcase3D = preload("res://scripts/ui/menu/MenuShowcase3D.gd")
const MenuHistoryModal = preload("res://scripts/ui/menu/MenuHistoryModal.gd")
const MenuGuideModal = preload("res://scripts/ui/menu/MenuGuideModal.gd")
const MenuMatchOptions = preload("res://scripts/ui/menu/MenuMatchOptions.gd")
const MenuHomePage = preload("res://scripts/ui/menu/MenuHomePage.gd")
const MenuRosterPage = preload("res://scripts/ui/menu/MenuRosterPage.gd")
const MenuLanPage = preload("res://scripts/ui/menu/MenuLanPage.gd")
const MenuTopBarLayout = preload("res://scripts/ui/menu/MenuTopBarLayout.gd")
const MenuStageInput = preload("res://scripts/ui/menu/MenuStageInput.gd")
const MenuPageTransition = preload("res://scripts/ui/menu/MenuPageTransition.gd")

# 阵容、战斗结算和展示脚本仍可通过 MainMenu 读取原常量。
const GENERIC_PORTRAIT_UV = MenuStyle.GENERIC_PORTRAIT_UV
const Cc0Anims = MenuShowcase3D.Cc0Anims
const SHOWCASE_BLEND = MenuShowcase3D.SHOWCASE_BLEND
const SHOWCASE_HOP_TIME = MenuShowcase3D.SHOWCASE_HOP_TIME
const SPELL_ENTER = MenuShowcase3D.SPELL_ENTER
const SPELL_SHOOT = MenuShowcase3D.SPELL_SHOOT
const DOMAIN_RAISE = MenuShowcase3D.DOMAIN_RAISE
const NINJA_JUMP = MenuShowcase3D.NINJA_JUMP
const SHOWCASE_FALLBACKS = MenuShowcase3D.SHOWCASE_FALLBACKS
const SHOWCASE_NAMES = MenuShowcase3D.SHOWCASE_NAMES
const SHOWCASE_REEL: Array[String] = MenuShowcase3D.SHOWCASE_REEL
const HistoryStore = MenuHistoryModal.HistoryStore
const ROSTER_DIFF_NAMES: Array[String] = MenuRosterPage.ROSTER_DIFF_NAMES
const ROSTER_DIFF_DESCS: Array[String] = MenuRosterPage.ROSTER_DIFF_DESCS
const SKILL_TAGS = MenuRosterPage.SKILL_TAGS
const LAN_SCAN_DOTS: Array[String] = MenuLanPage.LAN_SCAN_DOTS
const STAGE_TAP_SLOP := MenuStageInput.STAGE_TAP_SLOP
const STAGE_DRAG_YAW := MenuStageInput.STAGE_DRAG_YAW

var _showcase: MenuShowcase3D = MenuShowcase3D.new(self)
var _options: MenuMatchOptions = MenuMatchOptions.new(_lan_config_locked)
var _home: MenuHomePage = MenuHomePage.new()
var _roster: MenuRosterPage = MenuRosterPage.new(_options)
var _lan: MenuLanPage = MenuLanPage.new(self, _options)
var _history: MenuHistoryModal = MenuHistoryModal.new()
var _guide: MenuGuideModal = MenuGuideModal.new()
var _chrome: MenuTopBarLayout = MenuTopBarLayout.new()
var _stage_input: MenuStageInput = MenuStageInput.new()
var _transition: MenuPageTransition = MenuPageTransition.new()

var current_page: Page = Page.HOME
## 场景切换防重入：change_scene_to_file 延迟到帧末生效，连点 / RPC 与按钮同帧触发时只放行首次。
var _scene_change_requested: bool = false

# ---- UI 页面容器 ----
var ui_root: Control = null
var input_mode_buttons: Array[Button] = []
var top_bar: Control = null
var back_btn: Button = null
var page_badge_label: Label = null
var page_badge_panel: PanelContainer = null
var _page_shown: bool = false
var _styled_stage: String = ""
var _styled_format: Vector2i = Vector2i(-1, -1)
var _displayed_character: String = ""
var _touch_layout: int = -1
var _lobby_refresh_pending: bool = false
var _room_snapshot: Array = []
var keybind_panel: KeybindPanel = null
var settings_panel: SettingsPanel = null
var bgm_btn: Button = null
var settings_btn: Button = null

#region 兼容属性
var _stage_touch_finger: int:
	get: return _stage_input.stage_touch_finger
	set(value): _stage_input.stage_touch_finger = value
var drag_last_x: float:
	get: return _stage_input.drag_last_x
	set(value): _stage_input.drag_last_x = value
var active_panel_tween: Tween:
	get: return _transition.active_panel_tween
	set(value): _transition.active_panel_tween = value
var page_home: Control:
	get: return _home.page_home
	set(value): _home.page_home = value
var history_overlay: ColorRect:
	get: return _history.history_overlay
	set(value): _history.history_overlay = value
var history_btn: Button:
	get: return _history.history_btn
	set(value): _history.history_btn = value
var history_close: Button:
	get: return _history.history_close
	set(value): _history.history_close = value
var guide_overlay: ColorRect:
	get: return _guide.guide_overlay
	set(value): _guide.guide_overlay = value
var guide_btn: Button:
	get: return _guide.guide_btn
	set(value): _guide.guide_btn = value
var guide_close: Button:
	get: return _guide.guide_close
	set(value): _guide.guide_close = value
var roster_mode: GameState.GameMode:
	get: return _roster.roster_mode
	set(value): _roster.roster_mode = value
var page_roster: Control:
	get: return _roster.page_roster
	set(value): _roster.page_roster = value
var roster_mode_cta: Button:
	get: return _roster.roster_mode_cta
	set(value): _roster.roster_mode_cta = value
var page_lan: Control:
	get: return _lan.page_lan
	set(value): _lan.page_lan = value
var lan_rooms_box: VBoxContainer:
	get: return _lan.lan_rooms_box
	set(value): _lan.lan_rooms_box = value
var lan_slot_owners: Array[Label]:
	get: return _lan.lan_slot_owners
	set(value): _lan.lan_slot_owners = value
var lan_start_btn: Button:
	get: return _lan.lan_start_btn
	set(value): _lan.lan_start_btn = value
var accent_tween: Tween:
	get: return _showcase.accent_tween
	set(value): _showcase.accent_tween = value
var camera: Camera3D:
	get: return _showcase.camera
	set(value): _showcase.camera = value
var turntable: Node3D:
	get: return _showcase.turntable
	set(value): _showcase.turntable = value
var menu_time: float:
	get: return _showcase.menu_time
	set(value): _showcase.menu_time = value
var cam_target_pos: Vector3:
	get: return _showcase.cam_target_pos
	set(value): _showcase.cam_target_pos = value
var cam_target_look: Vector3:
	get: return _showcase.cam_target_look
	set(value): _showcase.cam_target_look = value
var is_dragging_stage: bool:
	get: return _showcase.is_dragging_stage
	set(value): _showcase.is_dragging_stage = value
var drag_vel: float:
	get: return _showcase.drag_vel
	set(value): _showcase.drag_vel = value
var drag_idle_cooldown: float:
	get: return _showcase.drag_idle_cooldown
	set(value): _showcase.drag_idle_cooldown = value
var world_env: WorldEnvironment:
	get: return _showcase.world_env
	set(value): _showcase.world_env = value
var stage_plaque: PanelContainer:
	get: return _showcase.stage_plaque
	set(value): _showcase.stage_plaque = value
#endregion

# 内部模块与菜单同寿命。全局单例和视口信号在进出场景树时单独管理。
func _init() -> void:
	_home.roster_requested.connect(_open_roster)
	_home.lan_requested.connect(_switch_page.bind(Page.LAN))
	_home.keybinds_requested.connect(_open_keybinds)
	_home.quick_match_requested.connect(_quick_match)
	_roster.keybinds_requested.connect(_open_keybinds)
	_roster.preview_requested.connect(_refresh_preview)
	_roster.clip_requested.connect(trigger_showcase_clip)
	_roster.config_changed.connect(_refresh_stage_fmt_btns)
	_roster.launch_requested.connect(_launch_arena)
	_lan.preview_requested.connect(_refresh_preview)
	_lan.config_changed.connect(_refresh_stage_fmt_btns)
	_history.reopen_requested.connect(_on_history_reopened)
	_history.launch_requested.connect(_launch_arena)
	_showcase.preview_changed.connect(_refresh_character_ui)

func _ready() -> void:
	AudioManager.play_bgm("menu", 0.6)
	if not is_instance_valid(ui_root):
		_showcase.build_stage()
		_build_ui()
		keybind_panel = KeybindPanel.new()
		add_child(keybind_panel)
		settings_panel = SettingsPanel.new()
		add_child(settings_panel)
		keybind_panel.visibility_changed.connect(_cancel_stage_drag)
		settings_panel.visibility_changed.connect(_cancel_stage_drag)
		settings_panel.glow_changed.connect(_on_glow_changed)
		settings_panel.bgm_mute_changed.connect(_on_bgm_mute_changed)
	_scene_change_requested = false
	_set_external_signals(true)
	_apply_safe_area()
	_on_glow_changed(settings_panel.glow_enabled)
	_refresh_bgm_button()
	_on_touch_mode_changed()
	_refresh_preview(GameState.local_char_id, true)
	_switch_page(current_page, false)

func _set_external_signals(enabled: bool) -> void:
	_transition.set_external_signals(self, enabled)

func _on_bgm_mute_changed(_muted: bool) -> void:
	_refresh_bgm_button()

# 房主改赛制通常连续发 config、lobby 和 slot 通知。帧末只读取一次最新名单。
func _queue_lobby_refresh() -> void:
	if current_page == Page.LAN and not _lobby_refresh_pending and not _scene_change_requested:
		_lobby_refresh_pending = true
		call_deferred("_flush_lobby_refresh")

func _flush_lobby_refresh() -> void:
	if not _lobby_refresh_pending:
		return
	_lobby_refresh_pending = false
	if is_inside_tree() and current_page == Page.LAN and not _scene_change_requested:
		_refresh_lan_lobby()

func _on_slot_configs_updated() -> void:
	if current_page == Page.LAN:
		_queue_lobby_refresh()
	elif current_page == Page.ROSTER:
		_options.refresh_domain_scale_btns()

func _on_ping_updated(_ms: int) -> void:
	if current_page == Page.LAN:
		# 房主每位玩家的延迟各自变化，同步刷新槽位，不动房间、赛制和搜索控件。
		_lan._refresh_slots(int(GameState.match_format), NetworkManager.lobby_peers)

func _on_match_config_changed(_stage_id: String, _fmt: int) -> void:
	_sync_match_options()
	_queue_lobby_refresh()

func _on_lobby_updated(_peers: Dictionary, _stage_id: String, _fmt: int) -> void:
	_queue_lobby_refresh()

## 统一进入 Arena：同一帧内连点 / 按钮与 RPC 同时触发时只执行一次 change_scene_to_file。
func _launch_arena() -> void:
	if _scene_change_requested:
		return
	_scene_change_requested = true
	if NetworkManager.has_method("set_lan_discovery_active"):
		NetworkManager.set_lan_discovery_active(false)
	# 触控拖拽与预览动画不再需要；场景切换前先停手，避免帧末前继续响应输入。
	_cancel_stage_drag()
	var err: Error = get_tree().change_scene_to_file("res://scenes/Arena.tscn")
	if err != OK:
		_scene_change_requested = false
		_resume_lan_discovery_if_idle()

func _exit_tree() -> void:
	_set_external_signals(false)
	_lobby_refresh_pending = false
	_page_shown = false
	_displayed_character = ""
	_styled_stage = ""
	_styled_format = Vector2i(-1, -1)
	_touch_layout = -1
	_room_snapshot.clear()
	_finish_panel_transition()
	_cancel_stage_drag()
	_clear_preview()
	# 已装到角色上的动画是独立副本，清理源片段不会中断战斗播放器。
	Cc0Anims.clear_cache()
	if accent_tween != null and accent_tween.is_valid():
		accent_tween.kill()
	accent_tween = null
	if is_instance_valid(NetworkManager) and NetworkManager.has_method("set_lan_discovery_active"):
		NetworkManager.set_lan_discovery_active(false)
	# 同一实例重新挂树时复用页面，等子节点入树后再恢复预览和外部订阅。
	request_ready()

func _on_start_match_rpc(_p1: String, _p2: String) -> void:
	if current_page == Page.LAN and NetworkManager.is_lan_active():
		GameState.reset_round_scores()
		_launch_arena()

# 供 QA 与外部脚本切换页面：home / roster / training / lan
func show_page(page_name: String) -> void:
	match page_name.to_lower():
		"roster":
			_open_roster(GameState.GameMode.VS_AI, false)
		"training":
			_open_roster(GameState.GameMode.TRAINING, false)
		"lan":
			_switch_page(Page.LAN, false)
		_:
			_switch_page(Page.HOME, false)

func _open_roster(mode: GameState.GameMode, animate: bool = true) -> void:
	if roster_mode != mode:
		roster_mode = mode
		_refresh_roster_mode_ui()
	_switch_page(Page.ROSTER, animate)

func _quick_match() -> void:
	roster_mode = GameState.GameMode.VS_AI
	_roster.start_roster_match()

func _open_keybinds() -> void:
	if keybind_panel:
		keybind_panel.open_panel()

# ====================== 页面切换与状态刷新 ======================
func _finish_panel_transition() -> void:
	_transition.finish_panel_transition(page_roster, page_lan)

func _switch_page(target: Page, animate: bool = true) -> void:
	if not is_inside_tree() or _scene_change_requested:
		return
	if _page_shown and current_page == target:
		if not animate:
			_finish_panel_transition()
		_sync_match_options()
		return
	_cancel_stage_drag()
	_finish_panel_transition()
	var leaving_lan: bool = current_page == Page.LAN and target != Page.LAN
	current_page = target
	_page_shown = true
	if leaving_lan:
		_lobby_refresh_pending = false
		if NetworkManager.has_method("set_lan_discovery_active"):
			NetworkManager.set_lan_discovery_active(false)
		if NetworkManager.peer != null or GameState.mode in [GameState.GameMode.LAN_CLIENT, GameState.GameMode.LAN_HOST]:
			NetworkManager.close_connection()
		_lan.set_lan_status("准备就绪：建房或加入房间后即可开战。")
	var is_home: bool = target == Page.HOME
	var is_roster: bool = target == Page.ROSTER
	var is_lan: bool = target == Page.LAN

	back_btn.visible = not is_home
	page_badge_panel.visible = not is_home
	if not is_home:
		page_badge_label.text = _roster.title_text() if is_roster else "局域网联机 · ENet"
		cam_target_pos = Vector3(-0.42, 1.38, 3.60)
		cam_target_look = Vector3(0.32, 0.94, 0.0)
	else:
		cam_target_pos = Vector3(-0.22, 1.30, 3.16)
		cam_target_look = Vector3(0.45, 0.96, 0.0)

	page_home.visible = is_home
	page_roster.visible = is_roster
	page_lan.visible = is_lan
	_refresh_stage_fmt_btns()
	if is_lan:
		_lan.refresh_lan_ip()
		if NetworkManager.has_method("set_lan_discovery_active"):
			NetworkManager.set_lan_discovery_active(true)
		else:
			NetworkManager.refresh_discovery()
	if animate:
		var active_ctrl: Control = page_home if is_home else (page_roster if is_roster else page_lan)
		_transition.animate_panel_in(self, active_ctrl)

func _refresh_roster_mode_ui() -> void:
	_roster.refresh_roster_mode_ui()
	if current_page == Page.ROSTER and page_badge_label:
		page_badge_label.text = _roster.title_text()

func _refresh_stage_fmt_btns() -> void:
	var restyled: bool = _sync_match_options()
	if current_page == Page.LAN:
		_refresh_lan_lobby()
	elif current_page == Page.ROSTER and not restyled:
		_options.refresh_domain_scale_btns()

func _sync_match_options() -> bool:
	var stage_changed: bool = _styled_stage != GameState.selected_stage_id
	var format_key := Vector2i(int(GameState.match_format), GameState.match_rounds_to_win)
	if not stage_changed and format_key == _styled_format:
		return false
	if stage_changed:
		_styled_stage = GameState.selected_stage_id
		_options.refresh_stage_buttons()
	_styled_format = format_key
	_roster.refresh_bo_visibility()
	# 此方法也写场地说明和领域提示，单独切换场地时仍需刷新。
	_options.refresh_format_buttons()
	return true

func _lan_config_locked() -> bool:
	return current_page == Page.LAN and NetworkManager.peer != null and not NetworkManager.is_hosting

func _refresh_preview(char_id: String, quiet_idle: bool = false) -> void:
	if not is_instance_valid(turntable) or not turntable.is_inside_tree():
		return
	_cancel_stage_drag()
	_showcase.refresh_preview(char_id, quiet_idle)

func _refresh_character_ui() -> void:
	# 重复选中当前角色仍播放致意动作，跳过战绩读盘和全部卡片的重复着色。
	if _displayed_character == GameState.local_char_id:
		return
	_displayed_character = GameState.local_char_id
	_home.refresh_badge()
	_roster.refresh_roster_cards()
	_roster.refresh_roster_info()
	_roster.refresh_roster_skills()
	_lan.refresh_lan_cards()
	if current_page == Page.LAN:
		_lan.refresh_lan_matchup()

func _process(delta: float) -> void:
	_showcase.advance_clock(delta)
	if current_page == Page.LAN:
		_lan.update_lan_scan_dots(menu_time)
	_showcase.update_camera(delta)
	_update_showcase(delta)
	_showcase.update_turntable(delta)

func _update_showcase(delta: float) -> void:
	var modal_open: bool = (
		is_instance_valid(history_overlay)
		or (is_instance_valid(guide_overlay) and guide_overlay.visible)
		or (is_instance_valid(keybind_panel) and keybind_panel.visible)
		or (is_instance_valid(settings_panel) and settings_panel.visible)
	)
	_showcase.update_showcase(delta, modal_open)

# ---- 键盘、鼠标和触控 ----
func _input(event: InputEvent) -> void:
	if _scene_change_requested:
		return
	var cta_disabled: bool = roster_mode_cta != null and roster_mode_cta.disabled
	_stage_input.handle_input(
		self,
		event,
		_showcase,
		keybind_panel,
		settings_panel,
		history_overlay,
		guide_overlay,
		current_page == Page.HOME,
		current_page == Page.ROSTER,
		cta_disabled,
		[page_home, page_roster, page_lan, top_bar, stage_plaque],
		_close_history,
		_toggle_guide,
		_roster.start_roster_match,
		_switch_to_home,
		_on_stage_action_pressed
	)

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED,
			NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_PAUSED]:
		_cancel_stage_drag()

func _cancel_stage_drag() -> void:
	_stage_input.cancel_stage_drag(_showcase)

func _switch_to_home() -> void:
	_switch_page(Page.HOME)

# ====================== 构建全部 UI ======================
func _build_ui() -> void:
	var canvas := CanvasLayer.new()
	add_child(canvas)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(root)
	ui_root = root

	_build_top_bar(root)
	_showcase.build_plaque(root)
	_home.build(root, _make_input_mode_capsule("HomeInputModeCapsule"))
	_roster.build(root, _make_input_mode_capsule("RosterInputModeCapsule"))
	_refresh_roster_mode_ui()
	_lan.build(root)
	_guide.build(root, _fit_modal, _toggle_guide)

func _build_top_bar(root: Control) -> void:
	var refs: Dictionary = _chrome.build_top_bar(
		root, _on_back_pressed, _on_bgm_pressed, _on_settings_pressed, _toggle_guide, _open_history
	)
	top_bar = refs["top_bar"] as Control
	back_btn = refs["back_btn"] as Button
	page_badge_panel = refs["page_badge_panel"] as PanelContainer
	page_badge_label = refs["page_badge_label"] as Label
	bgm_btn = refs["bgm_btn"] as Button
	settings_btn = refs["settings_btn"] as Button
	guide_btn = refs["guide_btn"] as Button
	history_btn = refs["history_btn"] as Button

func _on_back_pressed() -> void:
	AudioManager.play("ui_click", -1.5)
	_switch_page(Page.HOME)

func _on_bgm_pressed() -> void:
	AudioManager.play("ui_click", -1.5)
	AudioManager.toggle_bgm_mute()
	_refresh_bgm_button()
	if settings_panel != null:
		settings_panel.sync_bgm_from_audio(true)

func _on_settings_pressed() -> void:
	AudioManager.play("ui_click", -1.5)
	if settings_panel != null:
		settings_panel.open_panel()

func _open_history() -> void:
	if is_instance_valid(history_overlay) or guide_overlay.visible or keybind_panel.visible or settings_panel.visible:
		return
	_cancel_stage_drag()
	_history.open_history(ui_root, _fit_modal)

func _on_history_reopened() -> void:
	_refresh_roster_info()
	_open_history()

func _toggle_guide() -> void:
	if is_instance_valid(history_overlay) or keybind_panel.visible or settings_panel.visible:
		return
	AudioManager.play("ui_click", -1.5)
	_cancel_stage_drag()
	_guide.toggle()

func _apply_safe_area() -> void:
	if ui_root == null:
		return
	_finish_panel_transition()
	_cancel_stage_drag()
	var overlays: Array[ColorRect] = [guide_overlay, history_overlay]
	_chrome.apply_safe_area(self, ui_root, top_bar, overlays)

func _fit_modal(card: Control) -> void:
	_chrome.fit_modal(card, ui_root)

func _make_input_mode_capsule(node_name: String) -> Button:
	return _chrome.make_input_mode_capsule(node_name, _open_input_mode_settings, input_mode_buttons)

func _open_input_mode_settings() -> void:
	AudioManager.play("ui_click", -1.5)
	_cancel_stage_drag()
	if settings_panel != null and settings_panel.has_method("open_panel"):
		settings_panel.open_panel()

func _on_touch_mode_changed(_active: bool = false) -> void:
	var touch: bool = MenuStyle.is_touch_input_active()
	if _touch_layout == int(touch):
		return
	_touch_layout = int(touch)
	_chrome.apply_touch_mode(touch, input_mode_buttons, [page_roster, page_lan], guide_close, history_close)

func _refresh_bgm_button() -> void:
	_chrome.refresh_bgm_button(bgm_btn)

#region 兼容方法（供 QA 与外部回调调用）
func trigger_showcase_clip(clip_name: String = "") -> void:
	_showcase.trigger_showcase_clip(clip_name)

func _tint_showcase(tint: Color) -> void:
	_showcase.tint_showcase(tint)

func _clear_preview() -> void:
	_showcase.clear_preview()

func _on_glow_changed(enabled: bool) -> void:
	_showcase.set_glow_enabled(enabled)

func _on_stage_action_pressed() -> void:
	_showcase.on_stage_action_pressed()

func _close_history() -> void:
	_history.close_history()

func _refresh_roster_info() -> void:
	_roster.refresh_roster_info()

func _refresh_roster_skills() -> void:
	_roster.refresh_roster_skills()

func _on_rooms_updated(rooms: Array) -> void:
	if current_page != Page.LAN or not is_instance_valid(lan_rooms_box):
		return
	if rooms.is_empty() and _room_snapshot.is_empty() and lan_rooms_box.get_child_count() > 0:
		_lan.update_lan_scan_dots(menu_time)
		return
	var snapshot: Array = _transition.build_rooms_snapshot(rooms)
	if snapshot == _room_snapshot and lan_rooms_box.get_child_count() > 0:
		_lan.update_lan_scan_dots(menu_time)
		return
	_room_snapshot = snapshot
	_lan.on_rooms_updated(rooms, menu_time)

func _refresh_lan_lobby() -> void:
	_lobby_refresh_pending = false
	_lan.refresh_lan_lobby()

func _on_remote_char_selected(cid: String) -> void:
	_lan.on_remote_char_selected(cid)

func _on_peer_connected(id: int) -> void:
	_lan.on_peer_connected(id)

func _on_peer_disconnected(id: int) -> void:
	_lan.on_peer_disconnected(id)
	_resume_lan_discovery_if_idle()

func _on_conn_failed() -> void:
	_lan.on_conn_failed()
	_resume_lan_discovery_if_idle()

# join_host/close_connection 会关闭探活；连接失败或掉线后仍停留在联机页时恢复自动搜房。
func _resume_lan_discovery_if_idle() -> void:
	if current_page == Page.LAN and not NetworkManager.is_hosting and not NetworkManager.is_client_connected \
			and NetworkManager.has_method("set_lan_discovery_active"):
		NetworkManager.set_lan_discovery_active(true)

# 头像读取无需等待 _ready，裸实例也能使用。
func _load_portrait(cid: String) -> Texture2D:
	return MenuStyle.load_portrait(cid)
#endregion
