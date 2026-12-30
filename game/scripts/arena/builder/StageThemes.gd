extends RefCounted
## 数值与三个着色器的 u_stage_mode 保持一致。对外的字符串 ID 见 CombatIds。

const STAR_TEMPLE := 0
const SKY_ISLANDS := 1
const CYBER_TOWER := 2
const FROST_CITADEL := 3
const BAMBOO_VALLEY := 4


# 建场和领域过渡共用同一组日照、轮廓光、补光与雾密度基准。
static func sun_energy(mode: int) -> float:
	match mode:
		SKY_ISLANDS:
			return 1.30
		CYBER_TOWER:
			return 1.18
		FROST_CITADEL:
			return 1.16
		BAMBOO_VALLEY:
			return 1.48
		_:
			return 1.42


static func sun_specular(mode: int) -> float:
	match mode:
		SKY_ISLANDS:
			return 0.72
		CYBER_TOWER:
			return 0.78
		FROST_CITADEL:
			return 0.28
		BAMBOO_VALLEY:
			return 0.65
		_:
			return 0.85


static func rim_energy(mode: int) -> float:
	match mode:
		SKY_ISLANDS:
			return 0.94
		CYBER_TOWER:
			return 1.12
		FROST_CITADEL:
			return 1.08
		BAMBOO_VALLEY:
			return 0.96
		_:
			return 0.96


static func rim_specular(mode: int) -> float:
	return 0.42 if mode == FROST_CITADEL else 0.85


static func fill_color(mode: int) -> Color:
	match mode:
		SKY_ISLANDS:
			return Color(0.76, 0.92, 0.88)
		CYBER_TOWER:
			return Color(0.32, 0.56, 0.96)
		FROST_CITADEL:
			return Color(0.52, 0.76, 0.96)
		BAMBOO_VALLEY:
			return Color(0.46, 0.68, 0.62)
		_:
			return Color(0.92, 0.74, 0.56)


static func fill_energy(mode: int) -> float:
	match mode:
		SKY_ISLANDS:
			return 0.36
		CYBER_TOWER:
			return 0.28
		FROST_CITADEL:
			return 0.18
		BAMBOO_VALLEY:
			return 0.30
		_:
			return 0.38


static func ambient_energy(mode: int) -> float:
	match mode:
		SKY_ISLANDS:
			return 0.48
		CYBER_TOWER:
			return 0.38
		FROST_CITADEL:
			return 0.40
		BAMBOO_VALLEY:
			return 0.44
		_:
			return 0.48


static func fog_density(mode: int) -> float:
	match mode:
		SKY_ISLANDS:
			return 0.0024
		CYBER_TOWER:
			return 0.0044
		FROST_CITADEL:
			return 0.0030
		BAMBOO_VALLEY:
			return 0.0026
		_:
			return 0.0035


# 攀爬面、落点和距离主刻度共用辅色；保持清晰导视且亮度留给角色和命中特效。
static func inlay_color(mode: int) -> Color:
	match mode:
		SKY_ISLANDS:
			return Color(0.98, 0.86, 0.54)
		CYBER_TOWER:
			return Color(0.32, 0.94, 1.0)
		FROST_CITADEL:
			return Color(0.44, 0.88, 1.0)
		BAMBOO_VALLEY:
			return Color(0.96, 0.78, 0.36)
		_:
			return Color(0.96, 0.74, 0.36)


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
