extends RefCounted
## 角色、领域阵法与舞台元数据目录（静态配置与安全查询真源）。

const STAGE_META: Dictionary = {
	"star_temple": {"id": "star_temple", "name": "星海神殿", "tag": "经典升级", "accent": Color(0.42, 0.78, 1.0), "bgm_mood": "星海回响", "short_tag": "星晶掩体 · 星轨弹跳阵"},
	"sky_islands": {"id": "sky_islands", "name": "浮空仙岛", "tag": "凌霄栈道", "accent": Color(0.32, 0.94, 0.74), "bgm_mood": "云海仙笛", "short_tag": "高空浮桥 · 4风柱"},
	"cyber_tower": {"id": "cyber_tower", "name": "霓虹算力塔", "tag": "机房天台", "accent": Color(0.76, 0.42, 1.0), "bgm_mood": "算力脉冲", "short_tag": "散热核心爆炸 · 重力跃迁台"},
	"frost_citadel": {"id": "frost_citadel", "name": "玄冰剑阁", "tag": "寒峰剑阵", "accent": Color(0.54, 0.88, 1.0), "bgm_mood": "寒阁霜鸣", "short_tag": "双层冰桥 · 寒风跃迁阵"},
	"bamboo_valley": {"id": "bamboo_valley", "name": "青竹林谷", "tag": "苍翠竹海 · 苔石古灯", "accent": Color(0.38, 0.88, 0.52), "bgm_mood": "青竹晚风", "short_tag": "竹谷栈桥 · 5座攀爬高台"},
}

const CHAR_ORDER: Array = ["whale", "claude", "chatgpt", "gemini"]

const CHARACTERS: Dictionary = {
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


static func get_char(id: String) -> Dictionary:
	return CHARACTERS.get(id, CHARACTERS[CHAR_ORDER[0]])


static func get_domain(id: String) -> Dictionary:
	var c: Dictionary = get_char(id)
	return c.get("domain", CHARACTERS[CHAR_ORDER[0]]["domain"])


# 角色 / 舞台元数据安全读取：未知 id 返回默认结构，新增角色 / 舞台不崩溃。
static func get_character_meta(id: String) -> Dictionary:
	if CHARACTERS.has(id):
		return CHARACTERS[id]
	# 展示自定义 ID 时保留名字和空资源占位，同时提供完整的战斗字段。
	var fallback: Dictionary = get_char(id).duplicate(true)
	fallback.merge({
		"id": id, "name": id, "short": id, "tag": "",
		"playstyle": "全能型", "showcase_color": Color.WHITE,
		"portrait_crop_uv": Rect2(), "spark_style": "steel",
		"model": "", "portrait": "",
	}, true)
	return fallback


static func get_stage_meta(sid: String) -> Dictionary:
	if STAGE_META.has(sid):
		return STAGE_META[sid]
	return {"id": sid, "name": sid, "tag": "", "accent": Color.WHITE, "bgm_mood": "", "short_tag": ""}
