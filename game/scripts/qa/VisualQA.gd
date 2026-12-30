extends Node
## v0.3 确定性实机 GPU 8 场景验收器 + Wave D 动态多点位实战验收

const DynamicQa = preload("res://scripts/qa/DynamicQaChoreography.gd")

var out_dir: String = ""
var stage: int = 0
var wait_sec: float = 0.0
var cur_scene: Node = null
var obs_cam: Camera3D = null
var busy: bool = true
var _failed: bool = false

static func open_scene(tree: SceneTree, path: String) -> Node:
	var packed := load(path) as PackedScene
	if packed == null or not packed.can_instantiate():
		return null
	var scene := packed.instantiate()
	if scene == null:
		return null
	tree.root.add_child(scene)
	if not is_instance_valid(scene) or not scene.is_inside_tree():
		release_scene(scene)
		return null
	return scene

# 两个截图器都把场景挂在 root 下。释放整棵子树，连同相机、弹体、特效和子 Timer 一起回收。
static func release_scene(scene: Node) -> void:
	if not is_instance_valid(scene):
		return
	var arena := scene as ArenaMain
	if arena != null and is_instance_valid(arena.domain_overlay) and arena.domain_overlay.is_active:
		arena.domain_overlay.cancel_all()
	scene.free()

# 只在最后一个场景退出后调用。中途停音会清空下一场还要使用的音频池。
static func finish_qa(runner: Node, exit_code: int) -> void:
	var tree := runner.get_tree()
	tree.paused = false
	Engine.time_scale = 1.0
	NetworkManager.close_connection()
	Projectile.clear_visual_cache()
	ArenaMain.VfxLib.clear_cache()
	ArenaMain.Cc0Anims.clear_cache()
	AudioManager.stop_all_audio()
	# 退出回调只绑定 SceneTree，先销毁截图器及挂起的协程，给混音线程留出释放 WAV 的时间。
	var drain := tree.create_timer(0.5, true, false, true)
	drain.timeout.connect(tree.quit.bind(exit_code), Object.CONNECT_ONE_SHOT | Object.CONNECT_DEFERRED)
	runner.queue_free()

func _ready() -> void:
	out_dir = ProjectSettings.globalize_path("res://../assets/qa/").simplify_path()
	if not out_dir.ends_with("/"):
		out_dir += "/"
	DirAccess.make_dir_recursive_absolute(out_dir)
	await _swap_to_menu()
	busy = false

func _free_cur_scene() -> void:
	var old: Node = cur_scene
	cur_scene = null
	release_scene(old)
	if is_instance_valid(obs_cam):
		obs_cam.free()
	obs_cam = null

func _finish(error: String = "") -> void:
	if not error.is_empty():
		_failed = true
	set_process(false)
	_free_cur_scene()
	if error.is_empty():
		print("[QA COMPLETE] ALL 8 REAL-GPU v0.3 SHOTS DONE!")
	else:
		printerr("[QA ERROR] ", error)
	finish_qa(self, 0 if error.is_empty() else 1)

func _swap_to_menu() -> void:
	_free_cur_scene()
	await get_tree().process_frame
	cur_scene = open_scene(get_tree(), "res://scenes/MainMenu.tscn")
	if cur_scene == null:
		_finish("无法加载或挂载 MainMenu.tscn")
		return
	wait_sec = 0.45
	stage = 1

func _swap_to_arena(p1_id: String, p2_id: String, next_stage: int, sec: float) -> void:
	_free_cur_scene()
	await get_tree().process_frame
	GameState.mode = GameState.GameMode.TRAINING
	GameState.local_char_id = p1_id
	GameState.remote_char_id = p2_id
	cur_scene = open_scene(get_tree(), "res://scenes/Arena.tscn")
	var arena := cur_scene as ArenaMain
	if arena == null or arena.p1 == null or arena.p2 == null or arena.hud == null:
		_finish("Arena 初始化失败")
		return
	wait_sec = sec
	stage = next_stage

func _capture(fname: String) -> bool:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		_finish("截图为空 " + fname)
		return false
	var err := img.save_png(out_dir + fname)
	if err != OK:
		_finish("保存 PNG 失败 %s (%s)" % [fname, error_string(err)])
		return false
	print("[QA SHOT] ", fname, " ", img.get_width(), "x", img.get_height())
	return true

func _process(delta: float) -> void:
	if busy: return
	if wait_sec > 0.0:
		wait_sec -= delta
		return
	busy = true
	await _advance()
	busy = false

func _advance() -> void:
	match stage:
		1:
			if not await _capture("qa_01_menu.png"):
				return
			await _swap_to_arena("whale", "chatgpt", 2, 0.45)
		2:
			cur_scene.match_state = "fighting"
			cur_scene.hud.banner_timer = 0.0
			cur_scene.hud.banner_label.text = ""
			if not await _capture("qa_02_arena.png"):
				return
			# DeepSeek 领域展开「按量计费」
			cur_scene.p1.ult = 100.0
			cur_scene.p1.try_skill("F")
			wait_sec = 0.85
			stage = 3
		3:
			if not await _capture("qa_03_domain_whale.png"):
				return
			await _swap_to_arena("claude", "whale", 4, 0.35)
		4:
			cur_scene.match_state = "fighting"
			cur_scene.hud.banner_label.text = ""
			cur_scene.p1.ult = 100.0
			cur_scene.p1.try_skill("F")
			wait_sec = 0.85
			stage = 5
		5:
			if not await _capture("qa_04_domain_claude.png"):
				return
			await _swap_to_arena("chatgpt", "gemini", 6, 0.35)
		6:
			cur_scene.match_state = "fighting"
			cur_scene.hud.banner_label.text = ""
			cur_scene.p1.ult = 100.0
			cur_scene.p1.try_skill("F")
			wait_sec = 0.85
			stage = 7
		7:
			if not await _capture("qa_05_domain_chatgpt.png"):
				return
			await _swap_to_arena("gemini", "claude", 8, 0.35)
		8:
			cur_scene.match_state = "fighting"
			cur_scene.hud.banner_label.text = ""
			cur_scene.p1.ult = 100.0
			cur_scene.p1.try_skill("F")
			wait_sec = 0.85
			stage = 9
		9:
			if not await _capture("qa_06_domain_gemini.png"):
				return
			await _swap_to_arena("whale", "claude", 10, 0.35)
		10:
			# 双领域「阵法对顶」：按量计费 vs 合规审查
			cur_scene.match_state = "fighting"
			cur_scene.hud.banner_label.text = ""
			cur_scene.p1.ult = 100.0
			cur_scene.p2.ult = 100.0
			cur_scene.activate_domain(cur_scene.p1, Vector3.ZERO)
			wait_sec = 0.25
			stage = 11
		11:
			cur_scene.activate_domain(cur_scene.p2, Vector3.ZERO)
			cur_scene.domain_overlay.add_clash_pressure(0.24)
			wait_sec = 0.80
			stage = 12
		12:
			if not await _capture("qa_07_domain_clash.png"):
				return
			await _swap_to_arena("whale", "chatgpt", 13, 0.35)
		13:
			# 技能2（E）：巨鲸冲击 + 平衡伤害实机验证
			cur_scene.match_state = "fighting"
			cur_scene.hud.banner_label.text = ""
			cur_scene.p1.try_skill("E")
			wait_sec = 0.42
			stage = 14
		14:
			if not await _capture("qa_08_combat_skills.png"):
				return
			if await DynamicQa.run_all(self):
				_finish()
