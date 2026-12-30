extends RefCounted
## 槽位配置存储、局域网成员映射、参赛阵容装配与局域网 IP 排序辅助。

const CharacterCatalog = preload("res://scripts/autoload/state/CharacterCatalog.gd")

const BARRIER_CLOSED: int = 0
const BARRIER_OPEN: int = 1
const AI_DIFFICULTY_MAX: int = 6
const DEFAULT_SLOT_CHARS: Array[String] = ["whale", "chatgpt", "claude", "gemini"]


static func ensure_slot_arrays(state: Node) -> void:
	var count: int = DEFAULT_SLOT_CHARS.size()
	var slot_chars: Array[String] = state.slot_chars
	var barriers: Array[int] = state.slot_domain_barriers
	var diffs: Array[int] = state.slot_ai_difficulties
	var b_custom: Array[bool] = state._slot_barrier_custom
	var d_custom: Array[bool] = state._slot_diff_custom
	var c_custom: Array[bool] = state._slot_char_custom
	var default_barrier: int = int(state.domain_barrier_mode)
	var default_diff: int = int(state.ai_difficulty)
	while slot_chars.size() < count:
		slot_chars.append(DEFAULT_SLOT_CHARS[slot_chars.size()])
	while barriers.size() < count:
		barriers.append(default_barrier)
	while diffs.size() < count:
		diffs.append(default_diff)
	while b_custom.size() < count:
		b_custom.append(false)
	while d_custom.size() < count:
		d_custom.append(false)
	while c_custom.size() < count:
		c_custom.append(false)


static func sync_default_domain_barrier(state: Node) -> void:
	ensure_slot_arrays(state)
	var barriers: Array[int] = state.slot_domain_barriers
	var b_custom: Array[bool] = state._slot_barrier_custom
	var default_barrier: int = int(state.domain_barrier_mode)
	for slot: int in range(barriers.size()):
		if not b_custom[slot]:
			barriers[slot] = default_barrier
	state.slot_config_changed.emit(-1)


static func sync_default_ai_difficulty(state: Node) -> void:
	ensure_slot_arrays(state)
	var diffs: Array[int] = state.slot_ai_difficulties
	var d_custom: Array[bool] = state._slot_diff_custom
	var default_diff: int = int(state.ai_difficulty)
	for slot: int in range(diffs.size()):
		if not d_custom[slot]:
			diffs[slot] = default_diff
	state.slot_config_changed.emit(-1)


static func get_slot_domain_barrier(state: Node, slot: int) -> int:
	var default_barrier: int = int(state.domain_barrier_mode)
	if slot < 0 or slot >= DEFAULT_SLOT_CHARS.size():
		return default_barrier
	var barriers: Array[int] = state.slot_domain_barriers
	if slot >= barriers.size():
		return default_barrier
	return BARRIER_OPEN if barriers[slot] == BARRIER_OPEN else BARRIER_CLOSED


static func set_slot_domain_barrier(state: Node, slot: int, mode_val: int, custom: bool = true) -> void:
	if slot < 0 or slot >= DEFAULT_SLOT_CHARS.size():
		return
	ensure_slot_arrays(state)
	var barriers: Array[int] = state.slot_domain_barriers
	var b_custom: Array[bool] = state._slot_barrier_custom
	barriers[slot] = BARRIER_OPEN if mode_val == BARRIER_OPEN else BARRIER_CLOSED
	b_custom[slot] = custom
	state.slot_config_changed.emit(slot)


static func is_slot_barrier_customized(state: Node, slot: int) -> bool:
	var b_custom: Array[bool] = state._slot_barrier_custom
	return slot >= 0 and slot < b_custom.size() and b_custom[slot]


static func get_slot_ai_difficulty(state: Node, slot: int) -> int:
	var default_diff: int = int(state.ai_difficulty)
	if slot < 0 or slot >= DEFAULT_SLOT_CHARS.size():
		return default_diff
	var diffs: Array[int] = state.slot_ai_difficulties
	if slot >= diffs.size():
		return default_diff
	return clampi(diffs[slot], 0, AI_DIFFICULTY_MAX)


static func set_slot_ai_difficulty(state: Node, slot: int, diff: int, custom: bool = true) -> void:
	if slot < 0 or slot >= DEFAULT_SLOT_CHARS.size():
		return
	ensure_slot_arrays(state)
	var diffs: Array[int] = state.slot_ai_difficulties
	var d_custom: Array[bool] = state._slot_diff_custom
	diffs[slot] = clampi(diff, 0, AI_DIFFICULTY_MAX)
	d_custom[slot] = custom
	state.slot_config_changed.emit(slot)


static func is_slot_ai_difficulty_customized(state: Node, slot: int) -> bool:
	var d_custom: Array[bool] = state._slot_diff_custom
	return slot >= 0 and slot < d_custom.size() and d_custom[slot]


static func get_slot_char(state: Node, slot: int) -> String:
	if slot < 0 or slot >= DEFAULT_SLOT_CHARS.size():
		return str(CharacterCatalog.CHAR_ORDER[0])
	var slot_chars: Array[String] = state.slot_chars
	if slot < slot_chars.size() and CharacterCatalog.CHARACTERS.has(slot_chars[slot]):
		return slot_chars[slot]
	return DEFAULT_SLOT_CHARS[slot]


static func set_slot_char(state: Node, slot: int, char_id: String, custom: bool = true) -> void:
	if slot < 0 or slot >= DEFAULT_SLOT_CHARS.size() or not CharacterCatalog.CHARACTERS.has(char_id):
		return
	ensure_slot_arrays(state)
	var slot_chars: Array[String] = state.slot_chars
	var c_custom: Array[bool] = state._slot_char_custom
	slot_chars[slot] = char_id
	c_custom[slot] = custom
	state.slot_config_changed.emit(slot)


static func is_slot_char_customized(state: Node, slot: int) -> bool:
	var c_custom: Array[bool] = state._slot_char_custom
	return slot >= 0 and slot < c_custom.size() and c_custom[slot]


static func get_slot_config(state: Node, slot: int) -> Dictionary:
	return {
		"slot": slot,
		"char_id": get_slot_char(state, slot),
		"ai_difficulty": get_slot_ai_difficulty(state, slot),
		"barrier_mode": get_slot_domain_barrier(state, slot),
		"is_char_custom": is_slot_char_customized(state, slot),
		"is_diff_custom": is_slot_ai_difficulty_customized(state, slot),
		"is_barrier_custom": is_slot_barrier_customized(state, slot),
	}


static func reset_slot_customization(state: Node, slot: int) -> void:
	if slot < 0 or slot >= DEFAULT_SLOT_CHARS.size():
		return
	ensure_slot_arrays(state)
	var barriers: Array[int] = state.slot_domain_barriers
	var diffs: Array[int] = state.slot_ai_difficulties
	var slot_chars: Array[String] = state.slot_chars
	var b_custom: Array[bool] = state._slot_barrier_custom
	var d_custom: Array[bool] = state._slot_diff_custom
	var c_custom: Array[bool] = state._slot_char_custom
	b_custom[slot] = false
	d_custom[slot] = false
	c_custom[slot] = false
	barriers[slot] = int(state.domain_barrier_mode)
	diffs[slot] = int(state.ai_difficulty)
	slot_chars[slot] = DEFAULT_SLOT_CHARS[slot]
	state.slot_config_changed.emit(slot)


static func reset_slot_customizations(state: Node) -> void:
	ensure_slot_arrays(state)
	var barriers: Array[int] = state.slot_domain_barriers
	var diffs: Array[int] = state.slot_ai_difficulties
	var slot_chars: Array[String] = state.slot_chars
	var b_custom: Array[bool] = state._slot_barrier_custom
	var d_custom: Array[bool] = state._slot_diff_custom
	var c_custom: Array[bool] = state._slot_char_custom
	b_custom.fill(false)
	d_custom.fill(false)
	c_custom.fill(false)
	barriers.fill(int(state.domain_barrier_mode))
	diffs.fill(int(state.ai_difficulty))
	slot_chars.assign(DEFAULT_SLOT_CHARS)
	state.slot_config_changed.emit(-1)


static func sync_lan_peers(state: Node, peers: Dictionary, local_peer_id: int) -> void:
	# 先按槽重建归属，再应用选角。重复归属由较小 peer_id 胜出，和字典迭代顺序无关。
	var local_choice: String = str(state.local_char_id)
	var remote_choice: String = str(state.remote_char_id)
	var slot_peers: Array[int] = state._slot_peers
	slot_peers.fill(0)
	for id: Variant in peers:
		if not (id is int) or int(id) <= 0 or int(id) > 2147483647 or not (peers[id] is Dictionary):
			continue
		var peer_id: int = int(id)
		var entry: Dictionary = peers[id]
		var slot: Variant = entry.get("slot")
		if not (slot is int) or int(slot) < 0 or int(slot) >= slot_peers.size():
			continue
		var slot_idx: int = int(slot)
		if slot_peers[slot_idx] == 0 or peer_id < slot_peers[slot_idx]:
			slot_peers[slot_idx] = peer_id
	if slot_peers.count(0) == slot_peers.size():
		state._local_slot = 0
		slot_peers[0] = 1
		state.local_char_id = local_choice
		state.remote_char_id = remote_choice
		return
	var local_slot: int = slot_peers.find(local_peer_id) if local_peer_id > 0 else -1
	if local_slot < 0:
		# 大厅快照可能尚未包含本机。暂存到空位，避免本地选角覆盖房主。
		local_slot = maxi(0, slot_peers.find(0))
		state._local_slot = local_slot
		if slot_peers[local_slot] == 0:
			state.local_char_id = local_choice
	else:
		state._local_slot = local_slot
	for slot: int in range(slot_peers.size()):
		var peer_id: int = slot_peers[slot]
		if peer_id > 0:
			var choice: Variant = peers[peer_id].get("char")
			if choice is String:
				set_slot_char(state, slot, choice, false)


static func get_match_roster(state: Node, expected_count: int, is_team_2v2: bool) -> Array[Dictionary]:
	var roster: Array[Dictionary] = []
	var slot_peers: Array[int] = state._slot_peers
	for slot: int in range(expected_count):
		# 双打固定 0、1 号位为一队，2、3 号位为另一队；其余模式各自为战。
		var team: int = (0 if slot < 2 else 1) if is_team_2v2 else slot
		roster.append({
			"slot": slot, "char_id": get_slot_char(state, slot), "team": team,
			"peer_id": slot_peers[slot], "is_ai": slot_peers[slot] == 0,
			"barrier_mode": get_slot_domain_barrier(state, slot),
			"ai_difficulty": get_slot_ai_difficulty(state, slot),
		})
	return roster


static func get_lan_ips() -> Array[String]:
	var ips: Array[String] = rank_lan_ips(IP.get_local_addresses())
	if ips.is_empty():
		ips.append("127.0.0.1")
	return ips


static func rank_lan_ips(raw_ips: PackedStringArray) -> Array[String]:
	# Keep OS order within each tier. VirtualBox host-only is a last resort.
	var ranked: Array[String] = []
	var private_10: Array[String] = []
	var private_172: Array[String] = []
	var host_only: Array[String] = []
	for addr: String in raw_ips:
		var parts: PackedStringArray = addr.split(".")
		if not valid_ipv4_parts(parts):
			continue
		# RFC1918 only, excluding loopback, link-local and 198.18.0.0/15.
		if parts[0] == "192" and parts[1] == "168":
			if parts[2] == "56":
				host_only.append(addr)
			else:
				ranked.append(addr)
		elif parts[0] == "10":
			private_10.append(addr)
		elif parts[0] == "172" and int(parts[1]) in range(16, 32):
			private_172.append(addr)
	ranked.append_array(private_10)
	ranked.append_array(private_172)
	ranked.append_array(host_only)
	return ranked


static func valid_ipv4_parts(parts: PackedStringArray) -> bool:
	if parts.size() != 4:
		return false
	for part: String in parts:
		if part.is_empty() or part.length() > 3 or not part.is_valid_int():
			return false
		var value: int = int(part)
		# Require canonical decimal octets without signs or leading zeros.
		if value < 0 or value > 255 or str(value) != part:
			return false
	return true
