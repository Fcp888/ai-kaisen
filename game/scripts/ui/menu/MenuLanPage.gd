extends RefCounted
## 联机页管理房间发现、直连、加入和四槽位大厅。网络信号的连接和断开统一由 MainMenu 负责。

signal preview_requested(char_id: String)
signal config_changed

const MenuStyle = preload("res://scripts/ui/menu/MenuStyle.gd")
const MenuMatchOptions = preload("res://scripts/ui/menu/MenuMatchOptions.gd")
const MenuRosterPage = preload("res://scripts/ui/menu/MenuRosterPage.gd")
const LanSlotRow = preload("res://scripts/ui/menu/LanSlotRow.gd")
const LanBeaconList = preload("res://scripts/ui/menu/LanBeaconList.gd")
const LanIpHelper = preload("res://scripts/ui/menu/LanIpHelper.gd")

const LAN_SCAN_DOTS: Array[String] = LanBeaconList.LAN_SCAN_DOTS
const CLOSED_INK := LanSlotRow.CLOSED_INK
const OPEN_INK := LanSlotRow.OPEN_INK
const ScanBeacon = LanBeaconList.ScanBeacon
enum Discovery { IDLE, SCANNING, JOINING, CONNECTED, HOSTING, FULL }

var _menu_root: Node
var _options: MenuMatchOptions
var _discovery: LanBeaconList = LanBeaconList.new()
var page_lan: Control = null
var lan_char_cards: Dictionary = {}
var lan_ip_label: Label = null
var lan_room_input: LineEdit = null
var lan_ip_input: LineEdit = null
var lan_rooms_box: VBoxContainer:
	get: return _discovery.rooms_box
	set(value): _discovery.rooms_box = value
var lan_empty_label: Label:
	get: return _discovery.empty_label
	set(value): _discovery.empty_label = value
var _lan_scan_step: int:
	get: return _discovery.scan_step
	set(value): _discovery.scan_step = value
var _scan_beacon: LanBeaconList.ScanBeacon:
	get: return _discovery.scan_beacon
var _scan_caption: Label:
	get: return _discovery.scan_caption
var _room_count_label: Label:
	get: return _discovery.room_count_label
var _refresh_button: Button:
	get: return _discovery.refresh_button
var _room_list: PanelContainer:
	get: return _discovery.room_list
var _last_ips: Array[String] = []
var _last_character: String = ""
var _last_permissions: Vector2i = Vector2i(-1, -1)
var _last_modes: Vector2i = Vector2i(-1, -1)
var _slot_snapshot: Array = []
var _slot_states: Array[Dictionary] = []
var _slot_pings: Array[int] = [-1, -1, -1, -1]
var _lan_scale_buttons: Array[Button] = []
var _host_controls: VBoxContainer = null
var _manual_controls: VBoxContainer = null
var lan_matchup_label: Label = null
var lan_slots_grid: GridContainer = null
var lan_slot_cards: Array[PanelContainer] = []
var lan_slot_bars: Array[ColorRect] = []
var lan_slot_heads: Array[Label] = []
var lan_slot_owners: Array[Label] = []
var lan_slot_chars: Array[Label] = []
var lan_slot_meta: Array[Label] = []
var lan_slot_tiers: Array[Label] = []
var lan_slot_ai_bars: Array[HBoxContainer] = []
var lan_slot_ai_char_btns: Array[Button] = []
var lan_slot_ai_diff_btns: Array[Button] = []
var lan_slot_ai_barrier_btns: Array[Button] = []
var lan_status_label: Label = null
var lan_start_btn: Button = null

func _init(menu_root: Node, options: MenuMatchOptions) -> void:
	_menu_root = menu_root
	_options = options
	_discovery.configure(_refresh_discovery, join_room, set_lan_status)

func build(root: Control) -> void:
	if is_instance_valid(page_lan):
		return
	var compact: bool = root.get_viewport().get_visible_rect().size.y < 777
	page_lan = PanelContainer.new()
	page_lan.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	page_lan.offset_left = 44
	page_lan.offset_top = 74 if compact else 80
	page_lan.offset_bottom = -20 if compact else -28
	page_lan.add_theme_stylebox_override("panel", MenuStyle.style_box(Color(0.04, 0.06, 0.13, 0.84), Color(0.38, 0.92, 0.66, 0.48), 1, 12, 4))
	root.add_child(page_lan)
	# 两页各用自己的实例方法，避免同一根节点上的静态 Callable 判重。
	if not root.resized.is_connected(_fit_page):
		root.resized.connect(_fit_page)
	_fit_page()

	var mg := MarginContainer.new()
	mg.add_theme_constant_override("margin_left", 16)
	mg.add_theme_constant_override("margin_right", 16)
	mg.add_theme_constant_override("margin_top", 6 if compact else 12)
	mg.add_theme_constant_override("margin_bottom", 6 if compact else 12)
	page_lan.add_child(mg)

	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 4)
	mg.add_child(stack)
	var lan_scroll := ScrollContainer.new()
	lan_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lan_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	lan_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lan_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lan_scroll.follow_focus = true
	stack.add_child(lan_scroll)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 2 if compact else 5)
	lan_scroll.add_child(vb)

	_build_fighters(vb)
	lan_ip_label = LanIpHelper.build_invite_card(vb, compact, _options, refresh_lan_ip, set_lan_status)
	_host_controls = VBoxContainer.new()
	_host_controls.add_theme_constant_override("separation", 2)
	vb.add_child(_host_controls)
	_build_host_controls(_host_controls, compact)
	_discovery.build_discovery(vb, compact)
	_manual_controls = VBoxContainer.new()
	vb.add_child(_manual_controls)
	lan_ip_input = LanIpHelper.build_manual_join(_manual_controls, compact, submit_manual_join, paste_invite_endpoint)
	_discovery.bind_controls(_host_controls, _manual_controls)
	_build_match_rules(vb, compact)
	_build_lobby(vb, compact)
	# 连接失败、等待原因和开战按钮不随房间列表滚走。
	stack.add_child(lan_status_label)
	_build_start_button(stack, compact)
	refresh_lan_lobby()

func _fit_page() -> void:
	if is_instance_valid(page_lan):
		MenuRosterPage.fit_setup_page(page_lan)

func _build_fighters(vb: VBoxContainer) -> void:
	# 顶部角色快切
	var my_hdr := Label.new()
	my_hdr.text = "我方出战角色"
	my_hdr.add_theme_font_size_override("font_size", 13)
	my_hdr.add_theme_color_override("font_color", Color(0.55, 0.96, 0.74))
	vb.add_child(my_hdr)
	var crow := HBoxContainer.new()
	crow.add_theme_constant_override("separation", 8)
	for cid in GameState.CHAR_ORDER:
		var mc := MenuStyle.mini_avatar(cid, func():
			AudioManager.play("ui_click", -2.0)
			GameState.local_char_id = cid
			NetworkManager.send_char_choice(cid)
			preview_requested.emit(cid)
		)
		crow.add_child(mc)
		lan_char_cards[cid] = mc
	vb.add_child(crow)

func _build_host_controls(vb: VBoxContainer, compact: bool) -> void:
	# 创建房间
	var h_lbl := Label.new()
	h_lbl.text = "创建房间（作为房主）"
	h_lbl.add_theme_font_size_override("font_size", 13)
	h_lbl.add_theme_color_override("font_color", Color(0.98, 0.82, 0.44))
	vb.add_child(h_lbl)
	var host_row := HBoxContainer.new()
	host_row.add_theme_constant_override("separation", 10)
	lan_room_input = LineEdit.new()
	lan_room_input.max_length = NetworkManager.ROOM_NAME_MAX
	lan_room_input.placeholder_text = "房间名（默认 AI角斗场房间）"
	lan_room_input.custom_minimum_size = Vector2(0, 36 if compact else 40)
	lan_room_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var b_host := Button.new()
	b_host.text = "创建房间"
	b_host.custom_minimum_size = Vector2(126, 36 if compact else 40)
	MenuStyle.style_button(b_host, Color(0.08, 0.24, 0.18, 0.92), Color(0.12, 0.36, 0.26, 1.0), Color(0.38, 0.92, 0.66, 0.72), Color(0.68, 1.0, 0.84, 1.0), 8)
	b_host.pressed.connect(_create_room)
	host_row.add_child(lan_room_input)
	host_row.add_child(b_host)
	vb.add_child(host_row)

func _create_room() -> void:
	if NetworkManager.peer != null or NetworkManager.is_hosting or NetworkManager.is_client_connected:
		return
	AudioManager.play("ui_click")
	var err: Error = NetworkManager.start_host(lan_room_input.text)
	if err == OK:
		refresh_lan_lobby()
		set_lan_status("已开房，等待同学加入。端口 %d" % GameState.DEFAULT_PORT)
	else:
		_resume_after_error()

func _resume_after_error() -> void:
	# 创建 ENet 端点同步失败时不会收到异步 connection_failed_game。
	var detail: String = NetworkManager.last_error_msg
	if is_instance_valid(page_lan) and page_lan.is_visible_in_tree() and NetworkManager.peer == null:
		NetworkManager.set_lan_discovery_active(true)
	refresh_lan_lobby()
	set_lan_status(detail, true)

func _refresh_discovery() -> void:
	if NetworkManager.peer != null or NetworkManager.is_hosting or NetworkManager.is_client_connected:
		return
	AudioManager.play("ui_click")
	refresh_lan_ip()
	NetworkManager.set_lan_discovery_active(true)
	_sync_discovery()
	if _discovery.get_discovery_mode() == Discovery.IDLE:
		set_lan_status("未能启动搜房，请检查 Wi-Fi 或热点，也可用房主 IP 直连。", true)
	elif _discovery.get_room_count() == 0:
		set_lan_status("正在重新搜房。热点若限制设备互访，请换用同一 Wi-Fi 或尝试手动直连。")

func _build_match_rules(vb: VBoxContainer, compact: bool) -> void:
	# 局域网房间场地与赛制选择（主机同步广播）
	var lcfg_row := HBoxContainer.new()
	lcfg_row.add_theme_constant_override("separation", 4)
	for sid in GameState.get_stage_order():
		var lsb := MenuStyle.stage_button(sid, 26 if compact else 30)
		var s_id2: String = sid
		lsb.pressed.connect(func():
			AudioManager.play("ui_click", -2.0)
			set_lan_config(s_id2, int(GameState.match_format))
		)
		lcfg_row.add_child(lsb)
		_options.lan_stage_btns[sid] = lsb
	vb.add_child(lcfg_row)
	var lfmt_row := HBoxContainer.new()
	lfmt_row.add_theme_constant_override("separation", 6)
	for pair2 in MenuMatchOptions.FORMATS:
		var lfb := Button.new()
		lfb.text = str(pair2[1])
		lfb.custom_minimum_size = Vector2(0, 26 if compact else 30)
		lfb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lfb.add_theme_font_size_override("font_size", 12)
		var fid2: int = int(pair2[0])
		lfb.pressed.connect(func():
			AudioManager.play("ui_click", -2.0)
			set_lan_config(GameState.selected_stage_id, fid2)
		)
		lfmt_row.add_child(lfb)
		_options.lan_fmt_btns[fid2] = lfb
	vb.add_child(lfmt_row)

	var lan_domain_scale_row := _options.build_domain_scale_switches(26 if compact else 28)
	vb.add_child(lan_domain_scale_row)
	# 预览阶段和客户端发出选择后不会立刻收到房主广播，先读本机槽位。
	for button: Button in _options.domain_mode_btns:
		if button.get_parent() == lan_domain_scale_row and not button.pressed.is_connected(_on_local_mode_selected):
			button.pressed.connect(_on_local_mode_selected)
	for button: Button in _options.arena_scale_btns:
		if button.get_parent() == lan_domain_scale_row:
			_lan_scale_buttons.append(button)
			if not button.pressed.is_connected(_on_local_mode_selected):
				button.pressed.connect(_on_local_mode_selected)

	_options.lan_domain_scale_hint = Label.new()
	_options.lan_domain_scale_hint.name = "DomainScaleHintLabel"
	_options.lan_domain_scale_hint.add_theme_font_size_override("font_size", 11)
	_options.lan_domain_scale_hint.add_theme_color_override("font_color", Color("#f0d286"))
	_options.lan_domain_scale_hint.autowrap_mode = TextServer.AUTOWRAP_OFF
	_options.lan_domain_scale_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_options.lan_domain_scale_hint.mouse_filter = Control.MOUSE_FILTER_PASS
	vb.add_child(_options.lan_domain_scale_hint)

func _on_local_mode_selected() -> void:
	# MenuMatchOptions 的按钮回调已先更新两页的提示和样式。
	_last_modes = Vector2i(_options.get_domain_barrier_mode(), _options.get_arena_scale_mode())
	_refresh_slots(int(GameState.match_format), NetworkManager.lobby_peers)

func _build_lobby(vb: VBoxContainer, compact: bool) -> void:
	# 对阵状态、4 槽位大厅预览与开始按钮
	var status_card := PanelContainer.new()
	status_card.add_theme_stylebox_override("panel", MenuStyle.style_box(Color(0.06, 0.08, 0.16, 0.80), Color(0.95, 0.78, 0.34, 0.38), 1, 8))
	var smg := MarginContainer.new()
	smg.add_theme_constant_override("margin_left", 8)
	smg.add_theme_constant_override("margin_right", 8)
	smg.add_theme_constant_override("margin_top", 4 if compact else 6)
	smg.add_theme_constant_override("margin_bottom", 4 if compact else 6)
	status_card.add_child(smg)
	var svb := VBoxContainer.new()
	svb.add_theme_constant_override("separation", 3 if compact else 4)
	smg.add_child(svb)
	lan_matchup_label = Label.new()
	lan_matchup_label.add_theme_font_size_override("font_size", 13)
	lan_matchup_label.add_theme_color_override("font_color", Color(0.94, 0.96, 1.0))
	lan_matchup_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	svb.add_child(lan_matchup_label)

	lan_slots_grid = GridContainer.new()
	lan_slots_grid.columns = 4
	lan_slots_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lan_slots_grid.add_theme_constant_override("h_separation", 6)
	lan_slots_grid.add_theme_constant_override("v_separation", 4)
	lan_slots_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	svb.add_child(lan_slots_grid)
	lan_slot_cards.clear()
	lan_slot_bars.clear()
	lan_slot_heads.clear()
	lan_slot_owners.clear()
	lan_slot_chars.clear()
	lan_slot_meta.clear()
	lan_slot_tiers.clear()
	lan_slot_ai_bars.clear()
	lan_slot_ai_char_btns.clear()
	lan_slot_ai_diff_btns.clear()
	lan_slot_ai_barrier_btns.clear()
	_slot_snapshot.clear()
	_slot_states.clear()
	_slot_pings.fill(-1)
	for slot_idx in range(4):
		lan_slots_grid.add_child(make_lan_slot_card(slot_idx, compact))

	lan_status_label = Label.new()
	lan_status_label.text = "准备就绪：建房或加入房间后即可开战。"
	lan_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lan_status_label.add_theme_font_size_override("font_size", 12)
	lan_status_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.40))
	vb.add_child(status_card)

func _build_start_button(vb: VBoxContainer, compact: bool) -> void:
	lan_start_btn = Button.new()
	lan_start_btn.text = "开始联机对战"
	lan_start_btn.custom_minimum_size = Vector2(0, 36 if compact else 48)
	lan_start_btn.disabled = true
	lan_start_btn.add_theme_font_size_override("font_size", 17)
	lan_start_btn.add_theme_color_override("font_color", Color(0.06, 0.10, 0.06))
	MenuStyle.style_button(lan_start_btn, Color(0.38, 0.90, 0.62, 0.95), Color(0.54, 0.98, 0.74, 1.0), Color(0.75, 1.0, 0.88, 0.9), Color(0.95, 1.0, 0.96, 1.0), 8)
	lan_start_btn.pressed.connect(func():
		AudioManager.play("ui_click")
		NetworkManager.host_start_match()
	)
	vb.add_child(lan_start_btn)

func make_lan_slot_card(slot_idx: int, compact: bool = false) -> PanelContainer:
	var parts: Dictionary = LanSlotRow.build_slot_card(slot_idx, compact, refresh_lan_lobby)
	var card: PanelContainer = parts["card"]
	lan_slot_cards.append(card)
	lan_slot_bars.append(parts["bar"])
	lan_slot_heads.append(parts["head"])
	lan_slot_owners.append(parts["owner"])
	lan_slot_chars.append(parts["char"])
	lan_slot_meta.append(parts["meta"])
	lan_slot_tiers.append(parts["tier"])
	lan_slot_ai_bars.append(parts["ai_bar"])
	lan_slot_ai_char_btns.append(parts["ai_char_btn"])
	lan_slot_ai_diff_btns.append(parts["ai_diff_btn"])
	lan_slot_ai_barrier_btns.append(parts["ai_barrier_btn"])
	return card

static func domain_badge_text(mode: int) -> String:
	return LanSlotRow.domain_badge_text(mode)

static func _set_badge(badge: Label, caption: String, ink: Color, enclosed: bool = false) -> void:
	LanSlotRow.set_badge(badge, caption, ink, enclosed)

func refresh_lan_ip() -> String:
	var ips: Array[String] = LanIpHelper.collect_lan_ips()
	if ips == _last_ips and not lan_ip_label.text.is_empty():
		return "" if ips.is_empty() else ips[0]
	if not lan_ip_label.text.is_empty():
		_discovery.on_network_changed()
	_last_ips = ips
	return LanIpHelper.format_ip_label(lan_ip_label, ips)

func refresh_lan_cards() -> void:
	var selected: String = GameState.local_char_id
	if _last_character == selected or lan_char_cards.is_empty():
		return
	for cid in lan_char_cards:
		if not _last_character.is_empty() and cid != selected and cid != _last_character:
			continue
		var btn: Button = lan_char_cards[cid]
		var info: Dictionary = GameState.get_char(cid)
		var sel: bool = (cid == selected)
		var st := btn.get_theme_stylebox("normal") as StyleBoxFlat
		if st:
			st.border_color = info["accent"] if sel else Color(0.32, 0.40, 0.56, 0.50)
			st.set_border_width_all(2 if sel else 1)
	_last_character = selected

func refresh_lan_matchup() -> void:
	refresh_lan_lobby()

func _local_peer_id(peers: Dictionary) -> int:
	if peers.is_empty() or not is_instance_valid(_menu_root) or not _menu_root.is_inside_tree():
		return 1
	var api := _menu_root.multiplayer
	if api.multiplayer_peer == null or api.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return 1
	return api.get_unique_id()

func compute_lan_slot_states(fmt: int, peers: Dictionary) -> Array[Dictionary]:
	return LanSlotRow.compute_slot_states(fmt, peers, _local_peer_id(peers))

func set_lan_config(stage_id: String, fmt: int) -> void:
	if _options.is_locked() or (GameState.selected_stage_id == stage_id and GameState.match_format == fmt):
		return
	if NetworkManager.is_hosting:
		# 由房主统一校验容量，拒绝降为单挑时不能提前改掉本地赛制。
		NetworkManager.set_match_config(stage_id, fmt)
		return
	GameState.selected_stage_id = stage_id
	GameState.match_format = fmt as GameState.MatchFormat
	config_changed.emit()

func refresh_lan_lobby() -> void:
	var fmt: int = int(GameState.match_format)
	var peers: Dictionary = NetworkManager.lobby_peers
	var locked: bool = _options.is_locked()
	# 场地、赛制与场地面积归房主。「我的领域」和单机页的面积按钮不随客机锁定。
	var permissions := Vector2i(int(locked), int(peers.size() > 2))
	if permissions != _last_permissions:
		_last_permissions = permissions
		for btn: Button in _options.lan_stage_btns.values() + _lan_scale_buttons:
			btn.disabled = locked
		for id in _options.lan_fmt_btns:
			_options.lan_fmt_btns[id].disabled = locked or (id == GameState.MatchFormat.DUEL_1V1 and peers.size() > 2)
	var modes := Vector2i(_options.get_domain_barrier_mode(), _options.get_arena_scale_mode())
	if modes != _last_modes:
		_last_modes = modes
		_options.refresh_domain_scale_btns()

	if lan_matchup_label != null:
		if fmt == GameState.MatchFormat.DUEL_1V1:
			var me: String = str(GameState.get_char(GameState.local_char_id)["short"])
			var has_foe: bool = NetworkManager.is_lan_active() and NetworkManager.remote_peer_id != 0
			var foe: String = str(GameState.get_char(GameState.remote_char_id)["short"]) if has_foe else "等待加入"
			lan_matchup_label.text = "我方：%s   VS   对手：%s" % [me, foe]
		elif fmt == GameState.MatchFormat.TEAM_2V2:
			lan_matchup_label.text = "2v2 组队 · 蓝队 P1/P2  VS  红队 P3/P4（真人 %d/4）" % peers.size() if not peers.is_empty() else "2v2 组队 · 蓝队 P1/P2  VS  红队 P3/P4（未开房预览）"
		else:
			lan_matchup_label.text = "4人混战 · P1~P4 各自为战（真人 %d/4）" % peers.size() if not peers.is_empty() else "4人混战 · P1~P4 各自为战（未开房预览）"

	_refresh_slots(fmt, peers)
	_refresh_start_button(fmt, peers)
	_sync_discovery()

func _refresh_slots(fmt: int, peers: Dictionary) -> void:
	if lan_slot_cards.is_empty():
		return
	# 名单和各槽数组会被原地修改。只在内容变化时复制，不把每次 ping 混进阵容快照。
	var snapshot: Array = [fmt, _local_peer_id(peers), GameState.local_char_id, peers, GameState.slot_chars,
			GameState.slot_domain_barriers, GameState.slot_ai_difficulties]
	for slot in 4:
		snapshot.append(GameState.is_slot_char_customized(slot))
	var previous: Array[Dictionary] = _slot_states
	if snapshot != _slot_snapshot:
		_slot_snapshot = snapshot.duplicate(true)
		_slot_states = compute_lan_slot_states(fmt, peers)
	var can_edit_ai: bool = not _options.is_locked()
	for s in range(mini(4, lan_slot_cards.size())):
		var st: Dictionary = _slot_states[s]
		var old: Dictionary = previous[s] if s < previous.size() else {}
		var editable: bool = bool(st["is_ai"]) and can_edit_ai
		if lan_slot_ai_bars[s].visible != editable:
			lan_slot_ai_bars[s].visible = editable
		if st != old:
			LanSlotRow.refresh_slot_card(s, fmt, st, old, _slot_pings, {
				"card": lan_slot_cards[s], "bar": lan_slot_bars[s], "head": lan_slot_heads[s],
				"owner": lan_slot_owners[s], "char": lan_slot_chars[s], "meta": lan_slot_meta[s],
				"tier": lan_slot_tiers[s], "diff_btn": lan_slot_ai_diff_btns[s], "barrier_btn": lan_slot_ai_barrier_btns[s],
			})
		if bool(st["active"]):
			LanSlotRow.refresh_slot_owner(s, st, old, _slot_pings, lan_slot_owners[s])

func _refresh_start_button(fmt: int, peers: Dictionary) -> void:
	if lan_start_btn == null:
		return
	var duel: bool = fmt == GameState.MatchFormat.DUEL_1V1
	if not NetworkManager.is_hosting:
		lan_start_btn.disabled = true
		lan_start_btn.text = "等待房主开战…" if NetworkManager.is_client_connected else "开始联机对战"
	elif peers.values().any(func(entry: Dictionary) -> bool: return entry.get("char", "") == ""):
		lan_start_btn.disabled = true
		lan_start_btn.text = "等待玩家选角…"
	elif duel and NetworkManager.remote_peer_id == 0:
		lan_start_btn.disabled = true
		lan_start_btn.text = "等待对手加入…"
	else:
		lan_start_btn.disabled = false
		lan_start_btn.text = "开始联机对战" if duel or peers.size() >= 4 else "开始联机对战 (AI自动补位)"

# ====================== 网络回调 ======================
func set_lan_status(text: String, is_error: bool = false) -> void:
	if not is_instance_valid(lan_status_label):
		return
	var ink := Color(1.0, 0.56, 0.46) if is_error else Color(1.0, 0.86, 0.40)
	if lan_status_label.text != text:
		lan_status_label.text = text
	if lan_status_label.get_theme_color("font_color") != ink:
		lan_status_label.add_theme_color_override("font_color", ink)

func apply_invite_candidate(raw_text: String, source_tip: String) -> bool:
	return LanIpHelper.apply_invite_candidate(lan_ip_input, raw_text, source_tip, set_lan_status)

func paste_invite_endpoint() -> void:
	LanIpHelper.paste_invite_endpoint(lan_ip_input, set_lan_status)

func submit_manual_join() -> void:
	if not is_instance_valid(lan_ip_input):
		return
	var raw_text: String = lan_ip_input.text
	if raw_text.length() <= NetworkManager.INVITE_TEXT_MAX and raw_text.strip_edges().is_empty():
		set_lan_status("请填入房主 IPv4 地址，或粘贴邀请口令，再点「直连加入」。", true)
		return
	join_room(raw_text)

func join_room(ip: String, port: int = GameState.DEFAULT_PORT) -> void:
	var ep: Dictionary = LanIpHelper.parse_endpoint(ip, port)
	if ep.is_empty():
		set_lan_status("房主地址无效。请填写如 192.168.1.25 或 IP:端口（1–65535，不能用搜房端口 %d）。" % GameState.DISCOVERY_PORT, true)
		return
	# 连点或键盘与按钮同帧提交不能拆掉正在进行的握手。失败后 peer 会由网络层清空。
	if NetworkManager.peer != null or NetworkManager.is_hosting or NetworkManager.is_client_connected:
		return
	var target_ip: String = str(ep["ip"])
	var target_port: int = int(ep["port"])
	if is_instance_valid(lan_ip_input):
		lan_ip_input.text = LanIpHelper.display_endpoint(target_ip, target_port)
	var err: Error = NetworkManager.join_host(target_ip, target_port)
	if err == OK:
		refresh_lan_lobby()
		set_lan_status("正在连接房主 %s:%d …" % [target_ip, target_port])
	else:
		_resume_after_error()

func int_or(raw: Variant, fallback: int) -> int:
	return LanBeaconList.int_or(raw, fallback)

func make_lan_empty_label() -> Label:
	return LanBeaconList.make_empty_label()

func _sync_discovery(force: bool = false) -> void:
	_discovery.sync_discovery(force)

func update_lan_scan_dots(menu_time: float) -> void:
	if not is_instance_valid(page_lan) or not page_lan.is_visible_in_tree():
		return
	var columns: int = 2 if MenuStyle.is_touch_input_active() or page_lan.size.x < 600.0 else 4
	if lan_slots_grid.columns != columns:
		lan_slots_grid.columns = columns
	_discovery.tick_scan(menu_time)

func on_rooms_updated(rooms: Array, menu_time: float) -> void:
	if not is_instance_valid(lan_rooms_box):
		return
	_discovery.sync_room_list(rooms)
	_sync_discovery()
	update_lan_scan_dots(menu_time)

func on_remote_char_selected(cid: String) -> void:
	GameState.remote_char_id = cid
	refresh_lan_matchup()
	set_lan_status("对手已选：%s" % GameState.get_char(cid)["name"])

func on_peer_connected(id: int) -> void:
	refresh_lan_lobby()
	if NetworkManager.is_hosting:
		set_lan_status("同学已连入！(ID %d) 点【开始联机对战】即可开打！" % id)
	else:
		if NetworkManager.valid_room_endpoint(NetworkManager.last_join_ip, GameState.DEFAULT_PORT):
			NetworkManager.save_recent_ip(NetworkManager.last_join_ip)
		set_lan_status("已成功连入房主房间！等待房主点【开始联机对战】……")

func on_peer_disconnected(id: int) -> void:
	refresh_lan_lobby()
	if NetworkManager.is_hosting:
		set_lan_status("有同学掉线离开（ID %d）。房间仍开着，可让 TA 重新加入，或直接开局由 AI 补位。" % id)
	elif id == 1 or not NetworkManager.is_client_connected:
		set_lan_status("与房主的连接已断开：房主可能关闭了房间、切出后台或网络波动。可点上方房间或【手动直连加入】重连。", true)
	else:
		set_lan_status("有玩家离开房间（ID %d），你与房主的连接仍正常。" % id)

func on_conn_failed() -> void:
	refresh_lan_lobby()
	if lan_start_btn != null:
		lan_start_btn.disabled = true
	var detail: String = NetworkManager.last_error_msg.strip_edges()
	if detail.is_empty():
		detail = "连接房主失败：请确认双方在同一 WiFi / 手机热点，且房主已创建房间。"
	set_lan_status("连接失败：" + detail + "（可直接重试，或点上方【刷新房间】重新查找）", true)
