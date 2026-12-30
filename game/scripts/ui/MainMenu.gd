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
const STAGE_TAP_SLOP := 10.0
const STAGE_DRAG_YAW := 0.011

var _showcase: MenuShowcase3D = MenuShowcase3D.new(self)
var _options: MenuMatchOptions = MenuMatchOptions.new(_lan_config_locked)
var _home: MenuHomePage = MenuHomePage.new()
var _roster: MenuRosterPage = MenuRosterPage.new(_options)
var _lan: MenuLanPage = MenuLanPage.new(self, _options)
var _history: MenuHistoryModal = MenuHistoryModal.new()
var _guide: MenuGuideModal = MenuGuideModal.new()

var current_page: Page = Page.HOME
var _stage_touch_finger: int = -1
## 场景切换防重入：change_scene_to_file 延迟到帧末生效，连点 / RPC 与按钮同帧触发时只放行首次。
var _scene_change_requested: bool = false
var _stage_press_pos := Vector2.ZERO
var _stage_tap_until := -1.0
var drag_last_x: float = 0.0

# ---- UI 页面容器 ----
var ui_root: Control = null
var input_mode_buttons: Array[Button] = []
var top_bar: Control = null
var back_btn: Button = null
var page_badge_label: Label = null
var page_badge_panel: PanelContainer = null
var active_panel_tween: Tween = null
var _sliding_panel: Control
var _panel_rest_x := 0.0
var _page_shown := false
var _styled_stage := ""
var _styled_format := Vector2i(-1, -1)
var _displayed_character := ""
var _touch_layout := -1
var _lobby_refresh_pending := false
var _room_snapshot: Array = []
var keybind_panel: KeybindPanel = null
var settings_panel: SettingsPanel = null
var bgm_btn: Button = null
var settings_btn: Button = null

#region 兼容属性
# 直接读写模块持有的状态，避免选角或退出场景时出现两个副本。
var page_home: Control:
	get: return _home.page_home
	set(value): _home.page_home = value
var home_cur_portrait: TextureRect:
	get: return _home.home_cur_portrait
	set(value): _home.home_cur_portrait = value
var home_cur_label: Label:
	get: return _home.home_cur_label
	set(value): _home.home_cur_label = value

# 弹窗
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

# 选人和训练
var roster_mode: GameState.GameMode:
	get: return _roster.roster_mode
	set(value): _roster.roster_mode = value
var page_roster: Control:
	get: return _roster.page_roster
	set(value): _roster.page_roster = value
var roster_mode_cta: Button:
	get: return _roster.roster_mode_cta
	set(value): _roster.roster_mode_cta = value
var roster_char_cards: Dictionary:
	get: return _roster.roster_char_cards
	set(value): _roster.roster_char_cards = value
var roster_enemy_cards: Dictionary:
	get: return _roster.roster_enemy_cards
	set(value): _roster.roster_enemy_cards = value
var roster_diff_btns: Dictionary:
	get: return _roster.roster_diff_btns
	set(value): _roster.roster_diff_btns = value
var roster_diff_row: Control:
	get: return _roster.roster_diff_row
	set(value): _roster.roster_diff_row = value
var reset_habits: Button:
	get: return _roster.reset_habits
	set(value): _roster.reset_habits = value
var roster_diff_hint: Label:
	get: return _roster.roster_diff_hint
	set(value): _roster.roster_diff_hint = value
var roster_bo_row: HBoxContainer:
	get: return _roster.roster_bo_row
	set(value): _roster.roster_bo_row = value
var roster_hero_name: Label:
	get: return _roster.roster_hero_name
	set(value): _roster.roster_hero_name = value
var roster_hero_tag: Label:
	get: return _roster.roster_hero_tag
	set(value): _roster.roster_hero_tag = value
var roster_hero_record: Label:
	get: return _roster.roster_hero_record
	set(value): _roster.roster_hero_record = value
var roster_hp_bar: ProgressBar:
	get: return _roster.roster_hp_bar
	set(value): _roster.roster_hp_bar = value
var roster_spd_bar: ProgressBar:
	get: return _roster.roster_spd_bar
	set(value): _roster.roster_spd_bar = value
var roster_hp_val: Label:
	get: return _roster.roster_hp_val
	set(value): _roster.roster_hp_val = value
var roster_spd_val: Label:
	get: return _roster.roster_spd_val
	set(value): _roster.roster_spd_val = value
var roster_skill_tabs: Dictionary:
	get: return _roster.roster_skill_tabs
	set(value): _roster.roster_skill_tabs = value
var roster_skill_slot: String:
	get: return _roster.roster_skill_slot
	set(value): _roster.roster_skill_slot = value
var roster_skill_rows: Dictionary:
	get: return _roster.roster_skill_rows
	set(value): _roster.roster_skill_rows = value

# 单机和联机规则
var roster_stage_btns: Dictionary:
	get: return _options.roster_stage_btns
	set(value): _options.roster_stage_btns = value
var roster_fmt_btns: Dictionary:
	get: return _options.roster_fmt_btns
	set(value): _options.roster_fmt_btns = value
var roster_bo_btns: Dictionary:
	get: return _options.roster_bo_btns
	set(value): _options.roster_bo_btns = value
var domain_mode_btns: Array[Button]:
	get: return _options.domain_mode_btns
	set(value): _options.domain_mode_btns = value
var arena_scale_btns: Array[Button]:
	get: return _options.arena_scale_btns
	set(value): _options.arena_scale_btns = value
var roster_stage_desc_label: Label:
	get: return _options.roster_stage_desc_label
	set(value): _options.roster_stage_desc_label = value
var lan_domain_scale_hint: Label:
	get: return _options.lan_domain_scale_hint
	set(value): _options.lan_domain_scale_hint = value
var lan_stage_btns: Dictionary:
	get: return _options.lan_stage_btns
	set(value): _options.lan_stage_btns = value
var lan_fmt_btns: Dictionary:
	get: return _options.lan_fmt_btns
	set(value): _options.lan_fmt_btns = value

# 局域网房间
var page_lan: Control:
	get: return _lan.page_lan
	set(value): _lan.page_lan = value
var lan_char_cards: Dictionary:
	get: return _lan.lan_char_cards
	set(value): _lan.lan_char_cards = value
var lan_ip_label: Label:
	get: return _lan.lan_ip_label
	set(value): _lan.lan_ip_label = value
var lan_room_input: LineEdit:
	get: return _lan.lan_room_input
	set(value): _lan.lan_room_input = value
var lan_ip_input: LineEdit:
	get: return _lan.lan_ip_input
	set(value): _lan.lan_ip_input = value
var lan_rooms_box: VBoxContainer:
	get: return _lan.lan_rooms_box
	set(value): _lan.lan_rooms_box = value
var lan_empty_label: Label:
	get: return _lan.lan_empty_label
	set(value): _lan.lan_empty_label = value
var _lan_scan_step: int:
	get: return _lan._lan_scan_step
	set(value): _lan._lan_scan_step = value
var lan_matchup_label: Label:
	get: return _lan.lan_matchup_label
	set(value): _lan.lan_matchup_label = value
var lan_slots_grid: GridContainer:
	get: return _lan.lan_slots_grid
	set(value): _lan.lan_slots_grid = value
var lan_slot_cards: Array[PanelContainer]:
	get: return _lan.lan_slot_cards
	set(value): _lan.lan_slot_cards = value
var lan_slot_bars: Array[ColorRect]:
	get: return _lan.lan_slot_bars
	set(value): _lan.lan_slot_bars = value
var lan_slot_heads: Array[Label]:
	get: return _lan.lan_slot_heads
	set(value): _lan.lan_slot_heads = value
var lan_slot_owners: Array[Label]:
	get: return _lan.lan_slot_owners
	set(value): _lan.lan_slot_owners = value
var lan_slot_chars: Array[Label]:
	get: return _lan.lan_slot_chars
	set(value): _lan.lan_slot_chars = value
var lan_status_label: Label:
	get: return _lan.lan_status_label
	set(value): _lan.lan_status_label = value
var lan_start_btn: Button:
	get: return _lan.lan_start_btn
	set(value): _lan.lan_start_btn = value

# 3D 展示台与铭牌
var rim: DirectionalLight3D:
	get: return _showcase.rim
	set(value): _showcase.rim = value
var ring_mat: StandardMaterial3D:
	get: return _showcase.ring_mat
	set(value): _showcase.ring_mat = value
var _gold_ring_mesh: MeshInstance3D:
	get: return _showcase._gold_ring_mesh
	set(value): _showcase._gold_ring_mesh = value
var _rune_ring_mesh: MeshInstance3D:
	get: return _showcase._rune_ring_mesh
	set(value): _showcase._rune_ring_mesh = value
var accent_tween: Tween:
	get: return _showcase.accent_tween
	set(value): _showcase.accent_tween = value
var camera: Camera3D:
	get: return _showcase.camera
	set(value): _showcase.camera = value
var turntable: Node3D:
	get: return _showcase.turntable
	set(value): _showcase.turntable = value
var preview_node: Node3D:
	get: return _showcase.preview_node
	set(value): _showcase.preview_node = value
var preview_ap: AnimationPlayer:
	get: return _showcase.preview_ap
	set(value): _showcase.preview_ap = value
var _preview_char_id: String:
	get: return _showcase._preview_char_id
	set(value): _showcase._preview_char_id = value
var menu_sky_mat: ShaderMaterial:
	get: return _showcase.menu_sky_mat
	set(value): _showcase.menu_sky_mat = value
var ped_mat: StandardMaterial3D:
	get: return _showcase.ped_mat
	set(value): _showcase.ped_mat = value
var rune_mat: StandardMaterial3D:
	get: return _showcase.rune_mat
	set(value): _showcase.rune_mat = value
var dust_mat: StandardMaterial3D:
	get: return _showcase.dust_mat
	set(value): _showcase.dust_mat = value
var menu_time: float:
	get: return _showcase.menu_time
	set(value): _showcase.menu_time = value
var cam_target_pos: Vector3:
	get: return _showcase.cam_target_pos
	set(value): _showcase.cam_target_pos = value
var cam_target_look: Vector3:
	get: return _showcase.cam_target_look
	set(value): _showcase.cam_target_look = value
var cam_cur_pos: Vector3:
	get: return _showcase.cam_cur_pos
	set(value): _showcase.cam_cur_pos = value
var cam_cur_look: Vector3:
	get: return _showcase.cam_cur_look
	set(value): _showcase.cam_cur_look = value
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
var showcase_idx: int:
	get: return _showcase.showcase_idx
	set(value): _showcase.showcase_idx = value
var showcase_idle_left: float:
	get: return _showcase.showcase_idle_left
	set(value): _showcase.showcase_idle_left = value
var showcase_clip_left: float:
	get: return _showcase.showcase_clip_left
	set(value): _showcase.showcase_clip_left = value
var showcase_active_clip: String:
	get: return _showcase.showcase_active_clip
	set(value): _showcase.showcase_active_clip = value
var stage_plaque: PanelContainer:
	get: return _showcase.stage_plaque
	set(value): _showcase.stage_plaque = value
var stage_name_label: Label:
	get: return _showcase.stage_name_label
	set(value): _showcase.stage_name_label = value
var stage_tag_label: Label:
	get: return _showcase.stage_tag_label
	set(value): _showcase.stage_tag_label = value
var stage_anim_label: Label:
	get: return _showcase.stage_anim_label
	set(value): _showcase.stage_anim_label = value
var stage_pose_btn: Button:
	get: return _showcase.stage_pose_btn
	set(value): _showcase.stage_pose_btn = value
var stage_accent_bar: ColorRect:
	get: return _showcase.stage_accent_bar
	set(value): _showcase.stage_accent_bar = value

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
		_build_3d_stage()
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
	var vp := get_viewport()
	if is_instance_valid(vp):
		_set_subscription(vp.size_changed, _apply_safe_area, enabled)
	if is_instance_valid(KeybindManager):
		_set_subscription(KeybindManager.bindings_changed, _refresh_roster_skills, enabled)
	if is_instance_valid(GameState) and GameState.has_signal("touch_mode_changed"):
		_set_subscription(GameState.touch_mode_changed, _on_touch_mode_changed, enabled)
	if not is_instance_valid(NetworkManager):
		return
	_set_subscription(NetworkManager.rooms_updated, _on_rooms_updated, enabled)
	_set_subscription(NetworkManager.peer_connected_game, _on_peer_connected, enabled)
	_set_subscription(NetworkManager.peer_disconnected_game, _on_peer_disconnected, enabled)
	_set_subscription(NetworkManager.connection_failed_game, _on_conn_failed, enabled)
	_set_subscription(NetworkManager.start_match_signal, _on_start_match_rpc, enabled)
	_set_subscription(NetworkManager.remote_char_selected, _on_remote_char_selected, enabled)
	_set_subscription(NetworkManager.match_config_changed, _on_match_config_changed, enabled)
	_set_subscription(NetworkManager.lobby_updated, _on_lobby_updated, enabled)
	_set_subscription(NetworkManager.ping_updated, _on_ping_updated, enabled)
	if NetworkManager.has_signal("slot_configs_updated"):
		_set_subscription(NetworkManager.slot_configs_updated, _on_slot_configs_updated, enabled)

func _set_subscription(source: Signal, callback: Callable, enabled: bool) -> void:
	if not enabled:
		_disconnect_if_connected(source, callback)
	elif not source.is_connected(callback):
		source.connect(callback)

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

func _disconnect_if_connected(source: Signal, callback: Callable) -> void:
	if source.is_connected(callback):
		source.disconnect(callback)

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
	_start_roster_match()

func _open_keybinds() -> void:
	if keybind_panel:
		keybind_panel.open_panel()

# ====================== 页面切换与状态刷新 ======================
func _finish_panel_transition() -> void:
	if active_panel_tween != null and active_panel_tween.is_valid():
		active_panel_tween.kill()
	if is_instance_valid(_sliding_panel):
		_sliding_panel.modulate.a = 1.0
		_sliding_panel.position.x = _panel_rest_x
		# 滑动中若父控件已重算 offset_right，恢复 x 后按新的安全区重新定宽。
		if _sliding_panel == page_roster or _sliding_panel == page_lan:
			MenuRosterPage.fit_setup_page(_sliding_panel)
	_on_panel_transition_finished()

func _on_panel_transition_finished() -> void:
	active_panel_tween = null
	_sliding_panel = null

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
	var leaving_lan := current_page == Page.LAN and target != Page.LAN
	current_page = target
	_page_shown = true
	if leaving_lan:
		_lobby_refresh_pending = false
		if NetworkManager.has_method("set_lan_discovery_active"):
			NetworkManager.set_lan_discovery_active(false)
		if NetworkManager.peer != null or GameState.mode in [GameState.GameMode.LAN_CLIENT, GameState.GameMode.LAN_HOST]:
			NetworkManager.close_connection()
		_set_lan_status("准备就绪：建房或加入房间后即可开战。")
	var is_home := target == Page.HOME
	var is_roster := target == Page.ROSTER
	var is_lan := target == Page.LAN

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
		_refresh_lan_ip()
		if NetworkManager.has_method("set_lan_discovery_active"):
			NetworkManager.set_lan_discovery_active(true)
		else:
			NetworkManager.refresh_discovery()
	if animate:
		var active_ctrl: Control = page_home if is_home else (page_roster if is_roster else page_lan)
		_sliding_panel = active_ctrl
		_panel_rest_x = active_ctrl.position.x
		active_ctrl.modulate.a = 0.0
		active_ctrl.position.x = _panel_rest_x - 24.0
		active_panel_tween = create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		active_panel_tween.tween_property(active_ctrl, "modulate:a", 1.0, 0.22)
		active_panel_tween.tween_property(active_ctrl, "position:x", _panel_rest_x, 0.24)
		active_panel_tween.finished.connect(_on_panel_transition_finished, CONNECT_ONE_SHOT)

func _refresh_roster_mode_ui() -> void:
	_roster.refresh_roster_mode_ui()
	if current_page == Page.ROSTER and page_badge_label:
		page_badge_label.text = _roster.title_text()

func _refresh_stage_fmt_btns() -> void:
	var restyled := _sync_match_options()
	if current_page == Page.LAN:
		_refresh_lan_lobby()
	elif current_page == Page.ROSTER and not restyled:
		_options.refresh_domain_scale_btns()

func _sync_match_options() -> bool:
	var stage_changed := _styled_stage != GameState.selected_stage_id
	var format_key := Vector2i(int(GameState.match_format), GameState.match_rounds_to_win)
	if not stage_changed and format_key == _styled_format:
		return false
	if stage_changed:
		_styled_stage = GameState.selected_stage_id
		_options.refresh_stage_buttons()
	_styled_format = format_key
	_refresh_bo_visibility()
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
	_refresh_home_badge()
	_refresh_roster_cards()
	_refresh_roster_info()
	_refresh_roster_skills()
	_refresh_lan_cards()
	if current_page == Page.LAN:
		_refresh_lan_matchup()

func _process(delta: float) -> void:
	_showcase.advance_clock(delta)
	if current_page == Page.LAN:
		_update_lan_scan_dots()
	_showcase.update_camera(delta)
	_update_showcase(delta)
	_update_turntable(delta)

func _update_showcase(delta: float) -> void:
	var modal_open: bool = (is_instance_valid(history_overlay)
		or (is_instance_valid(guide_overlay) and guide_overlay.visible)
		or (is_instance_valid(keybind_panel) and keybind_panel.visible)
		or (is_instance_valid(settings_panel) and settings_panel.visible))
	_showcase.update_showcase(delta, modal_open)

# ---- 键盘、鼠标和触控 ----
func _input(event: InputEvent) -> void:
	if _scene_change_requested:
		return
	var escape: bool = event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE)
	if (is_instance_valid(keybind_panel) and keybind_panel.visible) or (is_instance_valid(settings_panel) and settings_panel.visible):
		_cancel_stage_drag()
		return
	if is_instance_valid(history_overlay):
		_cancel_stage_drag()
		if escape:
			_close_history()
			get_viewport().set_input_as_handled()
		return
	if guide_overlay != null and guide_overlay.visible:
		_cancel_stage_drag()
		if escape:
			_toggle_guide()
			get_viewport().set_input_as_handled()
		return
	if current_page == Page.ROSTER and event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_ENTER, KEY_KP_ENTER] and not roster_mode_cta.disabled:
			var focus := get_viewport().gui_get_focus_owner()
			if focus is LineEdit or focus is TextEdit or focus is Button:
				return
			get_viewport().set_input_as_handled()
			_start_roster_match()
			return
	if escape:
		if current_page != Page.HOME:
			AudioManager.play("ui_click", -2.0)
			_switch_page(Page.HOME)
			get_viewport().set_input_as_handled()
			return
	# 只处理真实指针，模拟鼠标事件仍交给 Control 处理按钮。
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventScreenTouch:
		_stage_pointer(event.position, event.index, event.pressed, event.canceled)
	elif event is InputEventScreenDrag:
		_update_stage_drag(event.position, event.index, event.velocity.x)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_stage_pointer(event.position, -1, event.pressed, event.canceled)
	elif event is InputEventMouseMotion:
		_update_stage_drag(event.position, -1, event.velocity.x)

func _can_start_stage_drag(pos: Vector2) -> bool:
	if not is_inside_tree() or not is_instance_valid(turntable) or not turntable.is_inside_tree():
		return false
	# 窄屏上展示区与滚动面板可能共用横坐标，优先让按钮和滚动区接收手势。
	for panel in [page_home, page_roster, page_lan, top_bar, stage_plaque]:
		if is_instance_valid(panel) and panel.visible and panel.get_global_rect().has_point(pos):
			return false
	var bounds := get_viewport().get_visible_rect()
	return bounds.has_point(pos) and pos.x >= maxf(540.0, bounds.size.x * 0.44) and pos.y >= 72.0

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED,
			NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_PAUSED]:
		_cancel_stage_drag()

func _cancel_stage_drag() -> void:
	is_dragging_stage = false
	_stage_touch_finger = -1
	_stage_tap_until = -1.0
	drag_vel = 0.0

func _stage_pointer(pos: Vector2, finger: int, pressed: bool, canceled: bool) -> void:
	if not pos.is_finite():
		if is_dragging_stage and finger == _stage_touch_finger:
			_cancel_stage_drag()
		return
	if pressed and not canceled:
		if is_dragging_stage or not _can_start_stage_drag(pos):
			return
		is_dragging_stage = true
		_stage_touch_finger = finger
		_stage_press_pos = pos
		_stage_tap_until = menu_time + 0.42
		drag_last_x = pos.x
		drag_vel = 0.0
	elif not is_dragging_stage or finger != _stage_touch_finger:
		return
	elif canceled:
		_cancel_stage_drag()
	else:
		var tap := (menu_time <= _stage_tap_until and pos.distance_to(_stage_press_pos) <= STAGE_TAP_SLOP
			and _can_start_stage_drag(pos))
		is_dragging_stage = false
		_stage_touch_finger = -1
		_stage_tap_until = -1.0
		if tap:
			_on_stage_action_pressed()
		else:
			drag_idle_cooldown = 2.4
	get_viewport().set_input_as_handled()

func _update_stage_drag(pos: Vector2, finger: int, velocity_x: float) -> void:
	if not is_dragging_stage or finger != _stage_touch_finger or not is_instance_valid(turntable):
		return
	get_viewport().set_input_as_handled()
	if not pos.is_finite() or not is_finite(velocity_x):
		_cancel_stage_drag()
		return
	if _stage_tap_until >= 0.0 and pos.distance_to(_stage_press_pos) <= STAGE_TAP_SLOP:
		return
	_stage_tap_until = -1.0 # 拖回起点也不触发轻点
	turntable.rotation.y += (pos.x - drag_last_x) * STAGE_DRAG_YAW
	drag_last_x = pos.x
	drag_vel = clampf(velocity_x * STAGE_DRAG_YAW, -4.5, 4.5)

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
	_build_stage_plaque(root)
	_build_page_home(root)
	_build_page_roster(root)
	_build_page_lan(root)
	_build_guide(root)

func _build_page_home(root: Control) -> void:
	_home.build(root, _make_input_mode_capsule("HomeInputModeCapsule"))

func _build_page_roster(root: Control) -> void:
	_roster.build(root, _make_input_mode_capsule("RosterInputModeCapsule"))
	_refresh_roster_mode_ui()

func _build_page_lan(root: Control) -> void:
	_lan.build(root)

func _build_guide(root: Control) -> void:
	_guide.build(root, _fit_modal, _toggle_guide)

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

# PC 窗口安全区内缩恒为 0；移动端按屏幕安全区与窗口交集换算到画布逻辑坐标。
func _apply_safe_area() -> void:
	if ui_root == null:
		return
	_finish_panel_transition()
	_cancel_stage_drag()
	var window_size := DisplayServer.window_get_size()
	var safe_area := DisplayServer.get_display_safe_area()
	var inset_left := 0.0
	var inset_top := 0.0
	var inset_right := 0.0
	var inset_bottom := 0.0
	var is_mobile_platform := OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios")
	if is_mobile_platform and get_viewport() == get_tree().root and window_size.x > 0 and window_size.y > 0 and safe_area.size.x > 0 and safe_area.size.y > 0:
		var win_rect := Rect2i(DisplayServer.window_get_position(), window_size)
		var visible_safe := safe_area.intersection(win_rect)
		if visible_safe.size.x > 0 and visible_safe.size.y > 0:
			var view_size := get_viewport().get_visible_rect().size
			if view_size.x > 0.0 and view_size.y > 0.0:
				var sx := view_size.x / float(window_size.x)
				var sy := view_size.y / float(window_size.y)
				inset_left = maxf(0.0, float(visible_safe.position.x - win_rect.position.x)) * sx
				inset_top = maxf(0.0, float(visible_safe.position.y - win_rect.position.y)) * sy
				inset_right = maxf(0.0, float(win_rect.end.x - visible_safe.end.x)) * sx
				inset_bottom = maxf(0.0, float(win_rect.end.y - visible_safe.end.y)) * sy
	if not is_equal_approx(ui_root.offset_left, inset_left):
		ui_root.offset_left = inset_left
	if not is_equal_approx(ui_root.offset_top, inset_top):
		ui_root.offset_top = inset_top
	if not is_equal_approx(ui_root.offset_right, -inset_right):
		ui_root.offset_right = -inset_right
	if not is_equal_approx(ui_root.offset_bottom, -inset_bottom):
		ui_root.offset_bottom = -inset_bottom
	if is_instance_valid(top_bar):
		var safe_w := ui_root.size.x
		var narrow := safe_w > 1.0 and safe_w < 960.0
		var left_x := 20.0 if narrow else 44.0
		var right_x := minf(640.0, safe_w - 16.0) if safe_w > 1.0 else 640.0
		if not is_equal_approx(top_bar.offset_left, left_x):
			top_bar.offset_left = left_x
		if not is_equal_approx(top_bar.offset_right, right_x):
			top_bar.offset_right = right_x
		var sep := 8 if narrow else 12
		if top_bar.get_theme_constant("separation") != sep:
			top_bar.add_theme_constant_override("separation", sep)
	for overlay: ColorRect in [guide_overlay, history_overlay]:
		if is_instance_valid(overlay) and overlay.get_child_count() > 0:
			_fit_modal(overlay.get_child(0) as Control)

func _fit_modal(card: Control) -> void:
	if not is_instance_valid(card) or not is_instance_valid(ui_root) or card.size.x <= 0.0 or card.size.y <= 0.0:
		return
	var available := (ui_root.size - Vector2(16, 16)).max(Vector2.ONE)
	var ratio := minf(1.0, minf(available.x / card.size.x, available.y / card.size.y))
	card.pivot_offset = card.size * 0.5
	card.scale = Vector2.ONE * ratio

func _make_input_mode_capsule(node_name: String) -> Button:
	var btn := Button.new()
	btn.name = node_name
	btn.custom_minimum_size = Vector2(0, 40)
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.add_theme_font_size_override("font_size", 11)
	btn.add_theme_color_override("font_hover_color", Color(1.0, 0.90, 0.56))
	btn.add_theme_color_override("font_pressed_color", Color(1.0, 0.90, 0.56))
	btn.tooltip_text = "点击打开设置，切换「手机触控按键」"
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_style_button(btn, Color(0.05, 0.10, 0.18, 0.90), Color(0.10, 0.20, 0.30, 0.96), Color(0.45, 0.80, 0.95, 0.50), Color(0.65, 0.90, 1.0, 0.95), 20)
	for st_name in ["normal", "hover", "pressed", "focus"]:
		var sb := btn.get_theme_stylebox(st_name) as StyleBoxFlat
		if sb != null:
			sb.content_margin_left = 14
			sb.content_margin_right = 14
	btn.pressed.connect(_open_input_mode_settings)
	input_mode_buttons.append(btn)
	return btn

func _open_input_mode_settings() -> void:
	AudioManager.play("ui_click", -1.5)
	_cancel_stage_drag()
	if settings_panel != null and settings_panel.has_method("open_panel"):
		settings_panel.open_panel()

func _on_touch_mode_changed(_active: bool = false) -> void:
	var touch := _is_touch_input_active()
	if _touch_layout == int(touch):
		return
	_touch_layout = int(touch)
	_refresh_input_mode_capsules()
	# 两页已有纵向滚动区，触控时扩展热区，切回键鼠时恢复原高度。
	for page in [page_roster, page_lan]:
		if not is_instance_valid(page):
			continue
		for node in page.find_children("*", "Button", true, false):
			var btn := node as Button
			if not btn.has_meta("desktop_height"):
				btn.set_meta("desktop_height", btn.custom_minimum_size.y)
			var height := float(btn.get_meta("desktop_height"))
			var desired := maxf(40.0, height) if touch else height
			if btn.custom_minimum_size.y != desired:
				btn.custom_minimum_size.y = desired
	if is_instance_valid(guide_close):
		guide_close.custom_minimum_size.y = 44 if touch else 0
		guide_close.text = _modal_close_text()
	if is_instance_valid(history_close):
		history_close.custom_minimum_size.y = 44 if touch else 34
		history_close.text = _modal_close_text()

func _refresh_input_mode_capsules() -> void:
	var touch_active := _is_touch_input_active()
	var caption := "输入：手机触控模式" if touch_active else "输入：键鼠模式（设置可开触控）"
	var ink := Color("#93f0c2") if touch_active else Color("#a9e4ff")
	for btn in input_mode_buttons:
		if not is_instance_valid(btn):
			continue
		if btn.text != caption:
			btn.text = caption
		if btn.get_theme_color("font_color") != ink:
			btn.add_theme_color_override("font_color", ink)

func _build_top_bar(root: Control) -> void:
	top_bar = HBoxContainer.new()
	top_bar.set_anchors_preset(Control.PRESET_TOP_LEFT)
	top_bar.offset_left = 44; top_bar.offset_top = 24; top_bar.offset_right = 640; top_bar.offset_bottom = 66
	top_bar.add_theme_constant_override("separation", 12)
	root.add_child(top_bar)

	back_btn = Button.new()
	back_btn.text = "← 返回主页"
	back_btn.custom_minimum_size = Vector2(118, 40)
	back_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	back_btn.add_theme_font_size_override("font_size", 14)
	back_btn.add_theme_color_override("font_color", Color(0.96, 0.92, 0.82))
	back_btn.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.82))
	back_btn.add_theme_constant_override("outline_size", 2)
	_style_button(back_btn, Color(0.04, 0.06, 0.13, 0.88), Color(0.16, 0.13, 0.08, 0.94), Color(0.90, 0.74, 0.36, 0.62), Color(1.0, 0.86, 0.42, 0.98), 6)
	back_btn.pressed.connect(func():
		AudioManager.play("ui_click", -1.5)
		_switch_page(Page.HOME)
	)
	top_bar.add_child(back_btn)

	page_badge_panel = PanelContainer.new()
	page_badge_panel.add_theme_stylebox_override("panel", _style_box(Color(0.04, 0.06, 0.13, 0.84), Color(0.94, 0.78, 0.36, 0.74), 1, 6, 3))
	var mg := MarginContainer.new()
	mg.add_theme_constant_override("margin_left", 14); mg.add_theme_constant_override("margin_right", 14)
	mg.add_theme_constant_override("margin_top", 6); mg.add_theme_constant_override("margin_bottom", 6)
	page_badge_panel.add_child(mg)
	page_badge_label = Label.new()
	page_badge_label.add_theme_font_size_override("font_size", 14)
	page_badge_label.add_theme_color_override("font_color", Color(1.0, 0.90, 0.54))
	page_badge_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.85))
	page_badge_label.add_theme_constant_override("outline_size", 2)
	mg.add_child(page_badge_label)
	top_bar.add_child(page_badge_panel)

	bgm_btn = Button.new()
	bgm_btn.name = "BgmToggleButton"
	bgm_btn.text = "♪ BGM 开"
	bgm_btn.custom_minimum_size = Vector2(108, 40)
	bgm_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	bgm_btn.add_theme_font_size_override("font_size", 13)
	bgm_btn.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.82))
	bgm_btn.add_theme_constant_override("outline_size", 2)
	_style_button(bgm_btn, Color(0.04, 0.06, 0.13, 0.88), Color(0.16, 0.13, 0.08, 0.94), Color(0.90, 0.74, 0.36, 0.62), Color(1.0, 0.86, 0.42, 0.98), 6)
	bgm_btn.pressed.connect(func():
		AudioManager.play("ui_click", -1.5)
		AudioManager.toggle_bgm_mute()
		_refresh_bgm_button()
		if settings_panel != null:
			settings_panel.sync_bgm_from_audio(true)
	)
	top_bar.add_child(bgm_btn)

	settings_btn = Button.new()
	settings_btn.name = "SettingsButton"
	settings_btn.text = "设置"
	settings_btn.custom_minimum_size = Vector2(66, 40)
	settings_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	settings_btn.add_theme_font_size_override("font_size", 13)
	settings_btn.add_theme_color_override("font_color", Color(1.0, 0.91, 0.58))
	settings_btn.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.82))
	settings_btn.add_theme_constant_override("outline_size", 2)
	_style_button(settings_btn, Color(0.04, 0.06, 0.13, 0.88), Color(0.16, 0.13, 0.08, 0.94), Color(0.90, 0.74, 0.36, 0.62), Color(1.0, 0.86, 0.42, 0.98), 6)
	settings_btn.pressed.connect(func():
		AudioManager.play("ui_click", -1.5)
		if settings_panel != null:
			settings_panel.open_panel()
	)
	top_bar.add_child(settings_btn)
	guide_btn = Button.new()
	guide_btn.name = "GuideButton"
	guide_btn.text = "操作说明"
	guide_btn.custom_minimum_size = Vector2(88, 40)
	guide_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	guide_btn.add_theme_font_size_override("font_size", 14)
	guide_btn.add_theme_color_override("font_color", Color("#b8eeff"))
	guide_btn.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.82))
	guide_btn.add_theme_constant_override("outline_size", 2)
	_style_button(guide_btn, Color("#0d1d34ee"), Color("#163956f5"), Color("#4882a6"), Color("#8ae0ff"), 6)
	guide_btn.pressed.connect(_toggle_guide)
	top_bar.add_child(guide_btn)
	history_btn = _history_button(top_bar, "战绩", 66, _open_history)
	history_btn.name = "HistoryButton"
	history_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	history_btn.custom_minimum_size.y = 40

func _refresh_bgm_button() -> void:
	if bgm_btn == null:
		return
	var muted := AudioManager.bgm_muted
	var caption := "♪ 静音" if muted else "♪ BGM 开"
	var ink := Color(0.72, 0.78, 0.88) if muted else Color(1.0, 0.90, 0.56)
	if bgm_btn.text != caption:
		bgm_btn.text = caption
	if bgm_btn.get_theme_color("font_color") != ink:
		bgm_btn.add_theme_color_override("font_color", ink)

#region 兼容方法
# 3D 展示与动作预览
func _build_3d_stage() -> void:
	_showcase.build_stage()

func _build_stage_plaque(root: Control) -> void:
	_showcase.build_plaque(root)

func trigger_showcase_clip(clip_name: String = "") -> void:
	_showcase.trigger_showcase_clip(clip_name)

func _showcase_ready() -> bool:
	return _showcase.showcase_ready()

func _play_showcase(clip_name: String) -> void:
	_showcase.play_showcase(clip_name)

func _tint_showcase(tint: Color) -> void:
	_showcase.tint_showcase(tint)

func _clear_preview() -> void:
	_showcase.clear_preview()

func _load_preview_model(char_id: String, path: String) -> void:
	_showcase.load_preview_model(char_id, path)

func _find_ap(n: Node) -> AnimationPlayer:
	return _showcase.find_ap(n)

func _stage_front_yaw() -> float:
	return _showcase.stage_front_yaw()

func _update_turntable(delta: float) -> void:
	_showcase.update_turntable(delta)

func _on_glow_changed(enabled: bool) -> void:
	_showcase.set_glow_enabled(enabled)

func _showcase_color(char_id: String, fallback: Color) -> Color:
	return _showcase.showcase_color(char_id, fallback)

func _on_stage_action_pressed() -> void:
	_showcase.on_stage_action_pressed()

# 首页与弹窗
func _refresh_home_badge() -> void:
	_home.refresh_badge()

func _request_clear_history(notice: Label) -> void:
	_history.request_clear_history(notice)

func _history_row(rows: Control, entry: Dictionary) -> void:
	_history.history_row(rows, entry)

func _history_char_id(names: String, fallback: String) -> String:
	return MenuHistoryModal.history_char_id(names, fallback)

func _train_from_history(entry: Dictionary) -> void:
	_history.train_from_history(entry)

func _close_history() -> void:
	_history.close_history()

# 选人与赛制
func _refresh_bo_visibility() -> void:
	_roster.refresh_bo_visibility()

func _refresh_roster_cards() -> void:
	_roster.refresh_roster_cards()

func _refresh_enemy_cards() -> void:
	_roster.refresh_enemy_cards()

func _refresh_diff_btns() -> void:
	_roster.refresh_diff_btns()

func _refresh_roster_info() -> void:
	_roster.refresh_roster_info()

func _refresh_roster_skills() -> void:
	_roster.refresh_roster_skills()

func _pick_other(ids: Array, current: String) -> String:
	return _roster.pick_other(ids, current)

func _randomize_roster(pair: bool) -> void:
	_roster.randomize_roster(pair)

func _start_roster_match() -> void:
	_roster.start_roster_match()

func _get_domain_barrier_mode() -> int:
	return _options.get_domain_barrier_mode()

func _get_arena_scale_mode() -> int:
	return _options.get_arena_scale_mode()

func _set_domain_barrier_mode(value: int) -> void:
	_options.set_domain_barrier_mode(value)

func _set_arena_scale_mode(value: int) -> void:
	_options.set_arena_scale_mode(value)

func _build_domain_scale_switches(row_height: int = 28) -> HBoxContainer:
	return _options.build_domain_scale_switches(row_height)

func _refresh_domain_scale_btns() -> void:
	_options.refresh_domain_scale_btns()

func _domain_scale_combo_info() -> Dictionary:
	return _options.domain_scale_combo_info()

func _update_domain_scale_hint() -> void:
	_options.update_domain_scale_hint()

# 局域网。NetworkManager 始终连接到主菜单上的同一组 Callable。
func _on_rooms_updated(rooms: Array) -> void:
	if current_page != Page.LAN or not is_instance_valid(lan_rooms_box):
		return
	if rooms.is_empty() and _room_snapshot.is_empty() and lan_rooms_box.get_child_count() > 0:
		_update_lan_scan_dots()
		return
	# 探活时间不影响房间按钮。保留顺序与端口等信息，刷新同一列表不打断按压和焦点。
	var snapshot: Array = []
	for room in rooms:
		if room is Dictionary:
			var entry: Dictionary = room.duplicate()
			entry.erase("time")
			snapshot.append(entry)
	if snapshot == _room_snapshot and lan_rooms_box.get_child_count() > 0:
		_update_lan_scan_dots()
		return
	_room_snapshot = snapshot
	_lan.on_rooms_updated(rooms, menu_time)

func _update_lan_scan_dots() -> void:
	_lan.update_lan_scan_dots(menu_time)

func _refresh_lan_ip() -> String:
	return _lan.refresh_lan_ip()

func _make_lan_slot_card(slot_idx: int, compact: bool = false) -> PanelContainer:
	return _lan.make_lan_slot_card(slot_idx, compact)

func _refresh_lan_cards() -> void:
	_lan.refresh_lan_cards()

func _refresh_lan_matchup() -> void:
	_lan.refresh_lan_matchup()

func _compute_lan_slot_states(fmt: int, peers: Dictionary) -> Array[Dictionary]:
	return _lan.compute_lan_slot_states(fmt, peers)

func _set_lan_config(stage_id: String, fmt: int) -> void:
	_lan.set_lan_config(stage_id, fmt)

func _refresh_lan_lobby() -> void:
	_lobby_refresh_pending = false
	_lan.refresh_lan_lobby()

func _set_lan_status(text: String, is_error: bool = false) -> void:
	_lan.set_lan_status(text, is_error)

func _apply_invite_candidate(raw_text: String, source_tip: String) -> bool:
	return _lan.apply_invite_candidate(raw_text, source_tip)

func _paste_invite_endpoint() -> void:
	_lan.paste_invite_endpoint()

func _submit_manual_join() -> void:
	_lan.submit_manual_join()

func _join_room(ip: String, port: int = GameState.DEFAULT_PORT) -> void:
	_lan.join_room(ip, port)

func _int_or(raw: Variant, fallback: int) -> int:
	return _lan.int_or(raw, fallback)

func _make_lan_empty_label() -> Label:
	return _lan.make_lan_empty_label()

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
func _fighter_portrait_texture(cid: String) -> Texture2D:
	return _load_portrait(cid)

func _style_box(bg: Color, border: Color, bw: int = 1, radius: int = 10, left_accent: int = 0) -> StyleBoxFlat:
	return MenuStyle.style_box(bg, border, bw, radius, left_accent)

func _style_button(btn: Button, bg: Color, hover_bg: Color, border: Color, hover_border: Color, radius: int = 8, left_bar: int = 0) -> void:
	MenuStyle.style_button(btn, bg, hover_bg, border, hover_border, radius, left_bar)

func _load_portrait(cid: String) -> Texture2D:
	return MenuStyle.load_portrait(cid)

func _fighter_playstyle(info: Dictionary) -> String:
	return MenuStyle.fighter_playstyle(info)

func _stage_bgm_mood(sid: String) -> String:
	return MenuStyle.stage_bgm_mood(sid)

func _stage_short_tag(sid: String, fallback: String = "") -> String:
	return MenuStyle.stage_short_tag(sid, fallback)

func _guide_label(parent: Control, caption: String, font_size: int, tint: Color) -> Label:
	return MenuStyle.make_label(parent, caption, font_size, tint)

func _history_button(parent: Control, caption: String, width: int, callback: Callable = Callable(), radius: int = 6) -> Button:
	return MenuStyle.history_button(parent, caption, width, callback, radius)

func _modal_close_text() -> String:
	return MenuStyle.modal_close_text()

func _is_touch_input_active() -> bool:
	return MenuStyle.is_touch_input_active()

func _make_stage_button(sid: String, height: int) -> Button:
	return MenuStyle.stage_button(sid, height)

func _make_nav_card(title_txt: String, desc_txt: String, accent: Color, primary: bool, on_click: Callable) -> Button:
	return MenuStyle.nav_card(title_txt, desc_txt, accent, primary, on_click)

func _style_domain_capsule(btn: Button, selected: bool) -> void:
	MenuStyle.style_domain_capsule(btn, selected)

func _make_portrait_card(cid: String, w: int, h: int, show_tag: bool, on_click: Callable) -> Button:
	return MenuStyle.portrait_card(cid, w, h, show_tag, on_click)

func _card_rest_border_color(cid: String) -> Color:
	return MenuStyle.card_rest_border_color(cid)

func _animate_card_hover(btn: Button, cid: String, hovered: bool) -> void:
	MenuStyle.animate_card_hover(btn, cid, hovered)

func _make_mini_avatar_btn(cid: String, on_click: Callable) -> Button:
	return MenuStyle.mini_avatar(cid, on_click)

func _make_stat_bar(title_txt: String, fill_col: Color) -> Dictionary:
	return MenuStyle.stat_bar(title_txt, fill_col)

#endregion
