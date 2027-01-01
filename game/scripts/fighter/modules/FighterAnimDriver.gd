extends RefCounted
## 选择动作片段，控制混合、播放倍率与局部顿帧。命中和释放时机由战斗计时器决定。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")
const Pose = preload("res://scripts/fighter/modules/FighterVisualPose.gd")
const HitPose = preload("res://scripts/fighter/modules/HitReactionPose.gd")
const RISE_FALLBACK := "cc0/cc0_ninja_jump"
const JUMP_START_CLIP := "cc0/cc0_jump_start"
const SWORD_CLIP := "cc0/cc0_sword"
const DOMAIN_RAISE_CLIP := "cc0/cc0_domain_raise"
const SPELL_ENTER := "cc0/cc0_spell_enter"
const SPELL_SHOOT := "cc0/cc0_spell_shoot"
const LAND_FALLBACK := "cc0/cc0_jump_land"
const DODGE_FALLBACK := "cc0/cc0_dodge_fwd"

static func find_anim_player(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n as AnimationPlayer
	for c in n.get_children():
		var found: AnimationPlayer = find_anim_player(c)
		if found != null:
			return found
	return null

static func configure_loop_anims(anim_player: AnimationPlayer) -> void:
	if anim_player == null:
		return
	for an in anim_player.get_animation_list():
		var key: String = str(an)
		if key in ["Idle", "Run", "Jump_Air", "Victory", "Wall_Climb"]:
			var animation: Animation = anim_player.get_animation(key)
			if animation != null:
				animation.loop_mode = Animation.LOOP_LINEAR

static func anim_blend(anim_cur: String, target: String, requested: float, logical_target: String = "") -> float:
	if requested <= 0.0 or anim_cur.is_empty():
		return 0.0
	# 取消动作只混合两三帧，收势留长一点。命中、无敌与跳数仍按物理帧计算。
	var eff_target: String = logical_target if not logical_target.is_empty() else target
	var from_dash: bool = anim_cur.begins_with("Dodge") or anim_cur == DODGE_FALLBACK
	var from_wall: bool = anim_cur == "Wall_Climb" or anim_cur == "Ledge_Mantle" or anim_cur == "Wall_Jump"
	var from_air: bool = anim_cur in ["Jump_Rise", RISE_FALLBACK, JUMP_START_CLIP, "Jump_Air", "Wall_Jump"]
	var from_land := anim_cur in ["Jump_Land", LAND_FALLBACK]
	var from_down := anim_cur in ["Knockdown", "Hit_Knockdown", "Ground_Lie", "Downed", "Getup", "Get_Up", "Wakeup"]
	if eff_target == "Wall_Climb":
		return minf(requested, 0.065 if from_air or from_wall else 0.055)
	if eff_target == "Ledge_Mantle":
		return minf(requested, 0.065 if from_wall else 0.055)
	if eff_target == "Wall_Jump":
		return minf(requested, 0.045)
	if eff_target in ["Knockdown", "Hit_Knockdown"]:
		return minf(requested, 0.055)
	if eff_target in ["Ground_Lie", "Downed"]:
		return minf(requested, 0.12)
	if eff_target in ["Getup", "Get_Up", "Wakeup"]:
		return minf(requested, 0.10)
	if target in ["Jump_Rise", RISE_FALLBACK, JUMP_START_CLIP]:
		return minf(requested, 0.045 if from_dash or from_air or from_land or from_wall else 0.065)
	if target.begins_with("Dodge") or target == DODGE_FALLBACK:
		return minf(requested, 0.042 if from_air or from_land or from_wall else 0.055)
	if target in ["Jump_Land", LAND_FALLBACK]:
		return minf(requested, 0.050)
	if target == "Victory":
		return 0.16
	if target == "Run" and anim_cur == "Idle":
		return 0.15
	if target == "Idle" and anim_cur == "Run":
		return 0.20
	if target in ["Idle", "Run"]:
		if from_down:
			return 0.18
		if from_dash or from_air or from_land or from_wall:
			return 0.125 if target == "Idle" else 0.095
		if anim_cur.begins_with("Hit_"):
			return 0.14
		return 0.16 if target == "Idle" else 0.15
	if target == "Jump_Air":
		if anim_cur == "Wall_Jump":
			return 0.10
		if from_dash or from_wall:
			return 0.09
		return 0.12 if anim_cur.begins_with("Hit_") or from_down else 0.11
	if eff_target.begins_with("Hit_") or target.begins_with("Hit_"):
		return 0.035
	if target.begins_with("Melee_") or target.begins_with("Punch_") or target.begins_with("Kick_"):
		if from_dash or from_air or from_land:
			return minf(requested, 0.050)
		return 0.09 if anim_cur.begins_with("Melee_") else 0.065
	if target == SPELL_SHOOT:
		return 0.05
	if target == SWORD_CLIP:
		return 0.055
	if target == SPELL_ENTER or target == DOMAIN_RAISE_CLIP or target.begins_with("Skill_"):
		return 0.065
	return requested

static func has_anim(anim_player: AnimationPlayer, clip: String) -> bool:
	return is_instance_valid(anim_player) and anim_player.has_animation(clip)

static func get_clip_length(anim_player: AnimationPlayer, clip: String) -> float:
	if not has_anim(anim_player, clip):
		return 0.0
	var animation: Animation = anim_player.get_animation(clip)
	return animation.length if animation != null else 0.0

static func clear_local_hitstop(fighter: FighterController) -> void:
	if fighter.is_local_hitstop_active() and is_instance_valid(fighter.anim_player):
		fighter.anim_player.speed_scale = fighter._local_hitstop_base_anim_speed
	fighter._local_hitstop_until_usec = 0
	fighter._local_hitstop_scale = 1.0
	fighter._local_hitstop_base_anim_speed = 1.0

static func apply_local_hitstop(fighter: FighterController, duration: float, time_scale: float = 0.2,
		black_flash: bool = false, flash_strength: float = 0.9) -> void:
	if fighter.is_dead or fighter.hp <= 0.0 or fighter.state_name == "victory" or fighter.is_queued_for_deletion():
		return
	if not is_finite(duration) or duration <= 0.0 or not is_finite(time_scale):
		return
	var now: int = Time.get_ticks_usec()
	# 两次命中之间可能还没跑到 _process。过期的慢速不能带进下一次命中。
	if fighter.is_local_hitstop_active() and now >= fighter._local_hitstop_until_usec:
		clear_local_hitstop(fighter)
	if not fighter.is_local_hitstop_active() and is_instance_valid(fighter.anim_player):
		fighter._local_hitstop_base_anim_speed = (fighter.anim_player.speed_scale
				if is_finite(fighter.anim_player.speed_scale) else 1.0)
	# 取较晚的绝对截止时间，等价于取最长剩余时间，不受全局变速和物理帧暂停影响。
	var span: int = maxi(1, roundi(minf(duration, Feel.MAX_LOCAL_HITSTOP) * 1_000_000.0))
	fighter._local_hitstop_until_usec = maxi(fighter._local_hitstop_until_usec, now + span)
	fighter._local_hitstop_scale = minf(fighter._local_hitstop_scale, clampf(time_scale, Feel.MIN_LOCAL_TIME_SCALE, 1.0))
	if is_instance_valid(fighter.anim_player):
		fighter.anim_player.speed_scale = fighter._local_hitstop_base_anim_speed * fighter._local_hitstop_scale
	# 黑闪不截短终结技命中光，也不覆盖护盾的蓝色减伤反馈。
	if black_flash and fighter.shield_timer <= 0.0:
		var strength: float = clampf(flash_strength, 0.0, 1.0) if is_finite(flash_strength) else 0.9
		fighter._flash_body(maxf(fighter.flash_timer, minf(duration, Feel.BLACK_FLASH_SECONDS)), Color.WHITE, 0.6 + strength * 4.0)

# 同片调速和切片都从未压速的倍率计算，恢复时跟随当前动作。
static func set_base_anim_speed(fighter: FighterController, base_speed: float) -> void:
	fighter._local_hitstop_base_anim_speed = base_speed
	fighter.anim_player.speed_scale = base_speed * fighter._local_hitstop_scale

static func play_intro(fighter: FighterController, duration: float) -> void:
	if fighter.is_dead or fighter.hp <= 0.0 or fighter.state_name != "idle":
		return
	# 借用原生骨骼片的手势，绝不调用 try_skill 或广播施法事件。
	var clip: String = Pose.style_for(fighter.char_id).intro
	var length := get_clip_length(fighter.anim_player, clip)
	if length > 0.0:
		play_anim(fighter, clip, 0.11, length / maxf(0.1, duration), true)

static func play_anim(fighter: FighterController, aname: String, blend: float = 0.12,
		speed_s: float = 1.0, restart: bool = false) -> void:
	# KO 只由 _finish_ko 进入。迟到的同步动画、AI 待机和残留连段都不能抢回终态。
	if fighter.is_dead or fighter.state_name == "ko":
		if aname != "KO_Death" or fighter.anim_cur == "KO_Death":
			return
	elif aname == "KO_Death":
		return
	elif fighter.state_name == "victory" or fighter.anim_cur == "Victory":
		if aname != "Victory":
			return
		if fighter.anim_cur != "Victory":
			Pose.victory_pose(fighter)
	elif aname == "Victory":
		return
	if not is_instance_valid(fighter.anim_player):
		return
	# FighterAI 也会直接请求待机或跑步，避免同帧盖掉落地缓冲。
	if fighter.is_ai and fighter.landing_timer > 0.0 and aname in ["Idle", "Run"] and blend > 0.0:
		if should_play_landing(fighter, Vector2(fighter.velocity.x, fighter.velocity.z).length()):
			return
	# 蹬墙起跳首帧后 Locomotion 以 restart=false 请求 Jump_Rise；保留 Wall_Jump 直到进入滞空或触发二段跳。
	if aname == "Jump_Rise" and not restart and fighter.state_name == "jump" and fighter.jumps_left > 0 \
			and fighter.parkour != null and fighter.parkour.get_recommended_anim() == "Wall_Jump":
		aname = "Wall_Jump"
	var target: String = aname
	if aname == "Jump_Rise":
		if fighter.char_id == CombatIds.CHAR_GEMINI and fighter.jumps_left == 0 and has_anim(fighter.anim_player, RISE_FALLBACK):
			target = RISE_FALLBACK
		elif fighter.char_id == CombatIds.CHAR_CHATGPT and fighter.jumps_left > 0 and has_anim(fighter.anim_player, JUMP_START_CLIP):
			target = JUMP_START_CLIP
	if not fighter.anim_player.has_animation(target):
		if aname == "Jump_Rise" and fighter.anim_player.has_animation(RISE_FALLBACK):
			target = RISE_FALLBACK
		elif aname == "Wall_Climb" and fighter.anim_player.has_animation("Jump_Air"):
			target = "Jump_Air"
		elif (aname == "Wall_Jump" or aname == "Ledge_Mantle") and fighter.anim_player.has_animation("Jump_Rise"):
			target = "Jump_Rise"
		elif (aname == "Wall_Jump" or aname == "Ledge_Mantle") and fighter.anim_player.has_animation(RISE_FALLBACK):
			target = RISE_FALLBACK
		elif aname == "Jump_Land" and fighter.anim_player.has_animation(LAND_FALLBACK):
			target = LAND_FALLBACK
			# 只有 1.25 秒的 CC0 备用片需要加速，原生落地仅 0.47 秒。
			speed_s = 2.65
		elif aname in ["Knockdown", "Hit_Knockdown"] and fighter.anim_player.has_animation("Hit_Heavy"):
			target = "Hit_Heavy"
			speed_s = minf(speed_s, 0.72)
		elif aname in ["Ground_Lie", "Downed"] and fighter.anim_player.has_animation("Hit_Heavy"):
			target = "Hit_Heavy"
			speed_s = 0.14
		elif aname in ["Getup", "Get_Up", "Wakeup"]:
			if fighter.anim_player.has_animation("Jump_Land"):
				target = "Jump_Land"
				speed_s = clampf(speed_s, 0.65, 1.15)
			elif fighter.anim_player.has_animation(LAND_FALLBACK):
				target = LAND_FALLBACK
				speed_s = 1.65
			elif fighter.anim_player.has_animation("Idle"):
				target = "Idle"
		elif aname in ["Hit_Gut", "Hit_Body", "Hit_Shockwave", "Hit_Launch"]:
			if fighter.anim_player.has_animation("Hit_Heavy"):
				target = "Hit_Heavy"
			elif fighter.anim_player.has_animation("Hit_Light"):
				target = "Hit_Light"
		elif aname in ["Hit_Pull", "Hit_Vortex"] and fighter.anim_player.has_animation("Hit_Light"):
			target = "Hit_Light"
		else:
			for k in fighter.anim_player.get_animation_list():
				var key: String = str(k)
				if key.contains(aname):
					target = key
					break
			if not fighter.anim_player.has_animation(target):
				return
	if aname == "Wall_Climb":
		var slide_ratio: float = clampf(
			(fighter.parkour.wall_slide_speed / ParkourController.WALL_SLIDE_MAX_SPEED) if fighter.parkour != null else 0.5,
			0.0, 1.0
		)
		speed_s = lerpf(0.42, 0.72, slide_ratio) if target == "Wall_Climb" else lerpf(0.28, 0.48, slide_ratio)
	elif aname == "Ledge_Mantle" and target != "Ledge_Mantle":
		speed_s = 1.28
	if target == "Idle":
		speed_s *= float(Pose.style_for(fighter.char_id).idle_rate)
	elif target == "Victory":
		speed_s *= float(Pose.style_for(fighter.char_id).win_rate)
	elif aname != "Ledge_Mantle" and target in ["Jump_Rise", RISE_FALLBACK, JUMP_START_CLIP]:
		if fighter.takeoff_timer > 0.0:
			var push: float = smoothstep(0.0, FighterController.TAKEOFF_TIME, fighter.takeoff_timer)
			speed_s = lerpf(1.10, 1.25 if fighter.jumps_left == 0 else 1.15, push)
		if target == JUMP_START_CLIP:
			speed_s *= 1.35
		elif target == RISE_FALLBACK and fighter.char_id == CombatIds.CHAR_GEMINI:
			speed_s *= 1.18
	var rate: float = clampf(speed_s, 0.05, 4.0) if is_finite(speed_s) else 1.0
	var same_clip: bool = fighter.anim_cur == target
	if same_clip and not restart:
		if not fighter.anim_player.is_playing() and aname in ["Wall_Jump", "Ledge_Mantle"]:
			restart = true
		else:
			# play 的片段倍率与全局倍率相乘。只补偿变速差，单次动作播完保持尾姿。
			if fighter.anim_player.is_playing():
				set_base_anim_speed(fighter, rate / fighter._clip_start_speed)
			return
	var fade: float = anim_blend(fighter.anim_cur, target, blend, aname)
	fighter.anim_cur = target
	fighter._clip_start_speed = rate
	set_base_anim_speed(fighter, 1.0)
	fighter.anim_player.play(target, fade, rate)
	if same_clip or blend == 0.0:
		fighter.anim_player.seek(0.0, blend == 0.0)

static func should_play_landing(fighter: FighterController, speed: float) -> bool:
	if fighter.landing_timer <= (0.14 if speed > FighterController.RUN_THRESHOLD else 0.06):
		return false
	# 轻落地后即使继续加速也播完短缓冲，避免只闪一帧。高速着地直接接跑步。
	if fighter.anim_cur in ["Jump_Land", LAND_FALLBACK]:
		return true
	return speed <= 1.8 and fighter.anim_cur not in ["Idle", "Run"] and (
			has_anim(fighter.anim_player, "Jump_Land") or has_anim(fighter.anim_player, LAND_FALLBACK))

static func play_dodge_anim(fighter: FighterController, p: float) -> void:
	# 原生前闪 0.60 秒，侧闪/后闪 0.53 秒。CC0 前闪按角色节奏差异调速。
	var rate: float = lerpf(1.65, 0.88, smoothstep(0.55, 1.0, p))
	if fighter.dodge_clip == DODGE_FALLBACK:
		var t: float = smoothstep(0.42, 1.0, p)
		if fighter.char_id == CombatIds.CHAR_GEMINI:
			rate = lerpf(1.52, 0.92, t)
		elif fighter.char_id == CombatIds.CHAR_CHATGPT:
			rate = lerpf(1.38, 0.85, t)
		else:
			rate = lerpf(1.26, 0.76, t)
	play_anim(fighter, fighter.dodge_clip, 0.055, rate, p == 0.0)

static func dodge_clip_for_dir(fighter: FighterController, dir: Vector3) -> String:
	var forward_clip: String = "Dodge"
	var prefer_cc0: bool = fighter.char_id in [CombatIds.CHAR_CHATGPT, CombatIds.CHAR_GEMINI]
	if (prefer_cc0 or not has_anim(fighter.anim_player, "Dodge")) and has_anim(fighter.anim_player, DODGE_FALLBACK):
		forward_clip = DODGE_FALLBACK
	var flat_dir: Vector3 = fighter._unit_or(Vector3(dir.x, 0.0, dir.z), Vector3.ZERO)
	if flat_dir.length_squared() < 0.01:
		return forward_clip
	var fwd: Vector3 = -fighter.global_transform.basis.z
	var right: Vector3 = fighter.global_transform.basis.x
	var f_dot: float = flat_dir.dot(fwd)
	var r_dot: float = flat_dir.dot(right)
	if f_dot < -0.55 and has_anim(fighter.anim_player, "Dodge_Back"):
		return "Dodge_Back"
	if r_dot < -0.55 and has_anim(fighter.anim_player, "Dodge_Left"):
		return "Dodge_Left"
	if r_dot > 0.55 and has_anim(fighter.anim_player, "Dodge_Right"):
		return "Dodge_Right"
	return forward_clip

static func attack_clip(fighter: FighterController, step: int) -> String:
	var custom: String = "Melee_%d" % clampi(step, 1, 4)
	if has_anim(fighter.anim_player, custom):
		return custom
	match step:
		1:
			return "Punch_Jab"
		2:
			return "Punch_Cross"
		3:
			return "Punch_Hook"
		_:
			return "Kick_Spinning" if fighter.char_id == CombatIds.CHAR_GEMINI else "Kick_Roundhouse"

# 用原片长度归一化节奏，命中判定仍由攻击计时器驱动。
static func play_attack_anim(fighter: FighterController, p: float) -> void:
	var clip: String = attack_clip(fighter, fighter.attack_step)
	var tempo: float = 0.90 + 0.34 * smoothstep(0.07, 0.27, p) - 0.38 * smoothstep(0.36, 0.68, p)
	if fighter.attack_step == 4:
		tempo = 0.95 + 0.40 * smoothstep(0.02, 0.22, p) - 0.59 * smoothstep(0.22, 0.44, p)
	tempo *= 1.0 + char_attack_bias(fighter.char_id)
	var clip_length: float = get_clip_length(fighter.anim_player, clip)
	if clip_length > 0.0:
		tempo *= clip_length / maxf(fighter.attack_duration, 0.01)
	play_anim(fighter, clip, 0.065, tempo, p == 0.0)
	if p == 0.0 and clip == "Melee_4" and fighter.anim_cur == clip and clip_length > 0.0 and is_instance_valid(fighter.anim_player):
		# 原片第 16/32 帧伸腿。淡入时从蓄力第 3 帧起播，p=0.34 时接近第 16 帧。
		fighter.anim_player.seek(clip_length * (3.0 / 32.0), false)


# 每位角色的普攻发力节奏偏差：鲸偏沉、ChatGPT 更脆快、Gemini 带旋踢的加速度。
static func char_attack_bias(char_id: String) -> float:
	match char_id:
		CombatIds.CHAR_WHALE:
			return 0.045
		CombatIds.CHAR_CHATGPT:
			return -0.035
		CombatIds.CHAR_GEMINI:
			return 0.02
		_:
			return 0.0

static func skill_clip(fighter: FighterController, slot: String) -> String:
	if slot == CombatIds.SLOT_F:
		if has_anim(fighter.anim_player, "Domain_Custom"):
			return "Domain_Custom"
		if not has_anim(fighter.anim_player, "Domain_Pose") and has_anim(fighter.anim_player, DOMAIN_RAISE_CLIP):
			return DOMAIN_RAISE_CLIP
		return "Domain_Pose"
	# 按 char_id 优先激活已挂载 CC0 差异动作，缺失时无缝回退至原生片段。
	if slot == CombatIds.SLOT_Q:
		if fighter.char_id == CombatIds.CHAR_CLAUDE and has_anim(fighter.anim_player, SWORD_CLIP):
			return SWORD_CLIP
		if (fighter.char_id == CombatIds.CHAR_WHALE
				and has_anim(fighter.anim_player, SPELL_ENTER) and has_anim(fighter.anim_player, SPELL_SHOOT)):
			return SPELL_SHOOT if fighter.cast_slot == slot and fighter.cast_fired else SPELL_ENTER
	elif slot == CombatIds.SLOT_R:
		if fighter.char_id == CombatIds.CHAR_CLAUDE and has_anim(fighter.anim_player, DOMAIN_RAISE_CLIP):
			return DOMAIN_RAISE_CLIP
	var custom: String = "Skill_%s" % slot
	if has_anim(fighter.anim_player, custom):
		return custom
	if slot == CombatIds.SLOT_Q and has_anim(fighter.anim_player, SPELL_ENTER) and has_anim(fighter.anim_player, SPELL_SHOOT):
		return SPELL_SHOOT if fighter.cast_slot == slot and fighter.cast_fired else SPELL_ENTER
	return "Cast_Forward"

static func play_cast_anim(fighter: FighterController) -> void:
	var clip: String = skill_clip(fighter, fighter.cast_slot)
	var rate: float = 1.05
	var duration: float = maxf(fighter.cast_duration, 0.01)
	var clip_len: float = get_clip_length(fighter.anim_player, clip)
	if clip == "Skill_Q" or (fighter.cast_slot == CombatIds.SLOT_F and clip == "Domain_Pose"):
		# 原生片连续播至收势，释放帧只由 cast_elapsed 判定。
		rate = clip_len / duration
		if clip == "Skill_Q" and fighter.char_id in [CombatIds.CHAR_WHALE, CombatIds.CHAR_GEMINI]:
			# 连射首击在原片 7/28 处，比另两人的 8/26、9/29 早，放缓起手后平滑追齐。
			rate *= lerpf(0.80, 1.10, smoothstep(0.22, 0.44, fighter.cast_elapsed / duration))
	elif clip == SWORD_CLIP or clip == DOMAIN_RAISE_CLIP:
		rate = clampf(clip_len / duration, 0.85, 2.40) if clip_len > 0.0 else 1.05
	elif clip == SPELL_ENTER:
		rate = clip_len * 0.90 / maxf(fighter.cast_release_at, 0.01)
	elif clip == SPELL_SHOOT:
		rate = clip_len * 0.96 / maxf(fighter.cast_duration - fighter.cast_release_at, 0.01)
	elif fighter.cast_fired:
		rate = lerpf(1.35, 0.92, smoothstep(0.16, 0.28, fighter.cast_elapsed - fighter.cast_release_at))
	if fighter.cast_slot == CombatIds.SLOT_Q:
		rate = minf(rate, 2.40 if clip == SWORD_CLIP else 2.30)
	var is_start: bool = fighter.cast_elapsed == 0.0
	play_anim(fighter, clip, 0.065, rate, is_start)
	if is_start and clip == SWORD_CLIP and clip_len > 0.0 and fighter.anim_cur == clip and is_instance_valid(fighter.anim_player):
		# Claude 快刃跳过前 14% 冗长起手，使挥斩峰值精准对齐释放帧。
		fighter.anim_player.seek(clip_len * 0.14, false)


static func play_hit_reaction_anim(fighter: FighterController, pose_key: String,
		speed_scale: float = 1.0, restart: bool = true) -> void:
	var canonical: String = HitPose.normalize_pose_key(pose_key)
	match canonical:
		HitPose.KEY_BEAM, HitPose.KEY_GUARD:
			return
		HitPose.KEY_KNOCKDOWN:
			play_anim(fighter, "Knockdown", 0.055, minf(speed_scale, 0.78), restart)
		HitPose.KEY_GROUND_LIE:
			play_anim(fighter, "Ground_Lie", 0.12, 0.16, false)
		HitPose.KEY_GETUP:
			play_anim(fighter, "Getup", 0.10, clampf(speed_scale, 0.75, 1.25), restart)
		HitPose.KEY_GUT_FOLD:
			play_anim(fighter, "Hit_Gut", 0.035, speed_scale, restart)
		HitPose.KEY_SHOCKWAVE:
			play_anim(fighter, "Hit_Shockwave", 0.035, speed_scale, restart)
		HitPose.KEY_LAUNCH:
			play_anim(fighter, "Hit_Launch", 0.04, speed_scale, restart)
		HitPose.KEY_PULL:
			play_anim(fighter, "Hit_Pull", 0.04, speed_scale, restart)
		_:
			play_anim(fighter, "Hit_Light", 0.035, speed_scale, restart)
