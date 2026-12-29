extends RefCounted
## 训练选项、木桩统计和站位搜索。重置时复用比赛场地的清理流程。


static func set_option(arena: ArenaMain, key: String, value: Variant) -> void:
	match key:
		"infinite_mp_ult":
			GameState.training_infinite_mp = bool(value)
		"zero_cd":
			GameState.training_zero_cd = bool(value)
		"spot":
			if arena.match_state in ["intro", "fighting"]:
				arena._training_spot = clampi(int(value), 0, HUD.TRAINING_SPOTS.size() - 1)
				arena.hud.set_training_spot(arena._training_spot)
				arena._reset_training()
		"dummy_mode":
			GameState.training_dummy_mode = clampi(int(value), 0, 2)


static func track_dummy_hp(arena: ArenaMain, hp: float, maximum: float) -> void:
	var damage := arena._dummy_hp - hp
	arena._dummy_hp = hp
	if damage <= 0.0 or arena.match_state in ["ko", "over"]:
		return
	arena._combo_idle = 0.0
	arena._current_combo_dmg += damage
	arena._max_combo_dmg = maxf(arena._max_combo_dmg, arena._current_combo_dmg)
	# 在 FighterController 检查致死伤害之前补血，避免单次爆发结束训练。
	if hp < maximum * 0.2:
		arena.p2.hp = maximum
		arena.p2.hp_changed.emit(maximum, maximum)


static func tick(arena: ArenaMain, delta: float) -> void:
	# FighterController 每个物理帧执行无限资源和零 CD，FighterAI 读取木桩模式。
	if arena._current_combo_dmg > 0.0:
		arena._combo_age += delta
		arena._combo_idle += delta
		if arena._combo_idle >= 2.2:
			arena._current_combo_dmg = 0.0
			arena._combo_age = 0.0
	if arena.hud.has_method("update_training_stats"):
		arena.hud.update_training_stats(arena._current_combo_dmg / maxf(1.0, arena._combo_age), arena._current_combo_dmg, arena._max_combo_dmg)


static func apply_spot(arena: ArenaMain, spawns: Array[Vector3]) -> void:
	if spawns.size() < 2 or arena.arena_builder == null or not is_instance_valid(arena.arena_builder):
		return
	var arena_r: float = arena.get_arena_radius()
	if arena._training_spot == 2:
		for platform in arena.arena_builder.stage_info.get("platforms", []):
			var box: Vector3 = platform["size"]
			var center: Vector3 = platform["pos"]
			if box.x < 7.0 or box.z < 3.0 or center.y + box.y * 0.5 <= 0.5:
				continue
			# 靠近台沿，给台心的风垫留出空间；超大场台体放大后仍需避开台顶晶石与风垫。
			var edge := center + Vector3(0, box.y * 0.5 + 0.15, 1.2 - box.z * 0.5)
			var half_span := minf(3.0, box.x * 0.25)
			var mid_top := Vector3(center.x, edge.y, center.z)
			var p0 := edge + Vector3.LEFT * 2.5
			var p1 := edge + Vector3.RIGHT * 2.5
			if arena._is_training_point_clear(p0, arena_r) and arena._is_training_point_clear(p1, arena_r):
				spawns[0] = p0
				spawns[1] = p1
				return
			p0 = mid_top + Vector3.LEFT * half_span
			p1 = mid_top + Vector3.RIGHT * half_span
			if arena._is_training_point_clear(p0, arena_r) and arena._is_training_point_clear(p1, arena_r):
				spawns[0] = p0
				spawns[1] = p1
				return
		arena._apply_training_midfield(spawns, arena_r)
		return
	if arena._training_spot == 1:
		# 边墙直接跟随实际场地半径 arena_r 贴外墙：木桩背靠外墙（距墙 1.2m），玩家在其靠场内 2.5m 处。
		# 内缩同时避开外墙碰撞内表面（约 arena_r + 0.2）与坐标限位（arena_r - 0.85），并校验不压平台/晶柱/风垫。
		var dum_r := maxf(2.0, arena_r - 1.2)
		var pl_r := maxf(1.0, dum_r - 2.5)
		for step in range(16):
			var ang := -PI * 0.5 + float(step) * (TAU / 16.0)
			var outward := Vector3(cos(ang), 0.0, sin(ang))
			var p0 := outward * pl_r + Vector3.UP * 0.15
			var p1 := outward * dum_r + Vector3.UP * 0.15
			if arena._is_training_point_clear(p0, arena_r) and arena._is_training_point_clear(p1, arena_r):
				spawns[0] = p0
				spawns[1] = p1
				return
	arena._apply_training_midfield(spawns, arena_r)


static func apply_midfield(arena: ArenaMain, spawns: Array[Vector3], arena_r: float) -> void:
	# 超大场 spawns 已被 ArenaBuilder 按 k 平面外扩：先还原标准场中场间距，避开超大场中心放大台体后再搜索安全点。
	var base_r := maxf(1.0, float(arena.arena_builder.stage_info.get("arena_radius", arena_r)))
	var k := maxf(0.05, arena_r / base_r)
	var s0 := Vector3(spawns[0].x / k, spawns[0].y, spawns[0].z / k)
	var s1 := Vector3(spawns[1].x / k, spawns[1].y, spawns[1].z / k)
	if arena._is_training_point_clear(s0, arena_r) and arena._is_training_point_clear(s1, arena_r):
		spawns[0] = s0
		spawns[1] = s1
		return
	var dir0 := Vector3(s0.x, 0.0, s0.z)
	dir0 = dir0.normalized() if dir0.length_squared() > 0.01 else Vector3.RIGHT
	for step in range(16):
		var dir := dir0.rotated(Vector3.UP, float(step) * (PI / 8.0))
		for half_d in [7.5, 9.5, 11.5, 13.5, 15.5]:
			var p0 := dir * float(half_d) + Vector3.UP * 0.15
			var p1 := -dir * float(half_d) + Vector3.UP * 0.15
			if arena._is_training_point_clear(p0, arena_r) and arena._is_training_point_clear(p1, arena_r):
				spawns[0] = p0
				spawns[1] = p1
				return


static func is_point_clear(arena: ArenaMain, p: Vector3, arena_r: float) -> bool:
	# 胶囊半径 0.45m，水平额外留 0.6m 余量；场界点保持在坐标限位与外墙碰撞面内侧。
	if Vector2(p.x, p.z).length() > maxf(1.0, arena_r - 1.1):
		return false
	var clearance := 0.6
	for platform in arena.arena_builder.stage_info.get("platforms", []):
		var center: Vector3 = platform["pos"]
		var box: Vector3 = platform["size"]
		var top := center.y + box.y * 0.5
		var bottom := center.y - box.y * 0.5
		if p.y >= top - 0.05 or p.y + 1.9 <= bottom:
			continue
		var dx := maxf(0.0, absf(p.x - center.x) - box.x * 0.5)
		var dz := maxf(0.0, absf(p.z - center.z) - box.z * 0.5)
		if dx * dx + dz * dz < clearance * clearance:
			return false
	for d in arena.arena_builder.stage_info.get("destructibles", []):
		var dpos: Vector3 = d["pos"]
		var dheight := float(d.get("height", 3.5))
		if p.y + 1.8 <= dpos.y or p.y >= dpos.y + dheight + 0.2:
			continue
		var dr := float(d.get("radius", 1.0)) + clearance
		if Vector2(p.x - dpos.x, p.z - dpos.z).length_squared() < dr * dr:
			return false
	for jp in arena.arena_builder.stage_info.get("jump_pads", []):
		var jpos: Vector3 = jp["pos"]
		if absf(p.y - jpos.y) > 1.5:
			continue
		var jr := float(jp.get("radius", 1.6)) + 0.5
		if Vector2(p.x - jpos.x, p.z - jpos.z).length_squared() < jr * jr:
			return false
	return true


static func reset(arena: ArenaMain) -> void:
	if not arena._arena_live() or not ArenaMain._live(arena.hud) or arena.match_state not in ["intro", "fighting"]:
		return
	arena._current_combo_dmg = 0.0
	arena._combo_age = 0.0
	arena._combo_idle = 0.0
	arena.hud.clear_training_frames()
	arena._reset_field()
	# 跳过重置按键所在的物理帧。
	arena.match_state = "intro"
	arena.intro_timer = 0.05
