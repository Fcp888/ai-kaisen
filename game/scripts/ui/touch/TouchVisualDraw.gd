extends RefCounted
## 触控层纯矢量绘制辅助（摇杆底盘与拇指球、技能盘按压涟漪与领域呼吸环、副动作圆形按钮与滞空/跳闪豆点）。

const TICK_DIRS: Array[Vector2] = [Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP]
const UNAVAILABLE_INK: Color = Color("#8497B5")

## 按下立刻压实内圈，松手后扩散圈在原热区内收尾。不会跨过跳闪之间的间隙。
static func draw_press(layer: CanvasItem, center: Vector2, radius: float, pad: float, ink: Color, held: bool, pulse: float) -> void:
	if held:
		layer.draw_arc(center, radius + pad * 0.32, 0.0, TAU, 56, Color("#FFF1BD"), 2.6, true)
	if pulse <= 0.0:
		return
	var wave_radius: float = radius + pad * (0.80 - 0.92 * pulse * pulse)
	var light: Color = ink.lerp(Color.WHITE, 0.58)
	layer.draw_arc(center, maxf(1.0, wave_radius), 0.0, TAU, 56, Color(light, pulse), 1.2 + 1.8 * pulse, true)

static func draw_stick(
	canvas: CanvasItem,
	stick_center: Vector2,
	stick_radius: float,
	knob_radius: float,
	touch_scale: float,
	stick_vec: Vector2,
	active_stick: bool,
) -> void:
	# 1) 左下虚拟摇杆底盘 + 方向高亮弧 + 拇指球
	canvas.draw_circle(stick_center, stick_radius + 4.0 * touch_scale, Color(0.015, 0.024, 0.048, 0.72), true, -1.0, true)
	canvas.draw_circle(stick_center, stick_radius, Color(0.045, 0.075, 0.145, 0.62), true, -1.0, true)
	var rim_col: Color = Color(0.45, 0.92, 1.0, 0.92) if active_stick else Color(0.88, 0.74, 0.38, 0.68)
	canvas.draw_arc(stick_center, stick_radius, 0.0, TAU, 64, rim_col, 2.0, true)
	canvas.draw_arc(stick_center, stick_radius * 0.48, 0.0, TAU, 48, Color(0.88, 0.74, 0.38, 0.24), 1.0, true)
	# 四向细刻度
	for dir: Vector2 in TICK_DIRS:
		canvas.draw_line(
			stick_center + dir * (stick_radius - 10.0 * touch_scale),
			stick_center + dir * (stick_radius - 2.0 * touch_scale),
			Color(0.95, 0.86, 0.58, 0.42),
			1.4,
			true,
		)
	# 推杆方向高亮弧
	if stick_vec.length_squared() > 0.0025:
		var ang: float = stick_vec.angle()
		canvas.draw_arc(stick_center, stick_radius + 1.5 * touch_scale, ang - 0.55, ang + 0.55, 24, Color(0.32, 0.95, 1.0, 0.95), 3.4, true)
	var knob_pos: Vector2 = stick_center + stick_vec * (stick_radius - knob_radius * 0.55)
	canvas.draw_circle(knob_pos, knob_radius + 3.0 * touch_scale, Color(0.01, 0.018, 0.036, 0.88), true, -1.0, true)
	var knob_fill: Color = Color(0.18, 0.44, 0.64, 0.88) if active_stick else Color(0.12, 0.19, 0.31, 0.84)
	canvas.draw_circle(knob_pos, knob_radius, knob_fill, true, -1.0, true)
	canvas.draw_arc(knob_pos, knob_radius, 0.0, TAU, 40, Color(0.96, 0.86, 0.52, 0.92), 2.0, true)
	canvas.draw_circle(knob_pos, 6.0 * touch_scale, Color(0.75, 0.98, 1.0, 0.90 if active_stick else 0.55), true, -1.0, true)

static func draw_disc_feedback(
	layer: CanvasItem,
	skill_hit_circles: Dictionary,
	held_counts: Dictionary,
	action_pulses: Dictionary,
	layout_scale: float,
	ult_ready: bool,
	ult_critical: bool,
	ult_pulse_time: float,
) -> void:
	# 2) 右下技能盘按压反馈涟漪（叠加在 HUD SkillDisc 外缘，不遮字）
	if not held_counts.is_empty() or not action_pulses.is_empty():
		for act_key: Variant in skill_hit_circles:
			if not held_counts.has(act_key) and not action_pulses.has(act_key):
				continue
			var info: Dictionary = skill_hit_circles[act_key]
			var c: Vector2 = info["center"]
			var pad: float = 10.0 * layout_scale
			var r: float = maxf(1.0, float(info["radius"]) - pad)
			var held: bool = held_counts.has(act_key)
			var pulse: float = float(action_pulses.get(act_key, 0.0))
			var ink: Color = Color("#FFD362") if str(act_key) == "skill_f" else Color("#73E2FF")
			draw_press(layer, c, r, pad, ink, held, pulse)

	# 2.1) 领域就绪外圈：暗金细底线 + 炽金呼吸环；濒死反杀切换为快节奏金红双环（纯锐线、无外发光）
	if ult_ready and skill_hit_circles.has("skill_f"):
		var ult_info: Dictionary = skill_hit_circles["skill_f"]
		var uc: Vector2 = ult_info["center"]
		var ur: float = float(ult_info["radius"])
		if ult_critical:
			var fast_phase: float = ult_pulse_time * TAU / 0.68
			var fast_wave: float = 0.5 + 0.5 * sin(fast_phase)
			var outer_wave: float = 0.5 + 0.5 * sin(fast_phase - 0.85)
			var outer_col: Color = Color(1.0, 0.24, 0.16).lerp(Color(1.0, 0.64, 0.24), outer_wave)
			outer_col.a = 0.62 + 0.34 * outer_wave
			layer.draw_arc(uc, ur + 0.8 + fast_wave * 1.4, 0.0, TAU, 96, Color(1.0, 0.85, 0.38, 0.64 + 0.32 * fast_wave), 2.2, true)
			layer.draw_arc(uc, ur + 4.6 + outer_wave * 2.2, 0.0, TAU, 96, outer_col, 2.0, true)
		else:
			var wave: float = 0.5 - 0.5 * cos(ult_pulse_time * TAU / 1.6)
			var gold_col: Color = Color(0.86, 0.64, 0.22).lerp(Color(1.0, 0.90, 0.54), wave)
			gold_col.a = 0.58 + 0.38 * wave
			layer.draw_arc(uc, ur + 0.4, 0.0, TAU, 96, Color(0.56, 0.40, 0.14, 0.48), 1.2, true)
			layer.draw_arc(uc, ur + 1.6 + wave * 2.2, 0.0, TAU, 96, gold_col, 1.8 + 0.6 * wave, true)

static func draw_actions(
	layer: CanvasItem,
	font: Font,
	aux_buttons: Array[Dictionary],
	held_counts: Dictionary,
	action_pulses: Dictionary,
	locked_visual: bool,
	jumps: int,
	dashes: int,
	can_jump: bool,
	can_dodge: bool,
	airborne: bool,
	max_jumps: int,
	max_air_dashes: int,
	aux_hit_padding: float,
) -> void:
	# 3) 3+1 副动作圆形触控按钮（闪避 / 跳跃 / 锁敌 / 切目标）
	for btn: Dictionary in aux_buttons:
		var act: String = str(btn["action"])
		var c: Vector2 = btn["center"]
		var r: float = float(btn["radius"])
		var acc: Color = btn["accent"]
		var held: bool = held_counts.has(act)
		var pulse: float = float(action_pulses.get(act, 0.0))
		var draw_r: float = r * (1.0 - 0.075 * maxf(pulse, 0.65 if held else 0.0))
		var txt: String = str(btn["label"])
		var pips: int = 0
		var stock: int = 0
		if act == "lock_toggle":
			txt = "锁" if locked_visual else "自"
			acc = Color(1.0, 0.84, 0.36) if locked_visual else Color(0.62, 0.72, 0.84)
		elif act == "jump":
			pips = max_jumps
			stock = jumps
			if not can_jump:
				acc = UNAVAILABLE_INK
		elif act == "dodge":
			if airborne:
				txt = "空闪"
				pips = max_air_dashes
				stock = dashes
			if not can_dodge:
				acc = UNAVAILABLE_INK

		layer.draw_circle(c, draw_r + 2.5, Color(0.01, 0.016, 0.032, 0.86), true, -1.0, true)
		var bg: Color = acc.darkened(0.66) if held else Color(0.05, 0.08, 0.15, 0.82)
		bg.a = 0.90 if held else 0.82
		layer.draw_circle(c, draw_r, bg, true, -1.0, true)
		layer.draw_arc(c, draw_r, 0.0, TAU, 40, acc, 2.2 if held else 1.8, true)
		draw_press(layer, c, r, aux_hit_padding, acc, held, pulse)
		var fs: int = maxi(8, roundi(draw_r * (0.50 if txt.length() > 1 else 0.59)))
		var base: Vector2 = Vector2(c.x - draw_r, c.y + fs * 0.36 - (draw_r * 0.12 if pips > 0 else 0.0))
		layer.draw_string_outline(font, base, txt, HORIZONTAL_ALIGNMENT_CENTER, draw_r * 2.0, fs, 3, Color(0.01, 0.02, 0.05, 0.95))
		layer.draw_string(font, base, txt, HORIZONTAL_ALIGNMENT_CENTER, draw_r * 2.0, fs, acc.lightened(0.45))
		for i: int in range(pips):
			var center: Vector2 = c + Vector2((float(i) - (pips - 1) * 0.5) * 0.32, 0.48) * draw_r
			var full: bool = i < stock
			layer.draw_circle(center, maxf(1.0, draw_r * 0.087), acc, full, -1.0 if full else 1.2, true)
