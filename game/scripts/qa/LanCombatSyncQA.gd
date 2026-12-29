extends Node
## 双进程真实 ENet 联机全链路验收：
## 1. 中文 Windows (首选) 掩码解析 + UDP 主动探活单播回包搜房
## 2. 4P 混战（2真人 + 2AI）独立选择封闭/开放领域 + AI 独立角色/难度同步
## 3. 联机 AI 真实移动同步（不站桩）+ 同局封闭/开放领域共存
## 4. 房主权威 AI 阵亡同步 + 禁止客机私自扣血 + 唯一胜负结局同步（杜绝双赢）

var is_host: bool = false
var is_1v1: bool = false
var phase: String = "init"
var started_ms: int = 0
var phase_ms: int = 0
var arena: ArenaMain = null
var _probe_sock: PacketPeerUDP = null
var _probe_ok: bool = false
var _ai_start_pos: Dictionary = {}
var _client_ready_in_arena: bool = false
var _client_verified_all: bool = false
var _host_opened_closed_domain: bool = false
var _client_opened_open_domain: bool = false
var _client_domain_seen_open: bool = false
var _client_ai2_dead_seen: bool = false
var _client_winner_synced: bool = false

func _ready() -> void:
	started_ms = Time.get_ticks_msec()
	phase_ms = started_ms
	for a in OS.get_cmdline_user_args():
		if a == "--host" or a == "--server":
			is_host = true
		elif a == "--mode=1v1":
			is_1v1 = true
	AudioManager.set_bgm_muted(true)
	AudioManager.set_sfx_muted(true)
	NetworkManager.start_match_signal.connect(_on_match_start)
	NetworkManager.connection_failed_game.connect(func(): _fail("conn_failed: " + NetworkManager.last_error_msg))

	# 1. 验证中文 Windows ipconfig (首选) 掩码解析
	var fake_ipconfig := "无线局域网适配器 WLAN:\n   IPv4 地址 . . . . . . . . . . . . : 192.168.43.12(首选)\n   子网掩码  . . . . . . . . . . . . : 255.255.255.0\n"
	var masks: Dictionary = NetworkManager._parse_netmasks(fake_ipconfig)
	if masks.get("192.168.43.12", "") != "255.255.255.0":
		return _fail("Chinese ipconfig netmask parse failed: %s" % str(masks))

	if is_host:
		GameState.local_char_id = "whale"
		GameState.selected_stage_id = "star_temple"
		GameState.match_format = GameState.MatchFormat.DUEL_1V1 if is_1v1 else GameState.MatchFormat.FFA_4P
		GameState.arena_scale_mode = GameState.ArenaScaleMode.STANDARD
		var err := NetworkManager.start_host("DuelQA" if is_1v1 else "HotspotQA")
		if err != OK:
			return _fail("start_host failed: %s" % error_string(err))
		NetworkManager.send_barrier_choice(GameState.DomainBarrierMode.CLOSED)
		if not is_1v1:
			NetworkManager.host_set_ai_slot_char(2, "chatgpt")
			NetworkManager.host_set_ai_slot_difficulty(2, 4)
			NetworkManager.host_set_ai_slot_barrier(2, GameState.DomainBarrierMode.OPEN)
			NetworkManager.host_set_ai_slot_char(3, "gemini")
			NetworkManager.host_set_ai_slot_difficulty(3, 2)
			NetworkManager.host_set_ai_slot_barrier(3, GameState.DomainBarrierMode.CLOSED)
		phase = "host_lobby"
	else:
		GameState.local_char_id = "claude"
		_probe_sock = PacketPeerUDP.new()
		_probe_sock.bind(0, "127.0.0.1")
		phase = "client_probe"

func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if now - started_ms > 40000:
		return _fail("TIMEOUT phase=%s probe=%s c_ready=%s c_open=%s c_ai2=%s c_win=%s" % [
			phase, _probe_ok, _client_ready_in_arena, _client_domain_seen_open, _client_ai2_dead_seen, _client_winner_synced])

	if is_host:
		_tick_host(now)
	else:
		_tick_client(now)

func _tick_host(now: int) -> void:
	if is_1v1:
		return _tick_host_1v1(now)
	if phase == "host_lobby":
		# 等待客户端加入、选好 claude 且独立选择了 OPEN 领域
		if NetworkManager.lobby_peers.size() == 2 and GameState.get_slot_domain_barrier(1) == GameState.DomainBarrierMode.OPEN:
			var p2_entry: Dictionary = NetworkManager.lobby_peers.get(NetworkManager.remote_peer_id, {})
			if str(p2_entry.get("char", "")) == "claude":
				phase = "host_starting"
				NetworkManager.host_start_match()
	elif phase == "host_arena_wait_client":
		if _client_ready_in_arena:
			phase = "host_ai_move"
			phase_ms = now
			_ai_start_pos[2] = arena.get_fighter_by_slot(2).global_position
			_ai_start_pos[3] = arena.get_fighter_by_slot(3).global_position
	elif phase == "host_ai_move":
		# 实测真实物理帧确认 2 名 AI 都在动。AI 行为存在随机停顿/前摇，
		# 用「达标即推进 + 6s 观察上限」代替固定 1.1s 一刀切，避免偶发误报。
		var d2 := arena.get_fighter_by_slot(2).global_position.distance_to(_ai_start_pos[2])
		var d3 := arena.get_fighter_by_slot(3).global_position.distance_to(_ai_start_pos[3])
		if d2 < 0.35 or d3 < 0.35:
			if now - phase_ms >= 6000:
				return _fail("Host LAN AI did not move within 6s: d2=%.2f d3=%.2f" % [d2, d3])
			return
		_log("Host AI moved cleanly: d2=%.2fm d3=%.2fm (diffs=4,2)" % [d2, d3])
		# 验证房主(slot 0) 展开封闭领域
		var me := arena.get_fighter_by_slot(0)
		var ok_closed := arena.activate_domain(me, me.global_position)
		if not ok_closed or not arena.domain_overlay.is_closed_barrier or not is_equal_approx(arena.domain_overlay.active_radius, GameState.DOMAIN_RADIUS_CLOSED):
			return _fail("Host slot0 domain should be CLOSED 17.5m, got closed=%s r=%.2f" % [arena.domain_overlay.is_closed_barrier, arena.domain_overlay.active_radius])
		_host_opened_closed_domain = true
		arena.domain_overlay.cancel_all()
		arena.domain_cutin.stop_cutin()
		phase = "host_wait_client_domain"
		phase_ms = now
		_rpc_step.rpc_id(NetworkManager.remote_peer_id, "cast_open_domain")
	elif phase == "host_wait_client_domain":
		if arena.is_domain_active() and not arena.domain_overlay.is_closed_barrier \
				and is_equal_approx(arena.domain_overlay.active_radius, GameState.DOMAIN_RADIUS_OPEN):
			_log("Host confirmed Client slot1 opened OPEN domain (r=%.1fm) in same match!" % arena.domain_overlay.active_radius)
			arena.domain_overlay.cancel_all()
			arena.domain_cutin.stop_cutin()
			# 杀掉 AI2 验证权威 AI 阵亡同步
			var ai2 := arena.get_fighter_by_slot(2)
			ai2.invuln_timer = 0.0
			ai2.take_hit(99999.0, Vector3.ZERO, true, arena.get_fighter_by_slot(0))
			if not ai2.is_dead:
				return _fail("Host failed to kill AI2")
			phase = "host_wait_ai2_sync"
			phase_ms = now
			_rpc_step.rpc_id(NetworkManager.remote_peer_id, "check_ai2_dead")
	elif phase == "host_wait_ai2_sync":
		if _client_ai2_dead_seen:
			# 杀掉 AI3 与客机(slot 1)，验证 100% 统一胜负结算（双方都确认 slot 0 胜）
			var ai3 := arena.get_fighter_by_slot(3)
			var p2 := arena.get_fighter_by_slot(1)
			ai3.invuln_timer = 0.0
			p2.invuln_timer = 0.0
			ai3.take_hit(99999.0, Vector3.ZERO, true, arena.get_fighter_by_slot(0))
			p2.take_hit(99999.0, Vector3.ZERO, true, arena.get_fighter_by_slot(0))
			if arena.match_state not in ["ko", "over"] or arena._winner == null or arena._winner.fighter_slot != 0:
				return _fail("Host did not declare slot 0 winner: state=%s winner=%s" % [arena.match_state, arena._winner])
			phase = "host_wait_client_done"
			phase_ms = now
	elif phase == "host_wait_client_done":
		if _client_verified_all:
			_pass()

# 1v1 真人单挑：双端独立封闭/开放领域 + 房主权威唯一胜负 + 客机本地伤害无效。
func _tick_host_1v1(now: int) -> void:
	if phase == "host_lobby":
		if NetworkManager.lobby_peers.size() == 2 and GameState.get_slot_domain_barrier(1) == GameState.DomainBarrierMode.OPEN:
			var p2_entry: Dictionary = NetworkManager.lobby_peers.get(NetworkManager.remote_peer_id, {})
			if str(p2_entry.get("char", "")) == "claude":
				phase = "host_starting"
				NetworkManager.host_start_match()
	elif phase == "host_arena_wait_client":
		if _client_ready_in_arena:
			var me := arena.get_fighter_by_slot(0)
			var ok_closed := arena.activate_domain(me, me.global_position)
			if not ok_closed or not arena.domain_overlay.is_closed_barrier or not is_equal_approx(arena.domain_overlay.active_radius, GameState.DOMAIN_RADIUS_CLOSED):
				return _fail("1v1 Host slot0 domain should be CLOSED 17.5m, got closed=%s r=%.2f" % [arena.domain_overlay.is_closed_barrier, arena.domain_overlay.active_radius])
			_host_opened_closed_domain = true
			arena.domain_overlay.cancel_all()
			arena.domain_cutin.stop_cutin()
			phase = "host_wait_client_domain"
			phase_ms = now
			_rpc_step.rpc_id(NetworkManager.remote_peer_id, "cast_open_domain")
	elif phase == "host_wait_client_domain":
		if arena.is_domain_active() and not arena.domain_overlay.is_closed_barrier \
				and is_equal_approx(arena.domain_overlay.active_radius, GameState.DOMAIN_RADIUS_OPEN):
			_log("1v1 Host confirmed Client slot1 OPEN domain (r=%.1fm) vs host CLOSED choice in same duel!" % arena.domain_overlay.active_radius)
			arena.domain_overlay.cancel_all()
			arena.domain_cutin.stop_cutin()
			var p2 := arena.get_fighter_by_slot(1)
			p2.invuln_timer = 0.0
			p2.take_hit(99999.0, Vector3.ZERO, true, arena.get_fighter_by_slot(0))
			if arena.match_state not in ["ko", "over"] or arena._winner == null or arena._winner.fighter_slot != 0:
				return _fail("1v1 Host did not declare slot 0 winner: state=%s winner=%s" % [arena.match_state, arena._winner])
			phase = "host_wait_client_done"
			phase_ms = now
	elif phase == "host_wait_client_done":
		if _client_verified_all:
			_pass()

func _tick_client(now: int) -> void:
	if phase == "client_probe":
		if now - phase_ms >= 350 and not _probe_ok:
			phase_ms = now
			var probe_bytes := ('{"tag":"%s"}' % NetworkManager.PROBE_TAG).to_utf8_buffer()
			_probe_sock.set_dest_address("127.0.0.1", GameState.DISCOVERY_PORT)
			_probe_sock.put_packet(probe_bytes)
		while _probe_sock != null and _probe_sock.get_available_packet_count() > 0:
			var pkt := _probe_sock.get_packet().get_string_from_utf8()
			var j := JSON.new()
			if j.parse(pkt) == OK and j.data is Dictionary and j.data.get("tag") == "AI_FIGHT_ROOM_V1" and j.data.get("name") == ("DuelQA" if is_1v1 else "HotspotQA"):
				_probe_ok = true
				_log("Client UDP probe received Host unicast discovery reply: %s" % j.data.get("name"))
				_probe_sock.close()
				_probe_sock = null
				var err := NetworkManager.join_host("127.0.0.1", GameState.DEFAULT_PORT)
				if err != OK:
					return _fail("join_host failed: %s" % error_string(err))
				phase = "client_lobby"
				phase_ms = now
				break
	elif phase == "client_lobby":
		if NetworkManager.is_client_connected and NetworkManager.lobby_peers.size() == 2:
			# 客机独立选择 OPEN 领域，与房主的 CLOSED 共存
			if GameState.get_local_domain_barrier() != GameState.DomainBarrierMode.OPEN:
				NetworkManager.send_barrier_choice(GameState.DomainBarrierMode.OPEN)
	elif phase == "client_arena_check":
		if is_1v1:
			var me_1v1 := arena.get_fighter_by_slot(1)
			if me_1v1.is_dead and me_1v1.hp <= 0.0 and arena.match_state in ["ko", "over"] and arena._winner != null:
				if arena._winner.fighter_slot != 0:
					return _fail("1v1 Split outcome! Client winner_slot=%d expected 0" % arena._winner.fighter_slot)
				_client_winner_synced = true
				_log("1v1 Client confirmed unified winner_slot=0 and own authoritative death (ZERO split!)")
				_rpc_report.rpc_id(1, "all_ok")
				phase = "client_closing"
				phase_ms = now
		elif _client_ai2_dead_seen and arena.match_state in ["ko", "over"] and arena._winner != null:
			if arena._winner.fighter_slot != 0:
				return _fail("Split outcome! Client winner_slot=%d expected 0" % arena._winner.fighter_slot)
			_client_winner_synced = true
			_log("Client confirmed unified authoritative winner_slot=0 (Host wins, Client loses, ZERO split!)")
			_rpc_report.rpc_id(1, "all_ok")
			phase = "client_closing"
			phase_ms = now
	elif phase == "client_closing":
		if now - phase_ms >= 250:
			_pass()

func _on_match_start(_p1: String, _p2: String) -> void:
	# 核对双方开局阵容：独立领域 + AI 角色 + AI 难度必须双端完全一致
	var roster := GameState.get_match_roster()
	if is_1v1:
		if roster.size() != 2:
			return _fail("1v1 expected 2 slots, got %d" % roster.size())
		if roster[0]["char_id"] != "whale" or roster[1]["char_id"] != "claude" \
				or roster[0]["is_ai"] or roster[1]["is_ai"] \
				or roster[0]["barrier_mode"] != GameState.DomainBarrierMode.CLOSED \
				or roster[1]["barrier_mode"] != GameState.DomainBarrierMode.OPEN:
			return _fail("1v1 Roster mismatch: %s" % str(roster))
	else:
		if roster.size() != 4:
			return _fail("Expected 4 slots, got %d" % roster.size())
		if roster[0]["barrier_mode"] != GameState.DomainBarrierMode.CLOSED \
				or roster[1]["barrier_mode"] != GameState.DomainBarrierMode.OPEN \
				or roster[2]["char_id"] != "chatgpt" or roster[2]["ai_difficulty"] != 4 or roster[2]["barrier_mode"] != GameState.DomainBarrierMode.OPEN \
				or roster[3]["char_id"] != "gemini" or roster[3]["ai_difficulty"] != 2 or roster[3]["barrier_mode"] != GameState.DomainBarrierMode.CLOSED:
			return _fail("Roster mismatch: %s" % str(roster))

	arena = ArenaMain.new()
	add_child(arena)
	arena.match_state = "fighting"
	arena.intro_timer = 0.0
	for f in arena.fighters:
		f.set_physics_process(true)

	if is_host:
		if is_1v1:
			if arena.ai_controllers.size() != 0:
				return _fail("1v1 host must have no AI, got %d" % arena.ai_controllers.size())
		elif arena.ai_controllers.size() != 2 or arena.ai_controllers[0].difficulty != 4 or arena.ai_controllers[1].difficulty != 2:
			return _fail("Host AI setup wrong: count=%d" % arena.ai_controllers.size())
		phase = "host_arena_wait_client"
	else:
		if arena.ai_controllers.size() != 0:
			return _fail("Client must NOT spawn local FighterAI in LAN, got %d" % arena.ai_controllers.size())
		if not is_1v1:
			_ai_start_pos[2] = arena.get_fighter_by_slot(2).global_position
			_ai_start_pos[3] = arena.get_fighter_by_slot(3).global_position
		# 验证客机本地无法私自扣死房主（防双赢作弊/不同步）
		var host_f := arena.get_fighter_by_slot(0)
		host_f.take_hit(99999.0, Vector3.ZERO, true, arena.get_fighter_by_slot(1))
		if host_f.is_dead or host_f.hp <= 0.0:
			return _fail("Client local take_hit illegally killed Host locally!")
		phase = "client_arena_check"
		_rpc_report.rpc_id(1, "arena_ready")

@rpc("authority", "reliable")
func _rpc_step(cmd: String) -> void:
	if is_host or arena == null:
		return
	if cmd == "cast_open_domain":
		if not is_1v1:
			# 先确认客机侧 AI 真实移动了（来自房主实时同步，不站桩！）。
			# 同步插值略有滞后，给 60 帧有界等待而非单帧一刀切。
			var saw_move := false
			var d2 := 0.0
			var d3 := 0.0
			for _i in range(60):
				d2 = arena.get_fighter_by_slot(2).global_position.distance_to(_ai_start_pos[2])
				d3 = arena.get_fighter_by_slot(3).global_position.distance_to(_ai_start_pos[3])
				if d2 >= 0.30 and d3 >= 0.30:
					saw_move = true
					break
				await get_tree().process_frame
			if not saw_move:
				return _fail("Client saw frozen AI: d2=%.2f d3=%.2f" % [d2, d3])
			_log("Client saw synced AI movement: d2=%.2fm d3=%.2fm" % [d2, d3])
		var me := arena.get_fighter_by_slot(1)
		me.ult = me.max_ult
		me.cooldowns["F"] = 0.0
		if not me.try_skill("F"):
			return _fail("Client failed to cast OPEN domain F")
		_client_opened_open_domain = true
	elif cmd == "check_ai2_dead":
		call_deferred("_verify_ai2_dead")

func _verify_ai2_dead() -> void:
	for _i in range(60):
		if arena != null and arena.get_fighter_by_slot(2).is_dead and arena.get_fighter_by_slot(2).hp <= 0.0:
			_client_ai2_dead_seen = true
			_log("Client confirmed AI2 authoritative death sync (is_dead=true, hp=0)!")
			_rpc_report.rpc_id(1, "ai2_dead_ok")
			return
		await get_tree().process_frame
	_fail("Client never received AI2 death sync!")

@rpc("any_peer", "reliable")
func _rpc_report(tag: String) -> void:
	if not is_host:
		return
	match tag:
		"arena_ready":
			_client_ready_in_arena = true
		"ai2_dead_ok":
			_client_ai2_dead_seen = true
		"all_ok":
			_client_verified_all = true

func _log(msg: String) -> void:
	print("[LAN_SYNC_QA %s] %s" % ["HOST" if is_host else "CLIENT", msg])

func _cleanup() -> void:
	if _probe_sock != null:
		_probe_sock.close()
		_probe_sock = null
	if arena != null and is_instance_valid(arena):
		arena.queue_free()
		arena = null
	NetworkManager.close_connection()
	AudioManager.stop_all_audio()
	# headless Dummy 音频驱动不做混音，停播后 playback 释放滞后；
	# 显式清空 SFX 声道的流引用，避免退出时 ObjectDB/资源泄漏误报。
	for p in AudioManager._players:
		if is_instance_valid(p):
			p.stop()
			p.stream = null

func _pass() -> void:
	if phase == "done":
		return
	phase = "done"
	set_process(false)
	_log("RESULT=PASS")
	_cleanup()
	_quit_settled(0)

func _fail(reason: String) -> void:
	if phase == "done":
		return
	phase = "done"
	set_process(false)
	_log("RESULT=FAIL " + reason)
	_cleanup()
	_quit_settled(1)

# 退出前留足真实时间：让 arena 的 queue_free 与音频服务器的停播指令落地，
# 否则循环 BGM/SFX 的 AudioStreamPlaybackWAV 会在 ObjectDB 泄漏检查时仍被引用。
func _quit_settled(code: int) -> void:
	await get_tree().create_timer(0.5, true, false, true).timeout
	get_tree().quit(code)
