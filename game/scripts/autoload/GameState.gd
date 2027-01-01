extends Node
## 全局角色、技能、领域阵法、模式与比赛配置。

const CharacterCatalog = preload("res://scripts/autoload/state/CharacterCatalog.gd")
const SlotConfigStore = preload("res://scripts/autoload/state/SlotConfigStore.gd")

const SETTINGS_PATH: String = "user://settings.cfg"
const SETTINGS_SECTION: String = "settings"
const APP_VERSION: String = "v0.17.0"
const ARENA_RADIUS: float = 25.5   # 直径 51m ≈ 人物占地宽度 (1.7m) 的 30 倍 (1:30 大圆形角斗场!)
const DOMAIN_RADIUS_CLOSED: float = 17.5
const DOMAIN_RADIUS_OPEN: float = 25.5
const ARENA_RADIUS_GIANT: float = 53.0   # 约 4.5× 档；相对默认 25.5m 场地，面积比为 4.32
const CHAR_FOOTPRINT: float = 1.7
const DEFAULT_PORT: int = 27890
const DISCOVERY_PORT: int = 27891
const AI_DIFFICULTY_MAX: int = 6
const AI_DIFF_NAMES: Array[String] = ["新手", "标准", "困难", "炼狱", "宗师", "魔王", "镜影"]
const DEFAULT_SLOT_CHARS: Array[String] = ["whale", "chatgpt", "claude", "gemini"]

enum GameMode {
	VS_AI,
	TRAINING,
	LAN_HOST,
	LAN_CLIENT,
}

signal touch_mode_changed(active: bool)
signal touch_prefs_changed()
signal haptics_changed(enabled: bool)
signal camera_prefs_changed()
signal slot_config_changed(slot: int)

enum MatchFormat { DUEL_1V1, FFA_4P, TEAM_2V2 }
enum DomainBarrierMode { CLOSED, OPEN }
enum ArenaScaleMode { STANDARD, GIANT }
enum TouchControlMode { AUTO, ALWAYS_ON, ALWAYS_OFF }
enum CameraViewMode { THIRD_PERSON, OVER_SHOULDER, FIRST_PERSON }

const CAMERA_SENS_MIN: float = 0.40
const CAMERA_SENS_MAX: float = 2.20
const CAMERA_SENS_DEFAULT: float = 1.0

const STAGE_META: Dictionary = CharacterCatalog.STAGE_META
const CHARACTERS: Dictionary = CharacterCatalog.CHARACTERS
const CHAR_ORDER: Array = CharacterCatalog.CHAR_ORDER

var mode: GameMode = GameMode.VS_AI:
	set(value):
		var next: GameMode = value if GameMode.values().has(value) else GameMode.VS_AI
		if mode == next:
			return
		if mode == GameMode.TRAINING:
			reset_training_options()
		if mode in [GameMode.LAN_HOST, GameMode.LAN_CLIENT]:
			sync_lan_peers({}, 1)
		mode = next
		if mode != GameMode.VS_AI:
			match_rounds_to_win = 1
		reset_round_scores()
var match_format: MatchFormat = MatchFormat.DUEL_1V1:
	set(value):
		var next: MatchFormat = value if MatchFormat.values().has(value) else MatchFormat.DUEL_1V1
		if match_format != next:
			match_format = next
			reset_round_scores()
# 全局设置仍是未单独选择的槽位的默认值。显式选择即使和默认值相同也要保留。
var slot_domain_barriers: Array[int] = [DomainBarrierMode.CLOSED, DomainBarrierMode.CLOSED, DomainBarrierMode.CLOSED, DomainBarrierMode.CLOSED]
var slot_ai_difficulties: Array[int] = [1, 1, 1, 1]
var _slot_barrier_custom: Array[bool] = [false, false, false, false]
var _slot_diff_custom: Array[bool] = [false, false, false, false]
var _slot_char_custom: Array[bool] = [false, false, false, false]
var domain_barrier_mode: int = DomainBarrierMode.CLOSED:
	set(value):
		domain_barrier_mode = DomainBarrierMode.OPEN if value == DomainBarrierMode.OPEN else DomainBarrierMode.CLOSED
		SlotConfigStore.sync_default_domain_barrier(self)
var arena_scale_mode: int = ArenaScaleMode.STANDARD:
	set(value):
		arena_scale_mode = ArenaScaleMode.GIANT if value == ArenaScaleMode.GIANT else ArenaScaleMode.STANDARD
var haptics_enabled: bool = true
# 个性化镜头偏好（单一数据源）：默认第三人称 / 中高度 / 中距离 / 1.0 灵敏度 / 不反转 Y。
var camera_view_mode: int = CameraViewMode.THIRD_PERSON
var camera_height_level: int = 1  # 0=低 1=中（默认） 2=高
var camera_distance_level: int = 1  # 0=近 1=中（默认） 2=远
var camera_sensitivity: float = CAMERA_SENS_DEFAULT
var camera_invert_y: bool = false
var touch_control_mode: TouchControlMode = TouchControlMode.AUTO
var touch_opacity_level: int = 1  # 0=100% 清晰 1=80% 均衡（默认） 2=58% 轻透
var touch_scale_level: int = 1  # 0=紧凑 85%  1=标准 100%  2=大号 115%
var touch_floating_stick: bool = false  # false=固定底盘（默认） true=左下半屏随手浮现、抬手回位
var selected_stage_id: String = StageCatalog.STAGE_ORDER[0]:
	set(value):
		selected_stage_id = value if value in StageCatalog.STAGE_ORDER else StageCatalog.STAGE_ORDER[0]
var slot_chars: Array[String] = DEFAULT_SLOT_CHARS.duplicate()
# 全网统一按房主视角排序。单机玩家占 0 号位，peer_id 为 0 表示 AI。
var _slot_peers: Array[int] = [1, 0, 0, 0]
var _local_slot: int = 0
var local_char_id: String:
	get:
		return _slot_char(_local_slot)
	set(value):
		set_slot_char(_local_slot, value, false)
var remote_char_id: String:
	get:
		return _slot_char(1 if _local_slot == 0 else 0)
	set(value):
		set_slot_char(1 if _local_slot == 0 else 0, value, false)
var ai_difficulty: int = 1:
	set(value):
		ai_difficulty = clampi(value, 0, AI_DIFFICULTY_MAX)
		SlotConfigStore.sync_default_ai_difficulty(self)
var match_rounds_to_win: int = 1:
	set(value):
		match_rounds_to_win = clampi(value, 1, 2)
var round_wins_p1: int = 0
var round_wins_p2: int = 0
var current_round_num: int = 1

var training_infinite_mp: bool = true
var training_zero_cd: bool = false
var training_dummy_mode: int = 0:  # 0=站立木桩 1=自动闪避 2=自由切磋
	set(value):
		training_dummy_mode = clampi(value, 0, 2)

func _ready() -> void:
	var cfg: ConfigFile = load_settings_config()
	if cfg != null:
		load_haptics(cfg)
		load_camera_prefs(cfg)

# 首次启动允许新建，读取失败时禁止用空配置覆盖原文件。
func load_settings_config() -> ConfigFile:
	var cfg: ConfigFile = ConfigFile.new()
	if FileAccess.file_exists(SETTINGS_PATH) and cfg.load(SETTINGS_PATH) != OK:
		push_warning("无法读取设置，保留原文件")
		return null
	return cfg

func load_haptics(cfg: ConfigFile) -> void:
	apply_haptics_enabled(bool(cfg.get_value(SETTINGS_SECTION, "haptics_enabled", true)))

# 加载和批量恢复默认时只同步内存，避免额外写盘。
func apply_haptics_enabled(enabled: bool) -> void:
	if haptics_enabled != enabled:
		haptics_enabled = enabled
		haptics_changed.emit(enabled)

func set_haptics_enabled(enabled: bool) -> void:
	apply_haptics_enabled(enabled)
	var cfg: ConfigFile = load_settings_config()
	if cfg != null:
		cfg.set_value(SETTINGS_SECTION, "haptics_enabled", haptics_enabled)
		if cfg.save(SETTINGS_PATH) != OK:
			push_warning("触觉震动设置保存失败")

func is_haptics_enabled() -> bool:
	return haptics_enabled

# ====================== 个性化镜头偏好 ======================

func load_camera_prefs(cfg: ConfigFile) -> void:
	apply_camera_prefs(
		int(cfg.get_value(SETTINGS_SECTION, "camera_view_mode", CameraViewMode.THIRD_PERSON)),
		int(cfg.get_value(SETTINGS_SECTION, "camera_height_level", 1)),
		int(cfg.get_value(SETTINGS_SECTION, "camera_distance_level", 1)),
		float(cfg.get_value(SETTINGS_SECTION, "camera_sensitivity", CAMERA_SENS_DEFAULT)),
		bool(cfg.get_value(SETTINGS_SECTION, "camera_invert_y", false)))

func save_camera_prefs(cfg: ConfigFile) -> void:
	cfg.set_value(SETTINGS_SECTION, "camera_view_mode", camera_view_mode)
	cfg.set_value(SETTINGS_SECTION, "camera_height_level", camera_height_level)
	cfg.set_value(SETTINGS_SECTION, "camera_distance_level", camera_distance_level)
	cfg.set_value(SETTINGS_SECTION, "camera_sensitivity", camera_sensitivity)
	cfg.set_value(SETTINGS_SECTION, "camera_invert_y", camera_invert_y)

# 加载和批量恢复默认时只同步内存，避免额外写盘；非法值安全钳制，NaN 灵敏度回退默认。
func apply_camera_prefs(view: int, height_lvl: int, dist_lvl: int, sens: float, invert_y: bool) -> void:
	var v: int = clampi(view, CameraViewMode.THIRD_PERSON, CameraViewMode.FIRST_PERSON)
	var h: int = clampi(height_lvl, 0, 2)
	var d: int = clampi(dist_lvl, 0, 2)
	var s: float = clampf(sens, CAMERA_SENS_MIN, CAMERA_SENS_MAX) if is_finite(sens) else CAMERA_SENS_DEFAULT
	var changed: bool = camera_view_mode != v or camera_height_level != h or camera_distance_level != d \
		or not is_equal_approx(camera_sensitivity, s) or camera_invert_y != invert_y
	camera_view_mode = v
	camera_height_level = h
	camera_distance_level = d
	camera_sensitivity = s
	camera_invert_y = invert_y
	if changed:
		camera_prefs_changed.emit()

func set_camera_prefs(view: int, height_lvl: int, dist_lvl: int, sens: float, invert_y: bool) -> void:
	apply_camera_prefs(view, height_lvl, dist_lvl, sens, invert_y)
	var cfg: ConfigFile = load_settings_config()
	if cfg != null:
		save_camera_prefs(cfg)
		if cfg.save(SETTINGS_PATH) != OK:
			push_warning("镜头设置保存失败")

func reset_camera_prefs() -> void:
	apply_camera_prefs(CameraViewMode.THIRD_PERSON, 1, 1, CAMERA_SENS_DEFAULT, false)

func get_camera_view_label() -> String:
	match camera_view_mode:
		CameraViewMode.OVER_SHOULDER:
			return "越肩近景"
		CameraViewMode.FIRST_PERSON:
			return "第一人称"
		_:
			return "第三人称（标准）"

func get_camera_height_label() -> String:
	match camera_height_level:
		0:
			return "低视角"
		2:
			return "高视角"
		_:
			return "中视角"

func get_camera_distance_label() -> String:
	match camera_distance_level:
		0:
			return "近"
		2:
			return "远"
		_:
			return "中"

func set_best_of(bo: int) -> void:
	var goal: int = 2 if bo == 3 else 1
	if goal != match_rounds_to_win:
		match_rounds_to_win = goal
		reset_round_scores()

func set_touch_control_mode(mode_val: int) -> void:
	touch_control_mode = clampi(mode_val, 0, 2) as TouchControlMode
	touch_mode_changed.emit(is_touch_controls_active())

func is_touch_controls_active() -> bool:
	match touch_control_mode:
		TouchControlMode.ALWAYS_ON:
			return true
		TouchControlMode.ALWAYS_OFF:
			return false
		_:
			return OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios") or DisplayServer.is_touchscreen_available()

func get_touch_mode_label() -> String:
	match touch_control_mode:
		TouchControlMode.ALWAYS_ON:
			return "始终开启（含PC预览）"
		TouchControlMode.ALWAYS_OFF:
			return "始终关闭"
		_:
			return "自动（手机开启）"

func set_touch_prefs(opacity_lvl: int, floating: bool, scale_lvl: int = -1) -> void:
	touch_opacity_level = clampi(opacity_lvl, 0, 2)
	touch_floating_stick = floating
	if scale_lvl >= 0:
		touch_scale_level = clampi(scale_lvl, 0, 2)
	touch_prefs_changed.emit()

func get_touch_scale_factor() -> float:
	match touch_scale_level:
		0:
			return 0.85
		2:
			return 1.15
		_:
			return 1.0

func get_touch_scale_label() -> String:
	match touch_scale_level:
		0:
			return "按键 小"
		2:
			return "按键 大"
		_:
			return "按键 标准"

func get_touch_opacity_alpha() -> float:
	match clampi(touch_opacity_level, 0, 2):
		0:
			return 1.0
		2:
			return 0.58
		_:
			return 0.8

func get_touch_opacity_label() -> String:
	match clampi(touch_opacity_level, 0, 2):
		0:
			return "透明 100%"
		2:
			return "透明 58%"
		_:
			return "透明 80%"

func get_active_arena_radius() -> float:
	return ARENA_RADIUS_GIANT if arena_scale_mode == ArenaScaleMode.GIANT else ARENA_RADIUS

# 场地 / 领域半径真源辅助：判定与换算统一走 GameState，场地脚本不再散落写死阈值。
# 以实例方法承载（autoload 单例全局可达，调用形式 GameState.xxx 不变）：
# GDScript 不允许 static 与实例同名函数共存，且实例调用 static 会触发 STATIC_CALLED_ON_INSTANCE 警告。
func is_giant_radius(r: float) -> bool:
	return is_finite(r) and r > (ARENA_RADIUS + ARENA_RADIUS_GIANT) * 0.5

func get_giant_scale_ratio() -> float:
	return ARENA_RADIUS_GIANT / ARENA_RADIUS

# mode 兼容三种历史调用：无参（取当前模式）/ bool（closed?）/ 枚举 int，旧调用方零改动。
func get_domain_radius(mode_arg: Variant = -1) -> float:
	var m: int = domain_barrier_mode
	if mode_arg is bool:
		m = DomainBarrierMode.CLOSED if bool(mode_arg) else DomainBarrierMode.OPEN
	elif mode_arg is int and int(mode_arg) >= 0:
		m = int(mode_arg)
	# 与联机配置一致，只有显式 OPEN 才使用开放半径。
	return DOMAIN_RADIUS_OPEN if m == DomainBarrierMode.OPEN else DOMAIN_RADIUS_CLOSED

# ====================== 槽位与对局配置委托 ======================

func _ensure_slot_arrays() -> void:
	SlotConfigStore.ensure_slot_arrays(self)

func get_slot_domain_barrier(slot: int) -> int:
	return SlotConfigStore.get_slot_domain_barrier(self, slot)

func set_slot_domain_barrier(slot: int, mode_val: int, custom: bool = true) -> void:
	SlotConfigStore.set_slot_domain_barrier(self, slot, mode_val, custom)

func is_slot_barrier_customized(slot: int) -> bool:
	return SlotConfigStore.is_slot_barrier_customized(self, slot)

func get_domain_barrier_name(mode_val: int) -> String:
	return "开放领域" if mode_val == DomainBarrierMode.OPEN else "封闭结界"

func get_local_domain_barrier() -> int:
	return get_slot_domain_barrier(_local_slot)

func set_local_domain_barrier(mode_val: int) -> void:
	set_slot_domain_barrier(_local_slot, mode_val, true)

func is_closed_domain(slot: int = -1) -> bool:
	if slot >= 0 and slot < DEFAULT_SLOT_CHARS.size():
		return get_slot_domain_barrier(slot) != DomainBarrierMode.OPEN
	return domain_barrier_mode != DomainBarrierMode.OPEN

func get_slot_ai_difficulty(slot: int) -> int:
	return SlotConfigStore.get_slot_ai_difficulty(self, slot)

func set_slot_ai_difficulty(slot: int, diff: int, custom: bool = true) -> void:
	SlotConfigStore.set_slot_ai_difficulty(self, slot, diff, custom)

func is_slot_ai_difficulty_customized(slot: int) -> bool:
	return SlotConfigStore.is_slot_ai_difficulty_customized(self, slot)

func get_ai_difficulty_name(diff: int) -> String:
	return AI_DIFF_NAMES[clampi(diff, 0, AI_DIFFICULTY_MAX)]

func get_character_meta(id: String) -> Dictionary:
	return CharacterCatalog.get_character_meta(id)

func get_stage_meta(sid: String) -> Dictionary:
	return CharacterCatalog.get_stage_meta(sid)

func reset_round_scores() -> void:
	round_wins_p1 = 0
	round_wins_p2 = 0
	current_round_num = 1

func reset_training_options() -> void:
	training_infinite_mp = true
	training_zero_cd = false
	training_dummy_mode = 0

func get_stage_order() -> Array[String]:
	return StageCatalog.get_all_ids()

func get_expected_fighter_count() -> int:
	return 2 if match_format == MatchFormat.DUEL_1V1 else 4

static func are_allies(team_a: int, team_b: int, fmt: MatchFormat) -> bool:
	return fmt == MatchFormat.TEAM_2V2 and team_a == team_b

func _slot_char(slot: int) -> String:
	return SlotConfigStore.get_slot_char(self, slot)

func get_slot_char(slot: int) -> String:
	return _slot_char(slot)

func set_slot_char(slot: int, char_id: String, custom: bool = true) -> void:
	SlotConfigStore.set_slot_char(self, slot, char_id, custom)

func is_slot_char_customized(slot: int) -> bool:
	return SlotConfigStore.is_slot_char_customized(self, slot)

func get_slot_config(slot: int) -> Dictionary:
	return SlotConfigStore.get_slot_config(self, slot)

func reset_slot_customization(slot: int) -> void:
	SlotConfigStore.reset_slot_customization(self, slot)

func reset_slot_customizations() -> void:
	SlotConfigStore.reset_slot_customizations(self)

func sync_lan_peers(peers: Dictionary, local_peer_id: int) -> void:
	SlotConfigStore.sync_lan_peers(self, peers, local_peer_id)

func get_match_roster() -> Array[Dictionary]:
	return SlotConfigStore.get_match_roster(self, get_expected_fighter_count(), match_format == MatchFormat.TEAM_2V2)

func get_char(id: String) -> Dictionary:
	return CharacterCatalog.get_char(id)

func get_domain(id: String) -> Dictionary:
	return CharacterCatalog.get_domain(id)

func get_lan_ips() -> Array[String]:
	return SlotConfigStore.get_lan_ips()

func rank_lan_ips(raw_ips: PackedStringArray) -> Array[String]:
	return SlotConfigStore.rank_lan_ips(raw_ips)

static func _valid_ipv4_parts(parts: PackedStringArray) -> bool:
	return SlotConfigStore.valid_ipv4_parts(parts)
