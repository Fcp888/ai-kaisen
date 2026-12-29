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
const HANDSHAKE_TIMEOUT_MS := 10000
const MAX_DISCOVERED_ROOMS := 64
var _join_deadline_ms := 0
var _choice_deadlines: Dictionary = {}
const ROOM_NAME_MAX := 24
const DISCOVERY_FIELD_MAX := 48
const INVITE_TEXT_MAX := 4096  # 邀请口令/聊天粘贴的硬上限，超出直接拒绝
const DISCOVERY_PACKETS_PER_FRAME := 24
const MAX_FIGHTERS := 4
const PING_MAX_MS := 9999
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
var _ping_sent: Dictionary = {}  # peer_id -> 最近一次发出的 ping 时间戳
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

static func _valid_room_stamp(room: Variant) -> bool:
	if not room is Dictionary or not room.get("ip") is String or not _is_canonical_ipv4(room["ip"]):
		return false
	var stamp: Variant = room.get("time")
	return stamp is int or (stamp is float and is_finite(stamp))

func _prune_rooms() -> bool:
	var now := Time.get_ticks_msec()
	var before := discovered_rooms.size()
	for ip in discovered_rooms.keys():
		var room: Variant = discovered_rooms[ip]
		if not _valid_room_stamp(room) or room["time"] > now or room["time"] < now - ROOM_TTL_MS:
			discovered_rooms.erase(ip)
	return before != discovered_rooms.size()

func get_discovered_rooms_sorted() -> Array:
	var rooms: Array = []
	# 外部写入或测试注入的条目可能缺 ip/time；排序前过滤，避免比较器抛脚本错误。
	for room: Variant in discovered_rooms.values():
		if _valid_room_stamp(room):
			rooms.append(room)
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
	_ping_sent.clear()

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
	# 房间名会进入 UDP 广播和主菜单按钮，限长避免超长文本撑破布局。
	var clean_name := _clip_text(rname, "").left(ROOM_NAME_MAX)
	if clean_name != "":
		room_name = clean_name
	peer = ENetMultiplayerPeer.new()
	var err := peer.create_server(GameState.DEFAULT_PORT, MAX_FIGHTERS - 1)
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
	# 超长粘贴（整段聊天记录）没有可信的 IP 信息，直接拒绝，避免在主线程做大段正则扫描。
	if raw.length() > INVITE_TEXT_MAX:
		return {"ok": false, "ip": "", "port": fallback_port}
	var text := raw.strip_edges()
	if text.is_empty():
		return {"ok": false, "ip": "", "port": fallback_port}
	# 支持纯 IP、IP:端口，以及带中文/全角冒号与房间说明的整段邀请口令。
	var re := RegEx.new()
	if re.compile(r"(?<![\d.+-])(?<!::)(?<![a-fA-F0-9]:)((?:[0-9]{1,3}\.){3}[0-9]{1,3})(?:\s*[:：]\s*([0-9]+)(?![\d.a-zA-Z_])|(?!\s*[:：]))(?![\d.])") != OK:
		return {"ok": false, "ip": "", "port": fallback_port}
	for m in re.search_all(text):
		var ip := m.get_string(1)
		if not _is_canonical_ipv4(ip):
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
			# 广播端口只用于房间发现，不能作为 ENet 连接目标；带它的口令视为无效而不是"已识别"。
			if port == GameState.DISCOVERY_PORT:
				continue
		return {"ok": true, "ip": ip, "port": port}
	return {"ok": false, "ip": "", "port": fallback_port}

## 只接受规范四段 IPv4：每段 0-255 且不允许多余前导零（如 192.168.1.025）。
static func _is_canonical_ipv4(ip: String) -> bool:
	# 保留 127.0.0.1 本机联调，排除未指定、组播和保留地址。
	if ip.length() > 15:
		return false
	var parts := ip.split(".")
	if not GameState._valid_ipv4_parts(parts):
		return false
	var first := int(parts[0])
	return first > 0 and first < 224

static func valid_room_endpoint(ip: String, port: Variant) -> bool:
	return _is_canonical_ipv4(ip) and (port is int or port is float) and is_finite(float(port)) \
		and port >= 1 and port <= 65535 and port == int(port) and port != GameState.DISCOVERY_PORT

static func save_recent_ip(ip: String) -> void:
	var clean := ip.strip_edges()
	if not _is_canonical_ipv4(clean):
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
	return saved if _is_canonical_ipv4(saved) else ""

func join_host(ip: String, port: int = GameState.DEFAULT_PORT) -> Error:
	last_error_msg = ""
	ip = ip.strip_edges()
	# 手动直连允许直接粘贴整段邀请口令，自动提取 IP 与可选端口。
	if not _is_canonical_ipv4(ip):
		var parsed := parse_invite_endpoint(ip)
		if bool(parsed.get("ok", false)):
			if port == GameState.DEFAULT_PORT and int(parsed["port"]) != DEFAULT_PORT:
				port = int(parsed["port"])
			ip = str(parsed["ip"])
	if not _is_canonical_ipv4(ip):
		last_error_msg = "没识别到有效 IP：请填写如 192.168.1.25 的房主 IP，或直接粘贴房主发来的邀请口令。"
		return ERR_INVALID_PARAMETER
	if port < 1 or port > 65535:
		last_error_msg = "房间端口无效，请刷新房间后重试。"
		return ERR_INVALID_PARAMETER
	if port == GameState.DISCOVERY_PORT:
		last_error_msg = "该端口用于房间广播，请使用房主的联机端口。"
		return ERR_INVALID_PARAMETER
	last_join_ip = ip
	_last_join_port = port
	# 广播仅用于预览。按 IP 缓存的房间可能已过期或端口不同，等房主 RPC 确认配置。
	# 重复 join/host 必须彻底关掉旧 peer，否则旧握手包会悬挂并泄漏。
	# 不做"同地址直接返回 OK"的去重：那会吞掉超时后的重试，导致重连卡死。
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
	_join_deadline_ms = Time.get_ticks_msec() + HANDSHAKE_TIMEOUT_MS
	return OK

func close_connection() -> void:
	_discovery_until_ms = 0
	var had_ping := not peer_pings.is_empty() or current_ping_ms != 0
	var had_lobby: bool = not lobby_peers.is_empty()
	_join_deadline_ms = 0
	_choice_deadlines.clear()
	_close_peer(multiplayer)
	if _udp_send != null:
		_udp_send.close()
		_udp_send = null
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
	_ping_sent.clear()
	lobby_peers.clear()
	# 联机模式随连接一起结束。只回收 LAN_* 标记，不覆盖单机 TRAINING 等玩家选择；
	# 否则断线回大厅后 mode 残留会让依赖 mode == VS_AI 的单机逻辑被静默跳过。
	if GameState.mode == GameState.GameMode.LAN_HOST or GameState.mode == GameState.GameMode.LAN_CLIENT:
		GameState.mode = GameState.GameMode.VS_AI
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

static func _to_int_safe(value: Variant) -> int:
	if value is int:
		return value
	if value is float:
		return int(value) if is_finite(value) and absf(value) <= 2147483647.0 and floorf(value) == value else 0
	if value is String:
		var text := (value as String).strip_edges()
		return text.to_int() if text.length() <= 10 and text.is_valid_int() else 0
	return 0

static func _clip_text(value: Variant, fallback: String) -> String:
	# 仅接受字符串，去掉控制字符并限长，避免畸形广播把菜单按钮撑破。
	if not value is String:
		return fallback
	var text := (value as String).strip_edges()
	var clean := ""
	for ch in text:
		if ch.unicode_at(0) >= 32 and ch != "\u007f":
			clean += ch
			if clean.length() == DISCOVERY_FIELD_MAX:
				break
	return clean if clean != "" else fallback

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
	if peer != null and is_instance_valid(peer) and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTING:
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

func _check_handshakes(now: int) -> void:
	# ENet 连接成功后还需等房主确认本机槽位，不能无限等待首个有效快照。
	if _join_deadline_ms > 0 and now >= _join_deadline_ms:
		_on_connection_failed()
		return
	if not is_hosting or peer == null or _choice_deadlines.is_empty():
		return
	for id: int in _choice_deadlines.keys():
		if now >= _choice_deadlines[id]:
			_choice_deadlines.erase(id)
			# force 断开没有 peer_disconnected 信号，走同一条清理路径。
			if multiplayer.get_peers().has(id):
				peer.disconnect_peer(id, true)
			_on_peer_disconnected(id)

func _process(delta: float) -> void:
	_check_handshakes(Time.get_ticks_msec())
	_sync_room_modes()
	# 主机每 1.0s 广播一次房间信息（仅在等待中或房间阶段）
	if is_hosting and peer != null and not peer.refuse_new_connections and _udp_send != null:
		_broadcast_timer += delta
		if _broadcast_timer >= 1.0:
			_broadcast_timer = 0.0
			var payload := JSON.stringify(build_discovery_payload()).to_utf8_buffer()
			for target in _broadcast_targets():
				if _udp_send.set_dest_address(target, GameState.DISCOVERY_PORT) == OK:
					_udp_send.put_packet(payload)

	# 客户端监听 UDP 局域网房间广播
	var changed := _prune_rooms()
	if _udp_listen != null and _udp_listen.is_bound():
		# 单帧限量，避免局域网广播风暴把主循环卡死；剩余包留到下一帧。
		var budget := DISCOVERY_PACKETS_PER_FRAME
		while _udp_listen.get_available_packet_count() > 0 and budget > 0:
			budget -= 1
			var packet := _udp_listen.get_packet()
			var src_ip := _udp_listen.get_packet_ip()
			if packet.is_empty() or packet.size() > 2048 or not _is_canonical_ipv4(src_ip):
				continue
			if discovered_rooms.size() >= MAX_DISCOVERED_ROOMS and not discovered_rooms.has(src_ip):
				continue
			var raw := packet.get_string_from_utf8()
			if raw.is_empty():
				continue
			# 不让房主点击自己的广播，导致先关房再连接自己。
			if is_hosting and src_ip in IP.get_local_addresses():
				continue
			var json := JSON.new()
			if json.parse(raw) != OK or not json.data is Dictionary:
				continue
			var info: Dictionary = json.data
			if not info.get("tag") is String or info["tag"] != "AI_FIGHT_ROOM_V1":
				continue
			# 赛制是三值枚举，只接受已知值；非法值回落到单挑而不是被截断成 4P。
			var raw_fmt := _to_int_safe(info.get("format", GameState.MatchFormat.DUEL_1V1))
			var fmt := raw_fmt as GameState.MatchFormat if GameState.MatchFormat.values().has(raw_fmt) else GameState.MatchFormat.DUEL_1V1
			var capacity := 2 if fmt == GameState.MatchFormat.DUEL_1V1 else MAX_FIGHTERS
			var barrier := clampi(_to_int_safe(info.get("barrier", info.get("barrier_mode", 0))), 0, 1)
			var scale := clampi(_to_int_safe(info.get("scale", info.get("arena_scale_mode", 0))), 0, 1)
			var port := _to_int_safe(info.get("port", GameState.DEFAULT_PORT))
			if not valid_room_endpoint(src_ip, port):
				continue
			var room := {
				"ip": src_ip,
				"port": port,
				"name": _clip_text(info.get("name", "AI角斗场房间"), "AI角斗场房间"),
				"char": _clip_text(info.get("char", "whale"), "whale"),
				"stage": _clip_text(info.get("stage", "star_temple"), "star_temple"),
				"format": fmt,
				"barrier": barrier,
				"scale": scale,
				"barrier_mode": barrier,
				"arena_scale_mode": scale,
				"players": clampi(_to_int_safe(info.get("players", 1)), 1, capacity),
				"max_players": capacity,
				"ver": _clip_text(info.get("ver", ""), ""),
			}
			var previous: Dictionary = discovered_rooms.get(src_ip, {})
			room["time"] = previous.get("time", 0)
			if previous != room:
				changed = true
			room["time"] = Time.get_ticks_msec()
			discovered_rooms[src_ip] = room
	if changed:
		rooms_updated.emit(discovered_rooms.values())

	# 实时 Ping 测量
	if is_lan_active() and remote_peer_id != 0:
		_ping_timer += delta
		if _ping_timer >= 1.0:
			_ping_timer = 0.0
			var now_ms: int = Time.get_ticks_msec()
			for id: int in multiplayer.get_peers():
				if lobby_peers.has(id):
					_ping_sent[id] = now_ms
					rpc_id(id, "_rpc_ping", now_ms)

func _on_peer_connected(id: int) -> void:
	if is_hosting:
		if _match_started or lobby_peers.size() >= GameState.get_expected_fighter_count():
			if peer != null and is_instance_valid(peer):
				peer.disconnect_peer(id)
			return
		_choice_deadlines[id] = Time.get_ticks_msec() + HANDSHAKE_TIMEOUT_MS
		lobby_peers[id] = {"char": "", "slot": lobby_peers.size()}
		rpc_id(id, "_rpc_sync_match_config", GameState.selected_stage_id, GameState.match_format, GameState.domain_barrier_mode, GameState.arena_scale_mode)
		_publish_lobby()
	elif id == 1:
		# connected_to_server 与 peer_connected(1) 只通知旧 UI 一次。
		_on_connected_to_server()
		return
	peer_connected_game.emit(id)

func _on_peer_disconnected(id: int) -> void:
	_choice_deadlines.erase(id)
	peer_pings.erase(id)
	_ping_sent.erase(id)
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
	if is_client_connected or is_hosting or peer == null:
		return
	is_client_connected = true
	remote_peer_id = 1
	rpc_id(1, "_rpc_sync_char", GameState.local_char_id)
	peer_connected_game.emit(1)

func _on_connection_failed() -> void:
	if is_hosting or peer == null:
		return
	last_error_msg = "连接房主 %s:%d 超时或被拒绝。请确认房间未满、双方在同一 WiFi / 热点，且防火墙已放行该 UDP 端口。" % [last_join_ip, _last_join_port]
	close_connection()
	connection_failed_game.emit()

func _on_server_disconnected() -> void:
	if is_hosting or peer == null:
		return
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
	if GameState.CHARACTERS.has(char_id) and lobby_peers[sender]["char"] != char_id:
		_choice_deadlines.erase(sender)
		lobby_peers[sender]["char"] = char_id
		_publish_lobby()

func _normalize_barrier_mode(value: Variant) -> int:
	var raw := _to_int_safe(value)
	return GameState.DomainBarrierMode.OPEN if raw == GameState.DomainBarrierMode.OPEN else GameState.DomainBarrierMode.CLOSED

func _normalize_arena_scale_mode(value: Variant) -> int:
	var raw := _to_int_safe(value)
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
	if _match_started or not _valid_match_config(stage_id, fmt):
		return
	# 旧包缺少两个模式字段时按 CLOSED / STANDARD 处理。
	_apply_match_config(stage_id, fmt, _normalize_barrier_mode(barrier_mode), _normalize_arena_scale_mode(scale_mode))
	if not lobby_peers.is_empty():
		_emit_lobby()

func _publish_lobby() -> void:
	lobby_peers[1]["char"] = GameState.local_char_id
	rpc("_rpc_sync_lobby", lobby_peers)
	_refresh_lobby()

static func _valid_match_config(stage_id: String, fmt: int) -> bool:
	return GameState.STAGE_META.has(stage_id) and GameState.MatchFormat.values().has(fmt)

# 等待选角时允许空字符串，开赛后允许离线玩家留下空槽，但不允许两个真人占同一槽。
func _valid_lobby(peers: Dictionary, local_id: int, capacity: int) -> bool:
	if peers.size() > capacity or not peers.has(1) or not peers.has(local_id):
		return false
	var used := {}
	for id: Variant in peers:
		if not id is int or id < 1 or id > 2147483647 or not peers[id] is Dictionary:
			return false
		var entry: Dictionary = peers[id]
		var slot: Variant = entry.get("slot")
		var choice: Variant = entry.get("char")
		if not slot is int or slot < 0 or slot >= capacity or used.has(slot) or (slot == 0) != (id == 1):
			return false
		if not _match_started and slot >= peers.size():
			return false
		if not choice is String or not (GameState.CHARACTERS.has(choice) or (choice == "" and id != 1 and not _match_started)):
			return false
		used[slot] = true
	return true

@rpc("authority", "reliable")
func _rpc_sync_lobby(peers: Dictionary) -> void:
	if not _valid_lobby(peers, multiplayer.get_unique_id(), GameState.get_expected_fighter_count()):
		return
	_join_deadline_ms = 0
	var previous := lobby_peers
	lobby_peers = {}
	for id: int in peers:
		lobby_peers[id] = {"slot": peers[id]["slot"], "char": peers[id]["char"]}
	_refresh_lobby()
	for id: int in previous:
		if not peers.has(id):
			peer_disconnected_game.emit(id)

func _refresh_lobby() -> void:
	var local_id: int = multiplayer.get_unique_id()
	for id: int in peer_pings.keys():
		if not lobby_peers.has(id):
			peer_pings.erase(id)
			_ping_sent.erase(id)
	for id: int in _ping_sent.keys():
		if not lobby_peers.has(id):
			_ping_sent.erase(id)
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
	if is_hosting and peer != null:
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

# 原子验收完整快照。失败时不清大厅、不改 AI 选角，也不发开赛信号。
func _validated_start_peers(slots: Array, stage_id: String, fmt: int, local_id: int) -> Dictionary:
	var capacity := 2 if fmt == GameState.MatchFormat.DUEL_1V1 else MAX_FIGHTERS
	if not _valid_match_config(stage_id, fmt) or slots.size() != capacity:
		return {}
	var humans := {}
	for i in range(capacity):
		if not slots[i] is Dictionary:
			return {}
		var fighter: Dictionary = slots[i]
		var id: Variant = fighter.get("peer_id")
		var cid: Variant = fighter.get("char_id")
		if not fighter.get("slot") is int or fighter["slot"] != i or not id is int or id < 0 or id > 2147483647:
			return {}
		if not cid is String or not GameState.CHARACTERS.has(cid) or (i == 0) != (id == 1) or humans.has(id):
			return {}
		if id != 0:
			humans[id] = {"char": cid, "slot": i}
	return humans if humans.has(local_id) else {}

@rpc("authority", "call_local", "reliable")
func _rpc_start_match_v2(slots: Array, stage_id: String, fmt: int, barrier_mode: int = 0, scale_mode: int = 0) -> void:
	var humans := _validated_start_peers(slots, stage_id, fmt, multiplayer.get_unique_id())
	if humans.is_empty():
		return
	_join_deadline_ms = 0
	_match_started = true
	lobby_peers = humans
	for fighter: Dictionary in slots:
		if fighter["peer_id"] == 0:
			GameState.slot_chars[fighter["slot"]] = fighter["char_id"]
	var next_barrier := _normalize_barrier_mode(barrier_mode)
	var next_scale := _normalize_arena_scale_mode(scale_mode)
	if stage_id != GameState.selected_stage_id or fmt != GameState.match_format or next_barrier != GameState.domain_barrier_mode or next_scale != GameState.arena_scale_mode:
		_apply_match_config(stage_id, fmt, next_barrier, next_scale)
	_refresh_lobby()
	start_match_signal.emit(slots[0]["char_id"], slots[1]["char_id"])

@rpc("authority", "call_local", "reliable")
func _rpc_start_match(p1_char: String, p2_char: String, barrier_mode: int = 0, scale_mode: int = 0) -> void:
	if not GameState.CHARACTERS.has(p1_char) or not GameState.CHARACTERS.has(p2_char):
		return
	_join_deadline_ms = 0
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
	# 只接受本端发出过的 ping 回包，拒绝过期与伪造时间戳造成的负延迟。
	var sent: Variant = _ping_sent.get(sender)
	if not (sent is int or sent is float):
		return
	if ts != int(sent):
		return
	var now_ms: int = Time.get_ticks_msec()
	var rtt := now_ms - ts
	if rtt < 0 or rtt > PING_MAX_MS:
		return
	_ping_sent.erase(sender)
	peer_pings[sender] = rtt
	if sender == remote_peer_id:
		current_ping_ms = rtt
	ping_updated.emit(current_ping_ms)
