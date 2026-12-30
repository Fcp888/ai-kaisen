extends Node

# Exercise the real pause handlers without spawning a stage or fighters.
class TestArena extends ArenaMain:
	func _ready() -> void:
		set_process(false)
		set_process_unhandled_input(false)

class TestSettings extends SettingsPanel:
	func save_settings() -> void:
		pass

const History = preload("res://scripts/autoload/MatchHistory.gd")
const MenuLanPage = preload("res://scripts/ui/menu/MenuLanPage.gd")
const MenuRosterPage = preload("res://scripts/ui/menu/MenuRosterPage.gd")
const MenuShowcase3D = preload("res://scripts/ui/menu/MenuShowcase3D.gd")

# Keep the original bytes off the write path. The callback must never await.
static func with_empty_history(run_test: Callable) -> bool:
	const BACKUP := History.PATH + ".qa-backup"
	if FileAccess.file_exists(BACKUP) or FileAccess.file_exists(History.PATH + ".tmp"):
		push_error("战绩备份或临时文件已存在，跳过写入")
		return false
	var original := FileAccess.file_exists(History.PATH)
	if original and DirAccess.rename_absolute(History.PATH, BACKUP) != OK:
		push_error("无法备份战绩，跳过写入")
		return false
	var passed: Variant = run_test.call()
	if original:
		if DirAccess.rename_absolute(BACKUP, History.PATH) != OK:
			push_error("战绩恢复失败，原件保留在 " + BACKUP)
			return false
	elif FileAccess.file_exists(History.PATH) and DirAccess.remove_absolute(History.PATH) != OK:
		push_error("无法移除测试战绩")
		return false
	return passed == true

var failures := 0
var checks := 0
var rematches := 0
var returns := 0

func check(ok: bool, reason: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(reason)

func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	call_deferred("_run")

func _run() -> void:
	var arena := TestArena.new()
	add_child(arena)
	arena.hud = HUD.new()
	arena.add_child(arena.hud)
	arena.settings_panel = TestSettings.new()
	arena.hud.add_child(arena.settings_panel)
	arena.settings_panel.closed.connect(arena._on_settings_closed)
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	for legacy in ["", "unknown_legacy"]:
		var stage := StageCatalog.get_stage(legacy)
		check(stage.get("id") == "star_temple" and stage == StageCatalog.get_stage("star_temple"),
			"legacy stage fallback [%s]" % legacy)
	check(with_empty_history(_match_history), "history fixture and cleanup")
	_lan_ips()
	_menu_pages()
	_lan_lobby()
	_lan_resilience()
	_audio()
	_audio_output_devices()
	_settings(arena)
	_keys(arena.hud.keybind_panel)
	_keybind_exit()
	_mirror_tips()
	_props()
	_menu_portraits()
	_habit_recency_decay()
	await _match_features(arena.hud)
	await _hud(arena.hud)
	AudioManager.stop_bgm(0.0)
	arena.queue_free()
	# Allow the audio mixer to retire stopped playback before autoload teardown.
	await get_tree().create_timer(0.12).timeout
	print("UI checks=", checks, " failures=", failures)
	print("UI_SYSTEMS_QA=PASS" if failures == 0 else "UI_SYSTEMS_QA=FAIL")
	get_tree().quit(0 if failures == 0 else 1)

func _lan_ips() -> void:
	var ranked := GameState.rank_lan_ips(PackedStringArray([
		"172.17.0.1", "192.168.56.1", "10.0.0.5", "192.168.1.8", "192.168.0.2",
	]))
	check(ranked == ["192.168.1.8", "192.168.0.2", "10.0.0.5", "172.17.0.1", "192.168.56.1"],
		"LAN priority and stable order within a tier")
	check(GameState.rank_lan_ips(PackedStringArray([
		"172.15.255.255", "172.16.0.0", "172.31.255.255", "172.32.0.0",
	])) == ["172.16.0.0", "172.31.255.255"], "LAN 172.16/12 boundaries")
	check(GameState.rank_lan_ips(PackedStringArray([
		"127.0.0.1", "127.1.2.3", "169.254.1.2", "198.18.0.1", "198.19.255.254",
		"8.8.8.8", "::1", "::ffff:192.168.1.1",
	])).is_empty(), "LAN excludes loopback, APIPA, TUN benchmark, public and IPv6 addresses")
	check(GameState.rank_lan_ips(PackedStringArray([
		"10.0.1", "10.0.0.1.2", "10..0.1", "10.0.0.", "10.256.0.1", "192.168.1.999",
		"10.-1.0.1", "10.0.+1.2", "10.0.01.2", "10.0.a.1", "172.16.0.1 ",
	])).is_empty(), "LAN requires four canonical IPv4 octets")

# 选人/联机/展示页升级回归：入场曲线、七档配色、选中标记、机制徽章、扫描信标、
# 满房禁用、每槽封闭/开放样式，以及两页 resized 回调互不重复。
func _menu_pages() -> void:
	# MenuShowcase3D 入场稳定曲线：起点 0、终点 1，全程有限，仅前半段轻微负冲，后半段单调爬升停稳。
	var entry_min := 1.0
	var entry_ok: bool = is_equal_approx(MenuShowcase3D._entry_weight(0.0), 0.0) \
		and is_equal_approx(MenuShowcase3D._entry_weight(MenuShowcase3D.ENTRY_TIME), 1.0)
	var tail_ok := true
	for i in range(25):
		var w := MenuShowcase3D._entry_weight(MenuShowcase3D.ENTRY_TIME * i / 24.0)
		if not is_finite(w):
			entry_ok = false
		entry_min = minf(entry_min, w)
		if i >= 15:
			var prev := MenuShowcase3D._entry_weight(MenuShowcase3D.ENTRY_TIME * (i - 1) / 24.0)
			if w < prev - 0.0001 or w < 0.0:
				tail_ok = false
	check(entry_ok and entry_min >= -0.08 and tail_ok,
		"MenuShowcase3D 入场稳定曲线 0→1 有限、无深负冲且后半段单调")

	# MenuRosterPage 七档难度配色完整映射与越界钳制
	var colors_ok: bool = MenuRosterPage.DIFFICULTY_COLORS.size() == 7 \
		and MenuRosterPage.ROSTER_DIFF_NAMES.size() == 7
	var map_ok := true
	for lv in range(7):
		if MenuRosterPage.difficulty_color(lv) != MenuRosterPage.DIFFICULTY_COLORS[lv]:
			map_ok = false
	check(colors_ok and map_ok and MenuRosterPage.difficulty_color(-4) == MenuRosterPage.DIFFICULTY_COLORS[0]
		and MenuRosterPage.difficulty_color(42) == MenuRosterPage.DIFFICULTY_COLORS[6],
		"MenuRosterPage 七档难度配色完整映射且越界钳制")

	# SelectionMark：选中进入 0.24s 稳定动画，取消立即复位并停帧
	var mark := MenuRosterPage.SelectionMark.new(Color("#75E3AB"), false)
	add_child(mark)
	mark.select(true)
	var mark_on: bool = mark.selected and is_equal_approx(mark.remaining, MenuRosterPage.SelectionMark.SETTLE) \
		and mark.is_processing()
	mark.select(false)
	var mark_off: bool = not mark.selected and is_zero_approx(mark.remaining) and not mark.is_processing()
	check(mark.name == "SelectionMark" and mark.mouse_filter == Control.MOUSE_FILTER_IGNORE and mark_on and mark_off,
		"SelectionMark 选中进入稳定动画，取消立即复位并停帧")
	remove_child(mark)
	mark.free()

	var nm := NetworkManager
	var old_hosting: bool = nm.is_hosting
	var old_client: bool = nm.is_client_connected
	var old_peer = nm.peer
	var old_active: bool = nm._lan_discovery_active
	var old_until: int = nm._discovery_until_ms
	var old_udp_send = nm._udp_send
	var old_udp_listen = nm._udp_listen
	var old_peers: Dictionary = nm.lobby_peers

	var menu := MainMenu.new()
	add_child(menu)
	menu.current_page = MainMenu.Page.LAN
	# 修复回归核心：两页各占一条互异回调，杜绝 4.4 静态方法 Callable 判重丢失。
	var conns: Array = menu.ui_root.resized.get_connections()
	var unique_conns: bool = conns.size() == 2
	if unique_conns:
		for i in range(conns.size()):
			for j in range(i):
				if conns[i]["callable"] == conns[j]["callable"]:
					unique_conns = false
	check(unique_conns, "主菜单 resized 仅两页各一条互异回调，无重复信号连接报错")

	# 满房禁用态与可加入房间：满员禁用并标「已满」，可加入保持可用
	nm.is_hosting = false
	nm.is_client_connected = false
	nm.peer = null
	menu._on_rooms_updated([
		{"ip": "192.168.1.20", "port": GameState.DEFAULT_PORT, "name": "满员房", "stage": "star_temple",
			"format": GameState.MatchFormat.DUEL_1V1, "players": 2, "max_players": 2},
		{"ip": "192.168.1.21", "port": GameState.DEFAULT_PORT, "name": "可加入房", "stage": "star_temple",
			"format": GameState.MatchFormat.DUEL_1V1, "players": 1, "max_players": 2},
	])
	var full_btn: Button = menu.lan_rooms_box.get_child(0) as Button
	var open_btn: Button = menu.lan_rooms_box.get_child(1) as Button
	check(full_btn != null and full_btn.disabled and full_btn.text.begins_with("已满")
		and open_btn != null and not open_btn.disabled and open_btn.text.begins_with("加入")
		and full_btn.mouse_default_cursor_shape == Control.CURSOR_ARROW
		and open_btn.mouse_default_cursor_shape == Control.CURSOR_POINTING_HAND,
		"LAN 房间列表满房禁用并标注已满，可加入房间保持可用")

	# 每槽领域徽章：封闭 17.5m 方正描边，开放 25.5m 大圆角，配色区分
	var meta_closed: Label = menu._lan.lan_slot_meta[0]
	var meta_open: Label = menu._lan.lan_slot_meta[1]
	meta_closed.text = ""
	meta_open.text = ""
	MenuLanPage._set_badge(meta_closed, MenuLanPage.domain_badge_text(GameState.DomainBarrierMode.CLOSED), MenuLanPage.CLOSED_INK, true)
	MenuLanPage._set_badge(meta_open, MenuLanPage.domain_badge_text(GameState.DomainBarrierMode.OPEN), MenuLanPage.OPEN_INK, false)
	var closed_style := meta_closed.get_theme_stylebox("normal") as StyleBoxFlat
	var open_style := meta_open.get_theme_stylebox("normal") as StyleBoxFlat
	check(MenuLanPage.domain_badge_text(GameState.DomainBarrierMode.CLOSED) == "封闭 17.5m"
		and MenuLanPage.domain_badge_text(GameState.DomainBarrierMode.OPEN) == "开放 25.5m"
		and meta_closed.text == "封闭 17.5m" and meta_open.text == "开放 25.5m"
		and meta_closed.get_theme_color("font_color") == MenuLanPage.CLOSED_INK
		and meta_open.get_theme_color("font_color") == MenuLanPage.OPEN_INK
		and closed_style != null and open_style != null
		and is_equal_approx(closed_style.corner_radius_top_left, 4.0)
		and is_equal_approx(open_style.corner_radius_top_left, 16.0),
		"LAN 每槽领域徽章封闭 17.5m 方正描边 / 开放 25.5m 大圆角且配色区分")

	# 扫描信标：搜索中扫线并保留浏览区，满房琥珀色停扫并隐藏房间区
	nm._lan_discovery_active = true
	nm._discovery_until_ms = Time.get_ticks_msec() + 60000
	nm._udp_send = PacketPeerUDP.new()
	menu._lan._sync_discovery(true)
	var scanning_ok: bool = menu._lan._scan_beacon.sweeping \
		and menu._lan._scan_caption.text.begins_with("UDP 搜索中") \
		and menu._lan._refresh_button.visible and menu._lan._room_list.visible \
		and menu._lan._scan_beacon.tint == MenuLanPage.OPEN_INK
	nm.is_hosting = true
	nm.lobby_peers = {1: {"slot": 0, "char": "whale"}, 2: {"slot": 1, "char": "claude"}}
	menu._lan._sync_discovery(true)
	var full_ok: bool = menu._lan._scan_caption.text == "房间已满 · 广播暂停" \
		and menu._lan._scan_beacon.tint == MenuLanPage.CLOSED_INK \
		and not menu._lan._scan_beacon.sweeping \
		and not menu._lan._room_list.visible and not menu._lan._host_controls.visible \
		and menu._lan._room_count_label.text == "2 / 2 人"
	check(scanning_ok and full_ok, "LAN 扫描信标搜索扫线可浏览，满房琥珀色停扫隐藏房间区")

	# 机制徽章：领域效果短标签 + 领域技能说明
	menu._refresh_roster_info()
	var badge: Label = menu._roster._mechanic_badge
	var local_info := GameState.get_char(GameState.local_char_id)
	check(badge != null and badge.name == "MechanicBadge"
		and badge.text == str(local_info["domain"]["effect_tag"]).get_slice(" · ", 1)
		and badge.tooltip_text == str(local_info["skills"]["F"]["desc"]),
		"选人页机制徽章显示领域效果与领域技能说明")

	remove_child(menu)
	menu.free()
	nm.is_hosting = old_hosting
	nm.is_client_connected = old_client
	nm.peer = old_peer
	nm._lan_discovery_active = old_active
	nm._discovery_until_ms = old_until
	nm._udp_send = old_udp_send
	nm._udp_listen = old_udp_listen
	nm.lobby_peers = old_peers

func _lan_lobby() -> void:
	var old_format := GameState.match_format
	var old_host := NetworkManager.is_hosting
	var old_client := NetworkManager.is_client_connected
	var old_remote := NetworkManager.remote_peer_id
	var old_peers := NetworkManager.lobby_peers
	var old_pings := NetworkManager.peer_pings
	GameState.match_format = GameState.MatchFormat.DUEL_1V1
	NetworkManager.is_hosting = true
	NetworkManager.is_client_connected = false
	NetworkManager.remote_peer_id = 7
	NetworkManager.lobby_peers = {1: {"slot": 0, "char": "whale"}, 7: {"slot": 1, "char": "claude"}}
	NetworkManager.peer_pings = {}

	var old_barrier := GameState.domain_barrier_mode
	var old_scale := GameState.arena_scale_mode
	GameState.domain_barrier_mode = GameState.DomainBarrierMode.OPEN
	GameState.arena_scale_mode = GameState.ArenaScaleMode.GIANT
	GameState.match_format = GameState.MatchFormat.TEAM_2V2
	var room := NetworkManager.build_discovery_payload()
	GameState.domain_barrier_mode = old_barrier
	GameState.arena_scale_mode = old_scale
	GameState.match_format = GameState.MatchFormat.DUEL_1V1
	check(room.get("barrier") == 1 and room.get("scale") == 1
		and room.get("players") == 2 and room.get("max_players") == 4
		and NetworkManager.build_discovery_payload().get("max_players") == 2, "LAN discovery rules and capacity")

	var menu := MainMenu.new()
	add_child(menu)
	menu.current_page = MainMenu.Page.LAN
	room["ip"] = "192.168.1.10"
	room["name"] = "同学房"
	room["stage"] = "star_temple"
	menu._on_rooms_updated([room, {"name": "旧房", "ip": "192.168.1.11", "port": GameState.DEFAULT_PORT}])
	var rich := menu.lan_rooms_box.get_child(0) as Button
	var legacy := menu.lan_rooms_box.get_child(1) as Button
	check(rich != null and legacy != null and "开放·4.5×" in rich.text and "2/4人" in rich.text
		and "2v2" in rich.text and "星海神殿" in rich.text and "192.168.1.10" in rich.text
		and "封闭·1×" in legacy.text and "1/2人" in legacy.text and "1v1" in legacy.text,
		"LAN discovery rich and legacy room labels")
	menu._refresh_lan_lobby()
	var owner: Label = menu.lan_slot_owners[1]
	var base_text := owner.text
	var base_color := owner.get_theme_color("font_color")
	NetworkManager.peer_pings[7] = 18
	NetworkManager.ping_updated.emit(18)
	var green := owner.text == base_text + " · 18ms" and owner.get_theme_color("font_color") == Color("#52F2A8")
	NetworkManager.peer_pings[7] = 145
	NetworkManager.ping_updated.emit(145)
	var red := owner.text == base_text + " · 145ms" and owner.get_theme_color("font_color") == Color("#FF6B6B")
	NetworkManager.peer_pings[7] = 0
	NetworkManager.ping_updated.emit(0)
	check(green and red and owner.text == base_text and owner.get_theme_color("font_color") == base_color, "LAN peer ping and reset")

	NetworkManager.remote_peer_id = 0
	NetworkManager.lobby_peers.erase(7)
	menu._refresh_lan_lobby()
	var start: Button = menu.lan_start_btn
	var host_wait := start.disabled and start.text == "等待对手加入…"
	NetworkManager.is_hosting = false
	NetworkManager.is_client_connected = true
	NetworkManager.remote_peer_id = 1
	menu._refresh_lan_lobby()
	var client_wait := start.disabled and start.text == "等待房主开战…"
	var connected := NetworkManager.ping_updated.is_connected(menu._on_ping_updated)
	remove_child(menu)
	check(host_wait and client_wait and connected and not NetworkManager.ping_updated.is_connected(menu._on_ping_updated), "LAN waiting labels and ping disconnect")
	menu.free()

	NetworkManager.peer_pings = old_pings
	NetworkManager.lobby_peers = old_peers
	NetworkManager.remote_peer_id = old_remote
	NetworkManager.is_client_connected = old_client
	NetworkManager.is_hosting = old_host
	GameState.match_format = old_format

# 联机健壮性回归：断线复位、非法入参、邀请口令边界、真实 ENet 建房/关闭循环。
# 不写 user://，不使用 create_timer；全部临时状态在函数末尾恢复。
func _lan_resilience() -> void:
	var nm := NetworkManager
	var old_mode := GameState.mode
	var old_format := GameState.match_format
	var old_room_name: String = nm.room_name
	var old_join_ip: String = nm.last_join_ip
	var old_join_port: int = nm._last_join_port
	var old_rooms: Dictionary = nm.discovered_rooms.duplicate(true)
	var offline_peer := OfflineMultiplayerPeer.new()

	# --- 1. join_host 拒绝非法输入，不触碰 multiplayer_peer，不残留 peer ---
	nm.close_connection()
	multiplayer.multiplayer_peer = offline_peer
	var rejects := [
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
	var reject_ok := true
	for item: Array in rejects:
		var err: Error = nm.join_host(str(item[0]), int(item[1]))
		var msg: String = nm.last_error_msg
		if err != ERR_INVALID_PARAMETER or not msg.contains(str(item[2])) or nm.peer != null \
				or multiplayer.multiplayer_peer != offline_peer:
			reject_ok = false
			push_error("join_host reject failed: %s:%d -> %s / %s" % [item[0], item[1], error_string(err), msg])
	check(reject_ok, "join_host rejects invalid IP/port/broadcast port with clear Chinese errors")
	check(not nm.last_error_msg.is_empty(), "last_error_msg is non-empty readable text")
	nm.close_connection()
	multiplayer.multiplayer_peer = offline_peer

	# --- 2. parse_invite_endpoint 边界与恶意输入 ---
	var ep_cases := [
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
	var ep_ok := true
	for item: Array in ep_cases:
		var ep := NetworkManager.parse_invite_endpoint(str(item[0]))
		var passed := bool(ep.get("ok", false)) == bool(item[1]) and str(ep.get("ip", "")) == str(item[2]) \
			and int(ep.get("port", -1)) == int(item[3])
		if not passed:
			ep_ok = false
			push_error("parse_invite_endpoint mismatch on [%s]: %s" % [str(item[0]).left(40), ep])
	check(ep_ok, "parse_invite_endpoint handles full-width colon, multi-line cards and rejects invalid/broadcast/oversized input")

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
	var sorted_rooms := nm.get_discovered_rooms_sorted()
	check(sorted_rooms.size() == 3 and sorted_rooms[0]["ip"] == "3.3.3.3" and sorted_rooms[1]["ip"] == "1.1.1.1"
		and sorted_rooms[2]["ip"] == "2.2.2.2", "get_discovered_rooms_sorted skips malformed entries and orders by time then ip")
	# 畸形条目必须被清掉；合法条目是否过期由下面独立用例覆盖（不依赖进程运行时长）。
	check(nm._prune_rooms() and not nm.discovered_rooms.has("bad-int") and not nm.discovered_rooms.has("bad-str")
		and not nm.discovered_rooms.has("no-ip") and not nm.discovered_rooms.has("no-time"), "_prune_rooms drops malformed entries")
	var live_time := Time.get_ticks_msec()
	nm.discovered_rooms = {
		"keep": {"ip": "1.1.1.1", "time": live_time},
		"stale": {"ip": "2.2.2.2", "time": live_time - NetworkManager.ROOM_TTL_MS - 1},
		"edge": {"ip": "3.3.3.3", "time": live_time - NetworkManager.ROOM_TTL_MS + 50},
		"bad": 42,
	}
	check(nm._prune_rooms() and nm.discovered_rooms.size() == 2 and nm.discovered_rooms.has("keep")
		and nm.discovered_rooms.has("edge") and not nm.discovered_rooms.has("stale"), "_prune_rooms keeps live rooms and expires stale ones")
	check(not nm._prune_rooms(), "_prune_rooms reports no change when nothing expires")

	# --- 4. 真实 ENet 建房 + close_connection 循环 3 次：端口可复用、状态全复位 ---
	for round in range(3):
		var err := nm.start_host("QA复位房间%d" % round)
		check(err == OK and nm.is_hosting and nm.peer != null and nm.is_lan_active()
			and GameState.mode == GameState.GameMode.LAN_HOST and nm.lobby_peers.has(1),
			"start_host round %d creates real ENet server" % round)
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
		var clean := nm.peer == null and multiplayer.multiplayer_peer == null and not nm.is_hosting \
			and not nm.is_client_connected and nm.remote_peer_id == 0 and nm.current_ping_ms == 0 \
			and nm._first_remote_char.is_empty() and not nm._match_started and nm._room_barrier == -1 \
			and nm._room_scale == -1 and nm.lobby_peers.is_empty() and nm.peer_pings.is_empty() \
			and nm._ping_sent.is_empty() and is_zero_approx(nm._ping_timer) and is_zero_approx(nm._broadcast_timer) \
			and not nm.is_lan_active() and GameState.mode == GameState.GameMode.VS_AI \
			and not get_tree().paused
		check(clean, "close_connection round %d resets all LAN state and mode" % round)
		check(nm.get_ping_tier().bars == 0 and nm.get_ping_tier().label == "离线", "ping tier offline after close")
	# 端口在循环中每次都被下一次 start_host 成功复用（上面三轮 OK 即证明）。
	check(nm.start_host("QA端口复用") == OK, "port 27890 reusable immediately after three host/close cycles")
	nm.close_connection()
	# 单机 TRAINING 不能被 close_connection 覆盖。
	GameState.mode = GameState.GameMode.TRAINING
	nm.close_connection()
	check(GameState.mode == GameState.GameMode.TRAINING, "close_connection keeps TRAINING mode")

	# --- 恢复：退出前回到 OfflineMultiplayerPeer，不留下 LAN 残留 ---
	multiplayer.multiplayer_peer = offline_peer
	nm.room_name = old_room_name
	nm.last_join_ip = old_join_ip
	nm._last_join_port = old_join_port
	nm.last_error_msg = ""
	nm.discovered_rooms = old_rooms
	GameState.match_format = old_format
	GameState.mode = old_mode
	check(multiplayer.multiplayer_peer == offline_peer and not nm.is_lan_active() and nm.peer == null,
		"lan resilience restores offline peer and leaves no LAN residue")

func _match_history() -> bool:
	check(History.load_entries().is_empty(), "empty history on first run")
	for i in range(21):
		var entry := {"result": ["胜", "负", "平"][i % 3], "player_char": "QA%d" % i,
			"max_combo": 25 - i, "damage_dealt": 800.5 - i, "domains": 2}
		check(History.record_match(entry) == OK, "record match %d" % i)
	var rows := History.load_entries()
	check(rows.size() == 20, "retain 20 matches")
	if rows.size() == 20:
		check(rows.front().player_char == "QA20" and rows.back().player_char == "QA1", "newest first, oldest evicted")
		check(rows.front().domains == 2 and not rows.front().time_str.is_empty(), "persist stats and timestamp")
	var stats := History.get_career_summary()
	check(stats.total == 21 and stats.wins == 7 and stats.losses == 7, "career includes draws and evicted matches")
	check(is_equal_approx(stats.win_rate, 100.0 / 3.0), "career win percentage")
	check(stats.best_combo == 25 and stats.best_damage == 800.5, "evicted personal bests survive")

	for malformed in ['[]', '{"entries":{}}', '{"entries":[null,42,{}]}']:
		var invalid := FileAccess.open(History.PATH, FileAccess.WRITE)
		if invalid == null:
			return false
		var stored := invalid.store_string(malformed)
		invalid.close()
		check(stored and History.load_entries().is_empty() and History.get_career_summary().total == 0
			and History._read().get("corrupt", false) and FileAccess.get_file_as_string(History.PATH) == malformed,
			"invalid history protected " + malformed)
	var existing := DirAccess.get_files_at(History.PATH.get_base_dir())
	var file := FileAccess.open(History.PATH, FileAccess.WRITE)
	if file == null:
		return false
	var written := file.store_string('{"entries":[')
	file.close()
	check(written and History.load_entries().is_empty() and History.get_career_summary().total == 0, "corrupt JSON fallback")
	check(FileAccess.get_file_as_string(History.PATH) == '{"entries":[', "reading preserves corrupt JSON")
	check(History.record_match({"result": "胜", "rank": "S+", "max_combo": 5, "damage_dealt": 90}) == OK, "record after corruption")
	var copies := 0
	for filename in DirAccess.get_files_at(History.PATH.get_base_dir()):
		if filename in existing or not filename.begins_with(History.PATH.get_file() + ".corrupt-"):
			continue
		var copy_path := History.PATH.get_base_dir().path_join(filename)
		if FileAccess.get_file_as_string(copy_path) == '{"entries":[':
			copies += 1
			check(DirAccess.remove_absolute(copy_path) == OK, "remove QA corruption backup")
	check(copies == 1, "recovery preserves one exact copy of corrupt JSON")
	stats = History.get_career_summary()
	check(History.load_entries().size() == 1 and stats.total == 1 and stats.wins == 1, "fresh history after recovery")
	# 已有一胜，再写入负、胜、胜，确保连胜在负场截断，评级仍跨负场累计。
	var recorded := History.record_match({"result": "负", "rank": "A"}) == OK
	recorded = recorded and History.record_match({"result": "胜", "rank": "S+"}) == OK
	recorded = recorded and History.record_match({"result": "胜", "rank": "S+"}) == OK
	stats = History.get_career_summary()
	check(recorded and stats.win_streak == 2 and stats.rank_counts["S+"] == 3, "leading wins stop at loss and S+ ranks count")
	var share := History.format_share_summary()
	check(share.contains(GameState.APP_VERSION) and share.contains("当前 %d 连胜" % 2)
		and share.contains("S+×%d" % 3), "share includes version, current streak and S+ count")
	check(History.clear_history() == OK and History.load_entries().is_empty(), "clear matches")
	stats = History.get_career_summary()
	check(stats.total == 0 and stats.wins == 0 and stats.losses == 0 and stats.win_rate == 0.0
		and stats.best_combo == 0 and stats.best_damage == 0.0, "clear career")
	return true

func _match_features(hud: HUD) -> void:
	GameState.set_best_of(3)
	check(GameState.match_rounds_to_win == 2, "Bo3 target")
	GameState.round_wins_p1 = 1
	GameState.round_wins_p2 = 1
	GameState.current_round_num = 3
	GameState.reset_round_scores()
	check(GameState.round_wins_p1 == 0 and GameState.round_wins_p2 == 0, "clear both scores")
	check(GameState.current_round_num == 1 and GameState.match_rounds_to_win == 2, "restart Bo3")
	GameState.set_best_of(1)
	check(GameState.match_rounds_to_win == 1, "Bo1 target")

	var summary := PlayerHabitTracker.get_summary_text().strip_edges()
	check(not summary.is_empty() and not summary.contains("\ufffd"), "mirror summary encoding")
	check(summary.contains("尚未采集习惯") or summary.begins_with("已学习"), "Chinese mirror summary")

	var ai := FighterAI.new()
	ai.pause_timer = 1.0
	ai.combo_left = 2
	ai.reset_timers()
	check(is_zero_approx(ai.pause_timer) and ai.combo_left == 0 and ai.strafe_timer > 0.0, "AI round reset")
	_check_opening_counters(ai)
	ai.free()

	# Pips are drawn on the timer, with no separate visibility flag.
	hud.set_round_score(1, 0, 2)
	check(hud.timer_label.is_visible_in_tree() and hud.timer_label.draw.is_connected(hud._draw_round_pips), "pip drawing enabled")
	check(hud._goal == 2 and hud.all_fighters.size() <= 2 and hud._wins == Vector2i(1, 0), "Bo3 pips visible")
	hud.set_round_score(0, 0, 1)
	check(hud._goal == 1 and hud._wins == Vector2i.ZERO, "Bo1 pips hidden")

	hud.set_training_visible(true)
	check(hud._lab.is_visible_in_tree(), "training visible")
	hud.update_training_stats(340.5, 180.0, 420.0)
	check(hud._lab_values.map(func(label): return label.text) == ["340.5", "180", "420"], "training stats")
	hud.set_training_visible(false)
	check(not hud._lab.is_visible_in_tree(), "training hidden")

	hud.set_cinematic_ko(true)
	await hud._ko_fade.finished
	check(not hud._combat.visible and is_zero_approx(hud._combat.modulate.a), "KO fade out")
	hud.set_cinematic_ko(false)
	await hud._ko_fade.finished
	check(hud._combat.is_visible_in_tree() and is_equal_approx(hud._combat.modulate.a, 1.0), "KO fade in")

func _check_opening_counters(ai: FighterAI) -> void:
	var saved_mode := GameState.mode
	GameState.mode = GameState.GameMode.VS_AI
	var player := FighterController.new()
	player.is_local_player = true
	player.is_ai = false
	ai._op = player
	var mirror_ok := true
	var standard_ok := true
	for slot in ["melee", "Q", "E", "R"]:
		var data := PlayerHabitTracker.EMPTY.duplicate(true)
		data.opening_skill_hist[slot] = 2
		ai.difficulty = FighterAI.DIFF_MIRROR
		ai._load_mirror_habits(data)
		var spacing := 1.5 if slot == "melee" else (-1.8 if slot == "R" else 0.0)
		var boost := 0.45 if slot in ["Q", "E"] else 0.0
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
	check(mirror_ok, "Mirror opening spacing, weave and expiry")
	check(standard_ok, "Standard clears and ignores Mirror opening habits")

func _audio() -> void:
	AudioManager.set_sfx_muted(true)
	AudioManager.play("ui_click")
	var player := AudioManager._players[0]
	check(not player.playing, "muted playback")
	AudioManager.set_sfx_muted(false)
	AudioManager.set_sfx_volume_db(-12.0)
	AudioManager.play("ui_click")
	check(player.playing and is_equal_approx(player.volume_db, -12.0 + linear_to_db(AudioManager.master_volume)), "SFX volume")
	var before := player.volume_db
	AudioManager.set_sfx_volume_db(-6.0)
	check(is_equal_approx(player.volume_db, before + 6.0), "live gain")
	AudioManager.set_sfx_muted(true)
	check(not player.playing, "mute stops active SFX")
	AudioManager.play_bgm("frost_citadel", 0.0)
	var expected := "frost_citadel" if ResourceLoader.exists("res://assets/audio/bgm_frost_citadel.wav") else "star_temple"
	check(AudioManager.current_bgm == "frost_citadel" and AudioManager.bgm_player.playing and AudioManager.bgm_player.stream == AudioManager._tracks.get(expected), "frost BGM fallback")

func _audio_output_devices() -> void:
	# 纯函数：立体声耳机优先于 Hands-Free；仅剩扬声器返回空串。
	var stereo := "耳机 (OPPO Enco Air5)"
	var handsfree := "耳机 (OPPO Enco Air5 Hands-Free)"
	var speaker := "扬声器 (Realtek(R) Audio)"
	check(AudioManager._pick_preferred_headphone(PackedStringArray([handsfree, stereo, speaker])) == stereo,
		"stereo headphone preferred over Hands-Free")
	check(AudioManager._pick_preferred_headphone(PackedStringArray([stereo, handsfree, speaker])) == stereo,
		"headphone preference order-independent")
	check(AudioManager._pick_preferred_headphone(PackedStringArray([speaker])) == "",
		"speaker-only returns empty")
	check(AudioManager._pick_preferred_headphone(PackedStringArray([handsfree])) == handsfree,
		"Hands-Free-only falls back to itself")
	check(AudioManager._pick_preferred_headphone(PackedStringArray([])) == "",
		"empty device list returns empty")
	# 无头环境：设备查询/标签安全，persist=false 不写磁盘。
	var cfg_path := "user://settings.cfg"
	var had_cfg := FileAccess.file_exists(cfg_path)
	var before_bytes: PackedByteArray = FileAccess.get_file_as_bytes(cfg_path) if had_cfg else PackedByteArray()
	var prev_pref: String = AudioManager.output_device_pref
	AudioManager.set_output_device_pref("Auto", false)
	check(AudioManager.output_device_pref == "Auto", "Auto preference set in memory")
	var devices: Array[String] = AudioManager.get_available_output_devices()
	check(devices.size() >= 2 and devices[0] == "Auto" and devices.has("Default"),
		"output device list safe and seeded")
	if DisplayServer.get_name() == "headless":
		check(devices.size() == 2 and devices[1] == "Default", "headless minimal device list")
	check(AudioManager.get_output_device_label() == "自动(耳机优先)", "Auto label resolves to headphone-priority")
	var after_exists := FileAccess.file_exists(cfg_path)
	var after_bytes: PackedByteArray = FileAccess.get_file_as_bytes(cfg_path) if after_exists else PackedByteArray()
	check(after_exists == had_cfg and after_bytes == before_bytes, "persist=false leaves settings.cfg untouched")
	# 节流表与高优先级音效定义完整。
	var throttle_ok := not AudioManager.THROTTLED_SFX.is_empty()
	for key: String in AudioManager.THROTTLED_SFX:
		if int(AudioManager.THROTTLED_SFX[key]) <= 0 or not AudioManager.SFX_LIST.has(key):
			throttle_ok = false
	check(throttle_ok, "THROTTLED_SFX entries positive and listed")
	check(AudioManager._sfx_priority("ko") == AudioManager.Priority.CRITICAL
		and AudioManager._sfx_priority("ui_click") == AudioManager.Priority.CRITICAL,
		"ko/ui_click are CRITICAL priority")
	check(not AudioManager.THROTTLED_SFX.has("ko") and not AudioManager.THROTTLED_SFX.has("ui_click"),
		"high-priority SFX not throttled")
	# AudioManager 故意保留单次 UI 点击原电平：ui_click 只在 SFX_LIST，不在 SFX_TRIM_DB；ko 两者皆有。
	check(AudioManager.SFX_LIST.has("ko") and AudioManager.SFX_LIST.has("ui_click")
		and AudioManager.SFX_TRIM_DB.has("ko") and not AudioManager.SFX_TRIM_DB.has("ui_click"),
		"ko in list+trim; ui_click in list only (keeps native click level)")
	AudioManager.set_output_device_pref(prev_pref, false)

func _menu_portraits() -> void:
	# 裸实例调用 _load_portrait（不挂树、不触发 _ready 建 UI），测毕 free。
	var menu := MainMenu.new()
	for cid: String in ["whale", "claude", "chatgpt", "gemini"]:
		var tex: Texture2D = menu._load_portrait(cid)
		var atlas_ok: bool = tex is AtlasTexture
		check(atlas_ok, cid + " portrait uses AtlasTexture")
		if not atlas_ok:
			continue
		var atlas_tex: AtlasTexture = tex as AtlasTexture
		var source: Texture2D = atlas_tex.atlas
		var region: Rect2 = atlas_tex.region
		var size: Vector2 = source.get_size() if source != null else Vector2.ZERO
		check(source != null and region.size.x > 0.0 and region.size.y > 0.0
			and region.position.x >= 0.0 and region.position.y >= 0.0
			and region.end.x <= size.x + 0.5 and region.end.y <= size.y + 0.5,
			cid + " portrait region within atlas bounds")
		check(region.end.y <= size.y * 0.5, cid + " portrait region in top head area")
		var expected_uv: Rect2 = GameState.CHARACTERS[cid]["portrait_crop_uv"]
		check(region.is_equal_approx(Rect2(expected_uv.position * size, expected_uv.size * size)),
			cid + " portrait region matches declared head region")
	menu.free()

func _habit_recency_decay() -> void:
	# 反过拟合：1 局 1 次随机闪避不产生高频过拟合封位提示；开局倾向需 >=2 样本。
	var one: Dictionary = PlayerHabitTracker.EMPTY.duplicate(true)
	one.matches_learned = 1
	one.dodge_left_count = 1
	var tip: String = PlayerHabitTracker.get_counter_tip(one)
	check(not tip.contains("高频") and PlayerHabitTracker.get_opening_tendency(one).is_empty(),
		"single random dodge does not fabricate overfit tendency")
	# apply_recency_decay 若存在：衰减后历史主导权下降、无 NaN/负值（按真实签名自适应参数个数）。
	var tracker := PlayerHabitTracker.new()
	var decay_method: Dictionary = {}
	for m: Dictionary in tracker.get_method_list():
		if str(m.get("name", "")) == "apply_recency_decay":
			decay_method = m
	if not decay_method.is_empty():
		var skewed: Dictionary = PlayerHabitTracker.EMPTY.duplicate(true)
		skewed.matches_learned = 12
		skewed.dodge_left_count = 120
		skewed.dodge_right_count = 6
		skewed.dodge_back_count = 6
		skewed.engage_close_count = 90
		skewed.engage_mid_count = 8
		skewed.engage_long_count = 8
		var before_lead: int = skewed.dodge_left_count - maxi(skewed.dodge_right_count, skewed.dodge_back_count)
		var required_args: int = (decay_method.get("args", []) as Array).size() - (decay_method.get("default_args", []) as Array).size()
		var decayed: Variant = tracker.call("apply_recency_decay", skewed.duplicate(true)) if required_args <= 1 \
			else tracker.call("apply_recency_decay", skewed.duplicate(true), 0.5)
		var result: Dictionary = decayed if decayed is Dictionary else skewed
		var after_lead: int = int(result.get("dodge_left_count", 0)) - maxi(int(result.get("dodge_right_count", 0)), int(result.get("dodge_back_count", 0)))
		var sane := true
		for k: String in result:
			var v: Variant = result[k]
			if (v is float and (not is_finite(v) or v < 0.0)) or (v is int and v < 0):
				sane = false
		check(after_lead <= before_lead and sane, "recency decay reduces dominance without NaN/negative")
	tracker.free()

func _settings(arena: ArenaMain) -> void:
	var panel := arena.settings_panel
	for lan in [false, true]:
		GameState.mode = GameState.GameMode.LAN_HOST if lan else GameState.GameMode.VS_AI
		arena._toggle_in_match_settings()
		check(panel.visible and panel.in_match_mode and get_tree().paused != lan, "pause mode")
		check(panel._restart_btn.disabled == lan and panel._badge.text.contains("不暂停") == lan, "LAN restart and badge")
		for enabled in [false, true]:
			panel.glow_toggle.button_pressed = enabled
			panel.shake_toggle.button_pressed = enabled
			check(panel.glow_enabled == enabled and AudioManager.camera_shake_enabled == enabled, "glow and shake")
		arena._toggle_in_match_settings()
		check(not panel.visible and not get_tree().paused, "resume")
	GameState.mode = GameState.GameMode.VS_AI

func _keys(panel: KeybindPanel) -> void:
	# Presets save immediately. Preserve custom bindings and even the absence of a file.
	var path := KeybindManager.SAVE_PATH
	if FileAccess.file_exists(path + ".tmp"):
		check(false, "keybinding temporary file already exists")
		return
	var existed := FileAccess.file_exists(path)
	var original := FileAccess.get_file_as_bytes(path) if existed else PackedByteArray()
	if existed and FileAccess.get_open_error() != OK:
		check(false, "cannot snapshot keybindings")
		return
	var bindings := KeybindManager.current_bindings.duplicate(true)
	var damaged := ConfigFile.new()
	damaged.set_value(KeybindManager.CFG_SECTION, "move_forward", ["key:90"])
	damaged.set_value(KeybindManager.CFG_SECTION, "skill_q", ["key:invalid"])
	var saved := damaged.save(path)
	KeybindManager.current_bindings["attack"] = []
	KeybindManager.load_bindings()
	check(saved == OK and KeybindManager.current_bindings == KeybindManager.DEFAULT_BINDINGS,
		"invalid key config drops stale and partially loaded bindings")
	panel.open_panel()
	for laptop in [false, true, false]:
		panel._apply_preset(laptop)
		var keys := KeybindPanel.LAPTOP if laptop else KeybindPanel.NUMPAD
		for i in keys.size():
			check(KeybindManager.get_specs(KeybindPanel.COMBAT_ACTIONS[i]).has("key:%d" % keys[i]), "preset key %d" % i)
	var duplicate := "key:%d" % KEY_KP_4
	KeybindManager.current_bindings["skill_q"] = [duplicate]
	check(panel._refresh_conflicts().has(duplicate) and panel.conflict_label.visible, "conflict warning")
	panel.close_panel()
	KeybindManager.current_bindings = bindings
	KeybindManager.apply_all()
	if existed:
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file:
			file.store_buffer(original)
			file.close()
		check(file != null and FileAccess.get_file_as_bytes(path) == original, "restore keybindings")
	else:
		check(DirAccess.remove_absolute(ProjectSettings.globalize_path(path)) == OK, "remove QA bindings")

func _keybind_exit() -> void:
	var kp := KeybindPanel.new()
	add_child(kp)
	var connected := KeybindManager.bindings_changed.is_connected(kp._rebuild_rows)
	kp.listening_action = "skill_q"
	kp.listening_idx = 0
	kp.listen_armed = true
	remove_child(kp)
	check(connected and not KeybindManager.bindings_changed.is_connected(kp._rebuild_rows)
		and not get_viewport().size_changed.is_connected(kp._apply_safe_area)
		and kp.listening_action.is_empty() and kp.listening_idx == -1 and not kp.listen_armed,
		"detached keybind panel stops listening and disconnects signals")
	kp.free()

func _mirror_tips() -> void:
	var data := PlayerHabitTracker.EMPTY.duplicate(true)
	data.matches_learned = 4
	data.opening_skill_hist.Q = 2
	data.domain_count = 2
	data.domain_hp_sum = 84.0
	check(PlayerHabitTracker.get_counter_tip(data).contains("技能1试探抢先手"), "Q opening takes priority over domain")
	data.opening_skill_hist.E = 2
	check(PlayerHabitTracker.get_counter_tip(data).contains("残血反杀开领域"), "tied openings at 42% domain HP")

func _props() -> void:
	for kind in ["crystal_pillar", "cooling_core"]:
		var prop := StageProps.DestructibleProp.new()
		add_child(prop)
		prop.setup(Vector3.ZERO, 1, 3, 100, kind, "mp")
		var healthy := prop._mat.emission
		prop.take_prop_damage(40)
		check(prop._mat.emission == healthy, "60 percent healthy")
		prop.take_prop_damage(1)
		prop._process(0.03)
		check(absf(prop._visual.rotation.z) > 0.01, "tilt")
		prop._process(0.09)
		check(is_zero_approx(prop._visual.rotation.z), "recoil reset")
		prop.take_prop_damage(29)
		check(prop._mat.emission.g > 0.5 and prop._mat.emission.b < 0.2, "30 percent amber")
		prop.take_prop_damage(1)
		var energy := prop._mat.emission_energy_multiplier
		prop._process(0.05)
		check(prop._mat.emission.g < 0.1 and not is_equal_approx(energy, prop._mat.emission_energy_multiplier), "crimson pulse")
		energy = prop._mat.emission_energy_multiplier
		prop.set_domain_dim(1.0)
		check(is_equal_approx(prop._mat.emission_energy_multiplier, energy * 0.12), "domain dim")
		prop.set_domain_dim(0.0)
		check(is_equal_approx(prop._mat.emission_energy_multiplier, energy), "restore glow")
		prop.free()

func _click(button: Button) -> void:
	for down in [true, false]:
		var mouse := InputEventMouseButton.new()
		mouse.position = button.get_global_rect().get_center()
		mouse.button_index = MOUSE_BUTTON_LEFT
		mouse.pressed = down
		get_viewport().push_input(mouse, true)

func _hud(hud: HUD) -> void:
	for opened in [true, false]:
		var key := InputEventKey.new()
		key.keycode = KEY_F1
		key.pressed = true
		get_viewport().push_input(key)
		check(hud.help_card_visible() == opened, "F1 help")
	hud._bound_char_id = "whale"
	var info := GameState.get_char("whale")
	hud._refresh_cards(info)
	check(hud._skill_rows.Q[0].text.contains(info.skills.Q.name) and hud._skill_rows.Q[1].text == info.skills.Q.desc, "Q tooltip")
	hud.rematch_requested.connect(func(): rematches += 1)
	hud.return_lobby_requested.connect(func(): returns += 1)
	hud.show_result("KO", "胜利", {"match_time": 72, "max_combo": 8, "damage_dealt": 312, "domain_count": 2})
	await get_tree().process_frame
	await get_tree().process_frame
	check(hud._result_stats.visible and hud._stat_values.map(func(label): return label.text) == ["01:12", "8", "312", "2"], "stats")
	var buttons := hud.result_panel.find_children("*", "Button", true, false)
	check(buttons.size() == 2, "result buttons")
	if buttons.size() != 2:
		return
	_click(buttons[0])
	check(rematches == 1, "rematch click")
	GameState.mode = GameState.GameMode.LAN_CLIENT
	hud.show_result("KO", "联机")
	await get_tree().process_frame
	await get_tree().process_frame
	check(buttons[0].disabled and buttons[0].tooltip_text == "联机请返回大厅重新开局", "LAN tooltip")
	_click(buttons[0])
	_click(buttons[1])
	check(rematches == 1 and returns == 1, "LAN lobby only")
	GameState.mode = GameState.GameMode.VS_AI
	hud.show_result("KO", "单机")
	check(not buttons[0].disabled and buttons[0].tooltip_text.is_empty() and not hud._result_stats.visible, "reset result")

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
	check(hud._result_stats.visible and hud._stat_values.map(func(label): return label.text) == ["01:03", "6", "≈45", "1"], "duel fallback")
	hud.bind_all_fighters([])
	me.free()
	rival.free()
