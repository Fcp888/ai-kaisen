extends Node
## 原生 ENet 局域网联机 + UDP 房间广播自动发现（同 WiFi / 热点即连！）

signal peer_connected_game(peer_id: int)
signal peer_disconnected_game(peer_id: int)
signal connection_failed_game()
signal rooms_updated(rooms: Array)
signal remote_char_selected(char_id: String)
signal start_match_signal(p1_char: String, p2_char: String)
signal ping_updated(ms: int)
signal lobby_updated(peers: Dictionary, stage_id: String, fmt: int)
signal match_config_changed(stage_id: String, fmt: int)

const DEFAULT_PORT := 27890
const RECENT_LAN_PATH := "user://lan_recent.cfg"

var last_error_msg: String = ""
var _netmasks: Dictionary = {}
var peer: ENetMultiplayerPeer = null
const ROOM_TTL_MS := 3500
var _discovery_until_ms: int = 0
var _udp_listen: PacketPeerUDP = null
var _udp_send: PacketPeerUDP = null
var _broadcast_timer: float = 0.0
var _ping_timer: float = 0.0
var _match_started: bool = false
var _room_barrier: int = -1
var _room_scale: int = -1
var _first_remote_char: String = ""
var lobby_peers: Dictionary = {}  # peer_id -> {char, slot}，空字符串表示等待首次选角
var peer_pings: Dictionary = {}  # peer_id -> 往返毫秒数
var last_join_ip: String = ""
var _last_join_port: int = GameState.DEFAULT_PORT
var discovered_rooms: Dictionary = {}  # ip -> 房间信息和最近一次广播时间
var room_name: String = "AI拟人乱斗房间"
var current_ping_ms: int = 0
var is_hosting: bool = false
var is_client_connected: bool = false
var remote_peer_id: int = 0

func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	_setup_udp_listener()

func _setup_udp_listener() -> void:
	if _udp_listen == null:
		_udp_listen = PacketPeerUDP.new()
		_udp_listen.set_broadcast_enabled(true)
	if not _udp_listen.is_bound():
		_udp_listen.bind(GameState.DISCOVERY_PORT)

func _prune_rooms() -> bool:
	var now := Time.get_ticks_msec()
	var before := discovered_rooms.size()
	for ip in discovered_rooms.keys():
		if now - int(discovered_rooms[ip]["time"]) > ROOM_TTL_MS:
			discovered_rooms.erase(ip)
	return before != discovered_rooms.size()

func get_discovered_rooms_sorted() -> Array:
	var rooms := discovered_rooms.values()
	rooms.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["time"] == b["time"]:
			return a["ip"] < b["ip"]
		return a["time"] > b["time"]
	)
	return rooms

func refresh_discovery() -> void:
	_setup_udp_listener()
	# UDP 常驻监听，主动刷新后才显示一个房间有效期的搜寻提示。
	_discovery_until_ms = Time.get_ticks_msec() + ROOM_TTL_MS if _udp_listen.is_bound() else 0
	_prune_rooms()
	rooms_updated.emit(discovered_rooms.values())

func _exit_tree() -> void:
	set_process(false)
	var api := multiplayer
	if is_instance_valid(api):
		_disconnect_if_connected(api.peer_connected, _on_peer_connected)
		_disconnect_if_connected(api.peer_disconnected, _on_peer_disconnected)
		_disconnect_if_connected(api.connected_to_server, _on_connected_to_server)
		_disconnect_if_connected(api.connection_failed, _on_connection_failed)
		_disconnect_if_connected(api.server_disconnected, _on_server_disconnected)
	_close_peer(api)
	if is_instance_valid(_udp_listen):
		_udp_listen.close()
	_udp_listen = null
	if is_instance_valid(_udp_send):
		_udp_send.close()
	_udp_send = null
	_netmasks.clear()
	discovered_rooms.clear()
	lobby_peers.clear()
	peer_pings.clear()

func _disconnect_if_connected(event: Signal, callback: Callable) -> void:
	if event.is_connected(callback):
		event.disconnect(callback)

func _close_peer(api: MultiplayerAPI) -> void:
	var closing := peer
	peer = null
	if is_instance_valid(api):
		api.multiplayer_peer = null
	if is_instance_valid(closing):
		closing.close()

# Godot 4.4 只列出地址。Windows 开房时读取一次相邻的 IPv4 / 掩码行，不依赖系统语言。
func _read_netmasks() -> Dictionary:
	var masks := {}
	if OS.get_name() != "Windows":
		return masks
	var output := []
	var exe := OS.get_environment("SystemRoot").path_join("System32/ipconfig.exe")
	if OS.execute(exe, [], output) != 0 or output.is_empty():
		return masks
	var previous := ""
	for line in str(output[0]).split("\n"):
		var value := line.get_slice(": ", 1).strip_edges()
		if value.begins_with("255.") and previous.is_valid_ip_address():
			masks[previous] = value
		previous = value
	return masks

func _broadcast_targets() -> Dictionary:
	var targets := {"255.255.255.255": true}
	for iface in IP.get_local_interfaces():
		for ip: String in iface.get("addresses", []):
			if ip.contains(":") or ip.begins_with("127.") or ip.begins_with("169.254.") or not ip.is_valid_ip_address():
				continue
			var parts := ip.split(".")
			targets["%s.%s.%s.255" % [parts[0], parts[1], parts[2]]] = true
			var mask := str(iface.get("netmask", _netmasks.get(ip, "")))
			if mask.contains(":") or not mask.is_valid_ip_address() or mask in ["255.255.255.254", "255.255.255.255"]:
				continue
			var octets := mask.split(".")
			for i in range(4):
				parts[i] = str(int(parts[i]) | (255 ^ int(octets[i])))
			targets[".".join(parts)] = true
	return targets

func start_host(rname: String = "") -> Error:
	close_connection()
	last_error_msg = ""
	if rname != "":
		room_name = rname
	peer = ENetMultiplayerPeer.new()
	var err := peer.create_server(GameState.DEFAULT_PORT, 4)
	if err != OK:
		last_error_msg = "开房失败，端口 %d 可能已被占用，请关闭其他房间后重试。" % GameState.DEFAULT_PORT
		peer = null
		return err
	multiplayer.multiplayer_peer = peer
	_netmasks = _read_netmasks()
	is_hosting = true
	is_client_connected = false
	GameState.mode = GameState.GameMode.LAN_HOST
	_room_barrier = GameState.domain_barrier_mode
	_room_scale = GameState.arena_scale_mode
	lobby_peers[1] = {"char": GameState.local_char_id, "slot": 0}
	if _udp_send == null:
		_udp_send = PacketPeerUDP.new()
		_udp_send.set_broadcast_enabled(true)
	_refresh_lobby()
	return OK

func retry_last_join() -> Error:
	return join_host(last_join_ip, _last_join_port)

func get_firewall_help_text() -> String:
	return "若连不上：① 确认同一 WiFi/热点 ② 允许游戏通过 Windows 防火墙（端口 27890 UDP）"

static func parse_invite_endpoint(raw: String) -> Dictionary:
	var fallback_port := DEFAULT_PORT
	var text := raw.strip_edges()
	if text.is_empty():
		return {"ok": false, "ip": "", "port": fallback_port}
	# 支持纯 IP、IP:端口，以及带中文/全角冒号与房间说明的整段邀请口令。
	var re := RegEx.new()
	if re.compile(r"(?<![\d.])((?:\d{1,3}\.){3}\d{1,3})(?:\s*[:：]\s*(\d+)(?![\d.a-zA-Z_])|(?!\s*[:：]))(?![\d.])") != OK:
		return {"ok": false, "ip": "", "port": fallback_port}
	for m in re.search_all(text):
		var ip := m.get_string(1)
		if not ip.is_valid_ip_address():
			continue
		var port_str := m.get_string(2)
		var port := fallback_port
		if port_str != "":
			# 限制位数，避免超长数字串 to_int 溢出后误判为合法端口。
			if port_str.length() > 5:
				continue
			port = port_str.to_int()
			if port < 1 or port > 65535:
				continue
		return {"ok": true, "ip": ip, "port": port}
	return {"ok": false, "ip": "", "port": fallback_port}

static func save_recent_ip(ip: String) -> void:
	var clean := ip.strip_edges()
	if not clean.is_valid_ip_address():
		return
	var cfg := ConfigFile.new()
	cfg.load(RECENT_LAN_PATH)
	cfg.set_value("lan", "recent_ip", clean)
	cfg.save(RECENT_LAN_PATH)

static func load_recent_ip() -> String:
	var cfg := ConfigFile.new()
	if cfg.load(RECENT_LAN_PATH) != OK:
		return ""
	var saved := str(cfg.get_value("lan", "recent_ip", "")).strip_edges()
	return saved if saved.is_valid_ip_address() else ""

func join_host(ip: String, port: int = GameState.DEFAULT_PORT) -> Error:
	last_error_msg = ""
	ip = ip.strip_edges()
	if ip.is_empty():
		ip = "127.0.0.1"
	# 手动直连允许直接粘贴整段邀请口令，自动提取 IP 与可选端口。
	if not ip.is_valid_ip_address():
		var parsed := parse_invite_endpoint(ip)
		if bool(parsed.get("ok", false)):
			if port == GameState.DEFAULT_PORT and int(parsed["port"]) != DEFAULT_PORT:
				port = int(parsed["port"])
			ip = str(parsed["ip"])
	if not ip.is_valid_ip_address():
		last_error_msg = "没识别到有效 IP：请填写如 192.168.1.25 的房主 IP，或直接粘贴房主发来的邀请口令。"
		return ERR_INVALID_PARAMETER
	if port < 1 or port > 65535:
		last_error_msg = "房间端口无效，请刷新房间后重试。"
		return ERR_INVALID_PARAMETER
	last_join_ip = ip
	_last_join_port = port
	# 广播仅用于预览。按 IP 缓存的房间可能已过期或端口不同，等房主 RPC 确认配置。
	close_connection()
	peer = ENetMultiplayerPeer.new()
	var err := peer.create_client(ip, port)
	if err != OK:
		last_error_msg = "无法连接 %s:%d（%s），请检查网络和房主地址。" % [ip, port, error_string(err)]
		peer = null
		return err
	multiplayer.multiplayer_peer = peer
	is_hosting = false
	GameState.mode = GameState.GameMode.LAN_CLIENT
	return OK

func close_connection() -> void:
	_discovery_until_ms = 0
	var had_ping := not peer_pings.is_empty() or current_ping_ms != 0
	var had_lobby: bool = not lobby_peers.is_empty()
	_close_peer(multiplayer)
	is_hosting = false
	is_client_connected = false
	remote_peer_id = 0
	current_ping_ms = 0
	_first_remote_char = ""
	_match_started = false
	_room_barrier = -1
	_room_scale = -1
	_ping_timer = 0.0
	_broadcast_timer = 0.0
	peer_pings.clear()
	lobby_peers.clear()
	if had_lobby:
		GameState.sync_lan_peers(lobby_peers, 1)
		_emit_lobby()
	if had_ping and peer == null:
		ping_updated.emit(0)

func get_ping_tier() -> Dictionary:
	# 已收到回包的 0ms 也属于有效测量。
	var ms := current_ping_ms
	if not is_client_connected or ms < 0 or (ms == 0 and not peer_pings.has(remote_peer_id)):
		return {"ms": 0, "bars": 0, "label": "离线", "color": Color("#64748B")}
	if ms < 30:
		return {"ms": ms, "bars": 4, "label": "极佳", "color": Color("#2ED5A8")}
	if ms < 80:
		return {"ms": ms, "bars": 3, "label": "流畅", "color": Color("#A3E635")}
	if ms < 150:
		return {"ms": ms, "bars": 2, "label": "一般", "color": Color("#F59E0B")}
	return {"ms": ms, "bars": 1, "label": "延迟", "color": Color("#EF4444")}

func get_status_badge_text() -> String:
	var players := "%d/%d 人" % [lobby_peers.size(), GameState.get_expected_fighter_count()]
	if is_hosting:
		return "房主 · " + players
	if is_client_connected:
		var status := "已连接"
		if not lobby_peers.is_empty() and GameState.get_expected_fighter_count() == 4:
			status += " · " + players
		var bars: int = get_ping_tier().bars
		return status + (" · %dms " % current_ping_ms + "▂▄▆█".left(bars) if bars > 0 else "")
	if peer != null and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTING:
		return "正在连接房主"
	if Time.get_ticks_msec() < _discovery_until_ms:
		return "正在搜寻房间"
	return "未联机"

func is_lan_active() -> bool:
	return (GameState.mode == GameState.GameMode.LAN_HOST or GameState.mode == GameState.GameMode.LAN_CLIENT) and multiplayer.multiplayer_peer != null

func _sync_room_modes() -> void:
	# 菜单按钮直接写 GameState。大厅里仅房主能改配置，满员停播时也要同步。
	if _match_started or _room_barrier < 0:
		return
	if _room_barrier == GameState.domain_barrier_mode and _room_scale == GameState.arena_scale_mode:
		return
	if is_hosting:
		set_room_modes(GameState.domain_barrier_mode, GameState.arena_scale_mode)
	elif is_client_connected:
		_apply_match_config(GameState.selected_stage_id, GameState.match_format, _room_barrier, _room_scale)

func build_discovery_payload() -> Dictionary:
	return {
		"tag": "AI_FIGHT_ROOM_V1",
		"name": room_name,
		"char": GameState.local_char_id,
		"port": GameState.DEFAULT_PORT,
		"stage": GameState.selected_stage_id,
		"format": GameState.match_format,
		"barrier_mode": GameState.domain_barrier_mode,
		"arena_scale_mode": GameState.arena_scale_mode,
		"barrier": int(GameState.domain_barrier_mode),
		"scale": int(GameState.arena_scale_mode),
		"players": maxi(1, lobby_peers.size()),
		"max_players": GameState.get_expected_fighter_count(),
		"ver": "v0.9.3",
	}

func _process(delta: float) -> void:
	_sync_room_modes()
	# 主机每 1.0s 广播一次房间信息（仅在等待中或房间阶段）
	if is_hosting and not peer.refuse_new_connections and _udp_send != null:
		_broadcast_timer += delta
		if _broadcast_timer >= 1.0:
			_broadcast_timer = 0.0
			var payload := JSON.stringify(build_discovery_payload()).to_utf8_buffer()
			for target in _broadcast_targets():
				if _udp_send.set_dest_address(target, GameState.DISCOVERY_PORT) == OK:
					_udp_send.put_packet(payload)

	# 客户端监听 UDP 局域网房间广播
	if _udp_listen != null and _udp_listen.is_bound():
		var changed := false
		while _udp_listen.get_available_packet_count() > 0:
			var raw := _udp_listen.get_packet().get_string_from_utf8()
			var src_ip := _udp_listen.get_packet_ip()
			# 不让房主点击自己的广播，导致先关房再连接自己。
			if is_hosting and src_ip in IP.get_local_addresses():
				continue
			var parsed: Variant = JSON.parse_string(raw)
			if typeof(parsed) == TYPE_DICTIONARY and parsed.get("tag", "") == "AI_FIGHT_ROOM_V1":
				var fmt := str(parsed.get("format", GameState.MatchFormat.DUEL_1V1)).to_int()
				var capacity := 2 if fmt == GameState.MatchFormat.DUEL_1V1 else 4
				var barrier := clampi(str(parsed.get("barrier", parsed.get("barrier_mode", 0))).to_int(), 0, 1)
				var scale := clampi(str(parsed.get("scale", parsed.get("arena_scale_mode", 0))).to_int(), 0, 1)
				var room := {
					"ip": src_ip,
					"port": str(parsed.get("port", GameState.DEFAULT_PORT)).to_int(),
					"name": str(parsed.get("name", "AI角斗场房间")),
					"char": str(parsed.get("char", "whale")),
					"stage": str(parsed.get("stage", "star_temple")),
					"format": fmt,
					"barrier": barrier,
					"scale": scale,
					"barrier_mode": barrier,
					"arena_scale_mode": scale,
					"players": maxi(1, str(parsed.get("players", 1)).to_int()),
					"max_players": clampi(str(parsed.get("max_players", capacity)).to_int(), 2, 4),
					"ver": str(parsed.get("ver", "")),
				}
				var previous: Dictionary = discovered_rooms.get(src_ip, {})
				room["time"] = previous.get("time", 0)
				if previous != room:
					changed = true
				room["time"] = Time.get_ticks_msec()
				discovered_rooms[src_ip] = room
		if _prune_rooms() or changed:
			rooms_updated.emit(discovered_rooms.values())

	# 实时 Ping 测量
	if is_lan_active() and remote_peer_id != 0:
		_ping_timer += delta
		if _ping_timer >= 1.0:
			_ping_timer = 0.0
			var now_ms: int = Time.get_ticks_msec()
			for id: int in multiplayer.get_peers():
				if lobby_peers.has(id):
					rpc_id(id, "_rpc_ping", now_ms)

func _on_peer_connected(id: int) -> void:
	if is_hosting:
		if _match_started or lobby_peers.size() >= GameState.get_expected_fighter_count():
			peer.disconnect_peer(id)
			return
		lobby_peers[id] = {"char": "", "slot": lobby_peers.size()}
		rpc_id(id, "_rpc_sync_match_config", GameState.selected_stage_id, GameState.match_format, GameState.domain_barrier_mode, GameState.arena_scale_mode)
		_publish_lobby()
	elif id == 1:
		# connected_to_server 与 peer_connected(1) 只通知旧 UI 一次。
		_on_connected_to_server()
		return
	peer_connected_game.emit(id)

func _on_peer_disconnected(id: int) -> void:
	peer_pings.erase(id)
	# 客户端从房主快照确认离房，避免 ENet 通知早于快照、误报被拒绝的连接。
	if not is_hosting or not lobby_peers.has(id):
		return
	var vacated: int = lobby_peers[id]["slot"]
	lobby_peers.erase(id)
	# 开赛后槽位决定角色和队伍，不能把其他玩家移到离线者的位置。
	if not _match_started:
		for entry: Dictionary in lobby_peers.values():
			if entry["slot"] > vacated:
				entry["slot"] -= 1
	_publish_lobby()
	peer_disconnected_game.emit(id)

func _on_connected_to_server() -> void:
	if is_client_connected:
		return
	is_client_connected = true
	remote_peer_id = 1
	rpc_id(1, "_rpc_sync_char", GameState.local_char_id)
	peer_connected_game.emit(1)

func _on_connection_failed() -> void:
	last_error_msg = "连接房主 %s:%d 超时或被拒绝。请确认房间未满、双方在同一 WiFi / 热点，且防火墙已放行该 UDP 端口。" % [last_join_ip, _last_join_port]
	close_connection()
	connection_failed_game.emit()

func _on_server_disconnected() -> void:
	last_error_msg = "与房主 %s:%d 的连接已断开。房间可能已关闭或网络中断，请确认后重新加入。" % [last_join_ip, _last_join_port]
	close_connection()
	peer_disconnected_game.emit(1)

func send_char_choice(char_id: String) -> void:
	if not GameState.CHARACTERS.has(char_id) or _match_started:
		return
	GameState.local_char_id = char_id
	if is_hosting:
		_publish_lobby()
	elif (is_client_connected and peer != null
			and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED
			and multiplayer.get_peers().has(1)):
		rpc_id(1, "_rpc_sync_char", char_id)

@rpc("any_peer", "reliable")
func _rpc_sync_char(char_id: String) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if not is_hosting or _match_started or not lobby_peers.has(sender):
		return
	if GameState.CHARACTERS.has(char_id):
		lobby_peers[sender]["char"] = char_id
		_publish_lobby()

func _normalize_barrier_mode(value: Variant) -> int:
	var raw := 0
	if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
		raw = int(value)
	elif typeof(value) == TYPE_STRING:
		raw = str(value).to_int()
	return GameState.DomainBarrierMode.OPEN if raw == GameState.DomainBarrierMode.OPEN else GameState.DomainBarrierMode.CLOSED

func _normalize_arena_scale_mode(value: Variant) -> int:
	var raw := 0
	if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
		raw = int(value)
	elif typeof(value) == TYPE_STRING:
		raw = str(value).to_int()
	return GameState.ArenaScaleMode.GIANT if raw == GameState.ArenaScaleMode.GIANT else GameState.ArenaScaleMode.STANDARD

func set_match_config(stage_id: String, fmt: int, barrier_mode: int = -1, scale_mode: int = -1) -> void:
	if not is_hosting or _match_started or not GameState.STAGE_META.has(stage_id):
		return
	if not GameState.MatchFormat.values().has(fmt):
		return
	# 已入房的玩家不能因切换为单挑被静默移出。
	if fmt == GameState.MatchFormat.DUEL_1V1 and lobby_peers.size() > 2:
		return
	var next_barrier: int = GameState.domain_barrier_mode if barrier_mode < 0 else _normalize_barrier_mode(barrier_mode)
	var next_scale: int = GameState.arena_scale_mode if scale_mode < 0 else _normalize_arena_scale_mode(scale_mode)
	rpc("_rpc_sync_match_config", stage_id, fmt, next_barrier, next_scale)
	_apply_match_config(stage_id, fmt, next_barrier, next_scale)
	_emit_lobby()

func set_room_modes(barrier_mode: int, scale_mode: int) -> void:
	set_match_config(GameState.selected_stage_id, int(GameState.match_format), barrier_mode, scale_mode)

func _apply_match_config(stage_id: String, fmt: int, barrier_mode: int = -1, scale_mode: int = -1) -> void:
	GameState.selected_stage_id = stage_id
	GameState.match_format = fmt as GameState.MatchFormat
	if barrier_mode >= 0:
		GameState.domain_barrier_mode = _normalize_barrier_mode(barrier_mode)
	if scale_mode >= 0:
		GameState.arena_scale_mode = _normalize_arena_scale_mode(scale_mode)
	_room_barrier = GameState.domain_barrier_mode
	_room_scale = GameState.arena_scale_mode
	match_config_changed.emit(stage_id, fmt)

@rpc("authority", "reliable")
func _rpc_sync_match_config(stage_id: String, fmt: int, barrier_mode: int = 0, scale_mode: int = 0) -> void:
	# 旧包缺少两个模式字段时按 CLOSED / STANDARD 处理。
	_apply_match_config(stage_id, fmt, _normalize_barrier_mode(barrier_mode), _normalize_arena_scale_mode(scale_mode))
	if not lobby_peers.is_empty():
		_emit_lobby()

func _publish_lobby() -> void:
	lobby_peers[1]["char"] = GameState.local_char_id
	rpc("_rpc_sync_lobby", lobby_peers)
	_refresh_lobby()

@rpc("authority", "reliable")
func _rpc_sync_lobby(peers: Dictionary) -> void:
	var previous := lobby_peers
	lobby_peers = peers
	_refresh_lobby()
	for id: int in previous:
		if not peers.has(id):
			peer_disconnected_game.emit(id)

func _refresh_lobby() -> void:
	var local_id: int = multiplayer.get_unique_id()
	for id: int in peer_pings.keys():
		if not lobby_peers.has(id):
			peer_pings.erase(id)
	var first_remote: int = 0
	for id: int in lobby_peers:
		if id == local_id:
			continue
		if first_remote == 0 or lobby_peers[id]["slot"] < lobby_peers[first_remote]["slot"]:
			first_remote = id
	var previous_remote := remote_peer_id
	if first_remote != remote_peer_id:
		_first_remote_char = ""
		remote_peer_id = first_remote
		current_ping_ms = int(peer_pings.get(remote_peer_id, 0))
	is_client_connected = remote_peer_id != 0
	# 掉线也要清掉 GameState 的旧归属。只有大厅阶段保留尚未回传的本地选角。
	var local_choice: String = GameState.local_char_id
	GameState.sync_lan_peers(lobby_peers, local_id)
	if not _match_started:
		GameState.local_char_id = local_choice
		if remote_peer_id != 0:
			var choice: String = lobby_peers[remote_peer_id]["char"]
			if choice != "" and choice != _first_remote_char:
				_first_remote_char = choice
				remote_char_selected.emit(choice)
	_emit_lobby()
	if is_hosting and previous_remote != 0 and previous_remote != remote_peer_id:
		ping_updated.emit(current_ping_ms)

func _emit_lobby() -> void:
	if is_hosting:
		peer.refuse_new_connections = _match_started or lobby_peers.size() >= GameState.get_expected_fighter_count()
	lobby_updated.emit(lobby_peers.duplicate(true), GameState.selected_stage_id, GameState.match_format)

func host_start_match() -> void:
	if not is_hosting:
		return
	_sync_room_modes()  # 同一帧改设置并开赛时，先发大厅配置。
	var count: int = GameState.get_expected_fighter_count()
	if lobby_peers.size() > count or (count == 2 and remote_peer_id == 0):
		return
	lobby_peers[1]["char"] = GameState.local_char_id
	var remaining: Array = GameState.CHAR_ORDER.duplicate()
	for entry: Dictionary in lobby_peers.values():
		if entry["char"] == "":
			return
		remaining.erase(entry["char"])
	GameState.sync_lan_peers(lobby_peers, 1)
	var slots: Array[Dictionary] = GameState.get_match_roster()
	for fighter: Dictionary in slots:
		if fighter["is_ai"]:
			if not remaining.has(fighter["char_id"]):
				fighter["char_id"] = remaining[0]
			remaining.erase(fighter["char_id"])
	rpc("_rpc_start_match_v2", slots, GameState.selected_stage_id, GameState.match_format, GameState.domain_barrier_mode, GameState.arena_scale_mode)

@rpc("authority", "call_local", "reliable")
func _rpc_start_match_v2(slots: Array, stage_id: String, fmt: int, barrier_mode: int = 0, scale_mode: int = 0) -> void:
	_match_started = true
	# 用完整开赛快照重建归属，重赛或有人离开时也不依赖旧槽位。
	lobby_peers.clear()
	for fighter: Dictionary in slots:
		var id: int = fighter["peer_id"]
		var slot: int = fighter["slot"]
		if id == 0:
			GameState.slot_chars[slot] = fighter["char_id"]
		else:
			lobby_peers[id] = {"char": fighter["char_id"], "slot": slot}
	var next_barrier := _normalize_barrier_mode(barrier_mode)
	var next_scale := _normalize_arena_scale_mode(scale_mode)
	if stage_id != GameState.selected_stage_id or fmt != GameState.match_format or next_barrier != GameState.domain_barrier_mode or next_scale != GameState.arena_scale_mode:
		_apply_match_config(stage_id, fmt, next_barrier, next_scale)
	_refresh_lobby()
	start_match_signal.emit(slots[0]["char_id"], slots[1]["char_id"])

@rpc("authority", "call_local", "reliable")
func _rpc_start_match(p1_char: String, p2_char: String, barrier_mode: int = 0, scale_mode: int = 0) -> void:
	_match_started = true
	GameState.domain_barrier_mode = _normalize_barrier_mode(barrier_mode)
	GameState.arena_scale_mode = _normalize_arena_scale_mode(scale_mode)
	if is_hosting:
		GameState.local_char_id = p1_char
		GameState.remote_char_id = p2_char
	else:
		GameState.local_char_id = p2_char
		GameState.remote_char_id = p1_char
	start_match_signal.emit(p1_char, p2_char)

@rpc("any_peer", "unreliable")
func _rpc_ping(ts: int) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if lobby_peers.has(sender) and multiplayer.get_peers().has(sender):
		rpc_id(sender, "_rpc_pong", ts)

@rpc("any_peer", "unreliable")
func _rpc_pong(ts: int) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if not lobby_peers.has(sender) or not multiplayer.get_peers().has(sender):
		return
	peer_pings[sender] = maxi(0, Time.get_ticks_msec() - ts)
	if sender == remote_peer_id:
		current_ping_ms = peer_pings[sender]
	ping_updated.emit(current_ping_ms)
