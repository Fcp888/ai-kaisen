extends RefCounted
## 主菜单页面路由、Arena 场景切换、赛制同步、LAN 刷新节流与退树清理编排。

const MenuShowcase3D = preload("res://scripts/ui/menu/MenuShowcase3D.gd")

const PAGE_HOME: int = 0
const PAGE_ROSTER: int = 1
const PAGE_LAN: int = 2

# 房主改赛制通常连续发 config、lobby 和 slot 通知。帧末只读取一次最新名单。
static func queue_lobby_refresh(menu: Node3D) -> void:
	if int(menu.current_page) == PAGE_LAN and not menu._lobby_refresh_pending and not menu._scene_change_requested:
		menu._lobby_refresh_pending = true
		menu.call_deferred("_flush_lobby_refresh")

static func flush_lobby_refresh(menu: Node3D) -> void:
	if not menu._lobby_refresh_pending:
		return
	menu._lobby_refresh_pending = false
	if menu.is_inside_tree() and int(menu.current_page) == PAGE_LAN and not menu._scene_change_requested:
		menu._refresh_lan_lobby()

## 统一进入 Arena：同一帧内连点 / 按钮与 RPC 同时触发时只执行一次 change_scene_to_file。
static func launch_arena(menu: Node3D) -> void:
	if menu._scene_change_requested:
		return
	menu._scene_change_requested = true
	if NetworkManager.has_method("set_lan_discovery_active"):
		NetworkManager.set_lan_discovery_active(false)
	# 触控拖拽与预览动画不再需要；场景切换前先停手，避免帧末前继续响应输入。
	menu._cancel_stage_drag()
	var err: Error = menu.get_tree().change_scene_to_file("res://scenes/Arena.tscn")
	if err != OK:
		menu._scene_change_requested = false
		resume_lan_discovery_if_idle(menu)

static func cleanup_on_exit(menu: Node3D) -> void:
	menu._set_external_signals(false)
	menu._lobby_refresh_pending = false
	menu._page_shown = false
	menu._displayed_character = ""
	menu._styled_stage = ""
	menu._styled_format = Vector2i(-1, -1)
	menu._touch_layout = -1
	menu._room_snapshot.clear()
	menu._finish_panel_transition()
	menu._cancel_stage_drag()
	menu._clear_preview()
	# 已装到角色上的动画是独立副本，清理源片段不会中断战斗播放器。
	MenuShowcase3D.Cc0Anims.clear_cache()
	if menu.accent_tween != null and menu.accent_tween.is_valid():
		menu.accent_tween.kill()
	menu.accent_tween = null
	if is_instance_valid(NetworkManager) and NetworkManager.has_method("set_lan_discovery_active"):
		NetworkManager.set_lan_discovery_active(false)
	# 同一实例重新挂树时复用页面，等子节点入树后再恢复预览和外部订阅。
	menu.request_ready()

static func switch_page(menu: Node3D, target: int, animate: bool) -> void:
	if not menu.is_inside_tree() or menu._scene_change_requested:
		return
	if menu._page_shown and int(menu.current_page) == target:
		if not animate:
			menu._finish_panel_transition()
		sync_match_options(menu)
		return
	menu._cancel_stage_drag()
	menu._finish_panel_transition()
	var leaving_lan: bool = int(menu.current_page) == PAGE_LAN and target != PAGE_LAN
	menu.current_page = target
	menu._page_shown = true
	if leaving_lan:
		menu._lobby_refresh_pending = false
		if NetworkManager.has_method("set_lan_discovery_active"):
			NetworkManager.set_lan_discovery_active(false)
		if NetworkManager.peer != null or GameState.mode in [GameState.GameMode.LAN_CLIENT, GameState.GameMode.LAN_HOST]:
			NetworkManager.close_connection()
		menu._lan.set_lan_status("准备就绪：建房或加入房间后即可开战。")
	var is_home: bool = target == PAGE_HOME
	var is_roster: bool = target == PAGE_ROSTER
	var is_lan: bool = target == PAGE_LAN

	menu.back_btn.visible = not is_home
	menu.page_badge_panel.visible = not is_home
	if not is_home:
		menu.page_badge_label.text = menu._roster.title_text() if is_roster else "局域网联机 · ENet"
		menu.cam_target_pos = Vector3(-0.42, 1.38, 3.60)
		menu.cam_target_look = Vector3(0.32, 0.94, 0.0)
	else:
		menu.cam_target_pos = Vector3(-0.22, 1.30, 3.16)
		menu.cam_target_look = Vector3(0.45, 0.96, 0.0)

	menu.page_home.visible = is_home
	menu.page_roster.visible = is_roster
	menu.page_lan.visible = is_lan
	refresh_stage_fmt_btns(menu)
	if is_lan:
		menu._lan.refresh_lan_ip()
		if NetworkManager.has_method("set_lan_discovery_active"):
			NetworkManager.set_lan_discovery_active(true)
		else:
			NetworkManager.refresh_discovery()
	if animate:
		var active_ctrl: Control = menu.page_home if is_home else (menu.page_roster if is_roster else menu.page_lan)
		menu._transition.animate_panel_in(menu, active_ctrl)

static func refresh_stage_fmt_btns(menu: Node3D) -> void:
	var restyled: bool = sync_match_options(menu)
	if int(menu.current_page) == PAGE_LAN:
		menu._refresh_lan_lobby()
	elif int(menu.current_page) == PAGE_ROSTER and not restyled:
		menu._options.refresh_domain_scale_btns()

static func sync_match_options(menu: Node3D) -> bool:
	var stage_changed: bool = menu._styled_stage != GameState.selected_stage_id
	var format_key: Vector2i = Vector2i(int(GameState.match_format), GameState.match_rounds_to_win)
	if not stage_changed and format_key == menu._styled_format:
		return false
	if stage_changed:
		menu._styled_stage = GameState.selected_stage_id
		menu._options.refresh_stage_buttons()
	menu._styled_format = format_key
	menu._roster.refresh_bo_visibility()
	# 此方法也写场地说明和领域提示，单独切换场地时仍需刷新。
	menu._options.refresh_format_buttons()
	return true

static func refresh_character_ui(menu: Node3D) -> void:
	# 重复选中当前角色仍播放致意动作，跳过战绩读盘和全部卡片的重复着色。
	if menu._displayed_character == GameState.local_char_id:
		return
	menu._displayed_character = GameState.local_char_id
	menu._home.refresh_badge()
	menu._roster.refresh_roster_cards()
	menu._roster.refresh_roster_info()
	menu._roster.refresh_roster_skills()
	menu._lan.refresh_lan_cards()
	if int(menu.current_page) == PAGE_LAN:
		menu._lan.refresh_lan_matchup()

static func on_rooms_updated(menu: Node3D, rooms: Array) -> void:
	if int(menu.current_page) != PAGE_LAN or not is_instance_valid(menu.lan_rooms_box):
		return
	if rooms.is_empty() and menu._room_snapshot.is_empty() and menu.lan_rooms_box.get_child_count() > 0:
		menu._lan.update_lan_scan_dots(menu.menu_time)
		return
	var snapshot: Array = menu._transition.build_rooms_snapshot(rooms)
	if snapshot == menu._room_snapshot and menu.lan_rooms_box.get_child_count() > 0:
		menu._lan.update_lan_scan_dots(menu.menu_time)
		return
	menu._room_snapshot = snapshot
	menu._lan.on_rooms_updated(rooms, menu.menu_time)

# join_host/close_connection 会关闭探活；连接失败或掉线后仍停留在联机页时恢复自动搜房。
static func resume_lan_discovery_if_idle(menu: Node3D) -> void:
	if int(menu.current_page) == PAGE_LAN and not NetworkManager.is_hosting and not NetworkManager.is_client_connected \
			and NetworkManager.has_method("set_lan_discovery_active"):
		NetworkManager.set_lan_discovery_active(true)
