extends RefCounted
## HUD 每帧状态同步：血蓝大招条、技能盘、连击伤害与衰减、状态/领域徽章、全屏暗角与雷达可见性。

const CombatHealthBar = preload("res://scripts/ui/hud/CombatHealthBar.gd")
const SlantedMeterBar = preload("res://scripts/ui/hud/SlantedMeterBar.gd")
const SkillDisc = preload("res://scripts/ui/hud/SkillDisc.gd")
const MinimapRadar = preload("res://scripts/ui/hud/MinimapRadar.gd")
const HudMeters = preload("res://scripts/ui/hud/HudMeters.gd")
const HudRoster = preload("res://scripts/ui/hud/HudRoster.gd")
const HudSkillFan = preload("res://scripts/ui/hud/HudSkillFan.gd")
const HudTopBar = preload("res://scripts/ui/hud/HudTopBar.gd")
const HudScreenEffects = preload("res://scripts/ui/hud/HudScreenEffects.gd")
const HudCombo = preload("res://scripts/ui/hud/HudCombo.gd")

const HIT_DIRECTION_MAX := 4
const HIT_DIRECTION_DURATION := 0.48

## 复用 Range 实际显示值作缓存。先改上限再比较当前值，避免上限缩小时重复钳制。
static func sync_meter(bar: ProgressBar, amount: float, limit: float) -> bool:
	if bar.value == amount and bar.max_value == limit:
		return false
	var maximum: float = HudMeters.meter_max(limit)
	var changed: bool = bar.max_value != maximum
	if changed:
		bar.max_value = maximum
	var next: float = HudMeters.meter_value(amount, limit)
	if bar.step > 0.0:
		next = clampf(snappedf(next, bar.step), 0.0, maximum)
	if bar.value != next:
		bar.value = next
		changed = true
	return changed

static func sync_resource_bar(bar: ProgressBar, amount: float, limit: float) -> void:
	var changed: bool = sync_meter(bar, amount, limit)
	var meter: SlantedMeterBar = bar as SlantedMeterBar
	if meter == null:
		return
	# 静止的斜槽保留绘制命令，只有满能扫光需要子控件逐帧重绘。
	var sweeping: bool = meter.sweep_enabled and meter.value >= 100.0
	if meter.is_processing() != sweeping:
		meter.set_process(sweeping)
	if changed and not sweeping:
		meter.queue_redraw()

static func update_bars(hud: Variant, delta: float) -> void:
	var p1: FighterController = hud.p1
	var p2: FighterController = hud.p2
	if is_instance_valid(p1):
		sync_resource_bar(hud.p1_mp, p1.mp, p1.max_mp)
		sync_resource_bar(hud.p1_ult, p1.ult, p1.max_ult)
		sync_hp_visual_state(hud, p1, hud.p1_hp, hud.p1_hp_ghost, true)
		var ko1: int = int(p1.is_dead or p1.hp <= 0.0)
		if hud._left_state.ko != ko1:
			hud._left_state.ko = ko1
			HudRoster.sync_top_bar_ko(hud.p1_name.get_parent() as Control, hud.p1_name, [hud.p1_hp, hud.p1_mp, hud.p1_ult], p1, hud._p1_base_title)
	if is_instance_valid(p2):
		sync_resource_bar(hud.p2_ult, p2.ult, p2.max_ult)
		sync_hp_visual_state(hud, p2, hud.p2_hp, hud.p2_hp_ghost, false)
		var ko2: int = int(p2.is_dead or p2.hp <= 0.0)
		if hud._right_state.ko != ko2:
			hud._right_state.ko = ko2
			HudRoster.sync_top_bar_ko(hud.p2_name.get_parent() as Control, hud.p2_name, [hud.p2_hp, hud.p2_ult], p2, hud._p2_base_title)

	var me: FighterController = hud._valid_local_fighter()
	if not hud._plates.is_empty():
		var vp: Viewport = hud.get_viewport()
		var cam: Camera3D = vp.get_camera_3d() if vp != null else null
		HudRoster.update_plates(hud._plate_layer, hud._plates, cam, hud.result_panel.visible)
	if hud._spectator_hint != null and hud._spectator_hint.visible:
		hud._layout_spectator_hint()
	var stamina_bar: ProgressBar = hud.stamina_bar
	if stamina_bar != null:
		var has_stamina: bool = me != null and is_instance_valid(me.parkour)
		var stamina: float = me.parkour.stamina if has_stamina else 100.0
		if stamina_bar.visible != (stamina < 99.0) or (stamina_bar.visible and stamina_bar.value != stamina):
			HudMeters.update_stamina(stamina_bar, hud._stamina_fill, stamina)
	if not hud.extra_bars.is_empty():
		HudRoster.update_extra_bars(hud.extra_bars, me, hud._is_locked_ui, delta)

## 格斗血条状态同步：护盾青白细框 / 濒死满能量「反杀领域!」徽标，并同步兼容字段残影值（真实残影在血条内部绘制）
static func sync_hp_visual_state(hud: Variant, f: FighterController, hp_bar: ProgressBar, ghost_bar: ProgressBar, is_p1: bool) -> void:
	var changed: bool = sync_meter(hp_bar, f.hp, f.max_hp)
	var cb: CombatHealthBar = hp_bar as CombatHealthBar
	if cb == null:
		return
	var shield: bool = f.shield_timer > 0.0
	var critical: bool = f.hp > 0.0 and f.hp < f.max_hp * 0.28 and f.ult >= 100.0
	if cb.shield_active != shield or cb.critical_ult_ready != critical:
		cb.shield_active = shield
		cb.critical_ult_ready = critical
		changed = true
	# 掉血、复活、重绑先让子控件采样一帧。残影悬停和回血高光都要跑到收尾。
	var animating: bool = changed or shield or cb.value < cb.max_value * CombatHealthBar.NEAR_DEATH_RATIO \
		or cb.ghost_value < 0.0 or cb.ghost_value > cb.value + 0.01 or cb.heal_flash > 0.0 \
		or cb.hit_flash > 0.0 or cb.burst_display_left > 0.0 or cb.shake_offset != Vector2.ZERO
	if cb.is_processing() != animating:
		cb.set_process(animating)
	if is_p1:
		hud.p1_ghost_val = cb.ghost_value
	else:
		hud.p2_ghost_val = cb.ghost_value
	if is_instance_valid(ghost_bar):
		sync_meter(ghost_bar, maxf(cb.ghost_value, 0.0), cb.max_value)
		if ghost_bar.visible:
			ghost_bar.hide()

static func update_combo_damage(hud: Variant) -> void:
	var me: FighterController = hud._valid_local_fighter()
	if me == null:
		hud._combo_dmg_prop_count = 0
		if hud._combo_dmg_count != 0 or hud._combo_dmg_label.visible:
			sync_combo_damage(hud, 0)
		return
	# 信号和属性可能分两帧到达。保留信号给出的段数，持续伤害另按累计值采样。
	if me.combo_count != hud._combo_dmg_prop_count:
		hud._combo_dmg_prop_count = me.combo_count
		sync_combo_damage(hud, me.combo_count)
	elif hud._combo_dmg_count == 0:
		hud._combo_damage_base = me.total_damage_dealt
	elif hud._combo_dmg_count >= 2 and hud._combo_damage != maxf(0.0, me.total_damage_dealt - hud._combo_damage_base):
		sync_combo_damage(hud, hud._combo_dmg_count)

static func reset_combo_damage_state(hud: Variant) -> void:
	var total: float = 0.0
	var local_f: FighterController = hud._local_fighter
	if is_instance_valid(local_f):
		total = local_f.total_damage_dealt
		hud._combo_dmg_prop_count = int(local_f.combo_count)
	else:
		hud._combo_dmg_prop_count = 0
	hud._combo_damage = 0.0
	hud._combo_damage_base = total
	hud._combo_dmg_count = 0
	hud._combo_dmg_bounce_count = 0
	sync_combo_damage(hud, 0)

## 连段伤害副栏：以本段首次命中前的 total_damage_dealt 为基线，自动涵盖普攻、技能与领域持续伤害。
static func sync_combo_damage(hud: Variant, count: int) -> void:
	var dmg_label: Label = hud._combo_dmg_label
	if dmg_label == null or not is_instance_valid(dmg_label):
		return
	var me: FighterController = hud._local_fighter
	var has_me: bool = me != null and is_instance_valid(me)
	var cur_total: float = me.total_damage_dealt if has_me else 0.0
	var prev_count: int = hud._combo_dmg_count
	hud._combo_dmg_count = count
	var combo_view: HudCombo = hud._combo_view
	if count < 2 or not has_me:
		if count < 1 or prev_count >= 2 or not has_me:
			hud._combo_damage_base = cur_total
		hud._combo_damage = 0.0
		hud._combo_dmg_bounce_count = count
		if hud._combo_dmg_tween != null or dmg_label.visible:
			combo_view.hide_damage(hud._combo_dmg_tween)
			hud._combo_dmg_tween = null
		return

	var damage: float = maxf(0.0, cur_total - float(hud._combo_damage_base))
	var bounce: bool = count > int(hud._combo_dmg_bounce_count)
	var refresh: bool = bounce or not dmg_label.visible or roundi(float(hud._combo_damage)) != roundi(damage)
	hud._combo_damage = damage
	if not refresh:
		return
	if bounce:
		hud._combo_dmg_bounce_count = count
	hud._combo_dmg_tween = combo_view.show_damage(hud, hud._combo_damage, bounce, hud._combo_dmg_tween)

## 连击衰减条每帧平滑走表：跟随 FighterVitals 的 combo_decay 倒计时；
## 角色无效或连击已断（<2）时归零隐藏，由 show_count/show_damage 在起手时重启窗口。
static func sync_combo_decay(hud: Variant) -> void:
	var combo_view: HudCombo = hud._combo_view
	if combo_view == null:
		return
	var me: FighterController = hud._valid_local_fighter()
	var decay: float = me.combo_decay if me != null and me.combo_count >= 2 else 0.0
	if decay > 0.0 or combo_view.decay_bar.visible:
		combo_view.sync_decay(decay, false)

## 扇面的冷却、就绪闪光、领域呼吸仍逐帧更新。静止的盘保留已有绘制命令。
static func update_skill_discs(hud: Variant, me: FighterController, delta: float, can_show_ready: bool) -> bool:
	var live: bool = can_show_ready and not me.is_dead and me.hp > 0.0
	var silenced: bool = me.silence_timer > 0.0
	var charge: float = HudMeters.meter_value(me.ult, me.max_ult)
	var pending: Dictionary = hud._pending_skills
	var skill_cards: Dictionary = hud.skill_cards
	var skill_costs: Dictionary = hud._skill_costs
	var fan_dirty: bool = hud._fan_dirty
	var last_charge: float = hud._last_charge
	pending.clear()
	for slot: String in HudSkillFan.SLOT_ACTIONS:
		var card: Dictionary = skill_cards[slot]
		var disc: SkillDisc = card["disc"]
		var cd: float = float(me.cooldowns.get(slot, 0.0))
		var enough: bool = me.mp >= float(skill_costs[slot])
		if fan_dirty or disc.cd_value != cd or disc.ready_left > 0.0 \
				or disc.silenced != silenced or disc.mp_enough != enough or disc.ready_enabled != live \
				or (disc.is_ult and (disc.ult_full or charge != last_charge)):
			pending[slot] = card
	hud._last_charge = charge
	hud._fan_dirty = false
	# HudSkillFan 在处理 Q 时已同步移动资源。未刷新 Q 时也要响应每一帧的跳闪取消窗口。
	if not pending.has("Q"):
		sync_touch_movement_state(hud)
	if pending.is_empty():
		return false
	return HudSkillFan.update_skills(pending, me, delta, float(hud.ui_time), bool(hud._touch_mode_enabled), can_show_ready)

static func update_skills(hud: Variant, delta: float) -> void:
	var me: FighterController = hud._valid_local_fighter()
	var ult_ready: bool = false
	var is_critical_ult: bool = false
	var melee_disc: SkillDisc = hud.melee_disc
	if me != null:
		hud._skills_cleared = false
		var touch_ult_id: String = hud._touch_ult_char_id
		var touch_ult_f: FighterController = hud._touch_ult_fighter
		var bound_id: String = hud._bound_char_id
		var ult_char_switched: bool = (not touch_ult_id.is_empty() and me.char_id != touch_ult_id) or (touch_ult_f != null and me != touch_ult_f) or me.char_id != bound_id
		hud._touch_ult_fighter = me
		hud._touch_ult_char_id = me.char_id
		if me.char_id != bound_id:
			hud._refresh_keybind_labels()

		# 普攻出招 / 连击高亮反馈：每次新一段起手与连击命中触发金青闪光与扩散锐环
		var in_atk: bool = me.state_name == "attack"
		if in_atk and (str(hud._melee_prev_state) != "attack" or me.attack_step != int(hud._melee_prev_step)):
			hud._melee_flash = 1.0
		hud._melee_prev_state = me.state_name
		hud._melee_prev_step = me.attack_step
		hud._melee_flash = maxf(0.0, float(hud._melee_flash) - delta * 3.6)
		if melee_disc != null:
			var flash: float = maxf(float(hud._melee_flash), 0.45 if in_atk else 0.0)
			var active: bool = in_atk or me.attack_combo_window > 0.0
			if bool(hud._fan_dirty) or melee_disc.attack_flash != flash or melee_disc.melee_active != active or melee_disc.melee_step != me.attack_step:
				melee_disc.attack_flash = flash
				melee_disc.melee_active = active
				melee_disc.melee_step = me.attack_step
				melee_disc.anim_time = float(hud.ui_time)
				melee_disc.tick_visuals()
		var can_show_ready: bool = not ult_char_switched and not bool(hud._cinematic) and (hud.result_panel == null or not hud.result_panel.visible)
		ult_ready = update_skill_discs(hud, me, delta, can_show_ready)
		is_critical_ult = ult_ready and me.hp > 0.0 and me.hp < me.max_hp * 0.28
	else:
		if bool(hud._skills_cleared):
			return
		hud._skills_cleared = true
		hud._fan_dirty = true
		hud._touch_ult_fighter = null
		hud._touch_ult_char_id = ""
		hud._melee_flash = 0.0
		hud._melee_prev_state = ""
		hud._melee_prev_step = 0
		if melee_disc != null:
			melee_disc.attack_flash = 0.0
			melee_disc.melee_active = false
			melee_disc.anim_time = float(hud.ui_time)
			melee_disc.tick_visuals()
		HudSkillFan.clear_visuals(hud.skill_cards, delta, float(hud.ui_time))

	if is_instance_valid(hud.touch_controls):
		hud.touch_controls.set_ult_ready_state(ult_ready, is_critical_ult)

## 每帧把本机角色的跳/闪资源与可用态同步给手机触控层（豆点与「空闪」字样只读真实状态）。
## 角色无效时回落安全默认：豆点归零、跳闪灰置、非滞空。
static func sync_touch_movement_state(hud: Variant) -> void:
	var readout: HudSkillFan.MovementReadout = hud._movement_readout
	var tc: MobileTouchControls = hud.touch_controls
	if not is_instance_valid(readout) or not is_instance_valid(tc):
		return
	readout.sync(hud._valid_local_fighter(), bool(hud._touch_mode_enabled))
	if readout.visible:
		# 桌面预览也复用同一次判定。触控和阵亡清零已经由 MovementReadout 直接转发。
		tc.set_movement_state(readout.jumps, readout.dashes, readout.can_jump, readout.can_dodge, readout.airborne)

static func update_status_badges(hud: Variant) -> void:
	sync_status(hud.p1_status_badge, hud.p1, hud._left_state)
	sync_status(hud.p2_status_badge, hud.p2, hud._right_state)

static func sync_status(badge: PanelContainer, fighter: FighterController, state: Variant) -> void:
	var ticks: Vector3i = Vector3i.ZERO
	if is_instance_valid(fighter) and not fighter.is_dead and fighter.hp > 0.0:
		ticks = Vector3i(
			roundi(fighter.silence_timer * 10.0) if fighter.silence_timer > 0.05 else 0,
			roundi(fighter.overload_timer * 10.0) if fighter.overload_timer > 0.05 else 0,
			roundi(fighter.shield_timer * 10.0) if fighter.shield_timer > 0.05 else 0)
	if state.status == ticks and badge.visible == (ticks != Vector3i.ZERO):
		return
	state.status = ticks
	HudTopBar.update_status_badge(badge, fighter)

## 按真实槽位匹配顶部两名角色，兼容联机视角和重新排序的 HUD。
static func set_domain_badge(hud: Variant, slot: int, text: String, col: Color, time_left: float, barrier_tag: String) -> void:
	var badge: PanelContainer
	var state: Variant
	var p1: FighterController = hud.p1
	var p2: FighterController = hud.p2
	if is_instance_valid(p1) and p1.fighter_slot == slot:
		badge = hud.p1_domain_badge
		state = hud._left_state
	elif is_instance_valid(p2) and p2.fighter_slot == slot:
		badge = hud.p2_domain_badge
		state = hud._right_state
	else:
		return
	# 1.25 秒的预警配色与 0.1 秒文本各自判断。清空后同一帧重开也要恢复可见性。
	var tenths: int = roundi(time_left * 10.0) if time_left >= 0.0 else -1
	var urgent: bool = time_left > 0.0 and time_left <= 1.25
	if state.domain_text == text and state.domain_tag == barrier_tag and state.domain_color == col \
			and state.domain_tenths == tenths and state.domain_urgent == urgent and badge.visible == (not text.is_empty()):
		return
	state.domain_text = text
	state.domain_tag = barrier_tag
	state.domain_color = col
	state.domain_tenths = tenths
	state.domain_urgent = urgent
	HudTopBar.update_domain_badge(badge, text, col, time_left, barrier_tag)

static func set_screen_fx(hud: Variant, fx_type: String, intensity: float) -> void:
	var mode: int = HudScreenEffects.mode_for(fx_type)
	var strength: float = clampf(intensity, 0.0, 1.0) if mode != 0 else 0.0
	if mode == int(hud.fx_mode) and mode != 3 and strength == float(hud.fx_intensity):
		return
	hud.fx_mode = mode
	hud.fx_intensity = strength
	if mode == 3:
		hud.fx_flash_left = 0.2
	var show_fx: bool = mode != 0 and strength > 0.001
	if hud.fx_rect.visible != show_fx:
		hud.fx_rect.visible = show_fx

static func update_screen_fx(hud: Variant, delta: float) -> void:
	# 全屏氛围暗角驱动
	var mode: int = hud.fx_mode
	if mode != 0:
		hud.fx_time = float(hud.fx_time) + delta
		var intensity: float = hud.fx_intensity
		if mode == 3:
			# 大招速度线闪烁：0.2s 柔和衰减
			var left: float = float(hud.fx_flash_left) - delta
			hud.fx_flash_left = left
			intensity = clampf(left / 0.2, 0.0, 1.0)
			if left <= 0.0:
				mode = 0
				intensity = 0.0
			hud.fx_mode = mode
			hud.fx_intensity = intensity
		var fx_mat: ShaderMaterial = hud.fx_mat
		if int(hud._fx_sent_mode) != mode:
			hud._fx_sent_mode = mode
			fx_mat.set_shader_parameter("u_mode", mode)
		if float(hud._fx_sent_intensity) != intensity:
			hud._fx_sent_intensity = intensity
			fx_mat.set_shader_parameter("u_intensity", intensity)
		fx_mat.set_shader_parameter("u_time", float(hud.fx_time))
		var show_fx: bool = mode != 0 and intensity > 0.001
		if hud.fx_rect.visible != show_fx:
			hud.fx_rect.visible = show_fx

static func update_edges(hud: Variant, delta: float) -> void:
	var me: FighterController = hud._local_fighter
	var result_vis: bool = hud.result_panel.visible
	var active: bool = is_instance_valid(me) and not me.is_dead and not result_vis
	var low: bool = active and me.hp > 0 and me.hp < me.max_hp * 0.25
	var urgency: float = move_toward(float(hud._urgency), 1.0 if low else 0.0, delta * 5.0)
	hud._urgency = urgency
	var show_warning: bool = active and (urgency > 0.0 or hud.all_fighters.size() > 2)
	HudScreenEffects.update_edges(hud._edges, hud._hit_directions, delta, show_warning, result_vis)

## 受击来袭方向屏边指示：投影攻击源水平方向到屏幕平面角度，最多 4 条，0.48s 线性淡出。
static func show_hit_direction(hud: Variant, attacker_world_pos: Vector3, heavy: bool) -> void:
	if not attacker_world_pos.is_finite() or (hud.result_panel != null and hud.result_panel.visible):
		return
	var dirs: Array[Dictionary] = hud._hit_directions
	dirs.append({
		"angle": hud._hit_direction_angle(attacker_world_pos),
		"remaining": HIT_DIRECTION_DURATION,
		"duration": HIT_DIRECTION_DURATION,
		"heavy": heavy,
		"source": attacker_world_pos,
	})
	while dirs.size() > HIT_DIRECTION_MAX:
		dirs.remove_at(0)
	if hud._edges != null:
		hud._edges.visible = true
		hud._edges.queue_redraw()

static func draw_edges(hud: Variant) -> void:
	var edges: Control = hud._edges
	HudScreenEffects.draw_urgency(edges, float(hud._urgency), float(hud.ui_time))
	if not hud._hit_directions.is_empty() and edges != null and (hud.result_panel == null or not hud.result_panel.visible):
		HudScreenEffects.draw_hit_directions(edges, hud._hit_directions, HIT_DIRECTION_DURATION)
	if hud.all_fighters.size() > 2 and is_instance_valid(hud._local_fighter):
		HudScreenEffects.draw_offscreen_enemies(edges, hud.all_fighters, hud._local_fighter, hud._lab)

## 雷达可见性：仅在满足显示条件且未被领域切入特写 / 结算卡遮挡时显示
static func refresh_minimap_visibility(hud: Variant) -> void:
	var minimap: MinimapRadar = hud._minimap
	if minimap == null:
		return
	var blocked: bool = bool(hud._cutin_dimmed) or (hud.result_panel != null and hud.result_panel.visible)
	var show_radar: bool = bool(hud._minimap_should_show) and not blocked
	if minimap.visible != show_radar:
		minimap.visible = show_radar
	if is_instance_valid(hud._lab):
		var lab_x: float = 44.0 + MinimapRadar.DIAMETER if bool(hud._touch_mode_enabled) and bool(hud._minimap_should_show) else 36.0
		if hud._lab.position.x != lab_x:
			hud._lab.position.x = lab_x
