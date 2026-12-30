extends Node
## 立体声战斗音效管理器（池化并发播放 + 自动加载本地 wav）

signal output_route_changed()

enum Priority { AMBIENT, NORMAL, SPECIAL, CRITICAL }

class SfxVoice:
	extends AudioStreamPlayer
	var sfx_id := ""
	var rank := 0
	var play_order := 0
	var base_pitch := 1.0

var _streams: Dictionary = {}
var _players: Array[SfxVoice] = []
var _play_order := 0
var _pitch_rng := RandomNumberGenerator.new()
var _mix_bus: StringName
var master_volume: float = 0.85
var sfx_volume_db: float = 0.0
var sfx_muted: bool = false
var camera_shake_enabled: bool = true
var bgm_player: AudioStreamPlayer
var bgm_volume_db: float = -10.0
var bgm_muted: bool = false
var current_bgm: String = ""
var _duck_factor: float = 0.0
var _outgoing: AudioStreamPlayer
var _tracks: Dictionary = {}
var _fade: Tween
var _duck: Tween
var _domain_ducked := false
var _cutin_active := false
var _clash_active := false
var _impact_runs: Dictionary = {}
var _melee_step := 0
var _melee_frame := -1
var _gate_tween: Tween
var _gate := 1.0
var _pitch_tween: Tween
var _clash_echo: Tween
var _ko_mix := 0.0
var _ko_active := false
var _gain: float = 0.0
var _out_gain: float = 0.0
var _last_sfx_ms: Dictionary = {}
var _app_paused := false
var _unfocused := false
var _pending_track := ""
var _pending_fade := 0.0
var _released := false
var output_device_pref: String = "Auto"
var _known_output_devices: PackedStringArray = PackedStringArray()
var _next_device_poll_ms := 0
var _last_output := ""
var _retry_device_ms := 0
var _device_watch_enabled: bool = false

const AUDIO_SETTINGS_PATH := "user://settings.cfg"
const AUDIO_SETTINGS_SECTION := "audio"
const HEADPHONE_KEYWORDS := [
	"耳机", "蓝牙", "headphone", "headset", "earphone", "earbud",
	"airpods", "buds", "enco", "freebuds", "bluetooth", "wh-", "wf-", "bose", "jbl",
]
const HANDSFREE_KEYWORDS := ["hands-free", "hands free", "handsfree", "ag audio", "免提", "通话"]

const SFX_LIST := [
	"whoosh_light", "whoosh_heavy", "hit_light", "hit_heavy",
	"skill_whale", "impact_whale", "skill_fengjin", "impact_fengjin",
	"skill_domain", "impact_domain", "skill_star", "skill_supernova",
	"dodge", "shield", "buff", "ui_click", "ko",
	"climb_step", "mantle", "jump_pad", "pillar_break", "pickup_orb"
]
const SFX_THROTTLE_MS := 35
const MIN_PITCH := 0.50
const MAX_PITCH := 1.80
const IMPACT_WINDOW_MS := 650
const IMPACTS := ["hit_light", "hit_heavy", "impact_whale", "impact_fengjin", "impact_domain"]
const IMPACT_SET := {
	"hit_light": true, "hit_heavy": true,
	"impact_whale": true, "impact_fengjin": true, "impact_domain": true,
}
const ACCENT_LENGTHS := {"air_dash": 0.19, "perfect_chime": 0.25, "launch_sweep": 0.20, "low_pulse": 0.38}
const ACCENT_COOLDOWNS := {"air_dash": 85, "perfect_chime": 100, "launch_sweep": 90, "low_pulse": 720}
# 按真实毫秒限流。UI、KO、领域展开、拾取和技能就绪不共用打击音的冷却。
const THROTTLED_SFX := {
	"hit_light": 45, "hit_heavy": 60, "whoosh_light": SFX_THROTTLE_MS, "whoosh_heavy": 50,
	"skill_star": 55, "skill_supernova": 75, "skill_whale": 60, "skill_fengjin": 60,
	"climb_step": 55, "shield": 45, "dodge": 45, "buff": 50,
	"impact_whale": 65, "impact_fengjin": 65, "impact_domain": 75,
}
# 源 WAV 峰值接近满幅，施法调用还会叠加最多 +4 dB。保留单次 UI 点击的原电平。
const SFX_TRIM_DB := {
	"hit_light": -2.0, "hit_heavy": -4.0, "whoosh_light": -2.0, "whoosh_heavy": -3.0,
	"skill_whale": -7.0, "skill_fengjin": -5.0, "skill_star": -3.0, "skill_supernova": -7.0,
	"impact_whale": -5.5, "impact_fengjin": -5.5, "skill_domain": -7.0, "impact_domain": -4.5,
	"ko": -4.0, "dodge": -2.0, "shield": -3.0, "buff": -4.0,
	"pillar_break": -2.5, "jump_pad": -2.0, "pickup_orb": -1.5,
}

func _ready() -> void:
	_pitch_rng.randomize()
	# 只限制本管理器的 SFX + BGM 总和，不改 Master 或项目的音频布局文件。
	AudioServer.add_bus()
	var bus_index := AudioServer.bus_count - 1
	AudioServer.set_bus_name(bus_index, "ArenaMix_%d" % get_instance_id())
	_mix_bus = StringName(AudioServer.get_bus_name(bus_index))
	var limiter := AudioEffectHardLimiter.new()
	limiter.ceiling_db = -1.0
	AudioServer.add_bus_effect(bus_index, limiter)
	_load_output_device_pref()
	_device_watch_enabled = (DisplayServer.get_name() != "headless"
			and not OS.has_feature("mobile")
			and AudioServer.get_driver_name() != "Dummy")
	if _device_watch_enabled:
		_sync_audio_output_device(true)
	_setup_bgm()
	for sfx in SFX_LIST:
		var path := "res://assets/audio/%s.wav" % sfx
		if ResourceLoader.exists(path):
			var sound := load(path) as AudioStreamWAV
			if sound != null and sound.get_length() > 0.0:
				_streams[sfx] = sound
	for key: String in ACCENT_LENGTHS:
		_streams[key] = _make_accent(key, float(ACCENT_LENGTHS[key]))
	for i in range(12 if OS.has_feature("mobile") else 18):
		var p := SfxVoice.new()
		p.bus = _mix_bus
		add_child(p)
		_players.append(p)

func _process(_delta: float) -> void:
	poll_output_devices()

func poll_output_devices() -> void:
	if not _device_watch_enabled or _released or _app_paused or _unfocused:
		return
	if Time.get_ticks_msec() >= _next_device_poll_ms:
		_sync_audio_output_device(false)

func _load_output_device_pref() -> void:
	var cfg := ConfigFile.new()
	if FileAccess.file_exists(AUDIO_SETTINGS_PATH) and cfg.load(AUDIO_SETTINGS_PATH) == OK:
		var saved: Variant = cfg.get_value(AUDIO_SETTINGS_SECTION, "output_device", "Auto")
		if saved is String and not saved.strip_edges().is_empty():
			output_device_pref = saved.strip_edges()

func _save_output_device_pref() -> void:
	var cfg := ConfigFile.new()
	if FileAccess.file_exists(AUDIO_SETTINGS_PATH):
		var err := cfg.load(AUDIO_SETTINGS_PATH)
		if err != OK:
			return
	cfg.set_value(AUDIO_SETTINGS_SECTION, "output_device", output_device_pref)
	cfg.save(AUDIO_SETTINGS_PATH)

func get_available_output_devices() -> Array[String]:
	var out: Array[String] = ["Auto", "Default"]
	if DisplayServer.get_name() == "headless" or AudioServer.get_driver_name() == "Dummy":
		return out
	for dev in AudioServer.get_output_device_list():
		var name_s := str(dev)
		if not name_s.is_empty() and name_s != "Default" and not out.has(name_s):
			out.append(name_s)
	return out

func get_output_device_label() -> String:
	if output_device_pref == "Auto":
		var cur := AudioServer.output_device
		if cur.is_empty() or cur == "Default":
			return "自动(耳机优先)"
		return "自动·%s" % cur
	if output_device_pref == "Default":
		return "跟随系统默认"
	if _device_watch_enabled and not _known_output_devices.has(output_device_pref):
		return "暂用 %s · 等待 %s" % ["系统默认" if _last_output in ["", "Default"] else _last_output, output_device_pref]
	return output_device_pref

func set_output_device_pref(pref: String, persist: bool = true) -> void:
	var cleaned := pref.strip_edges()
	if cleaned.is_empty():
		cleaned = "Auto"
	output_device_pref = cleaned
	if persist:
		_save_output_device_pref()
	if _device_watch_enabled:
		_sync_audio_output_device(true)

func cycle_output_device() -> String:
	var opts := get_available_output_devices()
	var idx := opts.find(output_device_pref)
	var next_pref := opts[(idx + 1) % opts.size()] if not opts.is_empty() else "Auto"
	set_output_device_pref(next_pref, true)
	return next_pref

func _is_handsfree_device(dev_name: String) -> bool:
	var lower := dev_name.to_lower()
	for kw in HANDSFREE_KEYWORDS:
		if lower.contains(kw):
			return true
	return false

func _pick_preferred_headphone(devices: PackedStringArray) -> String:
	var fallback_hf := ""
	for raw in devices:
		var dev := str(raw)
		if dev.is_empty() or dev == "Default":
			continue
		var lower := dev.to_lower()
		var matched := false
		for kw in HEADPHONE_KEYWORDS:
			if lower.contains(kw):
				matched = true
				break
		if not matched:
			continue
		if not _is_handsfree_device(dev):
			return dev
		if fallback_hf.is_empty():
			fallback_hf = dev
	return fallback_hf

func _resolve_output_device(pref: String, devices: PackedStringArray) -> String:
	if pref == "Default" or (pref != "Auto" and not pref.is_empty() and devices.has(pref)):
		return pref
	var hp := _pick_preferred_headphone(devices)
	return hp if not hp.is_empty() else "Default"

func _sync_audio_output_device(force_refresh: bool) -> void:
	if not _device_watch_enabled or _released or _app_paused or _unfocused:
		return
	var now := Time.get_ticks_msec()
	_next_device_poll_ms = now + 1500
	var devices := AudioServer.get_output_device_list()
	var changed := devices != _known_output_devices
	if changed:
		_known_output_devices = devices.duplicate()
	var desired := _resolve_output_device(output_device_pref, devices)
	var actual := AudioServer.output_device
	# 同一设备列表下，驱动也可能回落到 Default。重试限频，绝不借用任意扬声器或免提端点中转。
	if actual != desired and (force_refresh or changed or now >= _retry_device_ms):
		AudioServer.output_device = desired
		actual = AudioServer.output_device
		_retry_device_ms = 0 if actual == desired else now + 6000
	if force_refresh or changed or actual != _last_output:
		_last_output = actual
		output_route_changed.emit()

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED: _app_paused = true
		NOTIFICATION_APPLICATION_RESUMED: _app_paused = false
		NOTIFICATION_APPLICATION_FOCUS_OUT: _unfocused = true
		NOTIFICATION_APPLICATION_FOCUS_IN: _unfocused = false
		NOTIFICATION_PAUSED, NOTIFICATION_UNPAUSED: pass
		_: return
	if not _bgm_ready():
		return
	if what == NOTIFICATION_APPLICATION_RESUMED or what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_UNPAUSED:
		_sync_audio_output_device(true)
	if _app_paused or _unfocused:
		_stop_sfx()
	elif not _pending_track.is_empty():
		var track := _pending_track
		_pending_track = ""
		play_bgm(track, _pending_fade)
		_pending_fade = 0.0
	_update_bgm_gate()

func _kill_tween(tween: Tween) -> void:
	if is_instance_valid(tween) and tween.is_valid():
		tween.kill()

func _mix_tween() -> Tween:
	# 由当前节点绑定，KO 慢放与暂停菜单不改变混音包络的真实时长。
	var tween := create_tween().set_ignore_time_scale(true).set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	return tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

func play(sfx: String, volume_db: float = 0.0, pitch_jitter: float = 0.06) -> void:
	if pitch_jitter == 0.0:
		_play_voice(sfx, volume_db, 0.0, 1.0)
		return
	_play_sound(sfx, volume_db, pitch_jitter, 1.0)

# 仅在启动时生成四条短单声道 PCM，播放复用现有声道池。噪声不消耗战斗或音高随机序列。
func _make_accent(key: String, seconds: float) -> AudioStreamWAV:
	const RATE := 22050
	var pcm := PackedByteArray()
	var frames := roundi(seconds * RATE)
	pcm.resize(frames * 2)
	var noise := RandomNumberGenerator.new()
	noise.seed = 731
	var low := 0.0
	var air := 0.0
	for i in range(frames):
		var t := float(i) / RATE
		var u := t / seconds
		var sample := 0.0
		match key:
			"air_dash":
				# 两级低通之差形成上扫的带通气流。
				var white := noise.randf_range(-1.0, 1.0)
				air = lerpf(air, white, 0.24 + 0.67 * u)
				low = lerpf(low, air, 0.04 + 0.22 * u)
				sample = (air - low) * sin(PI * u)
			"perfect_chime":
				sample = (0.60 * sin(TAU * 1520.0 * t) + 0.22 * sin(TAU * 3260.0 * t)) * exp(-15.0 * t)
			"launch_sweep":
				sample = sin(TAU * (145.0 * t + 1480.0 * t * t)) * sin(PI * u) * (1.0 - 0.45 * u)
			"low_pulse":
				# 轻重双拍，保留少量谐波，在小扬声器上也听得见。
				var beat := t if t < 0.16 else t - 0.16
				var phase := TAU * (96.0 * beat - 90.0 * beat * beat)
				var env := smoothstep(0.0, 0.009, beat) * (1.0 - smoothstep(0.024, 0.155, beat))
				sample = (sin(phase) + 0.18 * sin(phase * 2.0)) * env * (0.78 if t < 0.16 else 0.46)
		sample *= smoothstep(0.0, 0.004, t) * (1.0 - smoothstep(0.86, 1.0, u))
		pcm.encode_s16(i * 2, roundi(clampf(sample, -1.0, 1.0) * 30000.0))
	var wave := AudioStreamWAV.new()
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	wave.mix_rate = RATE
	wave.stereo = false
	wave.data = pcm
	return wave

func play_air_dash(dodge_jump: bool = false) -> void:
	_play_voice("air_dash", -9.0 if dodge_jump else -6.0, 0.04, 1.18 if dodge_jump else 1.0)

func play_perfect_dodge() -> void:
	_play_sound("dodge", -1.5, 0.0, 1.28)
	_play_voice("perfect_chime", -11.0, 0.0, 1.0)

func play_launch() -> void:
	_play_voice("launch_sweep", -11.0, 0.035, 1.0)

func play_low_hp_pulse(urgency: float = 1.0) -> void:
	if not is_finite(urgency) or urgency <= 0.0 or _ko_active:
		return
	_play_voice("low_pulse", lerpf(-19.0, -13.0, clampf(urgency, 0.0, 1.0)), 0.0, 1.0)

func play_round_start() -> void:
	reset_combat_mix()
	_play_sound("shield", -2.0, 0.0, 0.86)
	_play_sound("ui_click", -7.0, 0.0, 1.16)

func play_ko_impact() -> void:
	_play_sound("ko", -2.0, 0.0, 1.0)
	_play_voice("hit_heavy", -5.0, 0.0, 0.68)
	set_ko_slowmo(true)
	_refresh_duck()

func set_ko_slowmo(active: bool) -> void:
	if active == _ko_active or not _bgm_ready():
		return
	_ko_active = active
	_kill_tween(_pitch_tween)
	_pitch_tween = _mix_tween()
	_pitch_tween.tween_method(_set_ko_mix, _ko_mix, 1.0 if active else 0.0, 0.14 if active else 0.15)
	_pitch_tween.finished.connect(func() -> void: _pitch_tween = null)

## 强制复位 KO 慢放：不依赖 Tween 走完，立即把 BGM / 过渡声道 / 全部 SFX 音高拉回基准。
## 供快速重开、切回大厅与退树兜底调用，确保 pitch_scale 不会卡在 0.72。
func reset_ko_slowmo() -> void:
	_ko_active = false
	_kill_tween(_pitch_tween)
	_pitch_tween = null
	_set_ko_mix(0.0)
	for player in _players:
		if is_instance_valid(player):
			player.pitch_scale = player.base_pitch

func _set_ko_mix(value: float) -> void:
	_ko_mix = clampf(value, 0.0, 1.0) if is_finite(value) else 0.0
	value = _ko_mix
	var music_pitch := lerpf(1.0, 0.72, value)
	if is_instance_valid(bgm_player):
		bgm_player.pitch_scale = music_pitch
	if is_instance_valid(_outgoing):
		_outgoing.pitch_scale = music_pitch
	for player in _players:
		if is_instance_valid(player) and player.sfx_id != "ui_click" and player.has_stream_playback():
			player.pitch_scale = player.base_pitch * lerpf(1.0, 0.90, value)

func play_skill_ready(is_domain: bool = false) -> void:
	if is_domain:
		_play_sound("pickup_orb", -4.5, 0.0, 0.67)
	else:
		_play_sound("pickup_orb", -7.5, 0.0, 1.50)

func play_pickup(kind: String = "mp") -> void:
	if kind == "hp":
		_play_sound("pickup_orb", -2.0, 0.0, 1.32)
		_play_sound("ui_click", -14.0, 0.0, 1.48)
	else:
		_play_sound("pickup_orb", -2.5, 0.0, 1.08 if kind == "ult" else 0.96)
		_play_sound("buff", -11.0, 0.0, 1.28 if kind == "ult" else 1.12)

func play_projectile_clash() -> void:
	if not _play_voice("hit_light", -3.0, 0.0, 1.36):
		return
	_cancel_clash_echo()
	_clash_echo = create_tween().set_ignore_time_scale(true)
	_clash_echo.tween_callback(_play_sound.bind("shield", -5.0, 0.0, 1.26)).set_delay(0.038)
	_clash_echo.finished.connect(func() -> void: _clash_echo = null)

func _cancel_clash_echo() -> void:
	_kill_tween(_clash_echo)
	_clash_echo = null

func play_ui(kind: String) -> void:
	var pitch := 1.0
	match kind:
		"hover": pitch = 1.12
		"confirm": pitch = 1.04
		"cancel": pitch = 0.95
		"error": pitch = 0.86
	_play_sound("ui_click", -9.0 if kind == "hover" else -1.5, 0.0, pitch)

## FighterMelee 先发 combo_changed，再由 FighterController._play_sfx 同步送来本段音色。
## 一次性消费，不能让四人局下一位玩家的音效沿用上一位的连击数。
func note_melee_combo(combo_count: int) -> void:
	_melee_step = clampi(combo_count, 0, 15)
	_melee_frame = Engine.get_process_frames()

func combo_pitch(combo_count: int = 1) -> float:
	var step := clampi(combo_count, 1, 15)
	return lerpf(1.0, 1.18, float(step - 1) / 14.0)

## x 为基准音高，y 为线性振幅倍率。只用独立随机源，振幅在转为 dB 前扰动。
func impact_variation(combo_count: int = 1, pitch: float = 1.0, spread: float = 0.04) -> Vector2:
	var base := clampf(pitch, MIN_PITCH, MAX_PITCH) if is_finite(pitch) else 1.0
	var jitter := clampf(spread, 0.03, 0.06) if is_finite(spread) else 0.04
	var adjusted := base * combo_pitch(combo_count) * (1.0 + _pitch_rng.randf_range(-jitter, jitter))
	return Vector2(clampf(adjusted, MIN_PITCH, MAX_PITCH), _pitch_rng.randf_range(0.955, 1.045))

func play_hit_combo(heavy: bool, combo_count: int) -> void:
	var step := clampi(combo_count, 1, 15)
	var bonus_db := 0.0
	if step >= 10:
		bonus_db = 1.6
	elif step >= 5:
		bonus_db = 0.8
	var mix := impact_variation(step)
	_play_voice("hit_heavy" if heavy else "hit_light", bonus_db + linear_to_db(mix.y), 0.0, mix.x)

func play_prop_hit(hp_ratio: float, is_core: bool = false) -> void:
	var r := clampf(hp_ratio, 0.0, 1.0) if is_finite(hp_ratio) else 1.0
	# Keep the ring on the same throttle as the primary hit.
	if is_core:
		if _play_voice("hit_heavy", -4.0, 0.0, lerpf(1.14, 0.82, r)):
			_play_sound("shield", -10.0, 0.0, lerpf(1.22, 0.88, r))
	elif _play_voice("hit_light", -3.5, 0.0, lerpf(1.32, 0.94, r)):
		_play_sound("shield", -11.0, 0.0, lerpf(1.42, 1.02, r))

func play_prop_break(is_core: bool = false) -> void:
	if is_core:
		_play_sound("pillar_break", -0.5, 0.0, 0.86)
		_play_voice("impact_domain", -7.0, 0.0, 1.18)
	else:
		_play_sound("pillar_break", -1.0, 0.0, 1.06)

func _sfx_priority(sfx: String) -> int:
	match sfx:
		"ko", "skill_domain", "impact_domain", "ui_click":
			return Priority.CRITICAL
		"skill_supernova", "skill_whale", "skill_fengjin", "impact_whale", "impact_fengjin", "pickup_orb", "perfect_chime":
			return Priority.SPECIAL
		"whoosh_light", "whoosh_heavy", "climb_step", "mantle", "jump_pad", "low_pulse", "air_dash", "launch_sweep":
			return Priority.AMBIENT
	return Priority.NORMAL

func _acquire_voice(sfx: String) -> SfxVoice:
	var rank := _sfx_priority(sfx)
	var target: SfxVoice
	var weakest: SfxVoice
	var oldest_same: SfxVoice
	var same_count := 0
	var busy := 0
	for voice in _players:
		if not is_instance_valid(voice) or voice.is_queued_for_deletion():
			continue
		# 暂停中的播放也占声道，不能被菜单点击当成空位。
		if not voice.has_stream_playback():
			if target == null:
				target = voice
			continue
		busy += 1
		if voice.sfx_id == sfx:
			same_count += 1
			if oldest_same == null or voice.play_order < oldest_same.play_order:
				oldest_same = voice
		if weakest == null or voice.rank < weakest.rank or (
				voice.rank == weakest.rank and voice.play_order < weakest.play_order):
			weakest = voice
	# 同一采样最多保留两条尾音。第三次重触发复用最旧的一条，不吞掉新的起音。
	if same_count >= 2:
		target = oldest_same
	elif target == null and weakest != null and (rank > weakest.rank or (rank == weakest.rank and rank >= Priority.NORMAL)):
		target = weakest
	if target == null:
		return null
	target.stop()
	_play_order += 1
	target.play_order = _play_order
	target.sfx_id = sfx
	target.rank = rank
	target.volume_db = -4.0 if same_count > 0 else 0.0
	if rank < Priority.CRITICAL:
		target.volume_db -= clampi(busy - 3, 0, 5) * 0.8
	return target

func _play_sound(sfx: String, volume_db: float, pitch_jitter: float, pitch: float) -> bool:
	if not IMPACT_SET.has(sfx):
		return _play_voice(sfx, volume_db, pitch_jitter, pitch)
	var now := Time.get_ticks_msec()
	var step := 1
	# 技能和客机命中没有 combo_changed。按同类采样的实际起音计数，不把被限流的多段击算进去。
	var melee := sfx == "hit_light" or sfx == "hit_heavy"
	var counted := melee and _melee_step > 0 and _melee_frame == Engine.get_process_frames()
	if counted:
		step = _melee_step
		_melee_step = 0
	elif _impact_runs.has(sfx):
		var run: Dictionary = _impact_runs[sfx]
		if now - int(run["at"]) <= IMPACT_WINDOW_MS:
			step = mini(int(run["step"]) + 1, 15)
	var mix := impact_variation(step, pitch, pitch_jitter if pitch_jitter > 0.0 else 0.035)
	if not _play_voice(sfx, volume_db + linear_to_db(mix.y), 0.0, mix.x):
		return false
	if not counted:
		if _impact_runs.has(sfx):
			var existing: Dictionary = _impact_runs[sfx]
			existing["at"] = now
			existing["step"] = step
		else:
			_impact_runs[sfx] = {"at": now, "step": step}
	return true

func _play_voice(sfx: String, volume_db: float, pitch_jitter: float, pitch: float) -> bool:
	if _released or sfx_muted or _app_paused or _unfocused or not is_inside_tree() or is_queued_for_deletion():
		return false
	if sfx != "ui_click" and not can_process():
		return false
	var sound := _streams.get(sfx) as AudioStream
	if sound == null or not is_finite(volume_db) or not is_finite(master_volume):
		return false
	var now_ms := Time.get_ticks_msec()
	var interval := int(THROTTLED_SFX.get(sfx, ACCENT_COOLDOWNS.get(sfx, 0)))
	if interval > 0 and now_ms - int(_last_sfx_ms.get(sfx, -interval)) < interval:
		return false
	var target := _acquire_voice(sfx)
	if target == null:
		return false
	target.process_mode = PROCESS_MODE_ALWAYS if sfx == "ui_click" else PROCESS_MODE_INHERIT
	target.stream_paused = false
	target.stream = sound
	target.volume_db = clampf(
		target.volume_db + volume_db + float(SFX_TRIM_DB.get(sfx, 0.0)) + sfx_volume_db + linear_to_db(maxf(master_volume, 0.01)),
		-60.0, 6.0
	)
	# 围绕调用方的基准音高微调，显式 0 保持固定音高。独立随机源不消耗战斗随机数。
	if pitch_jitter > 0.0 and is_finite(pitch_jitter):
		var spread := minf(pitch_jitter, 0.06)
		pitch *= 1.0 + _pitch_rng.randf_range(-spread, spread)
	target.base_pitch = clampf(pitch, MIN_PITCH, MAX_PITCH) if is_finite(pitch) else 1.0
	target.pitch_scale = target.base_pitch * (1.0 if sfx == "ui_click" else lerpf(1.0, 0.90, _ko_mix))
	target.play()
	if not target.has_stream_playback():
		return false
	if interval > 0:
		_last_sfx_ms[sfx] = now_ms
	return true

func _stop_sfx() -> void:
	_cancel_clash_echo()
	_last_sfx_ms.clear()
	_impact_runs.clear()
	_melee_step = 0
	for player in _players:
		if is_instance_valid(player):
			player.stop()
			player.stream = null

func set_sfx_muted(muted: bool) -> void:
	sfx_muted = muted
	if muted:
		_stop_sfx()

func toggle_sfx_mute() -> bool:
	set_sfx_muted(not sfx_muted)
	return sfx_muted

func set_sfx_volume_db(db: float) -> void:
	if not is_finite(db):
		return
	var previous := sfx_volume_db
	sfx_volume_db = clampf(db, -30.0, 6.0)
	for player in _players:
		if is_instance_valid(player) and player.has_stream_playback():
			player.volume_db += sfx_volume_db - previous

func _setup_bgm() -> void:
	bgm_player = AudioStreamPlayer.new()
	_outgoing = AudioStreamPlayer.new()
	for player: AudioStreamPlayer in [bgm_player, _outgoing]:
		# 先淡出再暂停。SceneTree 的暂停通知由管理器接收，播放器不抢先截断。
		player.process_mode = PROCESS_MODE_ALWAYS
		player.bus = _mix_bus
		add_child(player)
	_gate = 0.0 if _app_paused or _unfocused or bgm_muted or not can_process() else 1.0
	# 舞台 BGM 清单由 GameState.STAGE_META 驱动：新增舞台放入 STAGE_META + 提供 bgm_<id>.wav 即自动加载。
	for track in ["menu"] + GameState.STAGE_META.keys():
		var path := "res://assets/audio/bgm_%s.wav" % track
		if not ResourceLoader.exists(path):
			continue
		var music := load(path) as AudioStreamWAV
		if music == null or music.get_length() <= 0.0:
			continue
		music.loop_begin = 0
		# Imported WAVs may be compressed. Loop points use decoded frames.
		music.loop_end = roundi(music.get_length() * music.mix_rate)
		music.loop_mode = AudioStreamWAV.LOOP_FORWARD
		_tracks[track] = music
	if _tracks.has("star_temple"):
		_tracks.get_or_add("frost_citadel", _tracks["star_temple"])

func _bgm_ready() -> bool:
	return not _released and is_inside_tree() and not is_queued_for_deletion() \
			and is_instance_valid(bgm_player) and is_instance_valid(_outgoing)

func _set_gate(value: float) -> void:
	_gate = value
	_mix_bgm()

func _pause_music(paused: bool) -> void:
	if is_instance_valid(bgm_player) and bgm_player.has_stream_playback():
		bgm_player.stream_paused = paused
	if is_instance_valid(_outgoing) and _outgoing.has_stream_playback():
		_outgoing.stream_paused = paused

func _finish_gate() -> void:
	_gate_tween = null
	if _bgm_ready():
		_pause_music(_app_paused or _unfocused or not can_process())

func _update_bgm_gate() -> void:
	if not _bgm_ready():
		return
	_kill_tween(_gate_tween)
	# Android 的暂停与失焦可能分开到达，后台不能依赖下一帧才能静音。
	var suspended := _app_paused or _unfocused
	var goal := 0.0 if suspended or bgm_muted or not can_process() else 1.0
	if suspended or is_equal_approx(_gate, goal) or (bgm_player.stream == null and _outgoing.stream == null):
		_set_gate(goal)
		_finish_gate()
		return
	if can_process():
		_pause_music(false)
	_gate_tween = _mix_tween()
	_gate_tween.tween_method(_set_gate, _gate, goal, 0.08)
	_gate_tween.tween_callback(_finish_gate)

func _mix_bgm() -> void:
	if not _bgm_ready():
		return
	var level := bgm_volume_db + _duck_factor
	bgm_player.volume_db = level + linear_to_db(maxf(_gate * _gain, 0.00001))
	_outgoing.volume_db = level + linear_to_db(maxf(_gate * _out_gain, 0.00001))

func _set_gains(progress: float, initial: float, previous: float, goal: float) -> void:
	_gain = lerpf(initial, goal, progress)
	_out_gain = previous * (1.0 - progress)
	_mix_bgm()

func _finish_fade() -> void:
	_fade = null
	if not _bgm_ready():
		return
	_outgoing.stop()
	_outgoing.stream = null
	if current_bgm.is_empty():
		bgm_player.stop()
		bgm_player.stream = null

func _start_current_track() -> void:
	if not _bgm_ready() or not _tracks.has(current_bgm):
		return
	_swap_players()
	bgm_player.stop()
	bgm_player.stream = _tracks[current_bgm]
	_gain = 0.0
	_mix_bgm()
	bgm_player.play()
	bgm_player.stream_paused = _app_paused or _unfocused or not can_process()

func _fade_to(goal: float, seconds: float, replace_track: bool = false) -> void:
	_kill_tween(_fade)
	_fade = null
	if not is_finite(seconds) or seconds <= 0.0:
		if replace_track:
			_start_current_track()
		_set_gains(1.0, _gain, _out_gain, goal)
		_finish_fade()
		return
	if replace_track and _out_gain <= 0.0:
		_start_current_track()
		replace_track = false
	_fade = _mix_tween()
	var initial := _gain
	var previous := _out_gain
	if replace_track:
		# A→B 途中请求 C，先将较轻一路平滑让给 C。过渡计入调用方的总时长。
		var release_sec := minf(0.05, seconds * 0.25)
		previous = _gain + _out_gain
		_fade.tween_method(_set_gains.bind(_gain, _out_gain, previous), 0.0, 1.0, release_sec)
		_fade.tween_callback(_start_current_track)
		initial = 0.0
		seconds -= release_sec
	_fade.tween_method(_set_gains.bind(initial, previous, goal), 0.0, 1.0, seconds)
	_fade.tween_callback(_finish_fade)

func _swap_players() -> void:
	var prior := bgm_player
	bgm_player = _outgoing
	_outgoing = prior
	var prior_gain := _gain
	_gain = _out_gain
	_out_gain = prior_gain

func play_bgm(track: String, fade_sec: float = 0.5) -> void:
	var key := track.trim_prefix("bgm_").trim_suffix(".wav")
	var music := _tracks.get(key) as AudioStreamWAV
	if not _bgm_ready():
		return
	# 场地重建可能请求同一首曲目。必须在同曲早退前清除上一局的压低和变调。
	if key == "menu" or GameState.STAGE_META.has(key):
		reset_combat_mix()
	if music == null:
		return
	if _app_paused or _unfocused:
		_pending_track = key
		_pending_fade = fade_sec
		return
	if _tracks.get(current_bgm) == music and bgm_player.has_stream_playback() and (
			_gain >= 1.0 or (fade_sec > 0.0 and is_instance_valid(_fade) and _fade.is_valid())):
		current_bgm = key
		return
	current_bgm = key
	if _outgoing.has_stream_playback() and _outgoing.stream == music:
		_swap_players()
	elif not bgm_player.has_stream_playback() or bgm_player.stream != music:
		if _gain < _out_gain:
			_swap_players()
		_fade_to(1.0, fade_sec, true)
		return
	_fade_to(1.0, fade_sec)

func stop_bgm(fade_sec: float = 0.4) -> void:
	_pending_track = ""
	_pending_fade = 0.0
	if not _bgm_ready():
		return
	current_bgm = ""
	_fade_to(0.0, fade_sec)

func set_bgm_muted(muted: bool) -> void:
	if muted == bgm_muted:
		return
	bgm_muted = muted
	_update_bgm_gate()

func toggle_bgm_mute() -> bool:
	set_bgm_muted(not bgm_muted)
	return bgm_muted

func toggle_mute_all() -> bool:
	var muted := not (bgm_muted and sfx_muted)
	set_bgm_muted(muted)
	set_sfx_muted(muted)
	return muted

func set_bgm_volume_db(db: float) -> void:
	if not is_finite(db):
		return
	bgm_volume_db = db
	_mix_bgm()

func _set_duck(value: float) -> void:
	_duck_factor = clampf(value, -9.0, 0.0) if is_finite(value) else 0.0
	_mix_bgm()

func set_bgm_duck(active: bool) -> void:
	if not _bgm_ready():
		return
	_domain_ducked = active
	if not active:
		_cutin_active = false
		_clash_active = false
		set_ko_slowmo(false)
	_refresh_duck()

## 普通展开、横幅/视频、对顶与 KO 共享一条包络，重触发从当前 dB 平滑接续。
func set_domain_mix(cutin: bool = false, clash: bool = false) -> void:
	if not _bgm_ready() or (_cutin_active == cutin and _clash_active == clash):
		return
	_cutin_active = cutin
	_clash_active = clash
	_refresh_duck()

func _refresh_duck() -> void:
	if not _bgm_ready():
		return
	_kill_tween(_duck)
	_duck = null
	var goal := 0.0
	var hold := 0.0
	if _ko_active:
		goal = -9.0
		hold = 1.10
	elif _clash_active:
		goal = -7.5
		hold = 5.1
	elif _cutin_active:
		goal = -6.5
		hold = 6.1
	elif _domain_ducked:
		goal = -3.5
		hold = 6.1
	if is_zero_approx(goal) and is_zero_approx(_duck_factor):
		_set_duck(0.0)
		return
	_duck = _mix_tween()
	var attack := 0.045 if _ko_active else 0.085
	_duck.tween_method(_set_duck, _duck_factor, goal, attack if goal < _duck_factor else 0.32)
	if hold > 0.0:
		# 正常结束由场景立即换挡。场景中断、视频未回调等情况仍有有限时长的自动恢复。
		_duck.tween_interval(hold)
		_duck.tween_method(_set_duck, goal, 0.0, 0.36)
	_duck.finished.connect(func() -> void: _duck = null)

func reset_combat_mix() -> void:
	_kill_tween(_duck)
	_duck = null
	_domain_ducked = false
	_cutin_active = false
	_clash_active = false
	_set_duck(0.0)
	reset_ko_slowmo()
	_cancel_clash_echo()
	_impact_runs.clear()
	_last_sfx_ms.clear()
	_melee_step = 0
	_melee_frame = -1
	for voice in _players:
		if is_instance_valid(voice) and ACCENT_LENGTHS.has(voice.sfx_id):
			voice.stop()
			voice.stream = null

func stop_all_audio() -> void:
	_pending_track = ""
	_pending_fade = 0.0
	_stop_sfx()
	reset_combat_mix()
	_kill_tween(_fade)
	_kill_tween(_gate_tween)
	_fade = null
	_gate_tween = null
	for player in [bgm_player, _outgoing]:
		if is_instance_valid(player):
			player.stop()
			player.stream = null
	current_bgm = ""
	_gain = 0.0
	_out_gain = 0.0
	_duck_factor = 0.0
	_tracks.clear()
	_streams.clear()

func _exit_tree() -> void:
	_released = true
	_device_watch_enabled = false
	# 混音线程异步释放播放实例。只在仍有音频引用时等待，避免退出无限阻塞。
	var pending: Array[WeakRef] = []
	for stream in _tracks.values() + _streams.values():
		if is_instance_valid(stream):
			pending.append(weakref(stream))
	stop_all_audio()
	if not _mix_bus.is_empty():
		var idx := AudioServer.get_bus_index(_mix_bus)
		if idx > 0:
			AudioServer.remove_bus(idx)
		_mix_bus = &""
	_players.clear()
	bgm_player = null
	_outgoing = null
	_last_sfx_ms.clear()
	var deadline := Time.get_ticks_msec() + 60
	for ref in pending:
		while ref.get_ref() != null and Time.get_ticks_msec() < deadline:
			OS.delay_msec(1)
