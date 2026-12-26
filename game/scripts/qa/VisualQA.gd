extends Node
## v0.3 确定性实机 GPU 8 场景验收器：大厅 / 星海神殿 / 4 大国漫修仙大阵 / 阵法对顶 / 技能2(巨鲸+封禁)

var out_dir: String = "D:/antigravity spacework/AI娘化3D格斗/assets/qa/"
var stage: int = 0
var wait_sec: float = 0.0
var cur_scene: Node = null
var busy: bool = false

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	_swap_to_menu()

func _swap_to_menu() -> void:
	if cur_scene: cur_scene.queue_free()
	await get_tree().process_frame
	cur_scene = load("res://scenes/MainMenu.tscn").instantiate()
	get_tree().root.add_child(cur_scene)
	wait_sec = 0.45
	stage = 1

func _swap_to_arena(p1_id: String, p2_id: String, next_stage: int, sec: float) -> void:
	if cur_scene: cur_scene.queue_free()
	await get_tree().process_frame
	GameState.mode = GameState.GameMode.TRAINING
	GameState.local_char_id = p1_id
	GameState.remote_char_id = p2_id
	cur_scene = load("res://scenes/Arena.tscn").instantiate()
	get_tree().root.add_child(cur_scene)
	wait_sec = sec
	stage = next_stage

func _capture(fname: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out_dir + fname)
	print("[QA SHOT] ", fname, " ", img.get_width(), "x", img.get_height())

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
			await _capture("qa_01_menu.png")
			await _swap_to_arena("whale", "chatgpt", 2, 0.45)
		2:
			cur_scene.match_state = "fighting"
			cur_scene.hud.banner_timer = 0.0
			cur_scene.hud.banner_label.text = ""
			await _capture("qa_02_arena.png")
			# DeepSeek 领域展开「按量计费」
			cur_scene.p1.ult = 100.0
			cur_scene.p1.try_skill("F")
			wait_sec = 0.85
			stage = 3
		3:
			await _capture("qa_03_domain_whale.png")
			await _swap_to_arena("claude", "whale", 4, 0.35)
		4:
			cur_scene.match_state = "fighting"
			cur_scene.hud.banner_label.text = ""
			cur_scene.p1.ult = 100.0
			cur_scene.p1.try_skill("F")
			wait_sec = 0.85
			stage = 5
		5:
			await _capture("qa_04_domain_claude.png")
			await _swap_to_arena("chatgpt", "gemini", 6, 0.35)
		6:
			cur_scene.match_state = "fighting"
			cur_scene.hud.banner_label.text = ""
			cur_scene.p1.ult = 100.0
			cur_scene.p1.try_skill("F")
			wait_sec = 0.85
			stage = 7
		7:
			await _capture("qa_05_domain_chatgpt.png")
			await _swap_to_arena("gemini", "claude", 8, 0.35)
		8:
			cur_scene.match_state = "fighting"
			cur_scene.hud.banner_label.text = ""
			cur_scene.p1.ult = 100.0
			cur_scene.p1.try_skill("F")
			wait_sec = 0.85
			stage = 9
		9:
			await _capture("qa_06_domain_gemini.png")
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
			await _capture("qa_07_domain_clash.png")
			await _swap_to_arena("whale", "chatgpt", 13, 0.35)
		13:
			# 技能2（E）：巨鲸冲击 + 平衡伤害实机验证
			cur_scene.match_state = "fighting"
			cur_scene.hud.banner_label.text = ""
			cur_scene.p1.try_skill("E")
			wait_sec = 0.42
			stage = 14
		14:
			await _capture("qa_08_combat_skills.png")
			print("[QA COMPLETE] ALL 8 REAL-GPU v0.3 SHOTS DONE!")
			get_tree().quit(0)
