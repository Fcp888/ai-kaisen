extends RefCounted
## 角色动作取消规则、帧状态判定、领域减益复核与施法上下文辅助。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const SkillKits = preload("res://scripts/fighter/SkillKits.gd")
const FighterSkills = preload("res://scripts/fighter/modules/FighterSkills.gd")
const FighterVisuals = preload("res://scripts/fighter/modules/FighterVisuals.gd")


static func process_visual_tick(f: FighterController, delta: float) -> void:
	if f.is_local_hitstop_active() or f.flash_timer > 0.0:
		var now: int = Time.get_ticks_usec()
		if f.is_local_hitstop_active() and now >= f._local_hitstop_until_usec:
			f.clear_local_hitstop()
		if f.flash_timer > 0.0:
			FighterVisuals.fade_flash(f, now)
	if not f._ghosts.is_empty():
		FighterVisuals.fade_ghosts(f, delta)


static func get_training_frame_state(f: FighterController) -> int:
	if f.hitstun_timer > 0.0 or f.silence_timer > 0.0 or f.state_name == "hit":
		return 4
	if f._training_release_frame == Engine.get_physics_frames() or f.is_training_dodge_frame():
		return 2
	if f.state_name == "attack":
		return 3 if f.attack_hit_done else 1
	if f.state_name == "cast":
		return 3 if f.cast_fired else 1
	return 0


static func is_domain_debuff_live(f: FighterController, cid: String) -> bool:
	if f.domain_debuff_id != cid or f.is_dead:
		return false
	if is_instance_valid(f.arena_ref):
		if f.arena_ref is ArenaMain:
			return (f.arena_ref as ArenaMain).is_domain_debuff_active_on(f)
		if f.arena_ref.has_method("is_domain_debuff_active_on"):
			return bool(f.arena_ref.call("is_domain_debuff_active_on", f))
	return true


static func can_cancel_into(f: FighterController, action: String) -> bool:
	if f.is_dead or f.hp <= 0.0 or f.is_queued_for_deletion() or f.state_name == "ko" or f.state_name == "victory":
		return false
	if is_instance_valid(f.arena_ref) and f.arena_ref is ArenaMain and (f.arena_ref.match_state == "ko" or f.arena_ref.match_state == "over"):
		return false
	if f.hitstun_timer > 0.0:
		return false
	if action == "skill" and f.silence_timer > 0.0:
		return false
	if action == "jump" and f.overload_timer > 0.0:
		return false
	match f.state_name:
		"idle", "run", "jump", "hit":
			return true
		"dodge":
			match action:
				"skill":
					return f.dodge_elapsed >= 0.12
				"jump":
					return true
				"dodge":
					return false
				_:
					return f.state_timer <= 0.09
		"attack":
			if action == "attack":
				if not f.attack_hit_done:
					return false
				var ap: float = clampf(f.attack_elapsed / maxf(f.attack_duration, 0.01), 0.0, 1.0)
				return ap >= 0.62
			return f.attack_hit_done
		"cast":
			if not f.cast_fired:
				return false
			return f.cast_elapsed >= f.cast_release_at + 0.14
		"climb", "mantle":
			return action == "attack" or action == "skill" or action == "dodge" or action == "jump"
		_:
			return false


static func can_jump(f: FighterController) -> bool:
	if f.is_dead or f.hitstun_timer > 0.0 or f.overload_timer > 0.0:
		return false
	var coyote: bool = f._coyote_timer > 0.0 and not f.is_on_floor()
	if f.jumps_left <= 0 and not coyote:
		return false
	return can_cancel_into(f, "jump")


static func has_cast_context(f: FighterController) -> bool:
	return (not f.is_dead and f.hp > 0.0 and f.is_inside_tree() and not f.is_queued_for_deletion()
		and is_instance_valid(f.arena_ref) and f.arena_ref.is_inside_tree() and not f.arena_ref.is_queued_for_deletion()
		and (not f.arena_ref is ArenaMain or (f.arena_ref.match_state != "ko" and f.arena_ref.match_state != "over")))


static func execute_skill(f: FighterController, slot: String, aim: Vector3) -> bool:
	if not has_cast_context(f) or not aim.is_finite() or not f.global_position.is_finite():
		return false
	if slot == CombatIds.SLOT_F:
		return FighterSkills.activate_domain(f)
	return SkillKits.execute(f, slot, aim)
