extends RefCounted

const STEP: float = 1.0 / 60.0
const OBSTACLE_SIGHT_PATH: String = "res://scripts/combat/ObstacleSight.gd"

static func _check(qa: Node, ok: bool, label: String) -> void:
	qa.call("_check", ok, label)

static func run_perfect_dodge_suite(qa: Node) -> void:
	var arena: ArenaMain = qa.get("arena") as ArenaMain
	var player: FighterController = qa.get("player") as FighterController
	arena.hitstop_timer = 0.0
	_perfect_dodge(qa, 20.0, 15.0)
	_check(qa, player.is_local_player and arena.hitstop_timer >= 0.05 and player.mp == 38.0 and player.ult == 25.0,
		"offline perfect dodge callback and exact rewards")
	_perfect_dodge(qa, player.max_mp - 3.0, player.max_ult - 2.0)

static func _perfect_dodge(qa: Node, mp: float, ult: float) -> void:
	var player: FighterController = qa.get("player") as FighterController
	var dummy: FighterController = qa.get("dummy") as FighterController
	player.reset_for_new_round(player.global_position, dummy.global_position)
	_check(qa, player.try_dodge(Vector3.RIGHT) and player.invuln_timer > 0.0, "enter dodge")
	player.mp = mp
	player.ult = ult
	var hp: float = player.hp
	player.take_hit(30.0, Vector3.LEFT, false, dummy)
	_check(qa, player.hp == hp, "dodge damage")
	_check(qa, player.mp == minf(mp + 18.0, player.max_mp), "dodge MP from %s" % mp)
	_check(qa, player.ult == minf(ult + 10.0, player.max_ult), "dodge ult from %s" % ult)
	var reward: Vector2 = Vector2(player.mp, player.ult)
	player.take_hit(30.0, Vector3.LEFT, false, dummy)
	_check(qa, player.hp == hp and Vector2(player.mp, player.ult) == reward, "no double reward")

static func run_air_and_dodge_jump(qa: Node) -> void:
	await run_air_cancel_and_charges(qa)
	await run_dodge_jump_bidirectional(qa)

## 连跳/空闪配额、air_charges_changed 信号、闪避/施法后摇取消窗口、攀岩攻技一致性。
static func run_air_cancel_and_charges(qa: Node) -> void:
	var player: FighterController = qa.get("player") as FighterController
	var dummy: FighterController = qa.get("dummy") as FighterController
	_check(qa, FighterController.MAX_JUMPS == 2 and FighterController.MAX_AIR_DASHES == 1,
		"air quota constants are 2 jumps / 1 air dash")
	GameState.training_dummy_mode = 0
	var sig: Dictionary = {"count": 0, "last": []}
	var cb: Callable = func(j: int, mj: int, d: int, md: int) -> void:
		sig["count"] = int(sig["count"]) + 1
		sig["last"] = [j, mj, d, md]
	player.air_charges_changed.connect(cb)
	var spawn: Vector3 = Vector3(-4.0, 0.05, 0.0)
	var face: Vector3 = Vector3(4.0, 0.05, 0.0)
	player.reset_for_new_round(spawn, face)
	dummy.reset_for_new_round(face, spawn)
	for _i: int in range(3):
		await qa.get_tree().physics_frame
	_check(qa, player.is_on_floor() and player.jumps_left == 2 and player.air_dashes_left == 1,
		"grounded start with full air charges")
	# 地面跳 -> 空中二段跳 -> 空中 Shift：配额逐级扣减并广播信号。
	player._perform_jump()
	_check(qa, player.jumps_left == 1, "ground jump consumes one charge")
	player._physics_process(STEP)
	_check(qa, not player.is_on_floor(), "airborne after jump step")
	player._coyote_timer = 0.0
	player._perform_jump()
	_check(qa, player.jumps_left == 0, "double jump consumes last charge")
	_check(qa, player.try_dodge(Vector3.RIGHT), "air dash allowed with quota")
	_check(qa, player.air_dashes_left == 0, "air dash consumes quota")
	player.state_name = "jump"
	_check(qa, not player.try_dodge(Vector3.RIGHT), "second air dash rejected at zero quota")
	_check(qa, int(sig["count"]) >= 3 and (sig["last"] as Array) == [0, 2, 0, 1],
		"air_charges_changed broadcasts current quota")
	player.state_name = "climb"
	player.parkour.is_climbing = true
	player.cooldowns["Q"] = 1.0
	var prior_dir: Vector3 = player.dodge_dir
	_check(qa, not player.try_skill("Q") and not player.try_dodge(Vector3.LEFT) and player.parkour.is_climbing
		and player.state_name == "climb" and player.dodge_dir == prior_dir, "rejected skill/dash cannot detach a climber or steal facing")
	player.parkour.cancel_traversal()
	player.cooldowns["Q"] = 0.0
	# 落地回满 2/1。
	player.global_position = spawn
	player.velocity = Vector3.ZERO
	player.state_name = "jump"
	for _i: int in range(10):
		player._physics_process(STEP)
	_check(qa, player.is_on_floor() and player.jumps_left == 2 and player.air_dashes_left == 1,
		"landing refills air charges to 2/1")
	# 闪避取消窗口：技能仍需 0.12s 前摇；跳跃从第 1 帧（dodge_elapsed == 0）起即可随时取消，不再有 0.14s 锁。
	player.cooldowns["Q"] = 0.0
	player.mp = player.max_mp
	player.try_dodge(Vector3.RIGHT)
	player.dodge_elapsed = 0.05
	_check(qa, not player._can_cancel_into("skill") and player._can_cancel_into("jump"),
		"dodge allows jump cancel from frame zero while skill stays locked")
	player.dodge_elapsed = 0.15
	_check(qa, player.try_skill("Q"), "skill cancels dodge after 0.15s")
	player.state_name = "dodge"
	player.dodge_elapsed = 0.05
	player.state_timer = 0.27
	_check(qa, player._can_jump(), "jump cancels dodge from frame zero")
	# 施法释放后摇（cast_release_at + 0.16）可取消接闪避/攻击/跳/技能。
	player.state_name = "idle"
	player.cooldowns["Q"] = 0.0
	player.mp = player.max_mp
	player.try_skill("Q")
	player.cast_fired = true
	player.cast_elapsed = player.cast_release_at + 0.16
	_check(qa, player._can_cancel_into("dodge") and player._can_cancel_into("attack") and player._can_jump(),
		"cast recovery cancelable into dodge/attack/jump")
	_check(qa, player.try_dodge(Vector3.RIGHT), "dodge out of cast recovery")
	player.state_name = "cast"
	player.cast_fired = true
	player.cast_elapsed = player.cast_release_at + 0.16
	_check(qa, player.try_attack(), "attack out of cast recovery")
	player.state_name = "cast"
	player.cast_fired = true
	player.cast_elapsed = player.cast_release_at + 0.16
	player.cooldowns["Q"] = 0.0
	player.mp = player.max_mp
	_check(qa, player.try_skill("Q"), "skill out of cast recovery")
	# 攀岩攻技 100% 一致：攻击与技能都先脱离墙面再成功出招。
	player.reset_for_new_round(spawn, face)
	player.state_name = "climb"
	player.parkour.is_climbing = true
	player.cooldowns["Q"] = 0.0
	player.mp = player.max_mp
	_check(qa, player.try_attack(), "attack exits climb")
	_check(qa, not player.parkour.is_climbing and player.state_name == "attack", "attack detaches wall")
	player.state_name = "climb"
	player.parkour.is_climbing = true
	player.cooldowns["Q"] = 0.0
	player.mp = player.max_mp
	_check(qa, player.try_skill("Q"), "skill exits climb")
	_check(qa, not player.parkour.is_climbing and player.state_name == "cast", "skill detaches wall identically")
	player.air_charges_changed.disconnect(cb)
	player.reset_for_new_round(spawn, face)

## 闪避 ↔ 跳跃双向即时衔接回归：
## 地面闪避第 1 帧/中段按跳立即取消进跳跃（清理无敌与收势、继承封顶惯性、保留二段跳）；
## 起跳第 1 帧/上升期/下落期/二段跳后按闪避立即触发空中闪避（抑制坠落速度）；
## 完整连段「地面起跳 → 空中闪避 → 闪避中立即二段跳」流畅成功；
## 触屏虚拟按键 trigger_virtual_action 与键盘同权；落地后双配额回满。
static func run_dodge_jump_bidirectional(qa: Node) -> void:
	var arena: ArenaMain = qa.get("arena") as ArenaMain
	var player: FighterController = qa.get("player") as FighterController
	var dummy: FighterController = qa.get("dummy") as FighterController
	var spawn: Vector3 = Vector3(-4.0, 0.05, 0.0)
	var face: Vector3 = Vector3(4.0, 0.05, 0.0)
	arena.match_state = "fighting"

	# —— 地面闪避 → 跳：第 1 帧（dodge_elapsed == 0）与中段按跳均立即取消进入跳跃 ——
	player.reset_for_new_round(spawn, face)
	dummy.reset_for_new_round(face, spawn)
	for _i: int in range(3):
		await qa.get_tree().physics_frame
	player.try_dodge(Vector3.RIGHT)
	_check(qa, player.state_name == "dodge" and player.dodge_elapsed == 0.0 and player._dodge_invulnerable,
		"ground dodge entered with invulnerability at frame zero")
	_check(qa, player._can_cancel_into("jump") and player._can_jump(), "jump cancel available at dodge frame zero")
	player._perform_jump()
	_check(qa, player.state_name == "jump" and player.jumps_left == 1 and player.velocity.y > 9.5,
		"frame-zero dodge cancels into a full ground jump keeping the double jump")
	_check(qa, not player._dodge_invulnerable and player.invuln_timer == 0.0 and player.dodge_elapsed == 0.0
		and player.dodge_recovery_timer == 0.0, "dodge invuln/elapsed/recovery fully cleared on jump cancel")

	# 中段闪避跳：继承水平冲刺惯性（方向一致、速度封顶 2 倍移速）。
	player.reset_for_new_round(spawn, face)
	for _i: int in range(3):
		await qa.get_tree().physics_frame
	player.try_dodge(Vector3.RIGHT)
	player._update_dodge(STEP * 6.0)
	var dash_flat: Vector2 = Vector2(player.velocity.x, player.velocity.z)
	player._perform_jump()
	var jump_flat: Vector2 = Vector2(player.velocity.x, player.velocity.z)
	_check(qa, player.state_name == "jump" and player.jumps_left == 1 and dash_flat.length() > 1.0
		and jump_flat.dot(dash_flat) > 0.0 and jump_flat.length() <= player.move_speed * 2.0 + 0.001,
		"mid-dodge jump keeps dash inertia with capped speed")

	# —— 跳跃 → 闪避：起跳第 1 帧 / 上升期 / 下落期 / 二段跳后全部即时触发空中闪避 ——
	# 起跳第 1 帧（takeoff_timer > 0 且仍在上冲）。
	player.reset_for_new_round(spawn, face)
	for _i: int in range(3):
		await qa.get_tree().physics_frame
	player._perform_jump()
	_check(qa, player.takeoff_timer > 0.0 and player.velocity.y > 0.0, "takeoff window open at jump frame zero")
	var dodge_t0: bool = player.try_dodge(Vector3.RIGHT)
	_check(qa, dodge_t0 and player.state_name == "dodge", "dodge triggers inside the takeoff window")

	# 上升期（takeoff 已结束、速度仍向上）。
	player.reset_for_new_round(spawn, face)
	for _i: int in range(3):
		await qa.get_tree().physics_frame
	player._perform_jump()
	for _i: int in range(12):
		player._physics_process(STEP)
	_check(qa, not player.is_on_floor() and player.takeoff_timer == 0.0 and player.velocity.y > 0.0,
		"rising phase past takeoff")
	player.air_dashes_left = FighterController.MAX_AIR_DASHES
	var dodge_rise: bool = player.try_dodge(Vector3.RIGHT)
	_check(qa, dodge_rise and player.state_name == "dodge" and player.air_dashes_left == 0,
		"air dodge fires during rise and consumes the air quota")

	# 下落期：空中闪避立即抑制坠落速度。
	player.reset_for_new_round(spawn, face)
	for _i: int in range(3):
		await qa.get_tree().physics_frame
	player._perform_jump()
	for _i: int in range(40):
		player._physics_process(STEP)
	_check(qa, not player.is_on_floor() and player.velocity.y < 0.0, "falling phase reached")
	player.air_dashes_left = FighterController.MAX_AIR_DASHES
	var dodge_fall: bool = player.try_dodge(Vector3.RIGHT)
	_check(qa, dodge_fall and player.state_name == "dodge", "air dodge fires during fall")
	player._physics_process(STEP)
	_check(qa, player.velocity.y >= -1.26 and player.velocity.y <= -1.14,
		"air dodge suppresses falling speed on the trigger frame")

	# 二段跳后按闪避。
	player.reset_for_new_round(spawn, face)
	for _i: int in range(3):
		await qa.get_tree().physics_frame
	player._perform_jump()
	player._coyote_timer = 0.0
	player._physics_process(STEP)
	player._physics_process(STEP)
	player._perform_jump()
	_check(qa, player.jumps_left == 0 and player.velocity.y > 9.0, "double jump executed mid-air")
	player.air_dashes_left = FighterController.MAX_AIR_DASHES
	var dodge_dj: bool = player.try_dodge(Vector3.RIGHT)
	_check(qa, dodge_dj and player.state_name == "dodge" and player.air_dashes_left == 0,
		"air dodge fires right after the double jump")

	# —— 完整连段：地面起跳 → 空中闪避 → 闪避中立即二段跳 ——
	player.reset_for_new_round(spawn, face)
	for _i: int in range(3):
		await qa.get_tree().physics_frame
	player._perform_jump()
	player._coyote_timer = 0.0
	player._physics_process(STEP)
	player._physics_process(STEP)
	_check(qa, not player.is_on_floor() and player.jumps_left == 1, "chain: airborne with one jump left")
	player.try_dodge(Vector3.RIGHT)
	player._update_dodge(STEP)
	var chain_dash: Vector2 = Vector2(player.velocity.x, player.velocity.z)
	_check(qa, player.state_name == "dodge" and player.air_dashes_left == 0 and chain_dash.length() > 1.0,
		"chain: air dodge active with clear horizontal displacement")
	var chain_can: bool = player._can_jump()
	player._perform_jump()
	var chain_flat: Vector2 = Vector2(player.velocity.x, player.velocity.z)
	_check(qa, chain_can and player.state_name == "jump" and player.jumps_left == 0 and player.velocity.y > 9.0
		and chain_flat.dot(chain_dash) > 0.0 and not player._dodge_invulnerable,
		"chain: jump cancels the air dodge immediately, consumes the last jump, keeps dash momentum")

	# —— 触屏虚拟按键 trigger_virtual_action：与键盘同权的双向即时衔接 ——
	player.reset_for_new_round(spawn, face)
	dummy.reset_for_new_round(face, spawn)
	player.input_buffer.clear()
	for _i: int in range(3):
		await qa.get_tree().physics_frame
	player.trigger_virtual_action("jump")
	await qa.get_tree().physics_frame
	_check(qa, player.jumps_left == 1 and player.velocity.y > 9.0, "virtual jump executes at once")
	for _i: int in range(8):
		await qa.get_tree().physics_frame
	player.trigger_virtual_action("dodge")
	await qa.get_tree().physics_frame
	_check(qa, player.state_name == "dodge" and player.air_dashes_left == 0,
		"virtual air dodge fires mid-jump without delay")
	player.trigger_virtual_action("jump")
	await qa.get_tree().physics_frame
	_check(qa, player.state_name == "jump" and player.jumps_left == 0 and player.velocity.y > 9.0,
		"virtual jump cancels the air dodge into a double jump")
	# 落地后双配额回满。
	player.global_position = Vector3(spawn.x, 0.05, spawn.z)
	player.velocity = Vector3.ZERO
	player.state_name = "jump"
	for _i: int in range(10):
		await qa.get_tree().physics_frame
	_check(qa, player.is_on_floor() and player.jumps_left == 2 and player.air_dashes_left == 1,
		"landing refills both air quotas after the virtual chain")

	# —— 蹬墙宽限期内空中闪避中按跳：跳必须入缓冲（旧逻辑被 parkour.is_busy() 吞键）——
	player.reset_for_new_round(spawn, face)
	for _i: int in range(3):
		await qa.get_tree().physics_frame
	player.global_position = spawn + Vector3(0, 2.0, 0)
	player.velocity = Vector3.ZERO
	player._physics_process(STEP)
	_check(qa, not player.is_on_floor(), "airborne fixture for wall-grace swallow case")
	player.try_dodge(Vector3.RIGHT)
	player.parkour._wall_grace = ParkourController.WALL_JUMP_GRACE
	player.input_buffer.clear()
	player.trigger_virtual_action("jump")
	var grace_buffered: bool = false
	for entry: Dictionary in player.input_buffer:
		if str(entry["action"]) == "jump":
			grace_buffered = true
	_check(qa, player.parkour.is_busy() and grace_buffered,
		"jump is buffered during dodge even when parkour is busy in the wall-jump grace window")
	player.parkour.cancel_traversal()
	player.reset_for_new_round(spawn, face)

## Wave 4 Batch 1 同帧缓冲 dodge + jump 不在第 0 帧吞掉闪避，且下一帧仍可正常跳取消。
static func run_wave4_dodge_jump_buffer(qa: Node) -> void:
	var player: FighterController = qa.get("player") as FighterController
	var dummy: FighterController = qa.get("dummy") as FighterController
	player.reset_for_new_round(Vector3.LEFT * 4.0, Vector3.RIGHT * 4.0)
	dummy.reset_for_new_round(Vector3.RIGHT * 4.0, Vector3.LEFT * 4.0)
	player.dodge_recovery_timer = 0.0
	player.invuln_timer = 0.0
	player.input_buffer.clear()
	player._buffer_action("dodge", Vector3.RIGHT)
	player._buffer_action("jump", Vector3.ZERO)
	player._physics_process(STEP)
	var dodge_kept: bool = player.state_name == "dodge" and player.invuln_timer > 0.0
	_check(qa, dodge_kept, "same-frame dodge+jump buffer does not swallow dodge on frame 0")
	player._physics_process(STEP)
	var jump_launched: bool = player.state_name != "dodge" and player.velocity.y > 0.0 \
		and player.takeoff_timer > 0.0 and player.invuln_timer == 0.0
	player._physics_process(STEP)
	_check(qa, jump_launched and player.state_name == "jump",
		"buffered jump still cancels dodge cleanly on the following tick")
	player.input_buffer.clear()

## 大型建筑全挡 / 1~2 身位擦边放行 / 小型掩体严格阻挡（实跑真实物理射线 + 实跑弹道撞墙/放行）。
static func run_obstacle_occlusion_rules(qa: Node) -> void:
	var arena: ArenaMain = qa.get("arena") as ArenaMain
	var player: FighterController = qa.get("player") as FighterController
	var dummy: FighterController = qa.get("dummy") as FighterController
	if not ResourceLoader.exists(OBSTACLE_SIGHT_PATH):
		_check(qa, false, "ObstacleSight.gd must exist")
		return
	var os_script: GDScript = load(OBSTACLE_SIGHT_PATH) as GDScript
	if os_script == null:
		_check(qa, false, "ObstacleSight script loads")
		return
	var large_box: StaticBody3D = StaticBody3D.new()
	large_box.collision_layer = 1
	var lcs: CollisionShape3D = CollisionShape3D.new()
	var lshape: BoxShape3D = BoxShape3D.new()
	lshape.size = Vector3(8.0, 4.0, 6.0)
	lcs.shape = lshape
	large_box.add_child(lcs)
	arena.add_child(large_box)
	large_box.global_position = Vector3(0.0, 2.0, 0.0)
	var small_cyl: StaticBody3D = StaticBody3D.new()
	small_cyl.collision_layer = 1
	var scs: CollisionShape3D = CollisionShape3D.new()
	var sshape: CylinderShape3D = CylinderShape3D.new()
	sshape.radius = 1.0
	sshape.height = 3.5
	scs.shape = sshape
	small_cyl.add_child(scs)
	arena.add_child(small_cyl)
	small_cyl.global_position = Vector3(20.0, 1.75, 0.0)
	# 复用下面两次物理同步。高空夹具与舞台自身的台体、柱子完全分离。
	var high: StaticBody3D = _qa_box(arena, Vector3(0, 15, 0), Vector3(25.44, 5, 6))
	var thin: StaticBody3D = _qa_box(arena, Vector3(15, 15, 2.7), Vector3(0.3, 6, 3.6))
	await qa.get_tree().physics_frame
	await qa.get_tree().physics_frame
	_check(qa, bool(os_script.call("is_large_structure", large_box))
		and not bool(os_script.call("is_small_cover", large_box)), "large box classified as structure")
	_check(qa, bool(os_script.call("is_small_cover", small_cyl))
		and not bool(os_script.call("is_large_structure", small_cyl)), "small cylinder classified as cover")
	var w3d: World3D = arena.get_world_3d()
	# 1) 大型建筑彻底挡住目标：中心与 ±1~2 身位全被遮蔽 → 必须阻挡，近战也不通。
	var full: Dictionary = os_script.call("evaluate_shot", w3d, Vector3(-6.0, 1.2, 0.0), Vector3(6.0, 1.2, 0.0))
	var melee_blocked: bool = not bool(os_script.call("has_melee_los", w3d, Vector3(-6.0, 1.2, 0.0), Vector3(6.0, 1.2, 0.0)))
	_check(qa, bool(full.get("blocked", false)) and not bool(full.get("edge_grace", true)) and melee_blocked,
		"large structure fully blocks center shot and melee LOS")
	# 2) 大型建筑仅遮挡 1~2 身位（z=2.6 < 半宽 3.0，但偏移 +0.9m 到 z=3.5 畅通）：放行并返回该建筑宽限 RID。
	var edge: Dictionary = os_script.call("evaluate_shot", w3d, Vector3(-6.0, 1.2, 2.6), Vector3(6.0, 1.2, 2.6))
	var grace_rids: Variant = edge.get("grace_rids", [])
	_check(qa, not bool(edge.get("blocked", true)) and bool(edge.get("edge_grace", false))
		and (grace_rids is Array and (grace_rids as Array).has(large_box.get_rid())),
		"1-2 body edge graze on large structure passes with grace RID")
	# 3) 小型掩体（圆柱 Ø2.0m）：哪怕旁边 1.1m 就是空地，也绝不放行，必须严挡！
	var small: Dictionary = os_script.call("evaluate_shot", w3d, Vector3(17.0, 1.2, 0.0), Vector3(23.0, 1.2, 0.0))
	_check(qa, bool(small.get("blocked", false)) and not bool(small.get("edge_grace", true))
		and bool(small.get("small_cover", false)), "small cover strictly blocks despite easy sidestep")
	# 4) 实弹撞墙 vs 擦边宽限对比：无宽限弹道撞大型建筑即消亡；带 grace_rids 弹道顺利穿边通过！
	var p_wall: Projectile = arena.spawn_projectile({
		"type": "orb", "owner": player, "arena": arena, "pos": Vector3(-5.0, 1.5, 0.0), "dir": Vector3.RIGHT,
		"speed": 30.0, "damage": 20.0, "radius": 0.5, "life": 2.0, "color": Color.CYAN,
	})
	var p_grace: Projectile = arena.spawn_projectile({
		"type": "orb", "owner": player, "arena": arena, "pos": Vector3(-5.0, 1.5, 2.6), "dir": Vector3.RIGHT,
		"speed": 30.0, "damage": 20.0, "radius": 0.5, "life": 2.0, "color": Color.CYAN,
		"grace_rids": [large_box.get_rid()],
	})
	var p_small: Projectile = arena.spawn_projectile({
		"type": "giant_whale", "owner": player, "arena": arena, "pos": Vector3(17.5, 1.5, 0.0), "dir": Vector3.RIGHT,
		"speed": 30.0, "damage": 20.0, "radius": 1.0, "life": 2.0, "pierce": true, "color": Color.CYAN,
	})
	for _i: int in range(12):
		if is_instance_valid(p_wall) and not p_wall.is_queued_for_deletion():
			p_wall._process(0.03)
		if is_instance_valid(p_grace) and not p_grace.is_queued_for_deletion():
			p_grace._process(0.03)
		if is_instance_valid(p_small) and not p_small.is_queued_for_deletion():
			p_small._process(0.03)
	var wall_stopped: bool = (not is_instance_valid(p_wall)) or p_wall.is_queued_for_deletion()
	var grace_passed: bool = is_instance_valid(p_grace) and not p_grace.is_queued_for_deletion() and p_grace.global_position.x > 4.0
	var small_stopped: bool = (not is_instance_valid(p_small)) or p_small.is_queued_for_deletion()
	_check(qa, wall_stopped, "projectile stops on fully occluding large building")
	_check(qa, grace_passed, "edge-graced projectile passes grazed large building cleanly")
	_check(qa, small_stopped, "even piercing signature projectile stops on small cover")
	# 5) 瞬发 R 技能（whale R）隔大型建筑 / 小掩体绝不隔墙吸伤；AI 隔小掩体拒绝对墙盲射 Q 并触发侧移绕掩体。
	var old_p_pos: Vector3 = player.global_position
	var old_d_pos: Vector3 = dummy.global_position
	player.reset_for_new_round(Vector3(-6.0, 0.05, 0.0), Vector3(6.0, 0.05, 0.0))
	dummy.reset_for_new_round(Vector3(6.0, 0.05, 0.0), Vector3(-6.0, 0.05, 0.0))
	player.opponent = dummy
	dummy.opponent = player
	dummy.invuln_timer = 0.0
	var hp_behind_wall: float = dummy.hp
	player._execute_skill("R", Vector3.RIGHT)
	_check(qa, is_equal_approx(dummy.hp, hp_behind_wall), "whale R instant AoE blocked by large building")
	player.reset_for_new_round(Vector3(17.0, 0.05, 0.0), Vector3(23.0, 0.05, 0.0))
	dummy.reset_for_new_round(Vector3(23.0, 0.05, 0.0), Vector3(17.0, 0.05, 0.0))
	dummy.invuln_timer = 0.0
	var hp_behind_cover: float = dummy.hp
	player._execute_skill("R", Vector3.RIGHT)
	_check(qa, is_equal_approx(dummy.hp, hp_behind_cover), "whale R instant AoE blocked by small cover")
	if is_instance_valid(arena.p2_ai):
		var ai: FighterAI = arena.p2_ai
		var old_diff: int = ai.difficulty
		ai.difficulty = 1
		ai.reset_timers()
		ai._op = player
		ai._update_geometry()
		dummy.cooldowns["Q"] = 0.0
		dummy.mp = dummy.max_mp
		var ai_shot_ok: bool = ai._cast("Q", Vector3.LEFT)
		_check(qa, not ai_shot_ok and is_equal_approx(float(dummy.cooldowns["Q"]), 0.0) and ai._obstacle_strafe_timer > 0.0,
			"FighterAI refuses blind Q through small cover and triggers obstacle strafe")
		ai.difficulty = old_diff
		ai.reset_timers()
	_roof_and_sweep_edges(qa, high, thin)
	qa.call("_camera_edges")
	player.reset_for_new_round(old_p_pos, old_d_pos)
	dummy.reset_for_new_round(old_d_pos, old_p_pos)
	high.free()
	thin.free()
	arena._update_camera(0.0, true)
	for p: Projectile in [p_wall, p_grace, p_small]:
		if is_instance_valid(p) and not p.is_queued_for_deletion():
			p.queue_free()
	await qa.get_tree().process_frame
	arena.remove_child(large_box)
	large_box.free()
	arena.remove_child(small_cyl)
	small_cyl.free()

static func _qa_box(arena: ArenaMain, center: Vector3, size: Vector3) -> StaticBody3D:
	var body: StaticBody3D = StaticBody3D.new()
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = size
	var collision: CollisionShape3D = CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	arena.add_child(body)
	body.global_position = center
	return body

static func _roof_and_sweep_edges(qa: Node, high: StaticBody3D, thin: StaticBody3D) -> void:
	var arena: ArenaMain = qa.get("arena") as ArenaMain
	var player: FighterController = qa.get("player") as FighterController
	var dummy: FighterController = qa.get("dummy") as FighterController
	var world: World3D = arena.get_world_3d()
	var near_edge: Dictionary = ObstacleSight.evaluate_shot(world, Vector3(-14, 15, 1.3), Vector3(14, 15, 1.3))
	var deep: Dictionary = ObstacleSight.evaluate_shot(world, Vector3(-14, 15, 1.1), Vector3(14, 15, 1.1))
	_check(qa, ObstacleSight.is_large_structure(high) and near_edge.edge_grace and near_edge.grace_rids.has(high.get_rid())
		and deep.blocked and not deep.edge_grace, "GIANT wall accepts a 1.7m graze but rejects 1.9m penetration")
	var stacked: Dictionary = ObstacleSight.evaluate_shot(world, Vector3(-14, 15, 2.7), Vector3(16, 15, 2.7))
	_check(qa, stacked.blocked and stacked.small_cover and stacked.grace_rids.is_empty()
		and not ObstacleSight.has_melee_los(world, Vector3(-14, 15, 2.7), Vector3(16, 15, 2.7)),
		"a second small cover on the true line defeats large-edge grace for shots and melee")
	_check(qa, not ObstacleSight.has_melee_los(world, Vector3(0, 18, 2.7), Vector3(1, 15, 2.7))
		and not ObstacleSight.has_melee_los(world, Vector3(15, 18.1, 2.7), Vector3(15, 17.9, 2.7)),
		"steep roof and shallow small-cover top are both solid")
	var chest: Vector3 = Vector3(14.7, 15, 2.7)
	_check(qa, ObstacleSight.clamp_spawn(world, chest, Vector3(16, 15, 2.7), []).is_equal_approx(chest),
		"sub-margin muzzle clamp never pushes a projectile through the wall")
	var roof_shot: Projectile = arena.spawn_projectile({"owner": player, "arena": arena, "pos": Vector3(0, 17.55, 0),
		"dir": Vector3(1, -0.1, 0), "speed": 20.0, "grace_rids": []})
	roof_shot._process(0.05)
	_check(qa, roof_shot.is_queued_for_deletion(), "shallow per-frame sweep still stops at a high roof")
	roof_shot.free()

	var a: Vector3 = Vector3(14.2, 14.05, 2.7)
	var b: Vector3 = Vector3(15.8, 14.05, 2.7)
	player.reset_for_new_round(a, b)
	dummy.reset_for_new_round(b, a)
	player.attack_step = 4
	player._resolve_melee_hit()
	_check(qa, dummy.hp == dummy.max_hp and player.combo_count == 0 and player.ult == 0.0, "thin cover prevents melee damage and combo credit")
	var bolt: Projectile = arena.spawn_projectile({"owner": player, "arena": arena, "pos": a + Vector3.UP * 0.95,
		"dir": Vector3.RIGHT, "speed": 20.0, "radius": 1.2, "pierce": true, "grace_rids": [thin.get_rid()]})
	bolt._process(0.01)
	_check(qa, not bolt.is_queued_for_deletion() and bolt.hit_targets.is_empty() and dummy.hp == dummy.max_hp,
		"piercing radius cannot hit a hidden chest before the projectile center reaches cover")
	bolt._process(0.04)
	_check(qa, bolt.is_queued_for_deletion() and dummy.hp == dummy.max_hp, "stale grace RID cannot exempt small cover")
	bolt.free()
	var before: int = arena.rain_timers.size()
	var spawned: bool = arena.spawn_gemini_supernova(player, Vector3.RIGHT, 7, 1.0)
	var safe: bool = spawned and arena.rain_timers.size() == before + 7
	for i: int in range(before, arena.rain_timers.size()):
		var star: Dictionary = arena.rain_timers[i]
		var start: Vector3 = star.pos
		safe = safe and start.is_finite() and start.x < 14.85 and start.x >= a.x
		safe = safe and float(star.delay) >= (i - before) * 0.02
	arena.rain_timers.resize(before)
	_check(qa, safe, "all seven supernova muzzles remain on the caster side and stagger by index")
