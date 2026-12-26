extends Node
## 立体声战斗音效管理器（池化并发播放 + 自动加载本地 wav）

var _streams: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var master_volume: float = 0.85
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
	if not _streams.has(sfx):
		return
	var target: AudioStreamPlayer = null
	for p in _players:
		if not p.playing:
			target = p
			break
	if target == null:
		target = _players[0]
	target.stream = _streams[sfx]
	target.volume_db = volume_db + linear_to_db(max(master_volume, 0.01))
	if pitch_jitter > 0.0:
		target.pitch_scale = 1.0 + randf_range(-pitch_jitter, pitch_jitter)
	else:
		target.pitch_scale = 1.0
	target.play()

func _setup_bgm() -> void:
	bgm_player = AudioStreamPlayer.new()
	_outgoing = AudioStreamPlayer.new()
	add_child(bgm_player)
	add_child(_outgoing)
	for track in ["menu", "star_temple", "sky_islands", "cyber_tower"]:
		var path := "res://assets/audio/bgm_%s.wav" % track
		if not ResourceLoader.exists(path):
			continue
		var music := load(path) as AudioStreamWAV
		if music == null:
			continue
		music.loop_begin = 0
		music.loop_end = int(music.data.size() / 2)
		music.loop_mode = AudioStreamWAV.LOOP_FORWARD
		_tracks[track] = music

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
