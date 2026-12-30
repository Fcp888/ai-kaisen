extends RefCounted
class_name DynamicQaWaveIShots
## Wave I 动态 GPU 视觉验收扩展：
## 1) 腹击弯腰 gut_fold 峰值近景；2) 贴脸大招 knockdown 躺地低机位；
## 3) 3 人三角共振领域对抗；4) 4 人四极湮灭临界领域对抗。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")
const HitRules = preload("res://scripts/combat/HitReactionRules.gd")
const HitPose = preload("res://scripts/fighter/modules/HitReactionPose.gd")

static func run_all(runner: Node) -> int:
	var saved: Dictionary = _snapshot_game_state()
	var completed: int = 0
	var shots: Array[Callable] = [
		Callable(DynamicQaWaveIShots, "_shot_hit_gut_fold"), Callable(DynamicQaWaveIShots, "_shot_hit_knockdown"),
		Callable(DynamicQaWaveIShots, "_shot_multi_domain_3way"), Callable(DynamicQaWaveIShots, "_shot_multi_domain_4way"),
	]
	for shot_fn: Callable in shots:
		if _is_failed(runner):
			break
		var shot_ok: bool = await shot_fn.call(runner)
		if not shot_ok or _is_failed(runner):
			break
		completed += 1
	_restore_game_state(saved)
	print("DYNAMIC_QA_WAVE_I=%d" % completed)
	return completed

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
		printerr("[DYN_QA_WAVE_I] ERROR: ", msg)

static func _step_physics(tree: SceneTree, frames: int) -> void:
	for _i: int in range(frames):
		await tree.physics_frame

static func _wait_floor(tree: SceneTree, f: FighterController, max_frames: int = 20) -> void:
	for _i: int in range(max_frames):
		await tree.physics_frame
		if is_instance_valid(f) and f.is_on_floor():
			break

static func _step_both(tree: SceneTree, frames: int) -> void:
	for _i: int in range(frames):
		await tree.physics_frame
		await tree.process_frame

static func _place_fighter(f: FighterController, pos: Vector3) -> void:
	f.global_position = pos
	f.velocity = Vector3.ZERO

static func _face_target(f: FighterController, target_pos: Vector3) -> void:
	var flat: Vector3 = Vector3(target_pos.x, f.global_position.y, target_pos.z)
	if f.global_position.distance_squared_to(flat) > 0.0004:
		f.look_at(flat, Vector3.UP)

static func _fmt_vec(v: Vector3) -> String:
	return "(%.1f,%.1f,%.1f)" % [v.x, v.y, v.z]

static func _clear_cutin_and_hud_fx(arena: ArenaMain, clear_screen_fx: bool = true) -> void:
	if is_instance_valid(arena.domain_cutin):
		arena.domain_cutin.stop_cutin()
		if arena.domain_cutin.has_method("_stop_banner_only"):
			arena.domain_cutin.call("_stop_banner_only")
	if is_instance_valid(arena.hud):
		arena.hud.banner_timer = 0.0
		arena.hud.banner_label.text = ""
		if clear_screen_fx and arena.hud.has_method("set_screen_fx"):
			arena.hud.set_screen_fx("none", 0.0)

static func _prep_duel_pair(p1: FighterController, p2: FighterController, p1_pos: Vector3, p2_pos: Vector3) -> void:
	p1.set_lock_on(true, false)
	_place_fighter(p1, p1_pos)
	_place_fighter(p2, p2_pos)
	p1.opponent = p2
	p2.opponent = p1
	_face_target(p1, p2_pos)
	_face_target(p2, p1_pos)
	p2.hp = p2.max_hp
	p2.shield_timer = 0.0
	p2.invuln_timer = 0.0
	HitRules.clear_state(p1, true)
	HitRules.clear_state(p2, true)

static func _open_arena(runner: Node, stage_id: String, fmt: int, game_mode: int, p1_id: String, p2_id: String) -> ArenaMain:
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
		_fail(runner, "Wave I 无法加载 Arena.tscn (%s)" % stage_id)
		return null
	var scene: Node = packed.instantiate()
	if scene == null:
		_fail(runner, "Wave I 无法实例化 Arena.tscn (%s)" % stage_id)
		return null
	tree.root.add_child(scene)
	runner.set("cur_scene", scene)
	if not is_instance_valid(scene) or not scene.is_inside_tree():
		_fail(runner, "Wave I 无法挂载 Arena.tscn (%s)" % stage_id)
		return null
	await tree.process_frame
	await tree.physics_frame
	await tree.process_frame
	var arena: ArenaMain = scene as ArenaMain
	if arena == null or arena.arena_builder == null or arena.p1 == null or arena.p2 == null or arena.hud == null:
		_fail(runner, "Wave I Arena 初始化失败 (%s)" % stage_id)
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
	_clear_cutin_and_hud_fx(arena)
	return arena

static func _mount_cam(runner: Node, arena: ArenaMain, pos: Vector3, look_at_pos: Vector3, fov: float = 56.0, far_plane: float = 260.0) -> Camera3D:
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

static func _capture_shot(runner: Node, fname: String) -> bool:
	await runner.get_tree().process_frame
	var ok: bool = await runner.call("_capture", fname)
	return ok

# 1) dyn_hit_gut_fold.png：真实第 3 段腹击重击触发 gut_fold，步进至弯腰捂腹峰值拍摄近景侧面/斜前方
static func _shot_hit_gut_fold(runner: Node) -> bool:
	GameState.arena_scale_mode = GameState.ArenaScaleMode.STANDARD
	var arena: ArenaMain = await _open_arena(runner, "bamboo_valley", GameState.MatchFormat.DUEL_1V1, GameState.GameMode.TRAINING, "whale", "claude")
	if arena == null:
		return false
	if is_instance_valid(arena.p2_ai):
		arena.p2_ai.set_physics_process(false)
	var p1: FighterController = arena.p1
	var p2: FighterController = arena.p2
	# 避开竹谷中央高台 [-4,4]x[0,2.2]x[-4,4] 与跃迁阵，选空旷平地交锋
	_prep_duel_pair(p1, p2, Vector3(5.2, 0.05, 7.2), Vector3(7.0, 0.05, 7.2))
	var tree: SceneTree = runner.get_tree()
	await _wait_floor(tree, p2, 20)
	_face_target(p1, p2.global_position)
	_face_target(p2, p1.global_position)
	var away_dir: Vector3 = p2.global_position - p1.global_position
	away_dir.y = 0.0
	var dir_n: Vector3 = away_dir.normalized() if away_dir.length_squared() > 0.0001 else Vector3.RIGHT
	var dist: float = p1.global_position.distance_to(p2.global_position)
	var impulse: Vector3 = HitRules.melee_impulse(3, dir_n, dist, p2.is_on_floor())
	p1.try_attack()
	var hit_ok: bool = p2.take_hit(52.0, impulse, false, p1, 0.0, {"attack_step": 3, "hit_kind": Feel.HIT_KIND_LIGHT, "skill_origin": "melee_3"})
	arena.spawn_fx_burst(p2.global_position + Vector3(-0.18, 1.02, 0.0), Color(1.0, 0.82, 0.34), 12, 0.18, 0.36)
	var peak_reached: bool = false
	for _tick: int in range(12):
		await tree.physics_frame
		await tree.process_frame
		var kind: String = str(p2.get_meta(HitRules.META_REACTION_KIND, ""))
		var prog: float = HitPose.resolve_progress(p2, HitPose.KEY_GUT_FOLD)
		if kind == HitRules.REACT_GUT_FOLD and prog >= 0.24:
			peak_reached = true
			break
	var final_kind: String = str(p2.get_meta(HitRules.META_REACTION_KIND, ""))
	var final_prog: float = HitPose.resolve_progress(p2, HitPose.KEY_GUT_FOLD)
	if not hit_ok or final_kind != HitRules.REACT_GUT_FOLD or p2.hitstun_timer <= 0.0:
		_fail(runner, "dyn_hit_gut_fold 未进入腹击弯腰态: hit=%s kind=%s prog=%.2f stun=%.2f peak=%s" % [hit_ok, final_kind, final_prog, p2.hitstun_timer, peak_reached])
		return false
	var p2_now: Vector3 = p2.global_position
	var cam_pos: Vector3 = Vector3(p2_now.x - 0.78, maxf(p2_now.y + 1.32, 1.38), p2_now.z + 2.98)
	var focus: Vector3 = Vector3(p2_now.x + 0.18, p2_now.y + 0.92, p2_now.z)
	_mount_cam(runner, arena, cam_pos, focus, 48.0)
	print("[DYN_QA_WAVE_I][1] dyn_hit_gut_fold.png p2=%s cam=%s kind=%s prog=%.2f stun=%.2f" % [_fmt_vec(p2_now), _fmt_vec(cam_pos), final_kind, final_prog, p2.hitstun_timer])
	var captured: bool = await _capture_shot(runner, "dyn_hit_gut_fold.png")
	HitRules.clear_state(p1, true)
	HitRules.clear_state(p2, true)
	return captured

# 2) dyn_hit_knockdown.png：真实贴脸大招触发 knockdown，步进至倒地/躺地瞬间低机位斜角拍摄
static func _shot_hit_knockdown(runner: Node) -> bool:
	GameState.arena_scale_mode = GameState.ArenaScaleMode.STANDARD
	var arena: ArenaMain = await _open_arena(runner, "cyber_tower", GameState.MatchFormat.DUEL_1V1, GameState.GameMode.TRAINING, "claude", "whale")
	if arena == null:
		return false
	if is_instance_valid(arena.p2_ai):
		arena.p2_ai.set_physics_process(false)
	var p1: FighterController = arena.p1
	var p2: FighterController = arena.p2
	_prep_duel_pair(p1, p2, Vector3(-1.6, 0.15, 0.0), Vector3(0.75, 0.15, 0.0))
	var tree: SceneTree = runner.get_tree()
	await _wait_floor(tree, p2, 20)
	_face_target(p1, p2.global_position)
	_face_target(p2, p1.global_position)
	var away_dir: Vector3 = p2.global_position - p1.global_position
	away_dir.y = 0.0
	var dir_n: Vector3 = away_dir.normalized() if away_dir.length_squared() > 0.0001 else Vector3.RIGHT
	HitRules.note_attacker_skill(p1, CombatIds.SLOT_F, "ult_finisher")
	var dmg: float = minf(110.0, maxf(90.0, p2.hp * 0.30))
	var impulse: Vector3 = dir_n * 12.2 + Vector3.UP * 4.4
	var hit_ok: bool = p2.take_hit(dmg, impulse, true, p1, 0.0, {"skill_slot": CombatIds.SLOT_F, "hit_kind": Feel.HIT_KIND_SHOCKWAVE})
	var reached_ground: bool = false
	for _tick: int in range(60):
		await tree.physics_frame
		var phase: String = str(p2.get_meta(HitRules.META_KNOCKDOWN_PHASE, ""))
		if phase == HitRules.KD_PHASE_GROUND:
			reached_ground = true
			break
	if reached_ground:
		await _step_both(tree, 3)
		arena.spawn_shockwave(p2.global_position + Vector3(0.0, 0.16, 0.0), Color(1.0, 0.44, 0.24), 5.6, 0.50)
		arena.spawn_fx_burst(p2.global_position + Vector3(0.0, 0.28, 0.0), Color(1.0, 0.72, 0.34), 10, 0.22, 0.38)
		await _step_both(tree, 2)
	var is_kd: bool = bool(p2.get_meta(HitRules.META_IS_KNOCKDOWN, false))
	var kd_phase: String = str(p2.get_meta(HitRules.META_KNOCKDOWN_PHASE, ""))
	if not hit_ok or not is_kd or kd_phase != HitRules.KD_PHASE_GROUND:
		_fail(runner, "dyn_hit_knockdown 未进入躺地态: hit=%s kd=%s phase=%s floor=%s" % [hit_ok, is_kd, kd_phase, p2.is_on_floor()])
		return false
	var p2_now: Vector3 = p2.global_position
	var cam_pos: Vector3 = Vector3(p2_now.x - 1.55, maxf(p2_now.y + 1.18, 1.25), p2_now.z + 3.15)
	var focus: Vector3 = Vector3(p2_now.x, p2_now.y + 0.46, p2_now.z)
	_mount_cam(runner, arena, cam_pos, focus, 50.0)
	print("[DYN_QA_WAVE_I][2] dyn_hit_knockdown.png p2=%s cam=%s kd=%s phase=%s stun=%.2f" % [_fmt_vec(p2_now), _fmt_vec(cam_pos), is_kd, kd_phase, p2.hitstun_timer])
	var captured: bool = await _capture_shot(runner, "dyn_hit_knockdown.png")
	HitRules.clear_state(p1, true)
	HitRules.clear_state(p2, true)
	return captured

# 3) dyn_multi_domain_3way.png：4P 混战触发 3 人同时领域对抗（三角共振）+ 3 段 DomainClashBar
static func _shot_multi_domain_3way(runner: Node) -> bool:
	GameState.arena_scale_mode = GameState.ArenaScaleMode.STANDARD
	GameState.domain_barrier_mode = GameState.DomainBarrierMode.CLOSED
	var arena: ArenaMain = await _open_arena(runner, "star_temple", GameState.MatchFormat.FFA_4P, GameState.GameMode.VS_AI, "whale", "chatgpt")
	if arena == null:
		return false
	if arena.fighters.size() < 4:
		_fail(runner, "dyn_multi_domain_3way 角色数量不足: %d" % arena.fighters.size())
		return false
	for ai: FighterAI in arena.ai_controllers:
		if is_instance_valid(ai):
			ai.set_physics_process(false)
	var positions: Array[Vector3] = [
		Vector3(0.0, 0.15, 7.6),
		Vector3(-6.6, 0.15, -3.8),
		Vector3(6.6, 0.15, -3.8),
		Vector3(0.0, 0.15, -17.5),
	]
	for i: int in range(4):
		var f: FighterController = arena.fighters[i]
		_place_fighter(f, positions[i])
		_face_target(f, Vector3.ZERO)
		f.ult = 100.0
	var tree: SceneTree = runner.get_tree()
	await _step_physics(tree, 2)
	for i: int in range(3):
		var caster: FighterController = arena.fighters[i]
		arena.activate_domain(caster, caster.global_position)
		_clear_cutin_and_hud_fx(arena, false)
	arena.domain_overlay.add_multi_clash_pressure(arena.fighters[0], 0.08)
	await _step_both(tree, 14)
	_clear_cutin_and_hud_fx(arena, false)
	await _step_both(tree, 2)
	var bar: Node = arena.hud.get("domain_clash_bar") as Node
	var bar_vis: bool = is_instance_valid(bar) and bool(bar.get("visible"))
	if not arena.domain_overlay.is_active or not arena.domain_overlay.clash_active or arena.domain_overlay.clash_count != 3 or not bar_vis:
		arena.domain_overlay.cancel_all()
		_fail(runner, "dyn_multi_domain_3way 校验失败: active=%s clash=%s count=%d bar=%s" % [arena.domain_overlay.is_active, arena.domain_overlay.clash_active, arena.domain_overlay.clash_count, bar_vis])
		return false
	var center: Vector3 = arena.domain_overlay.center_pos
	_mount_cam(runner, arena, center + Vector3(0.0, 12.6, 16.8), center + Vector3(0.0, 1.45, 0.0), 58.0, 320.0)
	print("[DYN_QA_WAVE_I][3] dyn_multi_domain_3way.png count=%d inst=%.2f left=%.2f center=%s" % [arena.domain_overlay.clash_count, arena.domain_overlay.clash_instability, arena.domain_overlay.clash_duration_left, _fmt_vec(center)])
	var captured: bool = await _capture_shot(runner, "dyn_multi_domain_3way.png")
	arena.domain_overlay.cancel_all()
	return captured

# 4) dyn_multi_domain_4way.png：4P 混战触发 4 人同时领域对抗（四极湮灭临界）+ 4 段 DomainClashBar
static func _shot_multi_domain_4way(runner: Node) -> bool:
	GameState.arena_scale_mode = GameState.ArenaScaleMode.STANDARD
	GameState.domain_barrier_mode = GameState.DomainBarrierMode.CLOSED
	var arena: ArenaMain = await _open_arena(runner, "star_temple", GameState.MatchFormat.FFA_4P, GameState.GameMode.VS_AI, "whale", "chatgpt")
	if arena == null:
		return false
	if arena.fighters.size() < 4:
		_fail(runner, "dyn_multi_domain_4way 角色数量不足: %d" % arena.fighters.size())
		return false
	for ai: FighterAI in arena.ai_controllers:
		if is_instance_valid(ai):
			ai.set_physics_process(false)
	var positions: Array[Vector3] = [
		Vector3(-7.6, 0.15, 4.6),
		Vector3(7.6, 0.15, 4.6),
		Vector3(7.6, 0.15, -4.6),
		Vector3(-7.6, 0.15, -4.6),
	]
	for i: int in range(4):
		var f: FighterController = arena.fighters[i]
		_place_fighter(f, positions[i])
		_face_target(f, Vector3.ZERO)
		f.ult = 100.0
	var tree: SceneTree = runner.get_tree()
	await _step_physics(tree, 2)
	for i: int in range(4):
		var caster: FighterController = arena.fighters[i]
		arena.activate_domain(caster, caster.global_position)
		_clear_cutin_and_hud_fx(arena, false)
	arena.domain_overlay.add_multi_clash_pressure(arena.fighters[0], 0.06)
	arena.domain_overlay.add_multi_clash_pressure(arena.fighters[2], 0.03)
	await _step_both(tree, 16)
	arena.domain_overlay.clash_instability = maxf(arena.domain_overlay.clash_instability, 0.88)
	var crit_left: float = clampf(arena.domain_overlay.clash_duration_left, 1.15, 1.35)
	arena.domain_overlay.clash_duration_left = crit_left
	arena.domain_overlay.duration_left = crit_left
	_clear_cutin_and_hud_fx(arena, false)
	await _step_both(tree, 4)
	var bar: Node = arena.hud.get("domain_clash_bar") as Node
	var bar_vis: bool = is_instance_valid(bar) and bool(bar.get("visible"))
	if not arena.domain_overlay.is_active or not arena.domain_overlay.clash_active or arena.domain_overlay.clash_count != 4 or arena.domain_overlay.clash_instability < 0.75 or not bar_vis:
		arena.domain_overlay.cancel_all()
		_fail(runner, "dyn_multi_domain_4way 校验失败: active=%s clash=%s count=%d inst=%.2f bar=%s" % [arena.domain_overlay.is_active, arena.domain_overlay.clash_active, arena.domain_overlay.clash_count, arena.domain_overlay.clash_instability, bar_vis])
		return false
	var center: Vector3 = arena.domain_overlay.center_pos
	_mount_cam(runner, arena, center + Vector3(0.0, 14.2, 18.4), center + Vector3(0.0, 1.55, 0.0), 60.0, 320.0)
	print("[DYN_QA_WAVE_I][4] dyn_multi_domain_4way.png count=%d inst=%.2f left=%.2f center=%s" % [arena.domain_overlay.clash_count, arena.domain_overlay.clash_instability, arena.domain_overlay.clash_duration_left, _fmt_vec(center)])
	var captured: bool = await _capture_shot(runner, "dyn_multi_domain_4way.png")
	arena.domain_overlay.cancel_all()
	return captured
