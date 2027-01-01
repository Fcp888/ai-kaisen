extends RefCounted
## 程序化短音效 PCM 合成、战斗/UI 音效触发与 4P 声道池限流调度模块。

const AudioCharSignature = preload("res://scripts/autoload/audio/AudioCharSignature.gd")

const PRIORITY_AMBIENT: int = 0
const PRIORITY_NORMAL: int = 1
const PRIORITY_SPECIAL: int = 2
const PRIORITY_CRITICAL: int = 3

const MIN_PITCH: float = 0.50
const MAX_PITCH: float = 1.80
const IMPACT_WINDOW_MS: int = 650
const IMPACT_SET: Dictionary = {
	"hit_light": true,
	"hit_heavy": true,
	"impact_whale": true,
	"impact_fengjin": true,
	"impact_domain": true,
}
const ACCENT_COOLDOWNS: Dictionary = {
	"air_dash": 85,
	"perfect_chime": 100,
	"launch_sweep": 90,
	"low_pulse": 720,
}

static var _accent_cache: Dictionary = {}


static func load_sfx_streams(sfx_list: Array, accent_lengths: Dictionary, streams: Dictionary) -> void:
	for sfx_item: Variant in sfx_list:
		var sfx: String = str(sfx_item)
		if streams.get(sfx) is AudioStreamWAV:
			continue
		var path: String = "res://assets/audio/%s.wav" % sfx
		if ResourceLoader.exists(path):
			var sound: AudioStreamWAV = load(path) as AudioStreamWAV
			if sound != null and sound.get_length() > 0.0:
				streams[sfx] = sound
	for key: String in accent_lengths:
		streams[key] = make_accent(key, float(accent_lengths[key]))


# 仅在首次请求时生成并缓存短单声道 PCM（去 DC 偏移 + 软限幅防削波 + 边缘归零防爆音）。
static func make_accent(key: String, seconds: float) -> AudioStreamWAV:
	const RATE: int = 22050
	const PEAK_CEILING: float = 0.92
	const SOFT_KNEE: float = 0.85
	var safe_seconds: float = clampf(seconds, 0.02, 2.0) if is_finite(seconds) else 0.15
	var cache_key: String = "%s_%d" % [key, roundi(safe_seconds * 1000.0)]
	var cached: AudioStreamWAV = _accent_cache.get(cache_key) as AudioStreamWAV
	if cached != null:
		return cached
	var frames: int = maxi(1, roundi(safe_seconds * RATE))
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(frames)
	var noise: RandomNumberGenerator = RandomNumberGenerator.new()
	noise.seed = 731
	var low: float = 0.0
	var air: float = 0.0
	var dc_sum: float = 0.0
	for i: int in range(frames):
		var t: float = float(i) / float(RATE)
		var u: float = t / safe_seconds
		var sample: float = 0.0
		match key:
			"air_dash":
				# 两级低通之差形成上扫的带通气流。
				var white: float = noise.randf_range(-1.0, 1.0)
				air = lerpf(air, white, 0.24 + 0.67 * u)
				low = lerpf(low, air, 0.04 + 0.22 * u)
				sample = (air - low) * sin(PI * u)
			"perfect_chime":
				sample = (0.60 * sin(TAU * 1520.0 * t) + 0.22 * sin(TAU * 3260.0 * t)) * exp(-15.0 * t)
			"launch_sweep":
				sample = sin(TAU * (145.0 * t + 1480.0 * t * t)) * sin(PI * u) * (1.0 - 0.45 * u)
			"low_pulse":
				# 轻重双拍，保留少量谐波，在小扬声器上也听得见。
				var beat: float = t if t < 0.16 else t - 0.16
				var phase: float = TAU * (96.0 * beat - 90.0 * beat * beat)
				var env: float = smoothstep(0.0, 0.009, beat) * (1.0 - smoothstep(0.024, 0.155, beat))
				sample = (sin(phase) + 0.18 * sin(phase * 2.0)) * env * (0.78 if t < 0.16 else 0.46)
		sample *= smoothstep(0.0, 0.004, t) * (1.0 - smoothstep(0.86, 1.0, u))
		samples[i] = sample
		dc_sum += sample
	var dc_offset: float = dc_sum / float(frames)
	var peak: float = 0.0
	for i: int in range(frames):
		var t: float = float(i) / float(RATE)
		var u: float = t / safe_seconds
		var edge_zero: float = smoothstep(0.0, 0.002, t) * (1.0 - smoothstep(0.985, 1.0, u))
		var centered: float = (samples[i] - dc_offset) * edge_zero
		samples[i] = centered
		var mag: float = absf(centered)
		if mag > peak:
			peak = mag
	var gain: float = PEAK_CEILING / peak if peak > PEAK_CEILING else 1.0
	var pcm: PackedByteArray = PackedByteArray()
	pcm.resize(frames * 2)
	for i: int in range(frames):
		var v: float = samples[i] * gain
		var av: float = absf(v)
		if av > SOFT_KNEE:
			var span: float = PEAK_CEILING - SOFT_KNEE
			v = signf(v) * (SOFT_KNEE + span * tanh((av - SOFT_KNEE) / span))
		pcm.encode_s16(i * 2, roundi(clampf(v, -0.95, 0.95) * 30000.0))
	var wave: AudioStreamWAV = AudioStreamWAV.new()
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	wave.mix_rate = RATE
	wave.stereo = false
	wave.data = pcm
	_accent_cache[cache_key] = wave
	return wave


static func sfx_priority(sfx: String) -> int:
	if sfx.begins_with("sig_"):
		return PRIORITY_CRITICAL if sfx.ends_with("_domain") else PRIORITY_SPECIAL
	match sfx:
		"ko", "skill_domain", "impact_domain", "ui_click":
			return PRIORITY_CRITICAL
		"skill_supernova", "skill_whale", "skill_fengjin", "impact_whale", "impact_fengjin", "pickup_orb", "perfect_chime":
			return PRIORITY_SPECIAL
		"whoosh_light", "whoosh_heavy", "climb_step", "mantle", "jump_pad", "low_pulse", "air_dash", "launch_sweep":
			return PRIORITY_AMBIENT
	return PRIORITY_NORMAL


static func acquire_voice(am: Node, sfx: String) -> AudioStreamPlayer:
	var rank: int = sfx_priority(sfx)
	var target: AudioStreamPlayer = null
	var weakest: AudioStreamPlayer = null
	var oldest_same: AudioStreamPlayer = null
	var same_count: int = 0
	var busy: int = 0
	for voice: AudioStreamPlayer in am._players:
		if not is_instance_valid(voice) or voice.is_queued_for_deletion():
			continue
		# 暂停中的播放也占声道，不能被菜单点击当成空位。
		if not voice.has_stream_playback():
			if target == null:
				target = voice
			continue
		busy += 1
		if str(voice.sfx_id) == sfx:
			same_count += 1
			if oldest_same == null or int(voice.play_order) < int(oldest_same.play_order):
				oldest_same = voice
		if weakest == null or int(voice.rank) < int(weakest.rank) or (
				int(voice.rank) == int(weakest.rank) and int(voice.play_order) < int(weakest.play_order)):
			weakest = voice
	# 同一采样最多保留两条尾音。第三次重触发复用最旧的一条，不吞掉新的起音。
	if same_count >= 2:
		target = oldest_same
	elif target == null and weakest != null and (
			rank > int(weakest.rank) or (rank == int(weakest.rank) and rank >= PRIORITY_NORMAL)):
		target = weakest
	if target == null:
		return null
	target.stop()
	am._play_order = int(am._play_order) + 1
	target.play_order = int(am._play_order)
	target.sfx_id = sfx
	target.rank = rank
	target.volume_db = -4.0 if same_count > 0 else 0.0
	if rank < PRIORITY_CRITICAL:
		target.volume_db -= clampi(busy - 3, 0, 5) * 0.8
	return target


static func combo_pitch(combo_count: int = 1) -> float:
	var step: int = clampi(combo_count, 1, 15)
	return lerpf(1.0, 1.18, float(step - 1) / 14.0)


## x 为基准音高，y 为线性振幅倍率。只用独立随机源，振幅在转为 dB 前扰动。
static func impact_variation(
		pitch_rng: RandomNumberGenerator,
		combo_count: int = 1,
		pitch: float = 1.0,
		spread: float = 0.04) -> Vector2:
	var base: float = clampf(pitch, MIN_PITCH, MAX_PITCH) if is_finite(pitch) else 1.0
	var jitter: float = clampf(spread, 0.03, 0.06) if is_finite(spread) else 0.04
	var adjusted: float = base * combo_pitch(combo_count) * (1.0 + pitch_rng.randf_range(-jitter, jitter))
	return Vector2(clampf(adjusted, MIN_PITCH, MAX_PITCH), pitch_rng.randf_range(0.955, 1.045))


static func play_sound(am: Node, sfx: String, volume_db: float, pitch_jitter: float, pitch: float) -> bool:
	if not IMPACT_SET.has(sfx):
		return play_voice(am, sfx, volume_db, pitch_jitter, pitch)
	var now: int = Time.get_ticks_msec()
	var step: int = 1
	# 技能和客机命中没有 combo_changed。按同类采样的实际起音计数，不把被限流的多段击算进去。
	var melee: bool = sfx == "hit_light" or sfx == "hit_heavy"
	var counted: bool = melee and int(am._melee_step) > 0 and int(am._melee_frame) == Engine.get_process_frames()
	var impact_runs: Dictionary = am._impact_runs
	if counted:
		step = int(am._melee_step)
		am._melee_step = 0
	elif impact_runs.has(sfx):
		var run: Dictionary = impact_runs[sfx]
		if now - int(run["at"]) <= IMPACT_WINDOW_MS:
			step = mini(int(run["step"]) + 1, 15)
	var mix: Vector2 = impact_variation(am._pitch_rng, step, pitch, pitch_jitter if pitch_jitter > 0.0 else 0.035)
	if not play_voice(am, sfx, volume_db + linear_to_db(mix.y), 0.0, mix.x):
		return false
	if not counted:
		if impact_runs.has(sfx):
			var existing: Dictionary = impact_runs[sfx]
			existing["at"] = now
			existing["step"] = step
		else:
			impact_runs[sfx] = {"at": now, "step": step}
	return true


static func play_voice(am: Node, sfx: String, volume_db: float, pitch_jitter: float, pitch: float) -> bool:
	if bool(am._released) or bool(am.sfx_muted) or bool(am._app_paused) or bool(am._unfocused) \
			or not am.is_inside_tree() or am.is_queued_for_deletion():
		return false
	var is_ui_sfx: bool = sfx == "ui_click" or sfx.ends_with("_select")
	if not is_ui_sfx and not am.can_process():
		return false
	var sound: AudioStream = am._streams.get(sfx) as AudioStream
	var master_vol: float = float(am.master_volume)
	if sound == null or not is_finite(volume_db) or not is_finite(master_vol):
		return false
	var now_ms: int = Time.get_ticks_msec()
	var throttled: Dictionary = am.THROTTLED_SFX
	var interval: int = int(throttled.get(sfx, ACCENT_COOLDOWNS.get(sfx, AudioCharSignature.get_cooldown_ms(sfx))))
	var last_sfx_ms: Dictionary = am._last_sfx_ms
	if interval > 0 and now_ms - int(last_sfx_ms.get(sfx, -interval)) < interval:
		return false
	var target: AudioStreamPlayer = acquire_voice(am, sfx)
	if target == null:
		return false
	target.process_mode = Node.PROCESS_MODE_ALWAYS if is_ui_sfx else Node.PROCESS_MODE_INHERIT
	target.stream_paused = false
	target.stream = sound
	var trim_db: float = float(am.SFX_TRIM_DB.get(sfx, AudioCharSignature.get_trim_db(sfx)))
	target.volume_db = clampf(
		target.volume_db + volume_db + trim_db + float(am.sfx_volume_db) + linear_to_db(maxf(master_vol, 0.01)),
		-60.0, 6.0
	)
	# 围绕调用方的基准音高微调，显式 0 保持固定音高。独立随机源不消耗战斗随机数。
	if pitch_jitter > 0.0 and is_finite(pitch_jitter):
		var spread: float = minf(pitch_jitter, 0.06)
		pitch *= 1.0 + am._pitch_rng.randf_range(-spread, spread)
	var base_p: float = clampf(pitch, MIN_PITCH, MAX_PITCH) if is_finite(pitch) else 1.0
	target.base_pitch = base_p
	target.pitch_scale = base_p * (1.0 if is_ui_sfx else lerpf(1.0, 0.90, float(am._ko_mix)))
	target.play()
	if not target.has_stream_playback():
		return false
	if interval > 0:
		last_sfx_ms[sfx] = now_ms
	return true


static func stop_sfx(am: Node) -> void:
	am._cancel_clash_echo()
	am._last_sfx_ms.clear()
	am._impact_runs.clear()
	am._melee_step = 0
	for player: AudioStreamPlayer in am._players:
		if is_instance_valid(player):
			player.stop()
			player.stream = null


static func set_sfx_volume_db(am: Node, db: float) -> void:
	if not is_finite(db):
		return
	var previous: float = float(am.sfx_volume_db)
	var clamped: float = clampf(db, -30.0, 6.0)
	am.sfx_volume_db = clamped
	for player: AudioStreamPlayer in am._players:
		if is_instance_valid(player) and player.has_stream_playback():
			player.volume_db += clamped - previous


static func play_air_dash(am: Node, dodge_jump: bool = false) -> void:
	play_voice(am, "air_dash", -9.0 if dodge_jump else -6.0, 0.04, 1.18 if dodge_jump else 1.0)


static func play_perfect_dodge(am: Node) -> void:
	play_sound(am, "dodge", -1.5, 0.0, 1.28)
	play_voice(am, "perfect_chime", -11.0, 0.0, 1.0)


static func play_launch(am: Node) -> void:
	play_voice(am, "launch_sweep", -11.0, 0.035, 1.0)


static func play_low_hp_pulse(am: Node, urgency: float = 1.0) -> void:
	if not is_finite(urgency) or urgency <= 0.0 or bool(am._ko_active):
		return
	play_voice(am, "low_pulse", lerpf(-19.0, -13.0, clampf(urgency, 0.0, 1.0)), 0.0, 1.0)


static func play_round_start(am: Node) -> void:
	am.reset_combat_mix()
	play_sound(am, "shield", -2.0, 0.0, 0.86)
	play_sound(am, "ui_click", -7.0, 0.0, 1.16)


static func play_ko_impact(am: Node) -> void:
	play_sound(am, "ko", -2.0, 0.0, 1.0)
	play_voice(am, "hit_heavy", -5.0, 0.0, 0.68)
	am.set_ko_slowmo(true)
	am._refresh_duck()


static func play_skill_ready(am: Node, is_domain: bool = false, char_id: String = "") -> void:
	var bias: float = AudioCharSignature.get_pitch_bias(char_id)
	if is_domain:
		play_sound(am, "pickup_orb", -4.5, 0.0, clampf(0.67 * bias, MIN_PITCH, MAX_PITCH))
	else:
		play_sound(am, "pickup_orb", -7.5, 0.0, clampf(1.50 * bias, MIN_PITCH, MAX_PITCH))
	if not AudioCharSignature.normalize_char_id(char_id).is_empty():
		play_char_sfx(am, char_id, "ready", -4.0 if is_domain else -6.5)


static func play_pickup(am: Node, kind: String = "mp") -> void:
	if kind == "hp":
		play_sound(am, "pickup_orb", -2.0, 0.0, 1.32)
		play_sound(am, "ui_click", -14.0, 0.0, 1.48)
	else:
		play_sound(am, "pickup_orb", -2.5, 0.0, 1.08 if kind == "ult" else 0.96)
		play_sound(am, "buff", -11.0, 0.0, 1.28 if kind == "ult" else 1.12)


static func play_projectile_clash(am: Node) -> void:
	if not play_voice(am, "hit_light", -3.0, 0.0, 1.36):
		return
	am._cancel_clash_echo()
	var echo: Tween = am.create_tween().set_ignore_time_scale(true)
	echo.tween_callback(am._play_sound.bind("shield", -5.0, 0.0, 1.26)).set_delay(0.038)
	echo.finished.connect(func() -> void: am._clash_echo = null)
	am._clash_echo = echo


static func play_ui(am: Node, kind: String) -> void:
	var pitch: float = 1.0
	match kind:
		"hover":
			pitch = 1.12
		"confirm":
			pitch = 1.04
		"cancel":
			pitch = 0.95
		"error":
			pitch = 0.86
	play_sound(am, "ui_click", -9.0 if kind == "hover" else -1.5, 0.0, pitch)


static func play_hit_combo(am: Node, heavy: bool, combo_count: int, char_id: String = "") -> void:
	var step: int = clampi(combo_count, 1, 15)
	var bonus_db: float = 0.0
	if step >= 10:
		bonus_db = 1.6
	elif step >= 5:
		bonus_db = 0.8
	var bias: float = AudioCharSignature.get_pitch_bias(char_id)
	var mix: Vector2 = impact_variation(am._pitch_rng, step, bias)
	play_voice(am, "hit_heavy" if heavy else "hit_light", bonus_db + linear_to_db(mix.y), 0.0, mix.x)
	if not AudioCharSignature.normalize_char_id(char_id).is_empty():
		play_char_sfx(am, char_id, "hit", (-3.5 if heavy else -5.5) + bonus_db * 0.5)


static func play_prop_hit(am: Node, hp_ratio: float, is_core: bool = false) -> void:
	var r: float = clampf(hp_ratio, 0.0, 1.0) if is_finite(hp_ratio) else 1.0
	# Keep the ring on the same throttle as the primary hit.
	if is_core:
		if play_voice(am, "hit_heavy", -4.0, 0.0, lerpf(1.14, 0.82, r)):
			play_sound(am, "shield", -10.0, 0.0, lerpf(1.22, 0.88, r))
	elif play_voice(am, "hit_light", -3.5, 0.0, lerpf(1.32, 0.94, r)):
		play_sound(am, "shield", -11.0, 0.0, lerpf(1.42, 1.02, r))


static func play_prop_break(am: Node, is_core: bool = false) -> void:
	if is_core:
		play_sound(am, "pillar_break", -0.5, 0.0, 0.86)
		play_voice(am, "impact_domain", -7.0, 0.0, 1.18)
	else:
		play_sound(am, "pillar_break", -1.0, 0.0, 1.06)


static func char_combo_pitch(char_id: String, combo_count: int = 1) -> float:
	return clampf(combo_pitch(combo_count) * AudioCharSignature.get_pitch_bias(char_id), MIN_PITCH, MAX_PITCH)


static func play_char_sfx(am: Node, char_id: String, kind: String, vol_db: float = 0.0) -> void:
	var cid: String = AudioCharSignature.normalize_char_id(char_id)
	if cid.is_empty() or not is_finite(vol_db):
		return
	var spec: Dictionary = AudioCharSignature.resolve_kind(kind)
	var base_kind: String = str(spec["base"])
	var sfx_key: String = AudioCharSignature.ensure_stream(am._streams, cid, base_kind)
	if sfx_key.is_empty():
		return
	var pitch: float = clampf(float(spec["pitch"]), MIN_PITCH, MAX_PITCH)
	play_voice(am, sfx_key, vol_db + float(spec["db"]), float(spec["jitter"]), pitch)


static func play_domain_signature(am: Node, char_id: String) -> void:
	var cid: String = AudioCharSignature.normalize_char_id(char_id)
	if cid.is_empty():
		return
	var profile: Dictionary = AudioCharSignature.get_profile(cid)
	var sfx_key: String = AudioCharSignature.ensure_stream(am._streams, cid, "domain")
	if sfx_key.is_empty():
		return
	var dom_pitch: float = float(profile.get("domain_pitch", 1.0))
	play_voice(am, sfx_key, -1.0, 0.0, dom_pitch)
	var ratios: Array = AudioCharSignature.get_harmonic_ratios(cid)
	if ratios.size() >= 2:
		var overtone_key: String = AudioCharSignature.ensure_stream(am._streams, cid, "select")
		if not overtone_key.is_empty():
			var overtone_pitch: float = clampf(float(ratios[1]) * 0.72, MIN_PITCH, MAX_PITCH)
			play_voice(am, overtone_key, -9.5, 0.0, overtone_pitch)
