extends Node
## 立体声战斗音效管理器（池化并发播放 + 自动加载本地 wav）

var _streams: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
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
var _pitch_tween: Tween
var _clash_echo: Tween
var _ko_mix := 0.0
var _ko_active := false
var _base_pitch: Dictionary = {}
var _gain: float = 0.0
var _out_gain: float = 0.0
var _last_sfx_ms: Dictionary = {}
var _app_paused := false
var _unfocused := false
var _pending_track := ""
var _pending_fade := 0.0

const SFX_LIST := [
	"whoosh_light", "whoosh_heavy", "hit_light", "hit_heavy",
	"skill_whale", "impact_whale", "skill_fengjin", "impact_fengjin",
	"skill_domain", "impact_domain", "skill_star", "skill_supernova",
	"dodge", "shield", "buff", "ui_click", "ko",
	"climb_step", "mantle", "jump_pad", "pillar_break", "pickup_orb"
]
const SFX_THROTTLE_MS := 35
const THROTTLED_SFX := {
	"hit_light": true, "hit_heavy": true,
	"whoosh_light": true, "whoosh_heavy": true,
	"climb_step": true, "ui_click": true,
}

func _ready() -> void:
	_setup_bgm()
	for sfx in SFX_LIST:
		var path := "res://assets/audio/%s.wav" % sfx
		if ResourceLoader.exists(path):
			var sound := load(path) as AudioStreamWAV
			if sound != null and sound.get_length() > 0.0:
				_streams[sfx] = sound
	for i in range(12 if OS.has_feature("mobile") else 18):
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)

func _notification(what: int) -> void:
	var was_suspended := _app_paused or _unfocused
	match what:
		NOTIFICATION_APPLICATION_PAUSED: _app_paused = true
		NOTIFICATION_APPLICATION_RESUMED: _app_paused = false
		NOTIFICATION_APPLICATION_FOCUS_OUT: _unfocused = true
		NOTIFICATION_APPLICATION_FOCUS_IN: _unfocused = false
		_: return
	var suspended := _app_paused or _unfocused
	if suspended == was_suspended or not is_instance_valid(bgm_player):
		return
	if suspended:
		_cancel_clash_echo()
		for player in _players:
			player.stop()
	_mix_bgm()
	for player in [bgm_player, _outgoing]:
		if player.stream != null:
			player.stream_paused = suspended or not player.can_process()
	if not suspended and not _pending_track.is_empty():
		var track := _pending_track
		_pending_track = ""
		play_bgm(track, _pending_fade)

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
	if active == _ko_active or not is_inside_tree():
		return
	_ko_active = active
	if _pitch_tween != null:
		_pitch_tween.kill()
	_pitch_tween = create_tween().set_ignore_time_scale(true).set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_pitch_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_pitch_tween.tween_method(_set_ko_mix, _ko_mix, 1.0 if active else 0.0, 0.14 if active else 0.15)

func _set_ko_mix(value: float) -> void:
	_ko_mix = value
	var music_pitch := lerpf(1.0, 0.72, value)
	if is_instance_valid(bgm_player):
		bgm_player.pitch_scale = music_pitch
	if is_instance_valid(_outgoing):
		_outgoing.pitch_scale = music_pitch
	for player in _players:
		if is_instance_valid(player) and _base_pitch.has(player):
			player.pitch_scale = _base_pitch[player] * lerpf(1.0, 0.90, value)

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
	if sfx_muted or _app_paused or _unfocused or not is_inside_tree():
		return
	_play_sound("hit_light", -3.0, 0.0, 1.36)
	_cancel_clash_echo()
	_clash_echo = create_tween().set_ignore_time_scale(true)
	_clash_echo.tween_callback(_play_sound.bind("shield", -5.0, 0.0, 1.26)).set_delay(0.038)

func _cancel_clash_echo() -> void:
	if is_instance_valid(_clash_echo) and _clash_echo.is_valid():
		_clash_echo.kill()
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
	_play_sound("hit_heavy" if heavy else "hit_light", bonus_db, 0.0, pitch)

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

func _play_sound(sfx: String, volume_db: float, pitch_jitter: float, pitch: float) -> bool:
	var sound := _streams.get(sfx) as AudioStream
	if sfx_muted or _app_paused or _unfocused or sound == null:
		return false
	if THROTTLED_SFX.has(sfx):
		var now_ms := Time.get_ticks_msec()
		if _last_sfx_ms.has(sfx) and now_ms - int(_last_sfx_ms[sfx]) < SFX_THROTTLE_MS:
			return false
	var target: AudioStreamPlayer = null
	# 留出 UI 和 KO 声道，满池时不截断正在播放的波形。
	var reserve := 0 if sfx in ["ui_click", "ko"] else 2
	for i in range(_players.size() - reserve):
		var p := _players[i]
		if not p.playing:
			target = p
			break
	if target == null:
		return false
	if THROTTLED_SFX.has(sfx):
		_last_sfx_ms[sfx] = Time.get_ticks_msec()
	target.process_mode = PROCESS_MODE_ALWAYS if sfx == "ui_click" else PROCESS_MODE_INHERIT
	target.stream = sound
	target.volume_db = volume_db + sfx_volume_db + linear_to_db(max(master_volume, 0.01))
	if pitch_jitter > 0.0:
		pitch = 1.0 + randf_range(-pitch_jitter, pitch_jitter)
	if sfx == "ui_click":
		_base_pitch.erase(target)
		target.pitch_scale = pitch
	else:
		_base_pitch[target] = pitch
		target.pitch_scale = pitch * lerpf(1.0, 0.90, _ko_mix)
	target.play()
	return true

func set_sfx_muted(muted: bool) -> void:
	sfx_muted = muted
	if muted:
		_cancel_clash_echo()
		for player in _players:
			player.stop()

func toggle_sfx_mute() -> bool:
	set_sfx_muted(not sfx_muted)
	return sfx_muted

func set_sfx_volume_db(db: float) -> void:
	var previous := sfx_volume_db
	sfx_volume_db = clampf(db, -30.0, 6.0)
	for player in _players:
		if player.playing:
			player.volume_db += sfx_volume_db - previous

func _setup_bgm() -> void:
	bgm_player = AudioStreamPlayer.new()
	_outgoing = AudioStreamPlayer.new()
	add_child(bgm_player)
	add_child(_outgoing)
	for track in ["menu", "star_temple", "sky_islands", "cyber_tower", "frost_citadel", "bamboo_valley"]:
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

func _mix_bgm() -> void:
	if bgm_player == null:
		return
	var level := -100.0 if bgm_muted or _app_paused or _unfocused else bgm_volume_db + _duck_factor
	bgm_player.volume_db = level + linear_to_db(maxf(_gain, 0.00001))
	_outgoing.volume_db = level + linear_to_db(maxf(_out_gain, 0.00001))

func _set_gains(progress: float, initial: float, previous: float, goal: float) -> void:
	_gain = lerpf(initial, goal, progress)
	_out_gain = previous * (1.0 - progress)
	_mix_bgm()

func _finish_fade() -> void:
	_outgoing.stop()
	if current_bgm.is_empty():
		bgm_player.stop()

func _fade_to(goal: float, seconds: float) -> void:
	if _fade != null:
		_fade.kill()
	if seconds <= 0.0:
		_set_gains(1.0, _gain, _out_gain, goal)
		_finish_fade()
		return
	_fade = create_tween()
	_fade.tween_method(_set_gains.bind(_gain, _out_gain, goal), 0.0, 1.0, seconds)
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
	if key == "menu":
		set_ko_slowmo(false)
	var music := _tracks.get(key) as AudioStreamWAV
	if music == null or not is_instance_valid(bgm_player):
		return
	if _app_paused or _unfocused:
		_pending_track = key
		_pending_fade = fade_sec
		return
	if not current_bgm.is_empty() and bgm_player.playing and bgm_player.stream == music:
		current_bgm = key
		return
	if _outgoing.playing and _outgoing.stream == music:
		_swap_players()
	elif not bgm_player.playing or bgm_player.stream != music:
		if _gain >= _out_gain:
			_swap_players()
		bgm_player.stop()
		bgm_player.stream = music
		_gain = 0.0
		_mix_bgm()
		bgm_player.play()
	current_bgm = key
	_fade_to(1.0, fade_sec)

func stop_bgm(fade_sec: float = 0.4) -> void:
	_pending_track = ""
	if bgm_player == null:
		return
	current_bgm = ""
	_fade_to(0.0, fade_sec)

func set_bgm_muted(muted: bool) -> void:
	bgm_muted = muted
	_mix_bgm()

func toggle_bgm_mute() -> bool:
	set_bgm_muted(not bgm_muted)
	return bgm_muted

func toggle_mute_all() -> bool:
	var muted := not (bgm_muted and sfx_muted)
	set_bgm_muted(muted)
	set_sfx_muted(muted)
	return muted

func set_bgm_volume_db(db: float) -> void:
	bgm_volume_db = db
	_mix_bgm()

func _set_duck(value: float) -> void:
	_duck_factor = value
	_mix_bgm()

func set_bgm_duck(active: bool) -> void:
	# ArenaMain 在 KO 结束和提前离场时都会解除压低。
	if not active:
		set_ko_slowmo(false)
	if _duck != null:
		_duck.kill()
	_duck = create_tween()
	_duck.tween_method(_set_duck, _duck_factor, -7.0 if active else 0.0, 0.2)

func stop_all_audio() -> void:
	_pending_track = ""
	_cancel_clash_echo()
	for tween in [_pitch_tween, _fade, _duck]:
		if is_instance_valid(tween) and tween.is_valid():
			tween.kill()
	_pitch_tween = null
	_fade = null
	_duck = null
	_ko_active = false
	_set_ko_mix(0.0)
	_base_pitch.clear()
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
	# 混音线程异步释放播放实例。只在仍有音频引用时等待，避免退出无限阻塞。
	var pending: Array[WeakRef] = []
	for stream in _tracks.values() + _streams.values():
		if is_instance_valid(stream):
			pending.append(weakref(stream))
	stop_all_audio()
	_players.clear()
	bgm_player = null
	_outgoing = null
	_last_sfx_ms.clear()
	var deadline := Time.get_ticks_msec() + 60
	for ref in pending:
		while ref.get_ref() != null and Time.get_ticks_msec() < deadline:
			OS.delay_msec(1)
