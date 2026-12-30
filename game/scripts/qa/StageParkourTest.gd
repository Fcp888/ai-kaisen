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
		var plats_ok: bool = builder.platform_bodies.size() >= 4
		for pb: StaticBody3D in builder.platform_bodies:
			if not is_instance_valid(pb) or not pb.is_in_group("climbable") or pb.is_in_group("destructible"):
				plats_ok = false
		var dest_clean: bool = true
		for dp: Node3D in dest:
			if is_instance_valid(dp) and dp.is_in_group("climbable"):
				dest_clean = false
		print("[STAGE_TEST] %s spawns=%d pads=%d dest=%d climbable=%d plats_ok=%s dest_clean=%s r=%.1f" % [
			sid, spawns.size(), pads.size(), dest.size(), climb_cnt, plats_ok, dest_clean, builder.arena_radius
		])
		if spawns.size() < 4 or pads.size() < 2 or dest.size() < 4 or climb_cnt < 4 or not plats_ok or not dest_clean or builder.arena_radius < 20.0:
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

	# 6) 墙面滑降 + 连续蹬墙攀爬 + 屋顶翻越 + 空气墙排除回归
	var wall_climb_ok: bool = await _wall_climb_regression_test(jumper, parkour)
	ok = ok and wall_climb_ok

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

## 墙面滑降 + 连续蹬墙攀爬 + 屋顶平滑翻越 + 外圈空气墙防误吸附回归
func _wall_climb_regression_test(jumper: FighterController, parkour: ParkourController) -> bool:
	var dt: float = 1.0 / 60.0
	var tower := StaticBody3D.new()
	tower.add_to_group("climbable")
	var tcs := CollisionShape3D.new()
	var tbox := BoxShape3D.new()
	tbox.size = Vector3(4.0, 9.0, 4.0)
	tcs.shape = tbox
	tower.add_child(tcs)
	add_child(tower)
	# 建筑顶面 y=9.0，南立面 z=-6.0（法线 +Z），距原点约 13.4m 位于有效场内。
	tower.global_position = Vector3(-12.0, 4.5, -8.0)
	await get_tree().physics_frame
	await get_tree().physics_frame

	# A) 空中前推贴近高墙触发 is_wall_sliding，并将下坠速度钳制在 WALL_SLIDE_MAX_SPEED 附近。
	parkour.reset_for_new_round()
	jumper.state_name = "jump"
	jumper.global_position = Vector3(-12.0, 3.0, -5.45)
	jumper.velocity = Vector3(0.0, -9.0, 0.0)
	var slide_started: bool = parkour.step_traversal(Vector3.FORWARD, false, dt)
	for _i in range(15):
		parkour.step_traversal(Vector3.FORWARD, false, dt)
		jumper.move_and_slide()
	var slide_vy: float = jumper.velocity.y
	var slide_speed: float = parkour.wall_slide_speed
	var slide_ok: bool = (slide_started and parkour.is_wall_sliding and parkour.is_wall_gripping()
		and parkour.wall_grip_time > 0.0
		and absf(slide_vy - (-ParkourController.WALL_SLIDE_MAX_SPEED)) < 0.05
		and absf(slide_speed - ParkourController.WALL_SLIDE_MAX_SPEED) < 0.05)

	# B) 墙面滑降时按跳触发第 1 次蹬墙跳（vy > 10.0，wall_jump_count 递增为 1）。
	var y_before_wj1: float = jumper.global_position.y
	var wj1_taken: bool = parkour.step_traversal(Vector3.FORWARD, true, dt)
	var wj1_vy: float = jumper.velocity.y
	var wj1_ok: bool = (wj1_taken and not parkour.is_wall_sliding and wj1_vy > 10.0
		and parkour.wall_jump_count == 1 and parkour.grab_cooldown > 0.0
		and parkour.wall_jump_steer_timer > 0.0)

	# C) 重抓冷却内不误吸附，冷却结束后重新贴墙允许第 2 次连续蹬墙跳向上攀爬。
	var regrab_blocked_early: bool = not parkour.step_traversal(Vector3.FORWARD, false, dt)
	var regrabbed: bool = false
	for _i in range(50):
		jumper.velocity.y -= 24.0 * dt
		if parkour.wall_jump_steer_timer <= 0.0:
			jumper.velocity.z = move_toward(jumper.velocity.z, -7.0, 50.0 * dt)
		jumper.move_and_slide()
		if parkour.step_traversal(Vector3.FORWARD, false, dt) and parkour.is_wall_sliding:
			regrabbed = true
			break
	var y_before_wj2: float = jumper.global_position.y
	var wj2_taken: bool = parkour.step_traversal(Vector3.FORWARD, true, dt) if regrabbed else false
	var wj2_vy: float = jumper.velocity.y
	var wj2_ok: bool = (regrab_blocked_early and regrabbed and wj2_taken and wj2_vy > 10.0
		and parkour.wall_jump_count == 2 and y_before_wj2 > y_before_wj1 + 1.0)

	# D) 越过建筑顶部边缘后触发平滑屋顶翻越并稳落台顶（y >= 9.0，wall_jump_count 归零）。
	var mantle_triggered: bool = false
	for _i in range(60):
		jumper.velocity.y -= 24.0 * dt
		if parkour.wall_jump_steer_timer <= 0.0:
			jumper.velocity.z = move_toward(jumper.velocity.z, -7.0, 50.0 * dt)
		jumper.move_and_slide()
		if parkour.step_traversal(Vector3.FORWARD, false, dt) and parkour.is_mantling:
			mantle_triggered = true
			break
	var mantle_target_pos: Vector3 = parkour.mantle_target
	if mantle_triggered:
		for _i in range(36):
			if not parkour.is_mantling:
				break
			parkour.step_traversal(Vector3.FORWARD, false, dt)
	var rooftop_y: float = jumper.global_position.y
	var rooftop_ok: bool = (mantle_triggered and not parkour.is_busy()
		and rooftop_y >= 9.0
		and jumper.global_position.distance_to(mantle_target_pos) < 0.05
		and parkour.wall_jump_count == 0)

	# E) 竞技场最外圈空气墙（无论是否误加 climbable 组）均不得触发墙面滑降。
	var active_r: float = jumper._effective_arena_radius()
	var outer_wall := StaticBody3D.new()
	var ocs := CollisionShape3D.new()
	var obox := BoxShape3D.new()
	obox.size = Vector3(0.8, 6.0, 6.0)
	ocs.shape = obox
	outer_wall.add_child(ocs)
	add_child(outer_wall)
	outer_wall.global_position = Vector3(active_r + 0.6, 3.0, 0.0)
	await get_tree().physics_frame
	await get_tree().physics_frame

	parkour.reset_for_new_round()
	jumper.state_name = "jump"
	jumper.global_position = Vector3(active_r - 0.25, 2.0, 0.0)
	jumper.velocity = Vector3(0.0, -5.0, 0.0)
	var boundary_plain: bool = parkour.step_traversal(Vector3.RIGHT, false, dt)
	var boundary_plain_ok: bool = (not boundary_plain) and (not parkour.is_wall_sliding)
	outer_wall.add_to_group("climbable")
	var boundary_tagged: bool = parkour.step_traversal(Vector3.RIGHT, false, dt)
	var boundary_ok: bool = boundary_plain_ok and (not boundary_tagged) and (not parkour.is_wall_sliding)

	tower.queue_free()
	outer_wall.queue_free()

	var all_ok: bool = slide_ok and wj1_ok and wj2_ok and rooftop_ok and boundary_ok
	print("[WALL_CLIMB_TEST] slide=%s(vy=%.2f) wj1=%s(vy=%.1f) wj2=%s(vy=%.1f) rooftop=%s(y=%.2f) boundary=%s PASS=%s" % [
		slide_ok, slide_vy, wj1_ok, wj1_vy, wj2_ok, wj2_vy, rooftop_ok, rooftop_y, boundary_ok, all_ok
	])
	return all_ok
