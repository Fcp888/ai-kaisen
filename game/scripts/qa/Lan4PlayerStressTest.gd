extends Node
## Run this scene in four processes with -- --role=host|c2|c3|c4.
## Reliable test RPCs only coordinate checks. NetworkManager owns all game traffic.

const CHARS := {"host": "whale", "c2": "claude", "c3": "chatgpt", "c4": "gemini"}
const PORT := GameState.DEFAULT_PORT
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
	NetworkManager.connection_failed_game.connect(func(): _fail("connection failed"))
	GameState.local_char_id = CHARS[role]
	var err: Error
	if role == "host":
		err = NetworkManager.start_host("Stress4P")
		if err == OK:
			NetworkManager.set_match_config(stage, fmt)
	else:
		err = NetworkManager.join_host("127.0.0.1", PORT)
	if err != OK:
		_fail("ENet port %d: %s" % [PORT, error_string(err)])

func _config(id: String, mode: int) -> void:
	if id != stage or mode != fmt:
		return _fail("config got %s/%d expected %s/%d" % [id, mode, stage, fmt])
	config_count += 1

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
	if phase == "departed":
		var peers := NetworkManager.lobby_peers
		if peers.size() != 3 or peers.has(leaving_id):
			return _fail("after c4 departure lobby=%s" % peers)
		_log("peer_disconnected_game c4=%d remaining=3" % leaving_id)
		phase = "closing"
		finish_at = now + 600
		_release.rpc()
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
			if snapshot[id].char == CHARS.c4:
				leaving_id = id
		phase = "match"
		NetworkManager.set_match_config(stage, fmt)
		_check_replay.rpc()
		NetworkManager.host_start_match()

@rpc("any_peer", "reliable")
func _ready_for_match(peers: Dictionary) -> void:
	if role == "host":
		ready_peers[multiplayer.get_remote_sender_id()] = peers

# Ordered before the start RPC so match initialization cannot mask a missing config.
@rpc("authority", "reliable")
func _check_replay() -> void:
	if phase != "config replay" or config_count < 2:
		return _fail("missing config replay, signals=%d" % config_count)
	phase = "match"

func _match(_p1: String, _p2: String) -> void:
	if phase != "match" or config_count < 2 or GameState.selected_stage_id != stage or GameState.match_format != fmt:
		return _fail("unexpected start phase=%s config=%s/%d count=%d" % [phase, GameState.selected_stage_id, GameState.match_format, config_count])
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
	_log("%s/%s RTT=%dms human slots=%s teams=%s" % [stage, format_name, rtt, chars, teams])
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
	if phase in ["done", "closing"]:
		return
	if role == "host" and phase == "disconnect" and id == leaving_id:
		phase = "departed"
	elif role == "host" or phase != "validated" or id == 1:
		_fail("unexpected disconnect %d during %s" % [id, phase])

@rpc("authority", "reliable")
func _release() -> void:
	if phase != "validated":
		return _fail("release before match")
	phase = "closing"
	finish_at = Time.get_ticks_msec() + (250 if role == "c2" else 30)

func _log(message: String) -> void:
	print("[LAN4 %s] %s" % [role.to_upper(), message])

func _fail(reason: String) -> void:
	_finish(reason)

func _finish(reason := "") -> void:
	if phase == "done":
		return
	phase = "done"
	set_process(false)
	_log("RESULT=PASS" if reason.is_empty() else "RESULT=FAIL " + reason)
	NetworkManager.close_connection.call_deferred()
	get_tree().quit(0 if reason.is_empty() else 1)
