extends Node
## 全局角色、技能、领域阵法、模式与比赛配置。

const SETTINGS_PATH := "user://settings.cfg"
const SETTINGS_SECTION := "settings"
const APP_VERSION: String = "v0.16.0"
const ARENA_RADIUS: float = 25.5   # 直径 51m ≈ 人物占地宽度 (1.7m) 的 30 倍 (1:30 大圆形角斗场!)
const DOMAIN_RADIUS_CLOSED: float = 17.5
const DOMAIN_RADIUS_OPEN: float = 25.5
const ARENA_RADIUS_GIANT: float = 53.0   # 约 4.5× 档；相对默认 25.5m 场地，面积比为 4.32
const CHAR_FOOTPRINT: float = 1.7
const DEFAULT_PORT: int = 27890
const DISCOVERY_PORT: int = 27891
const AI_DIFFICULTY_MAX := 6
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

const STAGE_META := {
	"star_temple": {"id": "star_temple", "name": "星海神殿", "tag": "经典升级", "accent": Color(0.42, 0.78, 1.0), "bgm_mood": "星海回响", "short_tag": "星晶掩体 · 星轨弹跳阵"},
	"sky_islands": {"id": "sky_islands", "name": "浮空仙岛", "tag": "凌霄栈道", "accent": Color(0.32, 0.94, 0.74), "bgm_mood": "云海仙笛", "short_tag": "高空浮桥 · 4风柱"},
	"cyber_tower": {"id": "cyber_tower", "name": "霓虹算力塔", "tag": "机房天台", "accent": Color(0.76, 0.42, 1.0), "bgm_mood": "算力脉冲", "short_tag": "散热核心爆炸 · 重力跃迁台"},
	"frost_citadel": {"id": "frost_citadel", "name": "玄冰剑阁", "tag": "寒峰剑阵", "accent": Color(0.54, 0.88, 1.0), "bgm_mood": "寒阁霜鸣", "short_tag": "双层冰桥 · 寒风跃迁阵"},
	"bamboo_valley": {"id": "bamboo_valley", "name": "青竹林谷", "tag": "苍翠竹海 · 苔石古灯", "accent": Color(0.38, 0.88, 0.52), "bgm_mood": "青竹晚风", "short_tag": "竹谷栈桥 · 5座攀爬高台"},
}

var mode: GameMode = GameMode.VS_AI:
	set(value):
		var next := value if GameMode.values().has(value) else GameMode.VS_AI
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
		var next := value if MatchFormat.values().has(value) else MatchFormat.DUEL_1V1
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
		_ensure_slot_arrays()
		for slot in range(slot_domain_barriers.size()):
			if not _slot_barrier_custom[slot]:
				slot_domain_barriers[slot] = domain_barrier_mode
		slot_config_changed.emit(-1)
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
		_ensure_slot_arrays()
		for slot in range(slot_ai_difficulties.size()):
			if not _slot_diff_custom[slot]:
				slot_ai_difficulties[slot] = ai_difficulty
		slot_config_changed.emit(-1)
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

const CHARACTERS := {
	"whale": {
		"id": "whale",
		"name": "小鲸鲸 · DeepSeek",
		"short": "小鲸鲸",
		"tag": "按量计费 / 巨鲸冲击",
		"model": "res://assets/models/whale_adult.glb",
		"portrait": "res://assets/portraits/whale_adult.png",
		"playstyle": "控场 · 强拉扯",
		"showcase_color": Color("#38B6FF"),
		"portrait_crop_uv": Rect2(43.0/900.0, 60.0/1100.0, 720.0/900.0, 232.0/1100.0),
		"spark_style": "steel",
		"color": Color(0.16, 0.62, 0.98),
		"accent": Color(0.28, 0.88, 0.78),
		"domain": {
			"mode": 0,
			"name": "按量计费",
			"title": "领域展开 · 按量计费！",
			"primary": Color(0.14, 0.56, 1.0),
			"secondary": Color(0.90, 0.72, 0.30),
			"ink": Color(0.02, 0.05, 0.11),
			"duration": 6.0,
			"collapse_dmg": 115.0,
			"effect_tag": "按量计费 · 动即扣血蓝",
			"cutin_rule": "敌方动即扣血扣蓝 · 自身回蓝加速",
			"cutin_accents": [Color("#37cce1"), Color("#e6ba56")],
		},
		"max_hp": 1090.0,
		"move_speed": 8.4,
		"ai": {"spacing": Vector2(8.5, 14.0), "melee_drive": 0.30, "combo_cap": 3, "ult_range": 21.0,
			"q_speed": 29.0, "e_speed": 23.0, "e_range": Vector2(4.0, 22.0)},
		"skills": {
			"Q": {"name": "思维水弹", "cd": 2.4, "cost": 16, "ult": 16, "desc": "瞄准射出三连高速蓝水弹"},
			"E": {"name": "巨鲸冲击", "cd": 8.4, "cost": 28, "ult": 20, "desc": "释放发光游动蓝鲸撞飞敌方"},
			"R": {"name": "深海漩涡", "cd": 9.6, "cost": 27, "ult": 20, "desc": "在目标脚下召唤水漩涡拉扯并伤害"},
			"F": {"name": "按量计费", "cd": 16.0, "cost": 0, "ult_req": 100, "desc": "【领域】展开算盘刻度大阵：对手移动/出招实时扣血扣蓝，自身回蓝增伤！"},
		}
	},
	"claude": {
		"id": "claude",
		"name": "Claude · 克劳德",
		"short": "Claude",
		"tag": "合规审查 / 封禁制裁",
		"model": "res://assets/models/claude_adult.glb",
		"portrait": "res://assets/portraits/claude_adult.png",
		"playstyle": "封技 · 反打型",
		"showcase_color": Color("#E8824A"),
		"portrait_crop_uv": Rect2(90.0/900.0, 60.0/1100.0, 720.0/900.0, 216.0/1100.0),
		"spark_style": "gold",
		"color": Color(0.94, 0.32, 0.28),
		"accent": Color(0.90, 0.68, 0.28),
		"domain": {
			"mode": 1,
			"name": "合规审查",
			"title": "领域展开 · 合规审查！",
			"primary": Color(0.92, 0.18, 0.24),
			"secondary": Color(0.88, 0.68, 0.28),
			"ink": Color(0.09, 0.02, 0.03),
			"duration": 6.0,
			"collapse_dmg": 115.0,
			"effect_tag": "合规审查 · 缓冷禁连发",
			"cutin_rule": "全域合规沉默脉冲 · 强封对手技能",
			"cutin_accents": [Color("#df374c"), Color("#e8b352")],
		},
		"max_hp": 1050.0,
		"move_speed": 8.2,
		"ai": {"spacing": Vector2(5.0, 8.2), "melee_drive": 0.45, "combo_cap": 3, "ult_range": 16.0,
			"q_speed": 32.0, "e_speed": 24.5, "e_range": Vector2(4.0, 16.0), "r_radius": 9.5},
		"skills": {
			"Q": {"name": "书页裁刃", "cd": 2.2, "cost": 15, "ult": 12, "desc": "连续发射两道高速精准书页光刃"},
			"E": {"name": "封禁制裁", "cd": 9.6, "cost": 28, "ult": 18, "desc": "发射 3D「封禁」双字击飞并沉默 1.28s"},
			"R": {"name": "拒绝请求", "cd": 10.2, "cost": 26, "ult": 18, "desc": "释放扇形猩红冲击波强烈击退并短沉默"},
			"F": {"name": "合规审查", "cd": 16.0, "cost": 0, "ult_req": 100, "desc": "【领域】展开赤金律令印阵：缓对手CD、禁连发同技并周期封技，自身减伤！"},
		}
	},
	"chatgpt": {
		"id": "chatgpt",
		"name": "ChatGPT · 白龙娘",
		"short": "白龙娘",
		"tag": "算力碾压 / 领域展开",
		"model": "res://assets/models/chatgpt_adult.glb",
		"portrait": "res://assets/portraits/chatgpt_adult.png",
		"playstyle": "突进 · 高韧性",
		"showcase_color": Color("#2ED5A8"),
		"portrait_crop_uv": Rect2(76.0/900.0, 60.0/1100.0, 720.0/900.0, 252.0/1100.0),
		"spark_style": "gold",
		"color": Color(0.82, 0.90, 1.0),
		"accent": Color(0.32, 0.84, 1.0),
		"domain": {
			"mode": 2,
			"name": "算力碾压",
			"title": "领域展开 · 算力碾压！",
			"primary": Color(0.28, 0.84, 1.0),
			"secondary": Color(0.86, 0.94, 1.0),
			"ink": Color(0.02, 0.04, 0.09),
			"duration": 6.0,
			"collapse_dmg": 118.0,
			"effect_tag": "算力碾压 · 过载缓速",
			"cutin_rule": "高频算力过载领域 · 压制移速与节奏",
			"cutin_accents": [Color("#36cd95"), Color("#52d8e3")],
		},
		"max_hp": 1165.0,
		"move_speed": 8.55,
		"ai": {"spacing": Vector2(3.4, 7.0), "melee_drive": 0.85, "combo_cap": 4, "ult_range": 22.0,
			"q_speed": 28.0, "e_range": Vector2(3.6, 6.8)},
		"skills": {
			"Q": {"name": "星白龙弹", "cd": 2.25, "cost": 16, "ult": 18, "desc": "瞄准射出高爆发追踪星白龙炎球"},
			"E": {"name": "龙翼突进", "cd": 6.0, "cost": 20, "ult": 18, "mobility_only": true, "desc": "展开龙翼高速前冲，短暂无敌，不造成伤害或击飞"},
			"R": {"name": "多模态环", "cd": 9.2, "cost": 28, "ult": 22, "desc": "召唤 4 颗圣白光球环绕自动齐射敌方"},
			"F": {"name": "算力碾压", "cd": 16.0, "cost": 0, "ult_req": 100, "desc": "【领域】八芒星轨大阵：对手信息过载减速并持续掉血，收束白洞爆裂！"},
		}
	},
	"gemini": {
		"id": "gemini",
		"name": "Gemini · 双子星",
		"short": "Gemini",
		"tag": "多模态星穹 / 超新星群",
		"model": "res://assets/models/gemini.glb",
		"portrait": "res://assets/portraits/gemini.png",
		"playstyle": "高速 · 爆发型",
		"showcase_color": Color("#9E7BFF"),
		"portrait_crop_uv": Rect2(85.0/900.0, 60.0/1100.0, 720.0/900.0, 264.0/1100.0),
		"spark_style": "steel",
		"color": Color(0.58, 0.36, 1.0),
		"accent": Color(0.92, 0.44, 0.82),
		"domain": {
			"mode": 3,
			"name": "多模态星穹",
			"title": "领域展开 · 多模态星穹！",
			"primary": Color(0.58, 0.34, 1.0),
			"secondary": Color(0.96, 0.42, 0.78),
			"ink": Color(0.05, 0.02, 0.10),
			"duration": 6.0,
			"collapse_dmg": 115.0,
			"effect_tag": "多模态星穹 · 星阵落击",
			"cutin_rule": "星轨矩阵自动落击 · 技能冷却大幅加快",
			"cutin_accents": [Color("#9862ed"), Color("#c6caff")],
		},
		"max_hp": 960.0,
		"move_speed": 9.1,
		"ai": {"spacing": Vector2(4.0, 8.0), "melee_drive": 0.70, "combo_cap": 3, "ult_range": 22.0,
			"q_speed": 31.0, "e_speed": 20.0, "e_range": Vector2(4.0, 18.0)},
		"skills": {
			"Q": {"name": "紫星连射", "cd": 2.3, "cost": 14, "ult": 12, "desc": "连续发射 5 颗紫蓝渐变发光四角星攻击"},
			"E": {"name": "超新星群", "cd": 8.5, "cost": 28, "ult": 18, "desc": "倾泻 7 颗蓝紫渐变四角星齐射"},
			"R": {"name": "四角星雨", "cd": 9.5, "cost": 28, "ult": 19, "desc": "召唤紫星自天幕砸向敌方区域"},
			"F": {"name": "多模态星穹", "cd": 16.0, "cost": 0, "ult_req": 100, "desc": "【领域】双星对称星图大阵：阵眼周期降下紫星精准打击，自身加速减CD！"},
		}
	},
}

const CHAR_ORDER := ["whale", "claude", "chatgpt", "gemini"]

func _ready() -> void:
	var cfg := load_settings_config()
	if cfg != null:
		load_haptics(cfg)
		load_camera_prefs(cfg)

# 首次启动允许新建，读取失败时禁止用空配置覆盖原文件。
func load_settings_config() -> ConfigFile:
	var cfg := ConfigFile.new()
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
	var cfg := load_settings_config()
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
	var v := clampi(view, CameraViewMode.THIRD_PERSON, CameraViewMode.FIRST_PERSON)
	var h := clampi(height_lvl, 0, 2)
	var d := clampi(dist_lvl, 0, 2)
	var s := clampf(sens, CAMERA_SENS_MIN, CAMERA_SENS_MAX) if is_finite(sens) else CAMERA_SENS_DEFAULT
	var changed := camera_view_mode != v or camera_height_level != h or camera_distance_level != d \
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
	var cfg := load_settings_config()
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
	var goal := 2 if bo == 3 else 1
	if goal != match_rounds_to_win:
		match_rounds_to_win = goal
		reset_round_scores()

func set_touch_control_mode(mode: int) -> void:
	touch_control_mode = clampi(mode, 0, 2) as TouchControlMode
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
func get_domain_radius(mode: Variant = -1) -> float:
	var m := domain_barrier_mode
	if mode is bool:
		m = DomainBarrierMode.CLOSED if bool(mode) else DomainBarrierMode.OPEN
	elif mode is int and int(mode) >= 0:
		m = int(mode)
	# 与联机配置一致，只有显式 OPEN 才使用开放半径。
	return DOMAIN_RADIUS_OPEN if m == DomainBarrierMode.OPEN else DOMAIN_RADIUS_CLOSED

func _ensure_slot_arrays() -> void:
	var count := DEFAULT_SLOT_CHARS.size()
	while slot_chars.size() < count:
		slot_chars.append(DEFAULT_SLOT_CHARS[slot_chars.size()])
	while slot_domain_barriers.size() < count:
		slot_domain_barriers.append(domain_barrier_mode)
	while slot_ai_difficulties.size() < count:
		slot_ai_difficulties.append(ai_difficulty)
	while _slot_barrier_custom.size() < count:
		_slot_barrier_custom.append(false)
	while _slot_diff_custom.size() < count:
		_slot_diff_custom.append(false)
	while _slot_char_custom.size() < count:
		_slot_char_custom.append(false)

func get_slot_domain_barrier(slot: int) -> int:
	if slot < 0 or slot >= DEFAULT_SLOT_CHARS.size():
		return domain_barrier_mode
	if slot >= slot_domain_barriers.size():
		return domain_barrier_mode
	return DomainBarrierMode.OPEN if slot_domain_barriers[slot] == DomainBarrierMode.OPEN else DomainBarrierMode.CLOSED

func set_slot_domain_barrier(slot: int, mode_val: int, custom: bool = true) -> void:
	if slot < 0 or slot >= DEFAULT_SLOT_CHARS.size():
		return
	_ensure_slot_arrays()
	slot_domain_barriers[slot] = DomainBarrierMode.OPEN if mode_val == DomainBarrierMode.OPEN else DomainBarrierMode.CLOSED
	_slot_barrier_custom[slot] = custom
	slot_config_changed.emit(slot)

func is_slot_barrier_customized(slot: int) -> bool:
	return slot >= 0 and slot < _slot_barrier_custom.size() and _slot_barrier_custom[slot]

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
	if slot < 0 or slot >= DEFAULT_SLOT_CHARS.size():
		return ai_difficulty
	if slot >= slot_ai_difficulties.size():
		return ai_difficulty
	return clampi(slot_ai_difficulties[slot], 0, AI_DIFFICULTY_MAX)

func set_slot_ai_difficulty(slot: int, diff: int, custom: bool = true) -> void:
	if slot < 0 or slot >= DEFAULT_SLOT_CHARS.size():
		return
	_ensure_slot_arrays()
	slot_ai_difficulties[slot] = clampi(diff, 0, AI_DIFFICULTY_MAX)
	_slot_diff_custom[slot] = custom
	slot_config_changed.emit(slot)

func is_slot_ai_difficulty_customized(slot: int) -> bool:
	return slot >= 0 and slot < _slot_diff_custom.size() and _slot_diff_custom[slot]

func get_ai_difficulty_name(diff: int) -> String:
	return AI_DIFF_NAMES[clampi(diff, 0, AI_DIFFICULTY_MAX)]

# 角色 / 舞台元数据安全读取：未知 id 返回默认结构，新增角色 / 舞台不崩溃。
func get_character_meta(id: String) -> Dictionary:
	if CHARACTERS.has(id):
		return CHARACTERS[id]
	# 展示自定义 ID 时保留名字和空资源占位，同时提供完整的战斗字段。
	var fallback := get_char(id).duplicate(true)
	fallback.merge({
		"id": id, "name": id, "short": id, "tag": "",
		"playstyle": "全能型", "showcase_color": Color.WHITE,
		"portrait_crop_uv": Rect2(), "spark_style": "steel",
		"model": "", "portrait": "",
	}, true)
	return fallback

func get_stage_meta(sid: String) -> Dictionary:
	if STAGE_META.has(sid):
		return STAGE_META[sid]
	return {"id": sid, "name": sid, "tag": "", "accent": Color.WHITE, "bgm_mood": "", "short_tag": ""}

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
	if slot < 0 or slot >= DEFAULT_SLOT_CHARS.size():
		return CHAR_ORDER[0]
	if slot < slot_chars.size() and CHARACTERS.has(slot_chars[slot]):
		return slot_chars[slot]
	return DEFAULT_SLOT_CHARS[slot]

func get_slot_char(slot: int) -> String:
	return _slot_char(slot)

func set_slot_char(slot: int, char_id: String, custom: bool = true) -> void:
	if slot < 0 or slot >= DEFAULT_SLOT_CHARS.size() or not CHARACTERS.has(char_id):
		return
	_ensure_slot_arrays()
	slot_chars[slot] = char_id
	_slot_char_custom[slot] = custom
	slot_config_changed.emit(slot)

func is_slot_char_customized(slot: int) -> bool:
	return slot >= 0 and slot < _slot_char_custom.size() and _slot_char_custom[slot]

func get_slot_config(slot: int) -> Dictionary:
	return {
		"slot": slot,
		"char_id": get_slot_char(slot),
		"ai_difficulty": get_slot_ai_difficulty(slot),
		"barrier_mode": get_slot_domain_barrier(slot),
		"is_char_custom": is_slot_char_customized(slot),
		"is_diff_custom": is_slot_ai_difficulty_customized(slot),
		"is_barrier_custom": is_slot_barrier_customized(slot),
	}

func reset_slot_customization(slot: int) -> void:
	if slot < 0 or slot >= DEFAULT_SLOT_CHARS.size():
		return
	_ensure_slot_arrays()
	_slot_barrier_custom[slot] = false
	_slot_diff_custom[slot] = false
	_slot_char_custom[slot] = false
	slot_domain_barriers[slot] = domain_barrier_mode
	slot_ai_difficulties[slot] = ai_difficulty
	slot_chars[slot] = DEFAULT_SLOT_CHARS[slot]
	slot_config_changed.emit(slot)

func reset_slot_customizations() -> void:
	_ensure_slot_arrays()
	_slot_barrier_custom.fill(false)
	_slot_diff_custom.fill(false)
	_slot_char_custom.fill(false)
	slot_domain_barriers.fill(domain_barrier_mode)
	slot_ai_difficulties.fill(ai_difficulty)
	slot_chars.assign(DEFAULT_SLOT_CHARS)
	slot_config_changed.emit(-1)

func sync_lan_peers(peers: Dictionary, local_peer_id: int) -> void:
	# 先按槽重建归属，再应用选角。重复归属由较小 peer_id 胜出，和字典迭代顺序无关。
	var local_choice := local_char_id
	var remote_choice := remote_char_id
	_slot_peers.fill(0)
	for id in peers:
		if not (id is int) or id <= 0 or id > 2147483647 or not (peers[id] is Dictionary):
			continue
		var entry: Dictionary = peers[id]
		var slot: Variant = entry.get("slot")
		if not (slot is int) or slot < 0 or slot >= _slot_peers.size():
			continue
		if _slot_peers[slot] == 0 or id < _slot_peers[slot]:
			_slot_peers[slot] = id
	if _slot_peers.count(0) == _slot_peers.size():
		_local_slot = 0
		_slot_peers[0] = 1
		local_char_id = local_choice
		remote_char_id = remote_choice
		return
	_local_slot = _slot_peers.find(local_peer_id) if local_peer_id > 0 else -1
	if _local_slot < 0:
		# 大厅快照可能尚未包含本机。暂存到空位，避免本地选角覆盖房主。
		_local_slot = maxi(0, _slot_peers.find(0))
		if _slot_peers[_local_slot] == 0:
			local_char_id = local_choice
	for slot in range(_slot_peers.size()):
		var id := _slot_peers[slot]
		if id > 0:
			var choice: Variant = peers[id].get("char")
			if choice is String:
				set_slot_char(slot, choice, false)

func get_match_roster() -> Array[Dictionary]:
	var roster: Array[Dictionary] = []
	for slot in range(get_expected_fighter_count()):
		# 双打固定 0、1 号位为一队，2、3 号位为另一队；其余模式各自为战。
		var team: int = slot
		if match_format == MatchFormat.TEAM_2V2:
			team = 0 if slot < 2 else 1
		roster.append({
			"slot": slot, "char_id": _slot_char(slot), "team": team,
			"peer_id": _slot_peers[slot], "is_ai": _slot_peers[slot] == 0,
			"barrier_mode": get_slot_domain_barrier(slot),
			"ai_difficulty": get_slot_ai_difficulty(slot),
		})
	return roster

func get_char(id: String) -> Dictionary:
	return CHARACTERS.get(id, CHARACTERS[CHAR_ORDER[0]])

func get_domain(id: String) -> Dictionary:
	var c := get_char(id)
	return c.get("domain", CHARACTERS[CHAR_ORDER[0]]["domain"])

func get_lan_ips() -> Array[String]:
	var ips := rank_lan_ips(IP.get_local_addresses())
	if ips.is_empty():
		ips.append("127.0.0.1")
	return ips

func rank_lan_ips(raw_ips: PackedStringArray) -> Array[String]:
	# Keep OS order within each tier. VirtualBox host-only is a last resort.
	var ranked: Array[String] = []
	var private_10: Array[String] = []
	var private_172: Array[String] = []
	var host_only: Array[String] = []
	for addr in raw_ips:
		var parts := addr.split(".")
		if not _valid_ipv4_parts(parts):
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

static func _valid_ipv4_parts(parts: PackedStringArray) -> bool:
	if parts.size() != 4:
		return false
	for part in parts:
		if part.is_empty() or part.length() > 3 or not part.is_valid_int():
			return false
		var value := int(part)
		# Require canonical decimal octets without signs or leading zeros.
		if value < 0 or value > 255 or str(value) != part:
			return false
	return true
