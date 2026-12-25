extends Node
## 干净同步的实机 GPU 6 场景截图验收器

var out_dir: String = "D:/antigravity spacework/AI娘化3D格斗/assets/qa/"
var stage: int = 0
var frames_wait: int = 0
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
	frames_wait = 18
	stage = 1

func _swap_to_arena(p1_id: String, p2_id: String, next_stage: int, wait_f: int) -> void:
	if cur_scene: cur_scene.queue_free()
	await get_tree().process_frame
	GameState.mode = GameState.GameMode.TRAINING
	GameState.local_char_id = p1_id
	GameState.remote_char_id = p2_id
	cur_scene = load("res://scenes/Arena.tscn").instantiate()
	get_tree().root.add_child(cur_scene)
	frames_wait = wait_f
	stage = next_stage

func _capture(fname: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out_dir + fname)
	print("[QA SHOT] ", fname, " ", img.get_width(), "x", img.get_height())

func _process(_delta: float) -> void:
	if busy: return
	if frames_wait > 0:
		frames_wait -= 1
		return
	busy = true
	await _advance()
	busy = false

func _advance() -> void:
	match stage:
		1:
			await _capture("qa_01_menu.png")
			await _swap_to_arena("whale", "chatgpt", 2, 18)
		2:
			cur_scene.match_state = "fighting"
			cur_scene.hud.banner_timer = 0.0
			cur_scene.hud.banner_label.text = ""
			await _capture("qa_02_arena.png")
			# DeepSeek 释放巨型蓝鲸!
			cur_scene.p1.ult = 100.0
			cur_scene.p1.try_skill("F")
			frames_wait = 12
			stage = 3
		3:
			await _capture("qa_03_whale.png")
			await _swap_to_arena("claude", "whale", 4, 16)
		4:
			cur_scene.match_state = "fighting"
			cur_scene.hud.banner_label.text = ""
			cur_scene.p1.ult = 100.0
			cur_scene.p1.try_skill("F")
			frames_wait = 12
			stage = 5
		5:
			await _capture("qa_04_fengjin.png")
			await _swap_to_arena("chatgpt", "gemini", 6, 16)
		6:
			cur_scene.match_state = "fighting"
			cur_scene.hud.banner_label.text = ""
			cur_scene.p1.ult = 100.0
			cur_scene.p1.try_skill("F")
			frames_wait = 32
			stage = 7
		7:
			await _capture("qa_05_domain.png")
			await _swap_to_arena("gemini", "claude", 8, 16)
		8:
			cur_scene.match_state = "fighting"
			cur_scene.hud.banner_label.text = ""
			cur_scene.p1.ult = 100.0
			cur_scene.p1.try_skill("F")
			frames_wait = 16
			stage = 9
		9:
			await _capture("qa_06_gemini.png")
			print("[QA COMPLETE] ALL 6 REAL-GPU SHOTS DONE!")
			get_tree().quit(0)
