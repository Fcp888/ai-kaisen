extends RefCounted
## 操作扇面。构建与触控命中测试共用同一组圆盘，更新技能时不重建节点。

const SkillDisc = preload("res://scripts/ui/hud/SkillDisc.gd")
const HudMeters = preload("res://scripts/ui/hud/HudMeters.gd")
const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")
const SLOT_ACTIONS := {"Q": "skill_q", "E": "skill_e", "R": "skill_r", "F": "skill_f"}

static func build(layer: Control, skill_cards: Dictionary) -> SkillDisc:
	# ── 右下角：火影 / 异人之下风「普攻大圆盘 + 扇形卫星圆盘 + 上方领域盘」 ──
	# 以普攻圆心为扇形圆心，Q/E/R 沿 -175° / -132° / -90°（半径 140px）扇形展开；
	# E 位于 -132°，领域盘 F 位于 E 的外上方（-112°，半径 228px），形成「招牌大招在上方、下放技 E」层次。
	# 所有圆盘 MOUSE_FILTER_IGNORE，不吞任何鼠标普攻/右键/视角输入，保持 PC 键鼠零干扰。
	skill_cards.clear()
	var fan_base := Vector2(-84.0, -86.0)
	var orbit := 140.0

	# 大招 · 领域圆盘（直径 78px，金环双层边框；位于 E 正上方偏外）
	var f_center := fan_base + Vector2(cos(deg_to_rad(-112.0)), sin(deg_to_rad(-112.0))) * 228.0
	_make_fan_disc(skill_cards, layer, "F", 78.0, f_center, Color(0.94, 0.76, 0.32), Color(1.0, 0.92, 0.66), Color(0.13, 0.10, 0.06, 0.93))

	# Q / E / R 三枚中号技能圆盘（直径 68px）
	var slot_specs := [
		{"slot": "Q", "deg": -175.0, "acc": Color(0.38, 0.86, 1.0), "acc2": Color(0.38, 0.86, 1.0), "bg": Color(0.05, 0.16, 0.25, 0.93)},
		{"slot": "E", "deg": -132.0, "acc": Color(0.44, 0.86, 1.0), "acc2": Color(1.0, 0.56, 0.46), "bg": Color(0.07, 0.16, 0.23, 0.93)},
		{"slot": "R", "deg": -90.0, "acc": Color(0.73, 0.53, 1.0), "acc2": Color(0.34, 0.92, 0.90), "bg": Color(0.11, 0.08, 0.22, 0.93)},
	]
	for spec_v in slot_specs:
		var spec: Dictionary = spec_v
		var skey := str(spec["slot"])
		var sdeg := float(spec["deg"])
		var scenter := fan_base + Vector2(cos(deg_to_rad(sdeg)), sin(deg_to_rad(sdeg))) * orbit
		_make_fan_disc(skill_cards, layer, skey, 68.0, scenter, spec["acc"], spec["acc2"], spec["bg"])

	# 普攻大圆盘（直径 96px，深青金双环，置于扇形圆心基准位）
	var melee_disc := SkillDisc.new(96.0, Color(0.34, 0.88, 0.79), Color(0.88, 0.74, 0.36), Color(0.05, 0.17, 0.19, 0.94))
	melee_disc.name = "MeleeDisc"
	melee_disc.slot_id = "attack"
	melee_disc.is_melee = true
	melee_disc.style.set_border_width_all(3)
	_place_fan_disc(layer, melee_disc, fan_base, 96.0)
	melee_disc.sync_now()
	return melee_disc

static func _place_fan_disc(parent_ctrl: Control, disc: SkillDisc, center_off_from_br: Vector2, d: float) -> void:
	if disc.get_parent() != parent_ctrl:
		parent_ctrl.add_child(disc)
	disc.custom_minimum_size = Vector2(d, d)
	disc.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	disc.offset_left = center_off_from_br.x - d * 0.5
	disc.offset_right = center_off_from_br.x + d * 0.5
	disc.offset_top = center_off_from_br.y - d * 0.5
	disc.offset_bottom = center_off_from_br.y + d * 0.5
	disc._layout_labels()

static func _make_fan_disc(skill_cards: Dictionary, parent_ctrl: Control, slot: String, d: float, center_off: Vector2, acc: Color, acc2: Color, bg: Color) -> SkillDisc:
	var disc := SkillDisc.new(d, acc, acc2, bg)
	disc.name = "SkillDisc_%s" % slot
	disc.slot_id = slot
	disc.is_ult = (slot == "F")
	_place_fan_disc(parent_ctrl, disc, center_off, d)
	skill_cards[slot] = {
		"panel": disc,
		"style": disc.style,
		"title": disc.title,
		"sub": disc.sub,
		"key_label": disc.key_label,
		"disc": disc,
		"full_name": "",
	}
	return disc

## 触控模式技能盘战斗微标：普攻=连击；Q/E/R=蓝耗（如 16蓝）；F=满能可展开 / 充能中 100能
static func touch_disc_text(slot: String, cost: float, disc: SkillDisc = null) -> String:
	if slot == "attack":
		return "连击"
	if slot == "F":
		if is_instance_valid(disc) and disc.ult_full and not disc.silenced and disc.cd_value <= 0.01:
			return "可展开"
		return "100能"
	var c := int(round(cost))
	return ("%d蓝" % c) if c > 0 else "技能"

## 小键位胶囊紧凑文本：动态读取 KeybindManager，如 [小4/左]、小5、小7、小6
static func format_disc_keys(action: String, max_items: int = 1) -> String:
	var s := KeybindManager.format_action_compact(action, max_items)
	return s.replace("左键", "左").replace("右键", "右").replace("中键", "中")

## 技能短名排版：4 字技能名按 2×2 对称两行排布（如「思维 / 水弹」），过长名自动截断保护不越出圆盘
static func _format_skill_name(raw: String) -> String:
	var s := raw.strip_edges()
	if s.length() <= 3:
		return s
	if s.length() <= 6:
		var cut := 2 if s.length() == 4 else int(ceil(float(s.length()) * 0.5))
		return s.substr(0, cut) + "\n" + s.substr(cut)
	return s.substr(0, 2) + "\n" + s.substr(2, 3)

static func refresh_labels(skill_cards: Dictionary, char_info: Dictionary, bound_char_id: String, touch_enabled: bool) -> void:
	var fallback_names := {"Q": "技能一", "E": "技能二", "R": "技能三", "F": "领域"}
	for slot: String in ["Q", "E", "R", "F"]:
		if not skill_cards.has(slot):
			continue
		var card: Dictionary = skill_cards[slot]
		var action: String = str(SLOT_ACTIONS.get(slot, ""))
		var disc: SkillDisc = card.get("disc") as SkillDisc

		var full_name := str(fallback_names.get(slot, slot))
		var cd_max := 8.0
		var sd: Dictionary = {}
		if not char_info.is_empty():
			var skills: Dictionary = char_info.get("skills", {})
			sd = skills.get(slot, {})
			full_name = str(sd.get("name", full_name))
			cd_max = float(sd.get("cd", 8.0))
		var key_txt := format_disc_keys(action, 1)
		if touch_enabled:
			key_txt = touch_disc_text(slot, float(sd.get("cost", 0.0)), disc)
		if disc != null:
			disc.key_text = key_txt
		var key_lb: Label = card.get("key_label") as Label
		if key_lb != null:
			key_lb.text = key_txt
		card["full_name"] = full_name
		if disc != null:
			disc.skill_name = "领域" if slot == "F" else _format_skill_name(full_name)
			if slot == "E" or slot == "R":
				var tooltip_name := full_name
				if slot == "E":
					var label := full_name
					if not char_info.is_empty():
						label = str(Feel.get_skill_profile(bound_char_id, slot).get("label", full_name))
					disc.ready_name = _format_skill_name(label)
					if label != full_name and not label.is_empty():
						tooltip_name += "（%s）" % label
				disc.tooltip_text = "%s · %s" % [format_disc_keys(action, 2), tooltip_name]
				disc.mouse_filter = Control.MOUSE_FILTER_IGNORE if touch_enabled else Control.MOUSE_FILTER_PASS
			disc.base_cd = maxf(cd_max, 0.5) if is_finite(cd_max) else 0.5
			disc.cd_total = maxf(disc.base_cd, disc.cd_value)
			disc.sync_now()

static func update_skills(skill_cards: Dictionary, me: FighterController, delta: float, ui_time: float, touch_enabled: bool, can_show_ready: bool) -> bool:
	var ult_ready: bool = false
	var silence: bool = me.silence_timer > 0.0
	var skills_now: Dictionary = GameState.get_char(me.char_id).get("skills", {})
	for slot: String in ["Q", "E", "R", "F"]:
		if not skill_cards.has(slot):
			continue
		var card: Dictionary = skill_cards[slot]
		var disc: SkillDisc = card.get("disc") as SkillDisc
		if disc == null:
			continue
		var cd: float = float(me.cooldowns.get(slot, 0.0))
		cd = maxf(cd, 0.0) if is_finite(cd) else 0.0
		var sd: Dictionary = skills_now.get(slot, {})
		var cost: float = float(sd.get("cost", 0.0))
		disc.update_cooldown(cd, delta, slot != "F")
		disc.cd_total = maxf(disc.base_cd, cd)
		disc.silenced = silence
		disc.mp_enough = me.mp >= cost
		if slot == "F":
			var ult_req := float(sd.get("ult_req", 100.0))
			if not is_finite(ult_req) or ult_req <= 0.0:
				ult_req = 100.0
			var charge := HudMeters.meter_value(me.ult, me.max_ult)
			disc.ult_ratio = charge / HudMeters.meter_max(me.max_ult)
			disc.ult_full = charge >= ult_req
			disc.critical_ult = me.hp > 0.0 and me.hp < me.max_hp * 0.28 and me.ult >= 100.0
			if can_show_ready:
				# 与领域盘冷却/封禁状态联动：满能且冷却归零、未封禁可释放时才点亮触控外环
				ult_ready = disc.ult_full and cd <= 0.01 and not silence and not me.is_dead
		if touch_enabled:
			# 触控微标随战况实时刷新：Q/E/R 蓝耗，F 满能「可展开」/ 充能中「100能」
			var touch_txt := touch_disc_text(slot, cost, disc)
			if disc.key_text != touch_txt:
				disc.key_text = touch_txt
		disc.anim_time = ui_time
		disc.tick_visuals()
	return ult_ready

## 换局只清空冷却与大招缓存，不提前刷新蓝耗和绘制状态。
static func reset_cooldowns(skill_cards: Dictionary) -> void:
	for card: Dictionary in skill_cards.values():
		var disc := card.get("disc") as SkillDisc
		if is_instance_valid(disc):
			_reset_disc(disc, 0.0)

## 本地角色离场后仍按 Q / E / R / F 的顺序更新显示。
static func clear_visuals(skill_cards: Dictionary, delta: float, ui_time: float) -> void:
	for slot: String in ["Q", "E", "R", "F"]:
		if not skill_cards.has(slot):
			continue
		var disc: SkillDisc = skill_cards[slot].get("disc") as SkillDisc
		if disc != null:
			_reset_disc(disc, delta)
			disc.mp_enough = true
			disc.anim_time = ui_time
			disc.tick_visuals()

static func _reset_disc(disc: SkillDisc, delta: float) -> void:
	disc.update_cooldown(0.0, delta, false)
	disc.ult_ratio = 0.0
	disc.ult_full = false
	disc.critical_ult = false
	disc.silenced = false

static func sync_touch_rects(touch_controls: MobileTouchControls, fan_layer: Control, melee_disc: SkillDisc, skill_cards: Dictionary) -> void:
	var discs: Dictionary = {}
	if melee_disc != null and is_instance_valid(melee_disc):
		discs["attack"] = melee_disc
	for slot in ["Q", "E", "R", "F"]:
		if not skill_cards.has(slot):
			continue
		var d: SkillDisc = skill_cards[slot].get("disc") as SkillDisc
		if d != null and is_instance_valid(d):
			discs[str(SLOT_ACTIONS.get(slot, slot))] = d
	var transform := touch_controls.get_global_transform_with_canvas()
	if not transform.is_finite() or is_zero_approx(transform.determinant()):
		touch_controls.set_skill_disc_rects({})
		return
	var inv := transform.affine_inverse()
	var rects: Dictionary = {}
	for action_key in discs:
		var disc: SkillDisc = discs[action_key]
		# 命中范围跟随安全区和扇面缩放，冷却结束的弹跳不改变热区。
		var diameter := disc.diameter * fan_layer.scale.x
		var center_local: Vector2 = inv * (disc.get_global_transform_with_canvas() * (disc.size * 0.5))
		rects[str(action_key)] = Rect2(center_local - Vector2(diameter, diameter) * 0.5, Vector2(diameter, diameter))
	touch_controls.set_skill_disc_rects(rects)
