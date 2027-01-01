extends RefCounted
## LAN 发现轮询、房间生命周期、连接回调与槽位操作辅助模块。

const LanDiscovery = preload("res://scripts/autoload/net/LanDiscovery.gd")
const LanSessionState = preload("res://scripts/autoload/net/LanSessionState.gd")
const LanSlotSync = preload("res://scripts/autoload/net/LanSlotSync.gd")

const ROOM_NAME_MAX: int = 24
const MAX_FIGHTERS: int = 4


static func bind_multiplayer_signals(nm: Node) -> void:
	nm.multiplayer.peer_connected.connect(nm._on_peer_connected)
	nm.multiplayer.peer_disconnected.connect(nm._on_peer_disconnected)
	nm.multiplayer.connected_to_server.connect(nm._on_connected_to_server)
	nm.multiplayer.connection_failed.connect(nm._on_connection_failed)
	nm.multiplayer.server_disconnected.connect(nm._on_server_disconnected)


static func _disconnect_if_connected(event: Signal, callback: Callable) -> void:
	if event.is_connected(callback):
		event.disconnect(callback)


static func close_peer(nm: Node, api: MultiplayerAPI) -> void:
	var closing: ENetMultiplayerPeer = nm.peer
	nm.peer = null
	if closing == null:
		return
	if is_instance_valid(api) and api.multiplayer_peer == closing:
		api.multiplayer_peer = null
	closing.close()


static func teardown_node(nm: Node) -> void:
	nm.set_process(false)
	var api: MultiplayerAPI = nm.multiplayer
	if is_instance_valid(api):
		_disconnect_if_connected(api.peer_connected, nm._on_peer_connected)
		_disconnect_if_connected(api.peer_disconnected, nm._on_peer_disconnected)
		_disconnect_if_connected(api.connected_to_server, nm._on_connected_to_server)
		_disconnect_if_connected(api.connection_failed, nm._on_connection_failed)
		_disconnect_if_connected(api.server_disconnected, nm._on_server_disconnected)
	close_peer(nm, api)
	LanDiscovery.close_udp_sockets(nm)
	nm._choice_deadlines.clear()
	nm._match_barriers.clear()
	nm.discovered_rooms.clear()
	nm.lobby_peers.clear()
	nm.peer_pings.clear()
	nm._ping_sent.clear()


static func get_firewall_help_text() -> String:
	return "若连不上：① 确认同一 WiFi/热点 ② 允许游戏通过 Windows 防火墙（UDP 27890 联机、27891 搜房）"


static func start_host(nm: Node, rname: String) -> Error:
	nm.close_connection()
	nm.last_error_msg = ""
	# 房间名会进入 UDP 广播和主菜单按钮，限长避免超长文本撑破布局。
	var clean_name: String = LanSessionState.clip_text(rname, "").left(ROOM_NAME_MAX)
	if clean_name != "":
		nm.room_name = clean_name
	var server_peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	var err: Error = server_peer.create_server(GameState.DEFAULT_PORT, MAX_FIGHTERS - 1)
	if err != OK:
		nm.last_error_msg = "开房失败，端口 %d 可能已被占用，请关闭其他房间后重试。" % GameState.DEFAULT_PORT
		nm.peer = null
		return err
	nm.peer = server_peer
	nm.multiplayer.multiplayer_peer = server_peer
	LanDiscovery.setup_udp_listener(nm)
	LanDiscovery.setup_udp_senders(nm)
	nm.is_hosting = true
	nm.is_client_connected = false
	GameState.mode = GameState.GameMode.LAN_HOST
	nm._room_barrier = GameState.domain_barrier_mode
	nm._room_scale = GameState.arena_scale_mode
	nm.lobby_peers[1] = {"char": GameState.local_char_id, "slot": 0}
	LanSlotSync.refresh_lobby(nm)
	return OK


static func sync_room_modes(nm: Node) -> void:
	# 菜单按钮直接写 GameState。大厅里仅房主能改配置，满员停播时也要同步。
	if bool(nm._match_started) or int(nm._room_barrier) < 0:
		return
	if int(nm._room_barrier) == GameState.domain_barrier_mode and int(nm._room_scale) == GameState.arena_scale_mode:
		return
	if bool(nm.is_hosting):
		nm.set_room_modes(GameState.domain_barrier_mode, GameState.arena_scale_mode)
	elif bool(nm.is_client_connected):
		nm._apply_match_config(GameState.selected_stage_id, GameState.match_format, int(nm._room_barrier), int(nm._room_scale))


static func process_tick(nm: Node, delta: float) -> void:
	if not bool(nm._match_started):
		if int(nm._join_deadline_ms) > 0 or not nm._choice_deadlines.is_empty():
			LanSessionState.check_handshakes(nm, Time.get_ticks_msec())
		if nm.peer != null:
			sync_room_modes(nm)
		if bool(nm.is_hosting) or bool(nm._lan_discovery_active) or int(nm._discovery_until_ms) > 0:
			if not bool(nm._lan_discovery_active) and not bool(nm.is_hosting) and Time.get_ticks_msec() >= int(nm._discovery_until_ms):
				nm.set_lan_discovery_active(false)
			else:
				LanDiscovery.process_discovery(nm, delta)
				LanDiscovery.poll_discovery(nm)
	# 实时 Ping 测量
	if int(nm.remote_peer_id) != 0 and nm.is_lan_active():
		nm._ping_timer = float(nm._ping_timer) + delta
		if float(nm._ping_timer) >= 1.0:
			nm._ping_timer = 0.0
			var now_ms: int = Time.get_ticks_msec()
			for id: int in nm.multiplayer.get_peers():
				if nm.lobby_peers.has(id):
					nm._ping_sent[id] = now_ms
					nm.rpc_id(id, "_rpc_ping", now_ms)


static func send_barrier_choice(nm: Node, mode_val: int) -> void:
	if bool(nm._match_started):
		return
	var norm: int = LanSessionState.normalize_barrier_mode(mode_val)
	GameState.set_local_domain_barrier(norm)
	if bool(nm.is_hosting):
		GameState.set_slot_domain_barrier(0, norm, true)
		nm._publish_slot_configs()
	elif (bool(nm.is_client_connected) and nm.peer != null
			and nm.peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED
			and nm.multiplayer.get_peers().has(1)):
		nm.rpc_id(1, "_rpc_sync_player_barrier", norm)
	else:
		nm.slot_configs_updated.emit()


static func handle_rpc_sync_player_barrier(nm: Node, mode_val: int) -> void:
	var sender: int = nm.multiplayer.get_remote_sender_id()
	if not bool(nm.is_hosting) or bool(nm._match_started) or not nm.lobby_peers.has(sender):
		return
	var slot: int = int(nm.lobby_peers[sender].get("slot", -1))
	if slot < 0 or slot >= MAX_FIGHTERS:
		return
	GameState.set_slot_domain_barrier(slot, LanSessionState.normalize_barrier_mode(mode_val), true)
	nm._publish_slot_configs()


static func _can_edit_ai_slot(nm: Node, slot: int) -> bool:
	if bool(nm._match_started) or slot < 0 or slot >= MAX_FIGHTERS:
		return false
	if nm.is_lan_active() and (not bool(nm.is_hosting) or nm.get_slot_owner_peer_id(slot) != 0):
		return false
	return true


static func host_set_ai_slot_char(nm: Node, slot: int, char_id: String) -> void:
	if not _can_edit_ai_slot(nm, slot) or not GameState.CHARACTERS.has(char_id):
		return
	GameState.set_slot_char(slot, char_id, true)
	nm._publish_slot_configs()


static func host_set_ai_slot_difficulty(nm: Node, slot: int, diff: int) -> void:
	if not _can_edit_ai_slot(nm, slot):
		return
	GameState.set_slot_ai_difficulty(slot, clampi(diff, 0, GameState.AI_DIFFICULTY_MAX), true)
	nm._publish_slot_configs()


static func host_set_ai_slot_barrier(nm: Node, slot: int, mode_val: int) -> void:
	if not _can_edit_ai_slot(nm, slot):
		return
	GameState.set_slot_domain_barrier(slot, LanSessionState.normalize_barrier_mode(mode_val), true)
	nm._publish_slot_configs()


static func handle_connected_to_server(nm: Node) -> void:
	if bool(nm.is_client_connected) or bool(nm.is_hosting) or nm.peer == null:
		return
	nm.is_client_connected = true
	nm.remote_peer_id = 1
	# 同一可靠通道先送形态，选角最后解锁房主的开赛按钮。
	nm.rpc_id(1, "_rpc_sync_player_barrier", GameState.get_local_domain_barrier())
	nm.rpc_id(1, "_rpc_sync_char", GameState.local_char_id)
	nm.peer_connected_game.emit(1)


static func handle_connection_failed(nm: Node) -> void:
	if bool(nm.is_hosting) or nm.peer == null:
		return
	nm.last_error_msg = "连接房主 %s:%d 超时或被拒绝。请确认房间未满、双方在同一 WiFi / 热点，且防火墙已放行该 UDP 端口。" % [str(nm.last_join_ip), int(nm._last_join_port)]
	nm.close_connection()
	if nm.peer == null:
		nm.connection_failed_game.emit()


static func handle_server_disconnected(nm: Node) -> void:
	if bool(nm.is_hosting) or nm.peer == null:
		return
	nm.last_error_msg = "与房主 %s:%d 的连接已断开。房间可能已关闭或网络中断，请确认后重新加入。" % [str(nm.last_join_ip), int(nm._last_join_port)]
	var was_playing: bool = bool(nm._match_started)
	nm.close_connection()
	if nm.peer == null:
		# 兼顾菜单已离树而竞技场尚未 ready 的短窗口。
		nm._match_interrupted = was_playing
		nm.peer_disconnected_game.emit(1)


static func send_char_choice(nm: Node, char_id: String) -> void:
	if not GameState.CHARACTERS.has(char_id) or bool(nm._match_started):
		return
	GameState.local_char_id = char_id
	if bool(nm.is_hosting):
		nm._publish_lobby()
	elif (bool(nm.is_client_connected) and nm.peer != null
			and nm.peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED
			and nm.multiplayer.get_peers().has(1)):
		nm.rpc_id(1, "_rpc_sync_char", char_id)


static func handle_rpc_sync_char(nm: Node, char_id: String) -> void:
	var sender: int = nm.multiplayer.get_remote_sender_id()
	if not bool(nm.is_hosting) or bool(nm._match_started) or not nm.lobby_peers.has(sender):
		return
	if GameState.CHARACTERS.has(char_id) and str(nm.lobby_peers[sender]["char"]) != char_id:
		nm._choice_deadlines.erase(sender)
		nm.lobby_peers[sender]["char"] = char_id
		nm._publish_lobby()
