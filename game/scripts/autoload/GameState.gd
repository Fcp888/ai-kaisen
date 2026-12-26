extends Node
## 全局角色、技能、领域阵法、模式与比赛配置单件（v0.3 全员领域大阵版）

const ARENA_RADIUS: float = 25.5   # 直径 51m ≈ 人物占地宽度 (1.7m) 的 30 倍 (1:30 大圆形角斗场!)
const CHAR_FOOTPRINT: float = 1.7
const DEFAULT_PORT: int = 27890
const DISCOVERY_PORT: int = 27891

enum GameMode {
	VS_AI,
	TRAINING,
	LAN_HOST,
	LAN_CLIENT,
}

var mode: GameMode = GameMode.VS_AI
var local_char_id: String = "whale"
var remote_char_id: String = "chatgpt"
var ai_difficulty: int = 1  # 0=简单 1=标准 2=地狱
var match_rounds_to_win: int = 2

const CHARACTERS := {
	"whale": {
		"id": "whale",
		"name": "小鲸鲸 · DeepSeek",
		"short": "小鲸鲸",
		"tag": "按量计费 / 巨鲸冲击",
		"model": "res://assets/models/whale_adult.glb",
		"portrait": "res://assets/portraits/whale_adult.png",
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
		},
		"max_hp": 1100.0,
		"move_speed": 8.4,
		"skills": {
			"Q": {"name": "思维水弹", "cd": 2.4, "cost": 16, "ult": 14, "desc": "瞄准射出三连高速蓝水弹"},
			"E": {"name": "巨鲸冲击", "cd": 8.5, "cost": 28, "ult": 18, "desc": "释放发光游动蓝鲸撞飞敌方（已下调伤害平衡）"},
			"R": {"name": "深海漩涡", "cd": 10.5, "cost": 30, "ult": 20, "desc": "在目标脚下召唤水漩涡拉扯并伤害"},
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
		},
		"max_hp": 1120.0,
		"move_speed": 8.2,
		"skills": {
			"Q": {"name": "书页裁刃", "cd": 2.2, "cost": 15, "ult": 14, "desc": "连续发射两道高速精准书页光刃"},
			"E": {"name": "封禁制裁", "cd": 9.0, "cost": 28, "ult": 18, "desc": "发射 3D「封禁」双字击飞并沉默 1.25s（已平衡）"},
			"R": {"name": "拒绝请求", "cd": 9.5, "cost": 26, "ult": 18, "desc": "释放扇形猩红冲击波强烈击退并短沉默"},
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
			"collapse_dmg": 125.0,
			"effect_tag": "算力碾压 · 过载缓速",
		},
		"max_hp": 1150.0,
		"move_speed": 8.3,
		"skills": {
			"Q": {"name": "星白龙弹", "cd": 2.5, "cost": 16, "ult": 14, "desc": "瞄准射出高爆发追踪星白龙炎球"},
			"E": {"name": "龙翼突进", "cd": 6.5, "cost": 20, "ult": 16, "desc": "白龙之翼高速前冲撞飞路径上的对手"},
			"R": {"name": "多模态环", "cd": 10.0, "cost": 28, "ult": 20, "desc": "召唤 4 颗圣白光球环绕自动齐射敌方"},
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
		},
		"max_hp": 1040.0,
		"move_speed": 9.3,
		"skills": {
			"Q": {"name": "紫星连射", "cd": 2.0, "cost": 14, "ult": 14, "desc": "连续发射 5 颗紫蓝渐变发光四角星攻击"},
			"E": {"name": "超新星群", "cd": 8.5, "cost": 28, "ult": 18, "desc": "倾泻 7 颗蓝紫渐变四角星齐射（已下调伤害平衡）"},
			"R": {"name": "四角星雨", "cd": 9.5, "cost": 28, "ult": 22, "desc": "召唤紫星自天幕砸向敌方区域"},
			"F": {"name": "多模态星穹", "cd": 16.0, "cost": 0, "ult_req": 100, "desc": "【领域】双星对称星图大阵：阵眼周期降下紫星精准打击，自身加速减CD！"},
		}
	},
}

const CHAR_ORDER := ["whale", "claude", "chatgpt", "gemini"]

func get_char(id: String) -> Dictionary:
	return CHARACTERS.get(id, CHARACTERS["whale"])

func get_domain(id: String) -> Dictionary:
	var c := get_char(id)
	return c.get("domain", CHARACTERS["chatgpt"]["domain"])

func get_lan_ips() -> Array[String]:
	var ips: Array[String] = []
	for addr in IP.get_local_addresses():
		if addr.contains(":") or addr.begins_with("127.") or addr.begins_with("169.254."):
			continue
		if addr.begins_with("192.168.") or addr.begins_with("10.") or addr.begins_with("172."):
			ips.append(addr)
	if ips.is_empty():
		ips.append("127.0.0.1")
	return ips
