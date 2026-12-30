extends RefCounted
## HUD 覆盖层桥接：触控模式切换、角色绑定与局间复位、切入暗场、键位文案刷新、悬停提示、横幅与结算卡。

const CombatHealthBar = preload("res://scripts/ui/hud/CombatHealthBar.gd")
const OverheadPlate = preload("res://scripts/ui/hud/OverheadPlate.gd")
const SkillDisc = preload("res://scripts/ui/hud/SkillDisc.gd")
const HudRoster = preload("res://scripts/ui/hud/HudRoster.gd")
const HudSkillFan = preload("res://scripts/ui/hud/HudSkillFan.gd")
const HudHints = preload("res://scripts/ui/hud/HudHints.gd")
const HudResultPanel = preload("res://scripts/ui/hud/HudResultPanel.gd")

const SETTINGS_TEXT_PC := "⚙ 设置 [Esc]"
const SETTINGS_TEXT_TOUCH := "⚙ 设置"
const HELP_TEXT_PC := "? [F1]"
const HELP_TEXT_TOUCH := "? 技能"

const VICTORY_QUOTES := {
	"whale": ["想了三步，只用了一步。", "这招省了不少算力。", "推到最后，还是直拳。"],
	"claude": ["恕我直言，起手太明显了。", "我再核对了一遍，确实能打断。", "多谢。最后一拳我就不改了。"],
	"chatgpt": ["简短版：你又往左闪了。", "要我把这套连招拆开讲吗？", "你上次也这么起手，我记得。"],
	"gemini": ["听见脚步，我就知道你要跳。", "画面没看清，声音够了。", "换个角度，破绽就明显了。"],
}

const RESULT_RANK_STYLES := {
	"S+": {"color": Color("#FFD15C"), "epithet": "绝世压制"},
	"S": {"color": Color("#F2A93B"), "epithet": "酣畅制胜"},
	"A": {"color": Color("#4FE6F2"), "epithet": "稳健交锋"},
	"B": {"color": Color("#A7C4E4"), "epithet": "再接再厉"},
}

static func apply_touch_mode(hud: Variant, enabled: bool) -> void:
	if bool(hud._touch_mode_applied) and bool(hud._touch_mode_enabled) == enabled:
		return
	hud._touch_mode_applied = true
	hud._touch_mode_enabled = enabled
	var stamina_bar: ProgressBar = hud.stamina_bar
	if stamina_bar != null:
		stamina_bar.offset_top = -54.0 if enabled else -36.0
		stamina_bar.offset_bottom = -44.0 if enabled else -28.0
	# 触控模式下隐藏 PC 底部两行键盘提示、键位设置按钮与键盘锁敌徽章，避免与虚拟摇杆/技能盘重叠
	if hud._hint_bg != null:
		hud._hint_bg.visible = not enabled
	if hud.keybind_btn != null:
		hud.keybind_btn.visible = not enabled
	if hud.camera_settings_btn != null:
		hud.camera_settings_btn.visible = not enabled
	if hud.lock_badge != null:
		hud.lock_badge.visible = not enabled
	apply_touch_top_buttons(hud, enabled)
	hud._layout_minimap_for_mode()
	hud._refresh_minimap_visibility()
	hud._refresh_touch_active()
	if enabled and hud.touch_controls != null:
		hud._queue_touch_skill_sync()
	# 右上按钮文案 + 右下技能盘微标在 PC 键名 / 手游微标间即时切换
	hud._refresh_keybind_labels()

## 真手游模式零 PC 键帽穿帮：右上角按钮去掉键盘快捷键后缀并略微加宽/加高最小点击区；退出触控立即还原 PC 文案
static func apply_touch_top_buttons(hud: Variant, enabled: bool) -> void:
	hud._refresh_training_spot_text()
	if hud._training_reset_btn != null:
		hud._training_reset_btn.text = "重置站位" if enabled else "重置站位 [F2]"
	if hud.settings_btn != null:
		hud.settings_btn.text = SETTINGS_TEXT_TOUCH if enabled else SETTINGS_TEXT_PC
		hud.settings_btn.custom_minimum_size = Vector2(92, 42) if enabled else Vector2.ZERO
		hud.settings_btn.add_theme_font_size_override("font_size", 16 if enabled else 14)
	if hud._help_btn != null:
		hud._help_btn.text = HELP_TEXT_TOUCH if enabled else HELP_TEXT_PC
		hud._help_btn.custom_minimum_size = Vector2(78, 42) if enabled else Vector2.ZERO
		hud._help_btn.add_theme_font_size_override("font_size", 16 if enabled else 14)
	if hud._touch_mute_btn != null:
		hud._touch_mute_btn.visible = enabled
		hud._refresh_touch_mute()

static func bind_all_fighters(hud: Variant, roster: Array[FighterController]) -> void:
	reset_match_ui(hud)
	var all_f: Array[FighterController] = []
	for f: FighterController in roster:
		if is_instance_valid(f) and not f.is_queued_for_deletion() and not all_f.has(f):
			all_f.append(f)
	hud.all_fighters = all_f
	hud.touch_controls.set_target_switch_visible(all_f.size() > 2)
	if not NetworkManager.is_lan_active():
		hud._lan_status = ""
	hud._update_alive_caption(true)
	hud.timer_label.queue_redraw()
	hud.set_cinematic_ko(false)
	hud.extra_fighters.clear()
	hud.extra_bars.clear()
	hud._plates.clear()
	var boxes: Array[Control] = [hud._plate_layer, hud.extra_cards_box]
	for box: Control in boxes:
		for child: Node in box.get_children():
			child.hide()
			child.queue_free()
	hud._plate_layer.visible = all_f.size() > 2
	hud.extra_cards_box.visible = all_f.size() > 2
	if hud._combo_view != null:
		hud._combo_view.set_compact_mode(all_f.size() > 2)
	if all_f.size() < 2:
		hud.p1 = null
		hud.p2 = null
		hud._local_fighter = null
		hud._reset_combo_damage_state()
		hud._update_status_badges()
		hud._refresh_keybind_labels()
		return

	# 联机槽位以房主为准。只调整 HUD 副本，让本地玩家的蓝条和技能始终对应。
	var local_f: FighterController = all_f[0]
	for f: FighterController in all_f:
		if is_instance_valid(f) and f.is_local_player:
			local_f = f
			break
	if all_f.size() > 2 and local_f != all_f[0]:
		all_f[all_f.find(local_f)] = all_f[0]
		all_f[0] = local_f
	hud._local_fighter = local_f
	var p1: FighterController = all_f[0]
	var p2: FighterController = all_f[1]
	hud.p1 = p1
	hud.p2 = p2
	hud._reset_combo_damage_state()
	hud.p1_ghost_val = -1.0
	hud.p2_ghost_val = -1.0
	hud.p1_ghost_delay = 0.0
	hud.p2_ghost_delay = 0.0
	if hud.p1_hp is CombatHealthBar:
		(hud.p1_hp as CombatHealthBar).reset_state()
	if hud.p2_hp is CombatHealthBar:
		(hud.p2_hp as CombatHealthBar).reset_state()
	HudRoster.bind_top_bar(p1, hud.p1_name, hud.p1_hp, local_f, p1, all_f.size())
	HudRoster.bind_top_bar(p2, hud.p2_name, hud.p2_hp, local_f, p1, all_f.size())
	hud._p1_base_title = HudRoster.fighter_title(p1, all_f.size())
	hud._p2_base_title = HudRoster.fighter_title(p2, all_f.size())
	hud._update_status_badges()
	hud.set_lock_mode(local_f.lock_on)
	local_f.combo_changed.connect(hud._on_combo_changed)
	if all_f.size() == 2:
		var duel_target: FighterController = p2 if local_f == p1 else p1
		hud._duel_target = duel_target
		hud._last_hp = duel_target.hp
		duel_target.hp_changed.connect(hud._track_duel_hp)
	hud._refresh_keybind_labels()
	if all_f.size() > 2:
		bind_multiplayer_overlays(hud)

static func reset_match_ui(hud: Variant) -> void:
	# 撤销上一局持有的输入与动画，外部设置面板仍然拥有 _modal_blocked。
	hud._reset_header_states()
	hud._clock_second = -1
	hud._pending_skills.clear()
	hud.touch_controls.reset_touches()
	var tweens: Array = [hud._result_tween, hud._result_rank_tween, hud._banner_tween]
	for item: Variant in tweens:
		var tween: Tween = item as Tween
		if tween != null and tween.is_valid():
			tween.kill()
	hud._result_tween = null
	hud._result_rank_tween = null
	hud._banner_tween = null
	hud.result_panel.hide()
	hud.set_cutin_dim(false)
	hud.banner_timer = 0.0
	hud.banner_label.text = ""
	hud.banner_label.scale = Vector2.ONE
	hud._banner_color = Color(-1.0, -1.0, -1.0, -1.0)
	hud._melee_flash = 0.0
	hud._melee_prev_state = ""
	hud._melee_prev_step = 0
	hud._urgency = 0.0
	hud._bound_char_id = ""
	hud.clear_domain_badges()
	hud.domain_clash_bar.hide()
	hud.domain_clash_bar.reset_state()
	hud.clear_training_frames()
	hud.update_training_stats(0.0, 0.0, 0.0)
	hud.clear_training_hit_telemetry()
	if GameState.mode != GameState.GameMode.TRAINING:
		hud.set_training_visible(false)
	HudSkillFan.reset_cooldowns(hud.skill_cards)
	hud._reset_touch_ult_ready()
	hud._clear_events()
	hud._hit_directions.clear()
	if hud._edges != null:
		hud._edges.queue_redraw()
	hud.set_spectator_hint("")
	hud._minimap_should_show = false
	if hud._minimap != null:
		hud._minimap.clear_snapshot()
	hud._refresh_minimap_visibility()
	hud._disconnect_fighters()
	hud._duel_target = null
	hud._duel_damage = 0.0
	hud._peak_combo = 0
	hud._domain_count = 0
	hud._domain_fired = false
	hud._elapsed = 0.0
	hud._on_combo_changed(0)
	hud._help_card.hide()
	hud._tip_card.hide()
	hud._refresh_touch_active()

static func bind_multiplayer_overlays(hud: Variant) -> void:
	var all_f: Array[FighterController] = hud.all_fighters
	var local_f: FighterController = hud._local_fighter
	var p1: FighterController = hud.p1
	var p2: FighterController = hud.p2
	for f: FighterController in all_f:
		if not is_instance_valid(f) or f.is_local_player:
			continue
		var prefix: String = "P%d" % (f.fighter_slot + 1)
		if GameState.match_format == GameState.MatchFormat.TEAM_2V2:
			prefix = "友" if f.team_id == local_f.team_id else "敌"
		var color: Color = HudRoster.fighter_color(f, local_f)
		var short_name: String = str(GameState.get_char(f.char_id)["short"])
		var plate: OverheadPlate = OverheadPlate.new(f, "%s·%s" % [prefix, short_name], color)
		hud._plate_layer.add_child(plate)
		hud._plates.append(plate)
		if f != p1 and f != p2:
			hud.extra_fighters.append(f)
			var title: String = HudRoster.fighter_title(f, all_f.size())
			hud.extra_bars.append(HudRoster.add_extra_card(hud.extra_cards_box, f, color, title))

static func set_cutin_dim(hud: Variant, active: bool) -> void:
	if bool(hud._cutin_dimmed) == active:
		return
	hud._cutin_dimmed = active
	hud._refresh_air_badge_visibility()
	# 切入暗场时收起旧横幅（防领域特写透字）；若暗场中途由 show_banner 触发新 KO 横幅则由 show_banner 点亮，暗场解除时统一恢复。
	if hud.banner_label != null:
		hud.banner_label.visible = not active
	if hud._event_feed != null:
		hud._event_feed.visible = not active
	hud._refresh_minimap_visibility()
	hud._refresh_touch_active()
	var old_fade: Tween = hud._cutin_fade
	if old_fade != null:
		old_fade.kill()
	var fade: Tween = hud.create_tween().set_parallel().set_ignore_time_scale(true)
	fade.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	var alpha: float = 0.26 if active else 1.0
	fade.tween_method(hud._set_pip_alpha, float(hud._pip_alpha), alpha, 0.16)
	var targets: Array[Control] = [hud.melee_disc, hud._lab, hud.ping_label]
	var skill_cards: Dictionary = hud.skill_cards
	for card_v: Variant in skill_cards.values():
		var card: Dictionary = card_v as Dictionary
		targets.append(card["disc"] as Control)
	for target: Control in targets:
		fade.tween_property(target, "modulate:a", alpha, 0.16)
	hud._cutin_fade = fade

static func refresh_keybind_labels(hud: Variant) -> void:
	hud._fan_dirty = true
	hud._skills_cleared = false
	var touch_on: bool = hud._touch_mode_enabled
	# 触控模式下技能盘底部胶囊改用手游战斗微标（普攻=连击），退出触控立即还原 KeybindManager 键名
	var atk_key_txt: String = "连击" if touch_on else "[%s]" % hud._format_disc_keys("attack", 2)
	if hud.melee_title_label != null:
		hud.melee_title_label.text = atk_key_txt
	if hud.melee_disc != null:
		hud.melee_disc.key_text = atk_key_txt
		hud.melee_disc.sync_now()

	var me: FighterController = hud._local_fighter
	var char_info: Dictionary = {}
	if me != null and is_instance_valid(me):
		char_info = GameState.get_char(me.char_id)
		hud._bound_char_id = me.char_id
	var skills: Dictionary = char_info.get("skills", {})
	var skill_costs: Dictionary = hud._skill_costs
	for slot: String in HudSkillFan.SLOT_ACTIONS:
		var slot_data: Dictionary = skills.get(slot, {})
		skill_costs[slot] = float(slot_data.get("cost", 0.0))
	HudSkillFan.refresh_labels(hud.skill_cards, char_info, str(hud._bound_char_id), touch_on)
	HudHints.refresh_key_labels(hud.hint_line1, hud.hint_line2)
	hud._refresh_lock_badge_text()
	HudHints.fit_hint_bg(hud._hint_bg, hud.hint_line1, hud.hint_line2)
	hud._refresh_cards(char_info)

static func update_hover(hud: Variant) -> void:
	var help_card: PanelContainer = hud._help_card
	var tip_card: PanelContainer = hud._tip_card
	if hud.result_panel.visible or KeybindManager.is_rebind_open:
		if help_card.visible:
			help_card.hide()
		if tip_card.visible:
			tip_card.hide()
		return
	# 圆盘保持鼠标穿透，按实际圆形判定悬停。
	if not bool(hud._touch_mode_enabled) and not help_card.visible and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
		var skill_rows: Dictionary = hud._skill_rows
		var skill_cards: Dictionary = hud.skill_cards
		var edges: Control = hud._edges
		for slot_v: Variant in skill_rows:
			var slot: String = str(slot_v)
			var disc: SkillDisc = hud.melee_disc if slot == "attack" else skill_cards[slot]["disc"] as SkillDisc
			var center: Vector2 = disc.size * 0.5
			if disc.visible and disc.get_local_mouse_position().distance_squared_to(center) <= center.x * center.x:
				if slot != str(hud._hover_slot):
					hud._hover_slot = slot
					var row: Array = skill_rows[slot]
					hud._tip_title.text = (row[0] as Label).text
					hud._tip_body.text = (row[1] as Label).text
					tip_card.reset_size()
				if not tip_card.visible:
					tip_card.show()
				var pos: Vector2 = edges.size - Vector2(278, 236) - tip_card.size
				pos.x = clampf(pos.x, 8.0, maxf(8.0, edges.size.x - tip_card.size.x - 8.0))
				pos.y = clampf(pos.y, 8.0, maxf(8.0, edges.size.y - tip_card.size.y - 8.0))
				if tip_card.position != pos:
					tip_card.position = pos
				return
	if tip_card.visible:
		tip_card.hide()

static func _active_clash_count(parent_node: Node) -> int:
	if parent_node == null:
		return 0
	var overlay: Variant = parent_node.get("domain_overlay")
	if overlay is Object and is_instance_valid(overlay as Object) and bool((overlay as Object).get("clash_active")):
		return int((overlay as Object).get("clash_count"))
	return 0

static func show_banner(hud: Variant, txt: String, col: Color, dur: float) -> void:
	var caption: String = txt.strip_edges().to_upper()
	var is_round: bool = caption.begins_with("ROUND ") or caption == "FINAL ROUND" or (caption.begins_with("第") and caption.contains("回合"))
	var parent_node: Node = hud.get_parent()
	var clash_count: int = _active_clash_count(parent_node)
	var is_clash_banner: bool = txt.begins_with("阵法对顶") or txt.begins_with("三重领域") or txt.begins_with("四重领域")
	if is_clash_banner and is_instance_valid(hud._stage_intro):
		(hud._stage_intro as CanvasItem).visible = false
	if is_round:
		hud._clear_events()
		hud.set_cinematic_ko(false)
	elif txt.begins_with("四重领域") or (txt.begins_with("阵法对顶") and clash_count >= 4):
		hud.push_event("四极湮灭！", col)
	elif txt.begins_with("三重领域") or (txt.begins_with("阵法对顶") and clash_count == 3):
		hud.push_event("三角共振！", col)
	elif txt.begins_with("阵法对顶"):
		hud.push_event("双方领域对顶！", col)
	elif txt.begins_with("领域展开") and parent_node != null and parent_node.has_method("get_domain_owner"):
		var caster: FighterController = parent_node.call("get_domain_owner") as FighterController
		if is_instance_valid(caster):
			var short_name: String = str(GameState.get_char(caster.char_id)["short"])
			var domain_name: String = str(GameState.get_domain(caster.char_id)["name"])
			hud.push_event("%s 展开「%s」" % [short_name, domain_name], col)
		else:
			hud.push_event(txt, col)
	elif txt.ends_with("退场！"):
		hud.push_event(txt, col)
	var is_urgent: bool = is_round or caption.contains("K.O") or caption.contains("KO") or caption.contains("VICTORY") or caption.contains("DEFEAT") or caption.contains("平局") or caption.contains("胜") or caption.contains("败")
	var banner_label: Label = hud.banner_label
	banner_label.text = txt
	# 领域特写暗场中压制普通领域播报（防与大招切入标题叠字透字），仅放行 KO/回合/胜负紧急横幅；暗场解除时统一恢复。
	banner_label.visible = (not bool(hud._cutin_dimmed)) or is_urgent
	var next_banner_col: Color = Color("#ffda78") if is_round else col
	if hud._banner_color != next_banner_col:
		hud._banner_color = next_banner_col
		banner_label.add_theme_color_override("font_color", next_banner_col)
	hud._banner_tween = hud._pop_banner(banner_label, hud._banner_tween)
	hud.banner_timer = dur

static func show_result(hud: Variant, title: String, sub: String, stats: Dictionary) -> void:
	hud._reset_touch_ult_ready()
	# 结算卡是本局最终态：显式解除 KO 特写与领域暗场，避免技能圆盘残留半透明暗化 / 横幅被钳制。
	hud.set_cinematic_ko(false)
	hud.set_cutin_dim(false)
	hud._help_card.hide()
	hud._tip_card.hide()
	hud.set_spectator_hint("")
	var rematch: Button = hud._rematch
	rematch.disabled = NetworkManager.is_lan_active()
	rematch.tooltip_text = "联机请返回大厅重新开局" if rematch.disabled else ""
	hud._result_stats.visible = not stats.is_empty() or is_instance_valid(hud._local_fighter)
	# 多人战无法从 HP 信号确定攻击者，只有单挑才给出掉血估值。
	var estimate: String = "≈%d" % roundi(float(hud._duel_damage)) if is_instance_valid(hud._duel_target) else "—"
	HudResultPanel.fill_stats(hud._stat_values, stats, float(hud._elapsed), int(hud._peak_combo), estimate, int(hud._domain_count))
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.result_title.text = title
	hud.result_sub.text = sub
	var result_panel: PanelContainer = hud.result_panel
	if result_panel is HudResultPanel:
		(result_panel as HudResultPanel).apply_outcome_theme(title, sub)
	var winner_key: String = HudResultPanel.winner_id(title, stats, hud.all_fighters)
	var quotes: Array = VICTORY_QUOTES.get(winner_key, [])
	hud._result_quote.text = "" if quotes.is_empty() else "“%s”" % quotes.pick_random()
	hud._result_quote.visible = not quotes.is_empty()
	HudResultPanel.update_mvp(hud._result_mvp, stats, hud.all_fighters)
	# 综合战绩评级：胜负 × 剩余血量 × 最大连击 × 累计伤害 × 领域展开次数
	var rank_combo: int = int(stats.get("max_combo", int(hud._peak_combo)))
	var stat_values: Array[Label] = hud._stat_values
	var rank_damage: float = HudResultPanel.parse_stat_number(stat_values[2].text)
	var rank_domains: int = int(stats.get("domain_count", stats.get("domain_casts", int(hud._domain_count))))
	hud._apply_result_rank(HudResultPanel.compute_rank(title, sub, rank_combo, rank_damage, rank_domains, hud._valid_local_fighter()))
	var half_height: int = 155 + 54
	if hud._result_mvp.visible:
		half_height += 23
	result_panel.offset_top = -half_height
	result_panel.offset_bottom = half_height
	result_panel.visible = true
	hud.call_deferred("_fit_hud_modals")
	hud._refresh_air_badge_visibility()
	hud._refresh_minimap_visibility()
	hud._refresh_touch_active()
	hud._result_tween = hud._pop_banner(hud.result_title, hud._result_tween)
	# 落章弹入：1.55× → 1.0×（等面板完成本帧布局后取到中心轴点再启动）
	var stamp: Control = hud._result_rank_stamp
	stamp.pivot_offset = stamp.size * 0.5
	stamp.scale = Vector2.ONE * 1.55
	stamp.modulate = Color.WHITE
	hud.call_deferred("_animate_rank_stamp")
