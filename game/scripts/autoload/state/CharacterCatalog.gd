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
		"tag": "挂单控场 / 深海计费结算",
		"model": "res://assets/models/whale_adult.glb",
		"portrait": "res://assets/portraits/whale_adult.png",
		"playstyle": "深海控场 · 挂单拉扯结算",
		"showcase_color": Color("#38B6FF"),
		"portrait_crop_uv": Rect2(43.0/900.0, 60.0/1100.0, 720.0/900.0, 232.0/1100.0),
		"spark_style": "water",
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
			"effect_tag": "按量计费 · 挂单动即扣血蓝",
			"cutin_rule": "敌方移动出招实时挂单扣血蓝 · 自身回蓝加速",
			"cutin_accents": [Color("#37cce1"), Color("#e6ba56")],
		},
		"max_hp": 1020.0,
		"move_speed": 8.4,
		"ai": {"spacing": Vector2(8.5, 14.0), "melee_drive": 0.30, "combo_cap": 3, "ult_range": 21.0,
			"q_speed": 29.0, "e_speed": 23.0, "e_range": Vector2(4.0, 22.0)},
		"skills": {
			"Q": {"name": "思维水弹", "cd": 2.4, "cost": 16, "ult": 15, "desc": "瞄准射出三连高速深海水箭，远程挂单压制走位"},
			"E": {"name": "巨鲸冲击", "cd": 8.4, "cost": 28, "ult": 18, "desc": "召唤发光游动巨鲸突进撞飞敌方，强控拉开身位"},
			"R": {"name": "深海漩涡", "cd": 9.4, "cost": 27, "ult": 18, "desc": "在目标脚下召唤深海漩涡聚拢拉扯，引爆计费印记回蓝并追加真伤"},
			"F": {"name": "按量计费", "cd": 16.0, "cost": 0, "ult_req": 100, "desc": "【领域】展开算盘刻度大阵：对手移动/出招实时挂单扣血扣蓝，自身回蓝增伤并动态结算！"},
		}
	},
	"claude": {
		"id": "claude",
		"name": "Claude · 克劳德",
		"short": "Claude",
		"tag": "破招审判 / 扇形消弹封禁",
		"model": "res://assets/models/claude_adult.glb",
		"portrait": "res://assets/portraits/claude_adult.png",
		"playstyle": "破招审判 · 扇形消弹封禁",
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
			"effect_tag": "合规审查 · 禁连发违规惩戒",
			"cutin_rule": "赤金律令封禁连招与违规出招 · 破招审判压制",
			"cutin_accents": [Color("#df374c"), Color("#e8b352")],
		},
		"max_hp": 1085.0,
		"move_speed": 8.45,
		"ai": {"spacing": Vector2(5.0, 8.2), "melee_drive": 0.45, "combo_cap": 3, "ult_range": 16.0,
			"q_speed": 32.0, "e_speed": 24.5, "e_range": Vector2(4.0, 16.0), "r_radius": 9.5},
		"skills": {
			"Q": {"name": "书页裁刃", "cd": 2.2, "cost": 15, "ult": 15, "desc": "连续斩出两道高速交叉书页光刃，中距精准压制"},
			"E": {"name": "封禁制裁", "cd": 8.8, "cost": 28, "ult": 19, "desc": "发射 3D「封禁」双字印章击飞并沉默 1.28s，打断出招触发破招红利"},
			"R": {"name": "拒绝请求", "cd": 9.3, "cost": 26, "ult": 19, "desc": "向前释放扇形猩红冲击波，消除敌方弹道并强退短沉默，命中沉默或出招中目标触发审判破招"},
			"F": {"name": "合规审查", "cd": 16.0, "cost": 0, "ult_req": 100, "desc": "【领域】展开赤金律令印阵：缓对手CD、禁连发同技并惩戒违规出招，自身减伤！"},
		}
	},
	"chatgpt": {
		"id": "chatgpt",
		"name": "ChatGPT · 白龙娘",
		"short": "白龙娘",
		"tag": "高韧压迫 / 龙翼圣白爆发",
		"model": "res://assets/models/chatgpt_adult.glb",
		"portrait": "res://assets/portraits/chatgpt_adult.png",
		"playstyle": "高韧压迫 · 龙翼圣白爆发",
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
			"effect_tag": "算力碾压 · 重力牵引白洞爆",
			"cutin_rule": "八芒星轨过载牵引压迫 · 终结圣白白洞爆裂",
			"cutin_accents": [Color("#36cd95"), Color("#52d8e3")],
		},
		"max_hp": 1170.0,
		"move_speed": 8.55,
		"ai": {"spacing": Vector2(3.4, 7.0), "melee_drive": 0.85, "combo_cap": 4, "ult_range": 22.0,
			"q_speed": 28.0, "e_range": Vector2(3.6, 6.8)},
		"skills": {
			"Q": {"name": "星白龙弹", "cd": 2.25, "cost": 16, "ult": 16, "desc": "瞄准射出高爆发追踪星白龙炎，龙翼充盈时强化提速并在命中处扩爆"},
			"E": {"name": "龙翼突进", "cd": 6.5, "cost": 20, "ult": 15, "mobility_only": true, "desc": "展开龙翼低空突进贴脸，短暂无敌并赋予龙翼充盈强化下一发 Q，不造成伤害或击飞"},
			"R": {"name": "多模态环", "cd": 9.5, "cost": 28, "ult": 19, "desc": "召唤 4 枚圣白星棱环绕，持续自动追踪点射敌方形成火力压制"},
			"F": {"name": "算力碾压", "cd": 16.0, "cost": 0, "ult_req": 100, "desc": "【领域】八芒星轨大阵：算力过载重力牵引并持续掉血，收束圣白白洞爆裂！"},
		}
	},
	"gemini": {
		"id": "gemini",
		"name": "Gemini · 双子星",
		"short": "Gemini",
		"tag": "疾速游侠 / 双星折射引爆",
		"model": "res://assets/models/gemini.glb",
		"portrait": "res://assets/portraits/gemini.png",
		"playstyle": "疾速游侠 · 双星折射引爆",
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
			"effect_tag": "多模态星穹 · 双星同步落击",
			"cutin_rule": "双星折射矩阵同步闪现落击 · 极速减冷连携",
			"cutin_accents": [Color("#9862ed"), Color("#c6caff")],
		},
		"max_hp": 1060.0,
		"move_speed": 9.25,
		"ai": {"spacing": Vector2(4.0, 8.0), "melee_drive": 0.70, "combo_cap": 3, "ult_range": 22.0,
			"q_speed": 31.0, "e_speed": 20.0, "e_range": Vector2(4.0, 18.0)},
		"skills": {
			"Q": {"name": "紫星连射", "cd": 2.3, "cost": 13, "ult": 16, "desc": "连续发射 5 颗紫蓝四角星棱，折射追击并叠加星印"},
			"E": {"name": "超新星群", "cd": 7.9, "cost": 28, "ult": 21, "desc": "扇形倾泻 7 颗超新星齐射，连携叠加并引爆折射星印触发疾速"},
			"R": {"name": "四角星雨", "cd": 8.8, "cost": 28, "ult": 22, "desc": "召唤聚焦紫星雨自天幕倾落，封锁敌方走位区域"},
			"F": {"name": "多模态星穹", "cd": 16.0, "cost": 0, "ult_req": 100, "desc": "【领域】双星对称星图大阵：阵眼同步闪现降下紫星精准打击，自身加速减CD！"},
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
