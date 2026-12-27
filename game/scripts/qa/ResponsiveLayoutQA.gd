extends Node
## v0.11.8 全端跨分辨率 & SafeArea UI 自动化布局巡检回归
## 覆盖：1280x720 (标准16:9)、1600x720 (手机20:9全面屏)、1920x1080 (1080p) 以及模拟刘海安全区

var checks: int = 0
var failures: int = 0

const RESOLUTIONS := [
	Vector2i(1280, 720),
	Vector2i(1600, 720),
	Vector2i(1920, 1080),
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

func _run() -> void:
	await get_tree().process_frame
	var orig_touch_mode: int = int(GameState.touch_control_mode)

	# 1. MainMenu 跨 3 种分辨率（首页 / 选人 / 联机）核心容器零越界
	var mm_ps := load("res://scenes/MainMenu.tscn") as PackedScene
	var menu := mm_ps.instantiate()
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
	menu.queue_free()
	await get_tree().process_frame

	# 2. SettingsPanel 与 KeybindPanel 跨 3 种分辨率居中零溢出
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

	arena.queue_free()
	await get_tree().process_frame
	GameState.set_touch_control_mode(orig_touch_mode)
	GameState.arena_scale_mode = GameState.ArenaScaleMode.STANDARD

	print("RESPONSIVE_LAYOUT_QA=%s (checks=%d failures=%d)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	get_tree().quit(0 if failures == 0 else 1)
