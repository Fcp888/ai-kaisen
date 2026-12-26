extends Node
## 立体声战斗音效管理器（池化并发播放 + 自动加载本地 wav）

var _streams: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var master_volume: float = 0.85

const SFX_LIST := [
	"whoosh_light", "whoosh_heavy", "hit_light", "hit_heavy",
	"skill_whale", "impact_whale", "skill_fengjin", "impact_fengjin",
	"skill_domain", "impact_domain", "skill_star", "skill_supernova",
	"dodge", "shield", "buff", "ui_click", "ko",
	"climb_step", "mantle", "jump_pad", "pillar_break", "pickup_orb"
]

func _ready() -> void:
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
