extends Node
## 跨分辨率布局、手机触控、菜单退出与模拟刘海安全区回归

var checks: int = 0
var failures: int = 0

const RESOLUTIONS := [
	Vector2i(1280, 720),
	Vector2i(1600, 720),
	Vector2i(1920, 1080),
	Vector2i(2340, 1080),
]

func _ready() -> void:
	call_deferred("_run")

func _expect(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("[LAYOUT_QA] PASS  ", msg)
	else:
		failures += 1
		push_error("[LAYOUT_QA] FAIL  " + msg)
		print("[LAYOUT_QA] FAIL  ", msg)

func _set_res(sz: Vector2i) -> void:
	var win := get_window()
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
	var card := overlay.get_child(0) as PanelContainer
	return (card != null and card.is_visible_in_tree() and card.size.x > 0.0 and card.size.y > 0.0
		and _rect_inside_vp(card.get_global_rect(), vp, -4.0))

func _check_stage_drag(menu: MainMenu, start_x: float, should_rotate: bool) -> void:
	# 同帧完成手势，避免自动旋转和松手惯性影响读数。
	var initial_yaw := menu.turntable.rotation.y
	var touch := InputEventScreenTouch.new()
	touch.index = 2
	touch.position = Vector2(start_x, 380.0)
	touch.pressed = true
	menu._input(touch)
	var expected_finger := touch.index if should_rotate else -1
	var press_ok := menu._stage_touch_finger == expected_finger and menu.is_dragging_stage == should_rotate
	var drag := InputEventScreenDrag.new()
	drag.index = touch.index
	drag.position = touch.position + Vector2(120.0, 0.0)
	menu._input(drag)
	var drag_ok := menu._stage_touch_finger == expected_finger and menu.is_dragging_stage == should_rotate
	var yaw_delta := absf(angle_difference(initial_yaw, menu.turntable.rotation.y))
	var rotation_ok := yaw_delta > 0.5 if should_rotate else is_zero_approx(yaw_delta)
	touch.position = drag.position
	touch.pressed = false
	menu._input(touch)
	var released := menu._stage_touch_finger == -1 and not menu.is_dragging_stage
	_expect(press_ok and drag_ok and rotation_ok and released,
		"MainMenu @ 1600x720 %s (x=%d, Δyaw=%.3f, released=%s)" % [
			"右侧触控旋转" if should_rotate else "左侧不捕获触控", start_x, yaw_delta, released])

func _run() -> void:
	await get_tree().process_frame
	var orig_touch_mode: int = int(GameState.touch_control_mode)

	# 1. MainMenu 跨分辨率（首页 / 选人 / 联机）核心容器零越界
	var mm_ps := load("res://scenes/MainMenu.tscn") as PackedScene
	var menu := mm_ps.instantiate() as MainMenu
	add_child(menu)
	await get_tree().process_frame
	for sz in RESOLUTIONS:
		await _set_res(sz)
		var vp := Vector2(sz)
		for page_name in ["home", "roster", "lan"]:
			menu.show_page(page_name)
			await get_tree().process_frame
			var panel: Control = null
			if page_name == "home":
				panel = menu.get("page_home") as Control
			elif page_name == "roster":
				panel = menu.get("page_roster") as Control
			else:
				panel = menu.get("page_lan") as Control
			var ok_vis := panel != null and panel.visible
			var ok_bounds := ok_vis and _rect_inside_vp(panel.get_global_rect(), vp, 8.0)
			_expect(ok_bounds, "MainMenu[%s] @ %dx%d 面板在视口内 (rect=%s)" % [page_name, sz.x, sz.y, panel.get_global_rect() if panel else Rect2()])
		if sz.y == 720:
			menu.show_page("home")
			menu._open_history()
			await get_tree().process_frame
			await get_tree().process_frame
			var history_ok := _modal_fits(menu.history_overlay, vp)
			if menu.history_overlay != null:
				menu._close_history()
			await get_tree().process_frame
			_expect(history_ok and menu.history_overlay == null,
				"HistoryOverlay @ %dx%d 卡片四边至少留 4px 且正常关闭" % [sz.x, sz.y])

			menu._toggle_guide()
			await get_tree().process_frame
			await get_tree().process_frame
			var guide_ok := _modal_fits(menu.guide_overlay, vp)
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
	var accent := menu.accent_tween
	var panel_tween := menu.active_panel_tween
	var armed := accent != null and accent.is_running() and panel_tween != null and panel_tween.is_running() \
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
	var sp := SettingsPanel.new()
	add_child(sp)
	var kp := KeybindPanel.new()
	add_child(kp)
	await get_tree().process_frame
	for sz in RESOLUTIONS:
		await _set_res(sz)
		var vp := Vector2(sz)
		sp.open_panel()
		await get_tree().process_frame
		var scard := sp.find_child("SettingsCard", true, false) as Control
		_expect(scard != null and scard.size.y <= 645.0 and _rect_inside_vp(scard.get_global_rect(), vp, 6.0),
			"SettingsPanel @ %dx%d 高度<=645 且居中零溢出 (h=%.0f)" % [sz.x, sz.y, scard.size.y if scard else -1.0])
		sp.close_panel()

		kp.open_panel()
		await get_tree().process_frame
		var kcard := kp.get("_card_panel") as Control
		_expect(kcard != null and _rect_inside_vp(kcard.get_global_rect(), vp, 6.0),
			"KeybindPanel @ %dx%d 居中零溢出 (size=%s)" % [sz.x, sz.y, kcard.size if kcard else Vector2.ZERO])
		kp.close_panel()
	sp.queue_free()
	kp.queue_free()
	await get_tree().process_frame

	# 3. DomainCutin 20:9 超宽全面屏 + 模拟手机刘海 SafeArea 校验
	var dc := DomainCutin.new()
	add_child(dc)
	await _set_res(Vector2i(1600, 720))
	dc.debug_safe_insets = Vector4(52.0, 0.0, 52.0, 24.0)
	dc.try_play("whale")
	await get_tree().create_timer(0.32).timeout
	var wrap := dc.get("_banner_wrap") as Control
	var seal_ctrl := dc.get("_seal") as Control
	var vb := dc.get("_banner_vb") as Control
	_expect(dc.is_playing_cutin() and wrap != null and wrap.modulate.a >= 0.90,
		"DomainCutin @ 1600x720 0.32s 自然保持可见 (alpha=%.2f)" % (wrap.modulate.a if wrap else 0.0))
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
	var arena_ps := load("res://scenes/Arena.tscn") as PackedScene
	var arena := arena_ps.instantiate() as ArenaMain
	add_child(arena)
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	GameState.set_touch_control_mode(GameState.TouchControlMode.ALWAYS_ON)
	await get_tree().process_frame
	arena.hud.set_training_visible(false)
	arena.hud.update_minimap(53.0, arena.fighters, arena.p1, {"active": false}, [])
	await get_tree().process_frame

	var vp20 := Vector2(1600, 720)
	var hp1_r := arena.hud.p1_hp.get_global_rect()
	var hp2_r := arena.hud.p2_hp.get_global_rect()
	_expect(_rect_inside_vp(hp1_r, vp20) and _rect_inside_vp(hp2_r, vp20) and not hp1_r.intersects(hp2_r),
		"HUD 20:9 双斜切血条在视口内且互不重叠")

	var mtc: MobileTouchControls = arena.hud.get("touch_controls") as MobileTouchControls
	var mm: Control = arena.hud.get("_minimap") as Control
	var stick_c := mtc.get_stick_center() if mtc != null else Vector2.ZERO
	var stick_r := Rect2(stick_c - Vector2(68, 68), Vector2(136, 136))
	var mm_r := mm.get_global_rect() if mm != null else Rect2()
	_expect(mtc != null and mtc.visible and mm != null and mm.visible and not stick_r.intersects(mm_r),
		"HUD 20:9 手机触控模式：左摇杆与圆形雷达同时可见且零重叠")
	_expect(not arena.hud.settings_btn.text.contains("[Esc]"),
		"HUD 20:9 手机触控模式：右上设置按钮无 [Esc] PC 键帽穿帮")
	var mute_btn: Button = arena.hud._touch_mute_btn
	var mute_r := mute_btn.get_global_rect() if mute_btn != null else Rect2()
	_expect(mute_btn != null and mute_btn.is_visible_in_tree() and mute_r.has_area()
		and _rect_inside_vp(mute_r, vp20, 0.0) and not mute_r.intersects(hp2_r)
		and not mute_r.intersects(arena.hud.settings_btn.get_global_rect())
		and arena.hud._help_btn != null and not mute_r.intersects(arena.hud._help_btn.get_global_rect()),
		"HUD 1600x720 静音按钮完整可见，与 P2 血条、设置、帮助零重叠 (rect=%s)" % mute_r)

	# 同帧读取已布局的 HUD，避免下一帧训练场状态覆盖模拟对顶。
	arena.hud.update_domain_clash(true, "按量计费", "算力碾压", Color("#38B6FF"), Color("#2ED5A8"), 0.30, 3.4)
	var clash := arena.hud.domain_clash_bar
	var clash_r := clash.get_global_rect() if clash != null else Rect2()
	_expect(clash != null and clash.is_visible_in_tree() and clash_r.has_area() and clash_r.size.y == 42.0
		and _rect_inside_vp(clash_r, vp20, -1.0) and mm != null and mm.visible
		and not clash_r.intersects(hp1_r) and not clash_r.intersects(hp2_r) and not clash_r.intersects(mm_r),
		"DomainClashBar @ 1600x720 高 42px，屏内可见且与双血条、雷达零重叠 (rect=%s)" % clash_r)
	var shares := clash.get_share_percentages() if clash != null else Vector2i.ZERO
	_expect(shares == Vector2i(65, 35), "DomainClashBar balance=0.30 占比 65/35 (实际=%s)" % shares)
	arena.hud.update_domain_clash(false, "", "", Color.WHITE, Color.WHITE, 0.0, 0.0)

	arena.queue_free()
	await get_tree().process_frame
	GameState.set_touch_control_mode(orig_touch_mode)
	GameState.arena_scale_mode = GameState.ArenaScaleMode.STANDARD

	print("RESPONSIVE_LAYOUT_QA=%s (checks=%d failures=%d)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	get_tree().quit(0 if failures == 0 else 1)
