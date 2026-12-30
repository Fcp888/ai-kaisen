extends Node
## 立体声战斗音效管理器（池化并发播放 + 自动加载本地 wav）

const AudioBgmMixer = preload("res://scripts/autoload/audio/AudioBgmMixer.gd")
const AudioProceduralSynth = preload("res://scripts/autoload/audio/AudioProceduralSynth.gd")

signal output_route_changed()

enum Priority { AMBIENT, NORMAL, SPECIAL, CRITICAL }

class SfxVoice:
	extends AudioStreamPlayer
	var sfx_id: String = ""
	var rank: int = 0
	var play_order: int = 0
	var base_pitch: float = 1.0

var _streams: Dictionary = {}
var _players: Array[SfxVoice] = []
var _play_order: int = 0
var _pitch_rng: RandomNumberGenerator = RandomNumberGenerator.new()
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
var _domain_ducked: bool = false
var _cutin_active: bool = false
var _clash_active: bool = false
var _impact_runs: Dictionary = {}
var _melee_step: int = 0
var _melee_frame: int = -1
var _gate_tween: Tween
var _gate: float = 1.0
var _pitch_tween: Tween
var _clash_echo: Tween
var _ko_mix: float = 0.0
var _ko_active: bool = false
var _gain: float = 0.0
var _out_gain: float = 0.0
var _last_sfx_ms: Dictionary = {}
var _app_paused: bool = false
var _unfocused: bool = false
var _pending_track: String = ""
var _pending_fade: float = 0.0
var _released: bool = false
var output_device_pref: String = "Auto"
var _known_output_devices: PackedStringArray = PackedStringArray()
var _next_device_poll_ms: int = 0
var _last_output: String = ""
var _retry_device_ms: int = 0
var _device_watch_enabled: bool = false

const AUDIO_SETTINGS_PATH: String = "user://settings.cfg"
const AUDIO_SETTINGS_SECTION: String = "audio"
const HEADPHONE_KEYWORDS: Array[String] = [
	"耳机", "蓝牙", "headphone", "headset", "earphone", "earbud",
	"airpods", "buds", "enco", "freebuds", "bluetooth", "wh-", "wf-", "bose", "jbl",
]
const HANDSFREE_KEYWORDS: Array[String] = [
	"hands-free", "hands free", "handsfree", "ag audio", "免提", "通话",
]
const SFX_LIST: Array[String] = [
	"whoosh_light", "whoosh_heavy", "hit_light", "hit_heavy",
	"skill_whale", "impact_whale", "skill_fengjin", "impact_fengjin",
	"skill_domain", "impact_domain", "skill_star", "skill_supernova",
	"dodge", "shield", "buff", "ui_click", "ko",
	"climb_step", "mantle", "jump_pad", "pillar_break", "pickup_orb",
]
const SFX_THROTTLE_MS: int = 35
const ACCENT_LENGTHS: Dictionary = {
	"air_dash": 0.19, "perfect_chime": 0.25, "launch_sweep": 0.20, "low_pulse": 0.38,
}
# 按真实毫秒限流。UI、KO、领域展开、拾取和技能就绪不共用打击音的冷却。
const THROTTLED_SFX: Dictionary = {
	"hit_light": 45, "hit_heavy": 60, "whoosh_light": SFX_THROTTLE_MS, "whoosh_heavy": 50,
	"skill_star": 55, "skill_supernova": 75, "skill_whale": 60, "skill_fengjin": 60,
	"climb_step": 55, "shield": 45, "dodge": 45, "buff": 50,
	"impact_whale": 65, "impact_fengjin": 65, "impact_domain": 75,
}
# 源 WAV 峰值接近满幅，施法调用还会叠加最多 +4 dB。保留单次 UI 点击的原电平。
const SFX_TRIM_DB: Dictionary = {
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
	var bus_index: int = AudioServer.bus_count - 1
	AudioServer.set_bus_name(bus_index, "ArenaMix_%d" % get_instance_id())
	_mix_bus = StringName(AudioServer.get_bus_name(bus_index))
	var limiter: AudioEffectHardLimiter = AudioEffectHardLimiter.new()
	limiter.ceiling_db = -1.0
	AudioServer.add_bus_effect(bus_index, limiter)
	_load_output_device_pref()
	_device_watch_enabled = (DisplayServer.get_name() != "headless"
			and not OS.has_feature("mobile")
			and AudioServer.get_driver_name() != "Dummy")
	if _device_watch_enabled:
		_sync_audio_output_device(true)
	AudioBgmMixer.setup_bgm(self)
	AudioProceduralSynth.load_sfx_streams(SFX_LIST, ACCENT_LENGTHS, _streams)
	for i: int in range(12 if OS.has_feature("mobile") else 18):
		var p: SfxVoice = SfxVoice.new()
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
	var cfg: ConfigFile = ConfigFile.new()
	if FileAccess.file_exists(AUDIO_SETTINGS_PATH) and cfg.load(AUDIO_SETTINGS_PATH) == OK:
		var saved: Variant = cfg.get_value(AUDIO_SETTINGS_SECTION, "output_device", "Auto")
		if saved is String and not saved.strip_edges().is_empty():
			output_device_pref = saved.strip_edges()

func _save_output_device_pref() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	if FileAccess.file_exists(AUDIO_SETTINGS_PATH):
		var err: Error = cfg.load(AUDIO_SETTINGS_PATH)
		if err != OK:
			return
	cfg.set_value(AUDIO_SETTINGS_SECTION, "output_device", output_device_pref)
	cfg.save(AUDIO_SETTINGS_PATH)

func get_available_output_devices() -> Array[String]:
	var out: Array[String] = ["Auto", "Default"]
	if DisplayServer.get_name() == "headless" or AudioServer.get_driver_name() == "Dummy":
		return out
	for dev: String in AudioServer.get_output_device_list():
		var name_s: String = str(dev)
		if not name_s.is_empty() and name_s != "Default" and not out.has(name_s):
			out.append(name_s)
	return out

func get_output_device_label() -> String:
	if output_device_pref == "Auto":
		var cur: String = AudioServer.output_device
		if cur.is_empty() or cur == "Default":
			return "自动(耳机优先)"
		return "自动·%s" % cur
	if output_device_pref == "Default":
		return "跟随系统默认"
	if _device_watch_enabled and not _known_output_devices.has(output_device_pref):
		var active: String = "系统默认" if _last_output in ["", "Default"] else _last_output
		return "暂用 %s · 等待 %s" % [active, output_device_pref]
	return output_device_pref

func set_output_device_pref(pref: String, persist: bool = true) -> void:
	var cleaned: String = pref.strip_edges()
	if cleaned.is_empty():
		cleaned = "Auto"
	output_device_pref = cleaned
	if persist:
		_save_output_device_pref()
	if _device_watch_enabled:
		_sync_audio_output_device(true)

func cycle_output_device() -> String:
	var opts: Array[String] = get_available_output_devices()
	var idx: int = opts.find(output_device_pref)
	var next_pref: String = opts[(idx + 1) % opts.size()] if not opts.is_empty() else "Auto"
	set_output_device_pref(next_pref, true)
	return next_pref

func _is_handsfree_device(dev_name: String) -> bool:
	var lower: String = dev_name.to_lower()
	for kw: String in HANDSFREE_KEYWORDS:
		if lower.contains(kw):
			return true
	return false

func _pick_preferred_headphone(devices: PackedStringArray) -> String:
	var fallback_hf: String = ""
	for raw: String in devices:
		var dev: String = str(raw)
		if dev.is_empty() or dev == "Default":
			continue
		var lower: String = dev.to_lower()
		var matched: bool = false
		for kw: String in HEADPHONE_KEYWORDS:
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
	var hp: String = _pick_preferred_headphone(devices)
	return hp if not hp.is_empty() else "Default"

func _sync_audio_output_device(force_refresh: bool) -> void:
	if not _device_watch_enabled or _released or _app_paused or _unfocused:
		return
	var now: int = Time.get_ticks_msec()
	_next_device_poll_ms = now + 1500
	var devices: PackedStringArray = AudioServer.get_output_device_list()
	var changed: bool = devices != _known_output_devices
	if changed:
		_known_output_devices = devices.duplicate()
	var desired: String = _resolve_output_device(output_device_pref, devices)
	var actual: String = AudioServer.output_device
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
	if not AudioBgmMixer.bgm_ready(self):
		return
	if what == NOTIFICATION_APPLICATION_RESUMED or what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_UNPAUSED:
		_sync_audio_output_device(true)
	if _app_paused or _unfocused:
		_stop_sfx()
	elif not _pending_track.is_empty():
		var track: String = _pending_track
		_pending_track = ""
		play_bgm(track, _pending_fade)
		_pending_fade = 0.0
	AudioBgmMixer.update_bgm_gate(self)

func _kill_tween(tween: Tween) -> void:
	if is_instance_valid(tween) and tween.is_valid():
		tween.kill()

func _mix_tween() -> Tween:
	# 由当前节点绑定，KO 慢放与暂停菜单不改变混音包络的真实时长。
	var tween: Tween = create_tween().set_ignore_time_scale(true).set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	return tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

func play(sfx: String, volume_db: float = 0.0, pitch_jitter: float = 0.06) -> void:
	if pitch_jitter == 0.0:
		_play_voice(sfx, volume_db, 0.0, 1.0)
		return
	_play_sound(sfx, volume_db, pitch_jitter, 1.0)

func play_air_dash(dodge_jump: bool = false) -> void:
	AudioProceduralSynth.play_air_dash(self, dodge_jump)

func play_perfect_dodge() -> void:
	AudioProceduralSynth.play_perfect_dodge(self)

func play_launch() -> void:
	AudioProceduralSynth.play_launch(self)

func play_low_hp_pulse(urgency: float = 1.0) -> void:
	AudioProceduralSynth.play_low_hp_pulse(self, urgency)

func play_round_start() -> void:
	AudioProceduralSynth.play_round_start(self)

func play_ko_impact() -> void:
	AudioProceduralSynth.play_ko_impact(self)

func set_ko_slowmo(active: bool) -> void:
	AudioBgmMixer.set_ko_slowmo(self, active)

func reset_ko_slowmo() -> void:
	AudioBgmMixer.reset_ko_slowmo(self)

func play_skill_ready(is_domain: bool = false) -> void:
	AudioProceduralSynth.play_skill_ready(self, is_domain)

func play_pickup(kind: String = "mp") -> void:
	AudioProceduralSynth.play_pickup(self, kind)

func play_projectile_clash() -> void:
	AudioProceduralSynth.play_projectile_clash(self)

func _cancel_clash_echo() -> void:
	_kill_tween(_clash_echo)
	_clash_echo = null

func play_ui(kind: String) -> void:
	AudioProceduralSynth.play_ui(self, kind)

## FighterMelee 先发 combo_changed，再由 FighterController._play_sfx 同步送来本段音色。
## 一次性消费，不能让四人局下一位玩家的音效沿用上一位的连击数。
func note_melee_combo(combo_count: int) -> void:
	_melee_step = clampi(combo_count, 0, 15)
	_melee_frame = Engine.get_process_frames()

func combo_pitch(combo_count: int = 1) -> float:
	return AudioProceduralSynth.combo_pitch(combo_count)

func impact_variation(combo_count: int = 1, pitch: float = 1.0, spread: float = 0.04) -> Vector2:
	return AudioProceduralSynth.impact_variation(_pitch_rng, combo_count, pitch, spread)

func play_hit_combo(heavy: bool, combo_count: int) -> void:
	AudioProceduralSynth.play_hit_combo(self, heavy, combo_count)

func play_prop_hit(hp_ratio: float, is_core: bool = false) -> void:
	AudioProceduralSynth.play_prop_hit(self, hp_ratio, is_core)

func play_prop_break(is_core: bool = false) -> void:
	AudioProceduralSynth.play_prop_break(self, is_core)

func _sfx_priority(sfx: String) -> int:
	return AudioProceduralSynth.sfx_priority(sfx)

func _play_sound(sfx: String, volume_db: float, pitch_jitter: float, pitch: float) -> bool:
	return AudioProceduralSynth.play_sound(self, sfx, volume_db, pitch_jitter, pitch)

func _play_voice(sfx: String, volume_db: float, pitch_jitter: float, pitch: float) -> bool:
	return AudioProceduralSynth.play_voice(self, sfx, volume_db, pitch_jitter, pitch)

func _stop_sfx() -> void:
	AudioProceduralSynth.stop_sfx(self)

func set_sfx_muted(muted: bool) -> void:
	sfx_muted = muted
	if muted:
		_stop_sfx()

func toggle_sfx_mute() -> bool:
	set_sfx_muted(not sfx_muted)
	return sfx_muted

func set_sfx_volume_db(db: float) -> void:
	AudioProceduralSynth.set_sfx_volume_db(self, db)

func play_bgm(track: String, fade_sec: float = 0.5) -> void:
	AudioBgmMixer.play_bgm(self, track, fade_sec)

func stop_bgm(fade_sec: float = 0.4) -> void:
	AudioBgmMixer.stop_bgm(self, fade_sec)

func set_bgm_muted(muted: bool) -> void:
	if muted == bgm_muted:
		return
	bgm_muted = muted
	AudioBgmMixer.update_bgm_gate(self)

func toggle_bgm_mute() -> bool:
	set_bgm_muted(not bgm_muted)
	return bgm_muted

func toggle_mute_all() -> bool:
	var muted: bool = not (bgm_muted and sfx_muted)
	set_bgm_muted(muted)
	set_sfx_muted(muted)
	return muted

func set_bgm_volume_db(db: float) -> void:
	if not is_finite(db):
		return
	bgm_volume_db = db
	AudioBgmMixer.mix_bgm(self)

func set_bgm_duck(active: bool) -> void:
	AudioBgmMixer.set_bgm_duck(self, active)

func set_domain_mix(cutin: bool = false, clash: bool = false) -> void:
	AudioBgmMixer.set_domain_mix(self, cutin, clash)

func _refresh_duck() -> void:
	AudioBgmMixer.refresh_duck(self)

func reset_combat_mix() -> void:
	_kill_tween(_duck)
	_duck = null
	_domain_ducked = false
	_cutin_active = false
	_clash_active = false
	AudioBgmMixer.set_duck(0.0, self)
	reset_ko_slowmo()
	_cancel_clash_echo()
	_impact_runs.clear()
	_last_sfx_ms.clear()
	_melee_step = 0
	_melee_frame = -1
	for voice: SfxVoice in _players:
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
	for player: AudioStreamPlayer in [bgm_player, _outgoing]:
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
	for stream: Variant in _tracks.values() + _streams.values():
		if is_instance_valid(stream):
			pending.append(weakref(stream))
	stop_all_audio()
	if not _mix_bus.is_empty():
		var idx: int = AudioServer.get_bus_index(_mix_bus)
		if idx > 0:
			AudioServer.remove_bus(idx)
		_mix_bus = &""
	_players.clear()
	bgm_player = null
	_outgoing = null
	_last_sfx_ms.clear()
	var deadline: int = Time.get_ticks_msec() + 60
	for ref: WeakRef in pending:
		while ref.get_ref() != null and Time.get_ticks_msec() < deadline:
			OS.delay_msec(1)
