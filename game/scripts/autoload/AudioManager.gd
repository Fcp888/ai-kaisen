extends Node
## 立体声战斗音效管理器（池化并发播放 + 自动加载本地 wav）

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
var _draining: Array[WeakRef] = []
var output_device_pref: String = "Auto"
var _known_output_devices: PackedStringArray = PackedStringArray()
var _device_poll_acc: float = 0.0
var _device_watch_enabled: bool = false

const AUDIO_SETTINGS_PATH := "user://settings.cfg"
const AUDIO_SETTINGS_SECTION := "audio"
const HEADPHONE_KEYWORDS := [
	"耳机", "蓝牙", "headphone", "headset", "earphone", "earbud",
	"airpods", "buds", "enco", "freebuds", "bluetooth", "wh-", "wf-", "bose", "jbl",
]
const HANDSFREE_KEYWORDS := ["hands-free", "handsfree", "ag audio", "免提", "通话"]

const SFX_LIST := [
	"whoosh_light", "whoosh_heavy", "hit_light", "hit_heavy",
	"skill_whale", "impact_whale", "skill_fengjin", "impact_fengjin",
	"skill_domain", "impact_domain", "skill_star", "skill_supernova",
	"dodge", "shield", "buff", "ui_click", "ko",
	"climb_step", "mantle", "jump_pad", "pillar_break", "pickup_orb"
]
const SFX_THROTTLE_MS := 35
# 按真实毫秒限流。UI、KO、领域、拾取和技能就绪不共用打击音的冷却。
const THROTTLED_SFX := {
	"hit_light": 45, "hit_heavy": 60, "whoosh_light": SFX_THROTTLE_MS, "whoosh_heavy": 50,
	"skill_star": 55, "skill_supernova": 75, "climb_step": 55, "shield": 45,
	"impact_whale": 65, "impact_fengjin": 65,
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
	for i in range(12 if OS.has_feature("mobile") else 18):
		var p := SfxVoice.new()
		p.bus = _mix_bus
		add_child(p)
		_players.append(p)

func _process(delta: float) -> void:
	if not _device_watch_enabled or _released or _app_paused:
		return
	_device_poll_acc += delta
	if _device_poll_acc < 1.5:
		return
	_device_poll_acc = 0.0
	_sync_audio_output_device(false)

func _load_output_device_pref() -> void:
	var cfg := ConfigFile.new()
	if FileAccess.file_exists(AUDIO_SETTINGS_PATH) and cfg.load(AUDIO_SETTINGS_PATH) == OK:
		var saved := str(cfg.get_value(AUDIO_SETTINGS_SECTION, "output_device", "Auto")).strip_edges()
		if not saved.is_empty():
			output_device_pref = saved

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

func _apply_output_device(target: String, devices: PackedStringArray, force_rebind: bool) -> void:
	if target.is_empty():
		target = "Default"
	if target != "Default" and not devices.has(target):
		target = "Default"
	var cur := AudioServer.output_device
	if cur == target:
		if not force_rebind or target != "Default":
			return
		# Godot 4.4 WASAPI 对同名 "Default" 赋值会直接早退；先切到其他活跃端点再切回，触发重新绑定系统默认设备。
		var alt := ""
		for raw in devices:
			var d := str(raw)
			if not d.is_empty() and d != "Default":
				alt = d
				break
		if not alt.is_empty():
			AudioServer.output_device = alt
			AudioServer.output_device = "Default"
		return
	AudioServer.output_device = target

func _sync_audio_output_device(force_rebind: bool) -> void:
	if not _device_watch_enabled or _released:
		return
	var devices := AudioServer.get_output_device_list()
	var changed := devices != _known_output_devices
	_known_output_devices = devices.duplicate()
	if not changed and not force_rebind:
		return
	var desired := "Default"
	if output_device_pref == "Auto":
		var hp := _pick_preferred_headphone(devices)
		desired = hp if not hp.is_empty() else "Default"
	elif output_device_pref == "Default":
		desired = "Default"
	elif devices.has(output_device_pref):
		desired = output_device_pref
	else:
		var hp := _pick_preferred_headphone(devices)
		desired = hp if not hp.is_empty() else "Default"
	_apply_output_device(desired, devices, force_rebind or changed)

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED: _app_paused = true
		NOTIFICATION_APPLICATION_RESUMED: _app_paused = false
		NOTIFICATION_APPLICATION_FOCUS_OUT: _unfocused = true
		NOTIFICATION_APPLICATION_FOCUS_IN:
			_unfocused = false
			if _device_watch_enabled:
				_sync_audio_output_device(true)
		NOTIFICATION_PAUSED, NOTIFICATION_UNPAUSED: pass
		_: return
	if not _bgm_ready():
		return
	if _app_paused or _unfocused:
		_stop_sfx()
	elif not _pending_track.is_empty():
		var track := _pending_track
		_pending_track = ""
		play_bgm(track, _pending_fade)
	_update_bgm_gate()

func _kill_tween(tween: Tween) -> void:
	if is_instance_valid(tween) and tween.is_valid():
		tween.kill()

func _mix_tween() -> Tween:
	# 由当前节点绑定，KO 慢放与暂停菜单不改变混音包络的真实时长。
	var tween := create_tween().set_ignore_time_scale(true).set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	return tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

func play(sfx: String, volume_db: float = 0.0, pitch_jitter: float = 0.06) -> void:
	_play_sound(sfx, volume_db, pitch_jitter, 1.0)

func play_perfect_dodge() -> void:
	_play_sound("dodge", -1.5, 0.0, 1.28)
	_play_sound("buff", -13.0, 0.0, 1.42)

func play_round_start() -> void:
	set_ko_slowmo(false)
	_play_sound("shield", -2.0, 0.0, 0.86)
	_play_sound("ui_click", -7.0, 0.0, 1.16)

func play_ko_impact() -> void:
	_play_sound("ko", -2.0, 0.0, 1.0)
	_play_sound("hit_heavy", -5.0, 0.0, 0.68)
	set_ko_slowmo(true)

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
	_ko_mix = value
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
	if not _play_sound("hit_light", -3.0, 0.0, 1.36):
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

func play_hit_combo(heavy: bool, combo_count: int) -> void:
	var step := clampi(combo_count, 1, 15)
	var pitch := lerpf(1.0, 1.18, float(step - 1) / 14.0)
	var bonus_db := 0.0
	if step >= 10:
		bonus_db = 1.6
	elif step >= 5:
		bonus_db = 0.8
	_play_sound("hit_heavy" if heavy else "hit_light", bonus_db, 0.012, pitch)

func play_prop_hit(hp_ratio: float, is_core: bool = false) -> void:
	var r := clampf(hp_ratio, 0.0, 1.0)
	# Keep the ring on the same throttle as the primary hit.
	if is_core:
		if _play_sound("hit_heavy", -4.0, 0.0, lerpf(1.14, 0.82, r)):
			_play_sound("shield", -10.0, 0.0, lerpf(1.22, 0.88, r))
	elif _play_sound("hit_light", -3.5, 0.0, lerpf(1.32, 0.94, r)):
		_play_sound("shield", -11.0, 0.0, lerpf(1.42, 1.02, r))

func play_prop_break(is_core: bool = false) -> void:
	if is_core:
		_play_sound("pillar_break", -0.5, 0.0, 0.86)
		_play_sound("impact_domain", -7.0, 0.0, 1.18)
	else:
		_play_sound("pillar_break", -1.0, 0.0, 1.06)

func _sfx_priority(sfx: String) -> int:
	match sfx:
		"ko", "skill_domain", "impact_domain", "ui_click":
			return Priority.CRITICAL
		"skill_supernova", "skill_whale", "skill_fengjin", "impact_whale", "impact_fengjin", "pickup_orb":
			return Priority.SPECIAL
		"whoosh_light", "whoosh_heavy", "climb_step", "mantle", "jump_pad":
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
	elif target == null and weakest != null and (rank > weakest.rank or rank == Priority.CRITICAL):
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
	if sfx_muted or _app_paused or _unfocused or not is_inside_tree() or is_queued_for_deletion():
		return false
	var sound := _streams.get(sfx) as AudioStream
	if sound == null or not is_finite(volume_db) or not is_finite(master_volume):
		return false
	var now_ms := Time.get_ticks_msec()
	var interval := int(THROTTLED_SFX.get(sfx, 0))
	if interval > 0 and now_ms - int(_last_sfx_ms.get(sfx, -interval)) < interval:
		return false
	var target := _acquire_voice(sfx)
	if target == null:
		return false
	target.process_mode = PROCESS_MODE_ALWAYS if sfx == "ui_click" else PROCESS_MODE_INHERIT
	target.stream = sound
	target.volume_db += volume_db + float(SFX_TRIM_DB.get(sfx, 0.0)) + sfx_volume_db + linear_to_db(maxf(master_volume, 0.01))
	# 围绕调用方的基准音高微调，显式 0 保持固定音高。独立随机源不消耗战斗随机数。
	if pitch_jitter > 0.0 and is_finite(pitch_jitter):
		var spread := minf(pitch_jitter, 0.03 if interval > 0 else 0.08)
		pitch *= 1.0 + _pitch_rng.randf_range(-spread, spread)
	target.base_pitch = maxf(pitch, 0.01) if is_finite(pitch) else 1.0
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
	for player: AudioStreamPlayer in [bgm_player, _outgoing]:
		if is_instance_valid(player) and player.has_stream_playback():
			player.stream_paused = paused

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
	if music == null or not _bgm_ready():
		return
	if key == "menu":
		_cancel_clash_echo()
		set_bgm_duck(false)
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
	_duck_factor = value
	_mix_bgm()

func set_bgm_duck(active: bool) -> void:
	# ArenaMain 在 KO 结束和提前离场时都会解除压低。
	if not _bgm_ready():
		return
	if not active:
		set_ko_slowmo(false)
	_kill_tween(_duck)
	_duck = null
	var goal := -7.0 if active else 0.0
	if is_equal_approx(_duck_factor, goal):
		_set_duck(goal)
		return
	_duck = _mix_tween()
	_duck.tween_method(_set_duck, _duck_factor, goal, 0.2)
	_duck.finished.connect(func() -> void: _duck = null)

func stop_all_audio() -> void:
	_pending_track = ""
	_cancel_clash_echo()
	for tween in [_pitch_tween, _fade, _duck, _gate_tween]:
		if is_instance_valid(tween) and tween.is_valid():
			tween.kill()
	_pitch_tween = null
	_fade = null
	_duck = null
	_gate_tween = null
	# 音高立即归位，不依赖任何 Tween；之后清空声道，杜绝 0.72 残留到下一次开局。
	reset_ko_slowmo()
	for player in _players:
		if not is_instance_valid(player):
			continue
		player.stop()
		player.stream = null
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
	# stop_all_audio 已逐个 kill _pitch_tween / _fade / _duck / _gate_tween / _clash_echo，
	# 并把 KO 音高复位到基准；此处再兜底置空，保证退树后不残留任何 Tween 引用。
	stop_all_audio()
	for tween in [_pitch_tween, _fade, _duck, _gate_tween, _clash_echo]:
		_kill_tween(tween)
	_pitch_tween = null
	_fade = null
	_duck = null
	_gate_tween = null
	_clash_echo = null
	_pending_track = ""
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
