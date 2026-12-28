extends Node3D
## 无头测试：验证键帽、全部立体交互舞台、可破坏掩体掉落球、弹跳风柱、攀岩/抓边翻越/蹬墙反跳

var _broken_emitted: bool = false
var _launched_ok: bool = false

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
	var pillar = dest_list[0]
	var ppos: Vector3 = pillar.global_position
	pillar.prop_broken.connect(func(_p, _pos, _k, _d): _broken_emitted = true)
	var before_pickups := get_tree().get_nodes_in_group("pickup").size()
	var broke: bool = pillar.take_prop_damage(999.0, ppos)
	await get_tree().physics_frame
	var pickups_now := get_tree().get_nodes_in_group("pickup")
	var after_pickups := pickups_now.size()
	var mask_ok := false
	var auto_collected := false
	var gem_freed := false
	if after_pickups > before_pickups:
		var gem := pickups_now[after_pickups - 1] as Area3D
		mask_ok = gem != null and (gem.collision_mask & 2) != 0 and (pads2[0].collision_mask & 2) != 0
		if mask_ok:
			var flag := [false]
			gem.collected.connect(func(_b, _k, _a): flag[0] = true)
			var eater := CharacterBody3D.new()
			eater.collision_layer = 2
			var ecs := CollisionShape3D.new()
			var ecap := CapsuleShape3D.new(); ecap.radius = 0.4; ecap.height = 1.6
			ecs.shape = ecap; ecs.position.y = 0.8
			eater.add_child(ecs)
			add_child(eater)
			eater.global_position = gem.global_position - Vector3(0, 0.5, 0)
			for _i in range(4):
				await get_tree().physics_frame
			auto_collected = flag[0]
			gem_freed = not is_instance_valid(gem)
			eater.queue_free()
	var dest_ok := broke and _broken_emitted and (after_pickups > before_pickups) and mask_ok and auto_collected and gem_freed
	print("[DESTRUCTIBLE_TEST] broke=%s signal=%s pickups=%d->%d mask_ok=%s auto_collect=%s freed=%s PASS=%s" % [broke, _broken_emitted, before_pickups, after_pickups, mask_ok, auto_collected, gem_freed, dest_ok])
	ok = ok and dest_ok

	# 3) 验证弹跳风柱起飞
	var jumper := CharacterBody3D.new()
	var jcs := CollisionShape3D.new()
	var jcap := CapsuleShape3D.new(); jcap.radius = 0.4; jcap.height = 1.6
	jcs.shape = jcap; jcs.position.y = 0.8
	jumper.add_child(jcs)
	add_child(jumper)
	jumper.global_position = pads2[0].global_position + Vector3(0, 0.2, 0)
	pads2[0].pad_launched.connect(func(_b, _pos): _launched_ok = true)
	var l_ret: bool = pads2[0].try_launch(jumper)
	var pad_ok := l_ret and _launched_ok and jumper.velocity.y >= 15.0
	print("[JUMP_PAD_TEST] launched=%s vy=%.2f PASS=%s" % [pad_ok, jumper.velocity.y, pad_ok])
	ok = ok and pad_ok

	# 4) 验证 ParkourController 真实射线：攀岩 -> 蹬墙反跳 -> 矮墙抓边翻越
	var tall_wall := StaticBody3D.new()
	tall_wall.add_to_group("climbable")
	var wcs := CollisionShape3D.new()
	var wbox := BoxShape3D.new(); wbox.size = Vector3(4.0, 6.0, 1.0)
	wcs.shape = wbox
	tall_wall.add_child(wcs)
	add_child(tall_wall)
	tall_wall.global_position = Vector3(40.0, 3.0, 0.0)

	var parkour := ParkourController.new()
	jumper.add_child(parkour)
	parkour.setup(jumper)
	jumper.global_position = Vector3(40.0, 0.1, 1.05)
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
	low_wall.global_position = Vector3(55.0, 0.8, 0.0)
	parkour.setup(jumper)
	jumper.global_position = Vector3(55.0, 0.05, 1.55)
	# 让台沿上的角色胶囊横穿头部射线，先用第 2 层对照射线确认遮挡成立。
	var enemy := FighterController.new()
	add_child(enemy)
	enemy.set_physics_process(false)
	enemy.global_position = Vector3(55.0, 1.6, 0.42)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var head := jumper.global_position + Vector3.UP * (1.98 + ParkourController.MANTLE_EXTRA_REACH)
	var head_end := head + Vector3.FORWARD * (ParkourController.WALL_CHECK_DIST + 0.35)
	var control := PhysicsRayQueryParameters3D.create(head, head_end, 2)
	var blocker := get_world_3d().direct_space_state.intersect_ray(control)
	var ledge := parkour._probe_ledge_top(Vector3.BACK, Vector3(55.0, 1.0, 1.0))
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

	# 5) 90° 边角防卡死：跳/空闪撞上建筑边角外侧时自动边缘辅助登台，不再死卡角外。
	var corner_ok: bool = await _corner_edge_assist_test(jumper, parkour)
	ok = ok and corner_ok

	print("STAGE_PARKOUR_TEST=", "PASS" if ok else "FAIL")
	get_tree().quit(0 if ok else 1)

## 角落宽容翻越回归：角色置于平台 90° 边角外侧、脚底低于台顶约 0.45m，
## try_edge_assist 应触发短翻越（is_mantling + is_edge_assist），推进后真实登台而非弹回角外。
func _corner_edge_assist_test(jumper: CharacterBody3D, parkour: ParkourController) -> bool:
	var platform := StaticBody3D.new()
	platform.add_to_group("climbable")
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4.0, 3.0, 4.0)
	cs.shape = box
	platform.add_child(cs)
	add_child(platform)
	platform.global_position = Vector3(70.0, 1.5, 0.0)
	# 台顶 y=3.0，90° 边角在 (x=72, z=2)。脚底 2.55（低于台顶 0.45m），卡在角外 (72.5, 2.35)。
	parkour.cancel_traversal(0.0)
	parkour.stamina = ParkourController.MAX_STAMINA
	jumper.global_position = Vector3(72.5, 2.55, 2.35)
	jumper.velocity = Vector3.ZERO
	await get_tree().physics_frame
	await get_tree().physics_frame
	var toward_corner := Vector3(-1.0, 0.0, -1.0).normalized()
	var assisted: bool = parkour.try_edge_assist(toward_corner, 1.0 / 60.0)
	var mantling: bool = parkour.is_mantling and parkour.is_edge_assist
	# 推进短翻越至完成，验证真实抬升登台（mantle_target.y = 台顶 + 0.08）。
	for _i in range(24):
		if not parkour.is_mantling:
			break
		parkour.step_traversal(toward_corner, false, 1.0 / 60.0)
	var climbed: bool = jumper.global_position.y > 2.9
	var corner_ok := assisted and mantling and climbed
	print("[CORNER_EDGE_TEST] assisted=%s mantling=%s climbed=%s y=%.2f PASS=%s" % [
		assisted, mantling, climbed, jumper.global_position.y, corner_ok
	])
	platform.queue_free()
	return corner_ok
