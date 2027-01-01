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
const MenuSceneFlow = preload("res://scripts/ui/menu/MenuSceneFlow.gd")
const MenuUiBridge = preload("res://scripts/ui/menu/MenuUiBridge.gd")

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
	MenuUiBridge.connect_internal_signals(self, Page.LAN)

func _ready() -> void:
	AudioManager.play_bgm("menu", 0.6)
	MenuUiBridge.ensure_built(self)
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

func _queue_lobby_refresh() -> void:
	MenuSceneFlow.queue_lobby_refresh(self)

func _flush_lobby_refresh() -> void:
	MenuSceneFlow.flush_lobby_refresh(self)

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

func _launch_arena() -> void:
	MenuSceneFlow.launch_arena(self)

func _exit_tree() -> void:
	MenuSceneFlow.cleanup_on_exit(self)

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
	MenuSceneFlow.switch_page(self, target, animate)

func _refresh_roster_mode_ui() -> void:
	_roster.refresh_roster_mode_ui()
	if current_page == Page.ROSTER and page_badge_label:
		page_badge_label.text = _roster.title_text()

func _refresh_stage_fmt_btns() -> void:
	MenuSceneFlow.refresh_stage_fmt_btns(self)

func _sync_match_options() -> bool:
	return MenuSceneFlow.sync_match_options(self)

func _lan_config_locked() -> bool:
	return current_page == Page.LAN and NetworkManager.peer != null and not NetworkManager.is_hosting

func _refresh_preview(char_id: String, quiet_idle: bool = false) -> void:
	if not is_instance_valid(turntable) or not turntable.is_inside_tree():
		return
	_cancel_stage_drag()
	_showcase.refresh_preview(char_id, quiet_idle)

func _refresh_character_ui() -> void:
	MenuSceneFlow.refresh_character_ui(self)

func _process(delta: float) -> void:
	_showcase.advance_clock(delta)
	if current_page == Page.LAN:
		_lan.update_lan_scan_dots(menu_time)
	_showcase.update_camera(delta)
	_update_showcase(delta)
	_showcase.update_turntable(delta)

func _update_showcase(delta: float) -> void:
	_showcase.update_showcase(delta, MenuUiBridge.has_modal_open(self))

# ---- 键盘、鼠标和触控 ----
func _input(event: InputEvent) -> void:
	MenuUiBridge.handle_input(self, event)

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
	MenuUiBridge.build_ui(self)

func _build_top_bar(root: Control) -> void:
	MenuUiBridge.build_top_bar(self, root)

func _on_back_pressed() -> void:
	AudioManager.play("ui_click", -1.5)
	_switch_page(Page.HOME)

func _on_bgm_pressed() -> void:
	MenuUiBridge.on_bgm_pressed(self)

func _on_settings_pressed() -> void:
	MenuUiBridge.on_settings_pressed(self)

func _open_history() -> void:
	MenuUiBridge.open_history(self)

func _on_history_reopened() -> void:
	_refresh_roster_info()
	_open_history()

func _toggle_guide() -> void:
	MenuUiBridge.toggle_guide(self)

func _apply_safe_area() -> void:
	MenuUiBridge.apply_safe_area(self)

func _fit_modal(card: Control) -> void:
	_chrome.fit_modal(card, ui_root)

func _make_input_mode_capsule(node_name: String) -> Button:
	return _chrome.make_input_mode_capsule(node_name, _open_input_mode_settings, input_mode_buttons)

func _open_input_mode_settings() -> void:
	MenuUiBridge.open_input_mode_settings(self)

func _on_touch_mode_changed(_active: bool = false) -> void:
	MenuUiBridge.on_touch_mode_changed(self)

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
	MenuSceneFlow.on_rooms_updated(self, rooms)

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

func _resume_lan_discovery_if_idle() -> void:
	MenuSceneFlow.resume_lan_discovery_if_idle(self)

# 头像读取无需等待 _ready，裸实例也能使用。
func _load_portrait(cid: String) -> Texture2D:
	return MenuStyle.load_portrait(cid)
#endregion
