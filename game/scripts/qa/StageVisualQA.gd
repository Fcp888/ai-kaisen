extends Node
## v0.9.5 真实 GPU 多场地 & 攀岩跑酷 & 4 槽位大厅截图验收器（常驻根节点，不使用 change_scene_to_file）

var out_dir: String = ""
var cur_scene: Node = null
var obs_cam: Camera3D = null
var _failed: bool = false
var _finished: bool = false
var _elapsed_total: float = 0.0
var _initial_scale: int
var _initial_barrier: int
var _initial_touch: int

const VisualQA = preload("res://scripts/qa/VisualQA.gd")
const HistoryQA = preload("res://scripts/qa/UiSystemsQA.gd")
const History = preload("res://scripts/autoload/MatchHistory.gd")
const DynamicQa = preload("res://scripts/qa/DynamicQaChoreography.gd")
const TIMEOUT_SEC: float = 180.0

func _ready() -> void:
	_initial_scale = GameState.arena_scale_mode
	_initial_barrier = GameState.domain_barrier_mode
	_initial_touch = GameState.touch_control_mode
	process_mode = Node.PROCESS_MODE_ALWAYS  # 暂停截图期间保持看门狗运行
	out_dir = ProjectSettings.globalize_path("res://../assets/qa/").simplify_path()
	if not out_dir.ends_with("/"):
		out_dir += "/"
	DirAccess.make_dir_recursive_absolute(out_dir)
	var win := get_window()
	win.size = Vector2i(1440, 810)
	win.content_scale_size = Vector2i(1440, 810)
	Engine.time_scale = 1.0
	NetworkManager.close_connection()
	call_deferred("_run")

func _process(delta: float) -> void:
	if _finished or _failed:
		return
	_elapsed_total += delta
	if _elapsed_total > TIMEOUT_SEC:
		_fail("QA watchdog timeout after %.1fs" % _elapsed_total)

func _fail(msg: String) -> void:
	if _failed or _finished:
		return
	_failed = true
	print("[STAGE_VQA] ERROR: ", msg)
	# 在当前截图/看门狗回调返回后再拆场，避免回调继续访问已销毁的控件。
	_finish.call_deferred()

func _finish() -> void:
	if _finished:
		return
	_finished = true
	set_process(false)
	_free_cur_scene()
	GameState.arena_scale_mode = _initial_scale
	GameState.domain_barrier_mode = _initial_barrier
	if GameState.touch_control_mode != _initial_touch:
		GameState.set_touch_control_mode(_initial_touch)
	GameState.mode = GameState.GameMode.VS_AI
	GameState.match_format = GameState.MatchFormat.DUEL_1V1
	GameState.selected_stage_id = "star_temple"
	if not _failed:
		print("[STAGE_VQA] DONE")
	VisualQA.finish_qa(self, 1 if _failed else 0)

func _free_cur_scene() -> void:
	var old := cur_scene
	cur_scene = null
	VisualQA.release_scene(old)
	if not is_instance_valid(obs_cam):
		obs_cam = null
	else:
		obs_cam.free()
		obs_cam = null

func _prepare_swap() -> void:
	_free_cur_scene()
	await get_tree().process_frame
	await get_tree().process_frame
	Engine.time_scale = 1.0

func _swap_to_arena(stage_id: String, fmt: int, p1_id: String, p2_id: String) -> ArenaMain:
	await _prepare_swap()
	if _failed:
		return null
	GameState.mode = GameState.GameMode.TRAINING
	GameState.match_format = fmt as GameState.MatchFormat
	GameState.selected_stage_id = stage_id
	GameState.local_char_id = p1_id
	GameState.remote_char_id = p2_id
	cur_scene = VisualQA.open_scene(get_tree(), "res://scenes/Arena.tscn")
	if cur_scene == null:
		_fail("无法加载或挂载 Arena.tscn")
		return null
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	var arena := cur_scene as ArenaMain
	if arena == null or arena.arena_builder == null or arena.p1 == null or arena.p2 == null or arena.hud == null:
		_fail("Arena 初始化失败（stage=%s）" % stage_id)
		return null
	if arena.arena_builder.current_stage_id != stage_id:
		arena.arena_builder.build_stage(stage_id)
		await get_tree().physics_frame
	arena.match_state = "fighting"
	# 原有取景借用训练模式，只有专门的训练截图显示面板。
	arena.hud.set_training_visible(false)
	arena.hud.banner_timer = 0.0
	arena.hud.banner_label.text = ""
	if arena.hud.has_method("set_screen_fx"):
		arena.hud.set_screen_fx("none", 0.0)
	return arena

func _swap_to_menu() -> Node:
	await _prepare_swap()
	if _failed:
		return null
	GameState.mode = GameState.GameMode.VS_AI
	cur_scene = VisualQA.open_scene(get_tree(), "res://scenes/MainMenu.tscn")
	if cur_scene == null:
		_fail("无法加载或挂载 MainMenu.tscn")
		return null
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_instance_valid(cur_scene) or not cur_scene.has_method("show_page"):
		_fail("MainMenu 缺少 show_page 方法")
		return null
	return cur_scene

func _capture(fname: String) -> bool:
	if _failed:
		return false
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	if _failed:
		return false
	var img := get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		_fail("截图为空: " + fname)
		return false
	if img.get_size() != Vector2i(1440, 810):
		_fail("截图尺寸错误: %s %s" % [fname, img.get_size()])
		return false
	var path := out_dir + fname
	var err := img.save_png(path)
	if err != OK:
		_fail("保存 PNG 失败 err=%d: %s" % [err, path])
		return false
	print("[STAGE_VQA] %s %dx%d" % [fname, img.get_width(), img.get_height()])
	return true

func _run() -> void:
	await get_tree().process_frame

	# 1) star_temple + DUEL_1V1 (whale vs chatgpt)
	var arena1 := await _swap_to_arena("star_temple", GameState.MatchFormat.DUEL_1V1, "whale", "chatgpt")
	if arena1 == null or _failed:
		return
	await get_tree().create_timer(1.2).timeout
	if not await _capture("v08_star_temple_hero.png"):
		return

	# 2) sky_islands + FFA_4P（锁定主视角自西岛边缘眺望群岛、双栈桥与风柱，4P HUD 同框）
	var arena2 := await _swap_to_arena("sky_islands", GameState.MatchFormat.FFA_4P, "whale", "chatgpt")
	if arena2 == null or _failed:
		return
	if arena2.fighters.size() >= 4:
		var g0 := arena2.fighters[0]
		var g1 := arena2.fighters[1]
		var g2 := arena2.fighters[2]
		g0.global_position = Vector3(-12.0, 3.25, 0.0)
		g1.global_position = Vector3(4.0, 0.15, -4.5)
		g2.global_position = Vector3(-14.8, 3.25, 3.2)
		for gf in arena2.fighters:
			gf.velocity = Vector3.ZERO
		g0.opponent = g1
		g0.set_lock_on(true, false)
	await get_tree().create_timer(1.2).timeout
	if not await _capture("v08_sky_islands_hero.png"):
		return

	# 3) cyber_tower + TEAM_2V2（机房天台 + 散热核心群 + 红蓝双方 2v2 HUD）
	var arena3 := await _swap_to_arena("cyber_tower", GameState.MatchFormat.TEAM_2V2, "whale", "chatgpt")
	if arena3 == null or _failed:
		return
	if arena3.fighters.size() >= 4:
		var f0 := arena3.fighters[0]
		var f1 := arena3.fighters[1]
		var f2 := arena3.fighters[2]
		var f3 := arena3.fighters[3]
		f0.global_position = Vector3(-3.2, 0.15, 7.8)
		f1.global_position = Vector3(0.6, 0.15, 2.8)
		f2.global_position = Vector3(-2.6, 0.15, -1.5)
		f3.global_position = Vector3(2.6, 0.15, -3.6)
		for f in arena3.fighters:
			f.velocity = Vector3.ZERO
		f0.opponent = f2
		f0.set_lock_on(true, false)
		# 主右血条绑定敌方 f2，额外槽位卡展示 1 名蓝队队友(f1) + 1 名红队敌人(f3)
		var hud_order: Array[FighterController] = [f0, f2, f1, f3]
		arena3.hud.bind_all_fighters(hud_order)
	await get_tree().create_timer(1.2).timeout
	if not await _capture("v08_cyber_tower_hero.png"):
		return

	# 4) sky_islands 攀岩动作 + 可破坏柱掉落光球特写
	var arena4 := await _swap_to_arena("sky_islands", GameState.MatchFormat.DUEL_1V1, "whale", "chatgpt")
	if arena4 == null or _failed:
		return
	await get_tree().create_timer(1.2).timeout
	if _failed:
		return
	_setup_parkour_shot(arena4)
	if _failed:
		return
	await get_tree().create_timer(0.62).timeout
	if _failed:
		return
	if not await _capture("v08_parkour_action.png"):
		return

	# 5) MainMenu -> roster（场地说明与底部按钮）
	var menu := await _swap_to_menu()
	if menu == null or _failed:
		return
	GameState.selected_stage_id = "sky_islands"
	GameState.match_format = GameState.MatchFormat.TEAM_2V2
	menu.show_page("roster")
	_refresh_menu_state(menu)
	await get_tree().create_timer(0.8).timeout
	if not await _capture("v08_menu_roster_stage.png"):
		return

	# 6) MainMenu -> lan（4 槽位大厅预览）
	GameState.match_format = GameState.MatchFormat.TEAM_2V2
	menu.show_page("lan")
	_refresh_menu_state(menu)
	await get_tree().create_timer(0.8).timeout
	if not await _capture("v08_menu_lan_4slot.png"):
		return

	# 7) 玄冰剑阁双人对战，中央高台取景。
	var frost := await _swap_to_arena("frost_citadel", GameState.MatchFormat.DUEL_1V1, "whale", "chatgpt")
	if frost == null or _failed:
		return
	var decor := frost.arena_builder.stage_root.get_node_or_null("FrostDecor") as Node3D
	if decor == null or not decor.is_visible_in_tree():
		_fail("frost_citadel 缺少可见的 FrostDecor")
		return
	for i in range(2):
		var fighter := frost.fighters[i]
		fighter.global_position = Vector3(-3.2 if i == 0 else 3.2, 4.7, 0.6)
		fighter.velocity = Vector3.ZERO
		fighter.opponent = frost.fighters[1 - i]
		fighter.set_lock_on(true, false)
	await get_tree().create_timer(0.5).timeout
	obs_cam = Camera3D.new()
	obs_cam.fov = 57.0
	frost.add_child(obs_cam)
	obs_cam.global_position = Vector3(1.1, 6.35, 8)
	obs_cam.look_at(Vector3(0, 7.35, 0), Vector3.UP)
	obs_cam.current = true
	if not await _capture("v09_frost_citadel_hero.png"):
		return

	# 8) 复用剑阁机位，通过战斗菜单暂停，截图后恢复。
	frost._toggle_in_match_settings()
	if not get_tree().paused or not frost.settings_panel.visible or not frost.settings_panel.in_match_mode:
		_fail("玄冰剑阁未打开战斗暂停设置")
		return
	var captured := await _capture("v09_settings_pause.png")
	frost.settings_panel.close_panel()
	if not captured:
		return
	if get_tree().paused:
		_fail("关闭设置后战斗仍暂停")
		return

	# 9) 复用剑阁机位，双方均处于赛点。
	frost.hud.set_round_score(1, 1, 2)
	if not await _capture("v094_bo3_round_pips.png"):
		return

	# 10) 星庙训练面板。
	var temple := await _swap_to_arena("star_temple", GameState.MatchFormat.DUEL_1V1, "whale", "chatgpt")
	if temple == null or _failed:
		return
	await get_tree().create_timer(1.2).timeout
	# 暂停 ArenaMain 的逐帧统计，让截图保留指定数值。
	temple.set_process(false)
	temple.hud.set_training_visible(true)
	temple.hud.update_training_stats(412.5, 240.0, 560.0)
	if not await _capture("v094_training_lab.png"):
		return
	temple.hud.set_training_visible(false)
	temple.set_process(true)
	# 11) 星庙战斗中的 F1 速查卡。
	temple.hud.toggle_help_card()
	if not temple.hud.help_card_visible():
		_fail("星庙战斗速查卡未打开")
		return
	if not await _capture("v09_hud_help_card.png"):
		return

	# 12) 结算时由 HUD 收起速查卡，展示四项统计与单机操作。
	temple.match_state = "over"
	temple.hud.show_result("K.O.", "胜利", {
		"winner_char_id": "whale",
		"match_time": 18.4, "max_combo": 7, "damage_dealt": 1020.0, "domain_count": 2,
	})
	var result := temple.hud.result_panel
	if not result.is_visible_in_tree() or temple.hud.help_card_visible() or not temple.hud._result_stats.is_visible_in_tree():
		_fail("KO 结算卡或统计显示异常")
		return
	var actions: Array[String] = []
	for button: Button in result.find_children("*", "Button", true, false):
		if button.is_visible_in_tree() and not button.disabled:
			actions.append(button.text)
	if not actions.has("再来一局") or not actions.has("返回大厅"):
		_fail("KO 结算操作缺失")
		return
	if not await _capture("v09_hud_result_card.png"):
		return

	# 13) 青竹林谷双人对战，装饰尚未接入时仍可检查基础场景。
	if GameState.get_stage_order().has("bamboo_valley"):
		var bamboo := await _swap_to_arena("bamboo_valley", GameState.MatchFormat.DUEL_1V1, "whale", "chatgpt")
		if bamboo == null or _failed:
			return
		await get_tree().create_timer(1.2).timeout
		var stage_root := bamboo.arena_builder.stage_root
		if stage_root == null or bamboo.arena_builder.current_stage_id != "bamboo_valley":
			_fail("青竹林谷未加载，取消截图")
			return
		var bamboo_decor := stage_root.get_node_or_null("BambooDecor") as Node3D
		if bamboo_decor == null:
			print("[STAGE_VQA] BambooDecor 尚未接入，仅截图基础场景")
		elif not bamboo_decor.is_visible_in_tree():
			_fail("bamboo_valley 的 BambooDecor 不可见")
			return
		if not await _capture("v09_bamboo_valley_hero.png"):
			return
	else:
		print("[STAGE_VQA] SKIP bamboo_valley 尚未注册")

	# 14) The menu builds all labels synchronously. Restore before waiting for a frame.
	var home := await _swap_to_menu() as MainMenu
	if home == null or _failed:
		_fail("无法加载战绩菜单")
		return
	if not HistoryQA.with_empty_history(_open_sample_history.bind(home)):
		_fail("战绩样例写入、弹窗或存档恢复失败")
		return
	await get_tree().create_timer(0.8).timeout
	if not is_instance_valid(home.history_overlay) or not home.history_overlay.is_visible_in_tree():
		_fail("历史战绩板不可见")
		return
	if not await _capture("v095_match_history_modal.png"):
		return

	# 15) v0.11.0 超大场地（4.5×）+ 开放领域：拉高俯瞰，直观展现领域仅占超大场地约 1/4。
	GameState.domain_barrier_mode = GameState.DomainBarrierMode.OPEN
	GameState.arena_scale_mode = GameState.ArenaScaleMode.GIANT
	var giant := await _swap_to_arena("star_temple", GameState.MatchFormat.DUEL_1V1, "whale", "chatgpt")
	if giant == null or _failed:
		return
	if giant.arena_builder.arena_radius <= 40.0:
		_fail("GIANT 超大场未按超大半径构建: %.2f" % giant.arena_builder.arena_radius)
		return
	_stage_domain_showcase(giant, "chatgpt")
	if _failed:
		return
	obs_cam = Camera3D.new()
	obs_cam.fov = 58.0
	obs_cam.near = 0.1
	obs_cam.far = 520.0
	giant.add_child(obs_cam)
	obs_cam.global_position = Vector3(0.0, 118.0, 82.0)
	obs_cam.look_at(Vector3(0.0, 0.0, 0.0), Vector3.UP)
	obs_cam.current = true
	await get_tree().create_timer(0.75).timeout
	if _failed:
		return
	if not await _capture("v0110_giant_arena_domain.png"):
		return

	# 16) 标准场 + 封闭结界：清晰展示半球/圆柱经纬阵壁线条。
	GameState.domain_barrier_mode = GameState.DomainBarrierMode.CLOSED
	GameState.arena_scale_mode = GameState.ArenaScaleMode.STANDARD
	var closed := await _swap_to_arena("star_temple", GameState.MatchFormat.DUEL_1V1, "whale", "chatgpt")
	if closed == null or _failed:
		return
	_stage_domain_showcase(closed, "chatgpt")
	if _failed:
		return
	obs_cam = Camera3D.new()
	obs_cam.fov = 62.0
	obs_cam.near = 0.1
	obs_cam.far = 220.0
	closed.add_child(obs_cam)
	obs_cam.global_position = Vector3(13.5, 9.6, 27.0)
	obs_cam.look_at(Vector3(0.0, 5.0, 0.0), Vector3.UP)
	obs_cam.current = true
	await get_tree().create_timer(0.75).timeout
	if _failed:
		return
	if not await _capture("v0110_closed_barrier.png"):
		return

	# 17) v0.11.2 斜切金属延迟残影血条 + 手机端多指虚拟摇杆与扇形触控预览
	var orig_touch_mode: int = int(GameState.get("touch_control_mode")) if GameState.get("touch_control_mode") != null else 0
	GameState.domain_barrier_mode = GameState.DomainBarrierMode.CLOSED
	GameState.arena_scale_mode = GameState.ArenaScaleMode.GIANT
	var mob := await _swap_to_arena("star_temple", GameState.MatchFormat.DUEL_1V1, "whale", "chatgpt")
	if mob == null or _failed:
		return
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
	await get_tree().create_timer(0.18).timeout
	mob.p2.hp = mob.p2.max_hp * 0.52
	mob.p2.hp_changed.emit(mob.p2.hp, mob.p2.max_hp)
	await get_tree().create_timer(0.12).timeout
	if _failed:
		return
	if not await _capture("v0112_mobile_touch_hud.png"):
		return
	if GameState.has_method("set_touch_control_mode"):
		GameState.call("set_touch_control_mode", orig_touch_mode)

	# 18) v0.11.7 国漫篆印领域切入实拍：star_temple + CLOSED 封闭结界，立绘/速度线/双环篆印/封闭结界副标定格高光
	GameState.domain_barrier_mode = GameState.DomainBarrierMode.CLOSED
	GameState.arena_scale_mode = GameState.ArenaScaleMode.STANDARD
	var seal := await _swap_to_arena("star_temple", GameState.MatchFormat.DUEL_1V1, "whale", "chatgpt")
	if seal == null or _failed:
		return
	if seal.domain_cutin == null:
		_fail("领域切入节点 domain_cutin 缺失")
		return
	# DomainCutin.gd 实际公开签名为 try_play(char_id: String) -> bool（无 .ogv 时内部走 _play_banner_cutin 国漫切入）。
	seal.domain_cutin.try_play("whale")
	await get_tree().create_timer(0.38).timeout
	if _failed:
		return
	var dc: DomainCutin = seal.domain_cutin
	if not dc.is_playing_cutin() or not dc.visible or float(dc.get("_banner_wrap").modulate.a) < 0.90:
		_fail("领域切入未自然展开显现（playing=%s vis=%s alpha=%.2f）" % [dc.is_playing_cutin(), dc.visible, float(dc.get("_banner_wrap").modulate.a)])
		return
	if not await _capture("v0117_domain_cutin_seal.png"):
		return
	dc.stop_cutin()
	dc._stop_banner_only()
	await get_tree().process_frame
	if dc.is_playing_cutin() or dc.visible:
		_fail("领域切入关闭后未干净复位")
		return
	if not await _capture_offcenter_domain():
		return
	if not await _capture_star_vfx():
		return
	if not await DynamicQa.run_all(self):
		return
	_finish.call_deferred()

# 19) 用真实领域驱动 HUD 的雷达快照，右上角布局只用于本次取景。
func _capture_offcenter_domain() -> bool:
	GameState.arena_scale_mode = GameState.ArenaScaleMode.GIANT
	GameState.domain_barrier_mode = GameState.DomainBarrierMode.CLOSED
	var arena := await _swap_to_arena("star_temple", GameState.MatchFormat.DUEL_1V1, "chatgpt", "whale")
	if arena == null or _failed:
		return false
	var guides := arena.arena_builder.stage_root.get_node_or_null("GroundGuideRings")
	if guides == null or not guides.has_node("ClosedDomainRefRing") or not guides.has_node("MidOuterRefRing"):
		_fail("GIANT 缺少 17.5m / 35m 刻度环")
		return false
	var center := Vector3(28, 0, 12)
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
	await get_tree().create_timer(0.75).timeout
	if _failed:
		return false
	var radar := arena.hud._minimap
	if not is_instance_valid(radar) or not radar.is_visible_in_tree() or not radar.domain_active \
			or not radar.domain_closed or not radar.domain_center.is_equal_approx(center) \
			or not is_equal_approx(radar.domain_radius, GameState.DOMAIN_RADIUS_CLOSED):
		_fail("雷达未同步偏心封闭领域")
		return false
	radar.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_KEEP_SIZE)
	radar.position += Vector2(-36, 128)
	var ok := await _capture("v0151_giant_offcenter_domain.png")
	arena.domain_overlay.cancel_all()
	return ok

# 20) 从场边低机位仰拍双层星轨，先开门再让白龙娘释放 E（技能 2）。
func _capture_star_vfx() -> bool:
	GameState.arena_scale_mode = GameState.ArenaScaleMode.STANDARD
	var arena := await _swap_to_arena("star_temple", GameState.MatchFormat.DUEL_1V1, "chatgpt", "whale")
	if arena == null or _failed:
		return false
	var rings := arena.arena_builder.ring_ornaments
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
	var portal := ArenaMain.VfxLib.spawn_arcane_portal(arena, Vector3(-1.8, 0, -7), PI, 1.3)
	if portal == null:
		_fail("紫白漩涡门未生成")
		return false
	await get_tree().create_timer(0.45).timeout
	if _failed:
		return false
	if not arena.p1.try_skill("E"):
		_fail("白龙娘 E 施放失败")
		return false
	# 仅在出招期间允许完整特效，不调用设置保存接口。
	var low_perf := arena._is_low_perf()
	if low_perf:
		arena.settings_panel.perf_mode_enabled = false
	for tick in range(30):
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
	await get_tree().create_timer(0.06).timeout
	return await _capture("v0151_star_temple_iridescent_and_vfx.png")

## 为 v0.11.0 领域对比截图摆放双方并直接展开领域（绕过过场横幅，沿用 GameState 当前领域模式）。
func _stage_domain_showcase(arena: ArenaMain, char_id: String) -> void:
	if arena == null or arena.domain_overlay == null or arena.fighters.size() < 2:
		_fail("领域对比截图缺少可用战斗场景")
		return
	if arena.p2_ai != null and is_instance_valid(arena.p2_ai):
		arena.p2_ai.set_physics_process(false)
	var f1 := arena.fighters[0]
	var f2 := arena.fighters[1]
	f1.global_position = Vector3(-6.0, 0.2, 1.5)
	f2.global_position = Vector3(6.0, 0.2, -1.5)
	for f in arena.fighters: f.velocity = Vector3.ZERO
	f1.opponent = f2; f2.opponent = f1; f1.set_lock_on(true, false)
	arena.domain_overlay.activate(f1, Vector3.ZERO, 60.0, char_id)

func _open_sample_history(home: MainMenu) -> bool:
	var samples := [
		{"result": "平", "time_str": "2026-12-26 19:12:40", "enemy_char": "Gemini · 双子星",
			"stage_name": "霓虹算力塔", "diff_name": "困难", "duration_sec": 90, "max_combo": 6, "damage_dealt": 712, "domains": 1,
			"rank": "A", "rule_tag": "开放·4.5×"},
		{"result": "负", "time_str": "2026-12-26 19:16:02", "enemy_char": "Claude · 克劳德",
			"stage_name": "浮空仙岛", "diff_name": "宗师", "duration_sec": 62, "max_combo": 4, "damage_dealt": 586, "domains": 1,
			"rank": "B", "rule_tag": "封闭·1×"},
		{"result": "胜", "time_str": "2026-12-26 19:20:18", "enemy_char": "ChatGPT · 白龙娘",
			"stage_name": "星海神殿", "diff_name": "镜影", "duration_sec": 48, "max_combo": 9, "damage_dealt": 1080, "domains": 2,
			"rank": "S+", "rule_tag": "封闭·4.5×"},
	]
	for entry in samples:
		entry.player_char = "小鲸鲸 · DeepSeek"
		entry.format_label = "1v1"
		if History.record_match(entry) != OK:
			return false
	if History.load_entries().size() != 3 or not home.history_btn.is_visible_in_tree():
		return false
	home.history_btn.pressed.emit()
	return is_instance_valid(home.history_overlay)

func _refresh_menu_state(menu: Node) -> void:
	if menu.has_method("_refresh_stage_fmt_btns"):
		menu.call("_refresh_stage_fmt_btns")
	NetworkManager.match_config_changed.emit(GameState.selected_stage_id, int(GameState.match_format))
	NetworkManager.lobby_updated.emit(NetworkManager.lobby_peers.duplicate(true), GameState.selected_stage_id, int(GameState.match_format))

func _setup_parkour_shot(arena: ArenaMain) -> void:
	var builder := arena.arena_builder
	if builder.platform_bodies.is_empty():
		_fail("sky_islands 缺少 platform_bodies")
		return
	var plat: StaticBody3D = builder.platform_bodies[0]
	# 平台0 +Z 面：面法线 +Z，面位置 z = pos.z + half_z
	var mi: MeshInstance3D = null
	for c in plat.get_children():
		if c is MeshInstance3D:
			mi = c
			break
	var half_ext := Vector3(4.5, 1.6, 4.6)
	if mi != null and mi.mesh is BoxMesh:
		half_ext = ((mi.mesh as BoxMesh).size) * 0.5
	var face_z: float = plat.global_position.z + half_ext.z

	var p1 := arena.p1
	var into := Vector3(0.0, 0.0, -1.0)
	# 先贴地推墙触发一次真实 ParkourController 攀爬，再固定到中段机位展示攀岩姿态
	p1.set_lock_on(false, false)
	p1.global_position = Vector3(-13.8, 0.1, face_z + 0.56)
	p1.velocity = Vector3.ZERO
	p1.rotation.y = atan2(-into.x, -into.z)
	p1.wish_dir = into
	if p1.parkour != null:
		p1.parkour.setup(p1)
		p1.parkour.step_traversal(into, false, 0.016)

	# 固定中段攀岩位置（保持 Wall_Climb 动画播放，避免 3.2m 矮台 0.3s 内翻越出台）
	p1.set_physics_process(false)
	p1.velocity = Vector3.ZERO
	p1.wish_dir = into
	p1.global_position = Vector3(-13.8, 0.68, face_z + 0.52)
	p1.rotation.y = atan2(-into.x, -into.z)
	p1.state_name = "climb"
	if p1.parkour != null:
		p1.parkour.is_mantling = false
		p1.parkour.is_climbing = true
		p1.parkour.wall_normal = Vector3(0.0, 0.0, 1.0)
		p1.parkour.stamina = 68.0
	if p1.anim_player != null:
		if p1.anim_player.has_animation("Wall_Climb"):
			var anim := p1.anim_player.get_animation("Wall_Climb")
			if anim != null:
				anim.loop_mode = Animation.LOOP_LINEAR
		p1.anim_player.play("Wall_Climb", 0.0, 1.0)
		p1.anim_cur = "Wall_Climb"

	# 将 destructibles[0] 移到攀爬点与风柱之间的空地并击碎，生成可见 EnergyPickup
	var dests := builder.destructibles
	if dests.is_empty():
		_fail("sky_islands 缺少 destructibles[0]")
		return
	var prop := dests[0]
	if prop == null or not is_instance_valid(prop) or prop.is_broken:
		_fail("destructibles[0] 不可破坏或已销毁")
		return
	prop.global_position = Vector3(-11.2, 0.0, 6.6)
	prop.take_prop_damage(999.0, prop.global_position + Vector3(0.0, 1.5, 0.0))

	# 3/4 侧仰视角观察相机（低机位仰拍，同时收纳攀岩姿态、符文导轨、风柱与光球）
	obs_cam = Camera3D.new()
	obs_cam.fov = 60.0; obs_cam.near = 0.05; obs_cam.far = 220.0
	arena.add_child(obs_cam)
	obs_cam.global_position = Vector3(-10.0, 1.05, 11.9)
	obs_cam.look_at(Vector3(-11.2, 1.78, 5.8), Vector3.UP)
	obs_cam.current = true
