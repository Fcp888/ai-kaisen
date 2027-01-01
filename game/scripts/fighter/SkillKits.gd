extends RefCounted
class_name SkillKits
## Q/E/R 在释放帧同步执行。返回 true 表示已出手，只有 false 才允许控制器退款。
## F 由 FighterController 处理，复用本地和联机的领域冲突判定。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")
const RangeRules = preload("res://scripts/combat/SkillRangeRules.gd")
const VfxLib = preload("res://scripts/combat/VfxLibrary.gd")
const GroundSpikesFx = preload("res://scripts/combat/GroundSpikesFx.gd")
const Skills = preload("res://scripts/fighter/modules/FighterSkills.gd")
const E_CAST_FX := "e_cast_fx"

# 表中只保存处理函数。施法者、目标和场景都在本次调用中取得。
static var _builtins: Dictionary = {
	CombatIds.CHAR_WHALE: {
		CombatIds.SLOT_Q: _whale_q,
		CombatIds.SLOT_E: _whale_e,
		CombatIds.SLOT_R: _whale_r,
		E_CAST_FX: _tide,
	},
	CombatIds.CHAR_CLAUDE: {
		CombatIds.SLOT_Q: _claude_q,
		CombatIds.SLOT_E: _claude_e,
		CombatIds.SLOT_R: _claude_r,
		E_CAST_FX: _seal,
	},
	CombatIds.CHAR_CHATGPT: {
		CombatIds.SLOT_Q: _chatgpt_q,
		CombatIds.SLOT_E: _chatgpt_e,
		CombatIds.SLOT_R: _chatgpt_r,
		E_CAST_FX: _sonic,
	},
	CombatIds.CHAR_GEMINI: {
		CombatIds.SLOT_Q: _gemini_q,
		CombatIds.SLOT_E: _gemini_e,
		CombatIds.SLOT_R: _gemini_r,
		E_CAST_FX: _dark_orb,
	},
}
static var _custom_kits: Dictionary = {}


## 例：SkillKits.register_kit("kimi", {CombatIds.SLOT_Q: Kimi.cast_q})
## Q/E/R 接收 (fighter: FighterController, aim: Vector3, spawn_pos: Vector3, dmg_mul: float) -> bool。
## 可选 E_CAST_FX 接收 (arena: Node, caster: Node3D, pos: Vector3, low_perf: bool) -> void。
## 建议传静态函数。同名自定义套件整份替换，校验失败保留旧版。
static func register_kit(char_id: String, handlers: Dictionary) -> bool:
	var id: String = char_id.strip_edges().to_lower()
	if id.is_empty() or _builtins.has(id) or handlers.is_empty():
		return false
	for slot in handlers:
		if slot != E_CAST_FX and slot not in CombatIds.BASIC_SLOTS:
			return false
		if not handlers[slot] is Callable:
			return false
		var handler: Callable = handlers[slot]
		if not handler.is_valid() or handler.get_argument_count() != 4:
			return false
	_custom_kits[id] = handlers.duplicate()
	return true


static func unregister_kit(char_id: String) -> void:
	_custom_kits.erase(char_id.strip_edges().to_lower())


static func _kit_for(char_id: String) -> Dictionary:
	var id: String = char_id.strip_edges().to_lower()
	if _builtins.has(id):
		return _builtins[id]
	return _custom_kits.get(id, {})


static func execute(fighter: FighterController, slot: String, aim: Vector3) -> bool:
	if slot not in CombatIds.BASIC_SLOTS or not is_instance_valid(fighter):
		return false
	var dmg_mul: float = 1.20 if fighter.domain_buff_id == CombatIds.CHAR_WHALE else 1.0
	if fighter.deep_think_timer > 0.0:
		dmg_mul *= 1.65
	var spawn_pos: Vector3 = fighter.global_position + Vector3(0, 1.25, 0) + aim * 1.5
	var arena: Node = fighter.arena_ref
	var kit: Dictionary = _kit_for(fighter.char_id)
	var fired: bool = false
	if not kit.has(slot):
		fired = _generic_shot(fighter, slot, aim, spawn_pos, dmg_mul)
	else:
		var handler: Callable = kit[slot]
		# 已注册技能失败时必须原样返回，不能再补发通用弹。
		fired = handler.is_valid() and is_same(handler.call(fighter, aim, spawn_pos, dmg_mul), true)
	# 散射的 Q 和延迟星雨各只闪一次。E 由巨弹/超新星工厂或白翼位移在释放帧触发。
	if fired and slot in [CombatIds.SLOT_Q, CombatIds.SLOT_R] and is_instance_valid(arena) \
			and arena.has_method("spawn_skill_cast_burst") and fighter._has_cast_context():
		arena.spawn_skill_cast_burst(fighter, fighter.char_id, slot)
	return fired


# 弹体工厂和无弹体位移都通过 ArenaMain 的同一入口触发，保持原有播放时机。
static func spawn_e_cast_fx(arena: Node, caster: Node3D, char_id: String, low_perf: bool) -> void:
	var kit: Dictionary = _kit_for(char_id)
	if not kit.has(E_CAST_FX):
		return
	var effect: Callable = kit[E_CAST_FX]
	if effect.is_valid():
		effect.call(arena, caster, caster.global_position, low_perf)


static func _tide(arena: Node, caster: Node3D, pos: Vector3, low_perf: bool) -> void:
	if not low_perf and arena is Node3D:
		VfxLib.spawn_pulse(arena, CombatIds.CHAR_WHALE, pos - caster.global_basis.z * 1.5 + Vector3.UP * 0.1,
				Vector3.UP, Color("#0a52d8"), Color("#7bfbff"), 3.2, 0.43, -2.8, 0.74)


static func _seal(arena: Node, caster: Node3D, pos: Vector3, low_perf: bool) -> void:
	if not low_perf and arena is Node3D:
		VfxLib.spawn_pulse(arena, CombatIds.CHAR_CLAUDE, pos - caster.global_basis.z * 2.0 + Vector3.UP * 0.1,
				Vector3.UP, Color("#d60932"), Color("#ffbc52"), 2.85, 0.36)


static func _sonic(arena: Node, caster: Node3D, pos: Vector3, low_perf: bool) -> void:
	var forward: Vector3 = Vector3.FORWARD.rotated(Vector3.UP, caster.global_rotation.y)
	VfxLib.spawn_lightning_strike(arena, pos + forward * 2.4, 0.56, low_perf)
	if not low_perf and arena is Node3D:
		VfxLib.spawn_pulse(arena, CombatIds.CHAR_CHATGPT, pos + Vector3.UP * 1.05,
				caster.global_basis.z, Color("#fcffff"), Color("#ffda83"), 1.82, 0.26, 0.0, 1.85)


static func _dark_orb(arena: Node, _caster: Node3D, pos: Vector3, low_perf: bool) -> void:
	VfxLib.spawn_dark_orb_impact(arena, pos + Vector3.UP * 1.15, 0.85, low_perf)


static func _generic_shot(fighter: FighterController, slot: String, aim: Vector3, spawn_pos: Vector3, dmg_mul: float) -> bool:
	var skills: Dictionary = fighter.char_info.get("skills", {})
	var skill: Dictionary = skills.get(slot, {})
	if fighter.char_id.strip_edges().is_empty() or skill.is_empty() or bool(skill.get("mobility_only", false)):
		return false
	# 新角色未实现的普通技能沿用通用弹体参数，仍由控制器处理出生点和遮挡。
	return Skills.spawn_proj(fighter, "orb", spawn_pos, aim, 22.0, 40.0 * dmg_mul, 0.7, 2.8,
		7.0, 2.0, 0.0, false, fighter._character_color(), 0.0, Feel.HIT_KIND_PROJECTILE)


# 多发 Q 必须先尝试生成当前弹体，再合并结果。至少一发成功即算出手。
static func _whale_q(fighter: FighterController, aim: Vector3, spawn_pos: Vector3, dmg_mul: float) -> bool:
	var emitted: bool = false
	AudioManager.play("whoosh_light", 0.5)
	for i in range(-1, 2):
		var d: Vector3 = aim.rotated(Vector3.UP, deg_to_rad(float(i) * 7.5))
		emitted = Skills.spawn_proj(fighter, "orb", spawn_pos, d, 29.0, 52.0 * dmg_mul,
				0.72, 2.2, 5.5, 1.2, 0.0, false, Color(0.22, 0.85, 1.0), 0.0, Feel.HIT_KIND_PROJECTILE) or emitted
	return emitted


static func _whale_e(fighter: FighterController, aim: Vector3, _spawn_pos: Vector3, dmg_mul: float) -> bool:
	AudioManager.play("skill_whale", 3.5)
	var w_pos: Vector3 = fighter.global_position + Vector3(0, 2.0, 0) + aim * 3.1
	if not Skills.spawn_proj(fighter, "giant_whale", w_pos, aim, 23.0, 114.0 * dmg_mul,
			2.15, 2.4, 14.0, 5.5, 0.0, true, Color(0.25, 0.86, 1.0), 2.2, Feel.HIT_KIND_SHOCKWAVE):
		return false
	if fighter.arena_ref != null:
		fighter.arena_ref.spawn_shockwave(fighter.global_position + Vector3(0, 0.3, 0), Color(0.22, 0.85, 1.0), 8.0)
		if (fighter.is_local_player and fighter.arena_ref.get("hud") != null
				and fighter.arena_ref.hud.has_method("set_screen_fx")):
			fighter.arena_ref.hud.set_screen_fx("ult_flash", 0.30)
	return true


static func _shockwave_hit(fighter: FighterController, foe: FighterController, amount: float,
		impulse: Vector3, silence: float = 0.0) -> void:
	var profile: Dictionary = Feel.get_skill_profile(fighter.char_id, CombatIds.SLOT_R)
	profile["hit_kind"] = Feel.HIT_KIND_SHOCKWAVE
	profile["hit_dir"] = impulse
	profile["skill_origin"] = fighter.char_id + "_R"
	if foe.take_hit(amount, impulse, true, fighter, silence, profile) and is_instance_valid(fighter.arena_ref):
		fighter.arena_ref.trigger_local_hitstop(fighter, foe, profile)


static func _is_low_perf(arena: Node) -> bool:
	return is_instance_valid(arena) and arena.has_method("_is_low_perf") and bool(arena.call("_is_low_perf"))


static func _whale_r(fighter: FighterController, aim: Vector3, _spawn_pos: Vector3, dmg_mul: float) -> bool:
	AudioManager.play("impact_whale", -2.0)
	var target_w: FighterController = fighter._resolve_aim_target()
	var in_range: bool = target_w != null and RangeRules.is_target_in_range(fighter, target_w, fighter.char_id, CombatIds.SLOT_R)
	var flat_aim: Vector3 = fighter._unit_or(Vector3(aim.x, 0.0, aim.z), RangeRules.resolve_manual_forward(fighter))
	var center: Vector3 = target_w.global_position if in_range else (
		fighter.global_position + flat_aim * 8.0)
	if fighter.arena_ref != null:
		fighter.arena_ref.spawn_shockwave(center + Vector3(0, 0.2, 0), Color(0.18, 0.72, 1.0), 7.5)
		if fighter.arena_ref is Node3D:
			VfxLib.spawn_pulse(fighter.arena_ref, CombatIds.CHAR_WHALE, center + Vector3.UP * 0.12,
					Vector3.UP, Color("#093eac"), Color("#50dcff"), 4.65, 0.5, 3.0, 0.3)
			GroundSpikesFx.spawn(fighter.arena_ref, center, Color("#38c8ff"), 4.6, 8, _is_low_perf(fighter.arena_ref))
	if in_range:
		if fighter._has_melee_los(fighter.global_position + Vector3(0, 1.05, 0),
				target_w.global_position + Vector3(0, 1.05, 0), target_w):
			var pull: Vector3 = fighter._unit_or(
					fighter.global_position - target_w.global_position, Vector3.ZERO) * 9.0 + Vector3(0, 4.5, 0)
			_shockwave_hit(fighter, target_w, 92.0 * dmg_mul, pull)
	return true


static func _claude_q(fighter: FighterController, aim: Vector3, spawn_pos: Vector3, dmg_mul: float) -> bool:
	var emitted: bool = false
	AudioManager.play("whoosh_heavy", 0.5)
	for i in [-1, 1]:
		var d: Vector3 = aim.rotated(Vector3.UP, deg_to_rad(float(i) * 4.0))
		emitted = Skills.spawn_proj(fighter, "blade", spawn_pos + Vector3(0, float(i) * 0.15, 0), d,
				32.0, 62.0 * dmg_mul, 0.9, 2.0, 6.5, 1.0, 0.0, false, Color(1.0, 0.42, 0.30), 0.0, Feel.HIT_KIND_PROJECTILE) or emitted
	return emitted


static func _claude_e(fighter: FighterController, aim: Vector3, _spawn_pos: Vector3, dmg_mul: float) -> bool:
	AudioManager.play("skill_fengjin", 3.5)
	var fj_pos: Vector3 = fighter.global_position + Vector3(0, 2.0, 0) + aim * 3.0
	if not Skills.spawn_proj(fighter, "fengjin", fj_pos, aim, 24.5, 118.0 * dmg_mul,
			2.15, 2.4, 14.5, 4.5, 1.28, true, Color(1.0, 0.12, 0.16), 2.0, Feel.HIT_KIND_SHOCKWAVE):
		return false
	if fighter.arena_ref != null:
		fighter.arena_ref.spawn_shockwave(fighter.global_position + Vector3(0, 0.3, 0), Color(1.0, 0.10, 0.16), 8.2)
		if (fighter.is_local_player and fighter.arena_ref.get("hud") != null
				and fighter.arena_ref.hud.has_method("set_screen_fx")):
			fighter.arena_ref.hud.set_screen_fx("ult_flash", 0.30)
	return true


static func _claude_r(fighter: FighterController, _aim: Vector3, spawn_pos: Vector3, dmg_mul: float) -> bool:
	AudioManager.play("skill_fengjin", -3.0)
	if fighter.arena_ref != null:
		fighter.arena_ref.spawn_shockwave(fighter.global_position + Vector3(0, 0.5, 0), Color(1.0, 0.15, 0.20), 8.5)
		if fighter.arena_ref is Node3D:
			VfxLib.spawn_pulse(fighter.arena_ref, CombatIds.CHAR_CLAUDE, spawn_pos,
					-fighter.global_basis.z, Color("#ef3229"), Color("#ffb35a"), 3.15, 0.32)
			GroundSpikesFx.spawn(fighter.arena_ref, fighter.global_position, Color("#ff4a2a"), 5.0, 9, _is_low_perf(fighter.arena_ref))
	for cand in fighter._combat_targets():
		var foe := cand as FighterController
		if not fighter._is_live_enemy(foe):
			continue
		if fighter.global_position.distance_to(foe.global_position) < 9.5:
			if not fighter._has_melee_los(fighter.global_position + Vector3(0, 1.05, 0),
					foe.global_position + Vector3(0, 1.05, 0), foe):
				continue
			var away: Vector3 = foe.global_position - fighter.global_position
			var push_dir: Vector3 = away.normalized() if away.length_squared() > 0.01 else -fighter.global_transform.basis.z
			_shockwave_hit(fighter, foe, 108.0 * dmg_mul, push_dir * 18.0 + Vector3(0, 5.0, 0), 1.0)
	return true


static func _chatgpt_q(fighter: FighterController, aim: Vector3, spawn_pos: Vector3, dmg_mul: float) -> bool:
	AudioManager.play("whoosh_light", 1.0)
	return Skills.spawn_proj(fighter, "orb", spawn_pos, aim, 28.0, 112.0 * dmg_mul,
			0.85, 2.5, 7.0, 2.0, 0.0, false, Color(0.86, 0.94, 1.0), 4.5, Feel.HIT_KIND_PROJECTILE)


# 龙翼只改变闪避状态。接触由控制器检测，仅触发局部顿帧和特效。
static func _chatgpt_e(fighter: FighterController, aim: Vector3, _spawn_pos: Vector3, _dmg_mul: float) -> bool:
	fighter.dodge_clip = fighter._skill_clip(CombatIds.SLOT_E)
	fighter._play_anim(fighter.dodge_clip, 0.04, 1.35)
	AudioManager.play("dodge", 2.0)
	fighter.state_name = "dodge"
	fighter.dodge_duration = 0.36
	fighter.dodge_elapsed = 0.0
	fighter.state_timer = fighter.dodge_duration
	fighter._dodge_invulnerable = true
	fighter.invuln_timer = 0.42
	fighter.ghost_count = 0
	fighter.ghost_timer = 0.0
	fighter.dodge_dir = fighter._flat_dodge_direction(aim)
	fighter._spawn_dodge_ghost()
	fighter._surge_pending = true
	fighter.arena_ref.spawn_skill_cast_burst(fighter, fighter.char_id, CombatIds.SLOT_E)
	return true


static func _chatgpt_r(fighter: FighterController, _aim: Vector3, _spawn_pos: Vector3, _dmg_mul: float) -> bool:
	AudioManager.play("shield", 1.5)
	fighter._spawn_orbit_orbs()
	return true


static func _gemini_q(fighter: FighterController, aim: Vector3, spawn_pos: Vector3, dmg_mul: float) -> bool:
	var emitted: bool = false
	AudioManager.play("skill_star", 1.5)
	for i in range(-2, 3):
		var d: Vector3 = aim.rotated(Vector3.UP, deg_to_rad(float(i) * 6.5))
		emitted = Skills.spawn_proj(fighter, "gemini_star", spawn_pos + Vector3(0, absi(i) * 0.08, 0), d,
				31.0, 40.0 * dmg_mul, 0.65, 2.2, 4.0, 0.8, 0.0, false, Color(0.76, 0.42, 1.0), 2.8, Feel.HIT_KIND_PROJECTILE) or emitted
	return emitted


static func _gemini_e(fighter: FighterController, aim: Vector3, _spawn_pos: Vector3, dmg_mul: float) -> bool:
	AudioManager.play("skill_supernova", 3.5)
	if not fighter.arena_ref.spawn_gemini_supernova(fighter, aim, 7, 21.0 * dmg_mul):
		return false
	fighter.arena_ref.spawn_shockwave(fighter.global_position + Vector3(0, 0.3, 0), Color(0.78, 0.42, 1.0), 7.5)
	if fighter.is_local_player and is_instance_valid(fighter.arena_ref.get("hud")):
		fighter.arena_ref.hud.set_screen_fx("ult_flash", 0.30)
	return true


static func _gemini_r(fighter: FighterController, aim: Vector3, _spawn_pos: Vector3, dmg_mul: float) -> bool:
	AudioManager.play("skill_supernova", 0.5)
	var target_g: FighterController = fighter._resolve_living_enemy()
	var in_range: bool = target_g != null and RangeRules.is_target_in_range(fighter, target_g, fighter.char_id, CombatIds.SLOT_R)
	var flat_aim: Vector3 = fighter._unit_or(Vector3(aim.x, 0.0, aim.z), RangeRules.resolve_manual_forward(fighter))
	var rain_center: Vector3 = target_g.global_position if in_range else (
		fighter.global_position + flat_aim * 12.0)
	return fighter.arena_ref.spawn_star_rain(fighter, rain_center, 11, 36.0 * dmg_mul)
