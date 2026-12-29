extends RefCounted
## 伤害和状态飘字共用扇形槽位、活跃上限和逐帧动画。


static func fan_axis(arena: ArenaMain) -> Vector3:
	# 沿镜头水平右方向展开扇面，任意机位下左右交错都落在屏幕横向。
	if ArenaMain._live(arena.camera):
		var cam_x := arena.camera.global_transform.basis.x
		cam_x.y = 0.0
		if cam_x.length_squared() > 0.0001:
			return cam_x.normalized()
	return Vector3.RIGHT


static func lateral_busy(arena: ArenaMain, lateral: float) -> bool:
	for d in arena.dmg_labels:
		if absf(float(d["lateral"]) - lateral) > 0.01:
			continue
		var t := float(d["age"]) / maxf(0.05, float(d["dur"]))
		# 只避让仍贴近出字点、还清晰可见的旧字；已飘到高处的旧字不占位。
		if t < 0.45:
			return true
	return false


static func next_slot(arena: ArenaMain) -> int:
	var now := Time.get_ticks_msec()
	var rapid := now - arena._popup_last_spawn_ms <= ArenaMain.POPUP_FAN_RESET_MSEC
	var count: int = ArenaMain.POPUP_FAN_OFFSETS.size()
	if arena.dmg_labels.is_empty():
		arena._popup_slot_idx = 0
	elif not rapid:
		# 新一轮出字重新从扇面外侧起扇；目标扇位仍有旧字时顺延，避免叠字。
		var probe := 0
		while probe < count and arena._popup_lateral_busy(float(ArenaMain.POPUP_FAN_OFFSETS[probe])):
			probe += 1
		arena._popup_slot_idx = probe % count
	var slot: int = arena._popup_slot_idx % count
	arena._popup_slot_idx = (arena._popup_slot_idx + 1) % count
	arena._popup_last_spawn_ms = now
	return slot


static func register_popup(arena: ArenaMain, lb: Label3D, d: Dictionary) -> void:
	# 同时活跃飘字上限：超限回收最旧节点，杜绝群殴叠字掉帧与 ObjectDB 残留。
	while arena.dmg_labels.size() >= ArenaMain.POPUP_MAX_ACTIVE:
		var oldest: Dictionary = arena.dmg_labels.pop_front()
		arena._retire_fx(oldest.get("node"))
	arena.dmg_labels.append(d)
	arena._apply_popup_pose(lb, d)


static func clear_popups(arena: ArenaMain) -> void:
	for d in arena.dmg_labels:
		arena._retire_fx(d.get("node"))
	arena.dmg_labels.clear()
	arena._popup_slot_idx = 0
	arena._popup_last_spawn_ms = -100000


static func apply_pose(lb: Label3D, d: Dictionary) -> void:
	var age := float(d["age"])
	var dur := maxf(0.05, float(d["dur"]))
	var t := clampf(age / dur, 0.0, 1.0)
	# 抛物线弧：起手快、顶点缓；横向沿扇位继续外扩，连段越打越散开。
	var arc := t * (2.0 - t)
	var lateral := float(d["lateral"])
	var x_off := lateral + signf(lateral) * float(d["drift"]) * arc
	var origin: Vector3 = d["origin"]
	var right: Vector3 = d["right"]
	lb.position = origin + right * x_off + Vector3.UP * (float(d["rise"]) * arc)
	# 阻尼弹性缩放：重击 1.35×、高爆发 1.60× 起跳，随后弹性回落并收敛到 1.0×。
	var s := 1.0
	if age < 0.62:
		s = 1.0 + float(d["pop_amp"]) * exp(-float(d["pop_damp"]) * age) * cos(float(d["pop_freq"]) * age)
	lb.scale = Vector3.ONE * s
	# 分级配色 + 命中瞬间热闪 + 后段淡出（前 60% 生命满不透明，保证可读）。
	var base_col: Color = d["base_color"]
	var col := base_col
	var flash := float(d["flash"])
	if flash > 0.0 and age < flash:
		var flash_col: Color = d["flash_color"]
		col = base_col.lerp(flash_col, 1.0 - age / flash)
	col.a = base_col.a * (1.0 - smoothstep(0.62, 1.0, t))
	lb.modulate = col


static func spawn_status_text(arena: ArenaMain, pos: Vector3, message: String, tint: Color) -> void:
	if not arena._arena_live():
		return
	var lb := Label3D.new()
	lb.text = message
	lb.font_size = 80
	lb.outline_size = 22
	lb.outline_modulate = Color(0.0, 0.0, 0.0, 1.0)
	lb.pixel_size = ArenaMain.POPUP_PIXEL_SIZE
	lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lb.no_depth_test = true
	lb.render_priority = 13
	lb.modulate = tint
	arena.add_child(lb)
	var slot := arena._next_popup_slot()
	var lateral: float = float(ArenaMain.POPUP_FAN_OFFSETS[slot])
	var right := arena._popup_fan_axis()
	var origin := pos + Vector3.UP * 3.05
	lb.position = origin + right * lateral
	arena._register_popup(lb, {
		"node": lb, "age": 0.0, "dur": 0.88,
		"origin": origin, "right": right,
		"lateral": lateral, "drift": 0.20, "rise": 1.40,
		"base_color": tint,
		"pop_amp": 0.22, "pop_damp": 10.0, "pop_freq": 20.0,
		"flash": 0.0, "flash_color": tint,
	})


static func spawn_damage_text(arena: ArenaMain, pos: Vector3, amount: int, heavy: bool, is_ban: bool) -> void:
	if not arena._arena_live():
		return
	# 三级伤害分级：<70 普攻白字；70–139 重击/技能金橙；>=140 高爆发/大招/破阵炽金红。
	var tier := 0
	if amount >= ArenaMain.POPUP_DAMAGE_BURST_MIN:
		tier = 2
	elif amount >= ArenaMain.POPUP_DAMAGE_HEAVY_MIN or heavy or is_ban:
		tier = 1
	var font_size := 58
	var outline_size := 18
	var color := Color(1.0, 1.0, 1.0)
	var pop_amp := 0.10
	var pop_damp := 15.0
	var pop_freq := 22.0
	var dur := 0.72
	var rise := 1.50
	var drift := 0.26
	var flash := 0.0
	var flash_color := Color(1.0, 1.0, 1.0)
	var priority := 10
	if tier == 1:
		font_size = 78
		outline_size = 20
		color = Color(1.0, 0.78, 0.24)
		pop_amp = 0.35
		pop_damp = 9.0
		pop_freq = 19.0
		dur = 0.86
		rise = 1.75
		drift = 0.30
		flash = 0.06
		flash_color = Color(1.0, 0.96, 0.74)
		priority = 11
	elif tier == 2:
		font_size = 100
		outline_size = 26
		color = Color(1.0, 0.34, 0.14)
		pop_amp = 0.60
		pop_damp = 8.0
		pop_freq = 16.0
		dur = 0.98
		rise = 2.00
		drift = 0.34
		flash = 0.08
		flash_color = Color(1.0, 0.90, 0.55)
		priority = 12
	if is_ban:
		# 封禁伤害保留原语义绯红，不并入金橙/炽金红分级色。
		color = Color(1.0, 0.22, 0.28)
		flash_color = Color(1.0, 0.80, 0.76)
	var lb := Label3D.new()
	lb.text = "-" + str(amount)
	lb.font_size = font_size
	lb.outline_size = outline_size
	lb.outline_modulate = Color(0.0, 0.0, 0.0, 1.0)
	lb.pixel_size = ArenaMain.POPUP_PIXEL_SIZE
	lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lb.no_depth_test = true
	lb.render_priority = priority
	lb.modulate = color
	arena.add_child(lb)
	var slot := arena._next_popup_slot()
	var lateral: float = float(ArenaMain.POPUP_FAN_OFFSETS[slot])
	var right := arena._popup_fan_axis()
	lb.position = pos + right * lateral
	arena._register_popup(lb, {
		"node": lb, "age": 0.0, "dur": dur,
		"origin": pos, "right": right,
		"lateral": lateral, "drift": drift, "rise": rise,
		"tier": tier, "base_color": color,
		"pop_amp": pop_amp, "pop_damp": pop_damp, "pop_freq": pop_freq,
		"flash": flash, "flash_color": flash_color,
	})


static func update(arena: ArenaMain, delta: float) -> void:
	for i in range(arena.dmg_labels.size() - 1, -1, -1):
		var d: Dictionary = arena.dmg_labels[i]
		var lb: Variant = d.get("node")
		var age := float(d["age"]) + delta
		d["age"] = age
		if age >= float(d["dur"]) or not ArenaMain._live(lb):
			arena._retire_fx(lb)
			arena.dmg_labels.remove_at(i)
			continue
		arena._apply_popup_pose(lb as Label3D, d)
