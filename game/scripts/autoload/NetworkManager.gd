extends Node
## 原生 ENet 局域网联机 + UDP 房间广播自动发现（同 WiFi / 热点即连！）

signal peer_connected_game(peer_id: int)
signal peer_disconnected_game(peer_id: int)
signal connection_failed_game()
signal rooms_updated(rooms: Array)
signal remote_char_selected(char_id: String)
signal start_match_signal(p1_char: String, p2_char: String)
signal ping_updated(ms: int)

var peer: ENetMultiplayerPeer = null
var _udp_listen: PacketPeerUDP = null
var _udp_send: PacketPeerUDP = null
var _broadcast_timer: float = 0.0
var _ping_timer: float = 0.0
var _last_ping_sent: int = 0
var discovered_rooms: Dictionary = {}  # ip -> {name, char, time}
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
		_udp_listen.bind(GameState.DISCOVERY_PORT)

func start_host(rname: String = "") -> Error:
	close_connection()
	if rname != "":
		room_name = rname
	peer = ENetMultiplayerPeer.new()
	var err := peer.create_server(GameState.DEFAULT_PORT, 2)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	is_hosting = true
	is_client_connected = false
	GameState.mode = GameState.GameMode.LAN_HOST
	if _udp_send == null:
		_udp_send = PacketPeerUDP.new()
		_udp_send.set_broadcast_enabled(true)
	return OK

func join_host(ip: String, port: int = GameState.DEFAULT_PORT) -> Error:
	close_connection()
	peer = ENetMultiplayerPeer.new()
	var err := peer.create_client(ip.strip_edges(), port)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	is_hosting = false
	GameState.mode = GameState.GameMode.LAN_CLIENT
	return OK

func close_connection() -> void:
	if peer != null:
		peer.close()
		peer = null
	multiplayer.multiplayer_peer = null
	is_hosting = false
	is_client_connected = false
	remote_peer_id = 0
	current_ping_ms = 0

func is_lan_active() -> bool:
	return (GameState.mode == GameState.GameMode.LAN_HOST or GameState.mode == GameState.GameMode.LAN_CLIENT) and multiplayer.multiplayer_peer != null

func _process(delta: float) -> void:
	# 主机每 1.0s 广播一次房间信息（仅在等待中或房间阶段）
	if is_hosting and remote_peer_id == 0 and _udp_send != null:
		_broadcast_timer += delta
		if _broadcast_timer >= 1.0:
			_broadcast_timer = 0.0
			var payload := JSON.stringify({
				"tag": "AI_FIGHT_ROOM_V1",
				"name": room_name,
				"char": GameState.local_char_id,
				"port": GameState.DEFAULT_PORT,
			})
			_udp_send.set_dest_address("255.255.255.255", GameState.DISCOVERY_PORT)
			_udp_send.put_packet(payload.to_utf8_buffer())
			for ip in GameState.get_lan_ips():
				var parts := ip.split(".")
				if parts.size() == 4:
					_udp_send.set_dest_address("%s.%s.%s.255" % [parts[0], parts[1], parts[2]], GameState.DISCOVERY_PORT)
					_udp_send.put_packet(payload.to_utf8_buffer())

	# 客户端监听 UDP 局域网房间广播
	if _udp_listen != null and _udp_listen.is_bound():
		var changed := false
		while _udp_listen.get_available_packet_count() > 0:
			var raw := _udp_listen.get_packet().get_string_from_utf8()
			var src_ip := _udp_listen.get_packet_ip()
			var parsed = JSON.parse_string(raw)
			if typeof(parsed) == TYPE_DICTIONARY and parsed.get("tag", "") == "AI_FIGHT_ROOM_V1":
				discovered_rooms[src_ip] = {
					"ip": src_ip,
					"port": int(parsed.get("port", GameState.DEFAULT_PORT)),
					"name": str(parsed.get("name", "AI角斗场房间")),
					"char": str(parsed.get("char", "whale")),
					"time": Time.get_ticks_msec(),
				}
				changed = true
		var now := Time.get_ticks_msec()
		for k in discovered_rooms.keys():
			if now - int(discovered_rooms[k]["time"]) > 4000:
				discovered_rooms.erase(k)
				changed = true
		if changed:
			rooms_updated.emit(discovered_rooms.values())

	# 实时 Ping 测量
	if is_lan_active() and remote_peer_id != 0:
		_ping_timer += delta
		if _ping_timer >= 1.0:
			_ping_timer = 0.0
			_last_ping_sent = Time.get_ticks_msec()
			rpc_id(remote_peer_id, "_rpc_ping", _last_ping_sent)

func _on_peer_connected(id: int) -> void:
	remote_peer_id = id
	is_client_connected = true
	rpc_id(id, "_rpc_sync_char", GameState.local_char_id)
	peer_connected_game.emit(id)

func _on_peer_disconnected(id: int) -> void:
	if id == remote_peer_id:
		remote_peer_id = 0
		is_client_connected = false
	peer_disconnected_game.emit(id)

func _on_connected_to_server() -> void:
	is_client_connected = true
	remote_peer_id = 1
	rpc_id(1, "_rpc_sync_char", GameState.local_char_id)
	peer_connected_game.emit(1)

func _on_connection_failed() -> void:
	close_connection()
	connection_failed_game.emit()

func _on_server_disconnected() -> void:
	close_connection()
	peer_disconnected_game.emit(1)

func send_char_choice(char_id: String) -> void:
	GameState.local_char_id = char_id
	if is_lan_active() and remote_peer_id != 0:
		rpc_id(remote_peer_id, "_rpc_sync_char", char_id)

func host_start_match() -> void:
	if is_hosting and remote_peer_id != 0:
		rpc("_rpc_start_match", GameState.local_char_id, GameState.remote_char_id)

@rpc("any_peer", "reliable")
func _rpc_sync_char(char_id: String) -> void:
	GameState.remote_char_id = char_id
	remote_char_selected.emit(char_id)

@rpc("authority", "call_local", "reliable")
func _rpc_start_match(p1_char: String, p2_char: String) -> void:
	if is_hosting:
		GameState.local_char_id = p1_char
		GameState.remote_char_id = p2_char
	else:
		GameState.local_char_id = p2_char
		GameState.remote_char_id = p1_char
	start_match_signal.emit(p1_char, p2_char)

@rpc("any_peer", "unreliable")
func _rpc_ping(ts: int) -> void:
	var sender := multiplayer.get_remote_sender_id()
	rpc_id(sender, "_rpc_pong", ts)

@rpc("any_peer", "unreliable")
func _rpc_pong(ts: int) -> void:
	current_ping_ms = max(0, Time.get_ticks_msec() - ts)
	ping_updated.emit(current_ping_ms)
