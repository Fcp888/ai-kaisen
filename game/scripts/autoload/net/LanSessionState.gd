extends RefCounted
## LAN 联机协议校验、地址解析、状态徽章与连接复位纯辅助模块。

const DEFAULT_PORT: int = 27890
const RECENT_LAN_PATH: String = "user://lan_recent.cfg"
const DISCOVERY_FIELD_MAX: int = 48
const INVITE_TEXT_MAX: int = 4096
const HANDSHAKE_TIMEOUT_MS: int = 10000
const MAX_FIGHTERS: int = 4
const PING_MAX_MS: int = 9999


static func parse_invite_endpoint(raw: String) -> Dictionary:
	var fallback_port: int = DEFAULT_PORT
	# 超长粘贴（整段聊天记录）没有可信的 IP 信息，直接拒绝，避免在主线程做大段正则扫描。
	if raw.length() > INVITE_TEXT_MAX:
		return {"ok": false, "ip": "", "port": fallback_port}
	var text: String = raw.strip_edges()
	if text.is_empty():
		return {"ok": false, "ip": "", "port": fallback_port}
	# 支持纯 IP、IP:端口，以及带中文/全角冒号与房间说明的整段邀请口令。
	var re: RegEx = RegEx.new()
	if re.compile(r"(?<![\d.+-])(?<!::)(?<![a-fA-F0-9]:)((?:[0-9]{1,3}\.){3}[0-9]{1,3})(?:\s*[:：]\s*([0-9]+)(?![\d.a-zA-Z_])|(?!\s*[:：]))(?![\d.])") != OK:
		return {"ok": false, "ip": "", "port": fallback_port}
	for m: RegExMatch in re.search_all(text):
		var ip: String = m.get_string(1)
		if not is_canonical_ipv4(ip):
			continue
		var port_str: String = m.get_string(2)
		var port: int = fallback_port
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
static func is_canonical_ipv4(ip: String) -> bool:
	# 保留 127.0.0.1 本机联调，排除未指定、组播和保留地址。
	if ip.length() > 15:
		return false
	var parts: PackedStringArray = ip.split(".")
	if not GameState._valid_ipv4_parts(parts):
		return false
	var first: int = int(parts[0])
	return first > 0 and first < 224


static func valid_room_endpoint(ip: String, port: Variant) -> bool:
	return is_canonical_ipv4(ip) and (port is int or port is float) and is_finite(float(port)) \
		and port >= 1 and port <= 65535 and port == int(port) and port != GameState.DISCOVERY_PORT


static func save_recent_ip(ip: String) -> void:
	var clean: String = ip.strip_edges()
	if not is_canonical_ipv4(clean):
		return
	var cfg: ConfigFile = ConfigFile.new()
	cfg.load(RECENT_LAN_PATH)
	cfg.set_value("lan", "recent_ip", clean)
	cfg.save(RECENT_LAN_PATH)


static func load_recent_ip() -> String:
	var cfg: ConfigFile = ConfigFile.new()
	if cfg.load(RECENT_LAN_PATH) != OK:
		return ""
	var saved: String = str(cfg.get_value("lan", "recent_ip", "")).strip_edges()
	return saved if is_canonical_ipv4(saved) else ""


static func to_int_safe(value: Variant) -> int:
	if value is int:
		return value
	if value is float:
		return int(value) if is_finite(value) and absf(value) <= 2147483647.0 and floorf(value) == value else 0
	if value is String:
		var text: String = (value as String).strip_edges()
		return text.to_int() if text.length() <= 10 and text.is_valid_int() else 0
	return 0


static func clip_text(value: Variant, fallback: String) -> String:
	# 仅接受字符串，去掉控制字符并限长，避免畸形广播把菜单按钮撑破。
	if not value is String:
		return fallback
	var text: String = (value as String).strip_edges()
	var clean: String = ""
	for ch: String in text:
		if ch.unicode_at(0) >= 32 and ch != "\u007f":
			clean += ch
			if clean.length() == DISCOVERY_FIELD_MAX:
				break
	return clean if clean != "" else fallback


static func normalize_barrier_mode(value: Variant) -> int:
	var raw: int = to_int_safe(value)
	return GameState.DomainBarrierMode.OPEN if raw == GameState.DomainBarrierMode.OPEN else GameState.DomainBarrierMode.CLOSED


static func normalize_arena_scale_mode(value: Variant) -> int:
	var raw: int = to_int_safe(value)
	return GameState.ArenaScaleMode.GIANT if raw == GameState.ArenaScaleMode.GIANT else GameState.ArenaScaleMode.STANDARD


static func valid_match_config(stage_id: String, fmt: int) -> bool:
	return GameState.STAGE_META.has(stage_id) and GameState.MatchFormat.values().has(fmt)


# 等待选角时允许空字符串，开赛后允许离线玩家留下空槽，但不允许两个真人占同一槽。
static func valid_lobby(
		peers: Dictionary,
		local_id: int,
		capacity: int,
		match_started: bool,
		current_lobby: Dictionary) -> bool:
	if peers.size() > capacity or not peers.has(1) or not peers.has(local_id):
		return false
	var used: Dictionary = {}
	for id: Variant in peers:
		if not id is int or id < 1 or id > 2147483647 or not peers[id] is Dictionary:
			return false
		var entry: Dictionary = peers[id]
		var slot: Variant = entry.get("slot")
		var choice: Variant = entry.get("char")
		if not slot is int or slot < 0 or slot >= capacity or used.has(slot) or (slot == 0) != (id == 1):
			return false
		if not match_started and slot >= peers.size():
			return false
		if match_started and not current_lobby.is_empty():
			# 局内快照只允许离房；选角和槽位只能在下一份开赛快照里改变。
			if not current_lobby.has(id) or current_lobby[id]["slot"] != slot or current_lobby[id]["char"] != choice:
				return false
		if not choice is String or not (GameState.CHARACTERS.has(choice) or (choice == "" and id != 1 and not match_started)):
			return false
		used[slot] = true
	return true


# 原子验收完整快照。失败时不清大厅、不改 AI 选角，也不发开赛信号。
static func validated_start_peers(slots: Array, stage_id: String, fmt: int, local_id: int) -> Dictionary:
	var capacity: int = 2 if fmt == GameState.MatchFormat.DUEL_1V1 else MAX_FIGHTERS
	if not valid_match_config(stage_id, fmt) or slots.size() != capacity:
		return {}
	var humans: Dictionary = {}
	for i: int in range(capacity):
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


static func get_ping_tier(
		is_client_connected: bool,
		current_ping_ms: int,
		peer_pings: Dictionary,
		remote_peer_id: int) -> Dictionary:
	# 已收到回包的 0ms 也属于有效测量。
	var ms: int = current_ping_ms
	if not is_client_connected or ms < 0 or (ms == 0 and not peer_pings.has(remote_peer_id)):
		return {"ms": 0, "bars": 0, "label": "离线", "color": Color("#64748B")}
	if ms < 30:
		return {"ms": ms, "bars": 4, "label": "极佳", "color": Color("#2ED5A8")}
	if ms < 80:
		return {"ms": ms, "bars": 3, "label": "流畅", "color": Color("#A3E635")}
	if ms < 150:
		return {"ms": ms, "bars": 2, "label": "一般", "color": Color("#F59E0B")}
	return {"ms": ms, "bars": 1, "label": "延迟", "color": Color("#EF4444")}


static func get_status_badge_text(nm: Node) -> String:
	var lobby_peers: Dictionary = nm.lobby_peers
	var players: String = "%d/%d 人" % [lobby_peers.size(), GameState.get_expected_fighter_count()]
	if bool(nm.is_hosting):
		return "房主 · " + players
	if bool(nm.is_client_connected):
		var status: String = "已连接"
		if not lobby_peers.is_empty() and GameState.get_expected_fighter_count() == 4:
			status += " · " + players
		var tier: Dictionary = nm.get_ping_tier()
		var bars: int = int(tier["bars"])
		return status + (" · %dms " % int(nm.current_ping_ms) + "▂▄▆█".left(bars) if bars > 0 else "")
	var peer: ENetMultiplayerPeer = nm.peer
	if peer != null and is_instance_valid(peer) and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTING:
		return "正在连接房主"
	if Time.get_ticks_msec() < int(nm._discovery_until_ms):
		return "正在搜寻房间"
	return "未联机"


static func check_handshakes(nm: Node, now: int) -> void:
	# ENet 连接成功后还需等房主确认本机槽位，不能无限等待首个有效快照。
	if int(nm._join_deadline_ms) > 0 and now >= int(nm._join_deadline_ms):
		nm._on_connection_failed()
		return
	var choice_deadlines: Dictionary = nm._choice_deadlines
	if not bool(nm.is_hosting) or nm.peer == null or choice_deadlines.is_empty():
		return
	var session: ENetMultiplayerPeer = nm.peer
	for id: int in choice_deadlines.keys():
		# 离房信号可同步关闭房间或令另一名玩家完成选角。
		if nm.peer != session or bool(nm._match_started):
			return
		if choice_deadlines.has(id) and now >= int(choice_deadlines[id]):
			choice_deadlines.erase(id)
			# force 断开没有 peer_disconnected 信号，走同一条清理路径。
			if nm.multiplayer.get_peers().has(id):
				session.disconnect_peer(id, true)
			nm._on_peer_disconnected(id)


static func close_connection_reset(nm: Node) -> void:
	nm._discovery_until_ms = 0
	nm._lan_discovery_active = false
	nm._probe_timer = 0.0
	var peer_pings: Dictionary = nm.peer_pings
	var lobby_peers: Dictionary = nm.lobby_peers
	var had_ping: bool = not peer_pings.is_empty() or int(nm.current_ping_ms) != 0
	var had_lobby: bool = not lobby_peers.is_empty()
	var had_config: bool = had_lobby or int(nm._room_barrier) >= 0 or bool(nm._match_started)
	var local_choice: String = GameState.local_char_id
	nm._join_deadline_ms = 0
	nm._choice_deadlines.clear()
	nm._close_peer(nm.multiplayer)
	nm._close_udp_sockets()
	nm.is_hosting = false
	nm.is_client_connected = false
	nm.remote_peer_id = 0
	nm.current_ping_ms = 0
	nm._first_remote_char = ""
	nm._match_started = false
	nm._match_interrupted = false
	nm._match_barriers.clear()
	nm._starting_match = false
	nm._room_barrier = -1
	nm._room_scale = -1
	nm._ping_timer = 0.0
	nm._broadcast_timer = 0.0
	peer_pings.clear()
	nm._ping_sent.clear()
	lobby_peers.clear()
	# 联机模式随连接一起结束。只回收 LAN_* 标记，不覆盖单机 TRAINING 等玩家选择；
	# 否则断线回大厅后 mode 残留会让依赖 mode == VS_AI 的单机逻辑被静默跳过。
	if GameState.mode == GameState.GameMode.LAN_HOST or GameState.mode == GameState.GameMode.LAN_CLIENT:
		GameState.mode = GameState.GameMode.VS_AI
	# 配置 RPC 可能先于首份大厅快照抵达。中途退出也要清空房间槽位，并保留本机选角。
	if had_config:
		GameState.reset_slot_customizations()
		GameState.sync_lan_peers(lobby_peers, 1)
		GameState.local_char_id = local_choice
	if had_lobby:
		nm._emit_lobby()
	if had_config and nm.peer == null:
		nm.slot_configs_updated.emit()
	if had_ping and nm.peer == null:
		nm.ping_updated.emit(0)


static func join_host(nm: Node, ip: String, port: int = GameState.DEFAULT_PORT) -> Error:
	nm.last_error_msg = ""
	ip = ip.strip_edges()
	# 手动直连允许直接粘贴整段邀请口令，自动提取 IP 与可选端口。
	if not is_canonical_ipv4(ip):
		var parsed: Dictionary = parse_invite_endpoint(ip)
		if bool(parsed.get("ok", false)):
			if port == GameState.DEFAULT_PORT and int(parsed["port"]) != DEFAULT_PORT:
				port = int(parsed["port"])
			ip = str(parsed["ip"])
	if not is_canonical_ipv4(ip):
		nm.last_error_msg = "没识别到有效 IP：请填写如 192.168.1.25 的房主 IP，或直接粘贴房主发来的邀请口令。"
		return ERR_INVALID_PARAMETER
	if port < 1 or port > 65535:
		nm.last_error_msg = "房间端口无效，请刷新房间后重试。"
		return ERR_INVALID_PARAMETER
	if port == GameState.DISCOVERY_PORT:
		nm.last_error_msg = "该端口用于房间广播，请使用房主的联机端口。"
		return ERR_INVALID_PARAMETER
	nm.last_join_ip = ip
	nm._last_join_port = port
	# 广播仅用于预览。按 IP 缓存的房间可能已过期或端口不同，等房主 RPC 确认配置。
	# 重复 join/host 必须彻底关掉旧 peer，否则旧握手包会悬挂并泄漏。
	# 不做"同地址直接返回 OK"的去重：那会吞掉超时后的重试，导致重连卡死。
	nm.close_connection()
	var client_peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	var err: Error = client_peer.create_client(ip, port)
	if err != OK:
		nm.last_error_msg = "无法连接 %s:%d（%s），请检查网络和房主地址。" % [ip, port, error_string(err)]
		nm.peer = null
		return err
	nm.peer = client_peer
	nm.multiplayer.multiplayer_peer = client_peer
	nm.is_hosting = false
	GameState.mode = GameState.GameMode.LAN_CLIENT
	nm._join_deadline_ms = Time.get_ticks_msec() + HANDSHAKE_TIMEOUT_MS
	return OK


static func handle_pong(nm: Node, ts: int) -> void:
	var sender: int = nm.multiplayer.get_remote_sender_id()
	var lobby_peers: Dictionary = nm.lobby_peers
	if not lobby_peers.has(sender) or not nm.multiplayer.get_peers().has(sender):
		return
	# 只接受本端发出过的 ping 回包，拒绝过期与伪造时间戳造成的负延迟。
	var ping_sent: Dictionary = nm._ping_sent
	var sent: Variant = ping_sent.get(sender)
	if not (sent is int or sent is float):
		return
	if ts != int(sent):
		return
	var now_ms: int = Time.get_ticks_msec()
	var rtt: int = now_ms - ts
	if rtt < 0 or rtt > PING_MAX_MS:
		return
	ping_sent.erase(sender)
	nm.peer_pings[sender] = rtt
	if sender == int(nm.remote_peer_id):
		nm.current_ping_ms = rtt
	nm.ping_updated.emit(int(nm.current_ping_ms))
