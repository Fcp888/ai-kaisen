extends RefCounted
## LAN 房间槽位配置同步、断线紧凑平移、大厅刷新与开赛快照装配模块。

const SessionState = preload("res://scripts/autoload/net/LanSessionState.gd")

const MAX_FIGHTERS: int = 4


static func get_slot_owner_peer_id(lobby_peers: Dictionary, slot: int) -> int:
	for id: int in lobby_peers:
		var entry: Dictionary = lobby_peers[id]
		if int(entry.get("slot", -1)) == slot:
			return id
	return 0


static func build_slot_config_payload() -> Dictionary:
	var chars: Array[String] = []
	var barriers: Array[int] = []
	var diffs: Array[int] = []
	var b_custom: Array[bool] = []
	var d_custom: Array[bool] = []
	var c_custom: Array[bool] = []
	for s: int in range(MAX_FIGHTERS):
		chars.append(GameState.slot_chars[s] if s < GameState.slot_chars.size() else GameState.DEFAULT_SLOT_CHARS[s])
		barriers.append(GameState.get_slot_domain_barrier(s))
		diffs.append(GameState.get_slot_ai_difficulty(s))
		b_custom.append(GameState.is_slot_barrier_customized(s))
		d_custom.append(GameState._slot_diff_custom[s] if s < GameState._slot_diff_custom.size() else false)
		c_custom.append(GameState.is_slot_char_customized(s))
	return {
		"chars": chars,
		"barriers": barriers,
		"diffs": diffs,
		"b_custom": b_custom,
		"d_custom": d_custom,
		"c_custom": c_custom,
	}


static func apply_slot_configs(
		nm: Node,
		chars: Array,
		barriers: Array,
		diffs: Array,
		b_custom: Array,
		d_custom: Array,
		c_custom: Array) -> void:
	# 开赛快照包含每个槽位的最终值。大厅回包不能再覆盖比赛中的形态或 AI 难度。
	if bool(nm._match_started) or chars.size() < MAX_FIGHTERS or barriers.size() < MAX_FIGHTERS or diffs.size() < MAX_FIGHTERS:
		return
	var lobby_peers: Dictionary = nm.lobby_peers
	for s: int in range(MAX_FIGHTERS):
		var cid: String = str(chars[s])
		var is_c_custom: bool = bool(c_custom[s]) if s < c_custom.size() else false
		if GameState.CHARACTERS.has(cid) and get_slot_owner_peer_id(lobby_peers, s) == 0:
			GameState.set_slot_char(s, cid, is_c_custom)
		var b_mode: int = SessionState.normalize_barrier_mode(barriers[s])
		var is_b_custom: bool = bool(b_custom[s]) if s < b_custom.size() else true
		GameState.set_slot_domain_barrier(s, b_mode, is_b_custom)
		var d_val: int = clampi(SessionState.to_int_safe(diffs[s]), 0, GameState.AI_DIFFICULTY_MAX)
		var is_d_custom: bool = bool(d_custom[s]) if s < d_custom.size() else true
		GameState.set_slot_ai_difficulty(s, d_val, is_d_custom)
	nm.slot_configs_updated.emit()


static func compact_lobby_slots(vacated: int) -> void:
	const LAST: int = MAX_FIGHTERS - 1
	if vacated <= 0 or vacated > LAST:
		return
	# 连同三个自定义标记一起平移。离开者本来就在末位时也必须恢复默认值。
	for s: int in range(vacated, LAST):
		GameState.set_slot_char(s, GameState._slot_char(s + 1), GameState.is_slot_char_customized(s + 1))
		GameState.set_slot_domain_barrier(s, GameState.get_slot_domain_barrier(s + 1), GameState.is_slot_barrier_customized(s + 1))
		GameState.set_slot_ai_difficulty(s, GameState.get_slot_ai_difficulty(s + 1), GameState._slot_diff_custom[s + 1])
	GameState.set_slot_char(LAST, GameState.DEFAULT_SLOT_CHARS[LAST], false)
	GameState.set_slot_domain_barrier(LAST, GameState.domain_barrier_mode, false)
	GameState.set_slot_ai_difficulty(LAST, GameState.ai_difficulty, false)


static func refresh_lobby(nm: Node) -> void:
	var local_id: int = nm.multiplayer.get_unique_id()
	var lobby_peers: Dictionary = nm.lobby_peers
	var peer_pings: Dictionary = nm.peer_pings
	var ping_sent: Dictionary = nm._ping_sent
	for id: int in peer_pings.keys():
		if not lobby_peers.has(id):
			peer_pings.erase(id)
			ping_sent.erase(id)
	for id: int in ping_sent.keys():
		if not lobby_peers.has(id):
			ping_sent.erase(id)
	var first_remote: int = 0
	for id: int in lobby_peers:
		if id == local_id:
			continue
		if first_remote == 0 or int(lobby_peers[id]["slot"]) < int(lobby_peers[first_remote]["slot"]):
			first_remote = id
	var previous_remote: int = int(nm.remote_peer_id)
	if first_remote != previous_remote:
		nm._first_remote_char = ""
		nm.remote_peer_id = first_remote
		nm.current_ping_ms = int(peer_pings.get(first_remote, 0))
	nm.is_client_connected = int(nm.remote_peer_id) != 0
	# 掉线也要清掉 GameState 的旧归属。只有大厅阶段保留尚未回传的本地选角。
	var local_choice: String = GameState.local_char_id
	GameState.sync_lan_peers(lobby_peers, local_id)
	if not bool(nm._match_started):
		GameState.local_char_id = local_choice
		var remote_id: int = int(nm.remote_peer_id)
		if remote_id != 0:
			var choice: String = str(lobby_peers[remote_id]["char"])
			if choice != "" and choice != str(nm._first_remote_char):
				nm._first_remote_char = choice
				nm.remote_char_selected.emit(choice)
	nm._emit_lobby()
	if bool(nm.is_hosting) and previous_remote != 0 and previous_remote != int(nm.remote_peer_id):
		nm.ping_updated.emit(int(nm.current_ping_ms))


static func build_start_match_slots(nm: Node) -> Array[Dictionary]:
	var session: ENetMultiplayerPeer = nm.peer
	nm._sync_room_modes()  # 同一帧改设置并开赛时，先发大厅配置。
	if nm.peer != session or bool(nm._match_interrupted) or not nm._choice_deadlines.is_empty():
		return []
	var count: int = GameState.get_expected_fighter_count()
	var lobby_peers: Dictionary = nm.lobby_peers
	if not SessionState.valid_lobby(lobby_peers, 1, count, bool(nm._match_started), lobby_peers) \
			or (count == 2 and int(nm.remote_peer_id) == 0):
		return []
	lobby_peers[1]["char"] = GameState.local_char_id
	var remaining: Array = GameState.CHAR_ORDER.duplicate()
	var connected: PackedInt32Array = nm.multiplayer.get_peers()
	for id: int in lobby_peers:
		var entry: Dictionary = lobby_peers[id]
		if str(entry["char"]) == "" or (id != 1 and not connected.has(id)):
			return []
		remaining.erase(entry["char"])
	GameState.sync_lan_peers(lobby_peers, 1)
	var slots: Array[Dictionary] = GameState.get_match_roster()
	# 先扣除已手动指定的 AI 角色，再仅对未手动指定的 AI 槽位自动补位去重。
	for fighter: Dictionary in slots:
		if bool(fighter["is_ai"]) and GameState.is_slot_char_customized(int(fighter["slot"])):
			remaining.erase(fighter["char_id"])
	var match_barriers: Array[int] = nm._match_barriers
	var match_started: bool = bool(nm._match_started)
	for fighter: Dictionary in slots:
		var s_idx: int = int(fighter["slot"])
		if match_started and s_idx < match_barriers.size():
			fighter["barrier_mode"] = match_barriers[s_idx]
		if bool(fighter["is_ai"]):
			if not GameState.is_slot_char_customized(s_idx):
				if not remaining.has(fighter["char_id"]) and not remaining.is_empty():
					fighter["char_id"] = remaining[0]
				remaining.erase(fighter["char_id"])
	return slots


static func apply_start_match_v2(
		nm: Node,
		slots: Array,
		stage_id: String,
		fmt: int,
		barrier_mode: int,
		scale_mode: int) -> void:
	var humans: Dictionary = SessionState.validated_start_peers(slots, stage_id, fmt, nm.multiplayer.get_unique_id())
	if humans.is_empty():
		return
	var session: ENetMultiplayerPeer = nm.peer
	nm._begin_match()
	nm.lobby_peers = humans
	var next_barrier: int = SessionState.normalize_barrier_mode(barrier_mode)
	var next_scale: int = SessionState.normalize_arena_scale_mode(scale_mode)
	if stage_id != GameState.selected_stage_id or fmt != GameState.match_format \
			or next_barrier != GameState.domain_barrier_mode or next_scale != GameState.arena_scale_mode:
		nm._apply_match_config(stage_id, fmt, next_barrier, next_scale)
		if nm.peer != session or not bool(nm._match_started):
			return
	var match_barriers: Array[int] = nm._match_barriers
	for fighter_val: Variant in slots:
		var fighter: Dictionary = fighter_val
		var s_idx: int = int(fighter["slot"])
		if int(fighter["peer_id"]) == 0:
			GameState.set_slot_char(s_idx, str(fighter["char_id"]), GameState.is_slot_char_customized(s_idx))
		var barrier: int = SessionState.normalize_barrier_mode(fighter.get("barrier_mode", next_barrier))
		match_barriers.append(barrier)
		GameState.set_slot_domain_barrier(s_idx, barrier, true)
		if fighter.has("ai_difficulty"):
			GameState.set_slot_ai_difficulty(s_idx, clampi(SessionState.to_int_safe(fighter["ai_difficulty"]), 0, GameState.AI_DIFFICULTY_MAX), true)
	refresh_lobby(nm)
	if nm.peer == session and bool(nm._match_started):
		nm.slot_configs_updated.emit()
	if nm.peer == session and bool(nm._match_started):
		nm.start_match_signal.emit(str(slots[0]["char_id"]), str(slots[1]["char_id"]))


static func apply_start_match_legacy(
		nm: Node,
		p1_char: String,
		p2_char: String,
		barrier_mode: int,
		scale_mode: int) -> void:
	if not GameState.CHARACTERS.has(p1_char) or not GameState.CHARACTERS.has(p2_char):
		return
	nm._begin_match()
	GameState.domain_barrier_mode = SessionState.normalize_barrier_mode(barrier_mode)
	GameState.arena_scale_mode = SessionState.normalize_arena_scale_mode(scale_mode)
	# 旧版双人包只有房间默认形态，不能继承上一个大厅的自定义槽位。
	var match_barriers: Array[int] = nm._match_barriers
	for slot: int in range(2):
		match_barriers.append(GameState.domain_barrier_mode)
		GameState.set_slot_domain_barrier(slot, GameState.domain_barrier_mode, false)
	if bool(nm.is_hosting):
		GameState.local_char_id = p1_char
		GameState.remote_char_id = p2_char
	else:
		GameState.local_char_id = p2_char
		GameState.remote_char_id = p1_char
	nm.start_match_signal.emit(p1_char, p2_char)


static func handle_peer_connected(nm: Node, id: int) -> void:
	var session: ENetMultiplayerPeer = nm.peer
	if session == null or id <= 0:
		return
	if bool(nm.is_hosting):
		var lobby_peers: Dictionary = nm.lobby_peers
		if id == 1 or lobby_peers.has(id):
			return
		if bool(nm._match_started) or lobby_peers.size() >= GameState.get_expected_fighter_count():
			session.disconnect_peer(id)
			return
		nm._choice_deadlines[id] = Time.get_ticks_msec() + SessionState.HANDSHAKE_TIMEOUT_MS
		lobby_peers[id] = {"char": "", "slot": lobby_peers.size()}
		nm.rpc_id(id, "_rpc_sync_match_config", GameState.selected_stage_id, GameState.match_format, GameState.domain_barrier_mode, GameState.arena_scale_mode)
		nm._publish_lobby()
		if nm.peer != session or not lobby_peers.has(id) or bool(nm._match_started):
			return
		var cfg: Dictionary = build_slot_config_payload()
		nm.rpc_id(id, "_rpc_sync_slot_configs", cfg["chars"], cfg["barriers"], cfg["diffs"], cfg["b_custom"], cfg["d_custom"], cfg["c_custom"])
	elif id == 1:
		# connected_to_server 与 peer_connected(1) 只通知旧 UI 一次。
		nm._on_connected_to_server()
		return
	nm.peer_connected_game.emit(id)


static func handle_peer_disconnected(nm: Node, id: int) -> void:
	nm._choice_deadlines.erase(id)
	nm.peer_pings.erase(id)
	nm._ping_sent.erase(id)
	# 客户端从房主快照确认离房，避免 ENet 通知早于快照、误报被拒绝的连接。
	var session: ENetMultiplayerPeer = nm.peer
	var lobby_peers: Dictionary = nm.lobby_peers
	if not bool(nm.is_hosting) or session == null or id == 1 or not lobby_peers.has(id):
		return
	var vacated: int = int(lobby_peers[id]["slot"])
	lobby_peers.erase(id)
	# 开赛后槽位决定角色和队伍，不能把其他玩家移到离线者的位置。
	if bool(nm._match_started):
		nm._match_interrupted = true
	else:
		for entry_val: Variant in lobby_peers.values():
			var entry: Dictionary = entry_val
			if int(entry["slot"]) > vacated:
				entry["slot"] = int(entry["slot"]) - 1
		compact_lobby_slots(vacated)
	nm._publish_lobby()
	if nm.peer != session:
		return
	if not bool(nm._match_started):
		nm._publish_slot_configs()
	if nm.peer == session:
		nm.peer_disconnected_game.emit(id)
