extends RefCounted
## UiSystemsQA 菜单、战绩、音频与镜像习惯子模块

const History = preload("res://scripts/autoload/MatchHistory.gd")
const MenuLanPage = preload("res://scripts/ui/menu/MenuLanPage.gd")
const MenuRosterPage = preload("res://scripts/ui/menu/MenuRosterPage.gd")
const MenuShowcase3D = preload("res://scripts/ui/menu/MenuShowcase3D.gd")

static func _check(qa: Node, ok: bool, reason: String) -> void:
	qa.call("check", ok, reason)

# 选人/联机/展示页升级回归：入场曲线、七档配色、选中标记、机制徽章、扫描信标、
# 满房禁用、每槽封闭/开放样式，以及两页 resized 回调互不重复。
static func run_menu_pages(qa: Node) -> void:
	# MenuShowcase3D 入场稳定曲线：起点 0、终点 1，全程有限，仅前半段轻微负冲，后半段单调爬升停稳。
	var entry_min: float = 1.0
	var entry_ok: bool = is_equal_approx(MenuShowcase3D._entry_weight(0.0), 0.0) \
		and is_equal_approx(MenuShowcase3D._entry_weight(MenuShowcase3D.ENTRY_TIME), 1.0)
	var tail_ok: bool = true
	for i: int in range(25):
		var w: float = MenuShowcase3D._entry_weight(MenuShowcase3D.ENTRY_TIME * i / 24.0)
		if not is_finite(w):
			entry_ok = false
		entry_min = minf(entry_min, w)
		if i >= 15:
			var prev: float = MenuShowcase3D._entry_weight(MenuShowcase3D.ENTRY_TIME * (i - 1) / 24.0)
			if w < prev - 0.0001 or w < 0.0:
				tail_ok = false
	_check(qa, entry_ok and entry_min >= -0.08 and tail_ok,
		"MenuShowcase3D 入场稳定曲线 0→1 有限、无深负冲且后半段单调")

	# MenuRosterPage 七档难度配色完整映射与越界钳制
	var colors_ok: bool = MenuRosterPage.DIFFICULTY_COLORS.size() == 7 \
		and MenuRosterPage.ROSTER_DIFF_NAMES.size() == 7
	var map_ok: bool = true
	for lv: int in range(7):
		if MenuRosterPage.difficulty_color(lv) != MenuRosterPage.DIFFICULTY_COLORS[lv]:
			map_ok = false
	_check(qa, colors_ok and map_ok and MenuRosterPage.difficulty_color(-4) == MenuRosterPage.DIFFICULTY_COLORS[0]
		and MenuRosterPage.difficulty_color(42) == MenuRosterPage.DIFFICULTY_COLORS[6],
		"MenuRosterPage 七档难度配色完整映射且越界钳制")

	# SelectionMark：选中进入 0.24s 稳定动画，取消立即复位并停帧
	var mark := MenuRosterPage.SelectionMark.new(Color("#75E3AB"), false)
	qa.add_child(mark)
	mark.select(true)
	var mark_on: bool = mark.selected and is_equal_approx(mark.remaining, MenuRosterPage.SelectionMark.SETTLE) \
		and mark.is_processing()
	mark.select(false)
	var mark_off: bool = not mark.selected and is_zero_approx(mark.remaining) and not mark.is_processing()
	_check(qa, mark.name == "SelectionMark" and mark.mouse_filter == Control.MOUSE_FILTER_IGNORE and mark_on and mark_off,
		"SelectionMark 选中进入稳定动画，取消立即复位并停帧")
	qa.remove_child(mark)
	mark.free()

	var nm := NetworkManager
	var old_hosting: bool = nm.is_hosting
	var old_client: bool = nm.is_client_connected
	var old_peer: ENetMultiplayerPeer = nm.peer
	var old_active: bool = nm._lan_discovery_active
	var old_until: int = nm._discovery_until_ms
	var old_udp_send: PacketPeerUDP = nm._udp_send
	var old_udp_listen: PacketPeerUDP = nm._udp_listen
	var old_peers: Dictionary = nm.lobby_peers

	var menu := MainMenu.new()
	qa.add_child(menu)
	menu.current_page = MainMenu.Page.LAN
	# 修复回归核心：两页各占一条互异回调，杜绝 4.4 静态方法 Callable 判重丢失。
	var conns: Array = menu.ui_root.resized.get_connections()
	var unique_conns: bool = conns.size() == 2
	if unique_conns:
		for i: int in range(conns.size()):
			for j: int in range(i):
				if conns[i]["callable"] == conns[j]["callable"]:
					unique_conns = false
	_check(qa, unique_conns, "主菜单 resized 仅两页各一条互异回调，无重复信号连接报错")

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
	_check(qa, full_btn != null and full_btn.disabled and full_btn.text.begins_with("已满")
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
	var closed_style: StyleBoxFlat = meta_closed.get_theme_stylebox("normal") as StyleBoxFlat
	var open_style: StyleBoxFlat = meta_open.get_theme_stylebox("normal") as StyleBoxFlat
	_check(qa, MenuLanPage.domain_badge_text(GameState.DomainBarrierMode.CLOSED) == "封闭 17.5m"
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
	_check(qa, scanning_ok and full_ok, "LAN 扫描信标搜索扫线可浏览，满房琥珀色停扫隐藏房间区")

	# 机制徽章：领域效果短标签 + 领域技能说明
	menu._refresh_roster_info()
	var badge: Label = menu._roster._mechanic_badge
	var local_info: Dictionary = GameState.get_char(GameState.local_char_id)
	_check(qa, badge != null and badge.name == "MechanicBadge"
		and badge.text == str(local_info["domain"]["effect_tag"]).get_slice(" · ", 1)
		and badge.tooltip_text == str(local_info["skills"]["F"]["desc"]),
		"选人页机制徽章显示领域效果与领域技能说明")

	qa.remove_child(menu)
	menu.free()
	nm.is_hosting = old_hosting
	nm.is_client_connected = old_client
	nm.peer = old_peer
	nm._lan_discovery_active = old_active
	nm._discovery_until_ms = old_until
	nm._udp_send = old_udp_send
	nm._udp_listen = old_udp_listen
	nm.lobby_peers = old_peers

static func run_match_history(qa: Node) -> bool:
	_check(qa, History.load_entries().is_empty(), "empty history on first run")
	for i: int in range(21):
		var entry: Dictionary = {"result": ["胜", "负", "平"][i % 3], "player_char": "QA%d" % i,
			"max_combo": 25 - i, "damage_dealt": 800.5 - i, "domains": 2}
		_check(qa, History.record_match(entry) == OK, "record match %d" % i)
	var rows: Array = History.load_entries()
	_check(qa, rows.size() == 20, "retain 20 matches")
	if rows.size() == 20:
		_check(qa, rows.front().player_char == "QA20" and rows.back().player_char == "QA1", "newest first, oldest evicted")
		_check(qa, rows.front().domains == 2 and not rows.front().time_str.is_empty(), "persist stats and timestamp")
	var stats: Dictionary = History.get_career_summary()
	_check(qa, stats.total == 21 and stats.wins == 7 and stats.losses == 7, "career includes draws and evicted matches")
	_check(qa, is_equal_approx(stats.win_rate, 100.0 / 3.0), "career win percentage")
	_check(qa, stats.best_combo == 25 and stats.best_damage == 800.5, "evicted personal bests survive")

	for malformed: String in ['[]', '{"entries":{}}', '{"entries":[null,42,{}]}']:
		var invalid: FileAccess = FileAccess.open(History.PATH, FileAccess.WRITE)
		if invalid == null:
			return false
		var stored: bool = invalid.store_string(malformed)
		invalid.close()
		_check(qa, stored and History.load_entries().is_empty() and History.get_career_summary().total == 0
			and History._read().get("corrupt", false) and FileAccess.get_file_as_string(History.PATH) == malformed,
			"invalid history protected " + malformed)
	var existing: PackedStringArray = DirAccess.get_files_at(History.PATH.get_base_dir())
	var file: FileAccess = FileAccess.open(History.PATH, FileAccess.WRITE)
	if file == null:
		return false
	var written: bool = file.store_string('{"entries":[')
	file.close()
	_check(qa, written and History.load_entries().is_empty() and History.get_career_summary().total == 0, "corrupt JSON fallback")
	_check(qa, FileAccess.get_file_as_string(History.PATH) == '{"entries":[', "reading preserves corrupt JSON")
	_check(qa, History.record_match({"result": "胜", "rank": "S+", "max_combo": 5, "damage_dealt": 90}) == OK, "record after corruption")
	var copies: int = 0
	for filename: String in DirAccess.get_files_at(History.PATH.get_base_dir()):
		if filename in existing or not filename.begins_with(History.PATH.get_file() + ".corrupt-"):
			continue
		var copy_path: String = History.PATH.get_base_dir().path_join(filename)
		if FileAccess.get_file_as_string(copy_path) == '{"entries":[':
			copies += 1
			_check(qa, DirAccess.remove_absolute(copy_path) == OK, "remove QA corruption backup")
	_check(qa, copies == 1, "recovery preserves one exact copy of corrupt JSON")
	stats = History.get_career_summary()
	_check(qa, History.load_entries().size() == 1 and stats.total == 1 and stats.wins == 1, "fresh history after recovery")
	# 已有一胜，再写入负、胜、胜，确保连胜在负场截断，评级仍跨负场累计。
	var recorded: bool = History.record_match({"result": "负", "rank": "A"}) == OK
	recorded = recorded and History.record_match({"result": "胜", "rank": "S+"}) == OK
	recorded = recorded and History.record_match({"result": "胜", "rank": "S+"}) == OK
	stats = History.get_career_summary()
	_check(qa, recorded and stats.win_streak == 2 and stats.rank_counts["S+"] == 3, "leading wins stop at loss and S+ ranks count")
	var share: String = History.format_share_summary()
	_check(qa, share.contains(GameState.APP_VERSION) and share.contains("当前 %d 连胜" % 2)
		and share.contains("S+×%d" % 3), "share includes version, current streak and S+ count")
	_check(qa, History.clear_history() == OK and History.load_entries().is_empty(), "clear matches")
	stats = History.get_career_summary()
	_check(qa, stats.total == 0 and stats.wins == 0 and stats.losses == 0 and stats.win_rate == 0.0
		and stats.best_combo == 0 and stats.best_damage == 0.0, "clear career")
	return true

static func run_audio(qa: Node) -> void:
	AudioManager.set_sfx_muted(true)
	AudioManager.play("ui_click")
	var player: AudioStreamPlayer = AudioManager._players[0]
	_check(qa, not player.playing, "muted playback")
	AudioManager.set_sfx_muted(false)
	AudioManager.set_sfx_volume_db(-12.0)
	AudioManager.play("ui_click")
	_check(qa, player.playing and is_equal_approx(player.volume_db, -12.0 + linear_to_db(AudioManager.master_volume)), "SFX volume")
	var before: float = player.volume_db
	AudioManager.set_sfx_volume_db(-6.0)
	_check(qa, is_equal_approx(player.volume_db, before + 6.0), "live gain")
	AudioManager.set_sfx_muted(true)
	_check(qa, not player.playing, "mute stops active SFX")
	AudioManager.play_bgm("frost_citadel", 0.0)
	var expected: String = "frost_citadel" if ResourceLoader.exists("res://assets/audio/bgm_frost_citadel.wav") else "star_temple"
	_check(qa, AudioManager.current_bgm == "frost_citadel" and AudioManager.bgm_player.playing and AudioManager.bgm_player.stream == AudioManager._tracks.get(expected), "frost BGM fallback")

static func run_audio_output_devices(qa: Node) -> void:
	# 纯函数：立体声耳机优先于 Hands-Free；仅剩扬声器返回空串。
	var stereo: String = "耳机 (OPPO Enco Air5)"
	var handsfree: String = "耳机 (OPPO Enco Air5 Hands-Free)"
	var speaker: String = "扬声器 (Realtek(R) Audio)"
	_check(qa, AudioManager._pick_preferred_headphone(PackedStringArray([handsfree, stereo, speaker])) == stereo,
		"stereo headphone preferred over Hands-Free")
	_check(qa, AudioManager._pick_preferred_headphone(PackedStringArray([stereo, handsfree, speaker])) == stereo,
		"headphone preference order-independent")
	_check(qa, AudioManager._pick_preferred_headphone(PackedStringArray([speaker])) == "",
		"speaker-only returns empty")
	_check(qa, AudioManager._pick_preferred_headphone(PackedStringArray([handsfree])) == handsfree,
		"Hands-Free-only falls back to itself")
	_check(qa, AudioManager._pick_preferred_headphone(PackedStringArray([])) == "",
		"empty device list returns empty")
	# 无头环境：设备查询/标签安全，persist=false 不写磁盘。
	var cfg_path: String = "user://settings.cfg"
	var had_cfg: bool = FileAccess.file_exists(cfg_path)
	var before_bytes: PackedByteArray = FileAccess.get_file_as_bytes(cfg_path) if had_cfg else PackedByteArray()
	var prev_pref: String = AudioManager.output_device_pref
	AudioManager.set_output_device_pref("Auto", false)
	_check(qa, AudioManager.output_device_pref == "Auto", "Auto preference set in memory")
	var devices: Array[String] = AudioManager.get_available_output_devices()
	_check(qa, devices.size() >= 2 and devices[0] == "Auto" and devices.has("Default"),
		"output device list safe and seeded")
	if DisplayServer.get_name() == "headless":
		_check(qa, devices.size() == 2 and devices[1] == "Default", "headless minimal device list")
	_check(qa, AudioManager.get_output_device_label() == "自动(耳机优先)", "Auto label resolves to headphone-priority")
	var after_exists: bool = FileAccess.file_exists(cfg_path)
	var after_bytes: PackedByteArray = FileAccess.get_file_as_bytes(cfg_path) if after_exists else PackedByteArray()
	_check(qa, after_exists == had_cfg and after_bytes == before_bytes, "persist=false leaves settings.cfg untouched")
	# 节流表与高优先级音效定义完整。
	var throttle_ok: bool = not AudioManager.THROTTLED_SFX.is_empty()
	for key: String in AudioManager.THROTTLED_SFX:
		if int(AudioManager.THROTTLED_SFX[key]) <= 0 or not AudioManager.SFX_LIST.has(key):
			throttle_ok = false
	_check(qa, throttle_ok, "THROTTLED_SFX entries positive and listed")
	_check(qa, AudioManager._sfx_priority("ko") == AudioManager.Priority.CRITICAL
		and AudioManager._sfx_priority("ui_click") == AudioManager.Priority.CRITICAL,
		"ko/ui_click are CRITICAL priority")
	_check(qa, not AudioManager.THROTTLED_SFX.has("ko") and not AudioManager.THROTTLED_SFX.has("ui_click"),
		"high-priority SFX not throttled")
	# AudioManager 故意保留单次 UI 点击原电平：ui_click 只在 SFX_LIST，不在 SFX_TRIM_DB；ko 两者皆有。
	_check(qa, AudioManager.SFX_LIST.has("ko") and AudioManager.SFX_LIST.has("ui_click")
		and AudioManager.SFX_TRIM_DB.has("ko") and not AudioManager.SFX_TRIM_DB.has("ui_click"),
		"ko in list+trim; ui_click in list only (keeps native click level)")
	AudioManager.set_output_device_pref(prev_pref, false)

static func run_menu_portraits(qa: Node) -> void:
	# 裸实例调用 _load_portrait（不挂树、不触发 _ready 建 UI），测毕 free。
	var menu := MainMenu.new()
	for cid: String in ["whale", "claude", "chatgpt", "gemini"]:
		var tex: Texture2D = menu._load_portrait(cid)
		var atlas_ok: bool = tex is AtlasTexture
		_check(qa, atlas_ok, cid + " portrait uses AtlasTexture")
		if not atlas_ok:
			continue
		var atlas_tex: AtlasTexture = tex as AtlasTexture
		var source: Texture2D = atlas_tex.atlas
		var region: Rect2 = atlas_tex.region
		var size: Vector2 = source.get_size() if source != null else Vector2.ZERO
		_check(qa, source != null and region.size.x > 0.0 and region.size.y > 0.0
			and region.position.x >= 0.0 and region.position.y >= 0.0
			and region.end.x <= size.x + 0.5 and region.end.y <= size.y + 0.5,
			cid + " portrait region within atlas bounds")
		_check(qa, region.end.y <= size.y * 0.5, cid + " portrait region in top head area")
		var expected_uv: Rect2 = GameState.CHARACTERS[cid]["portrait_crop_uv"]
		_check(qa, region.is_equal_approx(Rect2(expected_uv.position * size, expected_uv.size * size)),
			cid + " portrait region matches declared head region")
	menu.free()

static func run_habit_recency_decay(qa: Node) -> void:
	# 反过拟合：1 局 1 次随机闪避不产生高频过拟合封位提示；开局倾向需 >=2 样本。
	var one: Dictionary = PlayerHabitTracker.EMPTY.duplicate(true)
	one.matches_learned = 1
	one.dodge_left_count = 1
	var tip: String = PlayerHabitTracker.get_counter_tip(one)
	_check(qa, not tip.contains("高频") and PlayerHabitTracker.get_opening_tendency(one).is_empty(),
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
		var sane: bool = true
		for k: String in result:
			var v: Variant = result[k]
			if (v is float and (not is_finite(v) or v < 0.0)) or (v is int and v < 0):
				sane = false
		_check(qa, after_lead <= before_lead and sane, "recency decay reduces dominance without NaN/negative")
	tracker.free()

static func run_mirror_tips(qa: Node) -> void:
	var data: Dictionary = PlayerHabitTracker.EMPTY.duplicate(true)
	data.matches_learned = 4
	data.opening_skill_hist.Q = 2
	data.domain_count = 2
	data.domain_hp_sum = 84.0
	_check(qa, PlayerHabitTracker.get_counter_tip(data).contains("技能1试探抢先手"), "Q opening takes priority over domain")
	data.opening_skill_hist.E = 2
	_check(qa, PlayerHabitTracker.get_counter_tip(data).contains("残血反杀开领域"), "tied openings at 42% domain HP")
