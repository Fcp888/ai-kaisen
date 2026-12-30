extends PanelContainer
## 结算卡布局与战绩展示。遮罩、输入和 Tween 仍由 HUD 统一收尾。

const HudStyle = preload("res://scripts/ui/hud/HudStyle.gd")
const HudMeters = preload("res://scripts/ui/hud/HudMeters.gd")
const RankStamp = preload("res://scripts/ui/hud/RankStamp.gd")
const HistoryStore = preload("res://scripts/autoload/MatchHistory.gd")

var title_label: Label
var subtitle_label: Label
var quote_label: Label
var mvp_label: Label
var rank_stamp: RankStamp
var stats_row: HBoxContainer
var rematch_button: Button
var lobby_button: Button
var _panel_style: StyleBoxFlat
var _cached_outcome := ""

func _init() -> void:
	set_anchors_preset(Control.PRESET_CENTER)
	offset_left = -280
	offset_right = 280
	offset_top = -155
	offset_bottom = 155
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	_panel_style = HudStyle.frame(Color(0.036, 0.052, 0.112, 0.95), Color(0.45, 0.82, 1.0, 0.92), 2, 16, 22, 16)
	_panel_style.shadow_color = Color(0.0, 0.0, 0.0, 0.65)
	_panel_style.shadow_size = 12
	add_theme_stylebox_override("panel", _panel_style)
	visible = false

func build(values: Array[Label]) -> void:
	var rv := VBoxContainer.new()
	rv.alignment = BoxContainer.ALIGNMENT_CENTER
	rv.add_theme_constant_override("separation", 10)
	title_label = HudStyle.centered_label(44)
	title_label.add_theme_color_override("font_color", Color("#FFF0B8"))
	title_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.92))
	title_label.add_theme_constant_override("outline_size", 5)
	title_label.resized.connect(func(): title_label.pivot_offset = title_label.size * 0.5)
	subtitle_label = HudStyle.centered_label(20)
	subtitle_label.add_theme_color_override("font_color", Color("#D8ECFF"))
	subtitle_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.85))
	subtitle_label.add_theme_constant_override("outline_size", 2)
	quote_label = HudStyle.centered_label(16)
	quote_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	quote_label.custom_minimum_size.x = 460
	quote_label.add_theme_color_override("font_color", Color("#e5cb94"))
	var italic := FontVariation.new()
	italic.base_font = subtitle_label.get_theme_font("font")
	italic.variation_transform = Transform2D(Vector2.RIGHT, Vector2(-0.16, 1), Vector2.ZERO)
	quote_label.add_theme_font_override("font", italic)
	quote_label.hide()
	mvp_label = Label.new()
	mvp_label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	mvp_label.add_theme_font_size_override("font_size", 15)
	mvp_label.add_theme_color_override("font_color", Color("#ffe39c"))
	var badge := HudStyle.frame(Color("#2e2314ee"), Color("#c99c4a"), 1, 14, 16, 4)
	badge.shadow_color = Color(0.0, 0.0, 0.0, 0.35)
	badge.shadow_size = 3
	mvp_label.add_theme_stylebox_override("normal", badge)
	mvp_label.hide()
	rank_stamp = RankStamp.new()
	rank_stamp.hide()
	rank_stamp.resized.connect(func(): rank_stamp.pivot_offset = rank_stamp.size * 0.5)
	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 18)
	_build_stats(values)
	_build_buttons(btn_row)
	rv.add_child(title_label)
	rv.add_child(subtitle_label)
	rv.add_child(quote_label)
	rv.add_child(mvp_label)
	rv.add_child(rank_stamp)
	rv.add_child(stats_row)
	rv.add_child(btn_row)
	add_child(rv)

## 按胜负平切换结算卡氛围边色与标题色调，仅在结果类型变化时覆写主题。
func apply_outcome_theme(title: String, sub: String) -> void:
	var s := sub.strip_edges().to_lower()
	var t := title.strip_edges().to_lower()
	var is_draw := s.contains("平") or s.contains("draw") or t.contains("平") or t.contains("draw")
	var is_loss := (not is_draw) and (
		s.contains("败") or s.contains("负") or s.contains("输")
		or s.contains("lose") or s.contains("loss") or s.contains("defeat") or s.contains("fail")
		or t.contains("败") or t.contains("负") or t.contains("lose") or t.contains("defeat")
	)
	var kind := "draw" if is_draw else ("loss" if is_loss else "win")
	if _cached_outcome == kind:
		return
	_cached_outcome = kind
	if kind == "win":
		_panel_style.border_color = Color("#F5C85B")
		title_label.add_theme_color_override("font_color", Color("#FFF0B8"))
	elif kind == "loss":
		_panel_style.border_color = Color("#E05A6D")
		title_label.add_theme_color_override("font_color", Color("#FFD0D8"))
	else:
		_panel_style.border_color = Color("#58D8F5")
		title_label.add_theme_color_override("font_color", Color("#DCF6FF"))

func _build_stats(values: Array[Label]) -> void:
	stats_row = HBoxContainer.new()
	stats_row.alignment = BoxContainer.ALIGNMENT_CENTER
	stats_row.add_theme_constant_override("separation", 10)
	for caption in ["本局用时", "最大连击", "累计伤害", "领域展开"]:
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(118, 56)
		card.add_theme_stylebox_override("panel", HudStyle.frame(Color(0.055, 0.085, 0.165, 0.80), Color(0.42, 0.66, 0.90, 0.30), 1, 8, 8, 6))
		var column := VBoxContainer.new()
		column.alignment = BoxContainer.ALIGNMENT_CENTER
		column.add_theme_constant_override("separation", 2)
		var heading := Label.new()
		heading.text = caption
		heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		heading.add_theme_font_size_override("font_size", 12)
		heading.add_theme_color_override("font_color", Color("#9ec8e8"))
		var value := HudStyle.centered_label(22)
		value.add_theme_color_override("font_color", Color("#ffe4a6"))
		value.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.80))
		value.add_theme_constant_override("outline_size", 2)
		column.add_child(heading)
		column.add_child(value)
		card.add_child(column)
		stats_row.add_child(card)
		values.append(value)

func _build_buttons(btn_row: HBoxContainer) -> void:
	rematch_button = HudStyle.action_button("再来一局")
	rematch_button.add_theme_stylebox_override("normal", HudStyle.frame(Color("#2a2212ee"), Color("#e8bc5c"), 2, 8, 12, 6))
	rematch_button.add_theme_stylebox_override("hover", HudStyle.frame(Color("#473718f5"), Color("#ffe083"), 2, 8, 12, 6))
	rematch_button.add_theme_stylebox_override("pressed", HudStyle.frame(Color("#5c441af5"), Color("#fff0b0"), 2, 8, 12, 6))
	rematch_button.add_theme_stylebox_override("disabled", HudStyle.frame(Color("#121722b8"), Color("#4b586e"), 1, 8, 12, 6))
	rematch_button.add_theme_color_override("font_disabled_color", Color("#7e8ea6"))
	lobby_button = HudStyle.action_button("返回大厅")
	lobby_button.add_theme_color_override("font_color", Color("#c8ecff"))
	lobby_button.add_theme_stylebox_override("normal", HudStyle.frame(Color("#0f1c30ec"), Color("#4c86ad"), 1, 8, 12, 6))
	lobby_button.add_theme_stylebox_override("hover", HudStyle.frame(Color("#18304ff5"), Color("#78d4ff"), 1, 8, 12, 6))
	lobby_button.add_theme_stylebox_override("pressed", HudStyle.frame(Color("#22426bf5"), Color("#aeeaff"), 1, 8, 12, 6))
	for button: Button in [rematch_button, lobby_button]:
		button.custom_minimum_size = Vector2(172, 46)
		button.add_theme_font_size_override("font_size", 18)
		button.focus_mode = Control.FOCUS_ALL
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		btn_row.add_child(button)

static func winner_id(title: String, stats: Dictionary, all_fighters: Array[FighterController]) -> String:
	if title in ["平局", "DRAW", "对手已断开连接"]:
		return ""
	if stats.has("winner_char_id"):
		return str(stats["winner_char_id"])
	# ArenaMain 取原始出场顺序的首名存活者，HUD 的列表已将本机玩家提前。
	var winner: FighterController
	for fighter in all_fighters:
		if not is_instance_valid(fighter) or fighter.is_dead:
			continue
		if winner and not GameState.are_allies(winner.team_id, fighter.team_id, GameState.match_format):
			return ""
		if not winner or fighter.fighter_slot < winner.fighter_slot:
			winner = fighter
	return winner.char_id if winner else ""

static func update_mvp(label: Label, stats: Dictionary, all_fighters: Array[FighterController]) -> void:
	label.hide()
	if all_fighters.size() <= 2 and not stats.has("mvp_name"):
		return
	var supplied := str(stats.get("mvp_name", "")).strip_edges()
	var best: FighterController
	for fighter in all_fighters:
		if not is_instance_valid(fighter):
			continue
		if not supplied.is_empty() and supplied != GameState.get_char(fighter.char_id)["name"]:
			continue
		if not best or fighter.total_damage_dealt > best.total_damage_dealt or (
			fighter.total_damage_dealt == best.total_damage_dealt and fighter.max_combo_reached > best.max_combo_reached):
			best = fighter
	if supplied.is_empty():
		if not best or all_fighters.size() <= 2:
			return
		supplied = GameState.get_char(best.char_id)["name"]
	var damage := str(roundi(best.total_damage_dealt)) if best else "—"
	var combo := str(best.max_combo_reached) if best else "—"
	if stats.has("mvp_name"):
		damage = str(stats.get("mvp_damage", damage))
		combo = str(stats.get("mvp_combo", combo))
	label.text = "MVP · %s（伤害 %s / 连击 %s）" % [supplied, damage, combo]
	label.show()

static func fill_stats(values: Array[Label], stats: Dictionary, elapsed: float, peak_combo: int, estimate: String, domain_count: int) -> void:
	var seconds := int(stats.get("match_time", stats.get("duration", elapsed)))
	values[0].text = "%02d:%02d" % [seconds / 60, seconds % 60]
	values[1].text = str(stats.get("max_combo", peak_combo))
	var raw_dmg: Variant = stats.get("damage_dealt", stats.get("total_damage", estimate))
	values[2].text = str(roundi(float(raw_dmg))) if typeof(raw_dmg) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(raw_dmg)) else str(raw_dmg)
	values[2].tooltip_text = "按对手累计掉血估算，含环境伤害" if values[2].text.begins_with("≈") else ""
	values[3].text = str(stats.get("domain_count", stats.get("domain_casts", domain_count)))

static func parse_stat_number(raw: String) -> float:
	var cleaned := raw.strip_edges().replace("≈", "").replace(",", "").replace("%", "").replace("—", "").replace("-", "")
	if cleaned.is_empty():
		return 0.0
	return maxf(cleaned.to_float(), 0.0)

## 综合战绩评级（委托 MatchHistory 单源公式，与战绩历史 100% 同口径）。
static func compute_rank(title: String, sub: String, combo: int, damage: float, domains: int, local_fighter: FighterController) -> String:
	var s := sub.strip_edges().to_lower()
	var t := title.strip_edges().to_lower()
	var is_draw := s.contains("平") or s.contains("draw") or t.contains("平") or t.contains("draw")
	var is_loss := (not is_draw) and (
		s.contains("败") or s.contains("负") or s.contains("输")
		or s.contains("lose") or s.contains("loss") or s.contains("defeat") or s.contains("fail")
		or t.contains("败") or t.contains("负") or t.contains("lose") or t.contains("defeat")
	)
	var has_hp := false
	var hp_ratio := 0.0
	if is_instance_valid(local_fighter) and local_fighter.max_hp > 0.0:
		has_hp = true
		hp_ratio = HudMeters.meter_value(local_fighter.hp, local_fighter.max_hp) / HudMeters.meter_max(local_fighter.max_hp)
	var outcome := "平" if is_draw else ("负" if is_loss else "胜")
	return HistoryStore.compute_result_rank(outcome, has_hp, hp_ratio, combo, damage, domains)
