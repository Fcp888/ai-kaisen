extends "res://scripts/qa/StageVisualQaShots.gd"
## v0.9.5 真实 GPU 多场地 & 攀岩跑酷 & 4 槽位大厅截图验收器（常驻根节点，不使用 change_scene_to_file）

const HistoryQA = preload("res://scripts/qa/UiSystemsQA.gd")
const DynamicQa = preload("res://scripts/qa/DynamicQaChoreography.gd")

func _ready() -> void:
	_initial_scale = GameState.arena_scale_mode
	_initial_barrier = GameState.domain_barrier_mode
	_initial_touch = GameState.touch_control_mode
	process_mode = Node.PROCESS_MODE_ALWAYS  # 暂停截图期间保持看门狗运行
	out_dir = ProjectSettings.globalize_path("res://../assets/qa/").simplify_path()
	if not out_dir.ends_with("/"):
		out_dir += "/"
	DirAccess.make_dir_recursive_absolute(out_dir)
	var win: Window = get_window()
	win.size = Vector2i(1440, 810)
	win.content_scale_size = Vector2i(1440, 810)
	NetworkManager.close_connection()
	call_deferred("_run")

func _run() -> void:
	await get_tree().process_frame
	if not await _capture_stage_previews():
		return
	if not await _capture_menu_previews():
		return
	if not await _capture_frost_citadel():
		return
	if not await _capture_temple_hud():
		return
	if not await _capture_bamboo_valley():
		return
	if not await _capture_match_history():
		return
	if not await _capture_domain_comparison():
		return
	if not await _capture_mobile_hud():
		return
	if not await _capture_domain_cutin():
		return
	if not await _capture_offcenter_domain():
		return
	if not await _capture_star_vfx():
		return
	if not await DynamicQa.run_all(self):
		return
	_finish.call_deferred()

func _capture_stage_previews() -> bool:
	# 1) star_temple + DUEL_1V1 (whale vs chatgpt)
	var arena1: ArenaMain = await _swap_to_arena("star_temple", GameState.MatchFormat.DUEL_1V1, "whale", "chatgpt")
	if arena1 == null or _failed:
		return false
	await _wait_for_shot(1.2)
	if not await _capture("v08_star_temple_hero.png"):
		return false

	# 2) sky_islands + FFA_4P（锁定主视角自西岛边缘眺望群岛、双栈桥与风柱，4P HUD 同框）
	var arena2: ArenaMain = await _swap_to_arena("sky_islands", GameState.MatchFormat.FFA_4P, "whale", "chatgpt")
	if arena2 == null or _failed:
		return false
	if arena2.fighters.size() >= 4:
		var g0: FighterController = arena2.fighters[0]
		var g1: FighterController = arena2.fighters[1]
		var g2: FighterController = arena2.fighters[2]
		g0.global_position = Vector3(-12.0, 3.25, 0.0)
		g1.global_position = Vector3(4.0, 0.15, -4.5)
		g2.global_position = Vector3(-14.8, 3.25, 3.2)
		for gf: FighterController in arena2.fighters:
			gf.velocity = Vector3.ZERO
		g0.opponent = g1
		g0.set_lock_on(true, false)
	await _wait_for_shot(1.2)
	if not await _capture("v08_sky_islands_hero.png"):
		return false

	# 3) cyber_tower + TEAM_2V2（机房天台 + 散热核心群 + 红蓝双方 2v2 HUD）
	var arena3: ArenaMain = await _swap_to_arena("cyber_tower", GameState.MatchFormat.TEAM_2V2, "whale", "chatgpt")
	if arena3 == null or _failed:
		return false
	if arena3.fighters.size() >= 4:
		var f0: FighterController = arena3.fighters[0]
		var f1: FighterController = arena3.fighters[1]
		var f2: FighterController = arena3.fighters[2]
		var f3: FighterController = arena3.fighters[3]
		f0.global_position = Vector3(-3.2, 0.15, 7.8)
		f1.global_position = Vector3(0.6, 0.15, 2.8)
		f2.global_position = Vector3(-2.6, 0.15, -1.5)
		f3.global_position = Vector3(2.6, 0.15, -3.6)
		for f: FighterController in arena3.fighters:
			f.velocity = Vector3.ZERO
		f0.opponent = f2
		f0.set_lock_on(true, false)
		# 主右血条绑定敌方 f2，额外槽位卡展示 1 名蓝队队友(f1) + 1 名红队敌人(f3)
		var hud_order: Array[FighterController] = [f0, f2, f1, f3]
		arena3.hud.bind_all_fighters(hud_order)
	await _wait_for_shot(1.2)
	if not await _capture("v08_cyber_tower_hero.png"):
		return false

	# 4) sky_islands 攀岩动作 + 可破坏柱掉落光球特写
	var arena4: ArenaMain = await _swap_to_arena("sky_islands", GameState.MatchFormat.DUEL_1V1, "whale", "chatgpt")
	if arena4 == null or _failed:
		return false
	await _wait_for_shot(1.2)
	if _failed:
		return false
	_setup_parkour_shot(arena4)
	if _failed:
		return false
	await _wait_for_shot(0.62)
	if _failed:
		return false
	if not await _capture("v08_parkour_action.png"):
		return false
	return true

func _capture_menu_previews() -> bool:
	# 5) MainMenu -> roster（场地说明与底部按钮）
	var menu: Node = await _swap_to_menu()
	if menu == null or _failed:
		return false
	GameState.selected_stage_id = "sky_islands"
	GameState.match_format = GameState.MatchFormat.TEAM_2V2
	menu.show_page("roster")
	_refresh_menu_state(menu)
	await _wait_for_shot(0.8)
	if not await _capture("v08_menu_roster_stage.png"):
		return false

	# 6) MainMenu -> lan（4 槽位大厅预览）
	GameState.match_format = GameState.MatchFormat.TEAM_2V2
	menu.show_page("lan")
	_refresh_menu_state(menu)
	await _wait_for_shot(0.8)
	if not await _capture("v08_menu_lan_4slot.png"):
		return false
	return true

func _capture_frost_citadel() -> bool:
	# 7) 玄冰剑阁双人对战，中央高台取景。
	var frost: ArenaMain = await _swap_to_arena("frost_citadel", GameState.MatchFormat.DUEL_1V1, "whale", "chatgpt")
	if frost == null or _failed:
		return false
	var decor: Node3D = frost.arena_builder.stage_root.get_node_or_null("FrostDecor") as Node3D
	if decor == null or not decor.is_visible_in_tree():
		_fail("frost_citadel 缺少可见的 FrostDecor")
		return false
	for i: int in range(2):
		var fighter: FighterController = frost.fighters[i]
		fighter.global_position = Vector3(-3.2 if i == 0 else 3.2, 4.7, 0.6)
		fighter.velocity = Vector3.ZERO
		fighter.opponent = frost.fighters[1 - i]
		fighter.set_lock_on(true, false)
	await _wait_for_shot(0.5)
	obs_cam = Camera3D.new()
	obs_cam.fov = 57.0
	frost.add_child(obs_cam)
	obs_cam.global_position = Vector3(1.1, 6.35, 8)
	obs_cam.look_at(Vector3(0, 7.35, 0), Vector3.UP)
	obs_cam.current = true
	if not await _capture("v09_frost_citadel_hero.png"):
		return false

	# 8) 复用剑阁机位，通过战斗菜单暂停，截图后恢复。
	frost._toggle_in_match_settings()
	if not get_tree().paused or not frost.settings_panel.visible or not frost.settings_panel.in_match_mode:
		_fail("玄冰剑阁未打开战斗暂停设置")
		return false
	var captured: bool = await _capture("v09_settings_pause.png")
	frost.settings_panel.close_panel()
	if not captured:
		return false
	if get_tree().paused:
		_fail("关闭设置后战斗仍暂停")
		return false

	# 9) 复用剑阁机位，双方均处于赛点。
	frost.hud.set_round_score(1, 1, 2)
	if not await _capture("v094_bo3_round_pips.png"):
		return false
	return true

func _capture_temple_hud() -> bool:
	# 10) 星庙训练面板。
	var temple: ArenaMain = await _swap_to_arena("star_temple", GameState.MatchFormat.DUEL_1V1, "whale", "chatgpt")
	if temple == null or _failed:
		return false
	await _wait_for_shot(1.2)
	# 暂停 ArenaMain 的逐帧统计，让截图保留指定数值。
	temple.set_process(false)
	temple.hud.set_training_visible(true)
	temple.hud.update_training_stats(412.5, 240.0, 560.0)
	if not await _capture("v094_training_lab.png"):
		return false
	temple.hud.set_training_visible(false)
	temple.set_process(true)
	# 11) 星庙战斗中的 F1 速查卡。
	temple.hud.toggle_help_card()
	if not temple.hud.help_card_visible():
		_fail("星庙战斗速查卡未打开")
		return false
	if not await _capture("v09_hud_help_card.png"):
		return false

	# 12) 结算时由 HUD 收起速查卡，展示四项统计与单机操作。
	temple.match_state = "over"
	temple.hud.show_result("K.O.", "胜利", {
		"winner_char_id": "whale",
		"match_time": 18.4, "max_combo": 7, "damage_dealt": 1020.0, "domain_count": 2,
	})
	var result: PanelContainer = temple.hud.result_panel
	if not result.is_visible_in_tree() or temple.hud.help_card_visible() or not temple.hud._result_stats.is_visible_in_tree():
		_fail("KO 结算卡或统计显示异常")
		return false
	var actions: Array[String] = []
	for button: Button in result.find_children("*", "Button", true, false):
		if button.is_visible_in_tree() and not button.disabled:
			actions.append(button.text)
	if not actions.has("再来一局") or not actions.has("返回大厅"):
		_fail("KO 结算操作缺失")
		return false
	if not await _capture("v09_hud_result_card.png"):
		return false
	return true

func _capture_bamboo_valley() -> bool:
	# 13) 青竹林谷双人对战，装饰尚未接入时仍可检查基础场景。
	if GameState.get_stage_order().has("bamboo_valley"):
		var bamboo: ArenaMain = await _swap_to_arena("bamboo_valley", GameState.MatchFormat.DUEL_1V1, "whale", "chatgpt")
		if bamboo == null or _failed:
			return false
		await _wait_for_shot(1.2)
		var stage_root: Node3D = bamboo.arena_builder.stage_root
		if stage_root == null or bamboo.arena_builder.current_stage_id != "bamboo_valley":
			_fail("青竹林谷未加载，取消截图")
			return false
		var bamboo_decor: Node3D = stage_root.get_node_or_null("BambooDecor") as Node3D
		if bamboo_decor == null:
			print("[STAGE_VQA] BambooDecor 尚未接入，仅截图基础场景")
		elif not bamboo_decor.is_visible_in_tree():
			_fail("bamboo_valley 的 BambooDecor 不可见")
			return false
		if not await _capture("v09_bamboo_valley_hero.png"):
			return false
	else:
		print("[STAGE_VQA] SKIP bamboo_valley 尚未注册")
	return true

func _capture_match_history() -> bool:
	# 14) The menu builds all labels synchronously. Restore before waiting for a frame.
	var home: MainMenu = await _swap_to_menu() as MainMenu
	if home == null or _failed:
		_fail("无法加载战绩菜单")
		return false
	if not HistoryQA.with_empty_history(_open_sample_history.bind(home)):
		_fail("战绩样例写入、弹窗或存档恢复失败")
		return false
	await _wait_for_shot(0.8)
	if not is_instance_valid(home.history_overlay) or not home.history_overlay.is_visible_in_tree():
		_fail("历史战绩板不可见")
		return false
	if not await _capture("v095_match_history_modal.png"):
		return false
	return true

func _capture_domain_comparison() -> bool:
	# 15) v0.11.0 超大场地（4.5×）+ 开放领域：拉高俯瞰，直观展现领域仅占超大场地约 1/4。
	GameState.domain_barrier_mode = GameState.DomainBarrierMode.OPEN
	GameState.arena_scale_mode = GameState.ArenaScaleMode.GIANT
	var giant: ArenaMain = await _swap_to_arena("star_temple", GameState.MatchFormat.DUEL_1V1, "whale", "chatgpt")
	if giant == null or _failed:
		return false
	if giant.arena_builder.arena_radius <= 40.0:
		_fail("GIANT 超大场未按超大半径构建: %.2f" % giant.arena_builder.arena_radius)
		return false
	_stage_domain_showcase(giant, "chatgpt")
	if _failed:
		return false
	obs_cam = Camera3D.new()
	obs_cam.fov = 58.0
	obs_cam.near = 0.1
	obs_cam.far = 520.0
	giant.add_child(obs_cam)
	obs_cam.global_position = Vector3(0.0, 118.0, 82.0)
	obs_cam.look_at(Vector3(0.0, 0.0, 0.0), Vector3.UP)
	obs_cam.current = true
	await _wait_for_shot(0.75)
	if _failed:
		return false
	if not await _capture("v0110_giant_arena_domain.png"):
		return false

	# 16) 标准场 + 封闭结界：清晰展示半球/圆柱经纬阵壁线条。
	GameState.domain_barrier_mode = GameState.DomainBarrierMode.CLOSED
	GameState.arena_scale_mode = GameState.ArenaScaleMode.STANDARD
	var closed: ArenaMain = await _swap_to_arena("star_temple", GameState.MatchFormat.DUEL_1V1, "whale", "chatgpt")
	if closed == null or _failed:
		return false
	_stage_domain_showcase(closed, "chatgpt")
	if _failed:
		return false
	obs_cam = Camera3D.new()
	obs_cam.fov = 62.0
	obs_cam.near = 0.1
	obs_cam.far = 220.0
	closed.add_child(obs_cam)
	obs_cam.global_position = Vector3(13.5, 9.6, 27.0)
	obs_cam.look_at(Vector3(0.0, 5.0, 0.0), Vector3.UP)
	obs_cam.current = true
	await _wait_for_shot(0.75)
	if _failed:
		return false
	if not await _capture("v0110_closed_barrier.png"):
		return false
	return true

func _capture_mobile_hud() -> bool:
	# 17) v0.11.2 斜切金属延迟残影血条 + 手机端多指虚拟摇杆与扇形触控预览
	var orig_touch_mode: int = int(GameState.get("touch_control_mode")) if GameState.get("touch_control_mode") != null else 0
	GameState.domain_barrier_mode = GameState.DomainBarrierMode.CLOSED
	GameState.arena_scale_mode = GameState.ArenaScaleMode.GIANT
	var mob: ArenaMain = await _swap_to_arena("star_temple", GameState.MatchFormat.DUEL_1V1, "whale", "chatgpt")
	if mob == null or _failed:
		return false
	if GameState.has_method("set_touch_control_mode"):
		GameState.call("set_touch_control_mode", 1)
	if mob.hud.has_method("set_touch_controls_preview"):
		mob.hud.call("set_touch_controls_preview", true)
	# 模拟高燃战况：P1 低血满能量濒死反杀态 + 护盾，P2 刚吃一套重连出现高亮延迟残影条！
	mob.p1.hp = mob.p1.max_hp * 0.24
	mob.p1.ult = 100.0
	mob.p1.shield_timer = 2.0
	mob.p1.hp_changed.emit(mob.p1.hp, mob.p1.max_hp)
	mob.p1.ult_changed.emit(mob.p1.ult, mob.p1.max_ult)
	await _wait_for_shot(0.18)
	mob.p2.hp = mob.p2.max_hp * 0.52
	mob.p2.hp_changed.emit(mob.p2.hp, mob.p2.max_hp)
	await _wait_for_shot(0.12)
	if _failed:
		return false
	if not await _capture("v0112_mobile_touch_hud.png"):
		return false
	if GameState.has_method("set_touch_control_mode"):
		GameState.call("set_touch_control_mode", orig_touch_mode)
	return true

func _capture_domain_cutin() -> bool:
	# 18) v0.11.7 国漫篆印领域切入实拍：star_temple + CLOSED 封闭结界，立绘/速度线/双环篆印/封闭结界副标定格高光
	GameState.domain_barrier_mode = GameState.DomainBarrierMode.CLOSED
	GameState.arena_scale_mode = GameState.ArenaScaleMode.STANDARD
	var seal: ArenaMain = await _swap_to_arena("star_temple", GameState.MatchFormat.DUEL_1V1, "whale", "chatgpt")
	if seal == null or _failed:
		return false
	if seal.domain_cutin == null:
		_fail("领域切入节点 domain_cutin 缺失")
		return false
	# DomainCutin.gd 实际公开签名为 try_play(char_id: String) -> bool（无 .ogv 时内部走 _play_banner_cutin 国漫切入）。
	seal.domain_cutin.try_play("whale")
	await _wait_for_shot(0.38)
	if _failed:
		return false
	var dc: DomainCutin = seal.domain_cutin
	if not dc.is_playing_cutin() or not dc.visible or float(dc.get("_banner_wrap").modulate.a) < 0.90:
		_fail("领域切入未自然展开显现（playing=%s vis=%s alpha=%.2f）" % [dc.is_playing_cutin(), dc.visible, float(dc.get("_banner_wrap").modulate.a)])
		return false
	if not await _capture("v0117_domain_cutin_seal.png"):
		return false
	dc.stop_cutin()
	dc._stop_banner_only()
	await get_tree().process_frame
	if dc.is_playing_cutin() or dc.visible:
		_fail("领域切入关闭后未干净复位")
		return false
	return true

# 19) 用真实领域驱动 HUD 的雷达快照，右上角布局只用于本次取景。
func _capture_offcenter_domain() -> bool:
	GameState.arena_scale_mode = GameState.ArenaScaleMode.GIANT
	GameState.domain_barrier_mode = GameState.DomainBarrierMode.CLOSED
	var arena: ArenaMain = await _swap_to_arena("star_temple", GameState.MatchFormat.DUEL_1V1, "chatgpt", "whale")
	if arena == null or _failed:
		return false
	var guides: Node = arena.arena_builder.stage_root.get_node_or_null("GroundGuideRings")
	if guides == null or not guides.has_node("ClosedDomainRefRing") or not guides.has_node("MidOuterRefRing"):
		_fail("GIANT 缺少 17.5m / 35m 刻度环")
		return false
	var center: Vector3 = Vector3(28, 0, 12)
	arena.p1.set_physics_process(false)
	arena.p1.global_position = center
	arena.p1.velocity = Vector3.ZERO
	arena.domain_overlay.activate(arena.p1, center, 60.0, arena.p1.char_id)
	obs_cam = Camera3D.new()
	obs_cam.fov = 54.0
	arena.add_child(obs_cam)
	obs_cam.global_position = Vector3(-21, 72, 65)
	obs_cam.look_at(Vector3(5, 0, 6), Vector3.UP)
	obs_cam.current = true
	await _wait_for_shot(0.75)
	if _failed:
		return false
	var radar: HUD.MinimapRadar = arena.hud._minimap
	if not is_instance_valid(radar) or not radar.is_visible_in_tree() or not radar.domain_active \
			or not radar.domain_closed or not radar.domain_center.is_equal_approx(center) \
			or not is_equal_approx(radar.domain_radius, GameState.DOMAIN_RADIUS_CLOSED):
		_fail("雷达未同步偏心封闭领域")
		return false
	radar.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_KEEP_SIZE)
	radar.position += Vector2(-36, 128)
	var ok: bool = await _capture("v0151_giant_offcenter_domain.png")
	arena.domain_overlay.cancel_all()
	return ok

# 20) 从场边低机位仰拍双层星轨，先开门再让白龙娘释放 E（技能 2）。
func _capture_star_vfx() -> bool:
	GameState.arena_scale_mode = GameState.ArenaScaleMode.STANDARD
	var arena: ArenaMain = await _swap_to_arena("star_temple", GameState.MatchFormat.DUEL_1V1, "chatgpt", "whale")
	if arena == null or _failed:
		return false
	var rings: Array[MeshInstance3D] = arena.arena_builder.ring_ornaments
	if rings.size() < 3 or not rings[1].material_override is ShaderMaterial or rings[2].material_override != rings[1].material_override:
		_fail("星庙双层幻彩星轨材质未加载")
		return false
	if is_instance_valid(arena.p2_ai):
		arena.p2_ai.set_physics_process(false)
	arena.p1.global_position = Vector3(2, 0, -8)
	arena.p2.global_position = Vector3(-5, 0, -8)
	arena.p1.opponent = arena.p2
	arena.p1.set_lock_on(true, false)
	obs_cam = Camera3D.new()
	obs_cam.fov = 58.0
	arena.add_child(obs_cam)
	obs_cam.global_position = Vector3(0, 0.65, -15)
	obs_cam.look_at(Vector3(0, 2.45, -8), Vector3.UP)
	obs_cam.current = true
	var portal: Node3D = ArenaMain.VfxLib.spawn_arcane_portal(arena, Vector3(-1.8, 0, -7), PI, 1.3)
	if portal == null:
		_fail("紫白漩涡门未生成")
		return false
	await _wait_for_shot(0.45)
	if _failed:
		return false
	if not arena.p1.try_skill("E"):
		_fail("白龙娘 E 施放失败")
		return false
	# 仅在出招期间允许完整特效，不调用设置保存接口。
	var low_perf: bool = arena._is_low_perf()
	if low_perf:
		arena.settings_panel.perf_mode_enabled = false
	for tick: int in range(30):
		await get_tree().physics_frame
		if arena.p1.cast_fired or _failed:
			break
	if low_perf:
		arena.settings_panel.perf_mode_enabled = true
	if _failed:
		return false
	if not arena.p1.cast_fired or not arena.has_node("LightningStrike"):
		_fail("白龙娘 E 未触发闪电")
		return false
	await _wait_for_shot(0.06)
	return await _capture("v0151_star_temple_iridescent_and_vfx.png")
