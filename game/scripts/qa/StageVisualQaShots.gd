extends Node
## 场景切换、拍摄与清理共用截图器节点，动态镜头也通过该节点访问相机和当前场景。

const VisualQA = preload("res://scripts/qa/VisualQA.gd")
const History = preload("res://scripts/autoload/MatchHistory.gd")
const TIMEOUT_SEC: float = 180.0

var out_dir: String = ""
var cur_scene: Node = null
var obs_cam: Camera3D = null
var _failed: bool = false
var _finished: bool = false
var _elapsed_total: float = 0.0
var _initial_scale: int
var _initial_barrier: int
var _initial_touch: int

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
	# 先销毁截图器及挂起的协程。由根窗口等待混音线程收尾，期间不改全局时间倍率。
	var tree: SceneTree = get_tree()
	tree.paused = false
	NetworkManager.close_connection()
	Projectile.clear_visual_cache()
	ArenaMain.VfxLib.clear_cache()
	ArenaMain.Cc0Anims.clear_cache()
	AudioManager.stop_all_audio()
	var drain: Tween = tree.root.create_tween().set_ignore_time_scale(true)
	drain.tween_interval(0.5)
	drain.finished.connect(tree.quit.bind(1 if _failed else 0), Object.CONNECT_ONE_SHOT | Object.CONNECT_DEFERRED)
	queue_free()

func _free_cur_scene() -> void:
	var old: Node = cur_scene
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
	var arena: ArenaMain = cur_scene as ArenaMain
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

# 和原截图节奏一样按游戏秒等待，暂停时随截图器继续，退树时自动取消。
func _wait_for_shot(seconds: float) -> void:
	var delay: Tween = create_tween()
	delay.tween_interval(seconds)
	await delay.finished

func _capture(fname: String) -> bool:
	if _failed:
		return false
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	if _failed:
		return false
	var img: Image = get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		_fail("截图为空: " + fname)
		return false
	if img.get_size() != Vector2i(1440, 810):
		_fail("截图尺寸错误: %s %s" % [fname, img.get_size()])
		return false
	var path: String = out_dir + fname
	var err: Error = img.save_png(path)
	if err != OK:
		_fail("保存 PNG 失败 err=%d: %s" % [err, path])
		return false
	print("[STAGE_VQA] %s %dx%d" % [fname, img.get_width(), img.get_height()])
	return true

## 为 v0.11.0 领域对比截图摆放双方并直接展开领域（绕过过场横幅，沿用 GameState 当前领域模式）。
func _stage_domain_showcase(arena: ArenaMain, char_id: String) -> void:
	if arena == null or arena.domain_overlay == null or arena.fighters.size() < 2:
		_fail("领域对比截图缺少可用战斗场景")
		return
	if arena.p2_ai != null and is_instance_valid(arena.p2_ai):
		arena.p2_ai.set_physics_process(false)
	var f1: FighterController = arena.fighters[0]
	var f2: FighterController = arena.fighters[1]
	f1.global_position = Vector3(-6.0, 0.2, 1.5)
	f2.global_position = Vector3(6.0, 0.2, -1.5)
	for f: FighterController in arena.fighters:
		f.velocity = Vector3.ZERO
	f1.opponent = f2
	f2.opponent = f1
	f1.set_lock_on(true, false)
	arena.domain_overlay.activate(f1, Vector3.ZERO, 60.0, char_id)

func _open_sample_history(home: MainMenu) -> bool:
	var samples: Array[Dictionary] = [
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
	for entry: Dictionary in samples:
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
	var builder: ArenaBuilder = arena.arena_builder
	if builder.platform_bodies.is_empty():
		_fail("sky_islands 缺少 platform_bodies")
		return
	var plat: StaticBody3D = builder.platform_bodies[0]
	# 平台0 +Z 面：面法线 +Z，面位置 z = pos.z + half_z
	var mi: MeshInstance3D = null
	for c: Node in plat.get_children():
		if c is MeshInstance3D:
			mi = c
			break
	var half_ext: Vector3 = Vector3(4.5, 1.6, 4.6)
	if mi != null and mi.mesh is BoxMesh:
		half_ext = ((mi.mesh as BoxMesh).size) * 0.5
	var face_z: float = plat.global_position.z + half_ext.z

	var p1: FighterController = arena.p1
	var into: Vector3 = Vector3(0.0, 0.0, -1.0)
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
			var anim: Animation = p1.anim_player.get_animation("Wall_Climb")
			if anim != null:
				anim.loop_mode = Animation.LOOP_LINEAR
		p1.anim_player.play("Wall_Climb", 0.0, 1.0)
		p1.anim_cur = "Wall_Climb"

	# 将 destructibles[0] 移到攀爬点与风柱之间的空地并击碎，生成可见 EnergyPickup
	var dests: Array[StageProps.DestructibleProp] = builder.destructibles
	if dests.is_empty():
		_fail("sky_islands 缺少 destructibles[0]")
		return
	var prop: StageProps.DestructibleProp = dests[0]
	if prop == null or not is_instance_valid(prop) or prop.is_broken:
		_fail("destructibles[0] 不可破坏或已销毁")
		return
	prop.global_position = Vector3(-11.2, 0.0, 6.6)
	prop.take_prop_damage(999.0, prop.global_position + Vector3(0.0, 1.5, 0.0))

	# 3/4 侧仰视角观察相机（低机位仰拍，同时收纳攀岩姿态、符文导轨、风柱与光球）
	obs_cam = Camera3D.new()
	obs_cam.fov = 60.0
	obs_cam.near = 0.05
	obs_cam.far = 220.0
	arena.add_child(obs_cam)
	obs_cam.global_position = Vector3(-10.0, 1.05, 11.9)
	obs_cam.look_at(Vector3(-11.2, 1.78, 5.8), Vector3.UP)
	obs_cam.current = true
