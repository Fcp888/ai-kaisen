extends Node3D
## 无头测试：验证键帽、全部立体交互舞台、可破坏掩体掉落球、弹跳风柱、攀岩/抓边翻越/蹬墙反跳

var _broken_emitted: bool = false
var _launch_count := 0

func _ready() -> void:
	call_deferred("_run_all")

func _run_all() -> void:
	var caps := {
		"key:%d" % KEY_KP_4: "小4", "key:%d" % KEY_KP_5: "小5",
		"key:%d" % KEY_KP_6: "小6", "key:%d" % KEY_KP_7: "小7",
		"key:%d" % KEY_KP_8: "小8", "key:%d" % KEY_KP_9: "小9",
		"mouse:%d" % MOUSE_BUTTON_XBUTTON1: "侧4",
		"mouse:%d" % MOUSE_BUTTON_XBUTTON2: "侧5",
		"key:%d" % KEY_SPACE: "空格",
	}
	var ok := true
	for spec in caps:
		var actual := KeybindManager.format_spec_compact(spec)
		if actual != caps[spec]:
			print("FAIL keycap %s expected=%s actual=%s" % [spec, caps[spec], actual])
			ok = false
	print("[KEYCAP_TEST] count=%d PASS=%s" % [caps.size(), ok])

	var builder := ArenaBuilder.new()
	add_child(builder)
	await get_tree().physics_frame

	# 1) 验证全部舞台均生成完整结构
	var stages := StageCatalog.get_all_ids()
	if stages.is_empty():
		print("FAIL empty stage catalog")
		ok = false
	for sid in stages:
		builder.build_stage(sid)
		await get_tree().physics_frame
		var spawns := builder.get_spawn_points()
		var pads := builder.get_updraft_pads()
		var dest := builder.get_destructibles()
		var climb_cnt := get_tree().get_nodes_in_group("climbable").size()
		print("[STAGE_TEST] %s spawns=%d pads=%d dest=%d climbable=%d r=%.1f" % [
			sid, spawns.size(), pads.size(), dest.size(), climb_cnt, builder.arena_radius
		])
		if spawns.size() < 4 or pads.size() < 2 or dest.size() < 4 or climb_cnt < 4 or builder.arena_radius < 20.0:
			print("FAIL stage missing components: ", sid)
			ok = false

	# 2) 验证可破坏柱受击爆碎并生成 EnergyPickup
	builder.build_stage("star_temple")
	await get_tree().physics_frame
	var dest_list := builder.get_destructibles()
	var pads2 := builder.get_updraft_pads()
	if dest_list.is_empty() or pads2.is_empty():
		print("FAIL star_temple missing destructible or jump pad")
		print("STAGE_PARKOUR_TEST=FAIL")
		get_tree().quit(1)
		return
	var pillar := dest_list[0]
	var ppos: Vector3 = pillar.global_position
	var jumper := FighterController.new()
	add_child(jumper)
	jumper.set_physics_process(false)
	var side := Vector3.RIGHT * (pillar.prop_radius + 1.0)
	jumper.global_position = ppos - side + Vector3.UP * 0.2
	await get_tree().physics_frame
	var ray_start := ppos - side + Vector3.UP
	var ray_end := ppos + side + Vector3.UP
	var blocked_before := (not ObstacleSight.has_melee_los(get_world_3d(), ray_start, ray_end)
		and jumper.test_move(jumper.global_transform, side * 2.0))
	pillar.prop_broken.connect(func(_p, _pos, _k, _d): _broken_emitted = true)
	var before_pickups := get_tree().get_nodes_in_group("pickup").size()
	var broke: bool = pillar.take_prop_damage(999.0, ppos)
	# 不等下一帧，第二发射线和角色移动就应能穿过原来的柱位。
	var clear_now := (ObstacleSight.has_melee_los(get_world_3d(), ray_start, ray_end)
		and not jumper.test_move(jumper.global_transform, side * 2.0))
	await get_tree().physics_frame
	var disabled := pillar._col_shape.disabled
	var pickups_now := get_tree().get_nodes_in_group("pickup")
	var after_pickups := pickups_now.size()
	var mask_ok := false
	var auto_collected := false
	var gem_freed := false
	if after_pickups > before_pickups:
		var gem := pickups_now[after_pickups - 1] as StageProps.EnergyPickup
		mask_ok = gem != null and (gem.collision_mask & 2) != 0 and (pads2[0].collision_mask & 2) != 0
		if mask_ok:
			var claims := [0]
			var stat := gem.kind
			var reward := gem.amount
			gem.collected.connect(func(_b, _k, _a): claims[0] += 1)
			var eaters: Array[FighterController] = []
			for i in range(4):
				var eater := FighterController.new()
				add_child(eater)
				eater.set_physics_process(false)
				eater.set(stat, 1.0)
				eater.is_dead = i == 0
				eater.global_position = gem.global_position - Vector3.UP * 0.5
				eaters.append(eater)
			var dead_rejected := not gem.try_collect(eaters[0])
			for _i in range(4):
				await get_tree().physics_frame
			gem_freed = not is_instance_valid(gem)
			var gained := 0.0
			for eater in eaters:
				gained += float(eater.get(stat)) - 1.0
				eater.queue_free()
			auto_collected = dead_rejected and claims[0] == 1 and is_equal_approx(gained, reward)
	var dest_ok := broke and _broken_emitted and (after_pickups > before_pickups) and mask_ok and auto_collected and gem_freed
	print("[DESTRUCTIBLE_TEST] broke=%s signal=%s pickups=%d->%d mask_ok=%s auto_collect=%s freed=%s PASS=%s" % [broke, _broken_emitted, before_pickups, after_pickups, mask_ok, auto_collected, gem_freed, dest_ok])
	ok = ok and dest_ok

	pillar.reset_prop()
	await get_tree().physics_frame
	var restored := not pillar._col_shape.disabled and not ObstacleSight.has_melee_los(get_world_3d(), ray_start, ray_end)
	var cover_ok := blocked_before and clear_now and disabled and restored
	print("[COVER_COLLISION_TEST] blocked=%s clear_now=%s disabled=%s restored=%s PASS=%s" % [blocked_before, clear_now, disabled, restored, cover_ok])
	ok = ok and cover_ok

	# 3) 耗尽空中配额后起飞，保持重叠超过冷却也只能触发一次。
	jumper.global_position = pads2[0].global_position + Vector3(0, 0.2, 0)
	jumper.jumps_left = 0
	jumper.air_dashes_left = 0
	pads2[0].pad_launched.connect(func(_b, _pos): _launch_count += 1)
	var l_ret: bool = pads2[0].try_launch(jumper)
	var refreshed := jumper.jumps_left == FighterController.MAX_JUMPS and jumper.air_dashes_left == FighterController.MAX_AIR_DASHES
	for _i in range(ceili(StageProps.UpdraftPad.LAUNCH_COOLDOWN * Engine.physics_ticks_per_second) + 3):
		await get_tree().physics_frame
	var pad_ok := l_ret and refreshed and jumper.velocity.y >= 15.0 and pads2[0].overlaps_body(jumper) and _launch_count == 1
	print("[JUMP_PAD_TEST] launches=%d refreshed=%s vy=%.2f PASS=%s" % [_launch_count, refreshed, jumper.velocity.y, pad_ok])
	ok = ok and pad_ok
	builder.queue_free()

	# 4) 验证 ParkourController 真实射线：攀岩 -> 蹬墙反跳 -> 矮墙抓边翻越
	var tall_wall := StaticBody3D.new()
	tall_wall.add_to_group("climbable")
	var wcs := CollisionShape3D.new()
	var wbox := BoxShape3D.new(); wbox.size = Vector3(4.0, 6.0, 1.0)
	wcs.shape = wbox
	tall_wall.add_child(wcs)
	add_child(tall_wall)
	tall_wall.global_position = Vector3(-10.0, 3.0, 0.0)

	var parkour := ParkourController.new()
	jumper.add_child(parkour)
	jumper.parkour = parkour
	parkour.setup(jumper)
	jumper.global_position = Vector3(-10.0, 0.1, 1.05)
	jumper.velocity = Vector3.ZERO
	await get_tree().physics_frame
	await get_tree().physics_frame

	var c_taken := parkour.step_traversal(Vector3(0, 0, -1), false, 0.016)
	var c_state := parkour.is_climbing
	var c_anim := parkour.get_recommended_anim()
	var wj_taken := parkour.step_traversal(Vector3(0, 0, -1), true, 0.016)
	var wj_vy := jumper.velocity.y

	# 矮墙抓边翻越（高 1.6m）
	var low_wall := StaticBody3D.new()
	low_wall.add_to_group("climbable")
	var lwcs := CollisionShape3D.new()
	var lbox := BoxShape3D.new(); lbox.size = Vector3(4.0, 1.6, 2.0)
	lwcs.shape = lbox
	low_wall.add_child(lwcs)
	add_child(low_wall)
	low_wall.global_position = Vector3(0.0, 0.8, 0.0)
	parkour.setup(jumper)
	jumper.global_position = Vector3(0.0, 0.05, 1.55)
	# 让台沿上的角色胶囊横穿头部射线，先用第 2 层对照射线确认遮挡成立。
	var enemy := FighterController.new()
	add_child(enemy)
	enemy.set_physics_process(false)
	enemy.global_position = Vector3(0.0, 1.6, 0.42)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var head := jumper.global_position + Vector3.UP * (1.98 + ParkourController.MANTLE_EXTRA_REACH)
	var head_end := head + Vector3.FORWARD * (ParkourController.WALL_CHECK_DIST + 0.35)
	var control := PhysicsRayQueryParameters3D.create(head, head_end, 2)
	var blocker := get_world_3d().direct_space_state.intersect_ray(control)
	var ledge := parkour._probe_ledge_top(Vector3.BACK, Vector3(0.0, 1.0, 1.0))
	var blocked: bool = blocker.get("collider") == enemy
	var on_wall: bool = ledge.get("collider") == low_wall
	print("[LEDGE_MASK_TEST] enemy_in_path=%s wall_hit=%s PASS=%s" % [blocked, on_wall, blocked and on_wall])
	ok = ok and blocked and on_wall
	var m_taken := parkour.step_traversal(Vector3(0, 0, -1), false, 0.016)
	var m_state := parkour.is_mantling
	enemy.queue_free()

	var pk_ok := c_taken and c_state and c_anim == "Wall_Climb" and wj_taken and wj_vy > 10.0 and m_taken and m_state
	print("[PARKOUR_TEST] climb=%s/%s wj=%s(vy=%.1f) mantle=%s/%s PASS=%s" % [c_taken, c_state, wj_taken, wj_vy, m_taken, m_state, pk_ok])
	ok = ok and pk_ok

	# 攻击接管翻越后，短翻越也必须遵守脱墙冷却，冷却结束能重新抓沿。
	jumper.state_name = "mantle"
	var attacked := jumper.try_attack()
	await get_tree().physics_frame
	var cleared := (not parkour.is_busy() and parkour.mantle_target == Vector3.ZERO
		and parkour.mantle_elapsed == 0.0 and parkour._wall_grace == 0.0 and parkour.grab_cooldown > 0.0)
	jumper.state_name = "jump"
	jumper.global_position.y = 1.15
	var locked := not parkour.try_edge_assist(Vector3.FORWARD, 0.016)
	parkour.step_traversal(Vector3.ZERO, false, 0.20)
	var regrabbed := parkour.try_edge_assist(Vector3.FORWARD, 0.016)
	var cancel_ok := m_state and attacked and cleared and locked and regrabbed
	print("[MANTLE_CANCEL_TEST] cleared=%s locked=%s regrabbed=%s PASS=%s" % [cleared, locked, regrabbed, cancel_ok])
	ok = ok and cancel_ok

	# 抓沿后才出现的矮挡板，既不能让翻越永久卡住，也不能成为下一次登台的落点。
	var approach := jumper.global_position
	tall_wall.remove_from_group("climbable")
	wbox.size = Vector3(4.0, 0.28, 1.0)
	tall_wall.global_position = Vector3(0.0, 1.74, 0.42)
	await get_tree().physics_frame
	for _i in range(32):
		if not parkour.is_mantling:
			break
		parkour.step_traversal(Vector3.FORWARD, false, 1.0 / 60.0)
	var released := regrabbed and not parkour.is_busy() and parkour.grab_cooldown > 0.0
	parkour.cancel_traversal(0.0)
	jumper.global_position = approach
	var rejected := not parkour.try_edge_assist(Vector3.FORWARD, 1.0 / 60.0)
	print("[BLOCKED_LEDGE_TEST] released=%s rejected=%s PASS=%s" % [released, rejected, released and rejected])
	ok = ok and released and rejected

	# 5) 90° 边角防卡死：跳/空闪撞上建筑边角外侧时自动边缘辅助登台，不再死卡角外。
	var corner_ok: bool = await _corner_edge_assist_test(jumper, parkour)
	ok = ok and corner_ok

	for child in get_children():
		child.queue_free()
	AudioManager.stop_all_audio()
	# 给无头混音器留出回收 WAV 播放实例的时间。
	var release_until := Time.get_ticks_msec() + 500
	while Time.get_ticks_msec() < release_until:
		await get_tree().process_frame
	print("STAGE_PARKOUR_TEST=", "PASS" if ok else "FAIL")
	get_tree().quit(0 if ok else 1)

## 角落宽容翻越回归：角色置于平台 90° 边角外侧、脚底低于台顶约 0.45m，
## try_edge_assist 应触发短翻越（is_mantling + is_edge_assist），推进后真实登台而非弹回角外。
func _corner_edge_assist_test(jumper: FighterController, parkour: ParkourController) -> bool:
	var platform := StaticBody3D.new()
	platform.add_to_group("climbable")
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4.0, 3.0, 4.0)
	cs.shape = box
	platform.add_child(cs)
	add_child(platform)
	platform.global_position = Vector3(10.0, 1.5, 0.0)
	# 台顶 y=3.0，90° 边角在 (x=12, z=2)，脚底低于台顶 0.45m。
	parkour.cancel_traversal(0.0)
	parkour.stamina = ParkourController.MAX_STAMINA
	jumper.global_position = Vector3(12.5, 2.55, 2.35)
	jumper.velocity = Vector3.ZERO
	await get_tree().physics_frame
	await get_tree().physics_frame
	var toward_corner := Vector3(-1.0, 0.0, -1.0).normalized()
	var dashed := jumper.try_dodge(toward_corner)
	jumper._update_dodge(1.0 / 60.0)
	jumper.move_and_slide()
	var hit_corner := (dashed and jumper.air_dashes_left == 0 and jumper.get_slide_collision_count() > 0
		and jumper.get_slide_collision(0).get_collider() == platform)
	var assisted: bool = parkour.try_edge_assist(toward_corner, 1.0 / 60.0)
	var mantling := parkour.is_mantling and parkour.is_edge_assist and jumper.state_name == "jump"
	var target := parkour.mantle_target
	# 推进短翻越至完成，验证真实抬升登台（mantle_target.y = 台顶 + 0.08）。
	for _i in range(24):
		if not parkour.is_mantling:
			break
		parkour.step_traversal(toward_corner, false, 1.0 / 60.0)
	var climbed := (not parkour.is_busy() and jumper.global_position.y > 3.0
		and jumper.global_position.distance_to(target) < 0.03 and jumper.air_dashes_left == FighterController.MAX_AIR_DASHES
		and not jumper.test_move(jumper.global_transform, Vector3.ZERO, null, 0.001, true))
	var corner_ok := hit_corner and assisted and mantling and climbed
	print("[CORNER_EDGE_TEST] hit=%s assisted=%s mantling=%s climbed=%s y=%.2f PASS=%s" % [
		hit_corner, assisted, mantling, climbed, jumper.global_position.y, corner_ok
	])
	return corner_ok
