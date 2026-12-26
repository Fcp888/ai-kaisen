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
var _gain: float = 0.0
var _out_gain: float = 0.0

const SFX_LIST := [
	"whoosh_light", "whoosh_heavy", "hit_light", "hit_heavy",
	"skill_whale", "impact_whale", "skill_fengjin", "impact_fengjin",
	"skill_domain", "impact_domain", "skill_star", "skill_supernova",
	"dodge", "shield", "buff", "ui_click", "ko",
	"climb_step", "mantle", "jump_pad", "pillar_break", "pickup_orb"
]

func _ready() -> void:
	_setup_bgm()
	for sfx in SFX_LIST:
		var path := "res://assets/audio/%s.wav" % sfx
		if ResourceLoader.exists(path):
			_streams[sfx] = load(path)
	for i in range(18):
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)

func play(sfx: String, volume_db: float = 0.0, pitch_jitter: float = 0.06) -> void:
	_play_sound(sfx, volume_db, pitch_jitter, 1.0)

func play_perfect_dodge() -> void:
	_play_sound("dodge", -1.5, 0.0, 1.28)
	_play_sound("buff", -13.0, 0.0, 1.42)

func play_round_start() -> void:
	_play_sound("shield", -2.0, 0.0, 0.86)
	_play_sound("ui_click", -7.0, 0.0, 1.16)

func play_ko_impact() -> void:
	_play_sound("ko", -2.0, 0.0, 1.0)
	_play_sound("hit_heavy", -5.0, 0.0, 0.68)

func play_ui(kind: String) -> void:
	var pitch := 1.0
	match kind:
		"hover": pitch = 1.12
		"confirm": pitch = 1.04
		"cancel": pitch = 0.95
		"error": pitch = 0.86
	_play_sound("ui_click", -9.0 if kind == "hover" else -1.5, 0.0, pitch)

func _play_sound(sfx: String, volume_db: float, pitch_jitter: float, pitch: float) -> void:
	if sfx_muted or not _streams.has(sfx):
		return
	var target: AudioStreamPlayer = null
	for p in _players:
		if not p.playing:
			target = p
			break
	if target == null:
		target = _players[0]
	target.process_mode = PROCESS_MODE_ALWAYS if sfx == "ui_click" else PROCESS_MODE_INHERIT
	target.stream = _streams[sfx]
	target.volume_db = volume_db + sfx_volume_db + linear_to_db(max(master_volume, 0.01))
	if pitch_jitter > 0.0:
		target.pitch_scale = 1.0 + randf_range(-pitch_jitter, pitch_jitter)
	else:
		target.pitch_scale = pitch
	target.play()

func set_sfx_muted(muted: bool) -> void:
	sfx_muted = muted
	if muted:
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
		if music == null:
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
	var level := -100.0 if bgm_muted else bgm_volume_db + _duck_factor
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
	if not _tracks.has(key) or (current_bgm == key and bgm_player.playing):
		return
	var music: AudioStreamWAV = _tracks[key]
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

func set_bgm_volume_db(db: float) -> void:
	bgm_volume_db = db
	_mix_bgm()

func _set_duck(value: float) -> void:
	_duck_factor = value
	_mix_bgm()

func set_bgm_duck(active: bool) -> void:
	if _duck != null:
		_duck.kill()
	_duck = create_tween()
	_duck.tween_method(_set_duck, _duck_factor, -7.0 if active else 0.0, 0.2)

func stop_all_audio() -> void:
	if _fade != null:
		_fade.kill()
		_fade = null
	if _duck != null:
		_duck.kill()
		_duck = null
	for player in _players:
		player.stop()
		player.stream = null
	for player in [bgm_player, _outgoing]:
		if player != null:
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
		pending.append(weakref(stream))
	stop_all_audio()
	var deadline := Time.get_ticks_msec() + 60
	for ref in pending:
		while ref.get_ref() != null and Time.get_ticks_msec() < deadline:
			OS.delay_msec(1)
