extends Node
## v0.11.3–v0.11.5 手机端多指触控、透明度/浮动摇杆、去 PC 键帽、邀请口令、晶柱微血条与结算评级勋章回归测试

const MobileQaTouchChecks = preload("res://scripts/qa/MobileQaTouchChecks.gd")
const MobileQaHudChecks = preload("res://scripts/qa/MobileQaHudChecks.gd")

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
	var raw: Dictionary = {
		"matches_learned": 4, "dodge_left_count": NAN, "dodge_right_count": -1, "dodge_back_count": 1e30,
		"engage_close_count": INF, "engage_mid_count": true, "engage_long_count": "90",
		"combo_len_hist": [false, "4", 1e30, 2], "opening_skill_hist": {"Q": true, "E": "9", "R": INF, "melee": 1e30},
		"domain_count": 0, "domain_hp_sum": 90.0, "extra": NAN,
	}
	var clean: Dictionary = PlayerHabitTracker._sanitize(raw)
	_expect(clean.combo_len_hist == [0, 0, 0, 2] and clean.opening_skill_hist.values().max() == 0.0
			and clean.domain_count == 0 and clean.domain_hp_sum == 0.0 and not clean.has("extra")
			and PlayerHabitTracker.get_opening_tendency(raw).is_empty() and raw.combo_len_hist[1] == "4",
			"镜影清洗混合类型直方图、孤立血量和未知键，保留有效项且不修改原档")
	var sane: bool = true
	for hp in [true, "80", NAN, INF, -1.0, 201.0, 1e30]:
		raw.domain_count = 2
		raw.domain_hp_sum = hp
		for factor: float in [0.85, 1.0, -1.0, NAN, INF, 1e30]:
			var result: Dictionary = PlayerHabitTracker.apply_recency_decay(raw, factor)
			var bias: float = PlayerHabitTracker.spacing_bias(result)
			sane = sane and result.domain_count == 0 and result.domain_hp_sum == 0.0 \
					and result.matches_learned == 4 and not result.has("extra") and is_finite(bias) and bias == 0.0 \
					and PlayerHabitTracker.get_counter_tip(result).begins_with("暂无明显倾向")
			for key: String in PlayerHabitTracker.DECAYED_COUNTS:
				sane = sane and result[key] == 0.0
	var missing: Dictionary = PlayerHabitTracker.apply_recency_decay({"matches_learned": NAN, "combo_len_hist": [INF], "opening_skill_hist": false}, 1.0)
	_expect(sane and missing.matches_learned == 0 and missing.combo_len_hist == [0, 0, 0, 0]
			and missing.opening_skill_hist.values().max() == 0.0 and PlayerHabitTracker.spacing_bias(raw) == 0.0
			and PlayerHabitTracker.get_counter_tip(raw).begins_with("暂无明显倾向"),
			"镜影缺键、异常衰减系数、越界领域血量均不产生非有限值、伪倾向或除零")
	var burst: Dictionary = PlayerHabitTracker._merge_match({}, {"dodge_left_count": 30, "combo_len_hist": [0, 3, 0, 0]})
	var next: Dictionary = PlayerHabitTracker._merge_match(burst, {"dodge_left_count": 1, "dodge_right_count": 3})
	var old: Dictionary = PlayerHabitTracker._merge_match(next, {})
	var recent: Dictionary = PlayerHabitTracker._merge_match(old, {"dodge_right_count": 4})
	_expect(burst.dodge_left_count == 4.0 and next.dodge_left_count == 5.0 and next.dodge_right_count == 3.0
			and recent.dodge_right_count > recent.dodge_left_count and recent.combo_len_hist[1] < 3
			and recent.matches_learned == 4 and PlayerHabitTracker.get_counter_tip(recent).contains("右闪"),
			"单局 30 次左闪限重，第四局右闪可反超，缺席的旧连击峰值继续消退")

func _run() -> void:
	await get_tree().process_frame
	_check_habit_boundaries()
	await MobileQaHudChecks.run_hud_fallback_defaults(self)
	MobileQaHudChecks.run_skill_disc_states(self)
	MobileQaHudChecks.run_combo_rank_and_decay(self)
	MobileQaHudChecks.run_minimap_radar_regression(self)

	# 1. GameState 触控模式枚举与信号
	var orig_mode: int = int(GameState.touch_control_mode)
	var orig_opacity: int = int(GameState.touch_opacity_level)
	var orig_floating: bool = bool(GameState.touch_floating_stick)
	var orig_scale: int = int(GameState.touch_scale_level)
	var mode_events: Array[bool] = []
	var cb := func(active: bool) -> void: mode_events.append(active)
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
	var cfg_abs: String = ProjectSettings.globalize_path(SettingsPanel.SAVE_PATH)
	var had_cfg: bool = FileAccess.file_exists(SettingsPanel.SAVE_PATH)
	var cfg_backup: PackedByteArray = FileAccess.get_file_as_bytes(SettingsPanel.SAVE_PATH) if had_cfg else PackedByteArray()
	var orig_haptics: bool = GameState.is_haptics_enabled()
	var orig_device: String = AudioManager.output_device_pref
	GameState.apply_haptics_enabled(true)
	var haptic_events: Array[bool] = []
	var haptic_cb := func(enabled: bool) -> void: haptic_events.append(enabled)
	GameState.haptics_changed.connect(haptic_cb)
	GameState.set_haptics_enabled(false)
	GameState.set_haptics_enabled(true)
	GameState.haptics_changed.disconnect(haptic_cb)
	_expect(haptic_events == [false, true], "触觉震动信号按关闭、开启顺序触发")

	var sp := SettingsPanel.new()
	add_child(sp)
	await get_tree().process_frame
	var hbtn: Button = sp.find_child("HapticsButton", true, false) as Button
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
	var tbtn: Button = sp.find_child("TouchModeButton", true, false) as Button
	var tsbtn: Button = sp.find_child("TouchScaleButton", true, false) as Button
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
		var scale_btn_ok: bool = tsbtn != null
		if tsbtn != null:
			GameState.set_touch_prefs(GameState.touch_opacity_level, GameState.touch_floating_stick, 1)
			tsbtn.pressed.emit()
			var s2_ok: bool = int(GameState.touch_scale_level) == 2 and GameState.get_touch_scale_label() == "按键 大"
			tsbtn.pressed.emit()
			var s0_ok: bool = int(GameState.touch_scale_level) == 0 and GameState.get_touch_scale_label() == "按键 小"
			scale_btn_ok = s2_ok and s0_ok
		_expect(scale_btn_ok, "SettingsPanel TouchScaleButton 循环 标准 -> 大 -> 小 并更新按钮标签")
		var device_btn: Button = sp.find_child("OutputDeviceButton", true, false) as Button
		var unavailable: bool = OS.has_feature("mobile") or DisplayServer.get_name() == "headless" or AudioServer.get_driver_name() == "Dummy"
		var device_ok: bool = device_btn != null and device_btn.disabled == unavailable and not device_btn.text.is_empty()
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
		var wf: FileAccess = FileAccess.open(SettingsPanel.SAVE_PATH, FileAccess.WRITE)
		if wf != null:
			wf.store_buffer(cfg_backup)
			wf.close()
	elif FileAccess.file_exists(SettingsPanel.SAVE_PATH):
		DirAccess.remove_absolute(cfg_abs)

	# 3. MobileTouchControls 多指隔离、中断复位与透明度/浮动摇杆/缩放/死区
	await MobileQaTouchChecks.run_touch_controls_suite(self, orig_opacity, orig_floating, orig_scale)

	# 3.5 局域网邀请口令解析（v0.11.4）
	var default_port: int = int(NetworkManager.DEFAULT_PORT)
	var p_bare: Dictionary = NetworkManager.parse_invite_endpoint("  192.168.1.25  ")
	var p_port: Dictionary = NetworkManager.parse_invite_endpoint("192.168.1.25:28080")
	var p_fullwidth_port: Dictionary = NetworkManager.parse_invite_endpoint("房主地址 192.168.1.25：28081 请直连")
	var direct_parse_ok: bool = bool(p_bare.get("ok", false)) and str(p_bare.get("ip", "")) == "192.168.1.25" and int(p_bare.get("port", -1)) == default_port and bool(p_port.get("ok", false)) and str(p_port.get("ip", "")) == "192.168.1.25" and int(p_port.get("port", -1)) == 28080 and bool(p_fullwidth_port.get("ok", false)) and str(p_fullwidth_port.get("ip", "")) == "192.168.1.25" and int(p_fullwidth_port.get("port", -1)) == 28081
	_expect(direct_parse_ok, "邀请口令解析：裸 IP 默认端口、半角/全角冒号带端口 IP 均正确识别")

	var invite_text: String = "AI拟人乱斗 v0.11.5 · 房间 星海神殿 · 1v1 单挑 · 封闭结界 · 标准 1× · IP: 10.20.30.40:28090（复制整段口令发给同学，对方在局域网联机点「粘贴识别」或粘贴进直连框即可加入）"
	var p_invite: Dictionary = NetworkManager.parse_invite_endpoint(invite_text)
	var p_invite_default: Dictionary = NetworkManager.parse_invite_endpoint("【AI拟人乱斗】房主：阿鹏｜IP：172.16.8.9（未写端口走默认端口）")
	_expect(bool(p_invite.get("ok", false)) and str(p_invite.get("ip", "")) == "10.20.30.40" and int(p_invite.get("port", -1)) == 28090 and bool(p_invite_default.get("ok", false)) and str(p_invite_default.get("ip", "")) == "172.16.8.9" and int(p_invite_default.get("port", -1)) == default_port, "邀请口令解析：整段中文房间说明自动提取 IP 与显式/默认端口")

	var invalid_inputs: Array[String] = [
		"", "   ", "请把房间口令粘贴到这里", "房主版本 v0.11.5，端口 27890",
		"999.999.999.999:27890", "192.168.1.25:0", "192.168.1.25:65536",
		"192.168.1.25:12345678901234567890", "1.2.3.4.5", "IP: abc.def.ghi.jkl:27890",
	]
	var invalid_reject_ok: bool = true
	for bad_text: String in invalid_inputs:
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

	var ps: PackedScene = load("res://scenes/Arena.tscn") as PackedScene
	var arena: ArenaMain = ps.instantiate() as ArenaMain
	add_child(arena)
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	GameState.set_touch_control_mode(GameState.TouchControlMode.ALWAYS_ON)
	await get_tree().process_frame
	arena.match_state = "fighting"
	arena.p1.set_physics_process(true)
	arena.p2.set_physics_process(true)

	await MobileQaHudChecks.run_arena_hud_keycap_and_badge_checks(self, arena)

	# 验证掉血触发延迟残影
	var hp_before: float = arena.p2.hp
	arena.p2.hp = maxf(10.0, hp_before - 320.0)
	arena.p2.hp_changed.emit(arena.p2.hp, arena.p2.max_hp)
	for _i: int in range(4):
		await get_tree().process_frame
	_expect(arena.hud.p2_hp.value < hp_before - 250.0, "主血条即时扣减至新血量")
	var ghost_val: float = float(arena.hud.p2_hp.get("ghost_value")) if arena.hud.p2_hp.get("ghost_value") != null else arena.hud.p2_ghost_val
	_expect(ghost_val > arena.p2.hp + 100.0, "受击瞬间残影血条悬停于旧血量上方形成清晰掉血残影")

	var p2_bar: HUD.CombatHealthBar = arena.hud.p2_hp as HUD.CombatHealthBar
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

	await MobileQaTouchChecks.run_arena_touch_input_checks(self, arena)

	# 4.2 可破坏晶柱 3D 受击微血条与掉落晶石（v0.11.3，使用真实 Arena 晶柱）
	var dests: Array = []
	if arena.arena_builder != null:
		dests = arena.arena_builder.get_destructibles()
	var prop: Variant = null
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
	var drop_pickup: Variant = null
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
	var old_format: int = int(GameState.match_format)
	GameState.match_format = GameState.MatchFormat.FFA_4P
	p3.hp = 100.0
	p4.hp = 100.0
	arena.hud.bind_all_fighters([arena.p1, arena.p2, p3, p4])
	var alive_ok: bool = arena.hud.ping_label.text.ends_with(" · 存活 4/4")
	p4.is_dead = true
	p4.hp = 0.0
	arena.hud._update_alive_caption()
	alive_ok = alive_ok and arena.hud.ping_label.text.ends_with(" · 存活 3/4")
	var suffix_ok: bool = arena.hud.extra_bars.size() == 2
	if suffix_ok:
		var entry: Dictionary = arena.hud.extra_bars[0]
		var title_label: Label = entry["label"]
		var clean_title: String = title_label.text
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
	MobileQaHudChecks.run_intro_barrier_and_ko(self, arena)
	await MobileQaHudChecks.run_giant_radar(self, arena)
	await MobileQaHudChecks.run_giant_domain_badges(self, arena)
	await MobileQaTouchChecks.run_air_charge_badge_checks(self, arena)
	MobileQaHudChecks.run_hud_sync_wiring(self, arena)

	# 4.3 结算评级勋章（v0.11.5）：高战绩胜利 S+ 与低战绩败北 B 落章，结算卡与触控抑制联动
	var hud_ref: HUD = arena.hud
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
	var stamp_high: Variant = arena.hud._result_rank_stamp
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
	var stamp_low: Variant = arena.hud._result_rank_stamp
	var rank_low_ok: bool = stamp_low != null and is_instance_valid(stamp_low) and stamp_low.is_visible_in_tree() and str(stamp_low.rank_key) == "B" and str(stamp_low.epithet) != ""
	_expect(rank_high_ok and rank_low_ok and arena.hud.result_panel.visible and str(arena.hud.result_title.text) == "K.O. — 败北", "结算评级勋章按战绩切换：高战绩胜利为 S+，低战绩败北压级为 B 且勋章持续可见")

	# 同步触发退出，在释放节点前检查原动画及 HUD 引用。
	var rank_tween: Tween = hud_ref._result_rank_tween
	var both_active: bool = title_tween != null and title_tween.is_running() and rank_tween != null and rank_tween.is_running()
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
		var wf_final: FileAccess = FileAccess.open(SettingsPanel.SAVE_PATH, FileAccess.WRITE)
		if wf_final != null:
			wf_final.store_buffer(cfg_backup)
			wf_final.close()
	elif FileAccess.file_exists(SettingsPanel.SAVE_PATH):
		DirAccess.remove_absolute(cfg_abs)

	print("MOBILE_HUD_QA=%s (checks=%d failures=%d)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	get_tree().quit(0 if failures == 0 else 1)
