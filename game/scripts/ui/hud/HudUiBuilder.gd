extends RefCounted
## HUD 控件装配与训练场/舞台信息同步：构建所有子树节点、训练场遥测与帧差统计、开场结界与计时器。

const MinimapRadar = preload("res://scripts/ui/hud/MinimapRadar.gd")
const TrainingMeter = preload("res://scripts/ui/hud/TrainingMeter.gd")
const HudMeters = preload("res://scripts/ui/hud/HudMeters.gd")
const HudTopBar = preload("res://scripts/ui/hud/HudTopBar.gd")
const HudLayout = preload("res://scripts/ui/hud/HudLayout.gd")
const HudHints = preload("res://scripts/ui/hud/HudHints.gd")
const HudSkillFan = preload("res://scripts/ui/hud/HudSkillFan.gd")
const HudTrainingPanel = preload("res://scripts/ui/hud/HudTrainingPanel.gd")
const HudHelpCards = preload("res://scripts/ui/hud/HudHelpCards.gd")
const HudResultPanel = preload("res://scripts/ui/hud/HudResultPanel.gd")
const HudRoster = preload("res://scripts/ui/hud/HudRoster.gd")
const HudScreenEffects = preload("res://scripts/ui/hud/HudScreenEffects.gd")
const HudEventFeed = preload("res://scripts/ui/hud/HudEventFeed.gd")
const HudStageInfo = preload("res://scripts/ui/hud/HudStageInfo.gd")

const TRAINING_SPOTS := ["中场", "边墙", "高台"]
const DUMMY_NAMES := ["站立", "闪避", "切磋"]

static func build_ui(hud: Variant) -> void:
	var root := Control.new()
	hud._combat = root
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(root)

	# 手机横屏安全区根容器：所有战斗 HUD 内容挂在其下，由 _apply_safe_area() 动态内缩（PC 下全 0 零变化）
	var safe_root := Control.new()
	hud._safe_root = safe_root
	safe_root.name = "SafeAreaRoot"
	safe_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	safe_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(safe_root)
	root = safe_root

	var plate_layer := Control.new()
	hud._plate_layer = plate_layer
	plate_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	plate_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var edges := Control.new()
	hud._edges = edges
	edges.mouse_filter = Control.MOUSE_FILTER_IGNORE
	edges.set_anchors_preset(Control.PRESET_FULL_RECT)
	edges.draw.connect(hud._draw_edges)
	root.add_child(edges)
	root.add_child(plate_layer)
	hud.extra_cards_box = HudRoster.make_card_stack(root)
	hud._event_feed = HudEventFeed.build(root)
	var stamina_bar: ProgressBar = HudMeters.make_stamina_bar(root)
	hud.stamina_bar = stamina_bar
	hud._stamina_fill = stamina_bar.get_theme_stylebox("fill") as StyleBoxFlat
	build_top_bar(hud, root)
	hud._spectator_hint = HudLayout.make_spectator_hint(root)
	build_combo_and_banner(hud, root)
	build_hints(hud, root)

	var minimap := MinimapRadar.new()
	minimap.layout_for_touch(false)
	hud._minimap = minimap
	root.add_child(minimap)
	var fan_layer := Control.new()
	hud._fan_layer = fan_layer
	fan_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fan_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(fan_layer)
	hud.melee_disc = HudSkillFan.build(fan_layer, hud.skill_cards)
	hud.melee_title_label = hud.melee_disc.key_label
	build_training(hud, root)
	var modal_root := Control.new()
	hud._modal_root = modal_root
	modal_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	modal_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(modal_root)
	build_cards(hud, root)
	build_touch_controls(hud)
	build_result_panel(hud)

	var fx_rect: ColorRect = HudScreenEffects.make_overlay()
	hud.fx_rect = fx_rect
	hud.fx_mat = fx_rect.material as ShaderMaterial
	hud.add_child(fx_rect)
	hud.move_child(modal_root, hud.get_child_count() - 1)

static func build_top_bar(hud: Variant, root: Control) -> void:
	var top := HudTopBar.new()
	top.build(root, str(hud.SETTINGS_TEXT_PC), str(hud.HELP_TEXT_PC), HudStageInfo.PING_COLOR)
	hud._top_bar_box = top.top_container
	hud._top_mid_panel = top.mid_panel
	hud.p1_domain_badge = top.left_header.domain
	hud.p1_status_badge = top.left_header.status
	hud.p1_name = top.left_header.title
	hud.p1_hp_ghost = top.p1_hp_ghost
	hud.p1_hp = top.p1_hp
	hud.p1_mp = top.p1_mp
	hud.p1_ult = top.p1_ult
	hud.timer_label = top.timer_label
	hud.ping_label = top.ping_label
	top.timer_label.draw.connect(hud._draw_round_pips)
	hud.p2_domain_badge = top.right_header.domain
	hud.p2_status_badge = top.right_header.status
	hud.p2_name = top.right_header.title
	hud.p2_hp_ghost = top.p2_hp_ghost
	hud.p2_hp = top.p2_hp
	hud.p2_ult = top.p2_ult
	hud.domain_clash_bar = top.domain_clash_bar
	hud.settings_btn = top.settings_btn
	hud._help_btn = top.help_btn
	hud._touch_mute_btn = top.touch_mute_btn
	top.settings_btn.pressed.connect(hud._request_settings)
	top.help_btn.pressed.connect(hud.toggle_help_card)
	top.touch_mute_btn.pressed.connect(hud._toggle_touch_mute)

static func build_combo_and_banner(hud: Variant, root: Control) -> void:
	hud._combo_view.build(root)
	hud.combo_label = hud._combo_view.label
	hud._combo_rank = hud._combo_view.rank
	hud._combo_dmg_label = hud._combo_view.damage_label

	# 屏幕中央大字横幅（FIGHT! / 领域展开 / K.O.!）
	var banner := Label.new()
	hud.banner_label = banner
	banner.set_anchors_preset(Control.PRESET_CENTER)
	banner.offset_left = -450
	banner.offset_right = 450
	banner.offset_top = -120
	banner.offset_bottom = -20
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.add_theme_font_size_override("font_size", 58)
	banner.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	banner.add_theme_constant_override("outline_size", 10)
	banner.text = ""
	hud.add_child(banner)
	banner.resized.connect(hud._on_banner_resized)

static func build_hints(hud: Variant, root: Control) -> void:
	var hints := HudHints.new()
	hints.build(root)
	hud._hint_bg = hints.hint_bg
	hud.hint_line1 = hints.hint_line1
	hud.hint_line2 = hints.hint_line2
	hud.lock_badge = hints.lock_badge
	hud.lock_badge_label = hints.lock_badge_label
	hud.keybind_btn = hints.keybind_btn
	hints.keybind_btn.pressed.connect(hud._on_keybind_btn_pressed)
	hud.camera_settings_btn = hints.camera_settings_btn
	hints.camera_settings_btn.pressed.connect(hud._on_camera_settings_btn_pressed)
	hud.air_badge = hints.air_badge
	hud.air_badge_label = hints.air_badge_label
	hud.air_badge_style = hints.air_badge_style
	hud.update_air_charges(2, 2, 1, 1)

static func build_training(hud: Variant, root: Control) -> void:
	var panel := HudTrainingPanel.new()
	hud._lab = panel
	root.add_child(panel)
	panel.build(hud._lab_values, DUMMY_NAMES[0], hud.training_toggle_changed)
	hud._lab_body = panel.body
	hud._lab_toggle_btn = panel.toggle_button
	hud._frame_adv_label = panel.frame_adv_label
	hud._dps_heading = panel.dps_heading
	hud._training_reset_btn = panel.reset_button
	hud._spot_button = panel.spot_button
	hud._meter = panel.meter
	panel.toggle_button.pressed.connect(hud._toggle_training_panel_collapsed)
	panel.dummy_button.pressed.connect(hud._on_dummy_btn_pressed)
	panel.reset_button.pressed.connect(hud._on_training_reset_pressed)
	panel.spot_button.pressed.connect(hud.cycle_training_spot)
	hud.set_training_spot(0)
	hud.update_training_stats(0, 0, 0)
	hud.set_training_visible(false)

static func build_cards(hud: Variant, root: Control) -> void:
	var cards := HudHelpCards.new()
	cards.build(root, hud._modal_root, hud._skill_rows)
	hud._tip_card = cards.tip_card
	hud._tip_title = cards.tip_title
	hud._tip_body = cards.tip_body
	hud._help_card = cards.help_card
	hud._help_keys = cards.help_keys
	cards.help_card.resized.connect(hud._fit_hud_modals)
	cards.help_card.visibility_changed.connect(hud._refresh_touch_active)
	cards.close_button.pressed.connect(hud.toggle_help_card)

static func build_touch_controls(hud: Variant) -> void:
	# ── 手机多指触控层：加入 _combat（位于技能轮盘之上、result_panel 之下），默认隐藏 ──
	var tc := MobileTouchControls.new()
	hud.touch_controls = tc
	tc.name = "MobileTouchControls"
	tc.set_anchors_preset(Control.PRESET_FULL_RECT)
	tc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud._combat.add_child(tc)
	tc.training_panel = hud._lab
	var readout: HudSkillFan.MovementReadout = hud.skill_cards["Q"]["movement"]
	hud._movement_readout = readout
	readout.touch = tc
	tc.move_vector_changed.connect(hud._on_touch_move_changed)
	tc.action_triggered.connect(hud._on_touch_action_triggered)
	tc.camera_dragged.connect(hud._on_touch_camera_dragged)
	tc.set_controls_active(false)

static func build_result_panel(hud: Variant) -> void:
	var panel := HudResultPanel.new()
	hud.result_panel = panel
	hud._modal_root.add_child(panel)
	panel.resized.connect(hud._fit_hud_modals)
	panel.visibility_changed.connect(hud._on_result_visibility_changed)
	panel.build(hud._stat_values)
	hud.result_title = panel.title_label
	hud.result_sub = panel.subtitle_label
	hud._result_quote = panel.quote_label
	hud._result_mvp = panel.mvp_label
	hud._result_rank_stamp = panel.rank_stamp
	hud._result_stats = panel.stats_row
	hud._rematch = panel.rematch_button
	panel.rematch_button.pressed.connect(hud._on_rematch_pressed)
	panel.lobby_button.pressed.connect(hud._on_lobby_pressed)

## 训练场可见时把木桩最近一次受击类型/单次伤害/硬直浮空状态喂给面板；重置训练场与开新局时清空。
static func update_training_telemetry(hud: Variant) -> void:
	var lab: HudTrainingPanel = hud._lab
	if not is_instance_valid(lab) or not lab.visible:
		return
	var p2: FighterController = hud.p2
	if not is_instance_valid(p2):
		if not str(hud._hit_kind).is_empty():
			hud.clear_training_hit_telemetry()
		return
	var stunned: bool = p2.hitstun_timer > 0.0 or p2.state_name == "hit"
	var airborne: bool = not p2.is_on_floor()
	var dmg: float = hud._last_hit_damage
	var display: Vector3i = Vector3i(maxi(0, roundi(dmg)), int(stunned), int(airborne))
	if str(hud._hit_kind) == p2.last_hit_kind and hud._hit_display == display:
		return
	hud._hit_kind = p2.last_hit_kind
	hud._hit_display = display
	lab.update_hit_telemetry(p2.last_hit_kind, dmg, stunned, airborne)

static func push_training_frame(hud: Variant, p1_state: int, p2_state: int, p1_label: String) -> void:
	if not hud._lab.visible:
		return
	var p1: FighterController = hud.p1
	var p2: FighterController = hud.p2
	if p1_state == 2 and (p1_label == "dodge" or (is_instance_valid(p1) and p1.is_training_dodge_frame())):
		p1_state = TrainingMeter.DODGE
	if p2_state == 2 and is_instance_valid(p2) and p2.is_training_dodge_frame():
		p2_state = TrainingMeter.DODGE
	hud._meter.push(p1_state, p2_state)
	if not is_instance_valid(p1) or not is_instance_valid(p2):
		return
	# 状态 4 也包括沉默，只在实际受击硬直开始或延长时采样。
	var stun: float = p2.hitstun_timer
	if stun > float(hud._previous_p2_stun):
		var recovery: float = p1.hitstun_timer
		if p1.state_name == "attack" or p1.state_name == "cast":
			recovery = maxf(recovery, p1.state_timer)
		hud.set_training_frame_advantage(ceili(stun * 60.0) - ceili(recovery * 60.0))
	hud._previous_p2_stun = stun

static func set_training_panel_collapsed(hud: Variant, collapsed: bool) -> void:
	hud._lab_collapsed = collapsed
	if hud._lab_body != null:
		hud._lab_body.visible = not collapsed
	if hud._lab_toggle_btn != null:
		hud._lab_toggle_btn.text = "展开训练面板" if collapsed else "收起"
	if hud._lab != null:
		hud._lab.reset_size()
		hud.call_deferred("_fit_lab_size")

static func set_training_visible(hud: Variant, active: bool) -> void:
	hud._lab.visible = active
	if active:
		set_training_panel_collapsed(hud, false)
		if is_instance_valid(hud._stage_intro):
			hud._stage_intro.hide()
	hud.combo_label.offset_top = -48 if active else -120
	hud._combo_view.layout_damage()

static func update_training_stats(hud: Variant, dps: float, combo_dmg: float, max_combo_dmg: float) -> void:
	if dps == 0.0 and combo_dmg == 0.0 and max_combo_dmg == 0.0:
		hud._training_peak_dps = 0.0
		hud._reset_frame_advantage()
	else:
		hud._training_peak_dps = maxf(float(hud._training_peak_dps), dps)
	var peak: float = hud._training_peak_dps
	var next: Vector4i = Vector4i(roundi(peak * 10.0), roundi(dps * 10.0), roundi(combo_dmg), roundi(max_combo_dmg))
	var prev: Vector4i = hud._training_display
	var values: Array[Label] = hud._lab_values
	if prev.x != next.x:
		hud._dps_heading.text = "DPS  峰值 %.1f" % peak
	if prev.y != next.y:
		values[0].text = "%.1f" % dps
	if prev.z != next.z:
		values[1].text = str(next.z)
	if prev.w != next.w:
		values[2].text = str(next.w)
	hud._training_display = next

static func show_stage_intro(hud: Variant, stage_name: String, subtitle: String) -> void:
	if hud._lab.visible:
		return
	if is_instance_valid(hud._stage_intro):
		hud._stage_intro.hide()
		hud._stage_intro.queue_free()
	hud._stage_intro = HudStageInfo.show_intro(hud._safe_root, stage_name, subtitle, intro_barrier_text(hud))
	hud._layout_spectator_hint()

## 开场结界说明按场上角色实际槽位形态汇总：全封闭/全开放如实标注，混合局标「混合领域」，
## 不再写死读全局 GameState.domain_barrier_mode 而漏掉各释放者自己的封闭/开放选择。
static func intro_barrier_text(hud: Variant) -> String:
	var closed: int = 0
	var open: int = 0
	for f: FighterController in hud.all_fighters:
		if is_instance_valid(f):
			if f.domain_barrier_mode == GameState.DomainBarrierMode.OPEN:
				open += 1
			else:
				closed += 1
	if closed > 0 and open > 0:
		return "混合领域"
	if open > 0:
		return "开放领域"
	if closed > 0:
		return "封闭结界"
	return "封闭结界" if GameState.domain_barrier_mode == GameState.DomainBarrierMode.CLOSED else "开放领域"

static func update_timer(hud: Variant, sec: float) -> void:
	hud._elapsed = sec
	var local_f: FighterController = hud._local_fighter
	if is_instance_valid(local_f):
		var fired: bool = local_f.cast_slot == "F" and local_f.cast_fired
		if fired and not bool(hud._domain_fired):
			hud._domain_count = int(hud._domain_count) + 1
		hud._domain_fired = fired
	var lan: bool = NetworkManager.is_lan_active()
	if lan != bool(hud._caption_lan_active) or int(hud._caption_scale) != HudStageInfo.arena_scale_mode() \
			or (lan and str(hud._lan_status).is_empty() and NetworkManager.current_ping_ms != int(hud._caption_ping)):
		hud._refresh_stage_caption()
	# 同秒内仍统计领域释放边沿、同步网络状态，只有时钟文字按秒更新。
	var whole: int = int(sec)
	if int(hud._clock_second) != whole:
		hud._clock_second = whole
		hud.timer_label.text = "%02d:%02d" % [whole / 60, whole % 60]

## 窄屏/小屏安全适配：仅在逻辑宽度 < 1040px 时收紧顶栏边距与对顶条/横幅半宽，保持 1280/1600 桌面与 20:9 手机契约不变。
static func fit_responsive_hud(hud: Variant) -> void:
	var safe_root: Control = hud._safe_root
	if safe_root == null:
		return
	var safe_w: float = safe_root.size.x
	if safe_w <= 1.0:
		return
	var narrow: bool = safe_w < 1040.0
	var top_bar_box: HBoxContainer = hud._top_bar_box
	if is_instance_valid(top_bar_box):
		var pad: float = 16.0 if narrow else 36.0
		if not is_equal_approx(top_bar_box.offset_left, pad):
			top_bar_box.offset_left = pad
			top_bar_box.offset_right = -pad
		var sep: int = 12 if narrow else 24
		if top_bar_box.get_theme_constant("separation") != sep:
			top_bar_box.add_theme_constant_override("separation", sep)
	var clash: Control = hud.domain_clash_bar
	if is_instance_valid(clash):
		var half_clash: float = minf(320.0, safe_w * 0.42)
		if not is_equal_approx(clash.offset_right, half_clash):
			clash.offset_left = -half_clash
			clash.offset_right = half_clash
	var banner: Label = hud.banner_label
	if is_instance_valid(banner):
		var half_banner: float = minf(450.0, safe_w * 0.46)
		if not is_equal_approx(banner.offset_right, half_banner):
			banner.offset_left = -half_banner
			banner.offset_right = half_banner

static func draw_round_pips(hud: Variant) -> void:
	var goal: int = hud._goal
	if goal <= 1 or hud.all_fighters.size() > 2:
		return
	var timer_label: Label = hud.timer_label
	var wins: Vector2i = hud._wins
	var pop: Vector2 = hud._pop
	var ui_time: float = hud.ui_time
	var pip_alpha: float = hud._pip_alpha
	var center: Vector2 = timer_label.size * 0.5
	var step: float = minf(14.0, (center.x - 45.0) / float(goal))
	for side: int in 2:
		var accent: Color = Color("#59eaff") if side == 0 else Color("#ff8478")
		var pulse: float = 0.5 + 0.5 * sin(ui_time * 4.0) if wins[side] == goal - 1 else 0.0
		for i: int in goal:
			var pos: Vector2 = center + Vector2((-1 if side == 0 else 1) * (45.0 + (i + 0.5) * step), 0)
			var radius: float = step * 0.31
			if i >= wins[side]:
				timer_label.draw_arc(pos, radius, 0, TAU, 24, Color(accent, (0.44 + pulse * 0.45) * pip_alpha), 1.4, true)
				continue
			if i == wins[side] - 1:
				radius *= 1.0 + 0.38 * sin(PI * pop[side] / 0.26)
			timer_label.draw_circle(pos, radius * (1.55 + pulse * 0.32), Color(accent, (0.18 + pulse * 0.18) * pip_alpha), true, -1, true)
			timer_label.draw_circle(pos, radius, Color(accent, pip_alpha), true, -1, true)
			timer_label.draw_circle(pos, radius * 0.72, Color(Color("#ffdb78"), pip_alpha), true, -1, true)
