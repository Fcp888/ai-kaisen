extends Node
## 跨分辨率布局、手机触控、菜单退出与模拟刘海安全区回归

const Rig = preload("res://scripts/arena/main/ArenaCameraRig.gd")
const HudFx = preload("res://scripts/ui/hud/HudScreenEffects.gd")
const AudioProbe = preload("res://scripts/autoload/AudioManager.gd")

var checks: int = 0
var failures: int = 0

const RESOLUTIONS := [
	Vector2i(1280, 720),
	Vector2i(1600, 720),
	Vector2i(1920, 1080),
	Vector2i(2340, 1080),
]

func _ready() -> void:
	call_deferred("_run")

func _expect(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("[LAYOUT_QA] PASS  ", msg)
	else:
		failures += 1
		push_error("[LAYOUT_QA] FAIL  " + msg)
		print("[LAYOUT_QA] FAIL  ", msg)

func _set_res(sz: Vector2i) -> void:
	var win := get_window()
	if win != null:
		win.size = sz
		win.content_scale_size = sz
	await get_tree().process_frame
	await get_tree().process_frame

func _rect_inside_vp(rect: Rect2, vp_sz: Vector2, tol: float = 4.0) -> bool:
	return (
		rect.position.x >= -tol
		and rect.position.y >= -tol
		and rect.end.x <= vp_sz.x + tol
		and rect.end.y <= vp_sz.y + tol
	)

func _modal_fits(overlay: ColorRect, vp: Vector2) -> bool:
	if overlay == null or overlay.get_child_count() == 0:
		return false
	var card := overlay.get_child(0) as PanelContainer
	return (card != null and card.is_visible_in_tree() and card.size.x > 0.0 and card.size.y > 0.0
		and _rect_inside_vp(card.get_global_rect(), vp, -4.0))

func _check_stage_drag(menu: MainMenu, start_x: float, should_rotate: bool) -> void:
	# 同帧完成手势，避免自动旋转和松手惯性影响读数。
	var initial_yaw := menu.turntable.rotation.y
	var touch := InputEventScreenTouch.new()
	touch.index = 2
	touch.position = Vector2(start_x, 380.0)
	touch.pressed = true
	menu._input(touch)
	var expected_finger := touch.index if should_rotate else -1
	var press_ok := menu._stage_touch_finger == expected_finger and menu.is_dragging_stage == should_rotate
	var drag := InputEventScreenDrag.new()
	drag.index = touch.index
	drag.position = touch.position + Vector2(120.0, 0.0)
	menu._input(drag)
	var drag_ok := menu._stage_touch_finger == expected_finger and menu.is_dragging_stage == should_rotate
	var yaw_delta := absf(angle_difference(initial_yaw, menu.turntable.rotation.y))
	var rotation_ok := yaw_delta > 0.5 if should_rotate else is_zero_approx(yaw_delta)
	touch.position = drag.position
	touch.pressed = false
	menu._input(touch)
	var released := menu._stage_touch_finger == -1 and not menu.is_dragging_stage
	_expect(press_ok and drag_ok and rotation_ok and released,
		"MainMenu @ 1600x720 %s (x=%d, Δyaw=%.3f, released=%s)" % [
			"右侧触控旋转" if should_rotate else "左侧不捕获触控", start_x, yaw_delta, released])

## 等待 HUD 上指定 Tween 自然结束（仅按帧计数，不创建任何 SceneTreeTimer）。
func _await_tweens_done(hud: HUD, max_frames: int = 90) -> void:
	for i in range(max_frames):
		var busy := false
		for tween: Tween in [hud._ko_fade, hud._cutin_fade, hud._banner_tween, hud._result_tween, hud._result_rank_tween]:
			if tween != null and tween.is_valid() and tween.is_running():
				busy = true
				break
		if not busy:
			return
		await get_tree().process_frame

## cutin 暗场中途 KO / 弹出结算卡：横幅可重新点亮、技能圆盘与计分点不留半透明暗化。
func _check_hud_mask_interleave(hud: HUD) -> void:
	# 5.1 cutin → 暗场中普通领域横幅须压制（防叠字），紧急 KO 横幅可点亮 → KO 特写 → 逐层恢复
	hud.set_cutin_dim(true)
	hud.show_banner("阵法对顶 · 双领域展开！", Color(1.0, 0.85, 0.3), 2.0)
	var clash_suppressed: bool = hud.banner_label != null and not hud.banner_label.visible
	hud.show_banner("K.O.!", Color(1.0, 0.45, 0.40), 99.0)
	var banner_lit_in_dim: bool = hud.banner_label != null and hud.banner_label.visible \
		and str(hud.banner_label.text) == "K.O.!"
	hud.set_cinematic_ko(true)
	await _await_tweens_done(hud)
	var disc_dim: float = hud.melee_disc.modulate.a if hud.melee_disc != null else -1.0
	hud.set_cinematic_ko(false)
	hud.set_cutin_dim(false)
	await _await_tweens_done(hud)
	var pip_restored: bool = is_equal_approx(hud._pip_alpha, 1.0)
	var disc_restored: bool = hud.melee_disc != null and is_equal_approx(hud.melee_disc.modulate.a, 1.0)
	var combat_restored: bool = hud._combat != null and hud._combat.visible and is_equal_approx(hud._combat.modulate.a, 1.0)
	var badge_restored: bool = hud.air_badge != null and hud.air_badge.visible
	_expect(clash_suppressed and banner_lit_in_dim and disc_dim < 0.5 and hud.banner_label.visible and pip_restored
		and disc_restored and combat_restored and badge_restored and not hud._cutin_dimmed and not hud._cinematic,
		"HUD cutin→KO→恢复交错：暗场压制普通播报(%s)且放行KO横幅(%s)，恢复后横幅/技能盘(α=%.2f)/计分点/触控徽章全部复位" % [
			"是" if clash_suppressed else "否", "是" if banner_lit_in_dim else "否", hud.melee_disc.modulate.a if hud.melee_disc else -1.0])

	# 5.2 cutin 暗场未解除时直接弹出结算卡：必须自动解除暗场并恢复全部视觉态
	hud.set_cutin_dim(true)
	await _await_tweens_done(hud)
	hud.show_result("VICTORY!", "交错回归", {"match_time": 1, "max_combo": 0, "damage_dealt": 0, "domain_count": 0})
	await _await_tweens_done(hud)
	var result_ok: bool = hud.result_panel != null and hud.result_panel.visible
	var dim_cleared: bool = not hud._cutin_dimmed and not hud._cinematic
	var disc_clear: bool = hud.melee_disc != null and is_equal_approx(hud.melee_disc.modulate.a, 1.0)
	var banner_clear: bool = hud.banner_label != null and hud.banner_label.visible
	_expect(result_ok and dim_cleared and disc_clear and banner_clear,
		"HUD 暗场中直接 show_result：结算卡可见且自动解除暗场，技能盘 α=%.2f 横幅可见=%s" % [
			hud.melee_disc.modulate.a if hud.melee_disc else -1.0, str(banner_clear)])

## AudioManager.set_ko_slowmo(true→false) 音高必须回 1.0，reset_ko_slowmo 立即复位不依赖 Tween。
func _check_audio_ko_pitch() -> void:
	var am := AudioManager
	if am == null or not is_instance_valid(am.bgm_player) or not is_instance_valid(am._outgoing):
		_expect(false, "AudioManager BGM 播放器可用（KO 音高回归前提）")
		return
	am.set_ko_slowmo(false)
	am.reset_ko_slowmo()
	var base_ok: bool = is_equal_approx(am.bgm_player.pitch_scale, 1.0) and is_equal_approx(am._outgoing.pitch_scale, 1.0)
	am.set_ko_slowmo(true)
	for i in range(90):
		if am._pitch_tween == null:
			break
		await get_tree().process_frame
	var slow_ok: bool = am._ko_active and is_equal_approx(am.bgm_player.pitch_scale, 0.72) \
		and is_equal_approx(am._outgoing.pitch_scale, 0.72)
	am.set_ko_slowmo(false)
	for i in range(90):
		if am._pitch_tween == null:
			break
		await get_tree().process_frame
	var restored: bool = not am._ko_active and is_equal_approx(am.bgm_player.pitch_scale, 1.0) \
		and is_equal_approx(am._outgoing.pitch_scale, 1.0) and is_zero_approx(am._ko_mix)
	am.set_ko_slowmo(true)
	am.reset_ko_slowmo()
	var force_ok: bool = not am._ko_active and am._pitch_tween == null \
		and is_equal_approx(am.bgm_player.pitch_scale, 1.0) and is_equal_approx(am._outgoing.pitch_scale, 1.0)
	_expect(base_ok and slow_ok and restored and force_ok,
		"AudioManager KO 慢放 true→false 音高 1.0→0.72→1.0 恢复，reset_ko_slowmo 立即复位 (bgm=%.3f out=%.3f)" % [
			am.bgm_player.pitch_scale, am._outgoing.pitch_scale])
	am.reset_ko_slowmo()

## HUD 退树：7 个 Tween 全部终止并置空，三套遮罩状态位复位，无 ObjectDB 残留。
func _check_hud_exit_cleanup(arena: ArenaMain) -> void:
	var hud: HUD = arena.hud
	# 让 cutin / KO / banner / result / rank 五类 Tween 同时处于运行态。
	hud.set_cutin_dim(true)
	hud.set_cinematic_ko(true)
	hud.show_banner("第 2 回合", Color(1.0, 0.86, 0.25), 99.0)
	hud.set_cinematic_ko(false)
	hud.show_result("K.O. — 退树清理", "零泄漏回归", {"match_time": 1, "max_combo": 0, "damage_dealt": 0, "domain_count": 0})
	await get_tree().process_frame
	await get_tree().process_frame
	var armed: bool = (hud._cutin_fade != null and hud._cutin_fade.is_running()) \
		or (hud._ko_fade != null and hud._ko_fade.is_running()) \
		or (hud._result_tween != null and hud._result_tween.is_running())
	var cutin: Tween = hud._cutin_fade
	var ko: Tween = hud._ko_fade
	var result_tween: Tween = hud._result_tween
	var rank_tween: Tween = hud._result_rank_tween
	var banner_tween: Tween = hud._banner_tween
	var fx := arena.screen_fx
	var me := arena.get_local_fighter()
	fx.trigger_domain_clash()
	remove_child(arena)
	_expect(not fx.is_processing() and not fx.visible and fx._mats.is_empty() and fx.get_active_effects().is_empty()
		and not me.combo_changed.is_connected(fx._on_combo_changed) and not me.air_charges_changed.is_connected(fx._on_air_charges),
		"特效层退树清空材质、脉冲和角色信号")
	var all_killed: bool = true
	for tween: Tween in [cutin, ko, result_tween, rank_tween, banner_tween]:
		# kill() 后 Tween 对象在本帧末才释放，is_valid() 仍为 true；以 is_running() 判定是否真正停止。
		if tween != null and tween.is_running():
			all_killed = false
	var refs_null: bool = hud._ko_fade == null and hud._cutin_fade == null and hud._banner_tween == null \
		and hud._result_tween == null and hud._result_rank_tween == null \
		and hud._combo_tween == null and hud._combo_dmg_tween == null
	var flags_reset: bool = not hud._cutin_dimmed and not hud._cinematic and not hud._modal_blocked
	_expect(armed and all_killed and refs_null and flags_reset,
		"HUD 退树：cutin/KO/banner/result/rank Tween 全部终止并置空，三套遮罩状态位复位")

func _check_camera_motion(arena: ArenaMain) -> void:
	var old_view := GameState.camera_view_mode
	var old_shake := AudioManager.camera_shake_enabled
	var old_scale := Engine.time_scale
	var base := arena.base_fov
	GameState.camera_view_mode = GameState.CameraViewMode.THIRD_PERSON
	AudioManager.camera_shake_enabled = true
	arena._on_shake_changed(false)
	arena._update_camera(0.0, true)
	Rig.trigger_fov_impulse(arena, 999.0)
	var peak := arena.camera.fov
	Rig.trigger_fov_impulse(arena, NAN)
	Rig.advance_fov(arena, INF)
	Rig.advance_fov(arena, -1.0)
	_expect(is_equal_approx(peak, base + 2.0) and is_equal_approx(arena.camera.fov, peak),
		"FOV 拉远限幅 +2°，非有限输入及负时间不污染状态")
	var bounded := true
	var last := peak
	for i in range(60):
		var fov := Rig.advance_fov(arena, 1.0 / 60.0)
		bounded = bounded and is_finite(fov) and fov >= base and fov <= last + 0.0001
		last = fov
	_expect(bounded and is_equal_approx(last, base), "空闪 FOV 60 帧内单调回正，无反向过冲")
	Rig.trigger_fov_impulse(arena, -999.0, NAN)
	Rig.trigger_fov_impulse(arena, -0.2)
	var close := arena.camera.fov
	var halfway := Rig.advance_fov(arena, 0.10)
	_expect(is_equal_approx(close, base - 6.0) and halfway > close and halfway < base
		and is_equal_approx(Rig.advance_fov(arena, 1.0), base), "推近限幅 -6°，弱击不覆盖，跳帧后复位")
	arena.trigger_fov_punch(-5.5)
	arena._fov_release_at = Time.get_ticks_msec() + 1100
	var ko := Rig.advance_fov(arena, 0.2)
	arena._fov_release_at = Time.get_ticks_msec() - 1500
	_expect(is_equal_approx(ko, base - 5.5) and is_equal_approx(Rig.advance_fov(arena), base),
		"沿用 KO 定格时间戳，回弹不重复叠加旧 FOV")
	arena._on_shake_changed(false)
	AudioManager.camera_shake_enabled = false
	Rig.trigger_fov_impulse(arena)
	_expect(is_equal_approx(arena.camera.fov, base), "关闭镜头震动后不残留视角脉冲")
	AudioManager.camera_shake_enabled = true

	# 独立高空掩体避免依赖当前舞台布局。让物理服务器接收一次真实形状更新。
	var pivot := Vector3(0.0, 70.0, 0.0)
	var endpoint := pivot + Vector3.BACK * 9.0
	var wall := StaticBody3D.new()
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4.0, 5.0, 0.8)
	col.shape = box
	wall.add_child(col)
	wall.collision_layer = ArenaMain.CombatIds.LAYER_WORLD
	wall.collision_mask = 0
	wall.position = pivot + Vector3.BACK * 4.0
	add_child(wall)
	await get_tree().physics_frame
	await get_tree().process_frame
	var dt := 1.0 / 60.0
	var blocked := Rig.resolve_obstruction(arena, pivot, endpoint, dt, true)
	var distance := pivot.distance_to(blocked)
	var corner := Rig.clear_path(arena, pivot + Vector3.RIGHT * 2.05, endpoint + Vector3.RIGHT * 2.05)
	_expect(blocked.is_finite() and distance > 2.8 and distance < 3.55 and corner.z < 3.6,
		"真实墙面及中心射线擦过的棱角均由球扫拦下 (臂长 %.3fm)" % distance)
	for i in range(12):
		Rig.resolve_obstruction(arena, pivot, endpoint, dt)
	_expect(is_equal_approx(arena._camera_recovery, Rig.ARM_HOLD), "持续贴墙时不提前消耗离墙滞回")
	var clear_end := pivot + Vector3.RIGHT * 9.0
	var smooth := true
	for frame in range(110):
		var point := Rig.resolve_obstruction(arena, pivot, clear_end, dt)
		var next := pivot.distance_to(point)
		smooth = smooth and point.is_finite() and next >= distance - 0.0001 and next <= 9.001
		smooth = smooth and next - distance < 0.6
		if frame < 4:
			smooth = smooth and is_equal_approx(next, distance)
		distance = next
	_expect(smooth and is_equal_approx(distance, 9.0) and float(Rig.get_camera_feedback(arena).arm_limit) < 0.0,
		"侧移离墙保持 75ms 后单调拉回，无越界、无残留限臂")
	var pulled := Rig.resolve_obstruction(arena, pivot, endpoint, dt)
	var invalid := Rig.resolve_obstruction(arena, pivot, Vector3(NAN, 1.0, 2.0), NAN)
	_expect(pulled.is_equal_approx(blocked) and invalid.is_finite(), "再入墙角当帧收臂，异常终点安全回退")
	var probe_before := arena._camera_probe.transform
	var fp := Rig.resolve_obstruction(arena, pivot, endpoint, dt, false, true)
	GameState.camera_view_mode = GameState.CameraViewMode.FIRST_PERSON
	arena._update_camera(dt)
	Rig.trigger_fov_impulse(arena, 2.0)
	var status := Rig.get_camera_feedback(arena)
	_expect(fp.is_equal_approx(endpoint) and bool(status.first_person) and float(status.arm_limit) < 0.0
		and is_zero_approx(arena._camera_recovery) and arena._camera_probe.transform == probe_before
		and is_equal_approx(arena.camera.fov, base + 0.9), "第一人称真实更新旁路球扫，清空回拉且减弱 FOV")
	wall.free()
	GameState.camera_view_mode = old_view
	AudioManager.camera_shake_enabled = old_shake
	arena._update_camera(0.0, true)
	_expect(is_equal_approx(Engine.time_scale, old_scale) and arena.camera.global_transform.is_finite(),
		"恢复用户镜头预设且不改全局时间倍率")

func _check_switch_and_dash(arena: ArenaMain) -> void:
	var motion := Rig.Motion.new()
	var yaw := Rig._slew_yaw(motion, 0.0, 0.0, 1, true, 0.0, true)
	var target := PI - 0.005
	var dt := 1.0 / 60.0
	var smooth := true
	for i in range(48):
		var prev := yaw
		# 目标刚好跨越背后分界时仍沿起始方向转完，不来回摆动。
		yaw = Rig._slew_yaw(motion, yaw, target if i == 0 else -target, 2, true, dt, false)
		var step := angle_difference(prev, yaw)
		smooth = smooth and is_finite(yaw) and step >= -0.0001 and step <= 8.5 * dt + 0.0001
		if i == 0:
			smooth = smooth and step < 0.06
	_expect(smooth and absf(angle_difference(yaw, -target)) < 0.01, "4P 背后换锁平滑起步，跨 ±π 不反转或跳切")
	var free := Rig._slew_yaw(motion, yaw, yaw - 1.0, 0, true, dt, false)
	_expect(is_equal_approx(angle_difference(yaw, free), -16.0 * dt), "解锁后自由视角不受换人限速影响")

	var me := arena.get_local_fighter()
	var old_match := arena.match_state
	var old_state := me.state_name
	var old_takeoff := me.takeoff_timer
	var old_shake := AudioManager.camera_shake_enabled
	var fx := arena.screen_fx
	AudioManager.camera_shake_enabled = true
	arena.match_state = "fighting"
	fx.clear_all()
	me.state_name = "dodge"
	me.air_charges_changed.emit(1, 2, 1, 1)
	var ground_clear := fx.get_active_effects().is_empty()
	me.air_charges_changed.emit(1, 2, 0, 1)
	var burst := "chromatic" in fx.get_active_effects() and arena.camera.fov > arena.base_fov
	fx._process(0.22)
	Rig.advance_fov(arena, 1.0)
	me.state_name = "jump"
	me.takeoff_timer = 0.1
	me.air_charges_changed.emit(0, 2, 0, 1)
	_expect(ground_clear and burst and "chromatic" in fx.get_active_effects() and arena.camera.fov > arena.base_fov,
		"真实空中资源信号区分地闪、空闪和闪避跳取消，FOV 与速度线同步")
	me.state_name = old_state
	me.takeoff_timer = old_takeoff
	me._emit_air_charges()
	arena.match_state = old_match
	AudioManager.camera_shake_enabled = old_shake
	fx.clear_all()
	arena._update_camera(0.0, true)

func _step_envelope(tween: Tween, seconds: float) -> void:
	if tween != null and tween.is_valid():
		tween.custom_step(seconds)

func _check_combat_mix() -> void:
	# 独立实例验证实际总线和子播放器释放，不清空仍在运行的全局 AudioManager。
	var initial_buses := AudioServer.bus_count
	var probe := AudioProbe.new()
	probe.master_volume = 0.01
	probe.sfx_volume_db = -30.0
	probe.bgm_volume_db = -75.0
	add_child(probe)
	var mix_bus := probe._mix_bus
	var pool_size := probe._players.size()
	var weak_players: Array[WeakRef] = []
	for player in probe.get_children():
		if player is AudioStreamPlayer:
			weak_players.append(weakref(player))
	_expect(AudioServer.get_bus_index(mix_bus) > 0 and weak_players.size() == pool_size + 2,
		"独立混音总线和固定池已建立 (%d SFX + 双 BGM)" % pool_size)
	probe._pitch_rng.seed = 731
	var bounded := true
	var min_pitch := INF
	var max_pitch := -INF
	var min_gain := INF
	var max_gain := -INF
	for i in range(128):
		var mix := probe.impact_variation(1)
		bounded = bounded and mix.is_finite() and mix.x >= 0.95999 and mix.x <= 1.04001
		bounded = bounded and mix.y >= 0.95499 and mix.y <= 1.04501
		min_pitch = minf(min_pitch, mix.x)
		max_pitch = maxf(max_pitch, mix.x)
		min_gain = minf(min_gain, mix.y)
		max_gain = maxf(max_gain, mix.y)
	_expect(bounded and max_pitch - min_pitch > 0.04 and max_gain - min_gain > 0.04,
		"128 次独立微扰，音高 %.3f~%.3f 振幅 %.3f~%.3f" % [min_pitch, max_pitch, min_gain, max_gain])
	var progression := is_equal_approx(probe.combo_pitch(-5), 1.0) and is_equal_approx(probe.combo_pitch(999), 1.18)
	for step in range(1, 15):
		progression = progression and probe.combo_pitch(step + 1) > probe.combo_pitch(step)
	var extreme := probe.impact_variation(500, 999.0, 9.0)
	var invalid := probe.impact_variation(-1, NAN, INF)
	_expect(progression and extreme.x <= 1.80001 and invalid.is_finite() and invalid.x >= 0.5,
		"连击 1~15 段基准音高严格递增至 1.18，越界/NaN 不穿透")
	probe.note_melee_combo(99)
	var sounded := probe._play_sound("hit_light", 0.0, 0.0, 1.0)
	var first_pitch := probe._players[0].base_pitch if pool_size > 0 else 0.0
	_expect(sounded and first_pitch >= 1.13 and first_pitch <= 1.23 and probe._melee_step == 0,
		"实战零 jitter 调用消费一次真实连击数 (pitch=%.3f)" % first_pitch)
	probe.play_air_dash()
	probe.play_perfect_dodge()
	probe.play_launch()
	probe.play_low_hp_pulse()
	var generated := true
	for key: String in probe.ACCENT_LENGTHS:
		var wave := probe._streams.get(key) as AudioStreamWAV
		generated = generated and wave != null and absf(wave.get_length() - float(probe.ACCENT_LENGTHS[key])) < 0.001
		generated = generated and probe._last_sfx_ms.has(key)
	_expect(generated and probe.get_child_count() == pool_size + 2, "四条程序音效均进入原声道池，无临时播放器")

	probe.play_bgm("star_temple", 0.0)
	var dry_db := probe.bgm_player.volume_db
	probe.set_bgm_duck(true)
	_step_envelope(probe._duck, 0.12)
	var domain_db := probe._duck_factor
	probe.set_domain_mix(true)
	_step_envelope(probe._duck, 0.12)
	var cutin_db := probe._duck_factor
	probe.set_domain_mix(true, true)
	_step_envelope(probe._duck, 0.12)
	var clash_db := probe._duck_factor
	probe.play_ko_impact()
	_step_envelope(probe._duck, 0.10)
	var ko_db := probe._duck_factor
	_expect(domain_db < 0.0 and cutin_db < domain_db and clash_db < cutin_db and ko_db < clash_db
		and is_equal_approx(ko_db, -9.0) and is_equal_approx(probe.bgm_player.volume_db, dry_db + ko_db),
		"领域→切入→对顶→KO 同一包络不相加 (%.1f/%.1f/%.1f/%.1f dB)" % [domain_db, cutin_db, clash_db, ko_db])
	_step_envelope(probe._duck, 2.0)
	_expect(is_zero_approx(probe._duck_factor) and is_equal_approx(probe.bgm_player.volume_db, dry_db)
		and probe._duck == null, "缺失解除回调时 KO 压低仍自动回到原电平")
	probe.set_bgm_duck(false)
	probe.set_domain_mix(true, true)
	_step_envelope(probe._duck, 0.12)
	probe.set_domain_mix()
	_step_envelope(probe._duck, 0.16)
	var releasing := probe._duck_factor < 0.0 and probe._duck_factor > clash_db
	_step_envelope(probe._duck, 0.5)
	_expect(releasing and is_zero_approx(probe._duck_factor), "对顶提前取消平滑释放，音量无阶跃")
	probe.play_ko_impact()
	_step_envelope(probe._duck, 0.10)
	_step_envelope(probe._pitch_tween, 0.20)
	probe.play_bgm("star_temple", 0.0)
	var clean := is_zero_approx(probe._duck_factor) and probe._duck == null and probe._pitch_tween == null
	clean = clean and is_equal_approx(probe.bgm_player.pitch_scale, 1.0) and is_equal_approx(probe._outgoing.pitch_scale, 1.0)
	for voice in probe._players:
		clean = clean and is_equal_approx(voice.pitch_scale, voice.base_pitch)
	_expect(clean, "同舞台重开立即清除 KO 压低并恢复双 BGM 与每条音效基准音高")

	probe._stop_sfx()
	probe.play_projectile_clash()
	probe.play_ko_impact()
	probe.play_air_dash()
	var pending: Array[Tween] = [probe._duck, probe._pitch_tween, probe._clash_echo]
	var armed := true
	for tween in pending:
		armed = armed and tween != null and tween.is_running()
	remove_child(probe)
	var stopped := probe._released and probe._players.is_empty() and probe._streams.is_empty() and probe._tracks.is_empty()
	stopped = stopped and probe._duck == null and probe._pitch_tween == null and probe._clash_echo == null
	for tween in pending:
		stopped = stopped and tween != null and not tween.is_running()
	probe.free()
	for ref in weak_players:
		stopped = stopped and ref.get_ref() == null
	_expect(armed and stopped and AudioServer.bus_count == initial_buses and AudioServer.get_bus_index(mix_bus) == -1,
		"混音中退树终止压低、音高和回声 Tween，播放器弱引用清零，独立总线回收")

## 只检查实际挂载的源码，注释不计。无法证明上下界严格递增也视为失败。
func _ordered_edges(source: String) -> bool:
	if source.is_empty():
		return false
	var comments := RegEx.new()
	var names := RegEx.new()
	var calls := RegEx.new()
	if comments.compile(r"(?s)/\*.*?\*/|//[^\n]*") != OK or names.compile(r"\bsmoothstep\s*\(") != OK \
			or calls.compile(r"\bsmoothstep\s*\(\s*([^,()]+),\s*([^,()]+),") != OK:
		return false
	var code := comments.sub(source, "", true)
	var found := calls.search_all(code)
	if found.size() != names.search_all(code).size():
		return false
	for call_match in found:
		var lo := call_match.get_string(1).strip_edges()
		var hi := call_match.get_string(2).strip_edges()
		if not lo.is_valid_float() or not hi.is_valid_float() or not (lo.to_float() < hi.to_float()):
			return false
	return true

func _check_pulses(arena: ArenaMain) -> void:
	var fx := arena.screen_fx
	var hud := arena.hud
	var checked := 0
	for key: String in fx.EFFECT_ORDER:
		var mat := fx._mats.get(key) as ShaderMaterial
		if mat != null and mat.shader != null and _ordered_edges(mat.shader.code):
			checked += 1
	_expect(checked == fx.EFFECT_ORDER.size() and checked >= 5 and _ordered_edges(hud.fx_mat.shader.code)
		and not _ordered_edges("smoothstep(%s, %s, x)" % ["2.0", "1.0"]),
		"实际加载 %d 个屏效与 HUD shader，smoothstep 严格递增且检测器能拒绝倒序" % checked)
	fx.clear_all()
	var old_probe := fx.low_perf_probe
	fx.low_perf_probe = func() -> bool: return true
	fx.trigger_speed_lines(Vector2(NAN, INF), 20.0, 0.18, 999.0)
	fx.trigger_domain_clash(-88.0, INF, 0.32)
	fx.trigger_shockwave(Vector2(-10.0, 4.0), NAN, -1.0, INF)
	fx.trigger_radial_blur(Vector2(INF, 0.2), 99.0, -5.0)
	fx.trigger_glitch(NAN, INF)
	fx._process(NAN)
	fx._process(-0.20)
	var kick: Dictionary = fx._pulses.get("chromatic", {})
	var clash: Dictionary = fx._pulses.get("clash", {})
	var wave: Dictionary = fx._pulses.get("shockwave", {})
	var safe := fx.get_active_effects().size() == 5 and not fx.visible and fx.is_processing()
	safe = safe and kick.center == Vector2(0.5, 0.5) and float(kick.peak) == 16.0 and float(kick.lines) == 1.0
	safe = safe and float(clash.balance) == -1.0 and is_finite(float(clash.peak)) and float(wave.width) >= 0.02
	_expect(safe and is_zero_approx(float(kick.t)), "无头/低配 5 路脉冲只计时，异常 UV、时长、宽度、强度均有界")
	fx._process(0.09)
	var phase := float(clash.get("phase", 0.0))
	fx.trigger_domain_clash(0.35)
	_expect(phase > 0.0 and is_equal_approx(float(clash.get("phase", 0.0)), phase)
		and is_equal_approx(float(clash.get("balance", 0.0)), 0.35), "刷新对顶占比不重置边缘流光相位")
	for i in range(10):
		fx._process(0.25)
	_expect(fx.get_active_effects().is_empty() and not fx.visible and not fx.is_processing(),
		"全部脉冲自然归零并停帧")
	fx.low_perf_probe = old_probe
	hud.set_screen_fx("ult_flash", 0.55)
	hud._update_screen_fx(0.1)
	var flash := hud.fx_rect.visible and hud.fx_intensity > 0.0 and hud.fx_intensity < 1.0
	hud._update_screen_fx(0.11)
	_expect(flash and not hud.fx_rect.visible and hud.fx_mode == 0, "HUD 技能闪光 0.2 秒后隐藏")
	var alpha_lo := HudFx.urgency_alpha(1.0, 0.0)
	var alpha_hi := HudFx.urgency_alpha(1.0, 0.66)
	_expect(alpha_hi > alpha_lo and alpha_hi <= 0.21 and alpha_lo > 0.0
		and is_zero_approx(HudFx.urgency_alpha(NAN, INF)) and is_zero_approx(HudFx.urgency_alpha(0.0)),
		"低血量暗角周期呼吸，透明度有限且退出归零")
	var hits: Array[Dictionary] = [{"remaining": 0.20}, {"remaining": NAN}]
	HudFx.update_edges(hud._edges, hits, NAN, false, false)
	var valid_hit := hud._edges.visible and hits.size() == 1 and is_equal_approx(float(hits[0].remaining), 0.20)
	HudFx.update_edges(hud._edges, hits, 0.22, false, false)
	var expired := hits.is_empty() and not hud._edges.visible
	hits.append({"remaining": 0.2})
	HudFx.update_edges(hud._edges, hits, 0.0, true, true)
	_expect(valid_hit and expired and hits.is_empty() and not hud._edges.visible,
		"方向脉冲剔除 NaN、正常衰减，结算即清空边缘")

func _run() -> void:
	await get_tree().process_frame
	var orig_touch_mode: int = int(GameState.touch_control_mode)

	# 1. MainMenu 跨分辨率（首页 / 选人 / 联机）核心容器零越界
	var mm_ps := load("res://scenes/MainMenu.tscn") as PackedScene
	var menu := mm_ps.instantiate() as MainMenu
	add_child(menu)
	await get_tree().process_frame
	for sz in RESOLUTIONS:
		await _set_res(sz)
		var vp := Vector2(sz)
		for page_name in ["home", "roster", "lan"]:
			menu.show_page(page_name)
			await get_tree().process_frame
			var panel: Control = null
			if page_name == "home":
				panel = menu.get("page_home") as Control
			elif page_name == "roster":
				panel = menu.get("page_roster") as Control
			else:
				panel = menu.get("page_lan") as Control
			var ok_vis := panel != null and panel.visible
			var ok_bounds := ok_vis and _rect_inside_vp(panel.get_global_rect(), vp, 8.0)
			_expect(ok_bounds, "MainMenu[%s] @ %dx%d 面板在视口内 (rect=%s)" % [page_name, sz.x, sz.y, panel.get_global_rect() if panel else Rect2()])
		if sz.y == 720:
			menu.show_page("home")
			menu._open_history()
			await get_tree().process_frame
			await get_tree().process_frame
			var history_ok := _modal_fits(menu.history_overlay, vp)
			if menu.history_overlay != null:
				menu._close_history()
			await get_tree().process_frame
			_expect(history_ok and menu.history_overlay == null,
				"HistoryOverlay @ %dx%d 卡片四边至少留 4px 且正常关闭" % [sz.x, sz.y])

			menu._toggle_guide()
			await get_tree().process_frame
			await get_tree().process_frame
			var guide_ok := _modal_fits(menu.guide_overlay, vp)
			menu._toggle_guide()
			_expect(guide_ok and not menu.guide_overlay.visible,
				"GuideOverlay @ %dx%d 卡片四边至少留 4px 且正常关闭" % [sz.x, sz.y])
	await _set_res(Vector2i(1600, 720))
	menu.show_page("home")
	_check_stage_drag(menu, 1120.0, true)
	_check_stage_drag(menu, 240.0, false)

	# show_page 不开动画，显式启动两个 Tween，保留引用验证 kill 生效。
	menu._tint_showcase(Color.WHITE)
	menu._switch_page(MainMenu.Page.ROSTER)
	var accent := menu.accent_tween
	var panel_tween := menu.active_panel_tween
	var armed := accent != null and accent.is_running() and panel_tween != null and panel_tween.is_running() \
		and NetworkManager.rooms_updated.is_connected(menu._on_rooms_updated)
	remove_child(menu)
	_expect(armed and not accent.is_running() and not panel_tween.is_running()
		and menu.accent_tween == null and menu.active_panel_tween == null
		and not NetworkManager.rooms_updated.is_connected(menu._on_rooms_updated),
		"MainMenu 移出场景树后两个 Tween 均已停止并置空，rooms_updated 已断开")
	accent = null
	panel_tween = null
	menu.free()
	await get_tree().process_frame

	# 2. SettingsPanel 与 KeybindPanel 跨分辨率居中零溢出
	var sp := SettingsPanel.new()
	add_child(sp)
	var kp := KeybindPanel.new()
	add_child(kp)
	await get_tree().process_frame
	for sz in RESOLUTIONS:
		await _set_res(sz)
		var vp := Vector2(sz)
		sp.open_panel()
		await get_tree().process_frame
		var scard := sp.find_child("SettingsCard", true, false) as Control
		_expect(scard != null and scard.size.y <= 645.0 and _rect_inside_vp(scard.get_global_rect(), vp, 6.0),
			"SettingsPanel @ %dx%d 高度<=645 且居中零溢出 (h=%.0f)" % [sz.x, sz.y, scard.size.y if scard else -1.0])
		sp.close_panel()

		kp.open_panel()
		await get_tree().process_frame
		var kcard := kp.get("_card_panel") as Control
		_expect(kcard != null and _rect_inside_vp(kcard.get_global_rect(), vp, 6.0),
			"KeybindPanel @ %dx%d 居中零溢出 (size=%s)" % [sz.x, sz.y, kcard.size if kcard else Vector2.ZERO])
		kp.close_panel()
	sp.queue_free()
	kp.queue_free()
	await get_tree().process_frame

	# 3. DomainCutin 20:9 超宽全面屏 + 模拟手机刘海 SafeArea 校验
	var dc := DomainCutin.new()
	add_child(dc)
	await _set_res(Vector2i(1600, 720))
	dc.debug_safe_insets = Vector4(52.0, 0.0, 52.0, 24.0)
	dc.try_play("whale")
	var elapsed := 0.0
	while elapsed < 0.32:
		await get_tree().process_frame
		elapsed += get_process_delta_time() / maxf(Engine.time_scale, 0.001)
	var wrap := dc.get("_banner_wrap") as Control
	var seal_ctrl := dc.get("_seal") as Control
	var vb := dc.get("_banner_vb") as Control
	_expect(dc.is_playing_cutin() and wrap != null and wrap.modulate.a >= 0.90,
		"DomainCutin @ 1600x720 0.32s 自然保持可见 (alpha=%.2f)" % (wrap.modulate.a if wrap else 0.0))
	_expect(seal_ctrl != null and seal_ctrl.global_position.x >= 50.0 and vb != null and vb.get_global_rect().end.x <= 1600.0 - 50.0,
		"DomainCutin @ 1600x720 SafeArea(52px) 篆印与文字严格落在安全区内")
	dc.stop_cutin()
	dc.queue_free()
	await get_tree().process_frame

	# 4. 真实 Arena HUD 在手机 20:9 (1600x720) 触控模式下：血条、雷达、摇杆、技能盘全在屏内且摇杆与雷达零重叠
	await _set_res(Vector2i(1600, 720))
	GameState.mode = GameState.GameMode.TRAINING
	GameState.match_format = GameState.MatchFormat.DUEL_1V1
	GameState.arena_scale_mode = GameState.ArenaScaleMode.GIANT
	GameState.selected_stage_id = "star_temple"
	var arena_ps := load("res://scenes/Arena.tscn") as PackedScene
	var arena := arena_ps.instantiate() as ArenaMain
	add_child(arena)
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	GameState.set_touch_control_mode(GameState.TouchControlMode.ALWAYS_ON)
	await get_tree().process_frame
	arena.hud.set_training_visible(false)
	arena.hud.update_minimap(53.0, arena.fighters, arena.p1, {"active": false}, [])
	await get_tree().process_frame

	var vp20 := Vector2(1600, 720)
	var hp1_r := arena.hud.p1_hp.get_global_rect()
	var hp2_r := arena.hud.p2_hp.get_global_rect()
	_expect(_rect_inside_vp(hp1_r, vp20) and _rect_inside_vp(hp2_r, vp20) and not hp1_r.intersects(hp2_r),
		"HUD 20:9 双斜切血条在视口内且互不重叠")

	var mtc: MobileTouchControls = arena.hud.get("touch_controls") as MobileTouchControls
	var mm: Control = arena.hud.get("_minimap") as Control
	var stick_c := mtc.get_stick_center() if mtc != null else Vector2.ZERO
	var stick_r := Rect2(stick_c - Vector2(68, 68), Vector2(136, 136))
	var mm_r := mm.get_global_rect() if mm != null else Rect2()
	_expect(mtc != null and mtc.visible and mm != null and mm.visible and not stick_r.intersects(mm_r),
		"HUD 20:9 手机触控模式：左摇杆与圆形雷达同时可见且零重叠")
	_expect(not arena.hud.settings_btn.text.contains("[Esc]"),
		"HUD 20:9 手机触控模式：右上设置按钮无 [Esc] PC 键帽穿帮")
	var mute_btn: Button = arena.hud._touch_mute_btn
	var mute_r := mute_btn.get_global_rect() if mute_btn != null else Rect2()
	_expect(mute_btn != null and mute_btn.is_visible_in_tree() and mute_r.has_area()
		and _rect_inside_vp(mute_r, vp20, 0.0) and not mute_r.intersects(hp2_r)
		and not mute_r.intersects(arena.hud.settings_btn.get_global_rect())
		and arena.hud._help_btn != null and not mute_r.intersects(arena.hud._help_btn.get_global_rect()),
		"HUD 1600x720 静音按钮完整可见，与 P2 血条、设置、帮助零重叠 (rect=%s)" % mute_r)

	# 同帧读取已布局的 HUD，避免下一帧训练场状态覆盖模拟对顶。
	arena.hud.update_domain_clash(true, "按量计费", "算力碾压", Color("#38B6FF"), Color("#2ED5A8"), 0.30, 3.4)
	var clash := arena.hud.domain_clash_bar
	var clash_r := clash.get_global_rect() if clash != null else Rect2()
	_expect(clash != null and clash.is_visible_in_tree() and clash_r.has_area() and clash_r.size.y == 42.0
		and _rect_inside_vp(clash_r, vp20, -1.0) and mm != null and mm.visible
		and not clash_r.intersects(hp1_r) and not clash_r.intersects(hp2_r) and not clash_r.intersects(mm_r),
		"DomainClashBar @ 1600x720 高 42px，屏内可见且与双血条、雷达零重叠 (rect=%s)" % clash_r)
	var shares := clash.get_share_percentages() if clash != null else Vector2i.ZERO
	_expect(shares == Vector2i(65, 35), "DomainClashBar balance=0.30 占比 65/35 (实际=%s)" % shares)
	arena.hud.update_domain_clash(false, "", "", Color.WHITE, Color.WHITE, 0.0, 0.0)

	await _check_camera_motion(arena)
	_check_switch_and_dash(arena)
	_check_pulses(arena)
	_check_combat_mix()

	# 5. Extra Round 2 聚焦回归：HUD 遮罩交错 / AudioManager KO 音高 / HUD 退树零泄漏清理。
	await _check_hud_mask_interleave(arena.hud)
	await _check_audio_ko_pitch()
	var camera_ref: WeakRef = weakref(arena.camera)
	var fx_ref: WeakRef = weakref(arena.screen_fx)
	await _check_hud_exit_cleanup(arena)

	arena.free()
	await get_tree().process_frame
	_expect(camera_ref.get_ref() == null and fx_ref.get_ref() == null, "场景释放后相机和屏效层弱引用清零")
	GameState.set_touch_control_mode(orig_touch_mode)
	GameState.arena_scale_mode = GameState.ArenaScaleMode.STANDARD

	print("RESPONSIVE_LAYOUT_QA=%s (checks=%d failures=%d)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	get_tree().quit(0 if failures == 0 else 1)
