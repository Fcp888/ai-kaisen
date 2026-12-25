extends Node
## 全局角色、技能、模式、比赛配置单件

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
		"tag": "深海巨鲸 / 深度思考",
		"model": "res://assets/models/whale_adult.glb",
		"portrait": "res://assets/portraits/whale_adult.jpg",
		"color": Color(0.18, 0.72, 1.0),
		"accent": Color(0.55, 0.94, 1.0),
		"max_hp": 1100.0,
		"move_speed": 8.4,
		"skills": {
			"Q": {"name": "思维水弹", "cd": 2.4, "cost": 16, "ult": 14, "desc": "瞄准射出三连高速蓝水弹"},
			"E": {"name": "深度思考", "cd": 8.0, "cost": 22, "ult": 18, "desc": "R1 蓄力 4.5s 内下一次技能伤害 ×1.65 并回蓝"},
			"R": {"name": "深海漩涡", "cd": 10.5, "cost": 30, "ult": 20, "desc": "在目标脚下召唤水漩涡拉扯并持续伤害"},
			"F": {"name": "巨鲸冲击", "cd": 14.0, "cost": 0, "ult_req": 100, "desc": "【大招】释放 2.8 倍人物大的发光蓝鲸瞄准撞飞敌方！"},
		}
	},
	"claude": {
		"id": "claude",
		"name": "Claude · 克劳德",
		"short": "Claude",
		"tag": "红钢封禁 / 宪法护盾",
		"model": "res://assets/models/claude_adult.glb",
		"portrait": "res://assets/portraits/claude_adult.jpg",
		"color": Color(0.96, 0.42, 0.30),
		"accent": Color(1.0, 0.16, 0.22),
		"max_hp": 1120.0,
		"move_speed": 8.2,
		"skills": {
			"Q": {"name": "书页裁刃", "cd": 2.2, "cost": 15, "ult": 14, "desc": "连续发射两道高速精准书页光刃"},
			"E": {"name": "宪法护盾", "cd": 9.0, "cost": 24, "ult": 16, "desc": "展开 3.2s 金红护盾减伤 75% 并震开近身敌"},
			"R": {"name": "拒绝请求", "cd": 9.5, "cost": 26, "ult": 18, "desc": "释放扇形猩红冲击波强烈击退并破防"},
			"F": {"name": "封禁制裁", "cd": 14.0, "cost": 0, "ult_req": 100, "desc": "【大招】释放与巨鲸同大的 3D「封禁」大字，命中沉默 3s！"},
		}
	},
	"chatgpt": {
		"id": "chatgpt",
		"name": "ChatGPT · 白龙娘",
		"short": "白龙娘",
		"tag": "算力碾压 / 领域展开",
		"model": "res://assets/models/chatgpt_adult.glb",
		"portrait": "res://assets/portraits/chatgpt_adult.jpg",
		"color": Color(0.86, 0.92, 1.0),
		"accent": Color(0.55, 0.85, 1.0),
		"max_hp": 1150.0,
		"move_speed": 8.3,
		"skills": {
			"Q": {"name": "星白龙弹", "cd": 2.5, "cost": 16, "ult": 14, "desc": "瞄准射出高爆发追踪星白龙炎球"},
			"E": {"name": "龙翼突进", "cd": 6.5, "cost": 20, "ult": 16, "desc": "白龙之翼高速前冲撞飞路径上的对手"},
			"R": {"name": "多模态环", "cd": 10.0, "cost": 28, "ult": 20, "desc": "召唤 4 颗圣白光球环绕自动齐射敌方"},
			"F": {"name": "算力碾压", "cd": 16.0, "cost": 0, "ult_req": 100, "desc": "【大招】无量空处式黑洞星空领域！减速晕眩+持续伤害+白洞爆裂"},
		}
	},
	"gemini": {
		"id": "gemini",
		"name": "Gemini · 双子星",
		"short": "Gemini",
		"tag": "紫星连射 / 星轨瞬移",
		"model": "res://assets/models/gemini.glb",
		"portrait": "res://assets/portraits/gemini.jpg",
		"color": Color(0.60, 0.42, 1.0),
		"accent": Color(0.86, 0.50, 1.0),
		"max_hp": 1040.0,
		"move_speed": 9.3,
		"skills": {
			"Q": {"name": "紫星连射", "cd": 2.0, "cost": 14, "ult": 14, "desc": "连续发射 5 颗紫蓝渐变发光四角星攻击"},
			"E": {"name": "星轨瞬移", "cd": 5.8, "cost": 18, "ult": 16, "desc": "化作紫光瞬移至目标侧方并留下爆裂残影"},
			"R": {"name": "四角星雨", "cd": 9.5, "cost": 28, "ult": 22, "desc": "召唤大批紫色四角星自天幕砸向敌方区域"},
			"F": {"name": "超新星群", "cd": 14.0, "cost": 0, "ult_req": 100, "desc": "【大招】倾泻 18 颗巨大紫蓝渐变四角星风暴并引爆新星！"},
		}
	},
}

const CHAR_ORDER := ["whale", "claude", "chatgpt", "gemini"]

func get_char(id: String) -> Dictionary:
	return CHARACTERS.get(id, CHARACTERS["whale"])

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
