extends RefCounted
class_name SkillRangeRules
## Q/R 射程门禁与模式 A（超距不锁直发）单一真源；E 与 F 恒不启用射程门禁。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")

const DEFAULT_Q_RANGE: float = 24.0
const DEFAULT_R_RANGE: float = 18.0

const SLOT_RANGES: Dictionary = {
	CombatIds.CHAR_WHALE: {
		CombatIds.SLOT_Q: 24.0,
		CombatIds.SLOT_R: 18.0,
	},
	CombatIds.CHAR_CHATGPT: {
		CombatIds.SLOT_Q: 25.0,
		CombatIds.SLOT_R: 22.0,
	},
	CombatIds.CHAR_CLAUDE: {
		CombatIds.SLOT_Q: 20.0,
		CombatIds.SLOT_R: 9.5,
	},
	CombatIds.CHAR_GEMINI: {
		CombatIds.SLOT_Q: 24.0,
		CombatIds.SLOT_R: 22.0,
	},
}

static func is_slot_range_gated(slot: String) -> bool:
	var key: String = slot.strip_edges().to_upper()
	if key == CombatIds.SLOT_E or key == CombatIds.SLOT_F:
		return false
	return key == CombatIds.SLOT_Q or key == CombatIds.SLOT_R

static func get_slot_range(char_id: String, slot: String) -> float:
	var key: String = slot.strip_edges().to_upper()
	if not is_slot_range_gated(key):
		return 0.0
	var id: String = char_id.strip_edges().to_lower()
	var table: Dictionary = SLOT_RANGES.get(id, {})
	if table.has(key):
		return float(table[key])
	return DEFAULT_Q_RANGE if key == CombatIds.SLOT_Q else DEFAULT_R_RANGE

static func is_target_in_range(caster: Node3D, target: Node3D, char_id: String, slot: String) -> bool:
	if not is_instance_valid(caster) or not is_instance_valid(target):
		return false
	if not is_slot_range_gated(slot):
		return true
	var max_range: float = get_slot_range(char_id, slot)
	if max_range <= 0.0:
		return true
	var delta: Vector3 = target.global_position - caster.global_position
	if not delta.is_finite():
		return false
	return Vector2(delta.x, delta.z).length() <= max_range

static func resolve_manual_forward(fighter: Node3D) -> Vector3:
	if not is_instance_valid(fighter):
		return Vector3.FORWARD
	var wish_val: Variant = fighter.get("wish_dir")
	if wish_val is Vector3:
		var wish: Vector3 = wish_val as Vector3
		var flat_wish: Vector3 = Vector3(wish.x, 0.0, wish.z)
		if flat_wish.is_finite() and flat_wish.length_squared() > 0.04:
			return flat_wish.normalized()
	var fwd: Vector3 = -fighter.global_basis.z
	var flat_fwd: Vector3 = Vector3(fwd.x, 0.0, fwd.z)
	if flat_fwd.is_finite() and not flat_fwd.is_zero_approx():
		return flat_fwd.normalized()
	return Vector3.FORWARD
