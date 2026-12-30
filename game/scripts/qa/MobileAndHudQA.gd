extends Node
## v0.11.3–v0.11.5 手机端多指触控、透明度/浮动摇杆、去 PC 键帽、邀请口令、晶柱微血条与结算评级勋章回归测试

var checks: int = 0
var failures: int = 0

func _ready() -> void:
	call_deferred("_run")

func _expect(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("[MOBILE_HUD_QA] PASS  ", msg)
	else:
		failures += 1
		push_error("[MOBILE_HUD_QA] FAIL  " + msg)
		print("[MOBILE_HUD_QA] FAIL  ", msg)

func _check_habit_boundaries() -> void:
	# 只走纯函数，不写入或重置 user://ai_profile.json。
	var raw := {
		"matches_learned": 4, "dodge_left_count": NAN, "dodge_right_count": -1, "dodge_back_count": 1e30,
		"engage_close_count": INF, "engage_mid_count": true, "engage_long_count": "90",
		"combo_len_hist": [false, "4", 1e30, 2], "opening_skill_hist": {"Q": true, "E": "9", "R": INF, "melee": 1e30},
		"domain_count": 0, "domain_hp_sum": 90.0, "extra": NAN,
	}
	var clean := PlayerHabitTracker._sanitize(raw)
	_expect(clean.combo_len_hist == [0, 0, 0, 2] and clean.opening_skill_hist.values().max() == 0.0
			and clean.domain_count == 0 and clean.domain_hp_sum == 0.0 and not clean.has("extra")
			and PlayerHabitTracker.get_opening_tendency(raw).is_empty() and raw.combo_len_hist[1] == "4",
			"镜影清洗混合类型直方图、孤立血量和未知键，保留有效项且不修改原档")
	var sane := true
	for hp in [true, "80", NAN, INF, -1.0, 201.0, 1e30]:
		raw.domain_count = 2
		raw.domain_hp_sum = hp
		for factor: float in [0.85, 1.0, -1.0, NAN, INF, 1e30]:
			var result := PlayerHabitTracker.apply_recency_decay(raw, factor)
			var bias := PlayerHabitTracker.spacing_bias(result)
			sane = sane and result.domain_count == 0 and result.domain_hp_sum == 0.0 \
					and result.matches_learned == 4 and not result.has("extra") and is_finite(bias) and bias == 0.0 \
					and PlayerHabitTracker.get_counter_tip(result).begins_with("暂无明显倾向")
			for key in PlayerHabitTracker.DECAYED_COUNTS:
				sane = sane and result[key] == 0.0
	var missing := PlayerHabitTracker.apply_recency_decay({"matches_learned": NAN, "combo_len_hist": [INF], "opening_skill_hist": false}, 1.0)
	_expect(sane and missing.matches_learned == 0 and missing.combo_len_hist == [0, 0, 0, 0]
			and missing.opening_skill_hist.values().max() == 0.0 and PlayerHabitTracker.spacing_bias(raw) == 0.0
			and PlayerHabitTracker.get_counter_tip(raw).begins_with("暂无明显倾向"),
			"镜影缺键、异常衰减系数、越界领域血量均不产生非有限值、伪倾向或除零")
	var burst := PlayerHabitTracker._merge_match({}, {"dodge_left_count": 30, "combo_len_hist": [0, 3, 0, 0]})
	var next := PlayerHabitTracker._merge_match(burst, {"dodge_left_count": 1, "dodge_right_count": 3})
	var old := PlayerHabitTracker._merge_match(next, {})
	var recent := PlayerHabitTracker._merge_match(old, {"dodge_right_count": 4})
	_expect(burst.dodge_left_count == 4.0 and next.dodge_left_count == 5.0 and next.dodge_right_count == 3.0
			and recent.dodge_right_count > recent.dodge_left_count and recent.combo_len_hist[1] < 3
			and recent.matches_learned == 4 and PlayerHabitTracker.get_counter_tip(recent).contains("右闪"),
			"单局 30 次左闪限重，第四局右闪可反超，缺席的旧连击峰值继续消退")

## v0.15.6 回归：未绑定角色时 HUD 跳/闪同步、连击衰减与受击遥测回落安全默认。
func _check_hud_fallback_defaults() -> void:
	var hud := HUD.new()
	add_child(hud)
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
	remove_child(hud)
	hud.queue_free()
	await get_tree().process_frame
	_expect(move_ok and combo_ok and telemetry_ok and telemetry_stay and damage_ok and heal_ok,
		"HUD 未绑定回落安全默认、受击遥测保持 --，绑定后 hp_changed 掉血捕获单次伤害且回血不覆盖")

## v0.15.6 回归：SkillDisc 就绪闪光、大招光环与「缺蓝」提示。
func _check_skill_disc_states() -> void:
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
	_expect(flash_on and flash_decay and flash_off and mp_ok and mp_restore and halo_ok,
		"SkillDisc 冷却结束就绪闪光缩放、缺蓝警示与恢复、大招满能光环呼吸且未满时熄灭")

## v0.15.6 回归：HudCombo SSS 段位阈值与 sync_decay 衰减条平滑走表。
func _check_combo_rank_and_decay() -> void:
	var ranks_ok: bool = HUD.HudCombo.rank_for_hits(0) == "" and HUD.HudCombo.rank_for_hits(2) == "" \
			and HUD.HudCombo.rank_for_hits(3) == "B" and HUD.HudCombo.rank_for_hits(5) == "A" \
			and HUD.HudCombo.rank_for_hits(10) == "S" and HUD.HudCombo.rank_for_hits(15) == "SS" \
			and HUD.HudCombo.rank_for_hits(20) == "SSS" and HUD.HudCombo.rank_for_hits(99) == "SSS"
	var host := Control.new()
	add_child(host)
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
	_expect(ranks_ok and full_ok and half_ok and zero_ok and window_ok and tint_ok and hidden_ok,
		"HudCombo SSS 段位阈值与 sync_decay 全窗/半程/低值警示/归零隐藏")

## v0.15.6 回归：MinimapRadar 高低差、封闭/开放领域半径回补与锁定目标高亮。
func _check_minimap_radar_regression() -> void:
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
	_expect(ele_ok and domain_ok and lock_ok,
		"MinimapRadar elevation_for 高低差、封闭 17.5m/开放 25.5m 领域半径回补与锁定目标高亮")

## v0.15.6 回归：MobileTouchControls 跳/空闪豆点与「空闪」滞空切换。
func _check_movement_state_dots(tc: MobileTouchControls) -> void:
	tc.set_movement_state(1, 0, true, false, true)
	var air_ok: bool = tc._jumps == 1 and tc._dashes == 0 and tc._can_jump and not tc._can_dodge and tc._airborne
	tc.set_movement_state(2, 1, true, true, false)
	var ground_ok: bool = tc._jumps == 2 and tc._dashes == 1 and tc._can_jump and tc._can_dodge and not tc._airborne
	tc.set_movement_state(0, 0, false, false, false)
	var exhausted_ok: bool = tc._jumps == 0 and tc._dashes == 0 and not tc._can_jump and not tc._can_dodge and not tc._airborne
	tc.set_movement_state(2, 1, true, true, false)
	_expect(air_ok and ground_ok and exhausted_ok,
		"MobileTouchControls 跳/空闪豆点、跳闪灰置与滞空「空闪」状态实时切换")

## v0.15.6 回归：右半屏镜头拖拽死区一次扣除与速度增益有界。
func _check_camera_deadzone(tc: MobileTouchControls) -> void:
	var drags: Array[Vector2] = []
	var on_drag := func(d: Vector2): drags.append(d)
	tc.camera_dragged.connect(on_drag)
	var gain_ok: bool = is_equal_approx(MobileTouchControls.look_gain(0.0), 0.72) \
			and is_equal_approx(MobileTouchControls.look_gain(1400.0), 1.08)
	var gain_prev := -1.0
	for s in [0.0, 80.0, 200.0, 500.0, 1150.0, 1400.0]:
		var g := MobileTouchControls.look_gain(s)
		if g < gain_prev - 0.001:
			gain_ok = false
		gain_prev = g
	var right := Vector2(tc.size.x * 0.72, tc.size.y * 0.42)
	var down := InputEventScreenTouch.new()
	down.index = 30
	down.pressed = true
	down.position = tc.get_global_transform_with_canvas() * right
	tc._input(down)
	var sub_slop := InputEventScreenDrag.new()
	sub_slop.index = 30
	sub_slop.position = down.position + Vector2(3.0, 0.0)
	sub_slop.relative = Vector2(3.0, 0.0)
	tc._input(sub_slop)
	var no_emit_inside: bool = drags.is_empty() and not tc._cam_committed \
			and tc._cam_drag_dist <= MobileTouchControls.LOOK_DEADZONE + 0.01
	var cross := InputEventScreenDrag.new()
	cross.index = 30
	cross.position = down.position + Vector2(8.0, 0.0)
	cross.relative = Vector2(5.0, 0.0)
	tc._input(cross)
	var emitted_after: bool = drags.size() == 1 and tc._cam_committed \
			and tc._cam_drag_dist > MobileTouchControls.LOOK_DEADZONE
	var bounded: bool = emitted_after and drags[0].x >= 3.0 * 0.72 - 0.01 and drags[0].x <= 3.0 * 1.08 + 0.01
	var up := InputEventScreenTouch.new()
	up.index = 30
	up.pressed = false
	up.position = cross.position
	tc._input(up)
	var cleared: bool = tc._cam_finger == -1 and not tc._cam_committed and tc._cam_drag_dist == 0.0
	tc.camera_dragged.disconnect(on_drag)
	tc.reset_touches()
	_expect(gain_ok and no_emit_inside and bounded and cleared,
		"右半屏镜头拖拽死区一次扣除、[0.72,1.08] 有界速度增益，抬手复位")

## v0.15.6 回归：HUD 每帧接线——触控跳/闪、连击衰减走表与训练场受击遥测。
func _check_hud_sync_wiring(arena: ArenaMain) -> void:
	var hud := arena.hud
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
	_expect(labels_ok, "训练场受击遥测 8 类中文标签完整映射，未知类型回落空串")
	hud.set_training_visible(true)
	var old_jumps := arena.p1.jumps_left
	var old_dashes := arena.p1.air_dashes_left
	var was_dead := arena.p1.is_dead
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
	_expect(jump_ok and dead_ok, "HUD 实时同步本机角色跳/空闪豆点与阵亡灰置")

	var old_count := arena.p1.combo_count
	var old_decay := arena.p1.combo_decay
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
	_expect(combo_ok, "HUD 每帧同步 combo_decay：满窗走表至半程，连击归零后衰减条隐藏")

	var label: Label = hud._lab.hit_telemetry_label
	var old_kind: String = arena.p2.last_hit_kind
	var old_stun := arena.p2.hitstun_timer
	var old_state: String = arena.p2.state_name
	arena.p2.last_hit_kind = "beam_tick"
	arena.p2.hitstun_timer = 0.4
	arena.p2.state_name = "hit"
	hud._last_hit_damage = 12.0
	hud._update_training_telemetry()
	var tele_ok: bool = label.text.begins_with("最近受击: 光束持续 12") and label.text.contains("硬直")
	hud.clear_training_hit_telemetry()
	var cleared_ok: bool = label.text == "最近受击: --" and is_zero_approx(hud._last_hit_damage)
	_expect(tele_ok and cleared_ok, "训练场受击遥测显示类型/单次伤害/硬直并可清空回 --")
	arena.p2.last_hit_kind = "launch_air"
	hud._last_hit_damage = 22.0
	hud._update_training_telemetry()
	var after_hit: String = label.text
	hud._training_reset_btn.pressed.emit()
	var reset_ok: bool = label.text == "最近受击: --" and is_zero_approx(hud._last_hit_damage)
	_expect(after_hit.begins_with("最近受击: 挑飞浮空") and reset_ok,
		"训练场重置按钮联动清空受击遥测")
	arena.p2.last_hit_kind = old_kind
	arena.p2.hitstun_timer = old_stun
	arena.p2.state_name = old_state
	arena.match_state = "fighting"

func _touch(tc: MobileTouchControls, finger: int, pos: Vector2, pressed: bool = true) -> void:
	var event := InputEventScreenTouch.new()
	event.index = finger
	event.position = tc.get_global_transform_with_canvas() * pos
	event.pressed = pressed
	tc._input(event)

func _drag(tc: MobileTouchControls, finger: int, pos: Vector2, delta: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = finger
	event.position = tc.get_global_transform_with_canvas() * (pos + delta)
	event.relative = delta
	tc._input(event)

func _check_touch_interruptions(tc: MobileTouchControls, moves: Array[Vector2], acts: Array[String], drags: Array[Vector2]) -> void:
	var initial := tc.size
	var haptics := GameState.is_haptics_enabled()
	GameState.apply_haptics_enabled(false)
	var edge := Vector2(2.0, initial.y - 2.0)
	var camera := initial * Vector2(0.68, 0.38)
	var attack := Vector2(1158, 608)
	var skill := Vector2(1034, 634)
	for cause in ["resized", "后台暂停", "切换缩放"]:
		GameState.set_touch_prefs(1, true, 1)
		var old_drags := drags.size()
		var old_actions := acts.size()
		_touch(tc, 3, edge)
		var neutral := tc.get_stick_vector() == Vector2.ZERO
		_drag(tc, 3, edge, Vector2(64, -12))
		# 旧逻辑会把 44%–50% 带内的第二指当成相机，导致真正的视角手指失效。
		_touch(tc, 4, initial * Vector2(0.47, 0.7))
		_touch(tc, 5, camera)
		_touch(tc, 5, camera, false) # 留下首击，验证中断同时清除双击回正的时间窗
		_touch(tc, 5, camera)
		_touch(tc, 6, attack)
		var releases_ok := true
		for _tap in range(12):
			_touch(tc, 7, skill)
			_touch(tc, 7, Vector2(-1, -1), false)
			releases_ok = releases_ok and not tc._button_fingers.has(7) and tc._button_fingers.get(6) == "attack"
		_touch(tc, 7, skill)
		_drag(tc, 5, camera, Vector2(44, -6))
		GameState.set_touch_prefs(2, true, 1) # 只改透明度不能断触
		var armed: bool = neutral and releases_ok and tc._stick_finger == 3 and tc.get_stick_vector().length() > 0.5 \
				and tc._cam_finger == 5 and drags.size() == old_drags + 1 and acts.size() == old_actions + 14 \
				and tc._button_fingers.get(6) == "attack" and tc._button_fingers.get(7) == "skill_q"
		var old_moves := moves.size()
		match cause:
			"resized":
				tc.size = initial + Vector2(36, 8)
			"后台暂停":
				tc.notification(NOTIFICATION_APPLICATION_PAUSED)
				_touch(tc, 8, attack)
				tc.notification(NOTIFICATION_APPLICATION_RESUMED)
			"切换缩放":
				GameState.set_touch_prefs(2, true, 2)
		var cleared := tc._stick_finger == -1 and tc._cam_finger == -1 and tc._button_fingers.is_empty() \
				and tc._action_pulses.is_empty() and tc._last_cam_tap_ms == 0 and tc._cam_drag_dist == 0.0 \
				and tc._get_active_stick_center() == tc.get_stick_center() and tc.get_stick_vector() == Vector2.ZERO
		for id in range(3, 8):
			_drag(tc, id, camera, Vector2(60, 0))
			_touch(tc, id, Vector2(-1, -1), false)
		_expect(armed and cleared and moves.size() == old_moves + 1 and moves.back() == Vector2.ZERO
				and acts.size() == old_actions + 14 and drags.size() == old_drags + 1
				and tc.get_stick_vector() == Vector2.ZERO, cause + "中断浮动摇杆、多指连点与视角，仅归零一次，迟到拖动和松手无效")
		tc.size = initial
		tc.reset_touches()
	GameState.apply_haptics_enabled(haptics)

func _check_e_tooltips(hud: HUD) -> void:
	var disc := hud.skill_cards.get("E", {}).get("disc") as HUD.SkillDisc
	var fighter := hud._local_fighter
	_expect(disc != null and fighter != null, "PC 模式 E 槽已绑定本地角色")
	if disc == null or fighter == null:
		return
	# 同帧切换并还原，避免战斗逻辑读到临时角色。
	var original_id := fighter.char_id
	var labels := {"whale": "鲸潮破阵", "claude": "赤印封禁", "chatgpt": "白翼音爆", "gemini": "星穹新星"}
	var key := hud._format_disc_keys("skill_e", 1)
	for id: String in labels:
		fighter.char_id = id
		hud._refresh_keybind_labels()
		var label := str(CombatFeelConfig.get_skill_profile(id, "E").get("label", ""))
		_expect(label == labels[id] and disc.tooltip_text.contains(label)
			and disc.key_text == key and disc.tooltip_text.contains(key),
			"%s 的 E 槽提示包含当前键位和「%s」" % [id, labels[id]])
		_expect(is_equal_approx(disc.diameter, 68.0) and disc.size.is_equal_approx(Vector2(68, 68))
			and disc.get_combined_minimum_size().is_equal_approx(Vector2(68, 68)),
			"%s 的 E 圆盘直径、实际尺寸和最小尺寸保持 68px" % id)
	fighter.char_id = original_id
	hud._refresh_keybind_labels()

func _check_giant_radar(arena: ArenaMain) -> void:
	var hud := arena.hud
	var radar := hud._minimap
	_expect(radar != null, "HUD 已创建战术雷达")
	if radar == null:
		return
	# 暂停 ArenaMain 每 50ms 的快照同步，HUD 仍正常绘制。
	var was_processing := arena.is_processing()
	arena.set_process(false)
	var draws: Array[bool] = []
	var on_draw := func(): draws.append(true)
	radar.draw.connect(on_draw)
	var center := Vector3(28, 0, 12)
	var snapshots := [
		{"active": true, "center": center, "radius": 17.5, "closed": true},
		{"active": true, "center": center, "radius": 17.5, "closed": false},
		{"active": true, "center": Vector3(44, 0, 12), "radius": 17.5, "closed": false},
		{"active": false},
	]
	var stages := ["封闭偏心圈", "切换开放圈", "开放圈与场界相交", "领域结束"]
	for i in range(snapshots.size()):
		var info: Dictionary = snapshots[i]
		draws.clear()
		hud.update_minimap(GameState.ARENA_RADIUS_GIANT, [arena.p1, arena.p2], arena.p1, info, [])
		await get_tree().process_frame
		_expect(radar.is_visible_in_tree() and not draws.is_empty()
			and is_equal_approx(radar.arena_r, GameState.ARENA_RADIUS_GIANT),
			"GIANT %s时雷达可见并触发绘制" % stages[i])
		_expect(radar.domain_active == info.active and radar.domain_closed == info.get("closed", true)
			and radar.domain_center == info.get("center", Vector3.ZERO)
			and is_equal_approx(radar.domain_radius, info.get("radius", 0.0)),
			"GIANT %s后领域开关、封闭状态、圆心与半径同步" % stages[i])
	radar.draw.disconnect(on_draw)
	arena.set_process(was_processing)

func _check_giant_domain_badges(arena: ArenaMain) -> void:
	var hud := arena.hud
	# 暂停 ArenaMain 每帧领域同步，避免手动设置的徽章被无领域时的 clear 覆盖。
	var was_processing := arena.is_processing()
	arena.set_process(false)
	var old_scale: int = int(GameState.arena_scale_mode)
	var old_barrier: int = int(GameState.domain_barrier_mode)
	GameState.arena_scale_mode = GameState.ArenaScaleMode.GIANT
	GameState.domain_barrier_mode = GameState.DomainBarrierMode.CLOSED
	# 镜像 ArenaMain 生产文案：结界外「已脱离封闭结界范围」、阵主「【…·封闭结界】阵主」、barrier_tag「封闭」。
	hud.set_domain_badge(arena.p1.fighter_slot, "【鲸潮·封闭结界】阵主", Color("#39C6FF"), 6.0, "封闭")
	hud.set_domain_badge(arena.p2.fighter_slot, "已脱离封闭结界范围", Color(0.62, 0.68, 0.76), 6.0, "封闭")
	await get_tree().process_frame
	await get_tree().process_frame
	var owner_badge := hud.p1_domain_badge
	var outside_badge := hud.p2_domain_badge
	var owner_text := owner_badge.get_node("DomainText") as Label
	var outside_text := outside_badge.get_node("DomainText") as Label
	_expect(owner_badge.visible and owner_text.text == "[封闭] 阵主 · 6.0s",
		"GIANT 封闭阵主紧凑徽章文案 [封闭] 阵主")
	_expect(outside_badge.visible and outside_text.text == "[封闭] 结界外 · 6.0s",
		"GIANT 封闭结界外紧凑徽章文案 [封闭] 结界外")
	# 角色名 Rect2 与徽章 Rect2 零重叠（FighterHeader 布局保证 NAME_GAP 或分行）。
	var overlap_ok := true
	for badge: PanelContainer in [owner_badge, outside_badge]:
		var header := badge.get_parent() as HUD.FighterHeader
		if header == null or header.title == null or header.size.x <= 0.0:
			overlap_ok = false
			continue
		var name_rect: Rect2 = header.title.get_global_rect()
		var badge_rect: Rect2 = badge.get_global_rect()
		var text_rect: Rect2 = (badge.get_node("DomainText") as Label).get_global_rect()
		if name_rect.intersects(badge_rect) or name_rect.intersects(text_rect):
			overlap_ok = false
	_expect(overlap_ok, "GIANT 封闭徽章与角色名 Rect2 零重叠")
	# 开放领域出圈文案变体。
	hud.set_domain_badge(arena.p2.fighter_slot, "已脱离开放领域范围", Color(0.62, 0.68, 0.76), 4.0, "开放")
	await get_tree().process_frame
	_expect(outside_text.text == "[开放] 领域外 · 4.0s", "开放领域外紧凑徽章文案 [开放] 领域外")
	hud.clear_domain_badges()
	_expect(not owner_badge.visible and not outside_badge.visible, "clear_domain_badges 隐藏双方领域徽章")
	GameState.arena_scale_mode = old_scale
	GameState.domain_barrier_mode = old_barrier
	arena.set_process(was_processing)

## 领域开场横幅按槽位汇总 + 顶栏 KO 置灰/复活还原回归（v0.11.6）
func _check_intro_barrier_and_ko(arena: ArenaMain) -> void:
	var hud := arena.hud
	var p1 := arena.p1
	var p2 := arena.p2
	var p3 := FighterController.new()
	var p4 := FighterController.new()
	p3.is_local_player = false
	p4.is_local_player = false
	p3.fighter_slot = 2
	p4.fighter_slot = 3
	var old_p1_mode: int = p1.domain_barrier_mode
	var old_p2_mode: int = p2.domain_barrier_mode
	var roster: Array[FighterController] = [p1, p2, p3, p4]
	var closed := GameState.DomainBarrierMode.CLOSED
	var open := GameState.DomainBarrierMode.OPEN
	var cases := [
		[[closed, closed, closed, closed], "封闭结界"],
		[[open, open, open, open], "开放领域"],
		[[closed, open, closed, open], "混合领域"],
	]
	var intro_ok := true
	for c: Array in cases:
		var modes: Array = c[0]
		for i in range(4):
			roster[i].domain_barrier_mode = int(modes[i])
		hud.bind_all_fighters(roster)
		var txt := hud._intro_barrier_text()
		if txt != str(c[1]):
			intro_ok = false
	_expect(intro_ok, "领域开场横幅按槽位汇总：4P 全封闭/全开放/混合封闭+开放分别输出 封闭结界/开放领域/混合领域")
	# 双人局顶栏 KO 置灰与复活还原
	hud.bind_fighters(p1, p2)
	var header: Control = hud.p1_name.get_parent() as Control
	var base := hud._p1_base_title
	var bars: Array = [hud.p1_hp, hud.p1_mp, hud.p1_ult]
	var ko_gray := Color(0.58, 0.62, 0.68, 0.72)
	p1.is_dead = true
	p1.hp = 0.0
	HUD.HudRoster.sync_top_bar_ko(header, hud.p1_name, bars, p1, base)
	var ko_ok := hud.p1_name.text == base + " [KO]" and header.modulate == ko_gray \
			and hud.p1_hp.modulate == ko_gray and hud.p1_mp.modulate == ko_gray and hud.p1_ult.modulate == ko_gray
	p1.is_dead = false
	p1.hp = p1.max_hp
	HUD.HudRoster.sync_top_bar_ko(header, hud.p1_name, bars, p1, base)
	var revive_ok := hud.p1_name.text == base and header.modulate == Color.WHITE \
			and hud.p1_hp.modulate == Color.WHITE and hud.p1_mp.modulate == Color.WHITE and hud.p1_ult.modulate == Color.WHITE
	_expect(ko_ok and revive_ok, "顶栏 KO：阵亡时姓名加 [KO] 且头部与三根血条灰化，复活后标题与调制色完整还原")
	p1.domain_barrier_mode = old_p1_mode
	p2.domain_barrier_mode = old_p2_mode
	p3.free()
	p4.free()

func _touch_circles_clear(tc: MobileTouchControls, safe: Rect2) -> bool:
	if tc._aux_buttons.size() != 4 or tc._skill_hit_circles.size() != 5:
		return false
	var centers: Array[Vector2] = [tc.get_stick_center()]
	var radii: Array[float] = [tc._stick_hit_radius()]
	for btn in tc._aux_buttons:
		if tc._hit_test_action(btn.center) != btn.action:
			return false
		centers.append(btn.center)
		radii.append(btn.radius + MobileTouchControls.AUX_HIT_PADDING)
	for key in tc._skill_hit_circles:
		var disc: Dictionary = tc._skill_hit_circles[key]
		if tc._hit_test_action(disc.center) != key:
			return false
		centers.append(disc.center)
		radii.append(disc.radius)
	for i in range(centers.size()):
		var pad := Vector2.ONE * radii[i]
		if not centers[i].is_finite() or not is_finite(radii[i]) or radii[i] <= 0.0 \
				or not safe.encloses(Rect2(centers[i] - pad, pad * 2.0)):
			return false
		for j in range(i):
			if centers[i].distance_to(centers[j]) <= radii[i] + radii[j]:
				return false
	return true

func _check_wide_touch_layout(hud: HUD) -> void:
	var tc := hud.touch_controls
	var old_scale := GameState.touch_scale_level
	var old_floating := GameState.touch_floating_stick
	var old_cycle := tc._show_cycle_target
	tc.set_target_switch_visible(true)
	var safe := hud._safe_root.get_rect()
	var screen := Rect2(Vector2.ZERO, Vector2(1600, 720))
	for level in range(3):
		GameState.set_touch_prefs(GameState.touch_opacity_level, false, level)
		_expect(tc.size.is_equal_approx(screen.size) and screen.encloses(safe)
				and is_equal_approx(tc._touch_scale, [0.85, 1.0, 1.15][level]) and _touch_circles_clear(tc, safe),
				"1600×720 缩放档 %d 摇杆、4 个副按钮、5 个 HUD 技能盘热区均在安全区内，45 对圆无交叠" % level)
	tc.set_target_switch_visible(old_cycle)
	GameState.set_touch_prefs(GameState.touch_opacity_level, old_floating, old_scale)

## AirChargeBadge：豆点文案、双分辨率触控布局零重叠、特写/结算跟随隐藏。
func _check_air_charge_badge(arena: ArenaMain) -> void:
	var hud := arena.hud
	_expect(hud.air_badge != null and hud.air_badge_label != null, "HUD 已创建 AirChargeBadge 与标签")
	if hud.air_badge == null or hud.air_badge_label == null:
		return
	hud.update_air_charges(1, 2, 0, 1)
	_expect(hud.air_badge_label.text == "连跳 ●○  空闪 ○", "update_air_charges(1,2,0,1) 文本为 连跳 ●○  空闪 ○")
	hud.update_air_charges(0, 2, 0, 1)
	var empty_color: Color = hud.air_badge_label.get_theme_color("font_color")
	hud.update_air_charges(2, 2, 1, 1)
	_expect(hud.air_badge_label.text == "连跳 ●●  空闪 ●" and empty_color.is_equal_approx(Color(1.0, 0.82, 0.45)),
		"满配额豆点文本正确，跳数耗尽时标签转警示金色")
	# 1280×720 与 1600×720 触控模式：徽章在视口内，且与锁定徽章/键位钮/雷达/左摇杆热区零重叠。
	var win := get_window()
	var old_size: Vector2i = win.size
	var old_scale_size: Vector2i = win.content_scale_size
	var old_mode: int = int(GameState.touch_control_mode)
	GameState.set_touch_control_mode(GameState.TouchControlMode.ALWAYS_ON)
	for res: Vector2i in [Vector2i(1280, 720), Vector2i(1600, 720)]:
		win.size = res
		win.content_scale_size = res
		await get_tree().process_frame
		await get_tree().process_frame
		var vp: Vector2 = hud.get_viewport().get_visible_rect().size
		var rect: Rect2 = hud.air_badge.get_global_rect()
		var in_view: bool = rect.position.x >= 0.0 and rect.position.y >= 0.0 and rect.end.x <= vp.x and rect.end.y <= vp.y
		var overlap := false
		for other: Control in [hud.lock_badge, hud.keybind_btn, hud._minimap]:
			if other != null and rect.intersects(other.get_global_rect()):
				overlap = true
		var tc := hud.touch_controls
		if tc != null:
			var c: Vector2 = tc.get_stick_center()
			var r: float = MobileTouchControls.STICK_HIT_RADIUS * tc._touch_scale
			if rect.intersects(Rect2(c - Vector2(r, r), Vector2(r * 2.0, r * 2.0))):
				overlap = true
		_expect(in_view and not overlap,
			"%dx%d 触控 AirChargeBadge 在视口内且与锁定徽章/键位钮/雷达/左摇杆热区零重叠" % [res.x, res.y])
		if res.x == 1600:
			_check_wide_touch_layout(hud)
	win.size = old_size
	win.content_scale_size = old_scale_size
	GameState.set_touch_control_mode(old_mode)
	await get_tree().process_frame
	# 领域特写暗场 / KO 特写期间跟随隐藏，结束后恢复。
	hud.set_cutin_dim(true)
	var dim_hidden := not hud.air_badge.visible
	hud.set_cutin_dim(false)
	var dim_restored := hud.air_badge.visible
	hud.set_cinematic_ko(true)
	var ko_hidden := not hud.air_badge.visible
	hud.set_cinematic_ko(false)
	_expect(dim_hidden and dim_restored and ko_hidden and hud.air_badge.visible,
		"领域特写暗场与 KO 特写期间 AirChargeBadge 跟随隐藏并恢复")

func _run() -> void:
	await get_tree().process_frame
	_check_habit_boundaries()
	await _check_hud_fallback_defaults()
	_check_skill_disc_states()
	_check_combo_rank_and_decay()
	_check_minimap_radar_regression()

	# 1. GameState 触控模式枚举与信号
	var orig_mode: int = int(GameState.touch_control_mode)
	var orig_opacity: int = int(GameState.touch_opacity_level)
	var orig_floating: bool = bool(GameState.touch_floating_stick)
	var orig_scale: int = int(GameState.touch_scale_level)
	var mode_events: Array = []
	var cb := func(active: bool): mode_events.append(active)
	if GameState.has_signal("touch_mode_changed"):
		GameState.touch_mode_changed.connect(cb)
	GameState.set_touch_control_mode(GameState.TouchControlMode.ALWAYS_ON)
	_expect(GameState.is_touch_controls_active() == true, "GameState ALWAYS_ON 激活触控")
	GameState.set_touch_control_mode(GameState.TouchControlMode.ALWAYS_OFF)
	_expect(GameState.is_touch_controls_active() == false, "GameState ALWAYS_OFF 关闭触控")
	_expect(mode_events.size() >= 2 and mode_events[0] == true and mode_events[1] == false, "GameState touch_mode_changed 信号按序触发")
	if GameState.has_signal("touch_mode_changed") and GameState.touch_mode_changed.is_connected(cb):
		GameState.touch_mode_changed.disconnect(cb)

	# 2. SettingsPanel 触控按钮循环与恢复默认（备份并还原 user://settings.cfg 不污染本机配置）
	var cfg_abs := ProjectSettings.globalize_path(SettingsPanel.SAVE_PATH)
	var had_cfg := FileAccess.file_exists(SettingsPanel.SAVE_PATH)
	var cfg_backup := FileAccess.get_file_as_bytes(SettingsPanel.SAVE_PATH) if had_cfg else PackedByteArray()
	var orig_haptics := GameState.is_haptics_enabled()
	var orig_device := AudioManager.output_device_pref
	GameState.apply_haptics_enabled(true)
	var haptic_events: Array[bool] = []
	var haptic_cb := func(enabled: bool): haptic_events.append(enabled)
	GameState.haptics_changed.connect(haptic_cb)
	GameState.set_haptics_enabled(false)
	GameState.set_haptics_enabled(true)
	GameState.haptics_changed.disconnect(haptic_cb)
	_expect(haptic_events == [false, true], "触觉震动信号按关闭、开启顺序触发")

	var sp := SettingsPanel.new()
	add_child(sp)
	await get_tree().process_frame
	var hbtn := sp.find_child("HapticsButton", true, false) as Button
	_expect(hbtn != null, "SettingsPanel 包含 HapticsButton")
	if hbtn != null:
		GameState.set_haptics_enabled(false)
		_expect(hbtn.text == "触觉震动: 关", "外部关闭触觉震动同步按钮")
		hbtn.pressed.emit()
		_expect(GameState.is_haptics_enabled() and hbtn.text == "触觉震动: 开", "按钮开启触觉震动")
		hbtn.pressed.emit()
		_expect(not GameState.is_haptics_enabled() and hbtn.text == "触觉震动: 关", "按钮关闭触觉震动")
		GameState.apply_haptics_enabled(true)
		sp.load_settings()
		_expect(not GameState.is_haptics_enabled() and hbtn.text == "触觉震动: 关", "重新加载保留关闭状态")
		var narrow := SubViewport.new()
		narrow.size = Vector2i(360, 640)
		add_child(narrow)
		for host: Node in [narrow, self]:
			sp.get_parent().remove_child(sp)
			_expect(not GameState.haptics_changed.is_connected(sp._sync_haptics_btn), "设置离树时断开震动监听")
			GameState.apply_haptics_enabled(true)
			host.add_child(sp)
			_expect(sp.haptics_btn == hbtn and hbtn.text == "触觉震动: 开", "重新挂树立即同步震动状态")
			sp.open_panel()
			GameState.apply_haptics_enabled(false)
			_expect(sp.visible and hbtn.text == "触觉震动: 关", "打开设置后震动按钮继续响应")
			sp.visible = false
		narrow.free()
	var tbtn := sp.find_child("TouchModeButton", true, false) as Button
	var tsbtn := sp.find_child("TouchScaleButton", true, false) as Button
	_expect(tbtn != null, "SettingsPanel 包含 TouchModeButton")
	GameState.set_touch_control_mode(GameState.TouchControlMode.ALWAYS_ON)
	var touch_footer: String = sp._footer_label.text
	GameState.set_touch_control_mode(GameState.TouchControlMode.ALWAYS_OFF)
	var pc_footer: String = sp._footer_label.text
	_expect(touch_footer == SettingsPanel.FOOTER_TEXT_TOUCH and not touch_footer.contains("F1") and not touch_footer.contains("Esc")
		and pc_footer == SettingsPanel.FOOTER_TEXT_PC and pc_footer.contains("F1") and pc_footer.contains("Esc"),
		"设置页脚随外部触控切换显示操作说明或恢复 F1 / Esc")
	if tbtn != null:
		GameState.set_touch_control_mode(GameState.TouchControlMode.AUTO)
		sp.open_panel()
		tbtn.pressed.emit()
		_expect(int(GameState.touch_control_mode) == int(GameState.TouchControlMode.ALWAYS_ON), "SettingsPanel 点击循环 AUTO -> ALWAYS_ON")
		tbtn.pressed.emit()
		_expect(int(GameState.touch_control_mode) == int(GameState.TouchControlMode.ALWAYS_OFF), "SettingsPanel 点击循环 ALWAYS_ON -> ALWAYS_OFF")
		var scale_btn_ok := tsbtn != null
		if tsbtn != null:
			GameState.set_touch_prefs(GameState.touch_opacity_level, GameState.touch_floating_stick, 1)
			tsbtn.pressed.emit()
			var s2_ok := int(GameState.touch_scale_level) == 2 and GameState.get_touch_scale_label() == "按键 大"
			tsbtn.pressed.emit()
			var s0_ok := int(GameState.touch_scale_level) == 0 and GameState.get_touch_scale_label() == "按键 小"
			scale_btn_ok = s2_ok and s0_ok
		_expect(scale_btn_ok, "SettingsPanel TouchScaleButton 循环 标准 -> 大 -> 小 并更新按钮标签")
		var device_btn := sp.find_child("OutputDeviceButton", true, false) as Button
		var unavailable := OS.has_feature("mobile") or DisplayServer.get_name() == "headless" or AudioServer.get_driver_name() == "Dummy"
		var device_ok := device_btn != null and device_btn.disabled == unavailable and not device_btn.text.is_empty()
		if unavailable and device_btn != null:
			AudioManager.set_output_device_pref("Default", false)
			device_btn.pressed.emit()
			device_ok = device_ok and AudioManager.output_device_pref == "Default"
		sp.restore_defaults()
		_expect(GameState.is_haptics_enabled() and hbtn != null and hbtn.text == "触觉震动: 开", "恢复默认开启触觉震动")
		var saved := ConfigFile.new()
		_expect(saved.load(SettingsPanel.SAVE_PATH) == OK and saved.get_value(SettingsPanel.CFG_SECTION, "haptics_enabled", false) == true, "默认触觉震动状态已保存")
		_expect(device_ok and AudioManager.output_device_pref == "Auto"
				and saved.get_value(AudioManager.AUDIO_SETTINGS_SECTION, "output_device", "") == "Auto",
				"输出设备按钮按平台启用，禁用时直接发信号也无效，恢复默认后内存和配置均为自动")
		_expect(int(GameState.touch_control_mode) == int(GameState.TouchControlMode.AUTO) and int(GameState.touch_scale_level) == 1, "SettingsPanel restore_defaults 复位为 AUTO 且触控缩放为标准")
		sp.close_panel()
	if AudioManager.output_device_pref != orig_device:
		AudioManager.set_output_device_pref(orig_device, false)
	GameState.apply_haptics_enabled(orig_haptics)
	sp.queue_free()
	await get_tree().process_frame
	if had_cfg:
		var wf := FileAccess.open(SettingsPanel.SAVE_PATH, FileAccess.WRITE)
		if wf != null:
			wf.store_buffer(cfg_backup)
			wf.close()
	elif FileAccess.file_exists(SettingsPanel.SAVE_PATH):
		DirAccess.remove_absolute(cfg_abs)

	# 3. MobileTouchControls 严格多指隔离并发测试（手指0拖摇杆 + 手指1按闪避 + 手指2右半屏滑视角）
	var mtc := MobileTouchControls.new()
	mtc.size = Vector2(1280, 720)
	add_child(mtc)
	await get_tree().process_frame
	mtc.set_controls_active(true)
	mtc.set_skill_disc_rects({
		"attack": Rect2(Vector2(1110, 560), Vector2(96, 96)),
		"skill_q": Rect2(Vector2(1000, 600), Vector2(68, 68)),
	})
	var moves: Array[Vector2] = []
	var acts: Array[String] = []
	var drags: Array[Vector2] = []
	mtc.move_vector_changed.connect(func(v: Vector2): moves.append(v))
	mtc.action_triggered.connect(func(a: String): acts.append(a))
	mtc.camera_dragged.connect(func(d: Vector2): drags.append(d))

	var sc := mtc.get_stick_center()
	var t0_down := InputEventScreenTouch.new()
	t0_down.index = 0; t0_down.pressed = true; t0_down.position = sc + Vector2(52, -18)
	mtc._input(t0_down)
	_expect(mtc.get_stick_vector().length() > 0.5 and mtc.get_stick_vector().x > 0.4, "多指测试：手指0推摇杆输出有效模拟方向")

	var t1_down := InputEventScreenTouch.new()
	t1_down.index = 1; t1_down.pressed = true; t1_down.position = Vector2(1158, 608)
	mtc._input(t1_down)
	_expect(acts.has("attack"), "多指测试：按住摇杆同时手指1点普攻成功触发")

	var t2_down := InputEventScreenTouch.new()
	t2_down.index = 2; t2_down.pressed = true; t2_down.position = Vector2(820, 320)
	mtc._input(t2_down)
	var t2_drag := InputEventScreenDrag.new()
	t2_drag.index = 2; t2_drag.position = Vector2(860, 305); t2_drag.relative = Vector2(40, -15)
	mtc._input(t2_drag)
	_expect(drags.size() >= 1 and drags[0].x > 30.0, "多指测试：手指2右半屏滑动触发视角增量且不打断摇杆")
	_expect(mtc.get_stick_vector().length() > 0.5, "多指测试：并发滑动后摇杆仍保持活跃")

	mtc.reset_touches()
	_expect(mtc.get_stick_vector() == Vector2.ZERO, "MobileTouchControls.reset_touches 清空全部活跃手指并归零摇杆")
	var initial_size := mtc.size
	for cause in ["隐藏", "缩放", "取消"]:
		mtc._input(t0_down)
		mtc._input(t1_down)
		_expect(mtc.get_stick_vector() != Vector2.ZERO and mtc._button_fingers.get(1) == "attack", cause + "前摇杆和普攻同时按住")
		var move_count := moves.size()
		var action_count := acts.size()
		match cause:
			"隐藏":
				mtc.hide()
			"缩放":
				mtc.size = initial_size + Vector2(16, 8)
			"取消":
				for down in [t0_down, t1_down]:
					var cancel := down.duplicate() as InputEventScreenTouch
					cancel.canceled = true
					mtc._input(cancel)
		_expect(mtc._stick_finger == -1 and mtc._button_fingers.is_empty()
			and mtc.get_stick_vector() == Vector2.ZERO and moves.size() == move_count + 1
			and moves.back() == Vector2.ZERO, cause + "释放按住状态并仅发送一次归零")
		mtc.show()
		mtc.size = initial_size
		var stale := InputEventScreenDrag.new()
		stale.index = 0
		stale.position = t0_down.position
		mtc._input(stale)
		mtc._process(0.5)
		_expect(moves.size() == move_count + 1 and acts.size() == action_count
			and mtc.get_stick_vector() == Vector2.ZERO, cause + "后残留拖动不产生幽灵输入")
		mtc.reset_touches()

	var t2_up := InputEventScreenTouch.new()
	t2_up.index = 2
	t2_up.pressed = false
	t2_up.position = t2_down.position
	mtc._input(t2_down)
	mtc._input(t2_up)
	mtc._input(t2_down)
	mtc._input(t2_drag)
	t2_up.position = t2_drag.position
	mtc._input(t2_up)
	var cam_drag_ok := not acts.has("camera_recenter")
	mtc.reset_touches()
	t2_up.position = t2_down.position
	mtc._input(t2_down)
	mtc._input(t2_up)
	var single_ok := not acts.has("camera_recenter")
	mtc._input(t2_down)
	mtc._input(t2_up)
	_expect(cam_drag_ok and single_ok and acts.count("camera_recenter") == 1,
		"右侧空白区单击或点按后拖动超过 30px 不回正，快速双击仅回正一次")

	# 3.0b 跳跃 / 闪避副按键交替触发：闪避按住时另一指立即点跳跃双触发，同指快速交替不互锁（v0.11.6）
	var jump_btn: Dictionary = {}
	var dodge_btn: Dictionary = {}
	for btn: Dictionary in mtc._aux_buttons:
		if str(btn["action"]) == "jump":
			jump_btn = btn
		elif str(btn["action"]) == "dodge":
			dodge_btn = btn
	var alt_ok := not jump_btn.is_empty() and not dodge_btn.is_empty()
	if alt_ok:
		var acts_before := acts.size()
		_touch(mtc, 8, dodge_btn["center"])
		_touch(mtc, 9, jump_btn["center"])
		var both_held: bool = mtc._button_fingers.get(8) == "dodge" and mtc._button_fingers.get(9) == "jump"
		_touch(mtc, 8, dodge_btn["center"], false)
		_touch(mtc, 9, jump_btn["center"], false)
		for tap_action: String in ["jump", "dodge", "jump"]:
			var center: Vector2 = jump_btn["center"] if tap_action == "jump" else dodge_btn["center"]
			_touch(mtc, 8, center)
			_touch(mtc, 8, center, false)
		alt_ok = both_held and mtc._button_fingers.is_empty() and mtc._stick_finger == -1 \
				and acts.size() == acts_before + 5 \
				and acts.slice(acts_before) == ["dodge", "jump", "jump", "dodge", "jump"]
	_expect(alt_ok, "跳跃/闪避副按键：闪避按住时另一指跳跃双触发，同指跳闪跳交替按序透传且无互锁残留")
	mtc.reset_touches()

	# 3.1 触控透明度 3 档与浮动摇杆落盘/归零/回位（v0.11.3）
	var expected_alphas: Array[float] = [1.0, 0.8, 0.58]
	var expected_labels: Array[String] = ["透明 100%", "透明 80%", "透明 58%"]
	var opacity_sync_ok := true
	for lv in range(3):
		GameState.set_touch_prefs(lv, false)
		opacity_sync_ok = opacity_sync_ok and int(GameState.touch_opacity_level) == lv and is_equal_approx(mtc.modulate.a, expected_alphas[lv]) and is_equal_approx(mtc.modulate.a, float(GameState.get_touch_opacity_alpha())) and GameState.get_touch_opacity_label() == expected_labels[lv]
	_expect(opacity_sync_ok, "触控透明度 3 档（100%/80%/58%）同步 MobileTouchControls.modulate.a 与档位标签")

	GameState.set_touch_prefs(2, true)
	await get_tree().process_frame
	var mw: float = mtc.size.x
	var mh: float = mtc.size.y
	var land_local := Vector2(mw * 0.30, mh * 0.66)
	var home_center: Vector2 = mtc.get_stick_center()
	var canvas_xf: Transform2D = mtc.get_global_transform_with_canvas()
	var f_land := InputEventScreenTouch.new()
	f_land.index = 7
	f_land.pressed = true
	f_land.position = canvas_xf * land_local
	mtc._input(f_land)
	var active_center: Vector2 = mtc._get_active_stick_center()
	_expect(is_equal_approx(mtc.modulate.a, 0.58) and bool(GameState.touch_floating_stick) and bool(mtc._floating_stick_enabled) and mtc._stick_finger == 7 and active_center.distance_to(land_local) < 0.5 and active_center.distance_to(home_center) > MobileTouchControls.STICK_HIT_RADIUS, "set_touch_prefs(2, true) 同步 alpha=0.58，浮动摇杆在左下半屏非固定区任意点落盘")

	var drag_local := land_local + Vector2(56.0, -20.0)
	var f_drag := InputEventScreenDrag.new()
	f_drag.index = 7
	f_drag.position = canvas_xf * drag_local
	f_drag.relative = Vector2(56.0, -20.0)
	mtc._input(f_drag)
	var drag_vec: Vector2 = mtc.get_stick_vector()
	var drag_ok: bool = drag_vec.length() > 0.5 and drag_vec.x > 0.4
	var f_up := InputEventScreenTouch.new()
	f_up.index = 7
	f_up.pressed = false
	f_up.position = canvas_xf * drag_local
	mtc._input(f_up)
	var zero_up: bool = mtc.get_stick_vector() == Vector2.ZERO and mtc._stick_finger == -1 and moves.size() > 0 and moves[moves.size() - 1] == Vector2.ZERO
	for _i in range(30):
		mtc._process(0.05)
	var returned_home: bool = mtc._get_active_stick_center().distance_to(mtc.get_stick_center()) < 0.05
	var scale_factors: Array[float] = [0.85, 1.0, 1.15]
	var scale_sync_ok := true
	for slv in range(3):
		GameState.set_touch_prefs(orig_opacity, false, slv)
		scale_sync_ok = scale_sync_ok and is_equal_approx(mtc._touch_scale, scale_factors[slv]) and is_equal_approx(mtc._stick_radius(), MobileTouchControls.STICK_RADIUS * scale_factors[slv])
	_expect(scale_sync_ok, "触控缩放 3 档（85%/100%/115%）实时同步摇杆与副按键尺寸")
	_check_touch_interruptions(mtc, moves, acts, drags)
	GameState.set_touch_prefs(orig_opacity, orig_floating, orig_scale)
	var prefs_restored: bool = int(GameState.touch_opacity_level) == orig_opacity and bool(GameState.touch_floating_stick) == orig_floating and int(GameState.touch_scale_level) == orig_scale and bool(mtc._floating_stick_enabled) == orig_floating and is_equal_approx(mtc.modulate.a, float(GameState.get_touch_opacity_alpha()))
	_expect(drag_ok and zero_up and returned_home and prefs_restored, "浮动摇杆拖动输出有效方向、抬手立即归零并回位固定底盘，测后偏好复位")
	_check_movement_state_dots(mtc)
	_check_camera_deadzone(mtc)
	mtc.queue_free()
	await get_tree().process_frame

	# 3.5 局域网邀请口令解析（v0.11.4）
	var default_port: int = int(NetworkManager.DEFAULT_PORT)
	var p_bare: Dictionary = NetworkManager.parse_invite_endpoint("  192.168.1.25  ")
	var p_port: Dictionary = NetworkManager.parse_invite_endpoint("192.168.1.25:28080")
	var p_fullwidth_port: Dictionary = NetworkManager.parse_invite_endpoint("房主地址 192.168.1.25：28081 请直连")
	var direct_parse_ok: bool = bool(p_bare.get("ok", false)) and str(p_bare.get("ip", "")) == "192.168.1.25" and int(p_bare.get("port", -1)) == default_port and bool(p_port.get("ok", false)) and str(p_port.get("ip", "")) == "192.168.1.25" and int(p_port.get("port", -1)) == 28080 and bool(p_fullwidth_port.get("ok", false)) and str(p_fullwidth_port.get("ip", "")) == "192.168.1.25" and int(p_fullwidth_port.get("port", -1)) == 28081
	_expect(direct_parse_ok, "邀请口令解析：裸 IP 默认端口、半角/全角冒号带端口 IP 均正确识别")

	var invite_text := "AI拟人乱斗 v0.11.5 · 房间 星海神殿 · 1v1 单挑 · 封闭结界 · 标准 1× · IP: 10.20.30.40:28090（复制整段口令发给同学，对方在局域网联机点「粘贴识别」或粘贴进直连框即可加入）"
	var p_invite: Dictionary = NetworkManager.parse_invite_endpoint(invite_text)
	var p_invite_default: Dictionary = NetworkManager.parse_invite_endpoint("【AI拟人乱斗】房主：阿鹏｜IP：172.16.8.9（未写端口走默认端口）")
	_expect(bool(p_invite.get("ok", false)) and str(p_invite.get("ip", "")) == "10.20.30.40" and int(p_invite.get("port", -1)) == 28090 and bool(p_invite_default.get("ok", false)) and str(p_invite_default.get("ip", "")) == "172.16.8.9" and int(p_invite_default.get("port", -1)) == default_port, "邀请口令解析：整段中文房间说明自动提取 IP 与显式/默认端口")

	var invalid_inputs: Array[String] = [
		"", "   ", "请把房间口令粘贴到这里", "房主版本 v0.11.5，端口 27890",
		"999.999.999.999:27890", "192.168.1.25:0", "192.168.1.25:65536",
		"192.168.1.25:12345678901234567890", "1.2.3.4.5", "IP: abc.def.ghi.jkl:27890",
	]
	var invalid_reject_ok := true
	for bad_text in invalid_inputs:
		var parsed: Dictionary = NetworkManager.parse_invite_endpoint(bad_text)
		if bool(parsed.get("ok", true)) or str(parsed.get("ip", "")) != "":
			invalid_reject_ok = false
			break
	_expect(invalid_reject_ok, "邀请口令解析：空串、纯文本、版本号、非法 IP、越界/溢出端口与粘连数字全部拒绝")

	# 4. 真实 Arena 场景联调：血条斜切残影 + 触控模式 HUD 自适应 + 虚拟摇杆真实驱人移动与出招
	GameState.mode = GameState.GameMode.TRAINING
	GameState.match_format = GameState.MatchFormat.DUEL_1V1
	GameState.selected_stage_id = "star_temple"
	GameState.local_char_id = "whale"
	GameState.remote_char_id = "chatgpt"
	GameState.set_touch_control_mode(GameState.TouchControlMode.ALWAYS_ON)

	var ps := load("res://scenes/Arena.tscn") as PackedScene
	var arena := ps.instantiate() as ArenaMain
	add_child(arena)
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	GameState.set_touch_control_mode(GameState.TouchControlMode.ALWAYS_ON)
	await get_tree().process_frame
	arena.match_state = "fighting"
	arena.p1.set_physics_process(true)
	arena.p2.set_physics_process(true)

	_expect(arena.hud != null and arena.hud.p1_hp is ProgressBar and arena.hud.p2_hp is ProgressBar, "HUD p1_hp / p2_hp 保持 ProgressBar 类型兼容")
	var badge1 := arena.hud.p1_status_badge
	var badge2 := arena.hud.p2_status_badge
	var neutral := not badge1.visible and not badge2.visible
	arena.p1.silence_timer = 1.5
	arena.p1.shield_timer = 2.0
	arena.p2.overload_timer = 3.0
	arena.hud._update_status_badges()
	var text1 := badge1.get_node("StatusText") as Label
	var text2 := badge2.get_node("StatusText") as Label
	_expect(neutral and badge1.visible and badge2.visible
		and text1.text == "封禁 1.5s · 护盾 2.0s" and text2.text == "过载 3.0s"
		and text1.get_theme_color("font_color") == Color("#FF697B")
		and text2.get_theme_color("font_color") == Color("#52D6FF"), "双方状态徽章默认隐藏，激活后按优先级显示倒计时和颜色")
	arena.p1.silence_timer = 0.0
	arena.p2.overload_timer = 0.0
	arena.hud._update_status_badges()
	var shield_only := badge1.visible and not badge2.visible and text1.text == "护盾 2.0s" and text1.get_theme_color("font_color") == Color("#8EF5DA")
	arena.p1.shield_timer = 0.0
	arena.hud._update_status_badges()
	_expect(shield_only and not badge1.visible and not badge2.visible, "封禁结束后切换为护盾色，双方状态清空后各自隐藏")
	_expect(arena.hud.get("touch_controls") != null and arena.hud.touch_controls.visible, "ALWAYS_ON 下 HUD 自动显示 MobileTouchControls")
	if arena.hud.get("_hint_bg") != null:
		_expect(not arena.hud._hint_bg.visible, "触控模式激活时自动隐藏 PC 底部键盘提示条")

	# 4.1 真手游去 PC 键帽穿帮与退出还原（v0.11.5）
	var touch_reset_clean := arena.hud._training_reset_btn.text == "重置站位"
	var initial_spot: String = arena.hud._spot_button.text
	arena.hud.cycle_training_spot()
	var next_spot: String = arena.hud._spot_button.text
	GameState.set_touch_control_mode(GameState.TouchControlMode.ALWAYS_OFF)
	await get_tree().process_frame
	await get_tree().process_frame
	var hud_ref = arena.hud
	_expect(initial_spot != next_spot and not initial_spot.contains("[F3]") and not next_spot.contains("[F3]")
		and hud_ref._spot_button.text == next_spot + " [F3]",
		"训练场触控切换站位前后均隐藏 F3，关闭触控后在当前站位恢复 F3")
	_expect(touch_reset_clean and hud_ref._training_reset_btn.text == "重置站位 [F2]",
		"训练场重置按钮在触控时隐藏 F2，关闭触控后恢复")
	var adv_label: Label = hud_ref._frame_adv_label
	hud_ref.set_training_frame_advantage(4)
	var positive := adv_label.text == "帧差 +4F（有利）" and adv_label.get_theme_color("font_color") == Color("#52F2A8")
	hud_ref.set_training_frame_advantage(-3)
	var negative := adv_label.text == "帧差 -3F（不利）" and adv_label.get_theme_color("font_color") == Color("#FF7A85")
	hud_ref.set_training_frame_advantage(0)
	var even := adv_label.text == "帧差 ±0F（均势）" and adv_label.get_theme_color("font_color") == Color("#A8C5E8")
	hud_ref.set_training_frame_advantage(-3)
	hud_ref.update_training_stats(0, 0, 0)
	_expect(positive and negative and even and hud_ref.last_frame_advantage == 0 and adv_label.text == "帧差 --",
		"训练场帧差区分有利、不利、均势，重置后清空")
	_expect(HUD.get_ping_quality_color(18) == Color("#52F2A8")
		and HUD.get_ping_quality_color(75) == Color("#FFD166")
		and HUD.get_ping_quality_color(180) == Color("#FF6B6B"),
		"局域网延迟按低、中、高显示绿、金、红")
	var pc_settings_text: String = str(hud_ref.settings_btn.text) if hud_ref.settings_btn != null else ""
	var disc := HUD.SkillDisc.new()
	disc.cd_value = 0.0
	disc.mp_enough = true
	disc._apply_labels()
	var bright := disc.accent.lightened(0.55).lerp(Color.WHITE, 0.30)
	var mp_ok := disc.title.get_theme_color("font_color").is_equal_approx(bright)
	disc.mp_enough = false
	disc._apply_labels()
	mp_ok = mp_ok and disc.title.get_theme_color("font_color").is_equal_approx(Color("#94ADCC")) \
		and is_equal_approx(disc.key_label.modulate.a, 0.68)
	disc.mp_enough = true
	disc._apply_labels()
	_expect(mp_ok and disc.title.get_theme_color("font_color").is_equal_approx(bright)
		and is_equal_approx(disc.key_label.modulate.a, 0.98),
		"SkillDisc 零冷却时缺蓝立即变暗，回蓝立即恢复标题色与键帽透明度")
	disc.free()
	var disc_list: Array = []
	if hud_ref.melee_disc != null:
		disc_list.append(hud_ref.melee_disc)
	for slot in ["Q", "E", "R", "F"]:
		if hud_ref.skill_cards.has(slot) and hud_ref.skill_cards[slot].get("disc") != null:
			disc_list.append(hud_ref.skill_cards[slot]["disc"])
	var pc_disc_texts: Array[String] = []
	for d in disc_list:
		pc_disc_texts.append(str(d.key_text))

	GameState.set_touch_control_mode(GameState.TouchControlMode.ALWAYS_ON)
	await get_tree().process_frame
	await get_tree().process_frame
	var mobile_disc_ok: bool = disc_list.size() == 5
	if mobile_disc_ok:
		for idx in range(disc_list.size()):
			var d = disc_list[idx]
			var kt: String = str(d.key_text)
			var lt: String = str(d.key_label.text) if d.key_label != null else ""
			if kt.is_empty() or kt == pc_disc_texts[idx] or lt == pc_disc_texts[idx] or kt.contains("[") or kt.contains("]") or lt.contains("[") or lt.contains("]"):
				mobile_disc_ok = false
				break
	_expect(hud_ref.settings_btn != null and not str(hud_ref.settings_btn.text).contains("[Esc]") and mobile_disc_ok, "真手游去 PC 键帽：触控开启后 settings_btn 无 [Esc]，右下 5 枚 SkillDisc 切为手游微标")

	GameState.set_touch_control_mode(GameState.TouchControlMode.ALWAYS_OFF)
	await get_tree().process_frame
	await get_tree().process_frame
	var restore_pc_ok: bool = hud_ref.settings_btn != null and str(hud_ref.settings_btn.text) == pc_settings_text and pc_settings_text.contains("[Esc]") and disc_list.size() == 5
	if restore_pc_ok:
		for idx in range(disc_list.size()):
			var d = disc_list[idx]
			if str(d.key_text) != pc_disc_texts[idx] or d.key_label == null or str(d.key_label.text) != pc_disc_texts[idx]:
				restore_pc_ok = false
				break
	_expect(restore_pc_ok, "真手游去 PC 键帽：关闭触控后 settings_btn [Esc] 与全部 PC 键帽完整还原")
	_check_e_tooltips(arena.hud)
	var mute_btn: Button = arena.hud._touch_mute_btn
	var mute_ok := mute_btn != null and not mute_btn.visible
	GameState.set_touch_control_mode(GameState.TouchControlMode.ALWAYS_ON)
	await get_tree().process_frame
	var original_muted: bool = AudioManager.bgm_muted
	if mute_ok:
		mute_ok = mute_btn.is_visible_in_tree() and mute_btn.text == ("♪ 静" if original_muted else "♪ 音")
		mute_btn.pressed.emit()
		mute_ok = mute_ok and AudioManager.bgm_muted != original_muted and mute_btn.text == ("♪ 音" if original_muted else "♪ 静")
		AudioManager.set_bgm_muted(original_muted)
		await get_tree().process_frame
		mute_ok = mute_ok and mute_btn.text == ("♪ 静" if original_muted else "♪ 音")
	_expect(mute_ok and AudioManager.bgm_muted == original_muted, "触控静音按钮随模式显隐，点击切换 BGM，外部恢复后文案同步")

	# 验证掉血触发延迟残影
	var hp_before := arena.p2.hp
	arena.p2.hp = maxf(10.0, hp_before - 320.0)
	arena.p2.hp_changed.emit(arena.p2.hp, arena.p2.max_hp)
	for _i in range(4):
		await get_tree().process_frame
	_expect(arena.hud.p2_hp.value < hp_before - 250.0, "主血条即时扣减至新血量")
	var ghost_val: float = float(arena.hud.p2_hp.get("ghost_value")) if arena.hud.p2_hp.get("ghost_value") != null else arena.hud.p2_ghost_val
	_expect(ghost_val > arena.p2.hp + 100.0, "受击瞬间残影血条悬停于旧血量上方形成清晰掉血残影")

	var p2_bar := arena.hud.p2_hp as HUD.CombatHealthBar
	arena.p2.hp -= 120.0
	arena.p2.hp_changed.emit(arena.p2.hp, arena.p2.max_hp)
	await get_tree().process_frame
	_expect(p2_bar != null and p2_bar.burst_damage >= 350.0 and p2_bar.burst_display_left > 0.0
		and p2_bar.ghost_value > arena.p2.hp + 1.0, "连续两击累计伤害至少 350，残影追赶期间显示伤害数字")

	arena.p2.hp += 180.0
	arena.p2.hp_changed.emit(arena.p2.hp, arena.p2.max_hp)
	await get_tree().process_frame
	_expect(p2_bar != null and p2_bar.heal_flash > 0.0 and p2_bar.burst_damage == 0.0
		and p2_bar.burst_display_left == 0.0 and is_equal_approx(p2_bar.ghost_value, arena.p2.hp),
		"战中回血触发翠绿高光，清空伤害数字并同步残影")

	# 验证虚拟摇杆驱动真实位移 & 动作脉冲
	var start_pos := arena.p1.global_position
	arena.hud.touch_move_changed.emit(Vector2(1.0, 0.0))
	for _i in range(12):
		await get_tree().physics_frame
	var moved_dist := arena.p1.global_position.distance_to(start_pos)
	_expect(moved_dist > 0.45, "虚拟摇杆矢量经 ArenaMain 真实驱动角色移动 (dist=%.2fm)" % moved_dist)
	arena.hud.touch_move_changed.emit(Vector2.ZERO)

	arena.cam_user_yaw = 0.65
	arena.cam_user_pitch = -0.35
	arena.hud.touch_action_triggered.emit("camera_recenter")
	_expect(is_zero_approx(arena.cam_user_yaw) and is_zero_approx(arena.cam_user_pitch),
		"HUD 触控回正同时清零镜头水平和俯仰偏移")

	var lock_before := arena.p1.lock_on
	arena.hud.touch_action_triggered.emit("lock_toggle")
	_expect(arena.p1.lock_on != lock_before, "触控锁敌按钮切换角色锁敌状态")

	# 弹窗打开（设置面板 / 键位面板）时自动重置并隐藏触控层，关闭后立即恢复
	arena.hud.set_modal_blocked(true)
	await get_tree().process_frame
	var blocked_settings := not arena.hud.touch_controls.controls_active and not arena.hud.touch_controls.visible
	arena.hud.set_modal_blocked(false)
	await get_tree().process_frame
	_expect(blocked_settings and arena.hud.touch_controls.controls_active and arena.hud.touch_controls.visible,
		"设置弹窗打开时隐藏并重置触控层，关闭后恢复激活")
	arena.hud.keybind_panel.open_panel()
	await get_tree().process_frame
	var blocked_kb := not arena.hud.touch_controls.controls_active and not arena.hud.touch_controls.visible
	arena.hud.keybind_panel.close_panel()
	await get_tree().process_frame
	_expect(blocked_kb and arena.hud.touch_controls.controls_active and arena.hud.touch_controls.visible,
		"键位弹窗打开时隐藏触控层防拦截，关闭后恢复激活")

	arena.hud.touch_action_triggered.emit("attack")
	for _i in range(4):
		await get_tree().physics_frame
	_expect(arena.p1.state_name == "attack" or arena.p1.attack_step >= 1, "触控普攻脉冲真实触发角色普攻状态")

	# 4.2 可破坏晶柱 3D 受击微血条与掉落晶石（v0.11.3，使用真实 Arena 晶柱）
	var dests: Array = []
	if arena.arena_builder != null:
		dests = arena.arena_builder.get_destructibles()
	var prop = null
	var best_clearance: float = -1.0
	for candidate in dests:
		if candidate == null or not is_instance_valid(candidate) or candidate.is_broken:
			continue
		var clearance: float = minf(candidate.global_position.distance_to(arena.p1.global_position), candidate.global_position.distance_to(arena.p2.global_position))
		if clearance > best_clearance:
			best_clearance = clearance
			prop = candidate

	var bar_initially_hidden: bool = false
	var hp_prop_before: float = 0.0
	var hit_damage: float = 10.0
	if prop != null and is_instance_valid(prop):
		var initial_bar: Node3D = prop.get_node_or_null("PropHealthBar") as Node3D
		bar_initially_hidden = initial_bar == null or not initial_bar.visible
		hp_prop_before = float(prop.hp)
		hit_damage = maxf(1.0, float(prop.max_hp) * 0.35)
	var nonlethal_ret: bool = false
	if prop != null and is_instance_valid(prop):
		nonlethal_ret = bool(prop.take_prop_damage(hit_damage, prop.global_position + Vector3.UP))
	await get_tree().physics_frame
	await get_tree().process_frame
	var bar_after_hit: Node3D = null
	if prop != null and is_instance_valid(prop):
		bar_after_hit = prop.get_node_or_null("PropHealthBar") as Node3D
	var bar_ratio_ok: bool = false
	if prop != null and is_instance_valid(prop) and is_instance_valid(bar_after_hit) and is_instance_valid(prop._bar_fill):
		var expected_ratio: float = clampf(float(prop.hp) / maxf(float(prop.max_hp), 0.001), 0.0, 1.0)
		bar_ratio_ok = absf(prop._bar_fill.scale.x - expected_ratio) < 0.03 and expected_ratio < 0.99
	var hit_bar_ok: bool = prop != null and is_instance_valid(prop) and bar_initially_hidden and not nonlethal_ret and not prop.is_broken and float(prop.hp) < hp_prop_before and float(prop.hp) > 0.0 and is_instance_valid(bar_after_hit) and bar_after_hit.visible and bar_ratio_ok
	_expect(hit_bar_ok, "真实 Arena 晶柱满血隐藏微血条，未击碎受击后扣血并激活 3D 微血条与血量映射")

	var broke_ret: bool = false
	var drop_pickup = null
	if prop != null and is_instance_valid(prop):
		broke_ret = bool(prop.take_prop_damage(float(prop.max_hp) * 2.0 + 10.0, prop.global_position + Vector3.UP))
		drop_pickup = prop._drop
	await get_tree().physics_frame
	await get_tree().process_frame
	var bar_gone_after_break: bool = false
	if prop != null and is_instance_valid(prop):
		bar_gone_after_break = not is_instance_valid(prop._bar_root) and prop.get_node_or_null("PropHealthBar") == null
	var drop_ok: bool = drop_pickup != null and is_instance_valid(drop_pickup) and drop_pickup is StageProps.EnergyPickup and not drop_pickup.is_queued_for_deletion() and drop_pickup.is_inside_tree() and int(drop_pickup.collision_mask) == 3 and bool(drop_pickup.monitoring) and drop_pickup.is_in_group("pickup") and arena.is_ancestor_of(drop_pickup)
	_expect(prop != null and is_instance_valid(prop) and broke_ret and prop.is_broken and bar_gone_after_break and drop_ok, "击碎晶柱后 3D 微血条销毁消失，并在 Arena 内掉落 collision_mask=3 的可拾取晶石")

	# 临时角色不进场景树，同步验证侧卡后恢复双人绑定。
	var p3 := FighterController.new()
	var p4 := FighterController.new()
	p3.is_local_player = false
	p4.is_local_player = false
	p3.fighter_slot = 2
	p4.fighter_slot = 3
	var old_format := GameState.match_format
	GameState.match_format = GameState.MatchFormat.FFA_4P
	p3.hp = 100.0
	p4.hp = 100.0
	arena.hud.bind_all_fighters([arena.p1, arena.p2, p3, p4])
	var alive_ok := arena.hud.ping_label.text.ends_with(" · 存活 4/4")
	p4.is_dead = true
	p4.hp = 0.0
	arena.hud._update_alive_caption()
	alive_ok = alive_ok and arena.hud.ping_label.text.ends_with(" · 存活 3/4")
	var suffix_ok := arena.hud.extra_bars.size() == 2
	if suffix_ok:
		var entry: Dictionary = arena.hud.extra_bars[0]
		var title_label: Label = entry["label"]
		var clean_title := title_label.text
		p3.silence_timer = 1.0
		arena.hud._update_extra_title(entry, p3, false)
		suffix_ok = not clean_title.is_empty() and title_label.text == clean_title + " [封]"
		p3.silence_timer = 0.0
		arena.hud._update_extra_title(entry, p3, false)
		suffix_ok = suffix_ok and title_label.text == clean_title
	GameState.match_format = old_format
	arena.hud.bind_fighters(arena.p1, arena.p2)
	_expect(alive_ok and not arena.hud.ping_label.text.contains(" · 存活 "),
		"四人混战 KO 后字幕从存活 4/4 更新为存活 3/4，切回双人移除计数")
	p3.free()
	p4.free()
	_expect(suffix_ok, "四人侧卡显示 [封]，封禁解除后恢复原始标题")
	_check_intro_barrier_and_ko(arena)
	await _check_giant_radar(arena)
	await _check_giant_domain_badges(arena)
	await _check_air_charge_badge(arena)
	_check_hud_sync_wiring(arena)

	# 4.3 结算评级勋章（v0.11.5）：高战绩胜利 S+ 与低战绩败北 B 落章，结算卡与触控抑制联动
	arena.p1.hp = arena.p1.max_hp
	arena.hud.show_result("VICTORY!", "小鲸鲸 · DeepSeek 获胜！", {
		"winner_char_id": "whale",
		"match_time": 68.4,
		"max_combo": 12,
		"damage_dealt": 1280,
		"domain_count": 2,
	})
	await get_tree().process_frame
	await get_tree().process_frame
	var stamp_high = arena.hud._result_rank_stamp
	var rank_high_ok: bool = stamp_high != null and is_instance_valid(stamp_high) and stamp_high.visible and stamp_high.is_visible_in_tree() and str(stamp_high.rank_key) == "S+"
	var result_card_ok: bool = arena.hud.result_panel != null and arena.hud.result_panel.visible and arena.hud.result_panel.is_visible_in_tree() and str(arena.hud.result_title.text) == "VICTORY!" and arena.hud._result_stats.visible and arena.hud._stat_values.size() == 4 and str(arena.hud._stat_values[0].text) == "01:08" and str(arena.hud._stat_values[1].text) == "12" and str(arena.hud._stat_values[2].text) == "1280" and str(arena.hud._stat_values[3].text) == "2" and not arena.hud.touch_controls.controls_active and arena.hud.touch_controls.get_stick_vector() == Vector2.ZERO
	_expect(result_card_ok, "show_result 后结算卡可见、四项统计正确、触控层抑制归零且无脚本报错")
	_expect(arena.hud.air_badge != null and not arena.hud.air_badge.visible, "show_result 结算卡期间 AirChargeBadge 跟随隐藏")

	arena.hud.show_result("K.O. — 败北", "对手获胜，下次再战", {
		"winner_char_id": "chatgpt",
		"match_time": 95.0,
		"max_combo": 1,
		"damage_dealt": 120,
		"domain_count": 0,
	})
	# 落章动画延迟创建，放慢标题动画以免低帧率下提前播完。
	var title_tween: Tween = hud_ref._result_tween
	if title_tween != null and title_tween.is_valid():
		title_tween.set_speed_scale(0.01)
	await get_tree().process_frame
	var stamp_low = arena.hud._result_rank_stamp
	var rank_low_ok: bool = stamp_low != null and is_instance_valid(stamp_low) and stamp_low.is_visible_in_tree() and str(stamp_low.rank_key) == "B" and str(stamp_low.epithet) != ""
	_expect(rank_high_ok and rank_low_ok and arena.hud.result_panel.visible and str(arena.hud.result_title.text) == "K.O. — 败北", "结算评级勋章按战绩切换：高战绩胜利为 S+，低战绩败北压级为 B 且勋章持续可见")

	# 同步触发退出，在释放节点前检查原动画及 HUD 引用。
	var rank_tween: Tween = hud_ref._result_rank_tween
	var both_active := title_tween != null and title_tween.is_running() and rank_tween != null and rank_tween.is_running()
	remove_child(arena)
	_expect(both_active and not title_tween.is_running() and not rank_tween.is_running()
		and hud_ref._result_tween == null and hud_ref._result_rank_tween == null,
		"退出 Arena 时 HUD 终止并清空结算标题与评级动画")
	arena.queue_free()
	await get_tree().process_frame
	# 恢复原始模式与触控偏好，并二次兜底还原 user://settings.cfg
	GameState.set_touch_prefs(orig_opacity, orig_floating, orig_scale)
	GameState.set_touch_control_mode(orig_mode)
	GameState.apply_haptics_enabled(orig_haptics)
	if had_cfg:
		var wf_final := FileAccess.open(SettingsPanel.SAVE_PATH, FileAccess.WRITE)
		if wf_final != null:
			wf_final.store_buffer(cfg_backup)
			wf_final.close()
	elif FileAccess.file_exists(SettingsPanel.SAVE_PATH):
		DirAccess.remove_absolute(cfg_abs)

	print("MOBILE_HUD_QA=%s (checks=%d failures=%d)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	get_tree().quit(0 if failures == 0 else 1)
