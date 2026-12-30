extends RefCounted
## 联机页 UDP 扫描信标、状态切换与已发现房间列表管理。

const MenuStyle = preload("res://scripts/ui/menu/MenuStyle.gd")

const LAN_SCAN_DOTS: Array[String] = [".", "..", "..."]
const CLOSED_INK := Color("#FFD484")
const OPEN_INK := Color("#65EBC8")
enum Discovery { IDLE, SCANNING, JOINING, CONNECTED, HOSTING, FULL }

## 用主菜单的时钟驱动，离开联机页就停。状态点和扫线都在固定宽度内绘制。
class ScanBeacon extends Control:
	var phase := 0.0
	var tint := Color.WHITE
	var sweeping := false

	func _init() -> void:
		custom_minimum_size = Vector2(26, 26)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var c := size * 0.5
		draw_circle(c, 10.0, Color(tint, 0.09), true, -1.0, true)
		draw_arc(c, 10.0, 0.0, TAU, 40, Color(tint, 0.45), 1.2, true)
		if sweeping:
			draw_arc(c, 5.5, 0.0, TAU, 24, Color(tint, 0.30), 1.0, true)
			draw_arc(c, 10.0, phase - 1.2, phase, 14, tint, 2.0, true)
			draw_line(c, c + Vector2.from_angle(phase) * 10.0, tint, 1.4, true)
		draw_circle(c, 2.0 if sweeping else 4.0, tint, true, -1.0, true)

var rooms_box: VBoxContainer = null
var empty_label: Label = null
var scan_step: int = -1
var scan_beacon: ScanBeacon = null
var scan_caption: Label = null
var room_count_label: Label = null
var refresh_button: Button = null
var room_list: PanelContainer = null

var _host_controls: Control = null
var _manual_controls: Control = null
var _on_refresh: Callable
var _on_join_room: Callable
var _on_status: Callable

var _room_count: int = 0
var _available_count: int = 0
var _discovery_mode: int = -1
var _room_entries: Dictionary = {} # IP:端口 -> {button, data, seen}
var _next_expiry_ms: int = 0
var _network_since_ms: int = 0
var _recheck_ms: int = 0
var _scan_count: Vector2i = Vector2i(-1, -1)

func configure(on_refresh: Callable, on_join_room: Callable, on_status: Callable) -> void:
	_on_refresh = on_refresh
	_on_join_room = on_join_room
	_on_status = on_status

func bind_controls(host_controls: Control, manual_controls: Control) -> void:
	_host_controls = host_controls
	_manual_controls = manual_controls

func build_discovery(vb: VBoxContainer, compact: bool) -> void:
	var discovery_row := HBoxContainer.new()
	discovery_row.add_theme_constant_override("separation", 8)
	scan_beacon = ScanBeacon.new()
	discovery_row.add_child(scan_beacon)
	scan_caption = MenuStyle.make_label(discovery_row, "", 14, Color.WHITE)
	scan_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scan_caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	room_count_label = MenuStyle.make_label(discovery_row, "", 13, Color.WHITE)
	var refresh := Button.new()
	refresh_button = refresh
	refresh.text = "刷新房间"
	refresh.tooltip_text = "重新搜索同一 Wi-Fi 或热点内的房间"
	refresh.custom_minimum_size = Vector2(88, 36 if compact else 40)
	refresh.add_theme_font_size_override("font_size", 13)
	MenuStyle.style_button(refresh, Color("#113037"), Color("#18464F"), Color("#3B857F"), OPEN_INK, 8)
	refresh.pressed.connect(_on_refresh)
	discovery_row.add_child(refresh)
	vb.add_child(discovery_row)

	var list_panel := PanelContainer.new()
	room_list = list_panel
	list_panel.custom_minimum_size = Vector2(0, 64 if compact else 96)
	list_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list_panel.add_theme_stylebox_override("panel", MenuStyle.style_box(Color(0.03, 0.05, 0.10, 0.72), Color(0.28, 0.44, 0.66, 0.42), 1, 8))
	var lmg := MarginContainer.new()
	lmg.add_theme_constant_override("margin_left", 10)
	lmg.add_theme_constant_override("margin_right", 10)
	lmg.add_theme_constant_override("margin_top", 8)
	lmg.add_theme_constant_override("margin_bottom", 8)
	list_panel.add_child(lmg)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	lmg.add_child(scroll)
	rooms_box = VBoxContainer.new()
	rooms_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rooms_box.add_theme_constant_override("separation", 6)
	scroll.add_child(rooms_box)
	empty_label = make_empty_label()
	rooms_box.add_child(empty_label)
	vb.add_child(list_panel)

func on_network_changed() -> void:
	# 切到另一个热点后，等新网络上的广播确认旧地址。
	_network_since_ms = Time.get_ticks_msec()
	_recheck_ms = _network_since_ms + 750
	sync_room_list([])

func get_discovery_mode() -> int:
	return _discovery_mode

func get_room_count() -> int:
	return _room_count

static func int_or(raw: Variant, fallback: int) -> int:
	if typeof(raw) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(raw)):
		return int(raw)
	return fallback

static func make_empty_label() -> Label:
	var lbl := Label.new()
	lbl.text = "暂未发现房间  ·  请连接同一 Wi-Fi 或热点\n也可以在下方粘贴邀请口令或输入房主 IP"
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", Color(0.58, 0.68, 0.80))
	lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return lbl

static func current_discovery_mode() -> int:
	if NetworkManager.is_hosting:
		return Discovery.FULL if NetworkManager.lobby_peers.size() >= GameState.get_expected_fighter_count() else Discovery.HOSTING
	if NetworkManager.is_client_connected:
		return Discovery.CONNECTED
	if NetworkManager.peer != null:
		return Discovery.JOINING
	# 监听端口被占用时仍可能经主动探测套接字收到回复。
	var probing: bool = NetworkManager._lan_discovery_active or Time.get_ticks_msec() < NetworkManager._discovery_until_ms
	if probing and (NetworkManager._udp_listen != null or NetworkManager._udp_send != null):
		return Discovery.SCANNING
	return Discovery.IDLE

func sync_discovery(force: bool = false) -> void:
	if not is_instance_valid(scan_beacon):
		return
	var mode: int = current_discovery_mode()
	var browsing: bool = mode == Discovery.IDLE or mode == Discovery.SCANNING
	var counts: Vector2i = Vector2i(_room_count, _available_count) if browsing else Vector2i(NetworkManager.lobby_peers.size(), GameState.get_expected_fighter_count())
	if force or mode != _discovery_mode or counts != _scan_count:
		_scan_count = counts
		if browsing:
			room_count_label.text = "%d 间房 · %d 可加入" % [counts.x, counts.y]
			room_count_label.add_theme_color_override("font_color", OPEN_INK if counts.y > 0 else Color("#B4C6E0"))
		else:
			room_count_label.text = "" if mode == Discovery.JOINING else "%d / %d 人" % [counts.x, counts.y]
			room_count_label.add_theme_color_override("font_color", Color.WHITE)
	if not force and mode == _discovery_mode:
		return
	if mode != _discovery_mode:
		_discovery_mode = mode
		scan_step = -1
	refresh_button.visible = browsing
	room_list.visible = browsing
	if is_instance_valid(_host_controls):
		_host_controls.visible = browsing
	if is_instance_valid(_manual_controls):
		_manual_controls.visible = browsing
	scan_beacon.sweeping = mode in [Discovery.SCANNING, Discovery.HOSTING, Discovery.JOINING]
	scan_beacon.tint = OPEN_INK
	match mode:
		Discovery.SCANNING:
			scan_caption.text = "UDP 搜索中 " + LAN_SCAN_DOTS[maxi(scan_step, 0)]
		Discovery.HOSTING:
			scan_caption.text = "房主 · UDP 广播中"
		Discovery.FULL:
			scan_caption.text = "房间已满 · 广播暂停"
			scan_beacon.tint = CLOSED_INK
		Discovery.JOINING:
			scan_caption.text = "正在连接房主"
			scan_beacon.tint = CLOSED_INK
		Discovery.CONNECTED:
			scan_caption.text = "已加入房间"
		_:
			scan_caption.text = "UDP 未扫描 · 可手动直连"
			scan_beacon.tint = Color("#B4C6E0")
	scan_caption.add_theme_color_override("font_color", scan_beacon.tint)
	scan_beacon.queue_redraw()

func tick_scan(menu_time: float) -> void:
	if _next_expiry_ms > 0 or _recheck_ms > 0:
		var now: int = Time.get_ticks_msec()
		if _recheck_ms > 0 and now >= _recheck_ms:
			# 换网后同 IP、同端口的心跳可能没有 rooms_updated，短时补查到旧记录全部过期。
			_recheck_ms = now + 750 if now - _network_since_ms < NetworkManager.ROOM_TTL_MS else 0
			sync_room_list(NetworkManager.discovered_rooms.values())
		elif _next_expiry_ms > 0 and now >= _next_expiry_ms:
			_expire_rooms(now)
	sync_discovery()
	if not scan_beacon.sweeping:
		return
	var phase: float = fposmod(floorf(menu_time * 30.0) * (3.4 / 30.0), TAU)
	if scan_beacon.phase != phase:
		scan_beacon.phase = phase
		scan_beacon.queue_redraw()
	if _discovery_mode != Discovery.SCANNING:
		return
	var step: int = int(floor(menu_time / 0.38)) % LAN_SCAN_DOTS.size()
	if step != scan_step:
		scan_step = step
		scan_caption.text = "UDP 搜索中 %s" % LAN_SCAN_DOTS[step]

func _room_stamp(room: Dictionary, now: int) -> int:
	# 兼容没有时间字段的旧房间。存在时间字段时必须是本机单调时钟的有效毫秒数。
	var stamp: Variant = room.get("time", now)
	if not (stamp is int or stamp is float) or not is_finite(float(stamp)):
		return -1
	if stamp < _network_since_ms or stamp > now or stamp < now - NetworkManager.ROOM_TTL_MS:
		return -1
	return int(stamp)

func sync_room_list(rooms: Array) -> void:
	var now: int = Time.get_ticks_msec()
	var latest: Dictionary = {}
	for room in rooms:
		if not room is Dictionary or not room.get("ip") is String:
			continue
		var ip: String = str(room["ip"])
		if not NetworkManager.valid_room_endpoint(ip, room.get("port")):
			continue
		var stamp: int = _room_stamp(room, now)
		if stamp < 0:
			continue
		var key: String = "%s:%d" % [ip, int(room["port"])]
		if latest.has(key):
			if stamp < int(latest[key]["seen"]):
				continue
		elif latest.size() >= NetworkManager.MAX_DISCOVERED_ROOMS:
			continue
		latest[key] = {"seen": stamp, "room": room}

	for key in _room_entries.keys():
		if not latest.has(key):
			_drop_room(str(key))
	if not latest.is_empty() and is_instance_valid(empty_label):
		empty_label.queue_free()
		rooms_box.remove_child(empty_label)
		empty_label = null

	var index: int = 0
	for key in latest:
		var latest_item: Dictionary = latest[key]
		var data: Dictionary = (latest_item["room"] as Dictionary).duplicate()
		data.erase("time")
		var entry: Dictionary = _room_entries.get(key, {})
		var button: Button
		if entry.is_empty():
			button = _make_room_button(data)
			rooms_box.add_child(button)
			entry = {"button": button, "data": data}
			_room_entries[key] = entry
		else:
			button = entry["button"]
			if entry["data"] != data:
				_update_room_button(button, data)
				entry["data"] = data
		entry["seen"] = latest_item["seen"]
		if button.get_index() != index:
			rooms_box.move_child(button, index)
		index += 1
	_count_rooms()

func _drop_room(key: String) -> void:
	var entry: Dictionary = _room_entries[key]
	var button: Button = entry["button"]
	_room_entries.erase(key)
	if button.has_focus() and refresh_button.is_visible_in_tree():
		refresh_button.grab_focus()
	button.disabled = true
	button.queue_free()
	rooms_box.remove_child(button)

func _count_rooms() -> void:
	_room_count = _room_entries.size()
	_available_count = 0
	_next_expiry_ms = 0
	for key in _room_entries:
		var entry: Dictionary = _room_entries[key]
		var btn: Button = entry["button"]
		if not btn.disabled:
			_available_count += 1
		var expires: int = int(entry["seen"]) + NetworkManager.ROOM_TTL_MS + 1
		if _next_expiry_ms == 0 or expires < _next_expiry_ms:
			_next_expiry_ms = expires
	if _room_count == 0 and not is_instance_valid(empty_label):
		empty_label = make_empty_label()
		rooms_box.add_child(empty_label)

func _expire_rooms(now: int) -> void:
	# 房间内容未变时网络层仅更新 time。到期再核对最新心跳，不能按按钮创建时间删活房。
	for key in _room_entries.keys():
		var entry: Dictionary = _room_entries[key]
		if now - int(entry["seen"]) <= NetworkManager.ROOM_TTL_MS:
			continue
		var data: Dictionary = entry["data"]
		var live: Variant = NetworkManager.discovered_rooms.get(data["ip"])
		if live is Dictionary and live.get("ip") == data["ip"] and live.get("port") == data["port"] and live.has("time"):
			var stamp: int = _room_stamp(live, now)
			if stamp >= 0:
				entry["seen"] = stamp
				continue
		_drop_room(str(key))
	_count_rooms()

func _join_discovered_room(key: String) -> void:
	var now: int = Time.get_ticks_msec()
	if _next_expiry_ms > 0 and now >= _next_expiry_ms:
		_expire_rooms(now)
		sync_discovery()
	if not _room_entries.has(key):
		_on_status.call("房间已过期，请刷新房间或向房主确认 IP。", true)
		return
	var entry: Dictionary = _room_entries[key]
	var btn: Button = entry["button"]
	if btn.disabled:
		return
	var data: Dictionary = entry["data"]
	AudioManager.play("ui_click")
	_on_join_room.call(str(data["ip"]), int(data["port"]))

func _make_room_button(room: Dictionary) -> Button:
	var rip: String = str(room["ip"])
	var rport: int = int(room["port"])
	var button := Button.new()
	button.custom_minimum_size.y = 44
	button.clip_text = true
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.add_theme_font_size_override("font_size", 13)
	button.add_theme_color_override("font_disabled_color", Color("#A9BBD1"))
	MenuStyle.style_button(button, Color(0.08, 0.20, 0.16, 0.90), Color(0.12, 0.32, 0.24, 1.0), Color(0.38, 0.92, 0.66, 0.60), Color(0.70, 1.0, 0.85, 1.0), 6)
	button.pressed.connect(_join_discovered_room.bind("%s:%d" % [rip, rport]))
	_update_room_button(button, room)
	return button

func _update_room_button(button: Button, room: Dictionary) -> void:
	var rip: String = str(room["ip"])
	var rport: int = int(room["port"])
	var stage_id: String = str(room["stage"]) if room.get("stage") is String else ""
	var stage: Dictionary = GameState.STAGE_META.get(stage_id, {})
	var title: String = str(room["name"]) if room.get("name") is String else ""
	title = title.left(NetworkManager.DISCOVERY_FIELD_MAX).replace("\n", " ").replace("\r", " ").replace("\t", " ").strip_edges()
	if title.is_empty():
		title = "未命名房间"
	var fmt: int = int_or(room.get("format", GameState.MatchFormat.DUEL_1V1), GameState.MatchFormat.DUEL_1V1)
	var format_text: String = "1v1"
	if fmt == GameState.MatchFormat.TEAM_2V2:
		format_text = "2v2"
	elif fmt == GameState.MatchFormat.FFA_4P:
		format_text = "4P"
	var barrier: String = "开放" if int_or(room.get("barrier", room.get("barrier_mode")), 0) == GameState.DomainBarrierMode.OPEN else "封闭"
	var scale: String = "4.5×" if int_or(room.get("scale", room.get("arena_scale_mode")), 0) == GameState.ArenaScaleMode.GIANT else "1×"
	var capacity: int = 4 if fmt in [GameState.MatchFormat.FFA_4P, GameState.MatchFormat.TEAM_2V2] else 2
	var maximum: int = clampi(int_or(room.get("max_players", capacity), capacity), 2, 4)
	var players: int = clampi(int_or(room.get("players", 1), 1), 1, maximum)
	if players >= maximum and button.has_focus() and refresh_button.is_visible_in_tree():
		refresh_button.grab_focus()
	button.disabled = players >= maximum
	var details: String = "%s  %s  %s·%s  %d/%d人  %s" % [
		stage.get("name", "未知场地"), format_text, barrier, scale,
		players, maximum, rip,
	]
	var short_title: String = title if title.length() <= 10 else title.left(9) + "…"
	button.text = "%s  %s  %s" % ["已满" if button.disabled else "加入", short_title, details]
	button.tooltip_text = "%s  %s:%d" % [title, details, rport]
	button.mouse_default_cursor_shape = Control.CURSOR_ARROW if button.disabled else Control.CURSOR_POINTING_HAND
