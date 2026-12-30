extends Node
## 原生 ENet 局域网联机 + UDP 房间广播自动发现（同 WiFi / 热点即连！）

const LanDiscovery = preload("res://scripts/autoload/net/LanDiscovery.gd")
const LanSessionState = preload("res://scripts/autoload/net/LanSessionState.gd")
const LanSlotSync = preload("res://scripts/autoload/net/LanSlotSync.gd")

signal peer_connected_game(peer_id: int)
signal peer_disconnected_game(peer_id: int)
signal connection_failed_game()
signal rooms_updated(rooms: Array)
signal remote_char_selected(char_id: String)
signal start_match_signal(p1_char: String, p2_char: String)
signal ping_updated(ms: int)
signal lobby_updated(peers: Dictionary, stage_id: String, fmt: int)
signal match_config_changed(stage_id: String, fmt: int)
signal slot_configs_updated()

const DEFAULT_PORT: int = 27890
const RECENT_LAN_PATH: String = "user://lan_recent.cfg"
const ROOM_TTL_MS: int = 5500
const DISCOVERY_MULTICAST: String = "239.255.27.89"
const PROBE_TAG: String = "AI_FIGHT_PROBE_V1"
const BROADCAST_INTERVAL: float = 0.75
const PROBE_INTERVAL: float = 3.5
const PROBES_PER_FRAME: int = 16
const HANDSHAKE_TIMEOUT_MS: int = 10000
const MAX_DISCOVERED_ROOMS: int = 64
const ROOM_NAME_MAX: int = 24
const DISCOVERY_FIELD_MAX: int = 48
const INVITE_TEXT_MAX: int = 4096  # 邀请口令/聊天粘贴的硬上限，超出直接拒绝
const DISCOVERY_PACKETS_PER_FRAME: int = 24
const MAX_FIGHTERS: int = 4
const PING_MAX_MS: int = 9999

var last_error_msg: String = ""
var _netmasks: Dictionary = {}
var peer: ENetMultiplayerPeer = null
var _join_deadline_ms: int = 0
var _choice_deadlines: Dictionary = {}
var _discovery_until_ms: int = 0
var _udp_listen: PacketPeerUDP = null
var _udp_send: PacketPeerUDP = null
var _udp_iface_senders: Dictionary = {}  # 本机 IPv4 -> 绑定该地址的临时端口
var _udp_receivers: Array[PacketPeerUDP] = []
var _lan_interfaces: Dictionary = {}  # 私网 IPv4 -> 系统接口名
var _udp_broadcasts: Dictionary = {}  # 本机 IPv4 -> 该接口的广播及组播目标
var _lan_discovery_active: bool = false
var _probe_timer: float = 0.0
var _probe_packet: PackedByteArray = ('{"tag": "%s"}' % PROBE_TAG).to_utf8_buffer()
var _probe_queue: PackedStringArray = PackedStringArray()
var _probe_senders: Array[PacketPeerUDP] = []
var _probe_index: int = 0
var _probe_recent_ip: String = ""
var _broadcast_timer: float = 0.0
var _ping_timer: float = 0.0
var _match_started: bool = false
var _match_interrupted: bool = false
var _match_barriers: Array[int] = []
var _starting_match: bool = false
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
	# 只有开房或搜房时才绑定发现端口，单机、已连接的客机和比赛中都不占用。


func _exit_tree() -> void:
	set_process(false)
	var api: MultiplayerAPI = multiplayer
	if is_instance_valid(api):
		_disconnect_if_connected(api.peer_connected, _on_peer_connected)
		_disconnect_if_connected(api.peer_disconnected, _on_peer_disconnected)
		_disconnect_if_connected(api.connected_to_server, _on_connected_to_server)
		_disconnect_if_connected(api.connection_failed, _on_connection_failed)
		_disconnect_if_connected(api.server_disconnected, _on_server_disconnected)
	_close_peer(api)
	_close_udp_sockets()
	_choice_deadlines.clear()
	_match_barriers.clear()
	discovered_rooms.clear()
	lobby_peers.clear()
	peer_pings.clear()
	_ping_sent.clear()


func _disconnect_if_connected(event: Signal, callback: Callable) -> void:
	if event.is_connected(callback):
		event.disconnect(callback)


func _close_peer(api: MultiplayerAPI) -> void:
	var closing: ENetMultiplayerPeer = peer
	peer = null
	if closing == null:
		return
	if is_instance_valid(api) and api.multiplayer_peer == closing:
		api.multiplayer_peer = null
	closing.close()


func _close_udp_sockets() -> void:
	LanDiscovery.close_udp_sockets(self)


static func _parse_netmasks(output: String) -> Dictionary:
	return LanDiscovery.parse_netmasks(output)


static func _valid_room_stamp(room: Variant) -> bool:
	return LanDiscovery.valid_room_stamp(room)


func _prune_rooms() -> bool:
	return LanDiscovery.prune_rooms(discovered_rooms)


func get_discovered_rooms_sorted() -> Array:
	return LanDiscovery.get_discovered_rooms_sorted(discovered_rooms)


func set_lan_discovery_active(active: bool) -> void:
	LanDiscovery.set_lan_discovery_active(self, active)


func refresh_discovery() -> void:
	LanDiscovery.refresh_discovery(self)


func build_discovery_payload() -> Dictionary:
	return LanDiscovery.build_discovery_payload(self)


func start_host(rname: String = "") -> Error:
	close_connection()
	last_error_msg = ""
	# 房间名会进入 UDP 广播和主菜单按钮，限长避免超长文本撑破布局。
	var clean_name: String = LanSessionState.clip_text(rname, "").left(ROOM_NAME_MAX)
	if clean_name != "":
		room_name = clean_name
	peer = ENetMultiplayerPeer.new()
	var err: Error = peer.create_server(GameState.DEFAULT_PORT, MAX_FIGHTERS - 1)
	if err != OK:
		last_error_msg = "开房失败，端口 %d 可能已被占用，请关闭其他房间后重试。" % GameState.DEFAULT_PORT
		peer = null
		return err
	multiplayer.multiplayer_peer = peer
	LanDiscovery.setup_udp_listener(self)
	LanDiscovery.setup_udp_senders(self)
	is_hosting = true
	is_client_connected = false
	GameState.mode = GameState.GameMode.LAN_HOST
	_room_barrier = GameState.domain_barrier_mode
	_room_scale = GameState.arena_scale_mode
	lobby_peers[1] = {"char": GameState.local_char_id, "slot": 0}
	LanSlotSync.refresh_lobby(self)
	return OK


func retry_last_join() -> Error:
	return join_host(last_join_ip, _last_join_port)


func get_firewall_help_text() -> String:
	return "若连不上：① 确认同一 WiFi/热点 ② 允许游戏通过 Windows 防火墙（UDP 27890 联机、27891 搜房）"


static func parse_invite_endpoint(raw: String) -> Dictionary:
	return LanSessionState.parse_invite_endpoint(raw)


static func _is_canonical_ipv4(ip: String) -> bool:
	return LanSessionState.is_canonical_ipv4(ip)


static func valid_room_endpoint(ip: String, port: Variant) -> bool:
	return LanSessionState.valid_room_endpoint(ip, port)


static func save_recent_ip(ip: String) -> void:
	LanSessionState.save_recent_ip(ip)


static func load_recent_ip() -> String:
	return LanSessionState.load_recent_ip()


static func _to_int_safe(value: Variant) -> int:
	return LanSessionState.to_int_safe(value)


static func _clip_text(value: Variant, fallback: String) -> String:
	return LanSessionState.clip_text(value, fallback)


func join_host(ip: String, port: int = GameState.DEFAULT_PORT) -> Error:
	return LanSessionState.join_host(self, ip, port)


func close_connection() -> void:
	LanSessionState.close_connection_reset(self)


func get_ping_tier() -> Dictionary:
	return LanSessionState.get_ping_tier(is_client_connected, current_ping_ms, peer_pings, remote_peer_id)


func get_status_badge_text() -> String:
	return LanSessionState.get_status_badge_text(self)


func is_lan_active() -> bool:
	return (GameState.mode == GameState.GameMode.LAN_HOST or GameState.mode == GameState.GameMode.LAN_CLIENT) \
		and multiplayer.multiplayer_peer != null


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


func _process(delta: float) -> void:
	if not _match_started:
		if _join_deadline_ms > 0 or not _choice_deadlines.is_empty():
			LanSessionState.check_handshakes(self, Time.get_ticks_msec())
		if peer != null:
			_sync_room_modes()
		if is_hosting or _lan_discovery_active or _discovery_until_ms > 0:
			if not _lan_discovery_active and not is_hosting and Time.get_ticks_msec() >= _discovery_until_ms:
				set_lan_discovery_active(false)
			else:
				LanDiscovery.process_discovery(self, delta)
				LanDiscovery.poll_discovery(self)

	# 实时 Ping 测量
	if remote_peer_id != 0 and is_lan_active():
		_ping_timer += delta
		if _ping_timer >= 1.0:
			_ping_timer = 0.0
			var now_ms: int = Time.get_ticks_msec()
			for id: int in multiplayer.get_peers():
				if lobby_peers.has(id):
					_ping_sent[id] = now_ms
					rpc_id(id, "_rpc_ping", now_ms)


func get_slot_owner_peer_id(slot: int) -> int:
	return LanSlotSync.get_slot_owner_peer_id(lobby_peers, slot)


func _publish_slot_configs() -> void:
	var cfg: Dictionary = LanSlotSync.build_slot_config_payload()
	if is_hosting and peer != null and multiplayer.multiplayer_peer != null:
		rpc("_rpc_sync_slot_configs", cfg["chars"], cfg["barriers"], cfg["diffs"], cfg["b_custom"], cfg["d_custom"], cfg["c_custom"])
	else:
		slot_configs_updated.emit()


@rpc("authority", "call_local", "reliable")
func _rpc_sync_slot_configs(chars: Array, barriers: Array, diffs: Array, b_custom: Array = [], d_custom: Array = [], c_custom: Array = []) -> void:
	LanSlotSync.apply_slot_configs(self, chars, barriers, diffs, b_custom, d_custom, c_custom)


func send_barrier_choice(mode_val: int) -> void:
	if _match_started:
		return
	var norm: int = LanSessionState.normalize_barrier_mode(mode_val)
	GameState.set_local_domain_barrier(norm)
	if is_hosting:
		GameState.set_slot_domain_barrier(0, norm, true)
		_publish_slot_configs()
	elif (is_client_connected and peer != null
			and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED
			and multiplayer.get_peers().has(1)):
		rpc_id(1, "_rpc_sync_player_barrier", norm)
	else:
		slot_configs_updated.emit()


@rpc("any_peer", "reliable")
func _rpc_sync_player_barrier(mode_val: int) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if not is_hosting or _match_started or not lobby_peers.has(sender):
		return
	var slot: int = int(lobby_peers[sender].get("slot", -1))
	if slot < 0 or slot >= MAX_FIGHTERS:
		return
	GameState.set_slot_domain_barrier(slot, LanSessionState.normalize_barrier_mode(mode_val), true)
	_publish_slot_configs()


func host_set_ai_slot_char(slot: int, char_id: String) -> void:
	if _match_started or slot < 0 or slot >= MAX_FIGHTERS or not GameState.CHARACTERS.has(char_id):
		return
	if is_lan_active() and (not is_hosting or get_slot_owner_peer_id(slot) != 0):
		return
	GameState.set_slot_char(slot, char_id, true)
	_publish_slot_configs()


func host_set_ai_slot_difficulty(slot: int, diff: int) -> void:
	if _match_started or slot < 0 or slot >= MAX_FIGHTERS:
		return
	if is_lan_active() and (not is_hosting or get_slot_owner_peer_id(slot) != 0):
		return
	GameState.set_slot_ai_difficulty(slot, clampi(diff, 0, GameState.AI_DIFFICULTY_MAX), true)
	_publish_slot_configs()


func host_set_ai_slot_barrier(slot: int, mode_val: int) -> void:
	if _match_started or slot < 0 or slot >= MAX_FIGHTERS:
		return
	if is_lan_active() and (not is_hosting or get_slot_owner_peer_id(slot) != 0):
		return
	GameState.set_slot_domain_barrier(slot, LanSessionState.normalize_barrier_mode(mode_val), true)
	_publish_slot_configs()


func _on_peer_connected(id: int) -> void:
	LanSlotSync.handle_peer_connected(self, id)


func _on_peer_disconnected(id: int) -> void:
	LanSlotSync.handle_peer_disconnected(self, id)


func _on_connected_to_server() -> void:
	if is_client_connected or is_hosting or peer == null:
		return
	is_client_connected = true
	remote_peer_id = 1
	# 同一可靠通道先送形态，选角最后解锁房主的开赛按钮。
	rpc_id(1, "_rpc_sync_player_barrier", GameState.get_local_domain_barrier())
	rpc_id(1, "_rpc_sync_char", GameState.local_char_id)
	peer_connected_game.emit(1)


func _on_connection_failed() -> void:
	if is_hosting or peer == null:
		return
	last_error_msg = "连接房主 %s:%d 超时或被拒绝。请确认房间未满、双方在同一 WiFi / 热点，且防火墙已放行该 UDP 端口。" % [last_join_ip, _last_join_port]
	close_connection()
	if peer == null:
		connection_failed_game.emit()


func _on_server_disconnected() -> void:
	if is_hosting or peer == null:
		return
	last_error_msg = "与房主 %s:%d 的连接已断开。房间可能已关闭或网络中断，请确认后重新加入。" % [last_join_ip, _last_join_port]
	var was_playing: bool = _match_started
	close_connection()
	if peer == null:
		# 兼顾菜单已离树而竞技场尚未 ready 的短窗口。
		_match_interrupted = was_playing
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
	if GameState.CHARACTERS.has(char_id) and str(lobby_peers[sender]["char"]) != char_id:
		_choice_deadlines.erase(sender)
		lobby_peers[sender]["char"] = char_id
		_publish_lobby()


func set_match_config(stage_id: String, fmt: int, barrier_mode: int = -1, scale_mode: int = -1) -> void:
	if not is_hosting or _match_started or not GameState.STAGE_META.has(stage_id):
		return
	if not GameState.MatchFormat.values().has(fmt):
		return
	# 已入房的玩家不能因切换为单挑被静默移出。
	if fmt == GameState.MatchFormat.DUEL_1V1 and lobby_peers.size() > 2:
		return
	var next_barrier: int = GameState.domain_barrier_mode if barrier_mode < 0 else LanSessionState.normalize_barrier_mode(barrier_mode)
	var next_scale: int = GameState.arena_scale_mode if scale_mode < 0 else LanSessionState.normalize_arena_scale_mode(scale_mode)
	rpc("_rpc_sync_match_config", stage_id, fmt, next_barrier, next_scale)
	_apply_match_config(stage_id, fmt, next_barrier, next_scale)
	_emit_lobby()


func set_room_modes(barrier_mode: int, scale_mode: int) -> void:
	set_match_config(GameState.selected_stage_id, int(GameState.match_format), barrier_mode, scale_mode)


func _apply_match_config(stage_id: String, fmt: int, barrier_mode: int = -1, scale_mode: int = -1) -> void:
	GameState.selected_stage_id = stage_id
	GameState.match_format = fmt as GameState.MatchFormat
	if barrier_mode >= 0:
		GameState.domain_barrier_mode = LanSessionState.normalize_barrier_mode(barrier_mode)
	if scale_mode >= 0:
		GameState.arena_scale_mode = LanSessionState.normalize_arena_scale_mode(scale_mode)
	_room_barrier = GameState.domain_barrier_mode
	_room_scale = GameState.arena_scale_mode
	match_config_changed.emit(stage_id, fmt)


@rpc("authority", "reliable")
func _rpc_sync_match_config(stage_id: String, fmt: int, barrier_mode: int = 0, scale_mode: int = 0) -> void:
	if _match_started or not LanSessionState.valid_match_config(stage_id, fmt):
		return
	# 旧包缺少两个模式字段时按 CLOSED / STANDARD 处理。
	_apply_match_config(stage_id, fmt, LanSessionState.normalize_barrier_mode(barrier_mode), LanSessionState.normalize_arena_scale_mode(scale_mode))
	if not lobby_peers.is_empty():
		_emit_lobby()


func _publish_lobby() -> void:
	lobby_peers[1]["char"] = GameState.local_char_id
	rpc("_rpc_sync_lobby", lobby_peers)
	LanSlotSync.refresh_lobby(self)


@rpc("authority", "reliable")
func _rpc_sync_lobby(peers: Dictionary) -> void:
	if not LanSessionState.valid_lobby(peers, multiplayer.get_unique_id(), GameState.get_expected_fighter_count(), _match_started, lobby_peers):
		return
	_join_deadline_ms = 0
	var session: ENetMultiplayerPeer = peer
	var previous: Dictionary = lobby_peers
	lobby_peers = {}
	for id: int in peers:
		lobby_peers[id] = {"slot": peers[id]["slot"], "char": peers[id]["char"]}
	if _match_started and peers.size() < previous.size():
		_match_interrupted = true
	LanSlotSync.refresh_lobby(self)
	for id: int in previous:
		if peer != session:
			return
		if not peers.has(id):
			peer_disconnected_game.emit(id)


func _emit_lobby() -> void:
	if is_hosting and peer != null:
		peer.refuse_new_connections = _match_started or lobby_peers.size() >= GameState.get_expected_fighter_count()
	lobby_updated.emit(lobby_peers.duplicate(true), GameState.selected_stage_id, GameState.match_format)


func host_start_match() -> void:
	if not is_hosting or not is_lan_active() or _match_interrupted or _starting_match:
		return
	_starting_match = true
	_publish_start()
	_starting_match = false


func _publish_start() -> void:
	var slots: Array[Dictionary] = LanSlotSync.build_start_match_slots(self)
	if slots.is_empty():
		return
	rpc("_rpc_start_match_v2", slots, GameState.selected_stage_id, GameState.match_format, GameState.domain_barrier_mode, GameState.arena_scale_mode)


func _begin_match() -> void:
	_join_deadline_ms = 0
	_choice_deadlines.clear()
	_match_started = true
	_match_interrupted = false
	_match_barriers.clear()
	if is_hosting and peer != null:
		peer.refuse_new_connections = true
	set_lan_discovery_active(false)


func _match_barrier_for(slot: int) -> int:
	if _match_started and slot >= 0 and slot < _match_barriers.size():
		return _match_barriers[slot]
	return GameState.get_slot_domain_barrier(slot)


@rpc("authority", "call_local", "reliable")
func _rpc_start_match_v2(slots: Array, stage_id: String, fmt: int, barrier_mode: int = 0, scale_mode: int = 0) -> void:
	LanSlotSync.apply_start_match_v2(self, slots, stage_id, fmt, barrier_mode, scale_mode)


@rpc("authority", "call_local", "reliable")
func _rpc_start_match(p1_char: String, p2_char: String, barrier_mode: int = 0, scale_mode: int = 0) -> void:
	LanSlotSync.apply_start_match_legacy(self, p1_char, p2_char, barrier_mode, scale_mode)


@rpc("any_peer", "unreliable")
func _rpc_ping(ts: int) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if lobby_peers.has(sender) and multiplayer.get_peers().has(sender):
		rpc_id(sender, "_rpc_pong", ts)


@rpc("any_peer", "unreliable")
func _rpc_pong(ts: int) -> void:
	LanSessionState.handle_pong(self, ts)
