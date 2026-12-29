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
			return 0.0028
		CYBER_TOWER:
			return 0.0040
		_:
			return 0.0036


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
