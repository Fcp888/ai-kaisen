extends RefCounted
## 联机大厅四槽位卡片构建、状态推算与差异刷新。

const MenuStyle = preload("res://scripts/ui/menu/MenuStyle.gd")
const MenuRosterPage = preload("res://scripts/ui/menu/MenuRosterPage.gd")

const CLOSED_INK := Color("#FFD484")
const OPEN_INK := Color("#65EBC8")

static func domain_badge_text(mode: int) -> String:
	var title: String = "开放" if mode == GameState.DomainBarrierMode.OPEN else "封闭"
	return "%s %.1fm" % [title, GameState.get_domain_radius(mode)]

static func set_badge(badge: Label, caption: String, ink: Color, enclosed: bool = false) -> void:
	if badge.text == caption:
		return
	badge.text = caption
	var frame := MenuStyle.style_box(Color(ink.darkened(0.80), 0.96), Color(ink, 0.62), 1, 4 if enclosed else 16)
	frame.content_margin_left = 4
	frame.content_margin_right = 4
	badge.add_theme_stylebox_override("normal", frame)
	badge.add_theme_color_override("font_color", ink)

static func tint_action(button: Button, caption: String, ink: Color) -> void:
	if button.text == caption and button.get_theme_color("font_color") == ink:
		return
	button.text = caption
	button.add_theme_color_override("font_color", ink)
	MenuStyle.style_button(button, ink.darkened(0.83), ink.darkened(0.68), Color(ink, 0.50), ink, 7)

static func make_slot_mini_btn(txt: String, tip: String, cb: Callable) -> Button:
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

static func build_slot_card(slot_idx: int, compact: bool, on_refresh: Callable) -> Dictionary:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_theme_stylebox_override("panel", MenuStyle.style_box(Color(0.08, 0.11, 0.20, 0.94), Color(0.32, 0.40, 0.56, 0.45), 1, 6))

	var mg := MarginContainer.new()
	mg.add_theme_constant_override("margin_left", 5)
	mg.add_theme_constant_override("margin_right", 6)
	mg.add_theme_constant_override("margin_top", 1 if compact else 3)
	mg.add_theme_constant_override("margin_bottom", 1 if compact else 3)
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
	var s_fixed: int = slot_idx
	var b_char := make_slot_mini_btn("换角", "点击为该 AI 单独切换出战角色", func():
		AudioManager.play("ui_click", -3.0)
		# 从屏幕上实际展示的补位角色开始轮换，避免第一次点击仍是原人选。
		var cur_c: String = str(card.get_meta("character_id", "whale"))
		var idx: int = GameState.CHAR_ORDER.find(cur_c)
		var next_c: String = GameState.CHAR_ORDER[(idx + 1) % GameState.CHAR_ORDER.size()]
		NetworkManager.host_set_ai_slot_char(s_fixed, next_c)
		on_refresh.call()
	)
	var b_diff := make_slot_mini_btn("标准", "点击为该 AI 单独循环切换难度（新手→标准→困难→炼狱→宗师→魔王→镜影）", func():
		AudioManager.play("ui_click", -3.0)
		var next_d: int = (GameState.get_slot_ai_difficulty(s_fixed) + 1) % (GameState.AI_DIFFICULTY_MAX + 1)
		NetworkManager.host_set_ai_slot_difficulty(s_fixed, next_d)
		on_refresh.call()
	)
	var b_bar := make_slot_mini_btn("封闭", "点击为该 AI 单独切换封闭结界 / 开放领域", func():
		AudioManager.play("ui_click", -3.0)
		var cur_b: int = GameState.get_slot_domain_barrier(s_fixed)
		var next_b: int = GameState.DomainBarrierMode.OPEN if cur_b == GameState.DomainBarrierMode.CLOSED else GameState.DomainBarrierMode.CLOSED
		NetworkManager.host_set_ai_slot_barrier(s_fixed, next_b)
		on_refresh.call()
	)
	ai_bar.add_child(b_char)
	ai_bar.add_child(b_diff)
	ai_bar.add_child(b_bar)
	vb.add_child(ai_bar)

	return {
		"card": card,
		"bar": bar,
		"head": head,
		"owner": owner_l,
		"char": char_l,
		"meta": meta_l,
		"tier": tier,
		"ai_bar": ai_bar,
		"ai_char_btn": b_char,
		"ai_diff_btn": b_diff,
		"ai_barrier_btn": b_bar,
	}

static func compute_slot_states(fmt: int, peers: Dictionary, local_id: int) -> Array[Dictionary]:
	var states: Array[Dictionary] = []
	var expected: int = 2 if fmt == GameState.MatchFormat.DUEL_1V1 else 4
	var in_room: bool = not peers.is_empty()

	var slot_to_peer: Dictionary = {}
	for k in peers.keys():
		var e: Dictionary = peers[k]
		var s_idx: int = int(e.get("slot", -1))
		if s_idx >= 0 and s_idx < 4:
			slot_to_peer[s_idx] = int(k)

	# 与 NetworkManager.host_start_match() 一致的 AI 补位去重角色分配
	var remaining: Array = GameState.CHAR_ORDER.duplicate()
	for k2 in peers.keys():
		var used_c: String = str(peers[k2].get("char", ""))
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
		var team_txt: String = "单挑"
		var team_col: Color = Color(1.0, 0.88, 0.50)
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
		var owner_txt: String = "AI 补位"
		var owner_col: Color = Color(0.66, 0.73, 0.84)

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
				var ec: String = str(peers[pid].get("char", ""))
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

static func refresh_slot_owner(s: int, st: Dictionary, old: Dictionary, slot_pings: Array[int], label: Label) -> void:
	var pid: int = int(st["peer_id"])
	var ping_ms: int = 0
	if NetworkManager.is_hosting and s != 0 and pid > 1:
		ping_ms = int(NetworkManager.peer_pings.get(pid, 0))
	elif not NetworkManager.is_hosting and NetworkManager.is_client_connected and pid == 1:
		ping_ms = NetworkManager.current_ping_ms
	if slot_pings[s] == ping_ms and st["owner"] == old.get("owner") and st["owner_col"] == old.get("owner_col"):
		return
	slot_pings[s] = ping_ms
	label.text = str(st["owner"]) + (" · %dms" % ping_ms if ping_ms > 0 else "")
	var ink: Color = HUD.get_ping_quality_color(ping_ms) if ping_ms > 0 else st["owner_col"]
	if label.get_theme_color("font_color") != ink:
		label.add_theme_color_override("font_color", ink)

static func refresh_slot_card(s: int, fmt: int, st: Dictionary, old: Dictionary, slot_pings: Array[int], widgets: Dictionary) -> void:
	var card: PanelContainer = widgets["card"]
	var bar: ColorRect = widgets["bar"]
	var head: Label = widgets["head"]
	var owner_l: Label = widgets["owner"]
	var char_l: Label = widgets["char"]
	var meta_l: Label = widgets["meta"]
	var tier: Label = widgets["tier"]
	var diff_btn: Button = widgets["diff_btn"]
	var barrier_btn: Button = widgets["barrier_btn"]
	var active: bool = bool(st["active"])
	var team_col: Color = st["team_col"]
	var ai_slot: bool = bool(st["is_ai"])
	tier.visible = ai_slot
	meta_l.visible = active

	if not active:
		if not old.is_empty() and not bool(old.get("active", false)):
			return
		slot_pings[s] = -1
		card.remove_meta("character_id")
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
		return

	if not bool(old.get("active", false)) or old.get("team") != st["team"]:
		var bg_col: Color = Color(0.08, 0.11, 0.20, 0.94)
		if fmt == GameState.MatchFormat.TEAM_2V2:
			bg_col = Color(0.07, 0.13, 0.24, 0.94) if s < 2 else Color(0.19, 0.07, 0.11, 0.94)
		card.add_theme_stylebox_override("panel", MenuStyle.style_box(bg_col, Color(team_col.r, team_col.g, team_col.b, 0.48), 1, 6))
		if fmt == GameState.MatchFormat.DUEL_1V1:
			head.text = "P%d" % (s + 1)
		else:
			head.text = "P%d · %s" % [s + 1, str(st["team"])]
		head.add_theme_color_override("font_color", team_col)
	if st["char_id"] != old.get("char_id"):
		var cid: String = str(st["char_id"])
		card.set_meta("character_id", cid)
		var info: Dictionary = GameState.get_char(cid)
		var acc: Color = info["accent"]
		bar.color = acc
		char_l.text = str(info["short"])
		char_l.add_theme_color_override("font_color", acc.lightened(0.12))

	var b_mode: int = int(st.get("barrier", GameState.DomainBarrierMode.CLOSED))
	var b_txt: String = "开放" if b_mode == GameState.DomainBarrierMode.OPEN else "封闭"
	var closed: bool = b_mode == GameState.DomainBarrierMode.CLOSED
	var b_col: Color = CLOSED_INK if closed else OPEN_INK
	set_badge(meta_l, domain_badge_text(b_mode), b_col, closed)
	if ai_slot:
		var level: int = int(st["ai_diff"])
		var ink: Color = MenuRosterPage.difficulty_color(level)
		var d_name: String = GameState.get_ai_difficulty_name(level)
		set_badge(tier, "%d · %s" % [level + 1, d_name], ink)
		tint_action(diff_btn, d_name, ink)
		tint_action(barrier_btn, b_txt, b_col)
		barrier_btn.tooltip_text = "%s · 点击切换为%s" % [
			meta_l.text, domain_badge_text(GameState.DomainBarrierMode.OPEN if closed else GameState.DomainBarrierMode.CLOSED)
		]
	else:
		tier.text = ""
