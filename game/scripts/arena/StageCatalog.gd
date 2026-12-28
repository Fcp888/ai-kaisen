extends RefCounted
class_name StageCatalog
## 多场地立体战斗配置真源：5 张差异化交互舞台（每张含 4 人出生点、高台、索桥、攀岩面、弹跳风柱与可破坏掩体）

const STAGE_ORDER: Array[String] = ["star_temple", "sky_islands", "cyber_tower", "frost_citadel", "bamboo_valley"]

static func get_all_ids() -> Array[String]:
	return STAGE_ORDER.duplicate()

## 旧存档、空值和未知类型统一回退星海神殿，每次构造独立配置。
static func get_stage(stage_id: Variant = null) -> Dictionary:
	if typeof(stage_id) not in [TYPE_STRING, TYPE_STRING_NAME]:
		return _star_temple()
	match String(stage_id):
		"sky_islands":
			return _sky_islands()
		"cyber_tower":
			return _cyber_tower()
		"frost_citadel":
			return _frost_citadel()
		"bamboo_valley":
			return _bamboo_valley()
		_:
			return _star_temple()

static func _star_temple() -> Dictionary:
	return {
		"id": "star_temple",
		"name": "星海神殿",
		"tag": "经典升级 · 晶柱看台",
		"desc": "1:30 大圆形角斗场 + 4 座可破坏星晶掩体柱 + 4 座外圈攀爬看台 + 2 座星轨弹跳阵",
		"arena_radius": 25.5,
		"accent": Color(0.42, 0.78, 1.0),
		"sky_top": Color(0.032, 0.050, 0.165),
		"sky_horizon": Color(0.32, 0.16, 0.36),
		"sun_color": Color(1.0, 0.82, 0.60),
		"floor_base": Color(0.09, 0.11, 0.19),
		"floor_accent": Color(0.28, 0.62, 1.0),
		"spawns": [
			Vector3(-6.8, 0.15, 0.0),
			Vector3(6.8, 0.15, 0.0),
			Vector3(0.0, 0.15, -7.8),
			Vector3(0.0, 0.15, 7.8),
		],
		"platforms": [
			{"pos": Vector3(0.0, 1.3, -18.5), "size": Vector3(9.5, 2.6, 5.4), "climbable": true, "theme": "marble"},
			{"pos": Vector3(0.0, 1.3, 18.5), "size": Vector3(9.5, 2.6, 5.4), "climbable": true, "theme": "marble"},
			{"pos": Vector3(-18.5, 1.3, 0.0), "size": Vector3(5.4, 2.6, 9.5), "climbable": true, "theme": "marble"},
			{"pos": Vector3(18.5, 1.3, 0.0), "size": Vector3(5.4, 2.6, 9.5), "climbable": true, "theme": "marble"},
		],
		"bridges": [],
		"jump_pads": [
			{"pos": Vector3(-12.5, 0.05, -12.5), "radius": 1.65, "launch_velocity": 16.0, "color": Color(0.32, 0.86, 1.0)},
			{"pos": Vector3(12.5, 0.05, 12.5), "radius": 1.65, "launch_velocity": 16.0, "color": Color(0.32, 0.86, 1.0)},
		],
		"destructibles": [
			{"pos": Vector3(-9.5, 0.0, -9.5), "radius": 1.05, "height": 3.8, "hp": 110.0, "kind": "crystal_pillar", "drop_kind": "mp"},
			{"pos": Vector3(9.5, 0.0, -9.5), "radius": 1.05, "height": 3.8, "hp": 110.0, "kind": "crystal_pillar", "drop_kind": "ult"},
			{"pos": Vector3(-9.5, 0.0, 9.5), "radius": 1.05, "height": 3.8, "hp": 110.0, "kind": "crystal_pillar", "drop_kind": "hp"},
			{"pos": Vector3(9.5, 0.0, 9.5), "radius": 1.05, "height": 3.8, "hp": 110.0, "kind": "crystal_pillar", "drop_kind": "mp"},
		],
	}

static func _sky_islands() -> Dictionary:
	return {
		"id": "sky_islands",
		"name": "浮空仙岛",
		"tag": "凌霄栈道 · 立体攀岩",
		"desc": "多层悬空仙岛 + 4 座带符文攀岩高台 + 跨岛玉石栈桥 + 4 座上升灵气风柱",
		"arena_radius": 28.0,
		"accent": Color(0.32, 0.94, 0.74),
		"sky_top": Color(0.03, 0.11, 0.18),
		"sky_horizon": Color(0.22, 0.42, 0.46),
		"sun_color": Color(0.95, 0.96, 0.82),
		"floor_base": Color(0.10, 0.17, 0.19),
		"floor_accent": Color(0.24, 0.88, 0.68),
		"spawns": [
			Vector3(-7.0, 0.15, -2.0),
			Vector3(7.0, 0.15, 2.0),
			Vector3(-14.8, 3.35, 0.0),
			Vector3(14.8, 4.15, 0.0),
		],
		"platforms": [
			{"pos": Vector3(-14.8, 1.6, 0.0), "size": Vector3(9.0, 3.2, 9.2), "climbable": true, "theme": "jade"},
			{"pos": Vector3(14.8, 2.0, 0.0), "size": Vector3(9.2, 4.0, 9.2), "climbable": true, "theme": "jade"},
			{"pos": Vector3(0.0, 2.4, -15.4), "size": Vector3(11.0, 4.8, 8.6), "climbable": true, "theme": "jade"},
			{"pos": Vector3(0.0, 3.0, 15.6), "size": Vector3(10.6, 6.0, 8.4), "climbable": true, "theme": "jade"},
			{"pos": Vector3(-10.5, 2.1, -10.5), "size": Vector3(3.4, 4.2, 3.4), "climbable": true, "theme": "jade"},
			{"pos": Vector3(10.5, 2.1, 10.5), "size": Vector3(3.4, 4.2, 3.4), "climbable": true, "theme": "jade"},
		],
		"bridges": [
			{"from": Vector3(-6.8, 0.1, 0.0), "to": Vector3(-10.5, 3.1, 0.0), "width": 3.0, "theme": "jade"},
			{"from": Vector3(6.8, 0.1, 0.0), "to": Vector3(10.4, 3.9, 0.0), "width": 3.0, "theme": "jade"},
		],
		"jump_pads": [
			{"pos": Vector3(-8.2, 0.05, 8.2), "radius": 1.75, "launch_velocity": 17.5, "color": Color(0.32, 0.96, 0.72)},
			{"pos": Vector3(8.2, 0.05, -8.2), "radius": 1.75, "launch_velocity": 17.5, "color": Color(0.32, 0.96, 0.72)},
			{"pos": Vector3(0.0, 0.05, -9.2), "radius": 1.75, "launch_velocity": 17.8, "color": Color(0.45, 0.98, 0.80)},
			{"pos": Vector3(0.0, 0.05, 9.2), "radius": 1.75, "launch_velocity": 18.8, "color": Color(0.45, 0.98, 0.80)},
		],
		"destructibles": [
			{"pos": Vector3(-5.2, 0.0, -5.8), "radius": 1.0, "height": 3.4, "hp": 100.0, "kind": "crystal_pillar", "drop_kind": "hp"},
			{"pos": Vector3(5.2, 0.0, 5.8), "radius": 1.0, "height": 3.4, "hp": 100.0, "kind": "crystal_pillar", "drop_kind": "mp"},
			{"pos": Vector3(0.0, 4.8, -15.4), "radius": 0.95, "height": 3.0, "hp": 90.0, "kind": "crystal_pillar", "drop_kind": "ult"},
			{"pos": Vector3(0.0, 6.0, 15.6), "radius": 0.95, "height": 3.0, "hp": 90.0, "kind": "crystal_pillar", "drop_kind": "ult"},
		],
	}

static func _cyber_tower() -> Dictionary:
	return {
		"id": "cyber_tower",
		"name": "霓虹算力塔",
		"tag": "机房天台 · 爆裂核心",
		"desc": "双层机房天台 + 可攀爬散热墙 + 4 座击碎爆炸散热核心 + 3 座重力跃迁台",
		"arena_radius": 26.5,
		"accent": Color(0.76, 0.42, 1.0),
		"sky_top": Color(0.025, 0.025, 0.085),
		"sky_horizon": Color(0.16, 0.08, 0.28),
		"sun_color": Color(0.68, 0.84, 1.0),
		"floor_base": Color(0.06, 0.075, 0.12),
		"floor_accent": Color(0.68, 0.34, 1.0),
		"spawns": [
			Vector3(-7.4, 0.15, -3.0),
			Vector3(7.4, 0.15, 3.0),
			Vector3(-12.5, 2.75, -11.5),
			Vector3(12.5, 2.75, 11.5),
		],
		"platforms": [
			{"pos": Vector3(-12.5, 1.3, -11.5), "size": Vector3(8.5, 2.6, 8.2), "climbable": true, "theme": "cyber"},
			{"pos": Vector3(12.5, 1.3, 11.5), "size": Vector3(8.5, 2.6, 8.2), "climbable": true, "theme": "cyber"},
			{"pos": Vector3(13.5, 2.5, -10.5), "size": Vector3(7.6, 5.0, 6.2), "climbable": true, "theme": "cyber"},
			{"pos": Vector3(-13.5, 2.5, 10.5), "size": Vector3(7.6, 5.0, 6.2), "climbable": true, "theme": "cyber"},
			{"pos": Vector3(0.0, 1.4, -18.0), "size": Vector3(12.0, 2.8, 4.4), "climbable": true, "theme": "cyber"},
		],
		"bridges": [
			{"from": Vector3(-6.0, 0.1, -6.0), "to": Vector3(-9.5, 2.5, -8.5), "width": 2.8, "theme": "cyber"},
			{"from": Vector3(6.0, 0.1, 6.0), "to": Vector3(9.5, 2.5, 8.5), "width": 2.8, "theme": "cyber"},
		],
		"jump_pads": [
			{"pos": Vector3(7.2, 0.05, -7.2), "radius": 1.65, "launch_velocity": 17.2, "color": Color(0.76, 0.42, 1.0)},
			{"pos": Vector3(-7.2, 0.05, 7.2), "radius": 1.65, "launch_velocity": 17.2, "color": Color(0.76, 0.42, 1.0)},
			# z=13.6：与 (0,0,10.5) 散热核保持 3.1m 间距（>1.65+1.05），避免风柱盘面嵌入晶柱底座。
			{"pos": Vector3(0.0, 0.05, 13.6), "radius": 1.65, "launch_velocity": 16.0, "color": Color(0.28, 0.88, 1.0)},
		],
		"destructibles": [
			{"pos": Vector3(-4.5, 0.0, 4.5), "radius": 1.05, "height": 2.9, "hp": 115.0, "kind": "cooling_core", "drop_kind": "ult"},
			{"pos": Vector3(4.5, 0.0, -4.5), "radius": 1.05, "height": 2.9, "hp": 115.0, "kind": "cooling_core", "drop_kind": "ult"},
			{"pos": Vector3(0.0, 0.0, -10.5), "radius": 1.05, "height": 2.9, "hp": 100.0, "kind": "cooling_core", "drop_kind": "mp"},
			{"pos": Vector3(0.0, 0.0, 10.5), "radius": 1.05, "height": 2.9, "hp": 100.0, "kind": "cooling_core", "drop_kind": "hp"},
		],
	}

static func _frost_citadel() -> Dictionary:
	return {
		"id": "frost_citadel",
		"name": "玄冰剑阁",
		"tag": "寒峰剑阵 · 冰晶高台",
		"desc": "霜雪悬崖剑阁 + 冰晶攀爬石柱 + 双层寒玉剑桥 + 4 座破冰灵晶 + 3 座寒风跃迁阵",
		"arena_radius": 27.0,
		"accent": Color(0.54, 0.88, 1.0),
		"sky_top": Color(0.05, 0.14, 0.28),
		"sky_horizon": Color(0.56, 0.78, 0.92),
		"sun_color": Color(0.88, 0.96, 1.0),
		"floor_base": Color(0.11, 0.17, 0.24),
		"floor_accent": Color(0.50, 0.88, 1.0),
		"spawns": [
			Vector3(-7.5, 0.15, -7.5),
			Vector3(7.5, 0.15, 7.5),
			Vector3(7.5, 0.15, -7.5),
			Vector3(-7.5, 0.15, 7.5),
		],
		"platforms": [
			{"pos": Vector3(0.0, 2.3, 0.0), "size": Vector3(12.0, 4.6, 6.0), "climbable": true, "theme": "frost"},
			{"pos": Vector3(-17.0, 1.2, 0.0), "size": Vector3(6.0, 2.4, 8.0), "climbable": true, "theme": "frost"},
			{"pos": Vector3(17.0, 1.2, 0.0), "size": Vector3(6.0, 2.4, 8.0), "climbable": true, "theme": "frost"},
			{"pos": Vector3(0.0, 1.7, -17.0), "size": Vector3(9.0, 3.4, 6.0), "climbable": true, "theme": "frost"},
			{"pos": Vector3(0.0, 1.7, 17.0), "size": Vector3(9.0, 3.4, 6.0), "climbable": true, "theme": "frost"},
		],
		"bridges": [
			{"from": Vector3(-14.1, 2.2, 0.0), "to": Vector3(-5.9, 4.44, 0.0), "width": 3.2, "theme": "frost"},
			{"from": Vector3(14.1, 2.2, 0.0), "to": Vector3(5.9, 4.44, 0.0), "width": 3.2, "theme": "frost"},
		],
		"jump_pads": [
			{"pos": Vector3(0.0, 0.05, -9.0), "radius": 1.7, "launch_velocity": 18.5, "color": Color(0.45, 0.90, 1.0)},
			{"pos": Vector3(0.0, 0.05, 9.0), "radius": 1.7, "launch_velocity": 18.5, "color": Color(0.45, 0.90, 1.0)},
			{"pos": Vector3(0.0, 4.65, 0.0), "radius": 1.4, "launch_velocity": 16.0, "color": Color(0.78, 0.96, 1.0)},
		],
		"destructibles": [
			{"pos": Vector3(-12.0, 0.0, -10.0), "radius": 1.0, "height": 3.6, "hp": 105.0, "kind": "crystal_pillar", "drop_kind": "ult"},
			{"pos": Vector3(12.0, 0.0, 10.0), "radius": 1.0, "height": 3.6, "hp": 105.0, "kind": "crystal_pillar", "drop_kind": "ult"},
			{"pos": Vector3(12.0, 0.0, -10.0), "radius": 1.0, "height": 3.6, "hp": 105.0, "kind": "crystal_pillar", "drop_kind": "hp"},
			{"pos": Vector3(-12.0, 0.0, 10.0), "radius": 1.0, "height": 3.6, "hp": 105.0, "kind": "crystal_pillar", "drop_kind": "mp"},
		],
	}

static func _bamboo_valley() -> Dictionary:
	return {
		"id": "bamboo_valley",
		"name": "青竹林谷",
		"tag": "苍翠竹海 · 苔石古灯",
		"accent": Color(0.38, 0.88, 0.52),
		"desc": "多层青竹谷台 + 5 座可攀爬苔石高台 + 2 座木质栈桥 + 4 座破灵竹晶 + 3 座灵风阵",
		"arena_radius": 27.5,
		"sky_top": Color(0.035, 0.09, 0.16),
		"sky_horizon": Color(0.86, 0.68, 0.36),
		"sun_color": Color(0.96, 0.82, 0.56),
		"floor_base": Color(0.075, 0.105, 0.08),
		"floor_accent": Color(0.85, 0.63, 0.28),
		"spawns": [
			Vector3(-8, 0.15, -8), Vector3(8, 0.15, 8),
			Vector3(8, 0.15, -8), Vector3(-8, 0.15, 8),
		],
		"platforms": [
			{"pos": Vector3(0, 1.1, 0), "size": Vector3(8, 2.2, 8), "climbable": true, "theme": "bamboo"},
			{"pos": Vector3(-16, 1.7, 0), "size": Vector3(7, 3.4, 9), "climbable": true, "theme": "bamboo"},
			{"pos": Vector3(16, 1.7, 0), "size": Vector3(7, 3.4, 9), "climbable": true, "theme": "bamboo"},
			{"pos": Vector3(0, 2.3, -18), "size": Vector3(10, 4.6, 6), "climbable": true, "theme": "bamboo"},
			{"pos": Vector3(0, 2.3, 18), "size": Vector3(10, 4.6, 6), "climbable": true, "theme": "bamboo"},
		],
		"bridges": [
			{"from": Vector3(-3.95, 2.02, 0), "to": Vector3(-12.55, 3.22, 0), "width": 3.2, "theme": "bamboo"},
			{"from": Vector3(3.95, 2.02, 0), "to": Vector3(12.55, 3.22, 0), "width": 3.2, "theme": "bamboo"},
		],
		"jump_pads": [
			{"pos": Vector3(0, 0.05, -10), "radius": 1.75, "launch_velocity": 18.5, "color": Color(0.28, 0.92, 0.54)},
			{"pos": Vector3(0, 0.05, 10), "radius": 1.75, "launch_velocity": 18.5, "color": Color(0.28, 0.92, 0.54)},
			{"pos": Vector3(0, 2.25, 0), "radius": 1.4, "launch_velocity": 16.0, "color": Color(0.56, 0.96, 0.68)},
		],
		"destructibles": [
			{"pos": Vector3(-13, 0, -11), "radius": 1.0, "height": 3.5, "hp": 105.0, "kind": "crystal_pillar", "drop_kind": "hp"},
			{"pos": Vector3(13, 0, 11), "radius": 1.0, "height": 3.5, "hp": 105.0, "kind": "crystal_pillar", "drop_kind": "hp"},
			{"pos": Vector3(13, 0, -11), "radius": 1.0, "height": 3.5, "hp": 105.0, "kind": "crystal_pillar", "drop_kind": "mp"},
			{"pos": Vector3(-13, 0, 11), "radius": 1.0, "height": 3.5, "hp": 105.0, "kind": "crystal_pillar", "drop_kind": "mp"},
		],
	}
