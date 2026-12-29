extends Node
## Run this scene in four processes with -- --role=host|c2|c3|c4.
## Reliable test RPCs only coordinate checks. NetworkManager owns all game traffic.

const CHARS := {"host": "whale", "c2": "claude", "c3": "chatgpt", "c4": "gemini"}
const PORT := GameState.DEFAULT_PORT
const AUDIO_DRAIN_MS := 500
var role := "host"
var stage := "cyber_tower"
var format_name := "4p"
var fmt := GameState.MatchFormat.FFA_4P
var started_at := 0
var connected_at := -1
var config_count := 0
var rtt := -1
var phase := "lobby"
var snapshot := {}
var ready_peers := {}
var matched := {}
var survivors := {}
var leaving_id := 0
var finish_at := 0

func _ready() -> void:
	started_at = Time.get_ticks_msec()
	var args := {}
	for arg in OS.get_cmdline_user_args():
		var pair := arg.trim_prefix("--").split("=", true, 1)
		if pair.size() == 2:
			args[pair[0]] = pair[1]
	role = args.get("role", role)
	if role == "server":
		role = "host"
	stage = args.get("stage", stage)
	format_name = args.get("fmt", format_name)
	if not CHARS.has(role) or args.get("char", CHARS.get(role)) != CHARS.get(role):
		return _fail("invalid role/character %s" % args)
	if not GameState.STAGE_META.has(stage) or format_name not in ["4p", "2v2"]:
		return _fail("invalid stage/format %s/%s" % [stage, format_name])
	if format_name == "2v2":
		fmt = GameState.MatchFormat.TEAM_2V2
	if args.get("port", str(PORT)) != str(PORT):
		_log("requested port %s ignored: start_host fixes port %d" % [args.port, PORT])
	NetworkManager.match_config_changed.connect(_config)
	NetworkManager.ping_updated.connect(_ping)
	NetworkManager.start_match_signal.connect(_match)
	NetworkManager.peer_disconnected_game.connect(_disconnected)
	NetworkManager.connection_failed_game.connect(func(): _fail(NetworkManager.last_error_msg))
	GameState.local_char_id = CHARS[role]
	var err: Error
	if role == "host":
		err = NetworkManager.start_host("Stress4P")
		if err == OK:
			NetworkManager.set_match_config(stage, fmt, GameState.DomainBarrierMode.OPEN, GameState.ArenaScaleMode.STANDARD)
	else:
		err = NetworkManager.join_host("127.0.0.1", PORT)
	if err != OK:
		_fail("ENet port %d: %s" % [PORT, error_string(err)])

func _config(id: String, mode: int) -> void:
	if id != stage or mode != fmt:
		return _fail("config got %s/%d expected %s/%d" % [id, mode, stage, fmt])
	config_count += 1
	# 不对称组合能查出两个枚举参数传反；首次入房必须收到开房时的非默认配置。
	if config_count == 1 and not _modes_match(GameState.DomainBarrierMode.OPEN, GameState.ArenaScaleMode.STANDARD):
		_fail("wrong join config")
	elif config_count == 2 and not _modes_match(GameState.DomainBarrierMode.CLOSED, GameState.ArenaScaleMode.GIANT):
		_fail("wrong room mode change")

func _modes_match(barrier := GameState.DomainBarrierMode.OPEN, scale := GameState.ArenaScaleMode.GIANT) -> bool:
	return GameState.domain_barrier_mode == barrier and GameState.arena_scale_mode == scale

func _ping(ms: int) -> void:
	if ms < 0:
		return _fail("negative RTT %d" % ms)
	if connected_at >= 0 and Time.get_ticks_msec() - connected_at >= 1200:
		rtt = ms

func _lobby_valid() -> bool:
	var peers := NetworkManager.lobby_peers
	var me := multiplayer.get_unique_id()
	if peers.size() != 4 or not peers.has(1) or not peers.has(me):
		return false
	var chars := CHARS.values()
	var slots := [0, 1, 2, 3]
	for id in peers:
		chars.erase(peers[id].char)
		slots.erase(peers[id].slot)
	return chars.is_empty() and slots.is_empty() and peers[1].char == "whale" and peers[me].char == CHARS[role]

func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if now - started_at >= 14000:
		return _fail("14s timeout phase=%s configs=%d RTT=%d pings=%s lobby=%s ready=%s matched=%s" % [
			phase, config_count, rtt, NetworkManager.peer_pings, NetworkManager.lobby_peers, ready_peers.keys(), matched.keys()])
	if phase == "closing":
		if now >= finish_at:
			_finish()
		return
	if role == "host" and phase == "departed" and survivors.size() == 2:
		phase = "closing"
		finish_at = now + 600
		_release.rpc()
		return
	if role == "host" and phase == "config replay" and config_count >= 3:
		_check_replay.rpc()
		if phase == "match":
			NetworkManager.host_start_match()
		return
	if phase != "lobby":
		return
	if connected_at < 0 and (NetworkManager.is_client_connected or NetworkManager.lobby_peers.size() == 4):
		connected_at = now
	if config_count < 1 or rtt < 0 or not _lobby_valid():
		return
	if role != "host":
		snapshot = NetworkManager.lobby_peers.duplicate(true)
		phase = "config replay"
		_ready_for_match.rpc_id(1, snapshot)
	elif ready_peers.size() == 3:
		snapshot = NetworkManager.lobby_peers.duplicate(true)
		for id in snapshot:
			if id == 1:
				continue
			if ready_peers.get(id) != snapshot:
				return _fail("peer %d lobby differs: %s vs %s" % [id, ready_peers.get(id), snapshot])
			if NetworkManager.peer_pings.get(id, -1) < 0:
				return
		phase = "config replay"
		NetworkManager.set_room_modes(GameState.DomainBarrierMode.CLOSED, GameState.ArenaScaleMode.GIANT)
		# 模拟菜单在房间满员、UDP 停播时直接切换开放领域。
		GameState.domain_barrier_mode = GameState.DomainBarrierMode.OPEN

@rpc("any_peer", "reliable")
func _ready_for_match(peers: Dictionary) -> void:
	if role == "host":
		ready_peers[multiplayer.get_remote_sender_id()] = peers

# Ordered before the start RPC so match initialization cannot mask a missing config.
@rpc("authority", "call_local", "reliable")
func _check_replay() -> void:
	if phase != "config replay" or config_count < 3 or not _modes_match():
		return _fail("lobby signals=%d barrier=%d scale=%d" % [config_count, GameState.domain_barrier_mode, GameState.arena_scale_mode])
	if not NetworkManager.get_status_badge_text().contains("4/4"):
		return _fail("full lobby badge=" + NetworkManager.get_status_badge_text())
	_log("lobby OPEN/GIANT 4/4")
	phase = "match"

func _match(_p1: String, _p2: String) -> void:
	if phase != "match" or GameState.selected_stage_id != stage or GameState.match_format != fmt:
		return _fail("unexpected start phase=%s config=%s/%d count=%d" % [phase, GameState.selected_stage_id, GameState.match_format, config_count])
	if not _modes_match():
		return _fail("start barrier=%d scale=%d" % [GameState.domain_barrier_mode, GameState.arena_scale_mode])
	var roster := GameState.get_match_roster()
	var teams := [0, 0, 1, 1] if format_name == "2v2" else [0, 1, 2, 3]
	if roster.size() != 4 or NetworkManager.lobby_peers != snapshot:
		return _fail("start roster=%s lobby=%s expected=%s" % [roster, NetworkManager.lobby_peers, snapshot])
	var chars := []
	for i in range(4):
		var f := roster[i]
		var entry: Dictionary = snapshot.get(f.peer_id, {})
		if f.slot != i or f.is_ai != false or f.team != teams[i] or entry.get("slot") != i or entry.get("char") != f.char_id:
			return _fail("slot %d got %s expected team=%d lobby=%s" % [i, f, teams[i], snapshot])
		chars.append(f.char_id)
		if f.char_id == CHARS.c4:
			leaving_id = f.peer_id
	_log("%s/%s RTT=%dms human slots=%s teams=%s" % [stage, format_name, rtt, chars, teams])
	var builder := ArenaBuilder.new()
	add_child(builder)
	AudioManager.stop_bgm(0.0)  # 建场会自动播放，尽早让混音线程释放资源。
	if builder.current_stage_id != stage or not is_finite(builder.arena_radius) or builder.arena_radius <= 40.0:
		return _fail("built stage=%s radius=%.2f" % [builder.current_stage_id, builder.arena_radius])
	_log("match OPEN/GIANT arena_radius=%.2f" % builder.arena_radius)
	phase = "validated"
	if role != "host":
		_match_ok.rpc_id(1)

@rpc("any_peer", "reliable")
func _match_ok() -> void:
	if role != "host" or phase != "validated":
		return
	matched[multiplayer.get_remote_sender_id()] = true
	if matched.size() == 3:
		phase = "disconnect"
		_leave.rpc_id(leaving_id)

@rpc("authority", "reliable")
func _leave() -> void:
	if role != "c4" or phase != "validated":
		return _fail("unexpected leave")
	_finish.call_deferred()

func _disconnected(id: int) -> void:
	if phase == "done" or (phase == "closing" and id != leaving_id):
		return
	if id != leaving_id or phase != ("disconnect" if role == "host" else "validated"):
		return _fail("unexpected disconnect %d during %s: %s" % [id, phase, NetworkManager.last_error_msg])
	var expected := snapshot.duplicate(true)
	expected.erase(id)
	var pings := NetworkManager.peer_pings
	var remote := NetworkManager.remote_peer_id
	if NetworkManager.lobby_peers != expected or not NetworkManager.get_status_badge_text().contains("3/4"):
		return _fail("departure lobby=%s badge=%s" % [NetworkManager.lobby_peers, NetworkManager.get_status_badge_text()])
	for peer_id in pings:
		if not expected.has(peer_id) or peer_id == multiplayer.get_unique_id() or pings[peer_id] < 0:
			return _fail("invalid pings=%s" % pings)
	if pings.get(remote, -1) != NetworkManager.current_ping_ms or (role == "host" and pings.size() != 2):
		return _fail("remaining pings=%s remote=%d" % [pings, remote])
	var roster := GameState.get_match_roster()
	for peer_id in snapshot:
		var slot: int = snapshot[peer_id].slot
		if roster[slot].peer_id != (0 if peer_id == id else peer_id):
			return _fail("stale slot %d roster=%s" % [slot, roster])
	_log("peer_disconnected_game c4=%d remaining=3 stale_pings=0" % id)
	phase = "departed"
	if role != "host":
		_departure_ok.rpc_id(1)

@rpc("any_peer", "reliable")
func _departure_ok() -> void:
	var sender := multiplayer.get_remote_sender_id()
	if role == "host" and phase == "departed" and NetworkManager.lobby_peers.has(sender):
		survivors[sender] = true

@rpc("authority", "reliable")
func _release() -> void:
	if phase != "departed":
		return _fail("release before departure")
	phase = "closing"
	finish_at = Time.get_ticks_msec() + (250 if role == "c2" else 30)

func _log(message: String) -> void:
	print("[LAN4 %s] %s" % [role.to_upper(), message])

func _fail(reason: String) -> void:
	_finish(reason)

func _finish(reason: String = "") -> void:
	if phase == "done":
		return
	phase = "done"
	set_process(false)
	# RPC 内不能直接拆 peer。先排入断开请求，C4 的混音回收不阻塞其余三端验证离房。
	NetworkManager.close_connection.call_deferred()
	for child in get_children():
		if child is ArenaBuilder:
			child.queue_free()
	AudioManager.stop_all_audio()
	# Dummy 驱动的 WAV playback 在混音线程异步释放。无头帧率不固定，按真实时间等，
	# 并至少跨过两个空闲帧，确保断开与场景删除队列都已处理。
	var tree := get_tree()
	var release_until := Time.get_ticks_msec() + AUDIO_DRAIN_MS
	await tree.process_frame
	await tree.process_frame
	while Time.get_ticks_msec() < release_until:
		await tree.process_frame
	_log("RESULT=PASS" if reason.is_empty() else "RESULT=FAIL " + reason)
	tree.quit(0 if reason.is_empty() else 1)
