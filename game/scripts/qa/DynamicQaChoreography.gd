extends RefCounted
class_name DynamicQaChoreography
## Wave D + Wave I 动态多点位真实 GPU 视觉验收编排器：
## 驱动真实物理帧（physics_frame）、真实输入/AI/跑酷/空闪/双形态领域，以及受击分层反应与 3P/4P 多重领域对抗。

const WaveIShots = preload("res://scripts/qa/DynamicQaWaveIShots.gd")

static func run_all(runner: Node) -> bool:
	var saved: Dictionary = _snapshot_game_state()
	var completed: int = 0
	var ok: bool = true
	var shots: Array[Callable] = [
		Callable(DynamicQaChoreography, "_shot_cyber_wall_slide"),
		Callable(DynamicQaChoreography, "_shot_frost_wall_jump"),
		Callable(DynamicQaChoreography, "_shot_bamboo_clash"),
		Callable(DynamicQaChoreography, "_shot_sky_aerial_dodge"),
		Callable(DynamicQaChoreography, "_shot_star_4p_mixed_domains"),
	]
	for shot_fn: Callable in shots:
		if _is_failed(runner):
			ok = false
			break
		var shot_ok: bool = await shot_fn.call(runner)
		if not shot_ok or _is_failed(runner):
			ok = false
			break
		completed += 1
	if ok and not _is_failed(runner):
		var wave_i_done: int = await WaveIShots.run_all(runner)
		completed += maxi(0, wave_i_done)
		if wave_i_done != 4 or _is_failed(runner):
			ok = false
	_restore_game_state(saved)
	print("DYNAMIC_QA_SHOTS=%d" % completed)
	return ok and completed == 9

static func _snapshot_game_state() -> Dictionary:
	var slot_barriers: Array[int] = []
	var slot_customs: Array[bool] = []
	for slot: int in range(4):
		slot_barriers.append(GameState.get_slot_domain_barrier(slot))
		slot_customs.append(bool(GameState.call("is_slot_barrier_customized", slot)) if GameState.has_method("is_slot_barrier_customized") else false)
	return {
		"scale": int(GameState.arena_scale_mode), "barrier": int(GameState.domain_barrier_mode),
		"mode": int(GameState.mode), "format": int(GameState.match_format),
		"stage": str(GameState.selected_stage_id), "local_char": str(GameState.local_char_id),
		"remote_char": str(GameState.remote_char_id), "slot_barriers": slot_barriers, "slot_customs": slot_customs,
	}

static func _restore_game_state(saved: Dictionary) -> void:
	GameState.arena_scale_mode = int(saved["scale"]) as GameState.ArenaScaleMode
	GameState.domain_barrier_mode = int(saved["barrier"]) as GameState.DomainBarrierMode
	GameState.mode = int(saved["mode"]) as GameState.GameMode
	GameState.match_format = int(saved["format"]) as GameState.MatchFormat
	GameState.selected_stage_id = str(saved["stage"])
	GameState.local_char_id = str(saved["local_char"])
	GameState.remote_char_id = str(saved["remote_char"])
	var barriers: Array = saved["slot_barriers"] as Array
	var customs: Array = saved["slot_customs"] as Array
	for slot: int in range(mini(barriers.size(), customs.size())):
		GameState.set_slot_domain_barrier(slot, int(barriers[slot]), bool(customs[slot]))

static func _is_failed(runner: Node) -> bool:
	return "_failed" in runner and bool(runner.get("_failed"))

static func _fail(runner: Node, msg: String) -> void:
	if runner.has_method("_fail"):
		runner.call("_fail", msg)
	elif runner.has_method("_finish"):
		runner.call("_finish", msg)
	else:
		printerr("[DYN_QA] ERROR: ", msg)

static func _step_physics(tree: SceneTree, frames: int) -> void:
	for _i: int in range(frames):
		await tree.physics_frame

static func _place_fighter(f: FighterController, pos: Vector3) -> void:
	f.global_position = pos
	f.velocity = Vector3.ZERO

static func _open_dynamic_arena(runner: Node, stage_id: String, fmt: int, game_mode: int, p1_id: String, p2_id: String) -> ArenaMain:
	if runner.has_method("_free_cur_scene"):
		runner.call("_free_cur_scene")
	var tree: SceneTree = runner.get_tree()
	await tree.process_frame
	await tree.process_frame
	if _is_failed(runner):
		return null
	GameState.mode = game_mode as GameState.GameMode
	GameState.match_format = fmt as GameState.MatchFormat
	GameState.selected_stage_id = stage_id
	GameState.local_char_id = p1_id
	GameState.remote_char_id = p2_id
	var packed: PackedScene = load("res://scenes/Arena.tscn") as PackedScene
	if packed == null or not packed.can_instantiate():
		_fail(runner, "动态 QA 无法加载 Arena.tscn (%s)" % stage_id)
		return null
	var scene: Node = packed.instantiate()
	if scene == null:
		_fail(runner, "动态 QA 无法实例化 Arena.tscn (%s)" % stage_id)
		return null
	tree.root.add_child(scene)
	runner.set("cur_scene", scene)
	if not is_instance_valid(scene) or not scene.is_inside_tree():
		_fail(runner, "动态 QA 无法挂载 Arena.tscn (%s)" % stage_id)
		return null
	await tree.process_frame
	await tree.physics_frame
	await tree.process_frame
	var arena: ArenaMain = scene as ArenaMain
	if arena == null or arena.arena_builder == null or arena.p1 == null or arena.p2 == null or arena.hud == null:
		_fail(runner, "动态 QA Arena 初始化失败 (%s)" % stage_id)
		return null
	if arena.arena_builder.current_stage_id != stage_id:
		arena.arena_builder.build_stage(stage_id)
		await tree.physics_frame
	arena.match_state = "fighting"
	arena.intro_timer = 0.0
	for f: FighterController in arena.fighters:
		if is_instance_valid(f):
			f.set_physics_process(true)
	arena.hud.set_training_visible(false)
	arena.hud.banner_timer = 0.0
	arena.hud.banner_label.text = ""
	if arena.hud.has_method("set_screen_fx"):
		arena.hud.set_screen_fx("none", 0.0)
	return arena

static func _mount_cam(runner: Node, arena: ArenaMain, pos: Vector3, look_at_pos: Vector3, fov: float = 58.0, far_plane: float = 240.0) -> Camera3D:
	var cam: Camera3D = Camera3D.new()
	cam.fov = fov
	cam.near = 0.08
	cam.far = far_plane
	arena.add_child(cam)
	cam.global_position = pos
	cam.look_at(look_at_pos, Vector3.UP)
	cam.current = true
	if "obs_cam" in runner:
		runner.set("obs_cam", cam)
	return cam

static func _drive_world_dir(arena: ArenaMain, fighter: FighterController, world_dir: Vector3) -> void:
	var flat: Vector3 = Vector3(world_dir.x, 0.0, world_dir.z)
	if flat.length_squared() < 0.0001:
		fighter.virtual_move_vec = Vector2.ZERO
		return
	var dir_n: Vector3 = flat.normalized()
	var cb: Basis = arena.get_cam_basis()
	var fwd: Vector3 = Vector3(cb.z.x, 0.0, cb.z.z)
	var right: Vector3 = Vector3(cb.x.x, 0.0, cb.x.z)
	fwd = fwd.normalized() if fwd.length_squared() > 0.0001 else Vector3(0.0, 0.0, 1.0)
	right = right.normalized() if right.length_squared() > 0.0001 else Vector3(1.0, 0.0, 0.0)
	fighter.virtual_move_vec = Vector2(dir_n.dot(right), dir_n.dot(fwd)).limit_length(1.0)

static func _platform_box_extents(plat: StaticBody3D, fallback: Vector3) -> Vector3:
	for child: Node in plat.get_children():
		if child is CollisionShape3D:
			var cs: CollisionShape3D = child as CollisionShape3D
			if cs.shape is BoxShape3D:
				return (cs.shape as BoxShape3D).size * 0.5
	return fallback

static func _fmt_vec(v: Vector3) -> String:
	return "(%.1f,%.1f,%.1f)" % [v.x, v.y, v.z]

static func _capture_shot(runner: Node, fname: String) -> bool:
	await runner.get_tree().process_frame
	var ok: bool = await runner.call("_capture", fname)
	return ok

# 1) cyber_tower：空中前推贴近 5.0m 偏心高墙，真实物理帧推进直至 is_wall_sliding == true
static func _shot_cyber_wall_slide(runner: Node) -> bool:
	GameState.arena_scale_mode = GameState.ArenaScaleMode.STANDARD
	var arena: ArenaMain = await _open_dynamic_arena(runner, "cyber_tower", GameState.MatchFormat.DUEL_1V1, GameState.GameMode.TRAINING, "whale", "chatgpt")
	if arena == null:
		return false
	if is_instance_valid(arena.p2_ai):
		arena.p2_ai.set_physics_process(false)
	var p1: FighterController = arena.p1
	var p2: FighterController = arena.p2
	var plat: StaticBody3D = arena.arena_builder.platform_bodies[2] if arena.arena_builder.platform_bodies.size() > 2 else arena.arena_builder.platform_bodies[0]
	var half_ext: Vector3 = _platform_box_extents(plat, Vector3(3.8, 2.5, 3.1))
	var wall_z: float = plat.global_position.z + half_ext.z
	var start_pos: Vector3 = Vector3(plat.global_position.x, 0.15, wall_z + 3.0)
	p1.set_lock_on(false, false)
	_place_fighter(p1, start_pos)
	_place_fighter(p2, Vector3(plat.global_position.x + 1.5, plat.global_position.y + half_ext.y + 0.15, plat.global_position.z))
	var tree: SceneTree = runner.get_tree()
	await _step_physics(tree, 2)
	var into_wall: Vector3 = Vector3(0.0, 0.0, -1.0)
	var jumped: bool = false
	var slide_frames: int = 0
	for tick: int in range(95):
		_drive_world_dir(arena, p1, into_wall)
		if not jumped and (tick >= 10 or p1.global_position.z <= wall_z + 1.8):
			p1.trigger_virtual_action("jump")
			jumped = true
		await tree.physics_frame
		if p1.is_wall_sliding:
			slide_frames += 1
			if slide_frames >= 6:
				break
	p1.virtual_move_vec = Vector2.ZERO
	var moved: float = p1.global_position.distance_to(start_pos)
	var offcenter_r: float = Vector2(p1.global_position.x, p1.global_position.z).length()
	if not p1.is_wall_sliding or moved < 1.0 or offcenter_r < 8.0:
		_fail(runner, "dyn_cyber_wall_slide 未进入偏心滑墙态: slide=%s moved=%.2f r=%.2f pos=%s" % [p1.is_wall_sliding, moved, offcenter_r, _fmt_vec(p1.global_position)])
		return false
	_mount_cam(runner, arena, p1.global_position + Vector3(4.2, 0.75, 3.6), p1.global_position + Vector3(-0.3, 0.9, -0.5), 58.0)
	print("[DYN_QA][1] dyn_cyber_wall_slide.png p1=%s moved=%.2fm state=%s wall_slide=%s" % [_fmt_vec(p1.global_position), moved, p1.state_name, p1.is_wall_sliding])
	return await _capture_shot(runner, "dyn_cyber_wall_slide.png")

# 2) frost_citadel：偏心寒冰高台真实贴墙 → 蹬墙反跳 / 屋顶攀跃半空定格
static func _shot_frost_wall_jump(runner: Node) -> bool:
	GameState.arena_scale_mode = GameState.ArenaScaleMode.STANDARD
	var arena: ArenaMain = await _open_dynamic_arena(runner, "frost_citadel", GameState.MatchFormat.DUEL_1V1, GameState.GameMode.TRAINING, "claude", "whale")
	if arena == null:
		return false
	if is_instance_valid(arena.p2_ai):
		arena.p2_ai.set_physics_process(false)
	var p1: FighterController = arena.p1
	var p2: FighterController = arena.p2
	var plat: StaticBody3D = arena.arena_builder.platform_bodies[3] if arena.arena_builder.platform_bodies.size() > 3 else arena.arena_builder.platform_bodies[0]
	var half_ext: Vector3 = _platform_box_extents(plat, Vector3(4.5, 1.7, 3.0))
	var wall_z: float = plat.global_position.z + half_ext.z
	var start_pos: Vector3 = Vector3(plat.global_position.x + 2.2, 0.15, wall_z + 2.6)
	p1.set_lock_on(false, false)
	_place_fighter(p1, start_pos)
	_place_fighter(p2, Vector3(plat.global_position.x - 1.2, plat.global_position.y + half_ext.y + 0.15, plat.global_position.z + 0.5))
	var tree: SceneTree = runner.get_tree()
	await _step_physics(tree, 2)
	var into_wall: Vector3 = Vector3(0.0, 0.0, -1.0)
	var jumped: bool = false
	var gripped: bool = false
	var mantled: bool = false
	for tick: int in range(75):
		_drive_world_dir(arena, p1, into_wall)
		if not jumped and (tick >= 8 or p1.global_position.z <= wall_z + 1.25):
			p1.trigger_virtual_action("jump")
			jumped = true
		await tree.physics_frame
		if p1.is_wall_sliding or (p1.parkour != null and p1.parkour.is_climbing):
			gripped = true
			break
		if p1.parkour != null and p1.parkour.is_mantling:
			mantled = true
			break
	if gripped:
		_drive_world_dir(arena, p1, into_wall)
		p1.trigger_virtual_action("jump")
		await _step_physics(tree, 8)
	elif mantled:
		await _step_physics(tree, 4)
	p1.virtual_move_vec = Vector2.ZERO
	var wj_cnt: int = p1.parkour.wall_jump_count if p1.parkour != null else 0
	var moved: float = p1.global_position.distance_to(start_pos)
	var offcenter_r: float = Vector2(p1.global_position.x, p1.global_position.z).length()
	var aerial_or_climb: bool = (wj_cnt >= 1) or mantled or (not p1.is_on_floor() and p1.global_position.y >= 1.2)
	if not aerial_or_climb or moved < 1.2 or offcenter_r < 8.0:
		_fail(runner, "dyn_frost_wall_jump_rooftop 跑酷动作未生效: wj=%d mantle=%s y=%.2f moved=%.2f r=%.2f" % [wj_cnt, mantled, p1.global_position.y, moved, offcenter_r])
		return false
	_mount_cam(runner, arena, p1.global_position + Vector3(5.6, 0.35, 4.6), p1.global_position + Vector3(-0.9, 0.65, -1.6), 60.0)
	print("[DYN_QA][2] dyn_frost_wall_jump_rooftop.png p1=%s moved=%.2fm wj=%d mantle=%s state=%s" % [_fmt_vec(p1.global_position), moved, wj_cnt, mantled, p1.state_name])
	return await _capture_shot(runner, "dyn_frost_wall_jump_rooftop.png")

# 3) bamboo_valley：偏心竹林柱旁真实 AI/玩家对抗（走位 + 弹体/近战 + 受击闪光 + 动态机位）
static func _shot_bamboo_clash(runner: Node) -> bool:
	GameState.arena_scale_mode = GameState.ArenaScaleMode.STANDARD
	var arena: ArenaMain = await _open_dynamic_arena(runner, "bamboo_valley", GameState.MatchFormat.DUEL_1V1, GameState.GameMode.VS_AI, "whale", "chatgpt")
	if arena == null:
		return false
	var p1: FighterController = arena.p1
	var p2: FighterController = arena.p2
	var p1_start: Vector3 = Vector3(8.5, 0.15, 11.2)
	var p2_start: Vector3 = Vector3(14.6, 0.15, 6.2)
	_place_fighter(p1, p1_start)
	_place_fighter(p2, p2_start)
	p1.opponent = p2
	p2.opponent = p1
	p1.set_lock_on(true, false)
	if is_instance_valid(arena.p2_ai):
		arena.p2_ai.setup(p2, 2)
	var tree: SceneTree = runner.get_tree()
	await _step_physics(tree, 2)
	for tick: int in range(30):
		var to_enemy: Vector3 = p2.global_position - p1.global_position
		_drive_world_dir(arena, p1, to_enemy)
		if tick == 8:
			p1.try_skill("Q")
		elif tick == 18:
			if to_enemy.length() < 4.2:
				p1.try_attack()
			else:
				p1.try_skill("E")
		await tree.physics_frame
	if p2.flash_timer <= 0.0 and p1.flash_timer <= 0.0:
		p1.try_skill("Q")
		await _step_physics(tree, 6)
	p1.virtual_move_vec = Vector2.ZERO
	var p1_moved: float = p1.global_position.distance_to(p1_start)
	var p2_moved: float = p2.global_position.distance_to(p2_start)
	var mid: Vector3 = (p1.global_position + p2.global_position) * 0.5
	var offcenter_r: float = Vector2(mid.x, mid.z).length()
	if p1_moved < 0.55 or p2_moved < 0.35 or offcenter_r < 8.0:
		_fail(runner, "dyn_bamboo_offcenter_clash 偏心交锋位移不足: p1=%.2f p2=%.2f r=%.2f" % [p1_moved, p2_moved, offcenter_r])
		return false
	_mount_cam(runner, arena, mid + Vector3(-5.8, 3.8, -4.6), mid + Vector3(0.0, 1.2, 0.0), 58.0)
	print("[DYN_QA][3] dyn_bamboo_offcenter_clash.png p1=%s(%.2fm,%s) p2=%s(%.2fm,%s)" % [_fmt_vec(p1.global_position), p1_moved, p1.state_name, _fmt_vec(p2.global_position), p2_moved, p2.state_name])
	return await _capture_shot(runner, "dyn_bamboo_offcenter_clash.png")

# 4) sky_islands：浮空仙岛跨平台起跳 + 真实空中闪避残影 + 对手 AI 追击
static func _shot_sky_aerial_dodge(runner: Node) -> bool:
	GameState.arena_scale_mode = GameState.ArenaScaleMode.STANDARD
	var arena: ArenaMain = await _open_dynamic_arena(runner, "sky_islands", GameState.MatchFormat.DUEL_1V1, GameState.GameMode.VS_AI, "gemini", "claude")
	if arena == null:
		return false
	var p1: FighterController = arena.p1
	var p2: FighterController = arena.p2
	var p1_start: Vector3 = Vector3(-12.2, 3.35, -2.0)
	var p2_start: Vector3 = Vector3(-15.8, 3.35, 1.4)
	_place_fighter(p1, p1_start)
	_place_fighter(p2, p2_start)
	p1.opponent = p2
	p2.opponent = p1
	p1.set_lock_on(false, false)
	if is_instance_valid(arena.p2_ai):
		arena.p2_ai.setup(p2, 2)
	var tree: SceneTree = runner.get_tree()
	await _step_physics(tree, 2)
	var dash_dir: Vector3 = Vector3(0.72, 0.0, -0.69).normalized()
	for tick: int in range(29):
		_drive_world_dir(arena, p1, dash_dir)
		if tick == 9:
			p1.trigger_virtual_action("jump")
		elif tick == 20:
			p1.try_dodge(dash_dir)
		await tree.physics_frame
	p1.virtual_move_vec = Vector2.ZERO
	var p1_moved: float = p1.global_position.distance_to(p1_start)
	var p2_moved: float = p2.global_position.distance_to(p2_start)
	var air_dash_used: bool = p1.air_dashes_left < FighterController.MAX_AIR_DASHES
	if p1.is_on_floor() or not air_dash_used or p1_moved < 2.2 or p2_moved < 0.35:
		_fail(runner, "dyn_sky_aerial_dodge_combo 空中闪避未达标: floor=%s air_dash=%s p1=%.2f p2=%.2f" % [p1.is_on_floor(), air_dash_used, p1_moved, p2_moved])
		return false
	var focus: Vector3 = (p1.global_position + p2.global_position) * 0.5 + Vector3(0.0, 1.0, 0.0)
	_mount_cam(runner, arena, p1.global_position + Vector3(-5.4, 2.4, 8.8), focus, 60.0)
	print("[DYN_QA][4] dyn_sky_aerial_dodge_combo.png p1=%s(%.2fm,%s,air_dash=%d) p2=%s(%.2fm,%s)" % [_fmt_vec(p1.global_position), p1_moved, p1.state_name, p1.air_dashes_left, _fmt_vec(p2.global_position), p2_moved, p2.state_name])
	return await _capture_shot(runner, "dyn_sky_aerial_dodge_combo.png")

# 5) star_temple 超大场 4P 混战：4 名角色不同坐标/高度实时走位交火 + 偏心封闭/开放双形态领域同框
static func _shot_star_4p_mixed_domains(runner: Node) -> bool:
	GameState.arena_scale_mode = GameState.ArenaScaleMode.GIANT
	GameState.domain_barrier_mode = GameState.DomainBarrierMode.CLOSED
	GameState.set_slot_domain_barrier(0, GameState.DomainBarrierMode.CLOSED, true)
	GameState.set_slot_domain_barrier(1, GameState.DomainBarrierMode.OPEN, true)
	GameState.set_slot_domain_barrier(2, GameState.DomainBarrierMode.CLOSED, true)
	GameState.set_slot_domain_barrier(3, GameState.DomainBarrierMode.OPEN, true)
	var arena: ArenaMain = await _open_dynamic_arena(runner, "star_temple", GameState.MatchFormat.FFA_4P, GameState.GameMode.VS_AI, "whale", "chatgpt")
	if arena == null:
		return false
	if arena.fighters.size() < 4 or arena.arena_builder.arena_radius <= 40.0:
		_fail(runner, "dyn_star_4p_ffa_mixed_domains 4P 或超大场构建异常: count=%d r=%.1f" % [arena.fighters.size(), arena.arena_builder.arena_radius])
		return false
	var plats: Array[StaticBody3D] = arena.arena_builder.platform_bodies
	var p2_pos: Vector3 = Vector3(0.0, 3.0, -36.0)
	var p3_pos: Vector3 = Vector3(36.0, 3.0, 0.0)
	if plats.size() >= 3:
		var e0: Vector3 = _platform_box_extents(plats[0], Vector3(4.8, 1.3, 2.7))
		var e2: Vector3 = _platform_box_extents(plats[2], Vector3(2.7, 1.3, 4.8))
		p2_pos = Vector3(plats[0].global_position.x, plats[0].global_position.y + e0.y + 0.15, plats[0].global_position.z)
		p3_pos = Vector3(plats[2].global_position.x, plats[2].global_position.y + e2.y + 0.15, plats[2].global_position.z)
	var init_positions: Array[Vector3] = [Vector3(-20.0, 0.2, 12.0), Vector3(22.0, 0.2, -10.0), p2_pos, p3_pos]
	var starts: Array[Vector3] = []
	for i: int in range(4):
		_place_fighter(arena.fighters[i], init_positions[i])
		starts.append(init_positions[i])
	for ai: FighterAI in arena.ai_controllers:
		if is_instance_valid(ai) and is_instance_valid(ai.fighter):
			ai.setup(ai.fighter, 2)
	var tree: SceneTree = runner.get_tree()
	await _step_physics(tree, 2)
	var f0: FighterController = arena.fighters[0]
	var f1: FighterController = arena.fighters[1]
	f0.ult = 100.0
	arena.activate_domain(f0, f0.global_position)
	if is_instance_valid(arena.domain_cutin):
		arena.domain_cutin.stop_cutin()
		if arena.domain_cutin.has_method("_stop_banner_only"):
			arena.domain_cutin.call("_stop_banner_only")
	var open_overlay: DomainOverlay = DomainOverlay.new()
	open_overlay.name = "DynamicQaOpenDomain"
	arena.add_child(open_overlay)
	open_overlay.activate(f1, f1.global_position, 18.0, f1.char_id, GameState.DOMAIN_RADIUS_OPEN, false, f1.fighter_slot)
	var p0_dir: Vector3 = Vector3(0.84, 0.0, -0.54).normalized()
	for tick: int in range(32):
		_drive_world_dir(arena, f0, p0_dir)
		if tick == 10:
			f0.trigger_virtual_action("jump")
		elif tick == 18:
			f0.try_skill("Q")
			arena.fighters[2].try_skill("Q")
			arena.fighters[3].try_skill("Q")
		await tree.physics_frame
	f0.virtual_move_vec = Vector2.ZERO
	var moved_ok: int = 0
	var min_y: float = 999.0
	var max_y: float = -999.0
	var summary_parts: Array[String] = []
	for i: int in range(4):
		var f: FighterController = arena.fighters[i]
		var dist: float = f.global_position.distance_to(starts[i])
		if dist >= 0.4:
			moved_ok += 1
		min_y = minf(min_y, f.global_position.y)
		max_y = maxf(max_y, f.global_position.y)
		summary_parts.append("P%d=%s(%.2fm,%s)" % [i + 1, _fmt_vec(f.global_position), dist, f.state_name])
	var closed_ok: bool = arena.domain_overlay.is_active and arena.domain_overlay.is_closed_barrier and Vector2(arena.domain_overlay.center_pos.x, arena.domain_overlay.center_pos.z).length() >= 10.0
	var open_ok: bool = open_overlay.is_active and not open_overlay.is_closed_barrier and Vector2(open_overlay.center_pos.x, open_overlay.center_pos.z).length() >= 10.0
	if moved_ok < 3 or (max_y - min_y) < 1.2 or not closed_ok or not open_ok:
		open_overlay.cancel_all()
		open_overlay.queue_free()
		_fail(runner, "dyn_star_4p_ffa_mixed_domains 校验失败: moved=%d/4 dy=%.2f closed=%s open=%s" % [moved_ok, max_y - min_y, closed_ok, open_ok])
		return false
	_mount_cam(runner, arena, Vector3(0.0, 56.0, 62.0), Vector3(0.0, 2.0, 0.0), 60.0, 520.0)
	print("[DYN_QA][5] dyn_star_4p_ffa_mixed_domains.png %s closed=%s open=%s" % [" ".join(summary_parts), _fmt_vec(arena.domain_overlay.center_pos), _fmt_vec(open_overlay.center_pos)])
	var captured: bool = await _capture_shot(runner, "dyn_star_4p_ffa_mixed_domains.png")
	open_overlay.cancel_all()
	open_overlay.queue_free()
	arena.domain_overlay.cancel_all()
	return captured
