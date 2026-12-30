extends RefCounted
## UDP 局域网房间广播、子网探测、组播收发与房间缓存管理模块。

const SessionState = preload("res://scripts/autoload/net/LanSessionState.gd")

const ROOM_TTL_MS: int = 5500
const DISCOVERY_MULTICAST: String = "239.255.27.89"
const PROBE_TAG: String = "AI_FIGHT_PROBE_V1"
const BROADCAST_INTERVAL: float = 0.75
const PROBE_INTERVAL: float = 3.5
const PROBES_PER_FRAME: int = 16
const MAX_DISCOVERED_ROOMS: int = 64
const DISCOVERY_PACKETS_PER_FRAME: int = 24
const MAX_FIGHTERS: int = 4


static func get_lan_interfaces() -> Dictionary:
	var addresses: PackedStringArray = IP.get_local_addresses()
	var names: Dictionary = {}
	for iface: Dictionary in IP.get_local_interfaces():
		var iface_addrs: Array = iface.get("addresses", [])
		for ip_val: Variant in iface_addrs:
			var ip: String = str(ip_val)
			names[ip] = str(iface.get("name", ""))
			if not addresses.has(ip):
				addresses.append(ip)
	var lan: Dictionary = {}
	# 复用菜单的 RFC1918 筛选，排除回环、链路本地和 Clash 的 198.18.0.0/15。
	for ip: String in GameState.rank_lan_ips(addresses):
		lan[ip] = names.get(ip, "")
	return lan


static func setup_udp_listener(nm: Node) -> void:
	var interfaces: Dictionary = get_lan_interfaces()
	if interfaces != nm._lan_interfaces:
		# 切热点或续租后不能继续使用旧地址的套接字和组播成员关系。
		close_udp_sockets(nm)
		nm._lan_interfaces = interfaces
	var udp_listen: PacketPeerUDP = nm._udp_listen
	if udp_listen != null and udp_listen.is_bound():
		return
	udp_listen = PacketPeerUDP.new()
	udp_listen.set_broadcast_enabled(true)
	if udp_listen.bind(GameState.DISCOVERY_PORT, "0.0.0.0") != OK:
		udp_listen.close()
		nm._udp_listen = null
		return
	nm._udp_listen = udp_listen
	nm._udp_receivers.push_front(udp_listen)
	var joined: Dictionary = {}
	for iface_name_val: Variant in nm._lan_interfaces.values():
		var iface_name: String = str(iface_name_val)
		if not iface_name.is_empty() and not joined.has(iface_name):
			# 组播是额外入口，不支持它的网卡仍可收发广播和单播。
			udp_listen.join_multicast_group(DISCOVERY_MULTICAST, iface_name)
			joined[iface_name] = true


static func setup_udp_senders(nm: Node) -> void:
	if nm._udp_send != null:
		return
	nm._netmasks = read_netmasks()
	var udp_send: PacketPeerUDP = PacketPeerUDP.new()
	udp_send.set_broadcast_enabled(true)
	nm._udp_send = udp_send
	nm._udp_receivers.append(udp_send)
	var lan_interfaces: Dictionary = nm._lan_interfaces
	var netmasks: Dictionary = nm._netmasks
	if lan_interfaces.is_empty():
		nm._udp_broadcasts[""] = broadcast_targets(lan_interfaces, netmasks)
	for ip_val: Variant in lan_interfaces:
		var ip: String = str(ip_val)
		nm._udp_broadcasts[ip] = broadcast_targets(lan_interfaces, netmasks, ip)
		var sender: PacketPeerUDP = PacketPeerUDP.new()
		sender.set_broadcast_enabled(true)
		if sender.bind(0, ip) == OK:
			nm._udp_iface_senders[ip] = sender
			nm._udp_receivers.append(sender)
		else:
			sender.close()


static func close_udp_sockets(nm: Node) -> void:
	nm._udp_receivers.clear()
	nm._probe_queue.clear()
	nm._probe_senders.clear()
	nm._probe_index = 0
	nm._probe_recent_ip = ""
	for sender_val: Variant in nm._udp_iface_senders.values():
		var sender: PacketPeerUDP = sender_val
		if sender != null:
			sender.close()
	nm._udp_iface_senders.clear()
	nm._udp_broadcasts.clear()
	var udp_send: PacketPeerUDP = nm._udp_send
	if udp_send != null:
		udp_send.close()
		nm._udp_send = null
	var udp_listen: PacketPeerUDP = nm._udp_listen
	if udp_listen != null:
		udp_listen.close()
		nm._udp_listen = null
	nm._netmasks.clear()
	nm._lan_interfaces.clear()


static func valid_room_stamp(room: Variant) -> bool:
	if not room is Dictionary or not room.get("ip") is String or not SessionState.is_canonical_ipv4(room["ip"]):
		return false
	var stamp: Variant = room.get("time")
	return stamp is int or (stamp is float and is_finite(stamp))


static func prune_rooms(discovered_rooms: Dictionary) -> bool:
	if discovered_rooms.is_empty():
		return false
	var now: int = Time.get_ticks_msec()
	var before: int = discovered_rooms.size()
	for ip: Variant in discovered_rooms.keys():
		var room: Variant = discovered_rooms[ip]
		if not valid_room_stamp(room) or room["time"] > now or room["time"] < now - ROOM_TTL_MS:
			discovered_rooms.erase(ip)
	return before != discovered_rooms.size()


static func get_discovered_rooms_sorted(discovered_rooms: Dictionary) -> Array:
	var rooms: Array = []
	# 外部写入或测试注入的条目可能缺 ip/time；排序前过滤，避免比较器抛脚本错误。
	for room: Variant in discovered_rooms.values():
		if valid_room_stamp(room):
			rooms.append(room)
	rooms.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["time"] == b["time"]:
			return a["ip"] < b["ip"]
		return a["time"] > b["time"]
	)
	return rooms


static func set_lan_discovery_active(nm: Node, active: bool) -> void:
	nm._lan_discovery_active = active and not bool(nm._match_started)
	if bool(nm._lan_discovery_active):
		refresh_discovery(nm)
	elif not bool(nm.is_hosting) or bool(nm._match_started):
		nm._discovery_until_ms = 0
		nm._probe_timer = 0.0
		close_udp_sockets(nm)


static func refresh_discovery(nm: Node) -> void:
	if nm.peer == null and not bool(nm.is_hosting) and not bool(nm.is_client_connected):
		start_probe_round(nm)
		nm._discovery_until_ms = Time.get_ticks_msec() + ROOM_TTL_MS if nm._udp_listen != null or nm._udp_send != null else 0
	prune_rooms(nm.discovered_rooms)
	nm.rooms_updated.emit(nm.discovered_rooms.values())


# Godot 4.4 只列出地址。Windows 只在创建发送套接字时读取掩码。
static func read_netmasks() -> Dictionary:
	var masks: Dictionary = {}
	if OS.get_name() != "Windows":
		return masks
	var output: Array = []
	var exe: String = OS.get_environment("SystemRoot").path_join("System32/ipconfig.exe")
	if OS.execute(exe, [], output) != 0 or output.is_empty():
		return masks
	return parse_netmasks(str(output[0]))


static func parse_netmasks(output: String) -> Dictionary:
	var masks: Dictionary = {}
	var previous: String = ""
	for line: String in output.split("\n"):
		var separator: int = line.find(":")
		if separator < 0:
			continue
		var value: String = line.substr(separator + 1).strip_edges()
		value = value.get_slice("(", 0).strip_edges()
		if value.begins_with("255.") and GameState._valid_ipv4_parts(value.split(".")):
			if not previous.is_empty():
				masks[previous] = value
				previous = ""
		elif SessionState.is_canonical_ipv4(value):
			# 空行、IPv6、适配器说明不能冲掉上一条 IPv4。
			previous = value
	return masks


static func broadcast_targets(lan_interfaces: Dictionary, netmasks: Dictionary, local_ip: String = "") -> Dictionary:
	var targets: Dictionary = {"255.255.255.255": true, DISCOVERY_MULTICAST: true}
	for ip_val: Variant in lan_interfaces:
		var ip: String = str(ip_val)
		if not local_ip.is_empty() and local_ip != ip:
			continue
		var parts: PackedStringArray = ip.split(".")
		targets["%s.%s.%s.255" % [parts[0], parts[1], parts[2]]] = true
		var mask: String = str(netmasks.get(ip, ""))
		if mask.is_empty() or mask in ["255.255.255.254", "255.255.255.255"]:
			continue
		var octets: PackedStringArray = mask.split(".")
		for i: int in range(4):
			parts[i] = str(int(parts[i]) | (255 ^ int(octets[i])))
		targets[".".join(parts)] = true
	return targets


static func send_udp(sender: PacketPeerUDP, target: String, packet: PackedByteArray, port: int = GameState.DISCOVERY_PORT) -> void:
	if sender.set_dest_address(target, port) == OK:
		sender.put_packet(packet)


static func build_discovery_payload(nm: Node) -> Dictionary:
	var lobby_peers: Dictionary = nm.lobby_peers
	return {
		"tag": "AI_FIGHT_ROOM_V1",
		"name": str(nm.room_name),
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


static func broadcast_room(nm: Node) -> void:
	var payload: PackedByteArray = JSON.stringify(build_discovery_payload(nm)).to_utf8_buffer()
	var udp_broadcasts: Dictionary = nm._udp_broadcasts
	var udp_iface_senders: Dictionary = nm._udp_iface_senders
	var udp_send: PacketPeerUDP = nm._udp_send
	for ip_val: Variant in udp_broadcasts:
		var ip: String = str(ip_val)
		var sender: PacketPeerUDP = udp_iface_senders.get(ip, udp_send)
		var targets: Dictionary = udp_broadcasts[ip]
		for target_val: Variant in targets:
			send_udp(sender, str(target_val), payload)


static func queue_probe(nm: Node, sender: PacketPeerUDP, target: String) -> void:
	nm._probe_senders.append(sender)
	nm._probe_queue.append(target)


static func start_probe_round(nm: Node) -> void:
	nm._probe_timer = 0.0
	setup_udp_listener(nm)
	if DisplayServer.get_name() == "headless":
		return
	setup_udp_senders(nm)
	var recent: String = SessionState.load_recent_ip()
	nm._probe_index = 0
	# 网卡和最近 IP 不变时只回绕游标。发包时不拼字符串、不移除队首、不重复编码 JSON。
	if not nm._probe_queue.is_empty() and recent == str(nm._probe_recent_ip):
		return
	nm._probe_recent_ip = recent
	nm._probe_queue.clear()
	nm._probe_senders.clear()
	var subnets: Dictionary = {}
	var udp_broadcasts: Dictionary = nm._udp_broadcasts
	var udp_iface_senders: Dictionary = nm._udp_iface_senders
	var udp_send: PacketPeerUDP = nm._udp_send
	var lan_interfaces: Dictionary = nm._lan_interfaces
	for ip_val: Variant in udp_broadcasts:
		var ip: String = str(ip_val)
		var sender: PacketPeerUDP = udp_iface_senders.get(ip, udp_send)
		var targets: Dictionary = udp_broadcasts[ip]
		for target_val: Variant in targets:
			queue_probe(nm, sender, str(target_val))
		if ip.is_empty():
			continue
		var prefix: String = ip.left(ip.rfind(".") + 1)
		if not subnets.has(prefix) or sender != udp_send:
			subnets[prefix] = sender
	# 相同 /24 只探测一次。优先热点网关和仍在本地子网内的上次直连地址。
	for prefix_val: Variant in subnets:
		var prefix: String = str(prefix_val)
		var subnet_sender: PacketPeerUDP = subnets[prefix]
		var gateway: String = prefix + "1"
		if not lan_interfaces.has(gateway):
			queue_probe(nm, subnet_sender, gateway)
		if recent.begins_with(prefix) and recent != gateway and not lan_interfaces.has(recent) \
				and not recent.ends_with(".0") and not recent.ends_with(".255"):
			queue_probe(nm, subnet_sender, recent)
	for suffix: int in range(2, 255):
		for prefix_val: Variant in subnets:
			var prefix: String = str(prefix_val)
			var target: String = prefix + str(suffix)
			if target != recent and not lan_interfaces.has(target):
				queue_probe(nm, subnets[prefix], target)


static func process_discovery(nm: Node, delta: float) -> void:
	var peer: ENetMultiplayerPeer = nm.peer
	if bool(nm.is_hosting) and peer != null and not peer.refuse_new_connections:
		nm._probe_timer = float(nm._probe_timer) + delta
		if float(nm._probe_timer) >= PROBE_INTERVAL:
			nm._probe_timer = 0.0
			setup_udp_listener(nm)
			setup_udp_senders(nm)
		nm._broadcast_timer = float(nm._broadcast_timer) + delta
		if float(nm._broadcast_timer) >= BROADCAST_INTERVAL:
			nm._broadcast_timer = 0.0
			broadcast_room(nm)
		return
	if peer != null or bool(nm.is_hosting) or bool(nm.is_client_connected) or DisplayServer.get_name() == "headless":
		return
	var probe_queue: PackedStringArray = nm._probe_queue
	if bool(nm._lan_discovery_active):
		nm._probe_timer = float(nm._probe_timer) + delta
		if float(nm._probe_timer) >= PROBE_INTERVAL and int(nm._probe_index) >= probe_queue.size():
			start_probe_round(nm)
			probe_queue = nm._probe_queue
	# 手动刷新也能单独完成一轮。所有网卡、广播和单播共用一帧预算。
	var stop: int = mini(int(nm._probe_index) + PROBES_PER_FRAME, probe_queue.size())
	var probe_senders: Array[PacketPeerUDP] = nm._probe_senders
	var probe_packet: PackedByteArray = nm._probe_packet
	while int(nm._probe_index) < stop:
		var idx: int = int(nm._probe_index)
		send_udp(probe_senders[idx], probe_queue[idx], probe_packet)
		nm._probe_index = idx + 1


static func reply_to_probe(nm: Node, src_ip: String, src_port: int) -> void:
	var peer: ENetMultiplayerPeer = nm.peer
	if not bool(nm.is_hosting) or peer == null or peer.refuse_new_connections or bool(nm._match_started):
		return
	var udp_listen: PacketPeerUDP = nm._udp_listen
	if udp_listen == null or src_port < 1 or src_port > 65535:
		return
	# 从发现端口原路回包，兼容只放行请求对应回包的防火墙。两个目标相同时只回一次。
	var payload: PackedByteArray = JSON.stringify(build_discovery_payload(nm)).to_utf8_buffer()
	send_udp(udp_listen, src_ip, payload, src_port)
	if src_port != GameState.DISCOVERY_PORT:
		send_udp(udp_listen, src_ip, payload)


static func poll_discovery(nm: Node) -> void:
	var discovered_rooms: Dictionary = nm.discovered_rooms
	var changed: bool = prune_rooms(discovered_rooms)
	# 固定监听端口和探测源端口都要收包。所有套接字共享单帧接收上限。
	var budget: int = DISCOVERY_PACKETS_PER_FRAME
	var udp_listen: PacketPeerUDP = nm._udp_listen
	var is_hosting: bool = bool(nm.is_hosting)
	var lan_interfaces: Dictionary = nm._lan_interfaces
	for socket: PacketPeerUDP in nm._udp_receivers:
		if not socket.is_bound() or (is_hosting and socket != udp_listen):
			continue
		while budget > 0 and socket.get_available_packet_count() > 0:
			budget -= 1
			var packet: PackedByteArray = socket.get_packet()
			var src_ip: String = socket.get_packet_ip()
			if packet.is_empty() or packet.size() > 2048 or not SessionState.is_canonical_ipv4(src_ip):
				continue
			if is_hosting and lan_interfaces.has(src_ip):
				continue
			var raw: String = packet.get_string_from_utf8()
			if raw.is_empty():
				continue
			var json: JSON = JSON.new()
			if json.parse(raw) != OK or not json.data is Dictionary:
				continue
			var info: Dictionary = json.data
			if info.get("tag") == PROBE_TAG:
				if socket == udp_listen:
					reply_to_probe(nm, src_ip, socket.get_packet_port())
				continue
			if not info.get("tag") is String or info["tag"] != "AI_FIGHT_ROOM_V1":
				continue
			if discovered_rooms.size() >= MAX_DISCOVERED_ROOMS and not discovered_rooms.has(src_ip):
				continue
			# 赛制是三值枚举，只接受已知值；非法值回落到单挑而不是被截断成 4P。
			var raw_fmt: int = SessionState.to_int_safe(info.get("format", GameState.MatchFormat.DUEL_1V1))
			var fmt: GameState.MatchFormat = raw_fmt as GameState.MatchFormat if GameState.MatchFormat.values().has(raw_fmt) else GameState.MatchFormat.DUEL_1V1
			var capacity: int = 2 if fmt == GameState.MatchFormat.DUEL_1V1 else MAX_FIGHTERS
			var barrier: int = clampi(SessionState.to_int_safe(info.get("barrier", info.get("barrier_mode", 0))), 0, 1)
			var scale: int = clampi(SessionState.to_int_safe(info.get("scale", info.get("arena_scale_mode", 0))), 0, 1)
			var port: int = SessionState.to_int_safe(info.get("port", GameState.DEFAULT_PORT))
			if not SessionState.valid_room_endpoint(src_ip, port):
				continue
			var room: Dictionary = {
				"ip": src_ip,
				"port": port,
				"name": SessionState.clip_text(info.get("name", "AI角斗场房间"), "AI角斗场房间"),
				"char": SessionState.clip_text(info.get("char", "whale"), "whale"),
				"stage": SessionState.clip_text(info.get("stage", "star_temple"), "star_temple"),
				"format": fmt,
				"barrier": barrier,
				"scale": scale,
				"barrier_mode": barrier,
				"arena_scale_mode": scale,
				"players": clampi(SessionState.to_int_safe(info.get("players", 1)), 1, capacity),
				"max_players": capacity,
				"ver": SessionState.clip_text(info.get("ver", ""), ""),
			}
			var previous: Dictionary = discovered_rooms.get(src_ip, {})
			room["time"] = previous.get("time", 0)
			if previous != room:
				changed = true
			room["time"] = Time.get_ticks_msec()
			discovered_rooms[src_ip] = room
	if changed:
		nm.rooms_updated.emit(discovered_rooms.values())
