extends "res://scripts/qa/ResponsiveQaChecks.gd"
## 跨分辨率布局、手机触控、菜单退出与模拟刘海安全区回归

const RESOLUTIONS: Array[Vector2i] = [
	Vector2i(1280, 720),
	Vector2i(1600, 720),
	Vector2i(1920, 1080),
	Vector2i(2340, 1080),
]

func _ready() -> void:
	call_deferred("_run")

func _set_res(sz: Vector2i) -> void:
	var win: Window = get_window()
	if win != null:
		win.size = sz
		win.content_scale_size = sz
	await get_tree().process_frame
	await get_tree().process_frame

func _rect_inside_vp(rect: Rect2, vp_sz: Vector2, tol: float = 4.0) -> bool:
	return (
		rect.position.x >= -tol
		and rect.position.y >= -tol
		and rect.end.x <= vp_sz.x + tol
		and rect.end.y <= vp_sz.y + tol
	)

func _modal_fits(overlay: ColorRect, vp: Vector2) -> bool:
	if overlay == null or overlay.get_child_count() == 0:
		return false
	var card: PanelContainer = overlay.get_child(0) as PanelContainer
	return (card != null and card.is_visible_in_tree() and card.size.x > 0.0 and card.size.y > 0.0
		and _rect_inside_vp(card.get_global_rect(), vp, -4.0))

func _check_stage_drag(menu: MainMenu, start_x: float, should_rotate: bool) -> void:
	# 同帧完成手势，避免自动旋转和松手惯性影响读数。
	var initial_yaw: float = menu.turntable.rotation.y
	var touch: InputEventScreenTouch = InputEventScreenTouch.new()
	touch.index = 2
	touch.position = Vector2(start_x, 380.0)
	touch.pressed = true
	menu._input(touch)
	var expected_finger: int = touch.index if should_rotate else -1
	var press_ok: bool = menu._stage_touch_finger == expected_finger and menu.is_dragging_stage == should_rotate
	var drag: InputEventScreenDrag = InputEventScreenDrag.new()
	drag.index = touch.index
	drag.position = touch.position + Vector2(120.0, 0.0)
	menu._input(drag)
	var drag_ok: bool = menu._stage_touch_finger == expected_finger and menu.is_dragging_stage == should_rotate
	var yaw_delta: float = absf(angle_difference(initial_yaw, menu.turntable.rotation.y))
	var rotation_ok: bool = yaw_delta > 0.5 if should_rotate else is_zero_approx(yaw_delta)
	touch.position = drag.position
	touch.pressed = false
	menu._input(touch)
	var released: bool = menu._stage_touch_finger == -1 and not menu.is_dragging_stage
	_expect(press_ok and drag_ok and rotation_ok and released,
		"MainMenu @ 1600x720 %s (x=%d, Δyaw=%.3f, released=%s)" % [
			"右侧触控旋转" if should_rotate else "左侧不捕获触控", start_x, yaw_delta, released])

## 等待 HUD 上指定 Tween 自然结束（仅按帧计数，不创建任何 SceneTreeTimer）。
func _await_tweens_done(hud: HUD, max_frames: int = 90) -> void:
	for i: int in range(max_frames):
		var busy: bool = false
		for tween: Tween in [hud._ko_fade, hud._cutin_fade, hud._banner_tween, hud._result_tween, hud._result_rank_tween]:
			if tween != null and tween.is_valid() and tween.is_running():
				busy = true
				break
		if not busy:
			return
		await get_tree().process_frame

## cutin 暗场中途 KO / 弹出结算卡：横幅可重新点亮、技能圆盘与计分点不留半透明暗化。
func _check_hud_mask_interleave(hud: HUD) -> void:
	# 5.1 cutin → 暗场中普通领域横幅须压制（防叠字），紧急 KO 横幅可点亮 → KO 特写 → 逐层恢复
	hud.set_cutin_dim(true)
	hud.show_banner("阵法对顶 · 双领域展开！", Color(1.0, 0.85, 0.3), 2.0)
	var clash_suppressed: bool = hud.banner_label != null and not hud.banner_label.visible
	hud.show_banner("K.O.!", Color(1.0, 0.45, 0.40), 99.0)
	var banner_lit_in_dim: bool = hud.banner_label != null and hud.banner_label.visible \
		and str(hud.banner_label.text) == "K.O.!"
	hud.set_cinematic_ko(true)
	await _await_tweens_done(hud)
	var disc_dim: float = hud.melee_disc.modulate.a if hud.melee_disc != null else -1.0
	hud.set_cinematic_ko(false)
	hud.set_cutin_dim(false)
	await _await_tweens_done(hud)
	var pip_restored: bool = is_equal_approx(hud._pip_alpha, 1.0)
	var disc_restored: bool = hud.melee_disc != null and is_equal_approx(hud.melee_disc.modulate.a, 1.0)
	var combat_restored: bool = hud._combat != null and hud._combat.visible and is_equal_approx(hud._combat.modulate.a, 1.0)
	var badge_restored: bool = hud.air_badge != null and hud.air_badge.visible
	_expect(clash_suppressed and banner_lit_in_dim and disc_dim < 0.5 and hud.banner_label.visible and pip_restored
		and disc_restored and combat_restored and badge_restored and not hud._cutin_dimmed and not hud._cinematic,
		"HUD cutin→KO→恢复交错：暗场压制普通播报(%s)且放行KO横幅(%s)，恢复后横幅/技能盘(α=%.2f)/计分点/触控徽章全部复位" % [
			"是" if clash_suppressed else "否", "是" if banner_lit_in_dim else "否", hud.melee_disc.modulate.a if hud.melee_disc else -1.0])

	# 5.2 cutin 暗场未解除时直接弹出结算卡：必须自动解除暗场并恢复全部视觉态
	hud.set_cutin_dim(true)
	await _await_tweens_done(hud)
	hud.show_result("VICTORY!", "交错回归", {"match_time": 1, "max_combo": 0, "damage_dealt": 0, "domain_count": 0})
	await _await_tweens_done(hud)
	var result_ok: bool = hud.result_panel != null and hud.result_panel.visible
	var dim_cleared: bool = not hud._cutin_dimmed and not hud._cinematic
	var disc_clear: bool = hud.melee_disc != null and is_equal_approx(hud.melee_disc.modulate.a, 1.0)
	var banner_clear: bool = hud.banner_label != null and hud.banner_label.visible
	_expect(result_ok and dim_cleared and disc_clear and banner_clear,
		"HUD 暗场中直接 show_result：结算卡可见且自动解除暗场，技能盘 α=%.2f 横幅可见=%s" % [
			hud.melee_disc.modulate.a if hud.melee_disc else -1.0, str(banner_clear)])

## AudioManager.set_ko_slowmo(true→false) 音高必须回 1.0，reset_ko_slowmo 立即复位不依赖 Tween。
func _check_audio_ko_pitch() -> void:
	var am: AudioProbe = AudioManager
	if am == null or not is_instance_valid(am.bgm_player) or not is_instance_valid(am._outgoing):
		_expect(false, "AudioManager BGM 播放器可用（KO 音高回归前提）")
		return
	am.set_ko_slowmo(false)
	am.reset_ko_slowmo()
	var base_ok: bool = is_equal_approx(am.bgm_player.pitch_scale, 1.0) and is_equal_approx(am._outgoing.pitch_scale, 1.0)
	am.set_ko_slowmo(true)
	for i: int in range(90):
		if am._pitch_tween == null:
			break
		await get_tree().process_frame
	var slow_ok: bool = am._ko_active and is_equal_approx(am.bgm_player.pitch_scale, 0.72) \
		and is_equal_approx(am._outgoing.pitch_scale, 0.72)
	am.set_ko_slowmo(false)
	for i: int in range(90):
		if am._pitch_tween == null:
			break
		await get_tree().process_frame
	var restored: bool = not am._ko_active and is_equal_approx(am.bgm_player.pitch_scale, 1.0) \
		and is_equal_approx(am._outgoing.pitch_scale, 1.0) and is_zero_approx(am._ko_mix)
	am.set_ko_slowmo(true)
	am.reset_ko_slowmo()
	var force_ok: bool = not am._ko_active and am._pitch_tween == null \
		and is_equal_approx(am.bgm_player.pitch_scale, 1.0) and is_equal_approx(am._outgoing.pitch_scale, 1.0)
	_expect(base_ok and slow_ok and restored and force_ok,
		"AudioManager KO 慢放 true→false 音高 1.0→0.72→1.0 恢复，reset_ko_slowmo 立即复位 (bgm=%.3f out=%.3f)" % [
			am.bgm_player.pitch_scale, am._outgoing.pitch_scale])
	am.reset_ko_slowmo()

## HUD 退树：7 个 Tween 全部终止并置空，三套遮罩状态位复位，无 ObjectDB 残留。
func _check_hud_exit_cleanup(arena: ArenaMain) -> void:
	var hud: HUD = arena.hud
	# 让 cutin / KO / banner / result / rank 五类 Tween 同时处于运行态。
	hud.set_cutin_dim(true)
	hud.set_cinematic_ko(true)
	hud.show_banner("第 2 回合", Color(1.0, 0.86, 0.25), 99.0)
	hud.set_cinematic_ko(false)
	hud.show_result("K.O. — 退树清理", "零泄漏回归", {"match_time": 1, "max_combo": 0, "damage_dealt": 0, "domain_count": 0})
	await get_tree().process_frame
	await get_tree().process_frame
	var armed: bool = (hud._cutin_fade != null and hud._cutin_fade.is_running()) \
		or (hud._ko_fade != null and hud._ko_fade.is_running()) \
		or (hud._result_tween != null and hud._result_tween.is_running())
	var cutin: Tween = hud._cutin_fade
	var ko: Tween = hud._ko_fade
	var result_tween: Tween = hud._result_tween
	var rank_tween: Tween = hud._result_rank_tween
	var banner_tween: Tween = hud._banner_tween
	var fx: ScreenFxLayer = arena.screen_fx
	var me: FighterController = arena.get_local_fighter()
	fx.trigger_domain_clash()
	remove_child(arena)
	_expect(not fx.is_processing() and not fx.visible and fx._mats.is_empty() and fx.get_active_effects().is_empty()
		and not me.combo_changed.is_connected(fx._on_combo_changed) and not me.air_charges_changed.is_connected(fx._on_air_charges),
		"特效层退树清空材质、脉冲和角色信号")
	var all_killed: bool = true
	for tween: Tween in [cutin, ko, result_tween, rank_tween, banner_tween]:
		# kill() 后 Tween 对象在本帧末才释放，is_valid() 仍为 true；以 is_running() 判定是否真正停止。
		if tween != null and tween.is_running():
			all_killed = false
	var refs_null: bool = hud._ko_fade == null and hud._cutin_fade == null and hud._banner_tween == null \
		and hud._result_tween == null and hud._result_rank_tween == null \
		and hud._combo_tween == null and hud._combo_dmg_tween == null
	var flags_reset: bool = not hud._cutin_dimmed and not hud._cinematic and not hud._modal_blocked
	_expect(armed and all_killed and refs_null and flags_reset,
		"HUD 退树：cutin/KO/banner/result/rank Tween 全部终止并置空，三套遮罩状态位复位")

func _run() -> void:
	await get_tree().process_frame
	var orig_touch_mode: int = int(GameState.touch_control_mode)

	# 1. MainMenu 跨分辨率（首页 / 选人 / 联机）核心容器零越界
	var mm_ps: PackedScene = load("res://scenes/MainMenu.tscn") as PackedScene
	var menu: MainMenu = mm_ps.instantiate() as MainMenu
	add_child(menu)
	await get_tree().process_frame
	for sz: Vector2i in RESOLUTIONS:
		await _set_res(sz)
		var vp: Vector2 = Vector2(sz)
		for page_name: String in ["home", "roster", "lan"]:
			menu.show_page(page_name)
			await get_tree().process_frame
			var panel: Control = null
			if page_name == "home":
				panel = menu.get("page_home") as Control
			elif page_name == "roster":
				panel = menu.get("page_roster") as Control
			else:
				panel = menu.get("page_lan") as Control
			var ok_vis: bool = panel != null and panel.visible
			var ok_bounds: bool = ok_vis and _rect_inside_vp(panel.get_global_rect(), vp, 8.0)
			_expect(ok_bounds, "MainMenu[%s] @ %dx%d 面板在视口内 (rect=%s)" % [page_name, sz.x, sz.y, panel.get_global_rect() if panel else Rect2()])
		if sz.y == 720:
			menu.show_page("home")
			menu._open_history()
			await get_tree().process_frame
			await get_tree().process_frame
			var history_ok: bool = _modal_fits(menu.history_overlay, vp)
			if menu.history_overlay != null:
				menu._close_history()
			await get_tree().process_frame
			_expect(history_ok and menu.history_overlay == null,
				"HistoryOverlay @ %dx%d 卡片四边至少留 4px 且正常关闭" % [sz.x, sz.y])

			menu._toggle_guide()
			await get_tree().process_frame
			await get_tree().process_frame
			var guide_ok: bool = _modal_fits(menu.guide_overlay, vp)
			menu._toggle_guide()
			_expect(guide_ok and not menu.guide_overlay.visible,
				"GuideOverlay @ %dx%d 卡片四边至少留 4px 且正常关闭" % [sz.x, sz.y])
	await _set_res(Vector2i(1600, 720))
	menu.show_page("home")
	_check_stage_drag(menu, 1120.0, true)
	_check_stage_drag(menu, 240.0, false)

	# show_page 不开动画，显式启动两个 Tween，保留引用验证 kill 生效。
	menu._tint_showcase(Color.WHITE)
	menu._switch_page(MainMenu.Page.ROSTER)
	var accent: Tween = menu.accent_tween
	var panel_tween: Tween = menu.active_panel_tween
	var armed: bool = accent != null and accent.is_running() and panel_tween != null and panel_tween.is_running() \
		and NetworkManager.rooms_updated.is_connected(menu._on_rooms_updated)
	remove_child(menu)
	_expect(armed and not accent.is_running() and not panel_tween.is_running()
		and menu.accent_tween == null and menu.active_panel_tween == null
		and not NetworkManager.rooms_updated.is_connected(menu._on_rooms_updated),
		"MainMenu 移出场景树后两个 Tween 均已停止并置空，rooms_updated 已断开")
	accent = null
	panel_tween = null
	menu.free()
	await get_tree().process_frame

	# 2. SettingsPanel 与 KeybindPanel 跨分辨率居中零溢出
	var sp: SettingsPanel = SettingsPanel.new()
	add_child(sp)
	var kp: KeybindPanel = KeybindPanel.new()
	add_child(kp)
	await get_tree().process_frame
	for sz: Vector2i in RESOLUTIONS:
		await _set_res(sz)
		var vp: Vector2 = Vector2(sz)
		sp.open_panel()
		await get_tree().process_frame
		var scard: Control = sp.find_child("SettingsCard", true, false) as Control
		_expect(scard != null and scard.size.y <= 645.0 and _rect_inside_vp(scard.get_global_rect(), vp, 6.0),
			"SettingsPanel @ %dx%d 高度<=645 且居中零溢出 (h=%.0f)" % [sz.x, sz.y, scard.size.y if scard else -1.0])
		sp.close_panel()

		kp.open_panel()
		await get_tree().process_frame
		var kcard: Control = kp.get("_card_panel") as Control
		_expect(kcard != null and _rect_inside_vp(kcard.get_global_rect(), vp, 6.0),
			"KeybindPanel @ %dx%d 居中零溢出 (size=%s)" % [sz.x, sz.y, kcard.size if kcard else Vector2.ZERO])
		kp.close_panel()
	sp.queue_free()
	kp.queue_free()
	await get_tree().process_frame

	# 3. DomainCutin 20:9 超宽全面屏 + 模拟手机刘海 SafeArea 校验
	var dc: DomainCutin = DomainCutin.new()
	add_child(dc)
	await _set_res(Vector2i(1600, 720))
	dc.debug_safe_insets = Vector4(52.0, 0.0, 52.0, 24.0)
	dc.try_play("whale")
	var elapsed: float = 0.0
	while elapsed < 0.32:
		await get_tree().process_frame
		elapsed += get_process_delta_time() / maxf(Engine.time_scale, 0.001)
	var banner_wrap: Control = dc.get("_banner_wrap") as Control
	var seal_ctrl: Control = dc.get("_seal") as Control
	var vb: Control = dc.get("_banner_vb") as Control
	_expect(dc.is_playing_cutin() and banner_wrap != null and banner_wrap.modulate.a >= 0.90,
		"DomainCutin @ 1600x720 0.32s 自然保持可见 (alpha=%.2f)" % (banner_wrap.modulate.a if banner_wrap else 0.0))
	_expect(seal_ctrl != null and seal_ctrl.global_position.x >= 50.0 and vb != null and vb.get_global_rect().end.x <= 1600.0 - 50.0,
		"DomainCutin @ 1600x720 SafeArea(52px) 篆印与文字严格落在安全区内")
	dc.stop_cutin()
	dc.queue_free()
	await get_tree().process_frame

	# 4. 真实 Arena HUD 在手机 20:9 (1600x720) 触控模式下：血条、雷达、摇杆、技能盘全在屏内且摇杆与雷达零重叠
	await _set_res(Vector2i(1600, 720))
	GameState.mode = GameState.GameMode.TRAINING
	GameState.match_format = GameState.MatchFormat.DUEL_1V1
	GameState.arena_scale_mode = GameState.ArenaScaleMode.GIANT
	GameState.selected_stage_id = "star_temple"
	var arena_ps: PackedScene = load("res://scenes/Arena.tscn") as PackedScene
	var arena: ArenaMain = arena_ps.instantiate() as ArenaMain
	add_child(arena)
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	GameState.set_touch_control_mode(GameState.TouchControlMode.ALWAYS_ON)
	await get_tree().process_frame
	arena.hud.set_training_visible(false)
	arena.hud.update_minimap(53.0, arena.fighters, arena.p1, {"active": false}, [])
	await get_tree().process_frame

	var vp20: Vector2 = Vector2(1600, 720)
	var hp1_r: Rect2 = arena.hud.p1_hp.get_global_rect()
	var hp2_r: Rect2 = arena.hud.p2_hp.get_global_rect()
	_expect(_rect_inside_vp(hp1_r, vp20) and _rect_inside_vp(hp2_r, vp20) and not hp1_r.intersects(hp2_r),
		"HUD 20:9 双斜切血条在视口内且互不重叠")

	var mtc: MobileTouchControls = arena.hud.get("touch_controls") as MobileTouchControls
	var mm: Control = arena.hud.get("_minimap") as Control
	var stick_c: Vector2 = mtc.get_stick_center() if mtc != null else Vector2.ZERO
	var stick_r: Rect2 = Rect2(stick_c - Vector2(68, 68), Vector2(136, 136))
	var mm_r: Rect2 = mm.get_global_rect() if mm != null else Rect2()
	_expect(mtc != null and mtc.visible and mm != null and mm.visible and not stick_r.intersects(mm_r),
		"HUD 20:9 手机触控模式：左摇杆与圆形雷达同时可见且零重叠")
	_expect(not arena.hud.settings_btn.text.contains("[Esc]"),
		"HUD 20:9 手机触控模式：右上设置按钮无 [Esc] PC 键帽穿帮")
	var mute_btn: Button = arena.hud._touch_mute_btn
	var mute_r: Rect2 = mute_btn.get_global_rect() if mute_btn != null else Rect2()
	_expect(mute_btn != null and mute_btn.is_visible_in_tree() and mute_r.has_area()
		and _rect_inside_vp(mute_r, vp20, 0.0) and not mute_r.intersects(hp2_r)
		and not mute_r.intersects(arena.hud.settings_btn.get_global_rect())
		and arena.hud._help_btn != null and not mute_r.intersects(arena.hud._help_btn.get_global_rect()),
		"HUD 1600x720 静音按钮完整可见，与 P2 血条、设置、帮助零重叠 (rect=%s)" % mute_r)

	# 同帧读取已布局的 HUD，避免下一帧训练场状态覆盖模拟对顶。
	arena.hud.update_domain_clash(true, "按量计费", "算力碾压", Color("#38B6FF"), Color("#2ED5A8"), 0.30, 3.4)
	var clash: HUD.DomainClashBar = arena.hud.domain_clash_bar
	var clash_r: Rect2 = clash.get_global_rect() if clash != null else Rect2()
	_expect(clash != null and clash.is_visible_in_tree() and clash_r.has_area() and clash_r.size.y == 42.0
		and _rect_inside_vp(clash_r, vp20, -1.0) and mm != null and mm.visible
		and not clash_r.intersects(hp1_r) and not clash_r.intersects(hp2_r) and not clash_r.intersects(mm_r),
		"DomainClashBar @ 1600x720 高 42px，屏内可见且与双血条、雷达零重叠 (rect=%s)" % clash_r)
	var shares: Vector2i = clash.get_share_percentages() if clash != null else Vector2i.ZERO
	_expect(shares == Vector2i(65, 35), "DomainClashBar balance=0.30 占比 65/35 (实际=%s)" % shares)
	arena.hud.update_domain_clash(false, "", "", Color.WHITE, Color.WHITE, 0.0, 0.0)

	await _check_camera_motion(arena)
	_check_switch_and_dash(arena)
	_check_pulses(arena)
	_check_combat_mix()

	# 5. Extra Round 2 聚焦回归：HUD 遮罩交错 / AudioManager KO 音高 / HUD 退树零泄漏清理。
	await _check_hud_mask_interleave(arena.hud)
	await _check_audio_ko_pitch()
	var camera_ref: WeakRef = weakref(arena.camera)
	var fx_ref: WeakRef = weakref(arena.screen_fx)
	await _check_hud_exit_cleanup(arena)

	arena.free()
	await get_tree().process_frame
	_expect(camera_ref.get_ref() == null and fx_ref.get_ref() == null, "场景释放后相机和屏效层弱引用清零")
	GameState.set_touch_control_mode(orig_touch_mode)
	GameState.arena_scale_mode = GameState.ArenaScaleMode.STANDARD

	print("RESPONSIVE_LAYOUT_QA=%s (checks=%d failures=%d)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	get_tree().quit(0 if failures == 0 else 1)
