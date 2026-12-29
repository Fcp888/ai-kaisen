extends RefCounted
## 战绩弹窗每次打开时同步读取并构建，关闭后立即释放入口引用。

signal reopen_requested
signal launch_requested

const MenuStyle = preload("res://scripts/ui/menu/MenuStyle.gd")
const HistoryStore = preload("res://scripts/autoload/MatchHistory.gd")

var history_overlay: ColorRect
var history_btn: Button
var history_close: Button

func close_history() -> void:
	if not is_instance_valid(history_overlay):
		return
	AudioManager.play("ui_click", -1.5)
	history_overlay.hide()
	history_overlay.queue_free()
	history_overlay = null
	history_close = null
	if is_instance_valid(history_btn) and history_btn.is_visible_in_tree():
		history_btn.grab_focus()

func open_history(ui_root: Control, fit_card: Callable) -> void:
	AudioManager.play("ui_click", -1.5)
	history_overlay = ColorRect.new()
	history_overlay.name = "HistoryOverlay"
	history_overlay.color = Color("#030611cc")
	history_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui_root.add_child(history_overlay)
	history_overlay.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			close_history()
	)
	var card: PanelContainer = MenuStyle.modal_card(history_overlay, fit_card)
	var available := ui_root.size - Vector2(48, 44)
	card.custom_minimum_size = available.clamp(Vector2.ZERO, Vector2(960, 648))
	var frame := MenuStyle.style_box(Color("#101420"), Color("#ac8549"), 1, 16)
	frame.set_content_margin_all(18)
	card.add_theme_stylebox_override("panel", frame)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	card.add_child(body)
	var gold := Color("#ffdb83")
	var muted := Color("#adb7ca")
	var stats: Dictionary = HistoryStore.get_career_summary()
	_build_summary(body, stats, gold, muted)
	var pills: Array[Button] = _build_filters(body, available, gold, muted)
	_build_footer(body, stats, pills, gold)

func _build_summary(body: VBoxContainer, stats: Dictionary, gold: Color, muted: Color) -> void:
	var header := HBoxContainer.new()
	body.add_child(header)
	var title := "历史战绩 · 生涯统计"
	if stats.win_streak >= 2:
		title += " · %d连胜" % stats.win_streak
	var s_plus := int(stats.rank_counts.get("S+", 0))
	if s_plus > 0:
		title += " · S+×%d" % s_plus
	MenuStyle.make_label(header, title, 24, gold).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	history_close = MenuStyle.history_button(header, MenuStyle.modal_close_text(), 108, close_history)
	history_close.custom_minimum_size.y = 44 if MenuStyle.is_touch_input_active() else 34
	var summary := HBoxContainer.new()
	summary.add_theme_constant_override("separation", 10)
	body.add_child(summary)
	var titles := ["总场次", "胜场", "胜率", "最高连击", "单局最高伤害"]
	var values := [str(stats.total), str(stats.wins), "%.1f%%" % stats.win_rate, str(stats.best_combo), "%d" % roundi(stats.best_damage)]
	for i in titles.size():
		var tile := PanelContainer.new()
		tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var style := MenuStyle.style_box(Color("#201f24"), Color("#59482f"), 1, 8)
		style.set_content_margin_all(6)
		tile.add_theme_stylebox_override("panel", style)
		summary.add_child(tile)
		var column := VBoxContainer.new()
		tile.add_child(column)
		MenuStyle.make_label(column, titles[i], 14, muted).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		MenuStyle.make_label(column, values[i], 23, gold).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

func _build_filters(body: VBoxContainer, available: Vector2, gold: Color, muted: Color) -> Array[Button]:
	var entries: Array = HistoryStore.load_entries()
	var filters := HBoxContainer.new()
	filters.add_theme_constant_override("separation", 8)
	body.add_child(filters)
	var hint := MenuStyle.make_label(filters, "", 15, muted)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = clampf(available.y - 300.0, 64.0, 320.0)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.focus_mode = Control.FOCUS_NONE
	body.add_child(scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 6)
	scroll.add_child(rows)
	for entry in entries:
		history_row(rows, entry)
	var empty := MenuStyle.make_label(rows, "暂无战绩", 18, muted)
	empty.custom_minimum_size.y = scroll.custom_minimum_size.y
	empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var group := ButtonGroup.new()
	var pills: Array[Button] = []
	for caption in ["全部", "1v1", "2v2", "4人"]:
		var pill := Button.new()
		pill.text = caption
		pill.custom_minimum_size = Vector2(62, 30)
		pill.toggle_mode = true
		pill.button_group = group
		pill.add_theme_font_size_override("font_size", 14)
		pill.add_theme_color_override("font_pressed_color", gold)
		MenuStyle.style_button(pill, Color("#191d29"), Color("#443421"), Color("#59482f"), gold, 15)
		pill.add_theme_stylebox_override("pressed", MenuStyle.style_box(Color("#504021"), gold, 2, 15))
		pill.add_theme_stylebox_override("hover_pressed", pill.get_theme_stylebox("pressed"))
		var focus := MenuStyle.style_box(Color.TRANSPARENT, gold, 1, 15)
		pill.add_theme_stylebox_override("focus", focus)
		filters.add_child(pill)
		pills.append(pill)
	var refresh: Callable = func(selected: BaseButton) -> void:
		var mode := (selected as Button).text
		var count := 0
		var wins := 0
		var damage := 0.0
		for i in entries.size():
			var tag := str(entries[i].format_label)
			var matches: bool = mode == "全部" or mode == tag or (mode == "4人" and tag == "4P")
			rows.get_child(i).visible = matches and count < 10
			if matches:
				count += 1
				wins += int(entries[i].result == "胜")
				damage += float(entries[i].damage_dealt)
		empty.visible = count == 0
		hint.text = "最近对局  ·  本地保留 20 场  ·  匹配 %d 场 · 展示 %d 场" % [count, mini(count, 10)]
		if count > 0:
			hint.text += " · 筛选胜率 %d%% · 均伤 %d" % [roundi(100.0 * wins / count), roundi(damage / count)]
		scroll.scroll_vertical = 0
		rows.create_tween().tween_property(rows, "modulate:a", 1.0, 0.12).from(0.65)
	group.pressed.connect(refresh)
	var initial: Button = pills[0]
	initial.set_pressed_no_signal(true)
	refresh.call(initial)
	return pills

func _build_footer(body: VBoxContainer, stats: Dictionary, pills: Array[Button], gold: Color) -> void:
	var footer := HBoxContainer.new()
	body.add_child(footer)
	var notice := MenuStyle.make_label(footer, "", 14, gold)
	notice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var copy := MenuStyle.history_button(footer, "复制战绩", 112)
	copy.disabled = DisplayServer.get_name() == "headless" or not DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD)
	var copy_timer := Timer.new()
	copy_timer.one_shot = true
	copy.add_child(copy_timer)
	copy_timer.timeout.connect(func(): copy.text = "复制战绩")
	copy.pressed.connect(func():
		if copy.disabled:
			return
		var summary_text := HistoryStore.format_share_summary()
		DisplayServer.clipboard_set(summary_text)
		copy.text = "已复制 ✓" if DisplayServer.clipboard_get() == summary_text else "复制失败"
		copy_timer.start(1.6)
	)
	var clear := MenuStyle.history_button(footer, "清空战绩", 112, request_clear_history.bind(notice))
	clear.disabled = stats.total == 0
	var controls: Array[Button] = [history_close]
	controls.append_array(pills)
	if not copy.disabled:
		controls.append(copy)
	if not clear.disabled:
		controls.append(clear)
	for i in controls.size():
		var btn: Button = controls[i]
		btn.focus_next = btn.get_path_to(controls[(i + 1) % controls.size()])
		btn.focus_previous = btn.get_path_to(controls[i - 1])
		btn.focus_neighbor_left = btn.focus_previous
		btn.focus_neighbor_right = btn.focus_next
		btn.focus_neighbor_top = btn.focus_previous
		btn.focus_neighbor_bottom = btn.focus_next
	history_close.grab_focus()

func request_clear_history(notice: Label) -> void:
	if notice.text.is_empty():
		notice.text = "再次点击「清空战绩」将删除全部记录和生涯统计。"
		return
	if HistoryStore.clear_history() != OK:
		notice.text = "清空失败，请检查本地存储后重试。"
		return
	close_history()
	reopen_requested.emit()

func history_row(rows: Control, entry: Dictionary) -> void:
	var tint: Color = {"胜": Color("#81e4bc"), "负": Color("#ff958d"), "平": Color("#ffdb83")}[entry.result]
	var panel := PanelContainer.new()
	var style := MenuStyle.style_box(Color("#192032"), tint, 0, 6, 3)
	style.set_content_margin_all(10)
	panel.add_theme_stylebox_override("panel", style)
	rows.add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	panel.add_child(row)
	var ink := Color("#e8edf8")
	var muted := Color("#abb9d0")
	var result_col := VBoxContainer.new()
	result_col.add_theme_constant_override("separation", 2)
	result_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(result_col)
	var result_label := MenuStyle.make_label(result_col, entry.result, 18, tint)
	result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_add_rank_badge(result_col, entry)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)
	var duel := MenuStyle.make_label(info, "%s   VS   %s" % [entry.player_char, entry.enemy_char], 16, ink)
	var raw_rule_tag: Variant = entry.get("rule_tag", "")
	var rule_tag: String = raw_rule_tag.strip_edges() if raw_rule_tag is String else ""
	var stage_part := str(entry.get("stage_name", ""))
	if not rule_tag.is_empty():
		stage_part += " [%s]" % rule_tag
	var detail_text := "%s  ·  %s  ·  %s  ·  %s" % [
		str(entry.get("time_str", "")), stage_part, str(entry.get("format_label", "")), str(entry.get("diff_name", ""))
	]
	var detail := MenuStyle.make_label(info, detail_text, 13, muted)
	duel.tooltip_text = duel.text
	detail.tooltip_text = detail_text
	for label in [duel, detail]:
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.clip_text = true
		label.max_lines_visible = 1
	var stats_col := VBoxContainer.new()
	stats_col.add_theme_constant_override("separation", 0)
	stats_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(stats_col)
	var seconds := int(entry.get("duration_sec", 0))
	MenuStyle.make_label(stats_col, "%02d:%02d  ·  连击 %d" % [floori(seconds / 60.0), seconds % 60, int(entry.get("max_combo", 0))], 13, ink)
	MenuStyle.make_label(stats_col, "伤害 %d  ·  领域 %d" % [roundi(float(entry.get("damage_dealt", 0.0))), int(entry.get("domains", 0))], 13, ink)

	var practice := MenuStyle.history_button(row, "练招", 56, train_from_history.bind(entry), 22)
	practice.custom_minimum_size.y = 30
	practice.size_flags_vertical = Control.SIZE_SHRINK_CENTER

func _add_rank_badge(result_col: VBoxContainer, entry: Dictionary) -> void:
	var raw_rank: Variant = entry.get("rank", "")
	var rank: String = raw_rank if raw_rank is String else ""
	var rank_colors := {
		"S+": Color("#FFD15C"),
		"S": Color("#F2A93B"),
		"A": Color("#4FE6F2"),
		"B": Color("#A7C4E4"),
	}
	if rank_colors.has(rank):
		var rank_col: Color = rank_colors[rank]
		var badge := PanelContainer.new()
		badge.name = "RankBadge"
		badge.custom_minimum_size = Vector2(38, 26)
		badge.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.tooltip_text = "本场评级 " + rank
		badge.set_meta("rank", rank)
		var badge_style := MenuStyle.style_box(Color("#192032").lerp(rank_col, 0.16), rank_col, 1, 6)
		badge_style.content_margin_left = 6.0
		badge_style.content_margin_right = 6.0
		badge_style.content_margin_top = 1.0
		badge_style.content_margin_bottom = 1.0
		badge.add_theme_stylebox_override("panel", badge_style)
		result_col.add_child(badge)
		var badge_label := Label.new()
		badge_label.name = "RankBadgeLabel"
		badge_label.text = rank
		badge_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		badge_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		badge_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge_label.add_theme_font_size_override("font_size", 14)
		badge_label.add_theme_color_override("font_color", rank_col)
		badge.add_child(badge_label)

static func history_char_id(names: String, fallback: String) -> String:
	# 多人战绩用顿号分隔，单挑训练取首个可识别的对手。
	for display_name in names.split("、", false):
		for cid in GameState.CHAR_ORDER:
			var info := GameState.get_char(cid)
			if display_name.strip_edges() in [cid, info.name, info.short]:
				return cid
	return fallback

func train_from_history(entry: Dictionary) -> void:
	close_history()
	NetworkManager.close_connection()
	GameState.mode = GameState.GameMode.TRAINING
	GameState.match_format = GameState.MatchFormat.DUEL_1V1
	GameState.local_char_id = history_char_id(entry.player_char, "whale")
	GameState.remote_char_id = history_char_id(entry.enemy_char, "chatgpt")
	var stages: Array[String] = GameState.get_stage_order()
	GameState.selected_stage_id = stages[0]
	for sid in stages:
		if entry.stage_name in [sid, GameState.STAGE_META[sid].name]:
			GameState.selected_stage_id = sid
			break
	GameState.set_best_of(1)
	GameState.reset_round_scores()
	launch_requested.emit()
