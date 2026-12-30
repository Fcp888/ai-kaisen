extends RefCounted
## BGM 双轨交叉淡入淡出、暂停/失焦门控、领域/KO 统一压低包络与 KO 慢放变调模块。


static func setup_bgm(am: Node) -> void:
	var bgm: AudioStreamPlayer = AudioStreamPlayer.new()
	var outgoing: AudioStreamPlayer = AudioStreamPlayer.new()
	am.bgm_player = bgm
	am._outgoing = outgoing
	for player: AudioStreamPlayer in [bgm, outgoing]:
		# 先淡出再暂停。SceneTree 的暂停通知由管理器接收，播放器不抢先截断。
		player.process_mode = Node.PROCESS_MODE_ALWAYS
		player.bus = am._mix_bus
		am.add_child(player)
	am._gate = 0.0 if bool(am._app_paused) or bool(am._unfocused) or bool(am.bgm_muted) or not am.can_process() else 1.0
	var tracks: Dictionary = am._tracks
	# 舞台 BGM 清单由 GameState.STAGE_META 驱动：新增舞台放入 STAGE_META + 提供 bgm_<id>.wav 即自动加载。
	for track_item: Variant in ["menu"] + GameState.STAGE_META.keys():
		var track: String = str(track_item)
		var path: String = "res://assets/audio/bgm_%s.wav" % track
		if not ResourceLoader.exists(path):
			continue
		var music: AudioStreamWAV = load(path) as AudioStreamWAV
		if music == null or music.get_length() <= 0.0:
			continue
		music.loop_begin = 0
		# Imported WAVs may be compressed. Loop points use decoded frames.
		music.loop_end = roundi(music.get_length() * music.mix_rate)
		music.loop_mode = AudioStreamWAV.LOOP_FORWARD
		tracks[track] = music
	if tracks.has("star_temple"):
		tracks.get_or_add("frost_citadel", tracks["star_temple"])


static func bgm_ready(am: Node) -> bool:
	return not bool(am._released) and am.is_inside_tree() and not am.is_queued_for_deletion() \
			and is_instance_valid(am.bgm_player) and is_instance_valid(am._outgoing)


static func set_gate(value: float, am: Node) -> void:
	am._gate = value
	mix_bgm(am)


static func pause_music(am: Node, paused: bool) -> void:
	if is_instance_valid(am.bgm_player) and am.bgm_player.has_stream_playback():
		am.bgm_player.stream_paused = paused
	if is_instance_valid(am._outgoing) and am._outgoing.has_stream_playback():
		am._outgoing.stream_paused = paused


static func finish_gate(am: Node) -> void:
	am._gate_tween = null
	if bgm_ready(am):
		pause_music(am, bool(am._app_paused) or bool(am._unfocused) or not am.can_process())


static func update_bgm_gate(am: Node) -> void:
	if not bgm_ready(am):
		return
	am._kill_tween(am._gate_tween)
	# Android 的暂停与失焦可能分开到达，后台不能依赖下一帧才能静音。
	var suspended: bool = bool(am._app_paused) or bool(am._unfocused)
	var goal: float = 0.0 if suspended or bool(am.bgm_muted) or not am.can_process() else 1.0
	var cur_gate: float = float(am._gate)
	if suspended or is_equal_approx(cur_gate, goal) or (am.bgm_player.stream == null and am._outgoing.stream == null):
		set_gate(goal, am)
		finish_gate(am)
		return
	if am.can_process():
		pause_music(am, false)
	var gate_tween: Tween = am._mix_tween()
	gate_tween.tween_method(set_gate.bind(am), cur_gate, goal, 0.08)
	gate_tween.tween_callback(finish_gate.bind(am))
	am._gate_tween = gate_tween


static func mix_bgm(am: Node) -> void:
	if not bgm_ready(am):
		return
	var level: float = float(am.bgm_volume_db) + float(am._duck_factor)
	var gate: float = float(am._gate)
	am.bgm_player.volume_db = level + linear_to_db(maxf(gate * float(am._gain), 0.00001))
	am._outgoing.volume_db = level + linear_to_db(maxf(gate * float(am._out_gain), 0.00001))


static func set_gains(progress: float, initial: float, previous: float, goal: float, am: Node) -> void:
	am._gain = lerpf(initial, goal, progress)
	am._out_gain = previous * (1.0 - progress)
	mix_bgm(am)


static func finish_fade(am: Node) -> void:
	am._fade = null
	if not bgm_ready(am):
		return
	am._outgoing.stop()
	am._outgoing.stream = null
	if str(am.current_bgm).is_empty():
		am.bgm_player.stop()
		am.bgm_player.stream = null


static func start_current_track(am: Node) -> void:
	var key: String = str(am.current_bgm)
	if not bgm_ready(am) or not am._tracks.has(key):
		return
	swap_players(am)
	am.bgm_player.stop()
	am.bgm_player.stream = am._tracks[key]
	am._gain = 0.0
	mix_bgm(am)
	am.bgm_player.play()
	am.bgm_player.stream_paused = bool(am._app_paused) or bool(am._unfocused) or not am.can_process()


static func fade_to(am: Node, goal: float, seconds: float, replace_track: bool = false) -> void:
	am._kill_tween(am._fade)
	am._fade = null
	if not is_finite(seconds) or seconds <= 0.0:
		if replace_track:
			start_current_track(am)
		set_gains(1.0, float(am._gain), float(am._out_gain), goal, am)
		finish_fade(am)
		return
	if replace_track and float(am._out_gain) <= 0.0:
		start_current_track(am)
		replace_track = false
	var fade: Tween = am._mix_tween()
	var initial: float = float(am._gain)
	var previous: float = float(am._out_gain)
	if replace_track:
		# A→B 途中请求 C，先将较轻一路平滑让给 C。过渡计入调用方的总时长。
		var release_sec: float = minf(0.05, seconds * 0.25)
		previous = initial + previous
		fade.tween_method(set_gains.bind(initial, float(am._out_gain), previous, am), 0.0, 1.0, release_sec)
		fade.tween_callback(start_current_track.bind(am))
		initial = 0.0
		seconds -= release_sec
	fade.tween_method(set_gains.bind(initial, previous, goal, am), 0.0, 1.0, seconds)
	fade.tween_callback(finish_fade.bind(am))
	am._fade = fade


static func swap_players(am: Node) -> void:
	var prior: AudioStreamPlayer = am.bgm_player
	am.bgm_player = am._outgoing
	am._outgoing = prior
	var prior_gain: float = float(am._gain)
	am._gain = float(am._out_gain)
	am._out_gain = prior_gain


static func play_bgm(am: Node, track: String, fade_sec: float = 0.5) -> void:
	var key: String = track.trim_prefix("bgm_").trim_suffix(".wav")
	var music: AudioStreamWAV = am._tracks.get(key) as AudioStreamWAV
	if not bgm_ready(am):
		return
	# 场地重建可能请求同一首曲目。必须在同曲早退前清除上一局的压低和变调。
	if key == "menu" or GameState.STAGE_META.has(key):
		am.reset_combat_mix()
	if music == null:
		return
	if bool(am._app_paused) or bool(am._unfocused):
		am._pending_track = key
		am._pending_fade = fade_sec
		return
	var cur_fade: Tween = am._fade
	if am._tracks.get(str(am.current_bgm)) == music and am.bgm_player.has_stream_playback() and (
			float(am._gain) >= 1.0 or (fade_sec > 0.0 and is_instance_valid(cur_fade) and cur_fade.is_valid())):
		am.current_bgm = key
		return
	am.current_bgm = key
	if am._outgoing.has_stream_playback() and am._outgoing.stream == music:
		swap_players(am)
	elif not am.bgm_player.has_stream_playback() or am.bgm_player.stream != music:
		if float(am._gain) < float(am._out_gain):
			swap_players(am)
		fade_to(am, 1.0, fade_sec, true)
		return
	fade_to(am, 1.0, fade_sec)


static func stop_bgm(am: Node, fade_sec: float = 0.4) -> void:
	am._pending_track = ""
	am._pending_fade = 0.0
	if not bgm_ready(am):
		return
	am.current_bgm = ""
	fade_to(am, 0.0, fade_sec)


static func set_duck(value: float, am: Node) -> void:
	am._duck_factor = clampf(value, -9.0, 0.0) if is_finite(value) else 0.0
	mix_bgm(am)


static func set_bgm_duck(am: Node, active: bool) -> void:
	if not bgm_ready(am):
		return
	am._domain_ducked = active
	if not active:
		am._cutin_active = false
		am._clash_active = false
		set_ko_slowmo(am, false)
	refresh_duck(am)


## 普通展开、横幅/视频、对顶与 KO 共享一条包络，重触发从当前 dB 平滑接续。
static func set_domain_mix(am: Node, cutin: bool = false, clash: bool = false) -> void:
	if not bgm_ready(am) or (bool(am._cutin_active) == cutin and bool(am._clash_active) == clash):
		return
	am._cutin_active = cutin
	am._clash_active = clash
	refresh_duck(am)


static func refresh_duck(am: Node) -> void:
	if not bgm_ready(am):
		return
	am._kill_tween(am._duck)
	am._duck = null
	var goal: float = 0.0
	var hold: float = 0.0
	if bool(am._ko_active):
		goal = -9.0
		hold = 1.10
	elif bool(am._clash_active):
		goal = -7.5
		hold = 5.1
	elif bool(am._cutin_active):
		goal = -6.5
		hold = 6.1
	elif bool(am._domain_ducked):
		goal = -3.5
		hold = 6.1
	var cur_duck: float = float(am._duck_factor)
	if is_zero_approx(goal) and is_zero_approx(cur_duck):
		set_duck(0.0, am)
		return
	var duck: Tween = am._mix_tween()
	var attack: float = 0.045 if bool(am._ko_active) else 0.085
	duck.tween_method(set_duck.bind(am), cur_duck, goal, attack if goal < cur_duck else 0.32)
	if hold > 0.0:
		# 正常结束由场景立即换挡。场景中断、视频未回调等情况仍有有限时长的自动恢复。
		duck.tween_interval(hold)
		duck.tween_method(set_duck.bind(am), goal, 0.0, 0.36)
	duck.finished.connect(func() -> void: am._duck = null)
	am._duck = duck


static func set_ko_slowmo(am: Node, active: bool) -> void:
	if active == bool(am._ko_active) or not bgm_ready(am):
		return
	am._ko_active = active
	am._kill_tween(am._pitch_tween)
	var pitch_tween: Tween = am._mix_tween()
	pitch_tween.tween_method(set_ko_mix.bind(am), float(am._ko_mix), 1.0 if active else 0.0, 0.14 if active else 0.15)
	pitch_tween.finished.connect(func() -> void: am._pitch_tween = null)
	am._pitch_tween = pitch_tween


## 强制复位 KO 慢放：不依赖 Tween 走完，立即把 BGM / 过渡声道 / 全部 SFX 音高拉回基准。
## 供快速重开、切回大厅与退树兜底调用，确保 pitch_scale 不会卡在 0.72。
static func reset_ko_slowmo(am: Node) -> void:
	am._ko_active = false
	am._kill_tween(am._pitch_tween)
	am._pitch_tween = null
	set_ko_mix(0.0, am)
	for player: AudioStreamPlayer in am._players:
		if is_instance_valid(player):
			player.pitch_scale = float(player.base_pitch)


static func set_ko_mix(value: float, am: Node) -> void:
	var clamped: float = clampf(value, 0.0, 1.0) if is_finite(value) else 0.0
	am._ko_mix = clamped
	var music_pitch: float = lerpf(1.0, 0.72, clamped)
	if is_instance_valid(am.bgm_player):
		am.bgm_player.pitch_scale = music_pitch
	if is_instance_valid(am._outgoing):
		am._outgoing.pitch_scale = music_pitch
	for player: AudioStreamPlayer in am._players:
		if is_instance_valid(player) and str(player.sfx_id) != "ui_click" and player.has_stream_playback():
			player.pitch_scale = float(player.base_pitch) * lerpf(1.0, 0.90, clamped)
