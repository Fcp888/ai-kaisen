extends Node
## 布局回归的镜头、空闪、混音与屏效检查，与入口共用场景树和断言计数。

const Rig = preload("res://scripts/arena/main/ArenaCameraRig.gd")
const HudFx = preload("res://scripts/ui/hud/HudScreenEffects.gd")
const AudioProbe = preload("res://scripts/autoload/AudioManager.gd")

var checks: int = 0
var failures: int = 0

func _expect(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("[LAYOUT_QA] PASS  ", msg)
	else:
		failures += 1
		push_error("[LAYOUT_QA] FAIL  " + msg)
		print("[LAYOUT_QA] FAIL  ", msg)

func _check_camera_motion(arena: ArenaMain) -> void:
	var old_view: int = GameState.camera_view_mode
	var old_shake: bool = AudioManager.camera_shake_enabled
	var old_scale: float = Engine.time_scale
	var base: float = arena.base_fov
	GameState.camera_view_mode = GameState.CameraViewMode.THIRD_PERSON
	AudioManager.camera_shake_enabled = true
	arena._on_shake_changed(false)
	arena._update_camera(0.0, true)
	Rig.trigger_fov_impulse(arena, 999.0)
	var peak: float = arena.camera.fov
	Rig.trigger_fov_impulse(arena, NAN)
	Rig.advance_fov(arena, INF)
	Rig.advance_fov(arena, -1.0)
	_expect(is_equal_approx(peak, base + 2.0) and is_equal_approx(arena.camera.fov, peak),
		"FOV 拉远限幅 +2°，非有限输入及负时间不污染状态")
	var bounded: bool = true
	var last: float = peak
	for i: int in range(60):
		var fov: float = Rig.advance_fov(arena, 1.0 / 60.0)
		bounded = bounded and is_finite(fov) and fov >= base and fov <= last + 0.0001
		last = fov
	_expect(bounded and is_equal_approx(last, base), "空闪 FOV 60 帧内单调回正，无反向过冲")
	Rig.trigger_fov_impulse(arena, -999.0, NAN)
	Rig.trigger_fov_impulse(arena, -0.2)
	var close: float = arena.camera.fov
	var halfway: float = Rig.advance_fov(arena, 0.10)
	_expect(is_equal_approx(close, base - 6.0) and halfway > close and halfway < base
		and is_equal_approx(Rig.advance_fov(arena, 1.0), base), "推近限幅 -6°，弱击不覆盖，跳帧后复位")
	arena.trigger_fov_punch(-5.5)
	arena._fov_release_at = Time.get_ticks_msec() + 1100
	var ko: float = Rig.advance_fov(arena, 0.2)
	arena._fov_release_at = Time.get_ticks_msec() - 1500
	_expect(is_equal_approx(ko, base - 5.5) and is_equal_approx(Rig.advance_fov(arena), base),
		"沿用 KO 定格时间戳，回弹不重复叠加旧 FOV")
	arena._on_shake_changed(false)
	AudioManager.camera_shake_enabled = false
	Rig.trigger_fov_impulse(arena)
	_expect(is_equal_approx(arena.camera.fov, base), "关闭镜头震动后不残留视角脉冲")
	AudioManager.camera_shake_enabled = true

	# 独立高空掩体避免依赖当前舞台布局。让物理服务器接收一次真实形状更新。
	var pivot: Vector3 = Vector3(0.0, 70.0, 0.0)
	var endpoint: Vector3 = pivot + Vector3.BACK * 9.0
	var wall: StaticBody3D = StaticBody3D.new()
	var col: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(4.0, 5.0, 0.8)
	col.shape = box
	wall.add_child(col)
	wall.collision_layer = ArenaMain.CombatIds.LAYER_WORLD
	wall.collision_mask = 0
	wall.position = pivot + Vector3.BACK * 4.0
	add_child(wall)
	await get_tree().physics_frame
	await get_tree().process_frame
	var dt: float = 1.0 / 60.0
	var blocked: Vector3 = Rig.resolve_obstruction(arena, pivot, endpoint, dt, true)
	var distance: float = pivot.distance_to(blocked)
	var corner: Vector3 = Rig.clear_path(arena, pivot + Vector3.RIGHT * 2.05, endpoint + Vector3.RIGHT * 2.05)
	_expect(blocked.is_finite() and distance > 2.8 and distance < 3.55 and corner.z < 3.6,
		"真实墙面及中心射线擦过的棱角均由球扫拦下 (臂长 %.3fm)" % distance)
	for i: int in range(12):
		Rig.resolve_obstruction(arena, pivot, endpoint, dt)
	_expect(is_equal_approx(arena._camera_recovery, Rig.ARM_HOLD), "持续贴墙时不提前消耗离墙滞回")
	var clear_end: Vector3 = pivot + Vector3.RIGHT * 9.0
	var smooth: bool = true
	for frame: int in range(110):
		var point: Vector3 = Rig.resolve_obstruction(arena, pivot, clear_end, dt)
		var next: float = pivot.distance_to(point)
		smooth = smooth and point.is_finite() and next >= distance - 0.0001 and next <= 9.001
		smooth = smooth and next - distance < 0.6
		if frame < 4:
			smooth = smooth and is_equal_approx(next, distance)
		distance = next
	_expect(smooth and is_equal_approx(distance, 9.0) and float(Rig.get_camera_feedback(arena).arm_limit) < 0.0,
		"侧移离墙保持 75ms 后单调拉回，无越界、无残留限臂")
	var pulled: Vector3 = Rig.resolve_obstruction(arena, pivot, endpoint, dt)
	var invalid: Vector3 = Rig.resolve_obstruction(arena, pivot, Vector3(NAN, 1.0, 2.0), NAN)
	_expect(pulled.is_equal_approx(blocked) and invalid.is_finite(), "再入墙角当帧收臂，异常终点安全回退")
	var probe_before: Transform3D = arena._camera_probe.transform
	var fp: Vector3 = Rig.resolve_obstruction(arena, pivot, endpoint, dt, false, true)
	GameState.camera_view_mode = GameState.CameraViewMode.FIRST_PERSON
	arena._update_camera(dt)
	Rig.trigger_fov_impulse(arena, 2.0)
	var status: Dictionary = Rig.get_camera_feedback(arena)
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
	var motion: Rig.Motion = Rig.Motion.new()
	var yaw: float = Rig._slew_yaw(motion, 0.0, 0.0, 1, true, 0.0, true)
	var target: float = PI - 0.005
	var dt: float = 1.0 / 60.0
	var smooth: bool = true
	for i: int in range(48):
		var prev: float = yaw
		# 目标刚好跨越背后分界时仍沿起始方向转完，不来回摆动。
		yaw = Rig._slew_yaw(motion, yaw, target if i == 0 else -target, 2, true, dt, false)
		var step: float = angle_difference(prev, yaw)
		smooth = smooth and is_finite(yaw) and step >= -0.0001 and step <= 8.5 * dt + 0.0001
		if i == 0:
			smooth = smooth and step < 0.06
	_expect(smooth and absf(angle_difference(yaw, -target)) < 0.01, "4P 背后换锁平滑起步，跨 ±π 不反转或跳切")
	var free: float = Rig._slew_yaw(motion, yaw, yaw - 1.0, 0, true, dt, false)
	_expect(is_equal_approx(angle_difference(yaw, free), -16.0 * dt), "解锁后自由视角不受换人限速影响")

	var me: FighterController = arena.get_local_fighter()
	var old_match: String = arena.match_state
	var old_state: String = me.state_name
	var old_takeoff: float = me.takeoff_timer
	var old_shake: bool = AudioManager.camera_shake_enabled
	var fx: ScreenFxLayer = arena.screen_fx
	AudioManager.camera_shake_enabled = true
	arena.match_state = "fighting"
	fx.clear_all()
	me.state_name = "dodge"
	me.air_charges_changed.emit(1, 2, 1, 1)
	var ground_clear: bool = fx.get_active_effects().is_empty()
	me.air_charges_changed.emit(1, 2, 0, 1)
	var burst: bool = "chromatic" in fx.get_active_effects() and arena.camera.fov > arena.base_fov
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
	var initial_buses: int = AudioServer.bus_count
	var probe: AudioProbe = AudioProbe.new()
	probe.master_volume = 0.01
	probe.sfx_volume_db = -30.0
	probe.bgm_volume_db = -75.0
	add_child(probe)
	var mix_bus: StringName = probe._mix_bus
	var pool_size: int = probe._players.size()
	var weak_players: Array[WeakRef] = []
	for player: Node in probe.get_children():
		if player is AudioStreamPlayer:
			weak_players.append(weakref(player))
	_expect(AudioServer.get_bus_index(mix_bus) > 0 and weak_players.size() == pool_size + 2,
		"独立混音总线和固定池已建立 (%d SFX + 双 BGM)" % pool_size)
	probe._pitch_rng.seed = 731
	var bounded: bool = true
	var min_pitch: float = INF
	var max_pitch: float = -INF
	var min_gain: float = INF
	var max_gain: float = -INF
	for i: int in range(128):
		var mix: Vector2 = probe.impact_variation(1)
		bounded = bounded and mix.is_finite() and mix.x >= 0.95999 and mix.x <= 1.04001
		bounded = bounded and mix.y >= 0.95499 and mix.y <= 1.04501
		min_pitch = minf(min_pitch, mix.x)
		max_pitch = maxf(max_pitch, mix.x)
		min_gain = minf(min_gain, mix.y)
		max_gain = maxf(max_gain, mix.y)
	_expect(bounded and max_pitch - min_pitch > 0.04 and max_gain - min_gain > 0.04,
		"128 次独立微扰，音高 %.3f~%.3f 振幅 %.3f~%.3f" % [min_pitch, max_pitch, min_gain, max_gain])
	var progression: bool = is_equal_approx(probe.combo_pitch(-5), 1.0) and is_equal_approx(probe.combo_pitch(999), 1.18)
	for step: int in range(1, 15):
		progression = progression and probe.combo_pitch(step + 1) > probe.combo_pitch(step)
	var extreme: Vector2 = probe.impact_variation(500, 999.0, 9.0)
	var invalid: Vector2 = probe.impact_variation(-1, NAN, INF)
	_expect(progression and extreme.x <= 1.80001 and invalid.is_finite() and invalid.x >= 0.5,
		"连击 1~15 段基准音高严格递增至 1.18，越界/NaN 不穿透")
	probe.note_melee_combo(99)
	var sounded: bool = probe._play_sound("hit_light", 0.0, 0.0, 1.0)
	var first_pitch: float = probe._players[0].base_pitch if pool_size > 0 else 0.0
	_expect(sounded and first_pitch >= 1.13 and first_pitch <= 1.23 and probe._melee_step == 0,
		"实战零 jitter 调用消费一次真实连击数 (pitch=%.3f)" % first_pitch)
	probe.play_air_dash()
	probe.play_perfect_dodge()
	probe.play_launch()
	probe.play_low_hp_pulse()
	var generated: bool = true
	for key: String in probe.ACCENT_LENGTHS:
		var wave: AudioStreamWAV = probe._streams.get(key) as AudioStreamWAV
		generated = generated and wave != null and absf(wave.get_length() - float(probe.ACCENT_LENGTHS[key])) < 0.001
		generated = generated and probe._last_sfx_ms.has(key)
	_expect(generated and probe.get_child_count() == pool_size + 2, "四条程序音效均进入原声道池，无临时播放器")

	probe.play_bgm("star_temple", 0.0)
	var dry_db: float = probe.bgm_player.volume_db
	probe.set_bgm_duck(true)
	_step_envelope(probe._duck, 0.12)
	var domain_db: float = probe._duck_factor
	probe.set_domain_mix(true)
	_step_envelope(probe._duck, 0.12)
	var cutin_db: float = probe._duck_factor
	probe.set_domain_mix(true, true)
	_step_envelope(probe._duck, 0.12)
	var clash_db: float = probe._duck_factor
	probe.play_ko_impact()
	_step_envelope(probe._duck, 0.10)
	var ko_db: float = probe._duck_factor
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
	var releasing: bool = probe._duck_factor < 0.0 and probe._duck_factor > clash_db
	_step_envelope(probe._duck, 0.5)
	_expect(releasing and is_zero_approx(probe._duck_factor), "对顶提前取消平滑释放，音量无阶跃")
	probe.play_ko_impact()
	_step_envelope(probe._duck, 0.10)
	_step_envelope(probe._pitch_tween, 0.20)
	probe.play_bgm("star_temple", 0.0)
	var clean: bool = is_zero_approx(probe._duck_factor) and probe._duck == null and probe._pitch_tween == null
	clean = clean and is_equal_approx(probe.bgm_player.pitch_scale, 1.0) and is_equal_approx(probe._outgoing.pitch_scale, 1.0)
	for voice: AudioProbe.SfxVoice in probe._players:
		clean = clean and is_equal_approx(voice.pitch_scale, voice.base_pitch)
	_expect(clean, "同舞台重开立即清除 KO 压低并恢复双 BGM 与每条音效基准音高")

	probe._stop_sfx()
	probe.play_projectile_clash()
	probe.play_ko_impact()
	probe.play_air_dash()
	var pending: Array[Tween] = [probe._duck, probe._pitch_tween, probe._clash_echo]
	var armed: bool = true
	for tween: Tween in pending:
		armed = armed and tween != null and tween.is_running()
	remove_child(probe)
	var stopped: bool = probe._released and probe._players.is_empty() and probe._streams.is_empty() and probe._tracks.is_empty()
	stopped = stopped and probe._duck == null and probe._pitch_tween == null and probe._clash_echo == null
	for tween: Tween in pending:
		stopped = stopped and tween != null and not tween.is_running()
	probe.free()
	for ref: WeakRef in weak_players:
		stopped = stopped and ref.get_ref() == null
	_expect(armed and stopped and AudioServer.bus_count == initial_buses and AudioServer.get_bus_index(mix_bus) == -1,
		"混音中退树终止压低、音高和回声 Tween，播放器弱引用清零，独立总线回收")

## 只检查实际挂载的源码，注释不计。无法证明上下界严格递增也视为失败。
func _ordered_edges(source: String) -> bool:
	if source.is_empty():
		return false
	var comments: RegEx = RegEx.new()
	var names: RegEx = RegEx.new()
	var calls: RegEx = RegEx.new()
	if comments.compile(r"(?s)/\*.*?\*/|//[^\n]*") != OK or names.compile(r"\bsmoothstep\s*\(") != OK \
			or calls.compile(r"\bsmoothstep\s*\(\s*([^,()]+),\s*([^,()]+),") != OK:
		return false
	var code: String = comments.sub(source, "", true)
	var found: Array[RegExMatch] = calls.search_all(code)
	if found.size() != names.search_all(code).size():
		return false
	for call_match: RegExMatch in found:
		var lo: String = call_match.get_string(1).strip_edges()
		var hi: String = call_match.get_string(2).strip_edges()
		if not lo.is_valid_float() or not hi.is_valid_float() or not (lo.to_float() < hi.to_float()):
			return false
	return true

func _check_pulses(arena: ArenaMain) -> void:
	var fx: ScreenFxLayer = arena.screen_fx
	var hud: HUD = arena.hud
	var checked: int = 0
	for key: String in fx.EFFECT_ORDER:
		var mat: ShaderMaterial = fx._mats.get(key) as ShaderMaterial
		if mat != null and mat.shader != null and _ordered_edges(mat.shader.code):
			checked += 1
	_expect(checked == fx.EFFECT_ORDER.size() and checked >= 5 and _ordered_edges(hud.fx_mat.shader.code)
		and not _ordered_edges("smoothstep(%s, %s, x)" % ["2.0", "1.0"]),
		"实际加载 %d 个屏效与 HUD shader，smoothstep 严格递增且检测器能拒绝倒序" % checked)
	fx.clear_all()
	var old_probe: Callable = fx.low_perf_probe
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
	var safe: bool = fx.get_active_effects().size() == 5 and not fx.visible and fx.is_processing()
	safe = safe and kick.center == Vector2(0.5, 0.5) and float(kick.peak) == 16.0 and float(kick.lines) == 1.0
	safe = safe and float(clash.balance) == -1.0 and is_finite(float(clash.peak)) and float(wave.width) >= 0.02
	_expect(safe and is_zero_approx(float(kick.t)), "无头/低配 5 路脉冲只计时，异常 UV、时长、宽度、强度均有界")
	fx._process(0.09)
	var phase: float = float(clash.get("phase", 0.0))
	fx.trigger_domain_clash(0.35)
	_expect(phase > 0.0 and is_equal_approx(float(clash.get("phase", 0.0)), phase)
		and is_equal_approx(float(clash.get("balance", 0.0)), 0.35), "刷新对顶占比不重置边缘流光相位")
	for i: int in range(10):
		fx._process(0.25)
	_expect(fx.get_active_effects().is_empty() and not fx.visible and not fx.is_processing(),
		"全部脉冲自然归零并停帧")
	fx.low_perf_probe = old_probe
	hud.set_screen_fx("ult_flash", 0.55)
	hud._update_screen_fx(0.1)
	var flash: bool = hud.fx_rect.visible and hud.fx_intensity > 0.0 and hud.fx_intensity < 1.0
	hud._update_screen_fx(0.11)
	_expect(flash and not hud.fx_rect.visible and hud.fx_mode == 0, "HUD 技能闪光 0.2 秒后隐藏")
	var alpha_lo: float = HudFx.urgency_alpha(1.0, 0.0)
	var alpha_hi: float = HudFx.urgency_alpha(1.0, 0.66)
	_expect(alpha_hi > alpha_lo and alpha_hi <= 0.21 and alpha_lo > 0.0
		and is_zero_approx(HudFx.urgency_alpha(NAN, INF)) and is_zero_approx(HudFx.urgency_alpha(0.0)),
		"低血量暗角周期呼吸，透明度有限且退出归零")
	var hits: Array[Dictionary] = [{"remaining": 0.20}, {"remaining": NAN}]
	HudFx.update_edges(hud._edges, hits, NAN, false, false)
	var valid_hit: bool = hud._edges.visible and hits.size() == 1 and is_equal_approx(float(hits[0].remaining), 0.20)
	HudFx.update_edges(hud._edges, hits, 0.22, false, false)
	var expired: bool = hits.is_empty() and not hud._edges.visible
	hits.append({"remaining": 0.2})
	HudFx.update_edges(hud._edges, hits, 0.0, true, true)
	_expect(valid_hit and expired and hits.is_empty() and not hud._edges.visible,
		"方向脉冲剔除 NaN、正常衰减，结算即清空边缘")
