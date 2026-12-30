extends RefCounted
## 联机页本机 IP 胶囊、邀请口令编解码、剪贴板粘贴与手动直连输入区。

const MenuStyle = preload("res://scripts/ui/menu/MenuStyle.gd")
const MenuMatchOptions = preload("res://scripts/ui/menu/MenuMatchOptions.gd")

static func build_invite_card(vb: VBoxContainer, compact: bool, options: MenuMatchOptions, on_refresh_ip: Callable, on_status: Callable) -> Label:
	# 本机 IP 胶囊 + 复制
	var ip_card := PanelContainer.new()
	ip_card.add_theme_stylebox_override("panel", MenuStyle.style_box(Color(0.05, 0.11, 0.10, 0.80), Color(0.38, 0.92, 0.66, 0.42), 1, 8))
	var ipmg := MarginContainer.new()
	ipmg.add_theme_constant_override("margin_left", 14)
	ipmg.add_theme_constant_override("margin_right", 10)
	ipmg.add_theme_constant_override("margin_top", 6 if compact else 8)
	ipmg.add_theme_constant_override("margin_bottom", 6 if compact else 8)
	ip_card.add_child(ipmg)
	var ipr := HBoxContainer.new()
	ipr.add_theme_constant_override("separation", 10)
	var ip_label := Label.new()
	ip_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ip_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ip_label.add_theme_font_size_override("font_size", 13)
	ip_label.add_theme_color_override("font_color", Color(0.76, 0.98, 0.86))
	ipr.add_child(ip_label)
	var copy_btn := Button.new()
	copy_btn.text = "复制 IP"
	var copy_height: int = 44 if MenuStyle.is_touch_input_active() else 30
	copy_btn.custom_minimum_size = Vector2(82, copy_height)
	copy_btn.disabled = DisplayServer.get_name() == "headless" or not DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD)
	copy_btn.add_theme_font_size_override("font_size", 12)
	MenuStyle.style_button(copy_btn, Color(0.08, 0.22, 0.16, 0.9), Color(0.12, 0.34, 0.24, 1.0), Color(0.38, 0.92, 0.66, 0.65), Color(0.65, 1.0, 0.82, 1.0), 6)
	copy_btn.pressed.connect(func():
		AudioManager.play("ui_click", -2.0)
		var first_ip: String = str(on_refresh_ip.call())
		if first_ip.is_empty():
			on_status.call(ip_label.tooltip_text, true)
			return
		DisplayServer.clipboard_set(first_ip)
		on_status.call("已复制 IP：%s" % first_ip if DisplayServer.clipboard_get() == first_ip else "复制失败", false)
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
		var first_ip: String = str(on_refresh_ip.call())
		if first_ip.is_empty():
			on_status.call(ip_label.tooltip_text, true)
			return
		var invite: String = build_invite_text(first_ip, options)
		DisplayServer.clipboard_set(invite)
		invite_btn.text = "已复制邀请 ✓" if DisplayServer.clipboard_get() == invite else "复制失败"
		invite_timer.start(1.6)
	)
	ipmg.add_child(ipr)
	vb.add_child(ip_card)
	return ip_label

static func build_invite_text(first_ip: String, options: MenuMatchOptions) -> String:
	var stage: Dictionary = StageCatalog.get_stage(GameState.selected_stage_id)
	var format_btn: Button = options.lan_fmt_btns[GameState.match_format]
	var domain_txt: String = "封闭结界" if options.get_domain_barrier_mode() == 0 else "开放领域"
	var scale_txt: String = "标准 1×" if options.get_arena_scale_mode() == 0 else "超大 4.5×"
	return "AI拟人乱斗 %s · 房间 %s · %s · %s · %s · IP: %s:%d（复制整段口令发给同学，对方在局域网联机点「粘贴识别」或粘贴进直连框即可加入）" % [
		GameState.APP_VERSION, stage["name"], format_btn.text, domain_txt, scale_txt, first_ip, GameState.DEFAULT_PORT,
	]

static func build_manual_join(vb: VBoxContainer, compact: bool, on_submit: Callable, on_paste: Callable) -> LineEdit:
	# 手动直连
	var manual := Button.new()
	manual.text = "＋  手动直连加入"
	manual.toggle_mode = true
	manual.add_theme_font_size_override("font_size", 13)
	vb.add_child(manual)
	var join_row := HBoxContainer.new()
	join_row.hide()
	var ip_input := LineEdit.new()
	manual.toggled.connect(func(open: bool):
		manual.text = "－  收起手动直连" if open else "＋  手动直连加入"
		join_row.visible = open
		if open:
			ip_input.grab_focus()
	)
	join_row.add_theme_constant_override("separation", 6 if compact else 10)
	ip_input.placeholder_text = "房主 IP / 邀请口令（如 192.168.1.25）"
	ip_input.custom_minimum_size = Vector2(0, 36 if compact else 40)
	ip_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var recent_ip: String = NetworkManager.load_recent_ip()
	if NetworkManager.valid_room_endpoint(recent_ip, GameState.DEFAULT_PORT):
		ip_input.text = recent_ip
	ip_input.text_submitted.connect(func(_submitted: String):
		on_submit.call()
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
		on_paste.call()
	)
	var b_join := Button.new()
	b_join.text = "直连加入"
	b_join.custom_minimum_size = Vector2(112 if compact else 126, 36 if compact else 40)
	MenuStyle.style_button(b_join, Color(0.10, 0.16, 0.30, 0.92), Color(0.16, 0.24, 0.44, 1.0), Color(0.45, 0.72, 1.0, 0.68), Color(0.72, 0.90, 1.0, 1.0), 8)
	b_join.pressed.connect(func():
		AudioManager.play("ui_click")
		on_submit.call()
	)
	join_row.add_child(ip_input)
	join_row.add_child(b_paste)
	join_row.add_child(b_join)
	vb.add_child(join_row)
	return ip_input

static func collect_lan_ips() -> Array[String]:
	var ips: Array[String] = []
	for ip in GameState.get_lan_ips():
		if not ip.begins_with("127.") and NetworkManager.valid_room_endpoint(ip, GameState.DEFAULT_PORT) and not ips.has(ip):
			ips.append(ip)
	return ips

static func format_ip_label(ip_label: Label, ips: Array[String]) -> String:
	if ips.is_empty():
		ip_label.text = "无 IP，请连接同一 Wi-Fi"
		ip_label.tooltip_text = "请确认双方已连同一 Wi-Fi 或热点，切换网络后点「刷新房间」。"
		return ""
	ip_label.text = "IP：%s:%d" % [ips[0], GameState.DEFAULT_PORT]
	if ips.size() > 1:
		ip_label.text += "（另有 %d 个）" % (ips.size() - 1)
	ip_label.tooltip_text = "本机 IP：%s   端口：%d" % [", ".join(ips), GameState.DEFAULT_PORT]
	return ips[0]

static func parse_endpoint(raw_text: String, port: int = GameState.DEFAULT_PORT) -> Dictionary:
	if raw_text.length() > NetworkManager.INVITE_TEXT_MAX:
		return {}
	var text: String = raw_text.strip_edges()
	if NetworkManager.valid_room_endpoint(text, port):
		return {"ip": text, "port": port}
	var ep: Dictionary = NetworkManager.parse_invite_endpoint(text)
	if not bool(ep.get("ok", false)):
		return {}
	var ip: String = str(ep["ip"])
	var ep_port: int = int(ep["port"])
	# 整段口令交给网络层提取。手输 IP:端口则要求完整匹配，避免把第二个冒号或尾缀吞掉。
	if text.begins_with(ip):
		var tail: String = text.substr(ip.length()).strip_edges()
		if tail.begins_with(":") or tail.begins_with("："):
			var digits: String = tail.substr(1).strip_edges()
			if digits.length() > 5 or not digits.is_valid_int() or digits.to_int() != ep_port:
				return {}
		elif not tail.is_empty() and not text.substr(ip.length(), 1).strip_edges().is_empty():
			return {}
	var target_port: int = ep_port if port == GameState.DEFAULT_PORT else port
	if not NetworkManager.valid_room_endpoint(ip, target_port):
		return {}
	return {"ip": ip, "port": target_port}

static func display_endpoint(ip: String, port: int) -> String:
	return ip if port == NetworkManager.DEFAULT_PORT else "%s:%d" % [ip, port]

static func apply_invite_candidate(ip_input: LineEdit, raw_text: String, source_tip: String, on_status: Callable) -> bool:
	if not is_instance_valid(ip_input):
		return false
	if raw_text.length() <= NetworkManager.INVITE_TEXT_MAX and raw_text.strip_edges().is_empty():
		on_status.call("%s是空的，请先复制房主的 IP 或整段邀请口令。" % source_tip, true)
		return false
	var ep: Dictionary = parse_endpoint(raw_text)
	if ep.is_empty():
		on_status.call("未从%s识别出有效的房主地址。请复制 IPv4 地址或完整邀请口令，原输入已保留。" % source_tip, true)
		return false
	ip_input.text = display_endpoint(str(ep["ip"]), int(ep["port"]))
	on_status.call("已识别房主 %s，点「直连加入」即可。" % ip_input.text, false)
	return true

static func paste_invite_endpoint(ip_input: LineEdit, on_status: Callable) -> void:
	if ip_input == null:
		return
	if DisplayServer.get_name() == "headless" or not DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		on_status.call("当前环境不支持读取剪贴板，请手动按 Ctrl+V 把口令粘贴进输入框。", true)
		return
	apply_invite_candidate(ip_input, DisplayServer.clipboard_get(), "剪贴板", on_status)
