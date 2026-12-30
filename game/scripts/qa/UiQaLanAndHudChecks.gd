extends RefCounted
## UiSystemsQA 联机、对局特性与 HUD 交互子模块

static func _check(qa: Node, ok: bool, reason: String) -> void:
	qa.call("check", ok, reason)

static func run_lan_ips(qa: Node) -> void:
	var ranked: Array[String] = GameState.rank_lan_ips(PackedStringArray([
		"172.17.0.1", "192.168.56.1", "10.0.0.5", "192.168.1.8", "192.168.0.2",
	]))
	_check(qa, ranked == ["192.168.1.8", "192.168.0.2", "10.0.0.5", "172.17.0.1", "192.168.56.1"],
		"LAN priority and stable order within a tier")
	_check(qa, GameState.rank_lan_ips(PackedStringArray([
		"172.15.255.255", "172.16.0.0", "172.31.255.255", "172.32.0.0",
	])) == ["172.16.0.0", "172.31.255.255"], "LAN 172.16/12 boundaries")
	_check(qa, GameState.rank_lan_ips(PackedStringArray([
		"127.0.0.1", "127.1.2.3", "169.254.1.2", "198.18.0.1", "198.19.255.254",
		"8.8.8.8", "::1", "::ffff:192.168.1.1",
	])).is_empty(), "LAN excludes loopback, APIPA, TUN benchmark, public and IPv6 addresses")
	_check(qa, GameState.rank_lan_ips(PackedStringArray([
		"10.0.1", "10.0.0.1.2", "10..0.1", "10.0.0.", "10.256.0.1", "192.168.1.999",
		"10.-1.0.1", "10.0.+1.2", "10.0.01.2", "10.0.a.1", "172.16.0.1 ",
	])).is_empty(), "LAN requires four canonical IPv4 octets")

static func run_lan_lobby(qa: Node) -> void:
	var old_format: int = GameState.match_format
	var old_host: bool = NetworkManager.is_hosting
	var old_client: bool = NetworkManager.is_client_connected
	var old_remote: int = NetworkManager.remote_peer_id
	var old_peers: Dictionary = NetworkManager.lobby_peers
	var old_pings: Dictionary = NetworkManager.peer_pings
	GameState.match_format = GameState.MatchFormat.DUEL_1V1
	NetworkManager.is_hosting = true
	NetworkManager.is_client_connected = false
	NetworkManager.remote_peer_id = 7
	NetworkManager.lobby_peers = {1: {"slot": 0, "char": "whale"}, 7: {"slot": 1, "char": "claude"}}
	NetworkManager.peer_pings = {}

	var old_barrier: int = GameState.domain_barrier_mode
	var old_scale: int = GameState.arena_scale_mode
	GameState.domain_barrier_mode = GameState.DomainBarrierMode.OPEN
	GameState.arena_scale_mode = GameState.ArenaScaleMode.GIANT
	GameState.match_format = GameState.MatchFormat.TEAM_2V2
	var room: Dictionary = NetworkManager.build_discovery_payload()
	GameState.domain_barrier_mode = old_barrier
	GameState.arena_scale_mode = old_scale
	GameState.match_format = GameState.MatchFormat.DUEL_1V1
	_check(qa, room.get("barrier") == 1 and room.get("scale") == 1
		and room.get("players") == 2 and room.get("max_players") == 4
		and NetworkManager.build_discovery_payload().get("max_players") == 2, "LAN discovery rules and capacity")

	var menu := MainMenu.new()
	qa.add_child(menu)
	menu.current_page = MainMenu.Page.LAN
	room["ip"] = "192.168.1.10"
	room["name"] = "同学房"
	room["stage"] = "star_temple"
	menu._on_rooms_updated([room, {"name": "旧房", "ip": "192.168.1.11", "port": GameState.DEFAULT_PORT}])
	var rich: Button = menu.lan_rooms_box.get_child(0) as Button
	var legacy: Button = menu.lan_rooms_box.get_child(1) as Button
	_check(qa, rich != null and legacy != null and "开放·4.5×" in rich.text and "2/4人" in rich.text
		and "2v2" in rich.text and "星海神殿" in rich.text and "192.168.1.10" in rich.text
		and "封闭·1×" in legacy.text and "1/2人" in legacy.text and "1v1" in legacy.text,
		"LAN discovery rich and legacy room labels")
	menu._refresh_lan_lobby()
	var owner: Label = menu.lan_slot_owners[1]
	var base_text: String = owner.text
	var base_color: Color = owner.get_theme_color("font_color")
	NetworkManager.peer_pings[7] = 18
	NetworkManager.ping_updated.emit(18)
	var green: bool = owner.text == base_text + " · 18ms" and owner.get_theme_color("font_color") == Color("#52F2A8")
	NetworkManager.peer_pings[7] = 145
	NetworkManager.ping_updated.emit(145)
	var red: bool = owner.text == base_text + " · 145ms" and owner.get_theme_color("font_color") == Color("#FF6B6B")
	NetworkManager.peer_pings[7] = 0
	NetworkManager.ping_updated.emit(0)
	_check(qa, green and red and owner.text == base_text and owner.get_theme_color("font_color") == base_color, "LAN peer ping and reset")

	NetworkManager.remote_peer_id = 0
	NetworkManager.lobby_peers.erase(7)
	menu._refresh_lan_lobby()
	var start: Button = menu.lan_start_btn
	var host_wait: bool = start.disabled and start.text == "等待对手加入…"
	NetworkManager.is_hosting = false
	NetworkManager.is_client_connected = true
	NetworkManager.remote_peer_id = 1
	menu._refresh_lan_lobby()
	var client_wait: bool = start.disabled and start.text == "等待房主开战…"
	var connected: bool = NetworkManager.ping_updated.is_connected(menu._on_ping_updated)
	qa.remove_child(menu)
	_check(qa, host_wait and client_wait and connected and not NetworkManager.ping_updated.is_connected(menu._on_ping_updated), "LAN waiting labels and ping disconnect")
	menu.free()

	NetworkManager.peer_pings = old_pings
	NetworkManager.lobby_peers = old_peers
	NetworkManager.remote_peer_id = old_remote
	NetworkManager.is_client_connected = old_client
	NetworkManager.is_hosting = old_host
	GameState.match_format = old_format

# 联机健壮性回归：断线复位、非法入参、邀请口令边界、真实 ENet 建房/关闭循环。
# 不写 user://，不使用 create_timer；全部临时状态在函数末尾恢复。
static func run_lan_resilience(qa: Node) -> void:
	var nm := NetworkManager
	var old_mode: int = GameState.mode
	var old_format: int = GameState.match_format
	var old_room_name: String = nm.room_name
	var old_join_ip: String = nm.last_join_ip
	var old_join_port: int = nm._last_join_port
	var old_rooms: Dictionary = nm.discovered_rooms.duplicate(true)
	var offline_peer := OfflineMultiplayerPeer.new()

	# --- 1. join_host 拒绝非法输入，不触碰 multiplayer_peer，不残留 peer ---
	nm.close_connection()
	qa.multiplayer.multiplayer_peer = offline_peer
	var rejects: Array = [
		["not-an-ip", GameState.DEFAULT_PORT, "没识别到有效 IP"],
		["999.999.999.999", GameState.DEFAULT_PORT, "没识别到有效 IP"],
		["192.168.1.025", GameState.DEFAULT_PORT, "没识别到有效 IP"],
		["::1", GameState.DEFAULT_PORT, "没识别到有效 IP"],
		["192.168.1.25", 0, "房间端口无效"],
		["192.168.1.25", 65536, "房间端口无效"],
		["192.168.1.25", -1, "房间端口无效"],
		["192.168.1.25", GameState.DISCOVERY_PORT, "该端口用于房间广播"],
		["192.168.1.25:27891", GameState.DEFAULT_PORT, "没识别到有效 IP"],
		["192.168.1.25：27891", GameState.DEFAULT_PORT, "没识别到有效 IP"],
	]
	var reject_ok: bool = true
	for item: Array in rejects:
		var err: Error = nm.join_host(str(item[0]), int(item[1]))
		var msg: String = nm.last_error_msg
		if err != ERR_INVALID_PARAMETER or not msg.contains(str(item[2])) or nm.peer != null \
				or qa.multiplayer.multiplayer_peer != offline_peer:
			reject_ok = false
			push_error("join_host reject failed: %s:%d -> %s / %s" % [item[0], item[1], error_string(err), msg])
	_check(qa, reject_ok, "join_host rejects invalid IP/port/broadcast port with clear Chinese errors")
	_check(qa, not nm.last_error_msg.is_empty(), "last_error_msg is non-empty readable text")
	nm.close_connection()
	qa.multiplayer.multiplayer_peer = offline_peer

	# --- 2. parse_invite_endpoint 边界与恶意输入 ---
	var ep_cases: Array = [
		["192.168.1.25", true, "192.168.1.25", NetworkManager.DEFAULT_PORT],
		["192.168.1.25:27900", true, "192.168.1.25", 27900],
		["192.168.1.25：27900", true, "192.168.1.25", 27900],
		# 中文说明里的"端口 27900"不是 IP:端口 格式，按设计回落默认端口。
		["【AI拟人乱斗房间】IP 192.168.1.25 端口 27900，速来！", true, "192.168.1.25", NetworkManager.DEFAULT_PORT],
		["房间：同学房\nIP: 192.168.1.25\n端口: 27900\ncome", true, "192.168.1.25", NetworkManager.DEFAULT_PORT],
		# 版本号里的 1.2.3.4 是首个合法候选，按"取第一个"规则命中。
		["v1.2.3.4 192.168.1.25", true, "1.2.3.4", NetworkManager.DEFAULT_PORT],
		["192.168.1.25:27890:27891", true, "192.168.1.25", 27890],
		["10.0.0.1:1", true, "10.0.0.1", 1],
		["10.0.0.1:65535", true, "10.0.0.1", 65535],
		["192.168.1.25:0", false, "", NetworkManager.DEFAULT_PORT],
		["192.168.1.25:65536", false, "", NetworkManager.DEFAULT_PORT],
		["192.168.1.25:99999999999999999999", false, "", NetworkManager.DEFAULT_PORT],
		["192.168.1.25:27891", false, "", NetworkManager.DEFAULT_PORT],
		["192.168.1.25：27891", false, "", NetworkManager.DEFAULT_PORT],
		["192.168.1.025", false, "", NetworkManager.DEFAULT_PORT],
		["010.0.0.1", false, "", NetworkManager.DEFAULT_PORT],
		["10.0.0.256", false, "", NetworkManager.DEFAULT_PORT],
		["1.2.3.4.5", false, "", NetworkManager.DEFAULT_PORT],
		["::1", false, "", NetworkManager.DEFAULT_PORT],
		["[::1]:27890", false, "", NetworkManager.DEFAULT_PORT],
		["fe80::1ff:fe23:4567:890a", false, "", NetworkManager.DEFAULT_PORT],
		["192.168.1.25:abc", false, "", NetworkManager.DEFAULT_PORT],
		["192.168.1.25:27890abc", false, "", NetworkManager.DEFAULT_PORT],
		["", false, "", NetworkManager.DEFAULT_PORT],
		["   ", false, "", NetworkManager.DEFAULT_PORT],
		["没有IP的中文卡片", false, "", NetworkManager.DEFAULT_PORT],
		["房间口令 " + "填充".repeat(3000), false, "", NetworkManager.DEFAULT_PORT],
	]
	var ep_ok: bool = true
	for item: Array in ep_cases:
		var ep: Dictionary = NetworkManager.parse_invite_endpoint(str(item[0]))
		var passed: bool = bool(ep.get("ok", false)) == bool(item[1]) and str(ep.get("ip", "")) == str(item[2]) \
			and int(ep.get("port", -1)) == int(item[3])
		if not passed:
			ep_ok = false
			push_error("parse_invite_endpoint mismatch on [%s]: %s" % [str(item[0]).left(40), ep])
	_check(qa, ep_ok, "parse_invite_endpoint handles full-width colon, multi-line cards and rejects invalid/broadcast/oversized input")

	# --- 3. get_discovered_rooms_sorted 对畸形条目稳定 ---
	nm.discovered_rooms = {
		"b": {"ip": "2.2.2.2", "time": 5, "name": ""},
		"a": {"ip": "1.1.1.1", "time": 5, "name": ""},
		"c": {"ip": "3.3.3.3", "time": 9.0, "name": "x"},
		"bad-int": 42,
		"bad-str": "oops",
		"no-ip": {"time": 9},
		"no-time": {"ip": "4.4.4.4"},
	}
	var sorted_rooms: Array = nm.get_discovered_rooms_sorted()
	_check(qa, sorted_rooms.size() == 3 and sorted_rooms[0]["ip"] == "3.3.3.3" and sorted_rooms[1]["ip"] == "1.1.1.1"
		and sorted_rooms[2]["ip"] == "2.2.2.2", "get_discovered_rooms_sorted skips malformed entries and orders by time then ip")
	# 畸形条目必须被清掉；合法条目是否过期由下面独立用例覆盖（不依赖进程运行时长）。
	_check(qa, nm._prune_rooms() and not nm.discovered_rooms.has("bad-int") and not nm.discovered_rooms.has("bad-str")
		and not nm.discovered_rooms.has("no-ip") and not nm.discovered_rooms.has("no-time"), "_prune_rooms drops malformed entries")
	var live_time: int = Time.get_ticks_msec()
	nm.discovered_rooms = {
		"keep": {"ip": "1.1.1.1", "time": live_time},
		"stale": {"ip": "2.2.2.2", "time": live_time - NetworkManager.ROOM_TTL_MS - 1},
		"edge": {"ip": "3.3.3.3", "time": live_time - NetworkManager.ROOM_TTL_MS + 50},
		"bad": 42,
	}
	_check(qa, nm._prune_rooms() and nm.discovered_rooms.size() == 2 and nm.discovered_rooms.has("keep")
		and nm.discovered_rooms.has("edge") and not nm.discovered_rooms.has("stale"), "_prune_rooms keeps live rooms and expires stale ones")
	_check(qa, not nm._prune_rooms(), "_prune_rooms reports no change when nothing expires")

	# --- 4. 真实 ENet 建房 + close_connection 循环 3 次：端口可复用、状态全复位 ---
	for round_idx: int in range(3):
		var err: Error = nm.start_host("QA复位房间%d" % round_idx)
		_check(qa, err == OK and nm.is_hosting and nm.peer != null and nm.is_lan_active()
			and GameState.mode == GameState.GameMode.LAN_HOST and nm.lobby_peers.has(1),
			"start_host round %d creates real ENet server" % round_idx)
		# 注入一局进行中的脏状态，模拟开赛后断线。
		nm._match_started = true
		nm._room_barrier = GameState.DomainBarrierMode.OPEN
		nm._room_scale = GameState.ArenaScaleMode.GIANT
		nm._first_remote_char = "claude"
		nm.lobby_peers[7] = {"char": "claude", "slot": 1}
		nm.peer_pings[7] = 42
		nm._ping_sent[7] = 12345
		nm.current_ping_ms = 42
		nm.remote_peer_id = 7
		nm.is_client_connected = true
		nm._ping_timer = 0.5
		nm._broadcast_timer = 0.5
		nm.discovered_rooms["9.9.9.9"] = {"ip": "9.9.9.9", "time": Time.get_ticks_msec()}
		nm.close_connection()
		var clean: bool = nm.peer == null and qa.multiplayer.multiplayer_peer == null and not nm.is_hosting \
			and not nm.is_client_connected and nm.remote_peer_id == 0 and nm.current_ping_ms == 0 \
			and nm._first_remote_char.is_empty() and not nm._match_started and nm._room_barrier == -1 \
			and nm._room_scale == -1 and nm.lobby_peers.is_empty() and nm.peer_pings.is_empty() \
			and nm._ping_sent.is_empty() and is_zero_approx(nm._ping_timer) and is_zero_approx(nm._broadcast_timer) \
			and not nm.is_lan_active() and GameState.mode == GameState.GameMode.VS_AI \
			and not qa.get_tree().paused
		_check(qa, clean, "close_connection round %d resets all LAN state and mode" % round_idx)
		_check(qa, nm.get_ping_tier().bars == 0 and nm.get_ping_tier().label == "离线", "ping tier offline after close")
	# 端口在循环中每次都被下一次 start_host 成功复用（上面三轮 OK 即证明）。
	_check(qa, nm.start_host("QA端口复用") == OK, "port 27890 reusable immediately after three host/close cycles")
	nm.close_connection()
	# 单机 TRAINING 不能被 close_connection 覆盖。
	GameState.mode = GameState.GameMode.TRAINING
	nm.close_connection()
	_check(qa, GameState.mode == GameState.GameMode.TRAINING, "close_connection keeps TRAINING mode")

	# --- 恢复：退出前回到 OfflineMultiplayerPeer，不留下 LAN 残留 ---
	qa.multiplayer.multiplayer_peer = offline_peer
	nm.room_name = old_room_name
	nm.last_join_ip = old_join_ip
	nm._last_join_port = old_join_port
	nm.last_error_msg = ""
	nm.discovered_rooms = old_rooms
	GameState.match_format = old_format
	GameState.mode = old_mode
	_check(qa, qa.multiplayer.multiplayer_peer == offline_peer and not nm.is_lan_active() and nm.peer == null,
		"lan resilience restores offline peer and leaves no LAN residue")

static func run_match_features(qa: Node, hud: HUD) -> void:
	GameState.set_best_of(3)
	_check(qa, GameState.match_rounds_to_win == 2, "Bo3 target")
	GameState.round_wins_p1 = 1
	GameState.round_wins_p2 = 1
	GameState.current_round_num = 3
	GameState.reset_round_scores()
	_check(qa, GameState.round_wins_p1 == 0 and GameState.round_wins_p2 == 0, "clear both scores")
	_check(qa, GameState.current_round_num == 1 and GameState.match_rounds_to_win == 2, "restart Bo3")
	GameState.set_best_of(1)
	_check(qa, GameState.match_rounds_to_win == 1, "Bo1 target")

	var summary: String = PlayerHabitTracker.get_summary_text().strip_edges()
	_check(qa, not summary.is_empty() and not summary.contains("\ufffd"), "mirror summary encoding")
	_check(qa, summary.contains("尚未采集习惯") or summary.begins_with("已学习"), "Chinese mirror summary")

	var ai := FighterAI.new()
	ai.pause_timer = 1.0
	ai.combo_left = 2
	ai.reset_timers()
	_check(qa, is_zero_approx(ai.pause_timer) and ai.combo_left == 0 and ai.strafe_timer > 0.0, "AI round reset")
	_check_opening_counters(qa, ai)
	ai.free()

	# Pips are drawn on the timer, with no separate visibility flag.
	hud.set_round_score(1, 0, 2)
	_check(qa, hud.timer_label.is_visible_in_tree() and hud.timer_label.draw.is_connected(hud._draw_round_pips), "pip drawing enabled")
	_check(qa, hud._goal == 2 and hud.all_fighters.size() <= 2 and hud._wins == Vector2i(1, 0), "Bo3 pips visible")
	hud.set_round_score(0, 0, 1)
	_check(qa, hud._goal == 1 and hud._wins == Vector2i.ZERO, "Bo1 pips hidden")

	hud.set_training_visible(true)
	_check(qa, hud._lab.is_visible_in_tree(), "training visible")
	hud.update_training_stats(340.5, 180.0, 420.0)
	_check(qa, hud._lab_values.map(func(label: Label) -> String: return label.text) == ["340.5", "180", "420"], "training stats")
	hud.set_training_visible(false)
	_check(qa, not hud._lab.is_visible_in_tree(), "training hidden")

	hud.set_cinematic_ko(true)
	await hud._ko_fade.finished
	_check(qa, not hud._combat.visible and is_zero_approx(hud._combat.modulate.a), "KO fade out")
	hud.set_cinematic_ko(false)
	await hud._ko_fade.finished
	_check(qa, hud._combat.is_visible_in_tree() and is_equal_approx(hud._combat.modulate.a, 1.0), "KO fade in")

static func _check_opening_counters(qa: Node, ai: FighterAI) -> void:
	var saved_mode: int = GameState.mode
	GameState.mode = GameState.GameMode.VS_AI
	var player := FighterController.new()
	player.is_local_player = true
	player.is_ai = false
	ai._op = player
	var mirror_ok: bool = true
	var standard_ok: bool = true
	for slot: String in ["melee", "Q", "E", "R"]:
		var data: Dictionary = PlayerHabitTracker.EMPTY.duplicate(true)
		data.opening_skill_hist[slot] = 2
		ai.difficulty = FighterAI.DIFF_MIRROR
		ai._load_mirror_habits(data)
		var spacing: float = 1.5 if slot == "melee" else (-1.8 if slot == "R" else 0.0)
		var boost: float = 0.45 if slot in ["Q", "E"] else 0.0
		mirror_ok = mirror_ok and ai._opening_habit == slot and is_equal_approx(ai._opening_counter_timer, 3.8) \
			and is_equal_approx(ai._opening_counter_spacing_delta(), spacing) and is_equal_approx(ai._opening_counter_strafe_boost(), boost)
		ai._opening_counter_timer = 0.0
		mirror_ok = mirror_ok and is_zero_approx(ai._opening_counter_spacing_delta()) and is_zero_approx(ai._opening_counter_strafe_boost())
		ai._opening_counter_timer = 3.8
		ai.difficulty = 1
		standard_ok = standard_ok and ai._opening_habit == "" and is_zero_approx(ai._opening_counter_timer)
		# 即使残留旧状态，标准难度也不能获得开局反制。
		ai._opening_habit = slot
		ai._opening_counter_timer = 3.8
		standard_ok = standard_ok and is_zero_approx(ai._opening_counter_spacing_delta()) and is_zero_approx(ai._opening_counter_strafe_boost())
	ai._op = null
	player.free()
	GameState.mode = saved_mode
	_check(qa, mirror_ok, "Mirror opening spacing, weave and expiry")
	_check(qa, standard_ok, "Standard clears and ignores Mirror opening habits")

static func _click(qa: Node, button: Button) -> void:
	for down: bool in [true, false]:
		var mouse := InputEventMouseButton.new()
		mouse.position = button.get_global_rect().get_center()
		mouse.button_index = MOUSE_BUTTON_LEFT
		mouse.pressed = down
		qa.get_viewport().push_input(mouse, true)

static func run_hud(qa: Node, hud: HUD) -> void:
	for opened: bool in [true, false]:
		var key := InputEventKey.new()
		key.keycode = KEY_F1
		key.pressed = true
		qa.get_viewport().push_input(key)
		_check(qa, hud.help_card_visible() == opened, "F1 help")
	hud._bound_char_id = "whale"
	var info: Dictionary = GameState.get_char("whale")
	hud._refresh_cards(info)
	_check(qa, hud._skill_rows.Q[0].text.contains(info.skills.Q.name) and hud._skill_rows.Q[1].text == info.skills.Q.desc, "Q tooltip")
	var counts: Array[int] = [0, 0]
	hud.rematch_requested.connect(func() -> void: counts[0] += 1)
	hud.return_lobby_requested.connect(func() -> void: counts[1] += 1)
	hud.show_result("KO", "胜利", {"match_time": 72, "max_combo": 8, "damage_dealt": 312, "domain_count": 2})
	await qa.get_tree().process_frame
	await qa.get_tree().process_frame
	_check(qa, hud._result_stats.visible and hud._stat_values.map(func(label: Label) -> String: return label.text) == ["01:12", "8", "312", "2"], "stats")
	var buttons: Array[Node] = hud.result_panel.find_children("*", "Button", true, false)
	_check(qa, buttons.size() == 2, "result buttons")
	if buttons.size() != 2:
		return
	var btn_rematch: Button = buttons[0] as Button
	var btn_lobby: Button = buttons[1] as Button
	_click(qa, btn_rematch)
	_check(qa, counts[0] == 1, "rematch click")
	GameState.mode = GameState.GameMode.LAN_CLIENT
	hud.show_result("KO", "联机")
	await qa.get_tree().process_frame
	await qa.get_tree().process_frame
	_check(qa, btn_rematch.disabled and btn_rematch.tooltip_text == "联机请返回大厅重新开局", "LAN tooltip")
	_click(qa, btn_rematch)
	_click(qa, btn_lobby)
	_check(qa, counts[0] == 1 and counts[1] == 1, "LAN lobby only")
	GameState.mode = GameState.GameMode.VS_AI
	hud.show_result("KO", "单机")
	_check(qa, not btn_rematch.disabled and btn_rematch.tooltip_text.is_empty() and not hud._result_stats.visible, "reset result")

	# Two-argument callers retain peak combo, healing-aware HP loss and one count per cast.
	var me := FighterController.new()
	var rival := FighterController.new()
	me.char_id = "whale"
	me.is_local_player = true
	rival.char_id = "gemini"
	rival.hp = 100
	hud.bind_fighters(me, rival)
	me.combo_changed.emit(6)
	me.combo_changed.emit(0)
	rival.hp_changed.emit(70, 100)
	rival.hp_changed.emit(80, 100)
	rival.hp_changed.emit(65, 100)
	me.cast_slot = "F"
	me.cast_fired = true
	hud.update_timer(63.0)
	hud.update_timer(63.1)
	hud.show_result("KO", "单挑")
	_check(qa, hud._result_stats.visible and hud._stat_values.map(func(label: Label) -> String: return label.text) == ["01:03", "6", "≈45", "1"], "duel fallback")
	hud.bind_all_fighters([])
	me.free()
	rival.free()
