extends RefCounted
## 数值与三个着色器的 u_stage_mode 保持一致。对外的字符串 ID 见 CombatIds。

const STAR_TEMPLE := 0
const SKY_ISLANDS := 1
const CYBER_TOWER := 2
const FROST_CITADEL := 3
const BAMBOO_VALLEY := 4


# 建场和领域过渡共用同一组日照、雾密度基准。
static func sun_energy(mode: int) -> float:
	match mode:
		SKY_ISLANDS:
			return 1.32
		CYBER_TOWER:
			return 1.28
		FROST_CITADEL:
			return 1.25
		_:
			return 1.45


static func fog_density(mode: int) -> float:
	match mode:
		SKY_ISLANDS:
			return 0.0025
		CYBER_TOWER:
			return 0.0040
		FROST_CITADEL:
			return 0.0032
		BAMBOO_VALLEY:
			return 0.0024
		_:
			return 0.0036


# 攀爬面、落点和距离主刻度共用辅色；亮度留给角色和命中特效。
static func inlay_color(mode: int) -> Color:
	match mode:
		SKY_ISLANDS:
			return Color(0.95, 0.83, 0.53)
		CYBER_TOWER:
			return Color(0.30, 0.87, 0.96)
		FROST_CITADEL:
			return Color(0.80, 0.90, 0.98)
		BAMBOO_VALLEY:
			return Color(0.89, 0.74, 0.39)
		_:
			return Color(0.93, 0.70, 0.35)


static func ring_color(mode: int, accent: Color, index: int) -> Color:
	if index % 2 == 0:
		return accent
	match mode:
		SKY_ISLANDS:
			return Color(0.95, 0.88, 0.62)
		CYBER_TOWER, FROST_CITADEL:
			return Color(0.28, 0.86, 1.0)
		_:
			return Color(0.85, 0.45, 1.0)
