extends RefCounted
## 联机页管理房间发现、直连、加入和四槽位大厅。网络信号的连接和断开统一由 MainMenu 负责。

signal preview_requested(char_id: String)
signal config_changed

const MenuStyle = preload("res://scripts/ui/menu/MenuStyle.gd")
const MenuMatchOptions = preload("res://scripts/ui/menu/MenuMatchOptions.gd")
const MenuRosterPage = preload("res://scripts/ui/menu/MenuRosterPage.gd")

const LAN_SCAN_DOTS: Array[String] = [".", "..", "..."]
const CLOSED_INK := Color("#FFD484")
const OPEN_INK := Color("#65EBC8")
enum Discovery { IDLE, SCANNING, JOINING, CONNECTED, HOSTING, FULL }

## 用主菜单的时钟驱动，离开联机页就停。状态点和扫线都在固定宽度内绘制。
class ScanBeacon extends Control:
	var phase := 0.0
	var tint := Color.WHITE
	var sweeping := false

	func _init() -> void:
		custom_minimum_size = Vector2(26, 26)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var c := size * 0.5
		draw_circle(c, 10.0, Color(tint, 0.09), true, -1.0, true)
		draw_arc(c, 10.0, 0.0, TAU, 40, Color(tint, 0.45), 1.2, true)
		if sweeping:
			draw_arc(c, 5.5, 0.0, TAU, 24, Color(tint, 0.30), 1.0, true)
			draw_arc(c, 10.0, phase - 1.2, phase, 14, tint, 2.0, true)
			draw_line(c, c + Vector2.from_angle(phase) * 10.0, tint, 1.4, true)
		draw_circle(c, 2.0 if sweeping else 4.0, tint, true, -1.0, true)

var _menu_root: Node
var _options: MenuMatchOptions
var page_lan: Control = null
var lan_char_cards: Dictionary = {}
var lan_ip_label: Label = null
var lan_room_input: LineEdit = null
var lan_ip_input: LineEdit = null
var lan_rooms_box: VBoxContainer = null
var lan_empty_label: Label = null
var _lan_scan_step: int = -1
var _scan_beacon: ScanBeacon
var _scan_caption: Label
var _room_count_label: Label
var _room_count := 0
var _available_count := 0
var _discovery_mode := -1
var _refresh_button: Button
var _room_list: PanelContainer
var _host_controls: VBoxContainer
var _manual_controls: VBoxContainer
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

func build(root: Control) -> void:
	var compact := root.get_viewport().get_visible_rect().size.y < 777
	page_lan = PanelContainer.new()
	page_lan.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	page_lan.offset_left = 44
	page_lan.offset_top = 74 if compact else 80
	page_lan.offset_bottom = -20 if compact else -28
	page_lan.add_theme_stylebox_override("panel", MenuStyle.style_box(Color(0.04, 0.06, 0.13, 0.84), Color(0.38, 0.92, 0.66, 0.48), 1, 12, 4))
	root.add_child(page_lan)
	# Godot 4.4 对静态方法 Callable 判重时忽略绑定参数：MenuRosterPage.build 已把
	# fit_setup_page 占在同一 root.resized 上，本页再 bind 会被判为重复连接并静默丢弃，
	# 导致联机页永远收不到窗口缩放事件。改连本页实例方法，两页回调互不冲突。
	if not root.resized.is_connected(_fit_page):
		root.resized.connect(_fit_page)
	_fit_page()

	var mg := MarginContainer.new()
	mg.add_theme_constant_override("margin_left", 16)
	mg.add_theme_constant_override("margin_right", 16)
	mg.add_theme_constant_override("margin_top", 6 if compact else 12); mg.add_theme_constant_override("margin_bottom", 6 if compact else 12)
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
	_build_invite(vb, compact)
	_host_controls = VBoxContainer.new()
	_host_controls.add_theme_constant_override("separation", 2)
	vb.add_child(_host_controls)
	_build_host_controls(_host_controls, compact)
	_build_discovery(vb, compact)
	_manual_controls = VBoxContainer.new()
	vb.add_child(_manual_controls)
	_build_manual_join(_manual_controls, compact)
	_build_match_rules(vb, compact)
	_build_lobby(vb, compact)
	# 连接失败、等待原因和开战按钮不随房间列表滚走。
	stack.add_child(lan_status_label)
	_build_start_button(stack, compact)
	refresh_lan_lobby()

## 本页独立缩放回调：MenuRosterPage 已占用 root.resized 上的静态方法 Callable，
## 页面级回调必须走实例方法，避免重复连接报错与回调丢失。主菜单卸载时随 ui_root 一并释放。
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

func _build_invite(vb: VBoxContainer, compact: bool) -> void:
	# 本机 IP 胶囊 + 复制
	var ip_card := PanelContainer.new()
	ip_card.add_theme_stylebox_override("panel", MenuStyle.style_box(Color(0.05, 0.11, 0.10, 0.80), Color(0.38, 0.92, 0.66, 0.42), 1, 8))
	var ipmg := MarginContainer.new()
	ipmg.add_theme_constant_override("margin_left", 14); ipmg.add_theme_constant_override("margin_right", 10)
	ipmg.add_theme_constant_override("margin_top", 6 if compact else 8); ipmg.add_theme_constant_override("margin_bottom", 6 if compact else 8)
	ip_card.add_child(ipmg)
	var ipr := HBoxContainer.new()
	ipr.add_theme_constant_override("separation", 10)
	lan_ip_label = Label.new()
	lan_ip_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lan_ip_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lan_ip_label.add_theme_font_size_override("font_size", 13)
	lan_ip_label.add_theme_color_override("font_color", Color(0.76, 0.98, 0.86))
	ipr.add_child(lan_ip_label)
	var copy_btn := Button.new()
	copy_btn.text = "复制 IP"
	var copy_height := 44 if MenuStyle.is_touch_input_active() else 30
	copy_btn.custom_minimum_size = Vector2(82, copy_height)
	copy_btn.disabled = DisplayServer.get_name() == "headless" or not DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD)
	copy_btn.add_theme_font_size_override("font_size", 12)
	MenuStyle.style_button(copy_btn, Color(0.08, 0.22, 0.16, 0.9), Color(0.12, 0.34, 0.24, 1.0), Color(0.38, 0.92, 0.66, 0.65), Color(0.65, 1.0, 0.82, 1.0), 6)
	copy_btn.pressed.connect(func():
		AudioManager.play("ui_click", -2.0)
		var first_ip := refresh_lan_ip()
		if first_ip.is_empty():
			set_lan_status(lan_ip_label.tooltip_text, true)
			return
		DisplayServer.clipboard_set(first_ip)
		set_lan_status("已复制 IP：%s" % first_ip if DisplayServer.clipboard_get() == first_ip else "复制失败")
	)
	ipr.add_child(copy_btn)
	var invite_btn := Button.new()
	invite_btn.text = "复制邀请"
	invite_btn.custom_minimum_size = Vector2(100, copy_height)
	invite_btn.add_theme_font_size_override("font_size", 12)
	MenuStyle.style_button(invite_btn, Color("382a16"), Color("594222"), Color("967338"), Color("e6bd69"), 6)
	ipr.add_child(invite_btn)
	invite_btn.disabled = copy_btn.disabled
	var invite_timer := Timer.new()
	invite_timer.one_shot = true
	invite_btn.add_child(invite_timer)
	invite_timer.timeout.connect(func(): invite_btn.text = "复制邀请")
	invite_btn.pressed.connect(func():
		var first_ip := refresh_lan_ip()
		if first_ip.is_empty():
			set_lan_status(lan_ip_label.tooltip_text, true)
			return
		var stage := StageCatalog.get_stage(GameState.selected_stage_id)
		var format_btn: Button = _options.lan_fmt_btns[GameState.match_format]
		var domain_txt := "封闭结界" if _options.get_domain_barrier_mode() == 0 else "开放领域"
		var scale_txt := "标准 1×" if _options.get_arena_scale_mode() == 0 else "超大 4.5×"
		var invite := "AI拟人乱斗 %s · 房间 %s · %s · %s · %s · IP: %s:%d（复制整段口令发给同学，对方在局域网联机点「粘贴识别」或粘贴进直连框即可加入）" % [GameState.APP_VERSION, stage.name, format_btn.text, domain_txt, scale_txt, first_ip, GameState.DEFAULT_PORT]
		DisplayServer.clipboard_set(invite)
		invite_btn.text = "已复制邀请 ✓" if DisplayServer.clipboard_get() == invite else "复制失败"
		invite_timer.start(1.6)
	)
	ipmg.add_child(ipr)
	vb.add_child(ip_card)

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
	lan_room_input.placeholder_text = "房间名（默认 AI角斗场房间）"
	lan_room_input.custom_minimum_size = Vector2(0, 36 if compact else 40)
	lan_room_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var b_host := Button.new()
	b_host.text = "创建房间"
	b_host.custom_minimum_size = Vector2(126, 36 if compact else 40)
	MenuStyle.style_button(b_host, Color(0.08, 0.24, 0.18, 0.92), Color(0.12, 0.36, 0.26, 1.0), Color(0.38, 0.92, 0.66, 0.72), Color(0.68, 1.0, 0.84, 1.0), 8)
	b_host.pressed.connect(func():
		AudioManager.play("ui_click")
		var err: Error = NetworkManager.start_host(lan_room_input.text)
		set_lan_status("已开房，等待同学加入。端口 %d" % GameState.DEFAULT_PORT, false) if err == OK else set_lan_status(NetworkManager.last_error_msg, true)
	)
	host_row.add_child(lan_room_input); host_row.add_child(b_host)
	vb.add_child(host_row)

func _build_discovery(vb: VBoxContainer, compact: bool) -> void:
	var discovery_row := HBoxContainer.new()
	discovery_row.add_theme_constant_override("separation", 8)
	_scan_beacon = ScanBeacon.new()
	discovery_row.add_child(_scan_beacon)
	_scan_caption = MenuStyle.make_label(discovery_row, "", 14, Color.WHITE)
	_scan_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scan_caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_room_count_label = MenuStyle.make_label(discovery_row, "", 13, Color.WHITE)
	var refresh := Button.new()
	_refresh_button = refresh
	refresh.text = "刷新房间"
	refresh.tooltip_text = "重新搜索同一 Wi-Fi 或热点内的房间"
	refresh.custom_minimum_size = Vector2(88, 36 if compact else 40)
	refresh.add_theme_font_size_override("font_size", 13)
	MenuStyle.style_button(refresh, Color("#113037"), Color("#18464F"), Color("#3B857F"), OPEN_INK, 8)
	refresh.pressed.connect(func():
		AudioManager.play("ui_click")
		NetworkManager.refresh_discovery()
	)
	discovery_row.add_child(refresh)
	vb.add_child(discovery_row)

	var list_panel := PanelContainer.new()
	_room_list = list_panel
	list_panel.custom_minimum_size = Vector2(0, 64 if compact else 96)
	list_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list_panel.add_theme_stylebox_override("panel", MenuStyle.style_box(Color(0.03, 0.05, 0.10, 0.72), Color(0.28, 0.44, 0.66, 0.42), 1, 8))
	var lmg := MarginContainer.new()
	lmg.add_theme_constant_override("margin_left", 10); lmg.add_theme_constant_override("margin_right", 10)
	lmg.add_theme_constant_override("margin_top", 8); lmg.add_theme_constant_override("margin_bottom", 8)
	list_panel.add_child(lmg)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	lmg.add_child(scroll)
	lan_rooms_box = VBoxContainer.new()
	lan_rooms_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lan_rooms_box.add_theme_constant_override("separation", 6)
	scroll.add_child(lan_rooms_box)
	lan_empty_label = make_lan_empty_label()
	lan_rooms_box.add_child(lan_empty_label)
	vb.add_child(list_panel)

func _build_manual_join(vb: VBoxContainer, compact: bool) -> void:
	# 手动直连
	var manual := Button.new()
	manual.text = "＋  手动直连加入"
	manual.toggle_mode = true
	manual.add_theme_font_size_override("font_size", 13)
	vb.add_child(manual)
	var join_row := HBoxContainer.new()
	join_row.hide()
	manual.toggled.connect(func(open: bool):
		manual.text = "－  收起手动直连" if open else "＋  手动直连加入"
		join_row.visible = open
		if open:
			lan_ip_input.grab_focus()
	)
	join_row.add_theme_constant_override("separation", 6 if compact else 10)
	lan_ip_input = LineEdit.new()
	lan_ip_input.placeholder_text = "房主 IP / 邀请口令（如 192.168.1.25）"
	lan_ip_input.custom_minimum_size = Vector2(0, 36 if compact else 40)
	lan_ip_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var recent_ip := NetworkManager.load_recent_ip()
	if not recent_ip.is_empty():
		lan_ip_input.text = recent_ip
	lan_ip_input.text_submitted.connect(func(_submitted: String):
		submit_manual_join()
	)
	var b_paste := Button.new()
	b_paste.name = "PasteInviteButton"
	b_paste.text = "粘贴识别"
	b_paste.tooltip_text = "读取剪贴板里的房主 IP 或整段邀请口令，自动提取 IP"
	b_paste.custom_minimum_size = Vector2(84, 36 if compact else 40)
	b_paste.add_theme_font_size_override("font_size", 12)
	b_paste.disabled = DisplayServer.get_name() == "headless" or not DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD)
	MenuStyle.style_button(b_paste, Color(0.10, 0.20, 0.20, 0.92), Color(0.14, 0.30, 0.28, 1.0), Color(0.38, 0.85, 0.72, 0.60), Color(0.60, 1.0, 0.86, 0.95), 8)
	b_paste.pressed.connect(func():
		AudioManager.play("ui_click", -2.0)
		paste_invite_endpoint()
	)
	var b_join := Button.new()
	b_join.text = "直连加入"
	b_join.custom_minimum_size = Vector2(112 if compact else 126, 36 if compact else 40)
	MenuStyle.style_button(b_join, Color(0.10, 0.16, 0.30, 0.92), Color(0.16, 0.24, 0.44, 1.0), Color(0.45, 0.72, 1.0, 0.68), Color(0.72, 0.90, 1.0, 1.0), 8)
	b_join.pressed.connect(func():
		AudioManager.play("ui_click")
		submit_manual_join()
	)
	join_row.add_child(lan_ip_input); join_row.add_child(b_paste); join_row.add_child(b_join)
	vb.add_child(join_row)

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
		if button.get_parent() == lan_domain_scale_row:
			button.pressed.connect(refresh_lan_lobby)

	_options.lan_domain_scale_hint = Label.new()
	_options.lan_domain_scale_hint.name = "DomainScaleHintLabel"
	_options.lan_domain_scale_hint.add_theme_font_size_override("font_size", 11)
	_options.lan_domain_scale_hint.add_theme_color_override("font_color", Color("#f0d286"))
	_options.lan_domain_scale_hint.autowrap_mode = TextServer.AUTOWRAP_OFF
	_options.lan_domain_scale_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_options.lan_domain_scale_hint.mouse_filter = Control.MOUSE_FILTER_PASS
	vb.add_child(_options.lan_domain_scale_hint)
	_options.refresh_domain_scale_btns()

func _build_lobby(vb: VBoxContainer, compact: bool) -> void:
	# 对阵状态、4 槽位大厅预览与开始按钮
	var status_card := PanelContainer.new()
	status_card.add_theme_stylebox_override("panel", MenuStyle.style_box(Color(0.06, 0.08, 0.16, 0.80), Color(0.95, 0.78, 0.34, 0.38), 1, 8))
	var smg := MarginContainer.new()
	smg.add_theme_constant_override("margin_left", 8)
	smg.add_theme_constant_override("margin_right", 8)
	smg.add_theme_constant_override("margin_top", 4 if compact else 6); smg.add_theme_constant_override("margin_bottom", 4 if compact else 6)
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
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_theme_stylebox_override("panel", MenuStyle.style_box(Color(0.08, 0.11, 0.20, 0.94), Color(0.32, 0.40, 0.56, 0.45), 1, 6))

	var mg := MarginContainer.new()
	mg.add_theme_constant_override("margin_left", 5); mg.add_theme_constant_override("margin_right", 6)
	mg.add_theme_constant_override("margin_top", 1 if compact else 3); mg.add_theme_constant_override("margin_bottom", 1 if compact else 3)
	mg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(mg)

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mg.add_child(hb)

	var bar := ColorRect.new()
	bar.custom_minimum_size = Vector2(3, 0)
	bar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bar.color = Color(0.32, 0.84, 1.0)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(bar)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 1)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(vb)

	var identity := HBoxContainer.new()
	identity.add_theme_constant_override("separation", 2)
	identity.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(identity)
	var head := Label.new()
	head.text = "P%d" % (slot_idx + 1)
	head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_theme_font_size_override("font_size", 11)
	head.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	identity.add_child(head)
	var tier := MenuStyle.make_label(identity, "", 10, Color.WHITE)
	tier.name = "DifficultyBadge"
	tier.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tier.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tier.hide()

	var owner_l := Label.new()
	owner_l.text = "AI 补位"
	owner_l.add_theme_font_size_override("font_size", 11)
	owner_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	owner_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(owner_l)

	var char_l := Label.new()
	char_l.text = "-"
	char_l.add_theme_font_size_override("font_size", 12)
	char_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	char_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(char_l)

	var meta_l := Label.new()
	meta_l.name = "DomainBadge"
	meta_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	meta_l.add_theme_font_size_override("font_size", 11)
	meta_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	meta_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(meta_l)

	# AI 槽位专属微调条（房主/未入房预览可单独指定每个 AI 的角色、难度、领域形态）
	var ai_bar := HBoxContainer.new()
	ai_bar.add_theme_constant_override("separation", 3)
	ai_bar.visible = false
	var s_fixed := slot_idx
	var b_char := _make_slot_mini_btn("换角", "点击为该 AI 单独切换出战角色", func():
		AudioManager.play("ui_click", -3.0)
		# 从屏幕上实际展示的补位角色开始轮换，避免第一次点击仍是原人选。
		var cur_c := str(card.get_meta("character_id", "whale"))
		var idx := GameState.CHAR_ORDER.find(cur_c)
		var next_c: String = GameState.CHAR_ORDER[(idx + 1) % GameState.CHAR_ORDER.size()]
		NetworkManager.host_set_ai_slot_char(s_fixed, next_c)
		refresh_lan_lobby()
	)
	var b_diff := _make_slot_mini_btn("标准", "点击为该 AI 单独循环切换难度（新手→标准→困难→炼狱→宗师→魔王→镜影）", func():
		AudioManager.play("ui_click", -3.0)
		var next_d := (GameState.get_slot_ai_difficulty(s_fixed) + 1) % (GameState.AI_DIFFICULTY_MAX + 1)
		NetworkManager.host_set_ai_slot_difficulty(s_fixed, next_d)
		refresh_lan_lobby()
	)
	var b_bar := _make_slot_mini_btn("封闭", "点击为该 AI 单独切换封闭结界 / 开放领域", func():
		AudioManager.play("ui_click", -3.0)
		var cur_b := GameState.get_slot_domain_barrier(s_fixed)
		var next_b := GameState.DomainBarrierMode.OPEN if cur_b == GameState.DomainBarrierMode.CLOSED else GameState.DomainBarrierMode.CLOSED
		NetworkManager.host_set_ai_slot_barrier(s_fixed, next_b)
		refresh_lan_lobby()
	)
	ai_bar.add_child(b_char)
	ai_bar.add_child(b_diff)
	ai_bar.add_child(b_bar)
	vb.add_child(ai_bar)

	lan_slot_cards.append(card)
	lan_slot_bars.append(bar)
	lan_slot_heads.append(head)
	lan_slot_owners.append(owner_l)
	lan_slot_chars.append(char_l)
	lan_slot_meta.append(meta_l)
	lan_slot_tiers.append(tier)
	lan_slot_ai_bars.append(ai_bar)
	lan_slot_ai_char_btns.append(b_char)
	lan_slot_ai_diff_btns.append(b_diff)
	lan_slot_ai_barrier_btns.append(b_bar)
	return card

func _make_slot_mini_btn(txt: String, tip: String, cb: Callable) -> Button:
	var btn := Button.new()
	btn.text = txt
	btn.tooltip_text = tip
	btn.custom_minimum_size = Vector2(0, 24)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.clip_text = true
	btn.add_theme_font_size_override("font_size", 11)
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
	MenuStyle.style_button(btn, Color(0.10, 0.16, 0.28, 0.92), Color(0.16, 0.26, 0.42, 1.0), Color(0.45, 0.72, 0.96, 0.55), Color(0.82, 0.94, 1.0, 0.95), 4)
	btn.pressed.connect(cb)
	return btn

static func domain_badge_text(mode: int) -> String:
	var title := "开放" if mode == GameState.DomainBarrierMode.OPEN else "封闭"
	return "%s %.1fm" % [title, GameState.get_domain_radius(mode)]

static func _set_badge(badge: Label, caption: String, ink: Color, enclosed: bool = false) -> void:
	if badge.text == caption:
		return
	badge.text = caption
	var frame := MenuStyle.style_box(Color(ink.darkened(0.80), 0.96), Color(ink, 0.62), 1, 4 if enclosed else 16)
	frame.content_margin_left = 4
	frame.content_margin_right = 4
	badge.add_theme_stylebox_override("normal", frame)
	badge.add_theme_color_override("font_color", ink)

static func _tint_action(button: Button, caption: String, ink: Color) -> void:
	if button.text == caption and button.get_theme_color("font_color") == ink:
		return
	button.text = caption
	button.add_theme_color_override("font_color", ink)
	MenuStyle.style_button(button, ink.darkened(0.83), ink.darkened(0.68), Color(ink, 0.50), ink, 7)

func refresh_lan_ip() -> String:
	var ips := GameState.get_lan_ips()
	while ips.has("127.0.0.1"):
		ips.erase("127.0.0.1")
	if ips.is_empty():
		lan_ip_label.text = "无 IP，请连接同一 Wi-Fi"
		lan_ip_label.tooltip_text = "请确认双方已连接同一局域网"
		return ""
	lan_ip_label.text = "IP：%s:%d" % [ips[0], GameState.DEFAULT_PORT]
	if ips.size() > 1:
		lan_ip_label.text += "（另有 %d 个）" % (ips.size() - 1)
	lan_ip_label.tooltip_text = "本机 IP：%s   端口：%d" % [", ".join(ips), GameState.DEFAULT_PORT]
	return ips[0]

func refresh_lan_cards() -> void:
	for cid in lan_char_cards.keys():
		var btn: Button = lan_char_cards[cid]
		var info := GameState.get_char(cid)
		var sel: bool = (cid == GameState.local_char_id)
		var st := btn.get_theme_stylebox("normal") as StyleBoxFlat
		if st:
			st.border_color = info["accent"] if sel else Color(0.32, 0.40, 0.56, 0.50)
			st.set_border_width_all(2 if sel else 1)

func refresh_lan_matchup() -> void:
	refresh_lan_lobby()

func compute_lan_slot_states(fmt: int, peers: Dictionary) -> Array[Dictionary]:
	var states: Array[Dictionary] = []
	var expected := 2 if fmt == GameState.MatchFormat.DUEL_1V1 else 4
	var in_room := not peers.is_empty()
	var local_id: int = _menu_root.multiplayer.get_unique_id() if (in_room and _menu_root.multiplayer.multiplayer_peer != null) else 1

	var slot_to_peer := {}
	for k in peers.keys():
		var e: Dictionary = peers[k]
		var s_idx := int(e.get("slot", -1))
		if s_idx >= 0 and s_idx < 4:
			slot_to_peer[s_idx] = int(k)

	# 与 NetworkManager.host_start_match() 一致的 AI 补位去重角色分配
	var remaining: Array = GameState.CHAR_ORDER.duplicate()
	for k2 in peers.keys():
		var used_c := str(peers[k2].get("char", ""))
		if used_c != "":
			remaining.erase(used_c)
	if not in_room:
		remaining.erase(GameState.local_char_id)
	for idx in range(expected):
		if slot_to_peer.has(idx) or (not in_room and idx == 0):
			continue
		if GameState.is_slot_char_customized(idx) and idx < GameState.slot_chars.size():
			remaining.erase(GameState.slot_chars[idx])

	for s in range(4):
		var active: bool = s < expected
		var team_txt := "单挑"
		var team_col := Color(1.0, 0.88, 0.50)
		if fmt == GameState.MatchFormat.TEAM_2V2:
			if s < 2:
				team_txt = "蓝队"
				team_col = Color(0.45, 0.80, 1.0)
			else:
				team_txt = "红队"
				team_col = Color(1.0, 0.50, 0.50)
		elif fmt == GameState.MatchFormat.FFA_4P:
			team_txt = "混战"
			team_col = Color(0.98, 0.82, 0.42)

		var cid: String = str(GameState.slot_chars[s]) if s < GameState.slot_chars.size() else "whale"
		var owner_txt := "AI 补位"
		var owner_col := Color(0.66, 0.73, 0.84)

		if not active:
			owner_txt = "单挑未启用"
			cid = ""
		elif in_room and slot_to_peer.has(s):
			var pid: int = int(slot_to_peer[s])
			if pid == local_id:
				owner_txt = "本机"
				owner_col = Color(0.52, 0.98, 0.72)
				cid = GameState.local_char_id
			else:
				owner_txt = "玩家#%d" % pid
				owner_col = Color(0.72, 0.88, 1.0)
				var ec := str(peers[pid].get("char", ""))
				cid = ec if (ec != "" and GameState.CHARACTERS.has(ec)) else cid
		else:
			# 空槽（AI 补位）或未开房预览阵容
			if not in_room and s == 0:
				owner_txt = "本机"
				owner_col = Color(0.52, 0.98, 0.72)
				cid = GameState.local_char_id
			elif not GameState.is_slot_char_customized(s):
				if not remaining.has(cid) and not remaining.is_empty():
					cid = str(remaining[0])
				remaining.erase(cid)

		states.append({
			"active": active, "team": team_txt, "team_col": team_col,
			"owner": owner_txt, "owner_col": owner_col, "char_id": cid,
			"peer_id": int(slot_to_peer.get(s, 0)),
			"is_ai": active and int(slot_to_peer.get(s, 0)) == 0 and (in_room or s != 0),
			"barrier": GameState.get_slot_domain_barrier(s),
			"ai_diff": GameState.get_slot_ai_difficulty(s),
		})
	return states

func set_lan_config(stage_id: String, fmt: int) -> void:
	if _options.is_locked():
		return
	if NetworkManager.is_hosting:
		# 由房主统一校验容量，拒绝降为单挑时不能提前改掉本地赛制。
		NetworkManager.set_match_config(stage_id, fmt)
		return
	GameState.selected_stage_id = stage_id
	GameState.match_format = fmt as GameState.MatchFormat
	config_changed.emit()

func refresh_lan_lobby() -> void:
	var fmt := int(GameState.match_format)
	var peers: Dictionary = NetworkManager.lobby_peers
	var locked: bool = _options.is_locked()
	# 场地、赛制与场地面积仍归房主；「我的领域」对全员放开，各自独立选择封闭/开放。
	for btn: Button in _options.lan_stage_btns.values() + _options.lan_fmt_btns.values() + _options.arena_scale_btns:
		btn.disabled = locked
	for d_btn: Button in _options.domain_mode_btns:
		d_btn.disabled = false
	_options.refresh_domain_scale_btns()
	if _options.lan_fmt_btns.has(GameState.MatchFormat.DUEL_1V1):
		_options.lan_fmt_btns[GameState.MatchFormat.DUEL_1V1].disabled = locked or peers.size() > 2

	if lan_matchup_label != null:
		if fmt == GameState.MatchFormat.DUEL_1V1:
			var me := str(GameState.get_char(GameState.local_char_id)["short"])
			var has_foe: bool = NetworkManager.is_lan_active() and NetworkManager.remote_peer_id != 0
			var foe := str(GameState.get_char(GameState.remote_char_id)["short"]) if has_foe else "等待加入"
			lan_matchup_label.text = "我方：%s   VS   对手：%s" % [me, foe]
		elif fmt == GameState.MatchFormat.TEAM_2V2:
			lan_matchup_label.text = "2v2 组队 · 蓝队 P1/P2  VS  红队 P3/P4（真人 %d/4）" % peers.size() if not peers.is_empty() else "2v2 组队 · 蓝队 P1/P2  VS  红队 P3/P4（未开房预览）"
		else:
			lan_matchup_label.text = "4人混战 · P1~P4 各自为战（真人 %d/4）" % peers.size() if not peers.is_empty() else "4人混战 · P1~P4 各自为战（未开房预览）"

	_refresh_slots(fmt, peers)
	_refresh_start_button(fmt, peers)
	_sync_discovery(true)

func _refresh_slots(fmt: int, peers: Dictionary) -> void:
	var states: Array[Dictionary] = compute_lan_slot_states(fmt, peers)
	var can_edit_ai: bool = not _options.is_locked()
	for s in range(mini(4, lan_slot_cards.size())):
		var st: Dictionary = states[s]
		var card: PanelContainer = lan_slot_cards[s]
		var bar: ColorRect = lan_slot_bars[s]
		var head: Label = lan_slot_heads[s]
		var owner_l: Label = lan_slot_owners[s]
		var char_l: Label = lan_slot_chars[s]
		var meta_l: Label = lan_slot_meta[s]
		var tier: Label = lan_slot_tiers[s]
		var ai_bar: HBoxContainer = lan_slot_ai_bars[s]
		var active: bool = st["active"]
		var team_col: Color = st["team_col"]
		var ai_slot: bool = st["is_ai"]
		tier.visible = ai_slot
		meta_l.visible = active
		ai_bar.visible = ai_slot and can_edit_ai

		if not active:
			card.add_theme_stylebox_override("panel", MenuStyle.style_box(Color(0.05, 0.06, 0.10, 0.62), Color(0.26, 0.30, 0.38, 0.38), 1, 6))
			bar.color = Color(0.34, 0.37, 0.44, 0.55)
			head.text = "P%d" % (s + 1)
			head.add_theme_color_override("font_color", Color(0.48, 0.52, 0.60))
			owner_l.text = "单挑未启用"
			owner_l.add_theme_color_override("font_color", Color(0.50, 0.54, 0.62))
			char_l.text = "—"
			char_l.add_theme_color_override("font_color", Color(0.42, 0.45, 0.52))
			meta_l.text = ""
			tier.text = ""
			continue

		var cid: String = st["char_id"]
		card.set_meta("character_id", cid)
		var info := GameState.get_char(cid)
		var acc: Color = info["accent"]
		var bg_col := Color(0.08, 0.11, 0.20, 0.94)
		if fmt == GameState.MatchFormat.TEAM_2V2:
			bg_col = Color(0.07, 0.13, 0.24, 0.94) if s < 2 else Color(0.19, 0.07, 0.11, 0.94)
		card.add_theme_stylebox_override("panel", MenuStyle.style_box(bg_col, Color(team_col.r, team_col.g, team_col.b, 0.48), 1, 6))
		bar.color = acc
		if fmt == GameState.MatchFormat.DUEL_1V1:
			head.text = "P%d" % (s + 1)
		else:
			head.text = "P%d · %s" % [s + 1, str(st["team"])]
		head.add_theme_color_override("font_color", team_col)
		owner_l.text = str(st["owner"])
		var pid: int = st["peer_id"]
		var ping_ms := 0
		if NetworkManager.is_hosting and s != 0 and pid > 1:
			ping_ms = int(NetworkManager.peer_pings.get(pid, 0))
		elif not NetworkManager.is_hosting and NetworkManager.is_client_connected and pid == 1:
			ping_ms = NetworkManager.current_ping_ms
		var owner_color: Color = st["owner_col"]
		if ping_ms > 0:
			owner_l.text += " · %dms" % ping_ms
			owner_color = HUD.get_ping_quality_color(ping_ms)
		owner_l.add_theme_color_override("font_color", owner_color)
		char_l.text = str(info["short"])
		char_l.add_theme_color_override("font_color", acc.lightened(0.12))

		var b_mode: int = int(st.get("barrier", GameState.DomainBarrierMode.CLOSED))
		var b_txt := "开放" if b_mode == GameState.DomainBarrierMode.OPEN else "封闭"
		var closed := b_mode == GameState.DomainBarrierMode.CLOSED
		var b_col := CLOSED_INK if closed else OPEN_INK
		_set_badge(meta_l, domain_badge_text(b_mode), b_col, closed)
		if ai_slot:
			var level := int(st["ai_diff"])
			var ink := MenuRosterPage.difficulty_color(level)
			var d_name := GameState.get_ai_difficulty_name(level)
			_set_badge(tier, "%d · %s" % [level + 1, d_name], ink)
			_tint_action(lan_slot_ai_diff_btns[s], d_name, ink)
			_tint_action(lan_slot_ai_barrier_btns[s], b_txt, b_col)
			lan_slot_ai_barrier_btns[s].tooltip_text = "%s · 点击切换为%s" % [
				meta_l.text, domain_badge_text(GameState.DomainBarrierMode.OPEN if closed else GameState.DomainBarrierMode.CLOSED)
			]
		else:
			tier.text = ""

func _refresh_start_button(fmt: int, peers: Dictionary) -> void:
	if lan_start_btn != null:
		var duel := fmt == GameState.MatchFormat.DUEL_1V1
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
	if lan_status_label == null:
		return
	lan_status_label.text = text
	lan_status_label.add_theme_color_override("font_color", Color(1.0, 0.56, 0.46) if is_error else Color(1.0, 0.86, 0.40))

func apply_invite_candidate(raw_text: String, source_tip: String) -> bool:
	if raw_text.strip_edges().is_empty():
		set_lan_status("%s是空的：请先复制房主发来的 IP 或整段邀请口令。" % source_tip, true)
		return false
	var ep: Dictionary = NetworkManager.parse_invite_endpoint(raw_text)
	if not bool(ep.get("ok", false)):
		set_lan_status("没能从%s识别出房主 IP。请复制如 192.168.1.25 的 IP，或房主发来的完整邀请口令。" % source_tip, true)
		return false
	var ip := str(ep["ip"])
	var port := int(ep["port"])
	lan_ip_input.text = ip if port == NetworkManager.DEFAULT_PORT else "%s:%d" % [ip, port]
	set_lan_status("已识别房主 IP：%s，点加入即可" % ip)
	return true

func paste_invite_endpoint() -> void:
	if lan_ip_input == null:
		return
	if DisplayServer.get_name() == "headless" or not DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		set_lan_status("当前环境不支持读取剪贴板，请手动按 Ctrl+V 把口令粘贴进输入框。", true)
		return
	apply_invite_candidate(DisplayServer.clipboard_get(), "剪贴板")

func submit_manual_join() -> void:
	if lan_ip_input == null:
		return
	var raw_text := lan_ip_input.text.strip_edges()
	if raw_text.is_empty():
		set_lan_status("请先填入房主 IP，或直接粘贴房主发来的邀请口令，再点【直连加入】。", true)
		return
	var ep: Dictionary = NetworkManager.parse_invite_endpoint(raw_text)
	if bool(ep.get("ok", false)):
		var clean_ip := str(ep["ip"])
		var target_port := int(ep["port"])
		lan_ip_input.text = clean_ip if target_port == NetworkManager.DEFAULT_PORT else "%s:%d" % [clean_ip, target_port]
		join_room(clean_ip, target_port)
	else:
		join_room(raw_text, GameState.DEFAULT_PORT)

func join_room(ip: String, port: int = GameState.DEFAULT_PORT) -> void:
	var target_ip := ip.strip_edges()
	if not target_ip.is_valid_ip_address():
		var ep: Dictionary = NetworkManager.parse_invite_endpoint(target_ip)
		if not bool(ep.get("ok", false)):
			set_lan_status("IP 格式不正确：没识别到有效房主 IP。请填写如 192.168.1.25 的地址，或粘贴房主邀请口令。", true)
			return
		target_ip = str(ep["ip"])
		if port == GameState.DEFAULT_PORT and int(ep["port"]) != NetworkManager.DEFAULT_PORT:
			port = int(ep["port"])
	var err: Error = NetworkManager.join_host(target_ip, port)
	if err == OK:
		refresh_lan_lobby()
		lan_ip_input.text = target_ip if port == NetworkManager.DEFAULT_PORT else "%s:%d" % [target_ip, port]
		set_lan_status("正在连接房主 %s:%d …" % [target_ip, port])
	else:
		set_lan_status(NetworkManager.last_error_msg, true)

func int_or(raw: Variant, fallback: int) -> int:
	if typeof(raw) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(raw)):
		return int(raw)
	return fallback

func make_lan_empty_label() -> Label:
	var lbl := Label.new()
	lbl.text = "暂未发现房间  ·  请连接同一 Wi-Fi 或热点\n也可以在下方粘贴邀请口令或输入房主 IP"
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", Color(0.58, 0.68, 0.80))
	lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return lbl

func _current_discovery_mode() -> int:
	if NetworkManager.is_hosting:
		return Discovery.FULL if NetworkManager.lobby_peers.size() >= GameState.get_expected_fighter_count() else Discovery.HOSTING
	if NetworkManager.is_client_connected:
		return Discovery.CONNECTED
	if NetworkManager.peer != null:
		return Discovery.JOINING
	# 监听端口被占用时仍可能经主动探测套接字收到回复。
	var probing := NetworkManager._lan_discovery_active or Time.get_ticks_msec() < NetworkManager._discovery_until_ms
	if probing and (NetworkManager._udp_listen != null or NetworkManager._udp_send != null):
		return Discovery.SCANNING
	return Discovery.IDLE

func _sync_discovery(force: bool = false) -> void:
	if not is_instance_valid(_scan_beacon):
		return
	var mode := _current_discovery_mode()
	if not force and mode == _discovery_mode:
		return
	if mode != _discovery_mode:
		_discovery_mode = mode
		_lan_scan_step = -1
	var browsing := mode in [Discovery.IDLE, Discovery.SCANNING]
	_refresh_button.visible = browsing
	_room_list.visible = browsing
	_host_controls.visible = browsing
	_manual_controls.visible = browsing
	_scan_beacon.sweeping = mode in [Discovery.SCANNING, Discovery.HOSTING, Discovery.JOINING]
	_scan_beacon.tint = OPEN_INK
	match mode:
		Discovery.SCANNING:
			_scan_caption.text = "UDP 搜索中 " + LAN_SCAN_DOTS[maxi(_lan_scan_step, 0)]
		Discovery.HOSTING:
			_scan_caption.text = "房主 · UDP 广播中"
		Discovery.FULL:
			_scan_caption.text = "房间已满 · 广播暂停"
			_scan_beacon.tint = CLOSED_INK
		Discovery.JOINING:
			_scan_caption.text = "正在连接房主"
			_scan_beacon.tint = CLOSED_INK
		Discovery.CONNECTED:
			_scan_caption.text = "已加入房间"
		_:
			_scan_caption.text = "UDP 未扫描 · 可手动直连"
			_scan_beacon.tint = Color("#B4C6E0")
	_scan_caption.add_theme_color_override("font_color", _scan_beacon.tint)
	_scan_beacon.queue_redraw()
	if browsing:
		_room_count_label.text = "%d 间房 · %d 可加入" % [_room_count, _available_count]
		_room_count_label.add_theme_color_override("font_color", OPEN_INK if _available_count > 0 else Color("#B4C6E0"))
	else:
		_room_count_label.text = "" if mode == Discovery.JOINING else "%d / %d 人" % [
			NetworkManager.lobby_peers.size(), GameState.get_expected_fighter_count()]
		_room_count_label.add_theme_color_override("font_color", Color.WHITE)

func update_lan_scan_dots(menu_time: float) -> void:
	if not is_instance_valid(page_lan) or not page_lan.is_visible_in_tree():
		return
	var columns := 2 if MenuStyle.is_touch_input_active() or page_lan.size.x < 600.0 else 4
	if lan_slots_grid.columns != columns:
		lan_slots_grid.columns = columns
	_sync_discovery()
	if not _scan_beacon.sweeping:
		return
	_scan_beacon.phase = fposmod(menu_time * 3.4, TAU)
	_scan_beacon.queue_redraw()
	if _discovery_mode != Discovery.SCANNING:
		return
	var step := int(floor(menu_time / 0.38)) % LAN_SCAN_DOTS.size()
	if step != _lan_scan_step:
		_lan_scan_step = step
		_scan_caption.text = "UDP 搜索中 %s" % LAN_SCAN_DOTS[step]

func on_rooms_updated(rooms: Array, menu_time: float) -> void:
	if lan_rooms_box == null:
		return
	var valid_rooms: Array[Dictionary] = []
	for r in rooms:
		# 畸形条目（非字典 / 缺 IP / 缺端口）单独跳过，不得让一条坏数据中断整批房间刷新。
		if typeof(r) != TYPE_DICTIONARY or not r.has("ip") or not r.has("port"):
			continue
		var rip_raw: Variant = r["ip"]
		var rport_raw: Variant = r["port"]
		if not rip_raw is String or not NetworkManager.valid_room_endpoint(rip_raw, rport_raw):
			continue
		valid_rooms.append(r)
	for c in lan_rooms_box.get_children():
		if c == lan_empty_label and valid_rooms.is_empty():
			continue
		if c == lan_empty_label:
			lan_empty_label = null
		lan_rooms_box.remove_child(c)
		c.queue_free()
	_room_count = valid_rooms.size()
	_available_count = 0
	if valid_rooms.is_empty():
		if lan_empty_label == null or not is_instance_valid(lan_empty_label):
			lan_empty_label = make_lan_empty_label()
		if lan_empty_label.get_parent() != lan_rooms_box:
			lan_rooms_box.add_child(lan_empty_label)
		lan_rooms_box.move_child(lan_empty_label, 0)
	for r in valid_rooms:
		var button := _make_room_button(r)
		lan_rooms_box.add_child(button)
		if not button.disabled:
			_available_count += 1
	_sync_discovery(true)
	update_lan_scan_dots(menu_time)

func _make_room_button(room: Dictionary) -> Button:
	var rip: String = str(room["ip"])
	var rport: int = int(room["port"])
	var button := Button.new()
	button.custom_minimum_size.y = 44
	button.clip_text = true
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.add_theme_font_size_override("font_size", 13)
	var stage: Dictionary = GameState.STAGE_META.get(room.get("stage", ""), {})
	var title: String = str(room.get("name", "")).replace("\n", " ").replace("\r", " ")
	var fmt: int = int_or(room.get("format", GameState.MatchFormat.DUEL_1V1), GameState.MatchFormat.DUEL_1V1)
	var format_text := "1v1"
	if fmt == GameState.MatchFormat.TEAM_2V2:
		format_text = "2v2"
	elif fmt == GameState.MatchFormat.FFA_4P:
		format_text = "4P"
	var barrier := "开放" if int_or(room.get("barrier", 0), 0) == GameState.DomainBarrierMode.OPEN else "封闭"
	var scale := "4.5×" if int_or(room.get("scale", 0), 0) == GameState.ArenaScaleMode.GIANT else "1×"
	var capacity := 4 if fmt in [GameState.MatchFormat.FFA_4P, GameState.MatchFormat.TEAM_2V2] else 2
	var maximum := clampi(int_or(room.get("max_players", capacity), capacity), 2, 4)
	var players := clampi(int_or(room.get("players", 1), 1), 1, maximum)
	button.disabled = players >= maximum
	var details := "%s  %s  %s·%s  %d/%d人  %s" % [
		stage.get("name", "未知场地"), format_text, barrier, scale,
		players, maximum, rip,
	]
	var short_title := title if title.length() <= 10 else title.left(9) + "…"
	button.text = "%s  %s  %s" % ["已满" if button.disabled else "加入", short_title, details]
	button.tooltip_text = "%s  %s:%d" % [title, details, rport]
	button.add_theme_color_override("font_disabled_color", Color("#A9BBD1"))
	button.mouse_default_cursor_shape = Control.CURSOR_ARROW if button.disabled else Control.CURSOR_POINTING_HAND
	MenuStyle.style_button(button, Color(0.08, 0.20, 0.16, 0.90), Color(0.12, 0.32, 0.24, 1.0), Color(0.38, 0.92, 0.66, 0.60), Color(0.70, 1.0, 0.85, 1.0), 6)
	button.pressed.connect(func():
		AudioManager.play("ui_click")
		join_room(rip, rport)
	)
	return button

func on_remote_char_selected(cid: String) -> void:
	GameState.remote_char_id = cid
	refresh_lan_matchup()
	if lan_status_label:
		lan_status_label.text = "对手已选：%s" % GameState.get_char(cid)["name"]

func on_peer_connected(id: int) -> void:
	refresh_lan_lobby()
	if NetworkManager.is_hosting:
		set_lan_status("同学已连入！(ID %d) 点【开始联机对战】即可开打！" % id)
	else:
		if NetworkManager.last_join_ip.is_valid_ip_address():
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
	var detail := NetworkManager.last_error_msg.strip_edges()
	if detail.is_empty():
		detail = "连接房主失败：请确认双方在同一 WiFi / 手机热点，且房主已创建房间。"
	set_lan_status("连接失败：" + detail + "（可直接重试，或点上方【刷新房间】重新查找）", true)
