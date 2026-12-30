extends RefCounted
## 受击方向、镜头震动、视野冲击与局部顿帧。

const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")

# Vitals 负责硬直/脉冲；这里只管表现。优先沿用分段近战和不同弹体的细调数据。
const PENDING_HIT := &"_arena_pending_hit"
const MELEE_HANDOFF := &"_arena_melee_handoff"
const BEAM_AT := &"_arena_beam_usec"
const FEEDBACK := {
	Feel.HIT_KIND_LIGHT: {"local_hitstop": 0.022, "local_time_scale": 0.28, "shake": 0.09,
			"fov_kick": 0.55, "sfx": "hit_light", "sfx_pitch": 1.13, "sfx_db": 0.0},
	Feel.HIT_KIND_HEAVY: {"local_hitstop": 0.078, "local_time_scale": 0.08, "shake": 0.48,
			"fov_kick": 2.6, "sfx": "hit_heavy", "sfx_pitch": 0.87, "sfx_db": 2.5},
	Feel.HIT_KIND_LAUNCH: {"local_hitstop": 0.053, "local_time_scale": 0.15, "shake": 0.32,
			"fov_kick": 1.6, "sfx": "whoosh_heavy", "sfx_pitch": 1.26, "sfx_db": 0.5},
	Feel.HIT_KIND_PROJECTILE: {"local_hitstop": 0.018, "local_time_scale": 0.30, "shake": 0.16,
			"fov_kick": 0.45, "sfx": "hit_light", "sfx_pitch": 1.36, "sfx_db": -2.0},
	Feel.HIT_KIND_BEAM: {"local_hitstop": 0.0, "local_time_scale": 1.0, "shake": 0.0,
			"fov_kick": 0.0, "sfx": "whoosh_light", "sfx_pitch": 1.68, "sfx_db": -13.0},
	Feel.HIT_KIND_SHOCKWAVE: {"local_hitstop": 0.072, "local_time_scale": 0.11, "shake": 0.56,
			"fov_kick": 1.9, "sfx": "impact_domain", "sfx_pitch": 0.74, "sfx_db": -1.0},
	Feel.HIT_KIND_GUARD: {"local_hitstop": 0.022, "local_time_scale": 0.28, "shake": 0.055,
			"fov_kick": 0.25, "sfx": "shield", "sfx_pitch": 0.84, "sfx_db": -3.5},
	Feel.HIT_KIND_KO: {"local_hitstop": 0.105, "local_time_scale": 0.06, "shake": 0.65,
			"fov_kick": 3.2, "sfx": "hit_heavy", "sfx_pitch": 0.68, "sfx_db": -3.0},
}
const _OVERRIDABLE_KINDS := [Feel.HIT_KIND_LIGHT, Feel.HIT_KIND_HEAVY, Feel.HIT_KIND_PROJECTILE, Feel.HIT_KIND_SHOCKWAVE]
const _HEAVY_PROJ_KINDS := [Feel.HIT_KIND_HEAVY, Feel.HIT_KIND_SHOCKWAVE, Feel.HIT_KIND_LAUNCH]

# x 为半径，y 为秒数，z 为绕命中轴旋转的弧度，w 为沿轴位移。
const IMPACT_MOTION := {
	Feel.HIT_KIND_LIGHT: Vector4(1.0, 0.145, 0.0, 0.26),
	Feel.HIT_KIND_HEAVY: Vector4(2.05, 0.285, 0.0, 0.72),
	Feel.HIT_KIND_LAUNCH: Vector4(1.55, 0.32, 2.85, 0.76),
	Feel.HIT_KIND_PROJECTILE: Vector4(1.0, 0.20, 0.0, 0.55),
	Feel.HIT_KIND_BEAM: Vector4(0.62, 0.105, 0.62, 0.12),
	Feel.HIT_KIND_SHOCKWAVE: Vector4(1.0, 0.39, 0.0, 0.0),
	Feel.HIT_KIND_GUARD: Vector4(1.18, 0.225, 0.0, -0.16),
	Feel.HIT_KIND_KO: Vector4(3.1, 0.42, 0.0, 1.25),
}

# 每次攻击只数主层。3 米内的前 150 ms 视作重叠，远端战斗、脚尘、施法和挥空不参与。
static func impact_limits(pos: Vector3, groups: Array) -> Vector2:
	if GameState.match_format != GameState.MatchFormat.FFA_4P:
		return Vector2.ONE
	var depth: int = 0
	for bank: Variant in groups:
		for entry: Dictionary in bank.active:
			var layer: Variant = entry.node
			if ArenaMain._live(layer) and layer.lead and layer.age < 0.15 and pos.distance_squared_to(layer.origin) <= 9.0:
				depth = mini(3, depth + 1)
	if depth == 0:
		return Vector2.ONE
	var limit: Vector2 = Vector2.ONE - Vector2(0.12, 0.055) * depth
	for bank: Variant in groups:
		for entry: Dictionary in bank.active:
			var layer: Variant = entry.node
			if ArenaMain._live(layer) and layer.age < 0.15 and layer.cap.x > limit.x \
					and pos.distance_squared_to(layer.origin) <= 9.0:
				layer.cap = limit
				layer.draw_at(layer.age / layer.life)
	return limit

class Scratch extends RefCounted:
	var feedback: Dictionary = {"hit_kind": "", "flash_strength": 0.0, "black_flash_crit": false}
	var timing: Dictionary = {"local_hitstop": 0.0, "local_time_scale": 1.0}
	var fallback: Dictionary = {"hit_kind": "", "hit_dir": Vector3.ZERO}
	var handoff: Dictionary = {"pos": Vector3.ZERO, "dir": Vector3.ZERO, "consumed": false,
			"frame": 0, "shake": 0.0, "fov": 0.0, "kick": 0.0, "force": 0.0, "kind": ""}
	var info: Dictionary = {"found": false, "pos": Vector3.ZERO, "heavy": false, "hit_kind": "", "owner": null}

static func _scratch(arena: ArenaMain) -> Scratch:
	if not arena.has_meta(&"_arena_feedback_scratch"):
		var scratch: Scratch = Scratch.new()
		scratch.feedback.merge(FEEDBACK[Feel.HIT_KIND_LIGHT])
		arena.set_meta(&"_arena_feedback_scratch", scratch)
	return arena.get_meta(&"_arena_feedback_scratch") as Scratch

# 与 Feel.get_local_hitstop_profile 使用同一组限值，写入已有字段以保留浮点精度。
static func _timing(profile: Dictionary, out: Dictionary) -> void:
	var seconds: Variant = profile.get("local_hitstop", profile.get("hitstop", profile.get("hit_hitstop", 0.0)))
	var scale: Variant = profile.get("local_time_scale", 0.20)
	if not (seconds is float or seconds is int) or not (scale is float or scale is int) \
			or not is_finite(float(seconds)) or not is_finite(float(scale)) or float(seconds) <= 0.0:
		seconds = 0.0
		scale = 1.0
	out.local_hitstop = minf(float(seconds), Feel.MAX_LOCAL_HITSTOP)
	out.local_time_scale = clampf(float(scale), Feel.MIN_LOCAL_TIME_SCALE, 1.0)

static func get_feedback_profile(kind: String, source: Dictionary = {}) -> Dictionary:
	return _resolve(kind, source, {})

static func _resolve(kind: String, source: Dictionary, p: Dictionary) -> Dictionary:
	if not FEEDBACK.has(kind):
		kind = Feel.HIT_KIND_LIGHT
	p.merge(FEEDBACK[kind], true)
	p["hit_kind"] = kind
	p["flash_strength"] = Feel.HIT_PROFILES[kind].flash_strength
	p["black_flash_crit"] = kind == Feel.HIT_KIND_HEAVY
	if _OVERRIDABLE_KINDS.has(kind):
		if source.has("local_hitstop") or source.has("hitstop") or source.has("hit_hitstop"):
			_timing(source, p)
		p.shake = source.get("shake", source.get("hit_shake", p.shake))
		p.fov_kick = source.get("fov_kick", source.get("cast_fov_kick", p.fov_kick))
		p.flash_strength = source.get("flash_strength", p.flash_strength)
		p.sfx_pitch = source.get("sfx_pitch", p.sfx_pitch)
		p.sfx_db = source.get("sfx_db", p.sfx_db)
	if kind == Feel.HIT_KIND_SHOCKWAVE:
		match source.get("skill_origin", ""):
			"giant_whale", "whale_R":
				p.sfx = "impact_whale"
			"fengjin", "claude_R":
				p.sfx = "impact_fengjin"
	return p

# 旧领域和客机 RPC 只有冲量。此时 take_hit 尚未返回，等控制器写完 last_hit_kind 再读取。
static func note_legacy_hit(victim: FighterController, impulse: Vector3, heavy: bool) -> void:
	victim.set_meta(PENDING_HIT, Vector4(impulse.x, impulse.y, impulse.z, 1.0 if heavy else 0.0))

# 旧领域和 Vitals 在命中交接期间附送的胸口火星，不能再盖住光束的小弧。
static func suppresses_legacy_sparks(arena: ArenaMain, pos: Vector3, count: int, size_s: float) -> bool:
	if (count == 3 or count == 4) and size_s <= 0.18:
		for target: FighterController in arena.fighters:
			if ArenaMain._live(target) and target.has_meta(PENDING_HIT) and pos.is_equal_approx(target.global_position + Vector3.UP * 1.2):
				return true
	return false

static func clear_pending(victim: FighterController) -> void:
	victim.remove_meta(PENDING_HIT)
	victim.remove_meta(BEAM_AT)

static func flush_pending_hits(arena: ArenaMain) -> void:
	var scratch: Scratch = _scratch(arena)
	if arena.has_meta(MELEE_HANDOFF):
		arena.remove_meta(MELEE_HANDOFF)
	for victim: FighterController in arena.fighters:
		if not ArenaMain._live(victim) or not victim.has_meta(PENDING_HIT):
			continue
		var event: Variant = victim.get_meta(PENDING_HIT)
		victim.remove_meta(PENDING_HIT)
		var kind: String = victim.last_hit_kind
		var dir: Vector3 = Vector3(event.x, event.y, event.z) if event is Vector4 else victim.hit_direction
		var attacker: FighterController = victim.opponent if arena.fighters.size() == 2 else null
		if not ArenaMain._live(attacker):
			attacker = null
		if victim.is_dead:
			kind = Feel.HIT_KIND_KO
			dir = victim.velocity
		elif NetworkManager.is_lan_active() and not NetworkManager.is_hosting:
			# 客机绝不重算伤害。权威命中包没有 hit_kind，优先匹配仍在场的弹体。
			if not event is Vector4:
				continue
			var info: Dictionary = _direction(arena, victim, scratch.info)
			var shielded: bool = victim.shield_timer > 0.0 or (is_instance_valid(victim._hit_light)
					and victim._hit_light.light_color.is_equal_approx(Color(0.56, 0.95, 1.0)))
			var distance: float = victim.global_position.distance_to(info.pos) if info.found else 999.0
			kind = Feel.infer_hit_kind(str(info.get("hit_kind", "")), event.w > 0.0, dir.y,
					Vector2(dir.x, dir.z).length(), shielded, victim.is_on_floor(), false, distance)
			if info.hit_kind != "":
				attacker = info.owner as FighterController
		if kind == Feel.HIT_KIND_BEAM and arena.is_domain_active():
			attacker = arena.get_domain_owner() as FighterController
		if FEEDBACK.has(kind):
			scratch.fallback.hit_kind = kind
			scratch.fallback.hit_dir = dir
			trigger_local_hitstop(arena, attacker, victim, scratch.fallback)

static func on_fighter_hp_changed_direction(arena: ArenaMain, hp: float, max_hp: float, victim: FighterController) -> void:
	if not arena._arena_live() or not ArenaMain._live(victim):
		return
	var id: int = victim.get_instance_id()
	var prev_hp: float = float(arena._hp_watch_prev.get(id, maxf(hp, max_hp)))
	arena._hp_watch_prev[id] = hp
	if hp >= prev_hp - 0.001:
		return
	# hp_changed 早于 last_hit_kind；同步技能在下方 trigger_local_hitstop 中取消这次兜底。
	if not victim.has_meta(PENDING_HIT) and (victim.flash_timer > 0.0 or hp <= 0.0):
		victim.set_meta(PENDING_HIT, false)
	var me: FighterController = arena.get_local_fighter()
	if victim != me and not victim.is_local_player:
		return
	if not ArenaMain._live(arena.hud) or not arena.hud.has_method("show_hit_direction"):
		return
	var info: Dictionary = _direction(arena, victim, _scratch(arena).info)
	if bool(info.get("found", false)):
		arena.hud.call("show_hit_direction", info["pos"] as Vector3, bool(info.get("heavy", false)))

static func resolve_hit_direction_source(arena: ArenaMain, victim: FighterController) -> Dictionary:
	var info: Dictionary = _direction(arena, victim, _scratch(arena).info)
	if not info.found:
		return {"found": false}
	if info.hit_kind != "":
		return info.duplicate()
	return {"found": true, "pos": info.pos, "heavy": info.heavy}

static func _direction(arena: ArenaMain, victim: FighterController, info: Dictionary) -> Dictionary:
	info.found = true
	info.hit_kind = ""
	info.owner = null
	var vpos: Vector3 = victim.global_position
	var vcenter: Vector3 = vpos + Vector3(0, 0.95, 0)
	# 1. 优先匹配刚命中本地玩家的敌方弹道（queue_free 为帧末延迟销毁，hp_changed 触发时仍在树内）。
	var best_proj: Projectile = null
	var best_proj_d2: float = INF
	var tree: SceneTree = arena.get_tree()
	var use_group: bool = tree != null and tree.has_group(&"_arena_proj")
	# 活动弹体是直接子节点。池为 internal，不参与遍历，也无需复制全场分组列表。
	for i: int in arena.get_child_count():
		var child: Node = arena.get_child(i)
		if not (child is Projectile) or child.is_queued_for_deletion():
			continue
		var p: Projectile = child as Projectile
		if p.owner_fighter == victim or (use_group and not child.is_in_group(&"_arena_proj")):
			continue
		if ArenaMain._live(p.owner_fighter) and p.owner_fighter is FighterController \
				and GameState.are_allies(victim.team_id,
					(p.owner_fighter as FighterController).team_id, GameState.match_format):
			continue
		var hit_r: float = maxf(p.radius, 0.6) + 2.4
		var d2: float = p.global_position.distance_squared_to(vcenter)
		if d2 <= hit_r * hit_r and d2 < best_proj_d2:
			best_proj = p
			best_proj_d2 = d2
	if best_proj != null:
		var src_pos: Vector3 = Vector3.ZERO
		if ArenaMain._live(best_proj.owner_fighter) and best_proj.owner_fighter is Node3D and best_proj.owner_fighter != victim:
			src_pos = (best_proj.owner_fighter as Node3D).global_position
		else:
			var back_dir: Vector3 = Vector3(best_proj.direction.x, 0.0, best_proj.direction.z)
			src_pos = best_proj.global_position if back_dir.length_squared() < 0.01 else vpos - back_dir.normalized() * 10.0
		info.pos = src_pos
		info.heavy = _HEAVY_PROJ_KINDS.has(best_proj.hit_kind)
		info.hit_kind = best_proj.hit_kind
		info.owner = best_proj.owner_fighter if ArenaMain._live(best_proj.owner_fighter) else null
		return info

	# 2. 近战/近身技能：选取附近最可能的敌方攻击者。
	var best_foe: FighterController = null
	var best_score: float = INF
	for f: FighterController in arena.fighters:
		if not ArenaMain._live(f) or f == victim or f.is_dead or f.hp <= 0.0:
			continue
		if GameState.are_allies(victim.team_id, f.team_id, GameState.match_format):
			continue
		var dist_sq: float = f.global_position.distance_squared_to(vpos)
		if dist_sq > 72.25:
			continue
		var score: float = sqrt(dist_sq) - (2.5 if (f.state_name == "attack" or f.state_name == "cast") else 0.0)
		if score < best_score:
			best_score = score
			best_foe = f
	if best_foe != null:
		info.pos = best_foe.global_position
		info.heavy = best_foe.attack_step >= 3
		return info

	# 3. 领域持续伤害/扣血：来源为敌方阵主。
	if arena.domain_overlay != null and is_instance_valid(arena.domain_overlay) and arena.domain_overlay.is_active \
			and arena.domain_overlay.owner_fighter != null and is_instance_valid(arena.domain_overlay.owner_fighter) \
			and arena.domain_overlay.owner_fighter is Node3D and arena.domain_overlay.owner_fighter != victim \
			and arena.is_enemy_affected_by_domain(arena.domain_overlay.owner_fighter, victim):
		info.pos = (arena.domain_overlay.owner_fighter as Node3D).global_position
		info.heavy = false
		return info
	info.found = false
	return info

static func punch_remaining(arena: ArenaMain) -> float:
	return 1.0 - smoothstep(0.0, Feel.CAMERA_PUNCH_MS, float(Time.get_ticks_msec() - arena._push_time))

static func trigger_camera_punch(arena: ArenaMain, dir: Vector3, strength: float, fov_kick: float) -> void:
	if arena.has_meta(MELEE_HANDOFF):
		var handoff: Dictionary = arena.get_meta(MELEE_HANDOFF)
		arena.remove_meta(MELEE_HANDOFF)
		if handoff.consumed and dir.is_equal_approx(handoff.dir) and handoff.frame == Engine.get_process_frames() \
				and is_equal_approx(strength, handoff.shake) and is_equal_approx(fov_kick, handoff.fov):
			strength = handoff.force
			fov_kick = handoff.kick
			dir = _camera_dir(handoff.kind, dir)
	if not ArenaMain._live(arena.camera) or not AudioManager.camera_shake_enabled or arena.match_state == "ko" or arena.match_state == "over":
		return
	if not is_finite(strength) or not is_finite(fov_kick):
		return
	var force: float = clampf(strength, 0.0, 0.65)
	if force * 0.32 >= arena._push.length() * arena._punch_remaining():
		arena._push = Feel.safe_hit_dir(Vector3.ZERO, dir) * force * 0.32
		arena._push_time = Time.get_ticks_msec()
	arena.add_screen_shake(force * 0.6)
	var kick: float = minf(absf(fov_kick), Feel.HEAVY_IMPACT_FOV)
	if kick > absf(arena._fov_punch):
		arena.trigger_fov_punch(-kick)

static func add_screen_shake(arena: ArenaMain, v: float) -> void:
	if not is_finite(v) or not AudioManager.camera_shake_enabled:
		return
	arena.shake_amount = minf(1.0, maxf(arena.shake_amount, v))

static func on_fighter_perfect_dodge(arena: ArenaMain, f: FighterController) -> void:
	if not arena._arena_live() or not ArenaMain._live(f):
		return
	var human_duel: bool = GameState.match_format == GameState.MatchFormat.DUEL_1V1 and not f.is_ai
	if f.is_local_player or human_duel:
		arena.trigger_hitstop(0.055)
	if is_instance_valid(arena.hud):
		arena.hud.push_event("⚡ %s 触发极限闪避！" % GameState.get_char(f.char_id)["short"], Color("#78F2FF"))

static func trigger_local_hitstop(arena: ArenaMain, attacker: FighterController, victim: FighterController, profile: Dictionary) -> void:
	if not arena._arena_live():
		return
	var kind: String = str(profile.get("hit_kind", ""))
	if ArenaMain._live(victim) and FEEDBACK.has(kind):
		victim.remove_meta(PENDING_HIT)
		if victim.is_dead:
			kind = Feel.HIT_KIND_KO
		elif victim.shield_timer > 0.0:
			kind = Feel.HIT_KIND_GUARD
		elif kind == Feel.HIT_KIND_HEAVY and victim.last_hit_kind == Feel.HIT_KIND_LAUNCH:
			kind = Feel.HIT_KIND_LAUNCH
		if not arena.is_match_running() and (kind != Feel.HIT_KIND_KO or arena.match_state != "ko"):
			return
		var dir: Vector3 = profile.get("hit_dir", victim.hit_direction)
		var char_id: String = str(profile.get("char_id", ""))
		if ArenaMain._live(attacker):
			if char_id.is_empty():
				char_id = attacker.char_id
			dir = Feel.safe_hit_dir(Vector3.ZERO, dir, victim.global_position - attacker.global_position)
		dir = Feel.safe_hit_dir(Vector3.ZERO, dir, victim.global_basis.z)
		if kind == Feel.HIT_KIND_BEAM:
			if is_instance_valid(victim._hit_light):
				victim._hit_light.light_energy = minf(0.42, victim._hit_light.light_energy)
			var now: int = Time.get_ticks_usec()
			if now - int(victim.get_meta(BEAM_AT, -50000)) < 50000:
				return
			victim.set_meta(BEAM_AT, now)
		var scratch: Scratch = _scratch(arena)
		var p: Dictionary = _resolve(kind, profile, scratch.feedback)
		var melee: bool = profile.has("ring_scale") and profile.has("spark_count")
		if melee:
			# FighterMelee 仍会紧跟一次旧爆发与首个目标的镜头调用。逐目标交接，不改共享的挥击字典。
			var h: Dictionary = scratch.handoff
			h.pos = victim.global_position + Vector3.UP * 1.05
			h.frame = Engine.get_process_frames()
			h.shake = profile.shake
			h.fov = profile.fov_kick
			h.force = p.shake
			h.kick = p.fov_kick
			h.kind = kind
			h.consumed = false
			arena.set_meta(MELEE_HANDOFF, h)
		ArenaMain.CombatFx.spawn_kind_impact(arena, victim, kind, dir, char_id, profile)
		if not melee and float(p.shake) > 0.0:
			arena.trigger_camera_punch(_camera_dir(kind, dir), p.shake, p.fov_kick)
		# 近战挥击、盾牌冷却和终局已有自己的主音，避免同一击重复占用声道。
		var owns_sound: bool = (melee and (kind == Feel.HIT_KIND_LIGHT or kind == Feel.HIT_KIND_HEAVY)) \
				or (kind == Feel.HIT_KIND_GUARD and victim._shield_feedback_cd > 0.0) \
				or (kind == Feel.HIT_KIND_KO and arena.match_state == "ko")
		if not owns_sound:
			victim._play_sfx(p.sfx, p.sfx_pitch, p.sfx_db)
		_apply_stop(arena, attacker, victim, p)
		return
	# 旧接口还用于白翼音爆擦身、无伤演出及兼容性调用。无 hit_kind 时不补一次真实命中。
	_apply_stop(arena, attacker, victim, profile)

static func consume_melee_burst(arena: ArenaMain, pos: Vector3, dir: Vector3) -> bool:
	if not arena.has_meta(MELEE_HANDOFF):
		return false
	var handoff: Dictionary = arena.get_meta(MELEE_HANDOFF)
	if handoff.consumed or handoff.frame != Engine.get_process_frames() or not pos.is_equal_approx(handoff.pos):
		return false
	handoff.consumed = true
	handoff["dir"] = dir
	return true

static func _camera_dir(kind: String, dir: Vector3) -> Vector3:
	if kind == Feel.HIT_KIND_LAUNCH:
		return Vector3.UP + dir * 0.32
	if kind == Feel.HIT_KIND_SHOCKWAVE:
		return Vector3.DOWN + dir * 0.16
	return dir

static func _apply_stop(arena: ArenaMain, attacker: FighterController, victim: FighterController, profile: Dictionary) -> void:
	if not arena.is_match_running():
		return
	var local: Dictionary = _scratch(arena).timing
	_timing(profile, local)
	var duration: float = local.local_hitstop
	if duration <= 0.0:
		return
	var attacker_alive: bool = ArenaMain._live(attacker) and not attacker.is_dead and attacker.hp > 0.0
	var victim_alive: bool = ArenaMain._live(victim) and not victim.is_dead and victim.hp > 0.0
	if not attacker_alive and not victim_alive:
		return
	var rate: float = local.local_time_scale
	var crit: bool = is_same(profile.get("black_flash_crit", false), true)
	var flash: float = float(profile.get("flash_strength", 0.9))
	if attacker_alive:
		attacker.apply_local_hitstop(duration, rate, crit, flash)
	if victim_alive and victim != attacker:
		victim.apply_local_hitstop(duration, rate, crit, flash)
	if crit:
		if victim_alive and not profile.has("hit_kind") and not profile.get("mobility_only", false):
			var slash_yaw: float = attacker.rotation.y if attacker_alive else victim.rotation.y
			ArenaMain.CombatFx.spawn_black_flash(arena, victim.global_position + Vector3.UP * 1.15, slash_yaw)
		if is_instance_valid(arena.screen_fx) and not arena.screen_fx.is_queued_for_deletion():
			arena.screen_fx.trigger_chromatic(4.8, Feel.BLACK_FLASH_CHROMATIC_SECONDS)
		if not profile.has("hit_kind") and arena._allows_global_slowmo() and GameState.mode != GameState.GameMode.TRAINING:
			arena.trigger_hitstop(minf(duration, ArenaMain.MAX_IMPACT_HITSTOP))

static func on_shake_changed(arena: ArenaMain, enabled: bool) -> void:
	# 设置面板打开时战斗可能已暂停，立即撤销镜头效果。
	if not enabled:
		arena.shake_amount = 0.0
		arena._fov_peak = 0.0
		arena._fov_punch = 0.0
		arena._push = Vector3.ZERO
		arena._fov_release_at = 0
		if ArenaMain._live(arena.camera):
			arena.camera.fov = arena.base_fov

static func trigger_fov_punch(arena: ArenaMain, delta_fov: float) -> void:
	if not arena._arena_live() or not ArenaMain._live(arena.camera) or not is_finite(delta_fov):
		return
	if not AudioManager.camera_shake_enabled:
		arena._on_shake_changed(false)
		return
	# 忽略旧的出招拉远请求，只在命中或领域展开时推近。
	if delta_fov >= 0.0 or delta_fov > arena._fov_punch:
		return
	arena._fov_peak = delta_fov
	arena._fov_release_at = Time.get_ticks_msec()
	arena._update_fov()

static func update_fov(arena: ArenaMain) -> void:
	if not ArenaMain._live(arena.camera):
		return
	if not AudioManager.camera_shake_enabled:
		arena._on_shake_changed(false)
		return
	# 用真实时间消除顿帧影响，KO 慢放结束后再回弹。
	var elapsed: int = Time.get_ticks_msec() - arena._fov_release_at
	if arena._fov_peak == 0.0 or elapsed >= ArenaMain.FOV_RELEASE_MS:
		arena._fov_peak = 0.0
		arena._fov_punch = 0.0
		if not is_equal_approx(arena.camera.fov, arena.base_fov):
			arena.camera.fov = arena.base_fov
		return
	arena._fov_punch = arena._fov_peak * (1.0 - smoothstep(0.0, float(ArenaMain.FOV_RELEASE_MS), float(elapsed)))
	arena.camera.fov = clampf(arena.base_fov + arena._fov_punch, arena.base_fov - 6.0, arena.base_fov + 2.0)
