extends RefCounted
## MobileAndHudQA HUD 子模块：HUD 回落默认、SkillDisc/连击/雷达/领域徽章/去 PC 键帽与每帧接线回归

static func _expect(qa: Node, cond: bool, msg: String) -> void:
	qa.call("_expect", cond, msg)

## v0.15.6 回归：未绑定角色时 HUD 跳/闪同步、连击衰减与受击遥测回落安全默认。
static func run_hud_fallback_defaults(qa: Node) -> void:
	var hud := HUD.new()
	qa.add_child(hud)
	hud._sync_touch_movement_state()
	var tc: MobileTouchControls = hud.touch_controls
	var move_ok: bool = tc != null and tc._jumps == 0 and tc._dashes == 0 \
			and not tc._can_jump and not tc._can_dodge and not tc._airborne
	hud._sync_combo_decay()
	var combo_ok: bool = hud._combo_view != null and hud._combo_view.decay_bar != null \
			and not hud._combo_view.decay_bar.visible
	var telemetry_ok: bool = hud._lab != null and hud._lab.hit_telemetry_label != null \
			and hud._lab.hit_telemetry_label.text == "最近受击: --"
	hud._update_training_telemetry()
	var telemetry_stay: bool = hud._lab.hit_telemetry_label.text == "最近受击: --"
	# 裸双人绑定：验证 hp_changed 掉血捕获单次伤害（无真实场地处理器干扰）。
	var me := FighterController.new()
	var rival := FighterController.new()
	me.char_id = "whale"
	rival.char_id = "gemini"
	me.is_local_player = true
	hud.bind_fighters(me, rival)
	hud._last_hp = 100.0
	rival.hp_changed.emit(88.0, rival.max_hp)
	var damage_ok: bool = is_equal_approx(hud._last_hit_damage, 12.0)
	rival.hp_changed.emit(92.0, rival.max_hp)
	var heal_ok: bool = is_equal_approx(hud._last_hit_damage, 12.0)
	hud.bind_all_fighters([])
	me.free()
	rival.free()
	qa.remove_child(hud)
	hud.queue_free()
	await qa.get_tree().process_frame
	_expect(qa, move_ok and combo_ok and telemetry_ok and telemetry_stay and damage_ok and heal_ok,
		"HUD 未绑定回落安全默认、受击遥测保持 --，绑定后 hp_changed 掉血捕获单次伤害且回血不覆盖")

## v0.15.6 回归：SkillDisc 就绪闪光、大招光环与「缺蓝」提示。
static func run_skill_disc_states(qa: Node) -> void:
	var disc := HUD.SkillDisc.new()
	disc.cd_value = 1.0
	disc.update_cooldown(0.0, 0.016, true)
	var flash_on: bool = is_equal_approx(disc.ready_left, HUD.SkillDisc.READY_DURATION) and disc.scale.x > 1.0
	disc.update_cooldown(0.0, 0.10, true)
	var flash_decay: bool = disc.ready_left > 0.0 and disc.ready_left < HUD.SkillDisc.READY_DURATION
	disc.update_cooldown(0.0, 0.016, false)
	var flash_off: bool = is_zero_approx(disc.ready_left) and is_equal_approx(disc.scale.x, 1.0)
	disc.mp_enough = false
	disc._apply_labels()
	var mp_ok: bool = disc.sub.visible and disc.sub.text == "缺蓝" \
			and disc.sub.get_theme_color("font_color") == HUD.SkillDisc.MP_WARNING
	disc.mp_enough = true
	disc._apply_labels()
	var mp_restore: bool = not disc.sub.visible
	disc.free()
	var ult := HUD.SkillDisc.new()
	ult.is_ult = true
	ult.ult_full = true
	ult.anim_time = 0.0
	var halo_a: float = ult.ult_halo_strength()
	ult.anim_time = 0.42
	var halo_b: float = ult.ult_halo_strength()
	ult.ult_full = false
	var halo_off: float = ult.ult_halo_strength()
	var halo_ok: bool = halo_a > 0.0 and halo_b > 0.0 and is_zero_approx(halo_off) and not is_equal_approx(halo_a, halo_b)
	ult.free()
	_expect(qa, flash_on and flash_decay and flash_off and mp_ok and mp_restore and halo_ok,
		"SkillDisc 冷却结束就绪闪光缩放、缺蓝警示与恢复、大招满能光环呼吸且未满时熄灭")

## v0.15.6 回归：HudCombo SSS 段位阈值与 sync_decay 衰减条平滑走表。
static func run_combo_rank_and_decay(qa: Node) -> void:
	var ranks_ok: bool = HUD.HudCombo.rank_for_hits(0) == "" and HUD.HudCombo.rank_for_hits(2) == "" \
			and HUD.HudCombo.rank_for_hits(3) == "B" and HUD.HudCombo.rank_for_hits(5) == "A" \
			and HUD.HudCombo.rank_for_hits(10) == "S" and HUD.HudCombo.rank_for_hits(15) == "SS" \
			and HUD.HudCombo.rank_for_hits(20) == "SSS" and HUD.HudCombo.rank_for_hits(99) == "SSS"
	var host := Control.new()
	qa.add_child(host)
	var combo := HUD.HudCombo.new()
	combo.build(host)
	combo.sync_decay(2.0, true)
	var full_ok: bool = combo.decay_bar.visible and is_equal_approx(combo.decay_bar.value, 1.0)
	combo.sync_decay(1.0, false)
	var half_ok: bool = combo.decay_bar.visible and is_equal_approx(combo.decay_bar.value, 0.5)
	combo.sync_decay(0.0, false)
	var zero_ok: bool = not combo.decay_bar.visible
	combo.sync_decay(3.0, false)
	var window_ok: bool = combo.decay_bar.visible and is_equal_approx(combo.decay_bar.value, 1.0)
	combo.sync_decay(0.45, false)
	var tint_ok: bool = combo.decay_bar.visible and combo._decay_fill.bg_color == Color("#FF806E") \
			and is_equal_approx(combo.decay_bar.value, 0.15)
	combo.sync_decay(0.0, true)
	var hidden_ok: bool = not combo.decay_bar.visible
	host.queue_free()
	_expect(qa, ranks_ok and full_ok and half_ok and zero_ok and window_ok and tint_ok and hidden_ok,
		"HudCombo SSS 段位阈值与 sync_decay 全窗/半程/低值警示/归零隐藏")

## v0.15.6 回归：MinimapRadar 高低差、封闭/开放领域半径回补与锁定目标高亮。
static func run_minimap_radar_regression(qa: Node) -> void:
	var ele_ok: bool = HUD.MinimapRadar.elevation_for(0.0) == 0 \
			and HUD.MinimapRadar.elevation_for(3.2) == 1 and HUD.MinimapRadar.elevation_for(-3.2) == -1 \
			and HUD.MinimapRadar.elevation_for(1.0) == 0 and HUD.MinimapRadar.elevation_for(-1.5) == 0 \
			and HUD.MinimapRadar.elevation_for(NAN) == 0
	var snap_closed: Dictionary = HUD.MinimapRadar._domain_snapshot({"active": true, "center": Vector3(3, 0, 1), "closed": true})
	var snap_open: Dictionary = HUD.MinimapRadar._domain_snapshot({"active": true, "center": Vector3(3, 0, 1), "closed": false})
	var domain_ok: bool = snap_closed.active and snap_closed.closed and is_equal_approx(snap_closed.radius, 17.5) \
			and snap_open.active and not snap_open.closed and is_equal_approx(snap_open.radius, 25.5)
	var me := FighterController.new()
	var foe := FighterController.new()
	me.is_local_player = true
	me.lock_on = true
	me.opponent = foe
	me.position = Vector3.ZERO
	me.rotation.y = 0.0
	foe.position = Vector3(4, 0, 0)
	foe.hp = 100.0
	var dots: Array[Dictionary] = []
	HUD.MinimapRadar._collect_fighters([me, foe], me, dots)
	var lock_ok: bool = dots.size() == 2 and int(dots[0].kind) == 0 and int(dots[1].kind) == 2 \
			and bool(dots[1].locked)
	me.free()
	foe.free()
	_expect(qa, ele_ok and domain_ok and lock_ok,
		"MinimapRadar elevation_for 高低差、封闭 17.5m/开放 25.5m 领域半径回补与锁定目标高亮")

static func run_e_tooltips(qa: Node, hud: HUD) -> void:
	var disc: HUD.SkillDisc = hud.skill_cards.get("E", {}).get("disc") as HUD.SkillDisc
	var fighter: FighterController = hud._local_fighter
	_expect(qa, disc != null and fighter != null, "PC 模式 E 槽已绑定本地角色")
	if disc == null or fighter == null:
		return
	# 同帧切换并还原，避免战斗逻辑读到临时角色。
	var original_id: String = fighter.char_id
	var labels: Dictionary = {"whale": "鲸潮破阵", "claude": "赤印封禁", "chatgpt": "白翼音爆", "gemini": "星穹新星"}
	var key: String = hud._format_disc_keys("skill_e", 1)
	for id: String in labels:
		fighter.char_id = id
		hud._refresh_keybind_labels()
		var label: String = str(CombatFeelConfig.get_skill_profile(id, "E").get("label", ""))
		_expect(qa, label == labels[id] and disc.tooltip_text.contains(label)
			and disc.key_text == key and disc.tooltip_text.contains(key),
			"%s 的 E 槽提示包含当前键位和「%s」" % [id, labels[id]])
		_expect(qa, is_equal_approx(disc.diameter, 68.0) and disc.size.is_equal_approx(Vector2(68, 68))
			and disc.get_combined_minimum_size().is_equal_approx(Vector2(68, 68)),
			"%s 的 E 圆盘直径、实际尺寸和最小尺寸保持 68px" % id)
	fighter.char_id = original_id
	hud._refresh_keybind_labels()

## 4.0–4.1 Arena HUD 状态徽章、触控显隐、真手游去 PC 键帽、帧差/延迟与静音按钮
static func run_arena_hud_keycap_and_badge_checks(qa: Node, arena: ArenaMain) -> void:
	_expect(qa, arena.hud != null and arena.hud.p1_hp is ProgressBar and arena.hud.p2_hp is ProgressBar, "HUD p1_hp / p2_hp 保持 ProgressBar 类型兼容")
	var badge1: PanelContainer = arena.hud.p1_status_badge
	var badge2: PanelContainer = arena.hud.p2_status_badge
	var neutral: bool = not badge1.visible and not badge2.visible
	arena.p1.silence_timer = 1.5
	arena.p1.shield_timer = 2.0
	arena.p2.overload_timer = 3.0
	arena.hud._update_status_badges()
	var text1: Label = badge1.get_node("StatusText") as Label
	var text2: Label = badge2.get_node("StatusText") as Label
	_expect(qa, neutral and badge1.visible and badge2.visible
		and text1.text == "封禁 1.5s · 护盾 2.0s" and text2.text == "过载 3.0s"
		and text1.get_theme_color("font_color") == Color("#FF697B")
		and text2.get_theme_color("font_color") == Color("#52D6FF"), "双方状态徽章默认隐藏，激活后按优先级显示倒计时和颜色")
	arena.p1.silence_timer = 0.0
	arena.p2.overload_timer = 0.0
	arena.hud._update_status_badges()
	var shield_only: bool = badge1.visible and not badge2.visible and text1.text == "护盾 2.0s" and text1.get_theme_color("font_color") == Color("#8EF5DA")
	arena.p1.shield_timer = 0.0
	arena.hud._update_status_badges()
	_expect(qa, shield_only and not badge1.visible and not badge2.visible, "封禁结束后切换为护盾色，双方状态清空后各自隐藏")
	_expect(qa, arena.hud.get("touch_controls") != null and arena.hud.touch_controls.visible, "ALWAYS_ON 下 HUD 自动显示 MobileTouchControls")
	if arena.hud.get("_hint_bg") != null:
		_expect(qa, not arena.hud._hint_bg.visible, "触控模式激活时自动隐藏 PC 底部键盘提示条")

	# 4.1 真手游去 PC 键帽穿帮与退出还原（v0.11.5）
	var touch_reset_clean: bool = arena.hud._training_reset_btn.text == "重置站位"
	var initial_spot: String = arena.hud._spot_button.text
	arena.hud.cycle_training_spot()
	var next_spot: String = arena.hud._spot_button.text
	GameState.set_touch_control_mode(GameState.TouchControlMode.ALWAYS_OFF)
	await qa.get_tree().process_frame
	await qa.get_tree().process_frame
	var hud_ref: HUD = arena.hud
	_expect(qa, initial_spot != next_spot and not initial_spot.contains("[F3]") and not next_spot.contains("[F3]")
		and hud_ref._spot_button.text == next_spot + " [F3]",
		"训练场触控切换站位前后均隐藏 F3，关闭触控后在当前站位恢复 F3")
	_expect(qa, touch_reset_clean and hud_ref._training_reset_btn.text == "重置站位 [F2]",
		"训练场重置按钮在触控时隐藏 F2，关闭触控后恢复")
	var adv_label: Label = hud_ref._frame_adv_label
	hud_ref.set_training_frame_advantage(4)
	var positive: bool = adv_label.text == "帧差 +4F（有利）" and adv_label.get_theme_color("font_color") == Color("#52F2A8")
	hud_ref.set_training_frame_advantage(-3)
	var negative: bool = adv_label.text == "帧差 -3F（不利）" and adv_label.get_theme_color("font_color") == Color("#FF7A85")
	hud_ref.set_training_frame_advantage(0)
	var even: bool = adv_label.text == "帧差 ±0F（均势）" and adv_label.get_theme_color("font_color") == Color("#A8C5E8")
	hud_ref.set_training_frame_advantage(-3)
	hud_ref.update_training_stats(0, 0, 0)
	_expect(qa, positive and negative and even and hud_ref.last_frame_advantage == 0 and adv_label.text == "帧差 --",
		"训练场帧差区分有利、不利、均势，重置后清空")
	_expect(qa, HUD.get_ping_quality_color(18) == Color("#52F2A8")
		and HUD.get_ping_quality_color(75) == Color("#FFD166")
		and HUD.get_ping_quality_color(180) == Color("#FF6B6B"),
		"局域网延迟按低、中、高显示绿、金、红")
	var pc_settings_text: String = str(hud_ref.settings_btn.text) if hud_ref.settings_btn != null else ""
	var disc := HUD.SkillDisc.new()
	disc.cd_value = 0.0
	disc.mp_enough = true
	disc._apply_labels()
	var bright: Color = disc.accent.lightened(0.55).lerp(Color.WHITE, 0.30)
	var mp_ok: bool = disc.title.get_theme_color("font_color").is_equal_approx(bright)
	disc.mp_enough = false
	disc._apply_labels()
	mp_ok = mp_ok and disc.title.get_theme_color("font_color").is_equal_approx(Color("#94ADCC")) \
		and is_equal_approx(disc.key_label.modulate.a, 0.68)
	disc.mp_enough = true
	disc._apply_labels()
	_expect(qa, mp_ok and disc.title.get_theme_color("font_color").is_equal_approx(bright)
		and is_equal_approx(disc.key_label.modulate.a, 0.98),
		"SkillDisc 零冷却时缺蓝立即变暗，回蓝立即恢复标题色与键帽透明度")
	disc.free()
	var disc_list: Array[HUD.SkillDisc] = []
	if hud_ref.melee_disc != null:
		disc_list.append(hud_ref.melee_disc)
	for slot: String in ["Q", "E", "R", "F"]:
		if hud_ref.skill_cards.has(slot) and hud_ref.skill_cards[slot].get("disc") != null:
			disc_list.append(hud_ref.skill_cards[slot]["disc"] as HUD.SkillDisc)
	var pc_disc_texts: Array[String] = []
	for d: HUD.SkillDisc in disc_list:
		pc_disc_texts.append(str(d.key_text))

	GameState.set_touch_control_mode(GameState.TouchControlMode.ALWAYS_ON)
	await qa.get_tree().process_frame
	await qa.get_tree().process_frame
	var mobile_disc_ok: bool = disc_list.size() == 5
	if mobile_disc_ok:
		for idx: int in range(disc_list.size()):
			var d: HUD.SkillDisc = disc_list[idx]
			var kt: String = str(d.key_text)
			var lt: String = str(d.key_label.text) if d.key_label != null else ""
			if kt.is_empty() or kt == pc_disc_texts[idx] or lt == pc_disc_texts[idx] or kt.contains("[") or kt.contains("]") or lt.contains("[") or lt.contains("]"):
				mobile_disc_ok = false
				break
	_expect(qa, hud_ref.settings_btn != null and not str(hud_ref.settings_btn.text).contains("[Esc]") and mobile_disc_ok, "真手游去 PC 键帽：触控开启后 settings_btn 无 [Esc]，右下 5 枚 SkillDisc 切为手游微标")

	GameState.set_touch_control_mode(GameState.TouchControlMode.ALWAYS_OFF)
	await qa.get_tree().process_frame
	await qa.get_tree().process_frame
	var restore_pc_ok: bool = hud_ref.settings_btn != null and str(hud_ref.settings_btn.text) == pc_settings_text and pc_settings_text.contains("[Esc]") and disc_list.size() == 5
	if restore_pc_ok:
		for idx: int in range(disc_list.size()):
			var d: HUD.SkillDisc = disc_list[idx]
			if str(d.key_text) != pc_disc_texts[idx] or d.key_label == null or str(d.key_label.text) != pc_disc_texts[idx]:
				restore_pc_ok = false
				break
	_expect(qa, restore_pc_ok, "真手游去 PC 键帽：关闭触控后 settings_btn [Esc] 与全部 PC 键帽完整还原")
	run_e_tooltips(qa, arena.hud)
	var mute_btn: Button = arena.hud._touch_mute_btn
	var mute_ok: bool = mute_btn != null and not mute_btn.visible
	GameState.set_touch_control_mode(GameState.TouchControlMode.ALWAYS_ON)
	await qa.get_tree().process_frame
	var original_muted: bool = AudioManager.bgm_muted
	if mute_ok:
		mute_ok = mute_btn.is_visible_in_tree() and mute_btn.text == ("♪ 静" if original_muted else "♪ 音")
		mute_btn.pressed.emit()
		mute_ok = mute_ok and AudioManager.bgm_muted != original_muted and mute_btn.text == ("♪ 音" if original_muted else "♪ 静")
		AudioManager.set_bgm_muted(original_muted)
		await qa.get_tree().process_frame
		mute_ok = mute_ok and mute_btn.text == ("♪ 静" if original_muted else "♪ 音")
	_expect(qa, mute_ok and AudioManager.bgm_muted == original_muted, "触控静音按钮随模式显隐，点击切换 BGM，外部恢复后文案同步")

## 领域开场横幅按槽位汇总 + 顶栏 KO 置灰/复活还原回归（v0.11.6）
static func run_intro_barrier_and_ko(qa: Node, arena: ArenaMain) -> void:
	var hud: HUD = arena.hud
	var p1: FighterController = arena.p1
	var p2: FighterController = arena.p2
	var p3 := FighterController.new()
	var p4 := FighterController.new()
	p3.is_local_player = false
	p4.is_local_player = false
	p3.fighter_slot = 2
	p4.fighter_slot = 3
	var old_p1_mode: int = p1.domain_barrier_mode
	var old_p2_mode: int = p2.domain_barrier_mode
	var roster: Array[FighterController] = [p1, p2, p3, p4]
	var closed: int = GameState.DomainBarrierMode.CLOSED
	var open: int = GameState.DomainBarrierMode.OPEN
	var cases: Array = [
		[[closed, closed, closed, closed], "封闭结界"],
		[[open, open, open, open], "开放领域"],
		[[closed, open, closed, open], "混合领域"],
	]
	var intro_ok: bool = true
	for c: Array in cases:
		var modes: Array = c[0]
		for i: int in range(4):
			roster[i].domain_barrier_mode = int(modes[i])
		hud.bind_all_fighters(roster)
		var txt: String = hud._intro_barrier_text()
		if txt != str(c[1]):
			intro_ok = false
	_expect(qa, intro_ok, "领域开场横幅按槽位汇总：4P 全封闭/全开放/混合封闭+开放分别输出 封闭结界/开放领域/混合领域")
	# 双人局顶栏 KO 置灰与复活还原
	hud.bind_fighters(p1, p2)
	var header: Control = hud.p1_name.get_parent() as Control
	var base: String = hud._p1_base_title
	var bars: Array = [hud.p1_hp, hud.p1_mp, hud.p1_ult]
	var ko_gray := Color(0.58, 0.62, 0.68, 0.72)
	p1.is_dead = true
	p1.hp = 0.0
	HUD.HudRoster.sync_top_bar_ko(header, hud.p1_name, bars, p1, base)
	var ko_ok: bool = hud.p1_name.text == base + " [KO]" and header.modulate == ko_gray \
			and hud.p1_hp.modulate == ko_gray and hud.p1_mp.modulate == ko_gray and hud.p1_ult.modulate == ko_gray
	p1.is_dead = false
	p1.hp = p1.max_hp
	HUD.HudRoster.sync_top_bar_ko(header, hud.p1_name, bars, p1, base)
	var revive_ok: bool = hud.p1_name.text == base and header.modulate == Color.WHITE \
			and hud.p1_hp.modulate == Color.WHITE and hud.p1_mp.modulate == Color.WHITE and hud.p1_ult.modulate == Color.WHITE
	_expect(qa, ko_ok and revive_ok, "顶栏 KO：阵亡时姓名加 [KO] 且头部与三根血条灰化，复活后标题与调制色完整还原")
	p1.domain_barrier_mode = old_p1_mode
	p2.domain_barrier_mode = old_p2_mode
	p3.free()
	p4.free()

static func run_giant_radar(qa: Node, arena: ArenaMain) -> void:
	var hud: HUD = arena.hud
	var radar: HUD.MinimapRadar = hud._minimap
	_expect(qa, radar != null, "HUD 已创建战术雷达")
	if radar == null:
		return
	# 暂停 ArenaMain 每 50ms 的快照同步，HUD 仍正常绘制。
	var was_processing: bool = arena.is_processing()
	arena.set_process(false)
	var draws: Array[bool] = []
	var on_draw := func() -> void: draws.append(true)
	radar.draw.connect(on_draw)
	var center := Vector3(28, 0, 12)
	var snapshots: Array[Dictionary] = [
		{"active": true, "center": center, "radius": 17.5, "closed": true},
		{"active": true, "center": center, "radius": 17.5, "closed": false},
		{"active": true, "center": Vector3(44, 0, 12), "radius": 17.5, "closed": false},
		{"active": false},
	]
	var stages: Array[String] = ["封闭偏心圈", "切换开放圈", "开放圈与场界相交", "领域结束"]
	for i: int in range(snapshots.size()):
		var info: Dictionary = snapshots[i]
		draws.clear()
		hud.update_minimap(GameState.ARENA_RADIUS_GIANT, [arena.p1, arena.p2], arena.p1, info, [])
		await qa.get_tree().process_frame
		_expect(qa, radar.is_visible_in_tree() and not draws.is_empty()
			and is_equal_approx(radar.arena_r, GameState.ARENA_RADIUS_GIANT),
			"GIANT %s时雷达可见并触发绘制" % stages[i])
		_expect(qa, radar.domain_active == info.active and radar.domain_closed == info.get("closed", true)
			and radar.domain_center == info.get("center", Vector3.ZERO)
			and is_equal_approx(radar.domain_radius, info.get("radius", 0.0)),
			"GIANT %s后领域开关、封闭状态、圆心与半径同步" % stages[i])
	radar.draw.disconnect(on_draw)
	arena.set_process(was_processing)

static func run_giant_domain_badges(qa: Node, arena: ArenaMain) -> void:
	var hud: HUD = arena.hud
	# 暂停 ArenaMain 每帧领域同步，避免手动设置的徽章被无领域时的 clear 覆盖。
	var was_processing: bool = arena.is_processing()
	arena.set_process(false)
	var old_scale: int = int(GameState.arena_scale_mode)
	var old_barrier: int = int(GameState.domain_barrier_mode)
	GameState.arena_scale_mode = GameState.ArenaScaleMode.GIANT
	GameState.domain_barrier_mode = GameState.DomainBarrierMode.CLOSED
	# 镜像 ArenaMain 生产文案：结界外「已脱离封闭结界范围」、阵主「【…·封闭结界】阵主」、barrier_tag「封闭」。
	hud.set_domain_badge(arena.p1.fighter_slot, "【鲸潮·封闭结界】阵主", Color("#39C6FF"), 6.0, "封闭")
	hud.set_domain_badge(arena.p2.fighter_slot, "已脱离封闭结界范围", Color(0.62, 0.68, 0.76), 6.0, "封闭")
	await qa.get_tree().process_frame
	await qa.get_tree().process_frame
	var owner_badge: PanelContainer = hud.p1_domain_badge
	var outside_badge: PanelContainer = hud.p2_domain_badge
	var owner_text: Label = owner_badge.get_node("DomainText") as Label
	var outside_text: Label = outside_badge.get_node("DomainText") as Label
	_expect(qa, owner_badge.visible and owner_text.text == "[封闭] 阵主 · 6.0s",
		"GIANT 封闭阵主紧凑徽章文案 [封闭] 阵主")
	_expect(qa, outside_badge.visible and outside_text.text == "[封闭] 结界外 · 6.0s",
		"GIANT 封闭结界外紧凑徽章文案 [封闭] 结界外")
	# 角色名 Rect2 与徽章 Rect2 零重叠（FighterHeader 布局保证 NAME_GAP 或分行）。
	var overlap_ok: bool = true
	for badge: PanelContainer in [owner_badge, outside_badge]:
		var header: HUD.FighterHeader = badge.get_parent() as HUD.FighterHeader
		if header == null or header.title == null or header.size.x <= 0.0:
			overlap_ok = false
			continue
		var name_rect: Rect2 = header.title.get_global_rect()
		var badge_rect: Rect2 = badge.get_global_rect()
		var text_rect: Rect2 = (badge.get_node("DomainText") as Label).get_global_rect()
		if name_rect.intersects(badge_rect) or name_rect.intersects(text_rect):
			overlap_ok = false
	_expect(qa, overlap_ok, "GIANT 封闭徽章与角色名 Rect2 零重叠")
	# 开放领域出圈文案变体。
	hud.set_domain_badge(arena.p2.fighter_slot, "已脱离开放领域范围", Color(0.62, 0.68, 0.76), 4.0, "开放")
	await qa.get_tree().process_frame
	_expect(qa, outside_text.text == "[开放] 领域外 · 4.0s", "开放领域外紧凑徽章文案 [开放] 领域外")
	hud.clear_domain_badges()
	_expect(qa, not owner_badge.visible and not outside_badge.visible, "clear_domain_badges 隐藏双方领域徽章")
	GameState.arena_scale_mode = old_scale
	GameState.domain_barrier_mode = old_barrier
	arena.set_process(was_processing)

## v0.15.6 回归：HUD 每帧接线——触控跳/闪、连击衰减走表与训练场受击遥测。
static func run_hud_sync_wiring(qa: Node, arena: ArenaMain) -> void:
	var hud: HUD = arena.hud
	var tc: MobileTouchControls = hud.touch_controls
	var labels_ok: bool = HUD.HudTrainingPanel.hit_kind_label("light_slash") == "轻击" \
			and HUD.HudTrainingPanel.hit_kind_label("heavy_finisher") == "重击终结" \
			and HUD.HudTrainingPanel.hit_kind_label("launch_air") == "挑飞浮空" \
			and HUD.HudTrainingPanel.hit_kind_label("projectile") == "飞行物" \
			and HUD.HudTrainingPanel.hit_kind_label("beam_tick") == "光束持续" \
			and HUD.HudTrainingPanel.hit_kind_label("shockwave") == "冲击波" \
			and HUD.HudTrainingPanel.hit_kind_label("guard_shield") == "护盾格挡" \
			and HUD.HudTrainingPanel.hit_kind_label("ko_blow") == "终结击倒" \
			and HUD.HudTrainingPanel.hit_kind_label("unknown") == ""
	_expect(qa, labels_ok, "训练场受击遥测 8 类中文标签完整映射，未知类型回落空串")
	hud.set_training_visible(true)
	var old_jumps: int = arena.p1.jumps_left
	var old_dashes: int = arena.p1.air_dashes_left
	var was_dead: bool = arena.p1.is_dead
	arena.p1.jumps_left = 1
	arena.p1.air_dashes_left = 0
	hud._sync_touch_movement_state()
	var jump_ok: bool = tc._jumps == 1 and tc._dashes == 0
	arena.p1.is_dead = true
	hud._sync_touch_movement_state()
	var dead_ok: bool = not tc._can_jump and not tc._can_dodge
	arena.p1.is_dead = was_dead
	arena.p1.jumps_left = old_jumps
	arena.p1.air_dashes_left = old_dashes
	hud._sync_touch_movement_state()
	_expect(qa, jump_ok and dead_ok, "HUD 实时同步本机角色跳/空闪豆点与阵亡灰置")

	var old_count: int = arena.p1.combo_count
	var old_decay: float = arena.p1.combo_decay
	arena.p1.combo_count = 3
	arena.p1.combo_decay = 2.4
	hud._sync_combo_decay()
	var combo_ok: bool = hud._combo_view.decay_bar.visible and is_equal_approx(hud._combo_view.decay_bar.value, 1.0)
	arena.p1.combo_decay = 1.2
	hud._sync_combo_decay()
	combo_ok = combo_ok and is_equal_approx(hud._combo_view.decay_bar.value, 0.5)
	arena.p1.combo_count = 0
	hud._sync_combo_decay()
	combo_ok = combo_ok and not hud._combo_view.decay_bar.visible
	arena.p1.combo_count = old_count
	arena.p1.combo_decay = old_decay
	hud._sync_combo_decay()
	_expect(qa, combo_ok, "HUD 每帧同步 combo_decay：满窗走表至半程，连击归零后衰减条隐藏")

	var label: Label = hud._lab.hit_telemetry_label
	var old_kind: String = arena.p2.last_hit_kind
	var old_stun: float = arena.p2.hitstun_timer
	var old_state: String = arena.p2.state_name
	arena.p2.last_hit_kind = "beam_tick"
	arena.p2.hitstun_timer = 0.4
	arena.p2.state_name = "hit"
	hud._last_hit_damage = 12.0
	hud._update_training_telemetry()
	var tele_ok: bool = label.text.begins_with("最近受击: 光束持续 12") and label.text.contains("硬直")
	hud.clear_training_hit_telemetry()
	var cleared_ok: bool = label.text == "最近受击: --" and is_zero_approx(hud._last_hit_damage)
	_expect(qa, tele_ok and cleared_ok, "训练场受击遥测显示类型/单次伤害/硬直并可清空回 --")
	arena.p2.last_hit_kind = "launch_air"
	hud._last_hit_damage = 22.0
	hud._update_training_telemetry()
	var after_hit: String = label.text
	hud._training_reset_btn.pressed.emit()
	var reset_ok: bool = label.text == "最近受击: --" and is_zero_approx(hud._last_hit_damage)
	_expect(qa, after_hit.begins_with("最近受击: 挑飞浮空") and reset_ok,
		"训练场重置按钮联动清空受击遥测")
	arena.p2.last_hit_kind = old_kind
	arena.p2.hitstun_timer = old_stun
	arena.p2.state_name = old_state
	arena.match_state = "fighting"
