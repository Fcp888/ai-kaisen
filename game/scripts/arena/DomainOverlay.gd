extends Node3D
class_name DomainOverlay
## 单人领域固定在施法点，对顶固定在双方中点。阵盘、穹顶和幕墙共用领域相对坐标。

const VisualRig = preload("res://scripts/arena/domain/DomainVisualRig.gd")
const ClashRig = preload("res://scripts/arena/domain/DomainClashRig.gd")
const MultiFx = preload("res://scripts/arena/domain/MultiDomainClashFx.gd")

const EXPAND_SECONDS: float = 0.42
const EXPIRY_SECONDS: float = 1.2
const SHATTER_SECONDS: float = 0.55
const SPARK_SECONDS: float = 0.50
const TICK_SECONDS: float = 0.45
const MERIDIANS: int = 12
const NODE_RADIUS: float = 25.0
const BASE_RADIUS: float = GameState.DOMAIN_RADIUS_OPEN
const LATITUDE_FRACTIONS: Array[float] = [0.22, 0.44, 0.64, 0.80]

var arena_ref: ArenaBuilder = null
var owner_fighter: Node = null
var challenger_fighter: Node = null
var center_pos: Vector3 = Vector3.ZERO
var is_active: bool = false
var clash_active: bool = false
var clash_balance: float = 0.0
var clash_duration_left: float = 0.0
var clash_count: int = 0
var clash_casters: Array[Node] = []
var clash_shares: PackedFloat32Array = PackedFloat32Array()
var clash_participants: Array[Dictionary] = []
var clash_instability: float = 0.0
var last_clash_snapshot: Dictionary = {}
var duration_left: float = 0.0
var total_duration: float = 6.0
var active_char_id: String = "chatgpt"
var challenger_char_id: String = ""
var active_radius: float = GameState.DOMAIN_RADIUS_OPEN
var is_closed_barrier: bool = true

var domain_title: String = ""
var challenger_title: String = ""
var expand: float = 0.0
var _elapsed: float = 0.0
var _activation_id: int = 0
var _tick_time: float = 0.0
var _shatter: float = -1.0
var _accent: Color = Color.WHITE
var _ink: Color = Color.BLACK
var _last_blend: float = -1.0
var _low_perf: bool = false
var _next_quality_check: float = 0.0
var _headless: bool = false

var _visual_rig: VisualRig = VisualRig.new()
var _clash_rig: ClashRig = ClashRig.new()


func _ready() -> void:
	_visual_rig.build(self, active_radius)
	_headless = DisplayServer.get_name() == "headless"
	_clash_rig.build(self, _visual_rig.canopy, active_radius)
	if is_active:
		# 入树前已收到施法请求，此时才能按父节点变换定位并初始化材质。
		_begin(total_duration)
		return
	_apply_radius()
	visible = false
	set_process(false)


func _apply_radius() -> void:
	var radius_changed: bool = _visual_rig.apply_radius(active_radius, is_closed_barrier)
	_clash_rig.apply_radius(active_radius, is_closed_barrier, is_active, radius_changed)


func _apply_detail(low: bool) -> void:
	_low_perf = low
	_visual_rig.apply_detail(low, is_closed_barrier, clash_active)
	_clash_rig.apply_detail(low, clash_active, _elapsed)


func _is_low_perf_mode() -> bool:
	if OS.has_feature("mobile"):
		return true
	var arena: Node = get_parent()
	if arena != null and arena.has_method("_is_low_perf"):
		return bool(arena.call("_is_low_perf"))
	return false


## 封闭结界命中涟漪：世界坐标 → 结界球局部坐标并投影到球面。开放领域 / 无头 / 低配安全空操作。
func trigger_barrier_ripple(world_pos: Vector3) -> void:
	_clash_rig.trigger_barrier_ripple(world_pos, active_radius, is_active, is_closed_barrier, is_inside_tree(), _headless, _low_perf)


func _fighter_id(fighter: Node) -> String:
	if is_instance_valid(fighter) and "char_id" in fighter:
		var id: String = str(fighter.get("char_id"))
		if GameState.CHARACTERS.has(id):
			return id
	return "chatgpt"


func _fighter_ground_position(fighter: Node) -> Vector3:
	if not is_instance_valid(fighter) or not (fighter is Node3D):
		return Vector3.INF
	var body: Node3D = fighter as Node3D
	var pos: Vector3 = body.global_position if body.is_inside_tree() else body.position
	return Vector3(pos.x, 0.0, pos.z)


func activate(caster: Node, center: Vector3, duration: float = 6.0, char_id: String = "", radius_override: float = -1.0, closed_barrier: bool = true, caster_slot: int = -1) -> void:
	owner_fighter = caster
	challenger_fighter = null
	active_char_id = char_id if not char_id.is_empty() else _fighter_id(caster)
	challenger_char_id = ""
	center_pos = Vector3(center.x, 0.0, center.z)
	if not center_pos.is_finite():
		center_pos = _fighter_ground_position(caster)
	clash_active = false
	_clear_multi_clash_state()
	if is_finite(radius_override) and radius_override > 0.0:
		active_radius = clampf(radius_override, 4.0, GameState.ARENA_RADIUS_GIANT)
		is_closed_barrier = closed_barrier
	else:
		# 槽位缺省时沿用全局模式，显式开放时也按最终形态取半径。
		var slot: int = caster_slot
		if slot < 0 and is_instance_valid(caster) and "fighter_slot" in caster:
			slot = int(caster.get("fighter_slot"))
		is_closed_barrier = closed_barrier and GameState.is_closed_domain(slot)
		active_radius = GameState.get_domain_radius(is_closed_barrier)
	expand = 0.0
	_begin(duration)


func start_clash(defender: Node, challenger: Node, duration: float = 5.0) -> void:
	owner_fighter = defender
	challenger_fighter = challenger
	active_char_id = _fighter_id(defender)
	challenger_char_id = _fighter_id(challenger)
	var first: Vector3 = _fighter_ground_position(defender)
	var second: Vector3 = _fighter_ground_position(challenger)
	# 单方有效时取该方位置，双方都不可用时沿用原领域圆心。
	if first.is_finite() and second.is_finite():
		center_pos = first * 0.5 + second * 0.5
	elif first.is_finite() or second.is_finite():
		center_pos = first if first.is_finite() else second
	clash_active = true
	clash_count = 2
	clash_casters = [defender, challenger]
	clash_shares = PackedFloat32Array([0.5, 0.5])
	clash_instability = 0.0
	_refresh_clash_participants()
	# 对顶时取标准较大半径（25.5m），双方阵图不穿模。
	active_radius = GameState.DOMAIN_RADIUS_OPEN
	is_closed_barrier = true
	expand = 1.0
	_begin(duration)

func start_multi_clash(casters: Array, duration: float = 4.6) -> bool:
	var valid: Array[Node] = []
	for c: Variant in casters:
		if c is Node and is_instance_valid(c) and not valid.has(c):
			valid.append(c as Node)
			if valid.size() >= MultiFx.MAX_PARTICIPANTS:
				break
	if valid.size() < 2:
		return false
	if valid.size() == 2:
		start_clash(valid[0], valid[1], duration)
		return true
	owner_fighter = valid[0]; challenger_fighter = valid[1]
	active_char_id = _fighter_id(owner_fighter); challenger_char_id = _fighter_id(challenger_fighter)
	center_pos = _compute_centroid(valid)
	clash_active = true; clash_casters = valid; clash_count = valid.size()
	clash_shares = MultiFx.rebalance_shares_on_join(PackedFloat32Array(), clash_count)
	clash_instability = 0.0
	_refresh_clash_participants()
	active_radius = GameState.DOMAIN_RADIUS_OPEN; is_closed_barrier = true; expand = 1.0
	_begin(duration)
	return true

func join_clash(caster: Node, duration_bonus: float = 0.0) -> bool:
	if not is_active or not clash_active or not is_instance_valid(caster):
		return false
	if clash_casters.size() >= MultiFx.MAX_PARTICIPANTS or clash_casters.has(caster):
		return false
	clash_casters.append(caster)
	clash_count = clash_casters.size()
	clash_shares = MultiFx.rebalance_shares_on_join(clash_shares, clash_count)
	clash_instability = minf(1.0, clash_instability + (0.28 if clash_count == 3 else 0.42))
	var arena_r: float = arena_ref.arena_radius if (is_instance_valid(arena_ref) and is_finite(arena_ref.arena_radius) and arena_ref.arena_radius > 0.0) else GameState.get_active_arena_radius()
	var next_c: Vector3 = _compute_centroid(clash_casters)
	center_pos = next_c.limit_length(arena_r) if next_c.is_finite() else Vector3.ZERO
	if is_inside_tree():
		global_position = center_pos
	else:
		position = center_pos
	var target_dur: float = clampf(clash_duration_left + (duration_bonus if duration_bonus > 0.0 else (1.2 if clash_count == 3 else 0.8)), 2.2, 4.8 if clash_count == 3 else 4.0)
	clash_duration_left = target_dur; duration_left = target_dur; total_duration = maxf(total_duration, target_dur)
	_refresh_clash_participants()
	if _visual_rig.is_ready():
		_visual_rig.curtain.visible = false
		_clash_rig.configure_multi_clash(clash_count, clash_participants, active_radius)
	return true

func _compute_centroid(nodes: Array[Node]) -> Vector3:
	var acc: Vector3 = Vector3.ZERO
	var count: int = 0
	for n: Node in nodes:
		var p: Vector3 = _fighter_ground_position(n)
		if p.is_finite():
			acc += p; count += 1
	return (acc / float(count)) if count > 0 else center_pos

func _refresh_clash_participants() -> void:
	clash_participants.clear()
	var n: int = clash_casters.size()
	for i: int in range(n):
		var f: Node = clash_casters[i]
		var cid: String = _fighter_id(f)
		var dinfo: Dictionary = GameState.get_domain(cid)
		var slot: int = int(f.get("fighter_slot")) if is_instance_valid(f) and "fighter_slot" in f else i
		var share_v: float = float(clash_shares[i]) if i < clash_shares.size() and is_finite(clash_shares[i]) else (1.0 / float(maxi(n, 1)))
		var is_open: bool = not GameState.is_closed_domain(slot) if GameState.has_method("is_closed_domain") else false
		clash_participants.append({"slot": slot, "char_id": cid, "name": str(dinfo.get("name", cid)), "color": dinfo.get("primary", Color.CYAN) as Color, "share": share_v, "is_open": is_open})

func _clear_multi_clash_state() -> void:
	clash_count = 0; clash_casters.clear(); clash_shares = PackedFloat32Array(); clash_participants.clear(); clash_instability = 0.0


func _begin(duration: float) -> void:
	if not is_finite(duration) or duration <= 0.0:
		cancel_all()
		return
	_activation_id += 1
	_elapsed = 0.0
	var arena_radius: float = GameState.get_active_arena_radius()
	# 各舞台的实建半径不同，不能把外圈合法施法点拉回默认场地边缘。
	if is_instance_valid(arena_ref) and is_finite(arena_ref.arena_radius) and arena_ref.arena_radius > 0.0:
		arena_radius = arena_ref.arena_radius
	center_pos = center_pos.limit_length(arena_radius) if center_pos.is_finite() else Vector3.ZERO
	if is_inside_tree():
		global_position = center_pos
	else:
		position = center_pos
	is_active = true
	total_duration = duration
	duration_left = total_duration
	clash_duration_left = total_duration if clash_active else 0.0
	clash_balance = 0.0
	_tick_time = 0.0
	_shatter = -1.0
	# 碎裂 → 立即重开竞态：无论地面材质是否就绪，先无条件清掉上轮碎裂残留
	# （火花 / 法阵燃尽 / 结界球 / 冲击环 / 电弧及各计时器），随后再按本轮状态重建。
	_clash_rig.reset()
	if not _visual_rig.is_ready():
		return
	_last_blend = -1.0
	_next_quality_check = 0.25
	var a: Dictionary = GameState.get_domain(active_char_id)
	var b: Dictionary = GameState.get_domain(challenger_char_id) if clash_active else a
	domain_title = str(a["title"])
	challenger_title = str(b["title"]) if clash_active else ""
	_accent = a["primary"] as Color
	_ink = a["ink"] as Color
	if clash_active:
		_accent = _accent.lerp(b["primary"] as Color, 0.5)
		_ink = _ink.lerp(b["ink"] as Color, 0.5)
	_visual_rig.apply_palette(center_pos, a, b, clash_active)
	_clash_rig.apply_palette(a, _accent, is_closed_barrier, clash_active)
	_apply_radius()
	_visual_rig.curtain.visible = clash_active and clash_count <= 2
	_clash_rig.configure_multi_clash(clash_count if clash_active else 0, clash_participants, active_radius)
	_apply_detail(_is_low_perf_mode())
	_visual_rig.canopy.visible = true
	visible = true
	set_process(true)
	_update_visuals()


func add_clash_pressure(delta_balance: float) -> void:
	if not is_active or not clash_active or clash_duration_left <= 0.0 or not is_finite(delta_balance):
		return
	clash_balance = clampf(clash_balance + delta_balance, -1.0, 1.0)
	if clash_count == 2 and clash_shares.size() == 2:
		clash_shares[0] = clampf(0.5 + clash_balance * 0.5, 0.0, 1.0)
		clash_shares[1] = 1.0 - clash_shares[0]
		_refresh_clash_participants()
	if absf(clash_balance) >= 0.99 and clash_duration_left > 0.2:
		clash_duration_left = 0.0; duration_left = 0.0

func add_multi_clash_pressure(caster: Node, delta_share: float) -> void:
	if not is_active or not clash_active or clash_duration_left <= 0.0 or not is_finite(delta_share) or delta_share <= 0.0:
		return
	if clash_count <= 2:
		add_clash_pressure(delta_share if caster == owner_fighter else (-delta_share if caster == challenger_fighter else 0.0))
		return
	var idx: int = clash_casters.find(caster)
	if idx < 0:
		return
	clash_shares = MultiFx.apply_pressure_to_shares(clash_shares, idx, delta_share)
	if clash_shares.size() >= 2:
		clash_balance = clampf((clash_shares[0] - clash_shares[1]) * 2.0, -1.0, 1.0)
	_refresh_clash_participants()
	if idx < clash_shares.size() and clash_shares[idx] >= 0.78 and clash_duration_left > 0.2:
		clash_duration_left = 0.0; duration_left = 0.0


func cancel_all() -> void:
	is_active = false
	clash_active = false
	clash_balance = 0.0
	duration_left = 0.0
	clash_duration_left = 0.0
	owner_fighter = null
	challenger_fighter = null
	challenger_char_id = ""
	challenger_title = ""
	domain_title = ""
	expand = 0.0
	_shatter = -1.0
	_elapsed = 0.0
	_tick_time = 0.0
	_clear_multi_clash_state()
	last_clash_snapshot.clear()
	_clash_rig.reset()
	_visual_rig.reset_all()
	visible = false
	# 自然结束时等坍缩结算与碎裂动画都完成后再归零。
	position = Vector3.ZERO
	center_pos = Vector3.ZERO
	set_process(false)
	_sync_blend(0.0)


func _exit_tree() -> void:
	cancel_all()
	arena_ref = null


func _sync_blend(blend: float) -> void:
	# 一次广播会改写全场灯光、环境和道具。每轮首帧强制同步新配色。
	if blend == _last_blend or not is_instance_valid(arena_ref) or not arena_ref.is_inside_tree() or arena_ref.is_queued_for_deletion():
		return
	_last_blend = blend
	arena_ref.set_domain_blend(blend, _accent, _ink)


func _update_visuals() -> void:
	var expand_changed: bool = _visual_rig.update_visuals(_elapsed, expand, clash_balance, active_radius, clash_active, duration_left)
	if expand_changed:
		_clash_rig.set_shield_appear(expand, is_closed_barrier)
		_sync_blend(smoothstep(0.0, 0.85, expand))

func _participants_valid() -> bool:
	if clash_active and clash_count >= 3:
		var live_cnt: int = 0
		for f: Node in clash_casters:
			if is_instance_valid(f) and not f.is_queued_for_deletion():
				live_cnt += 1
		return live_cnt >= 2
	if not is_instance_valid(owner_fighter) or owner_fighter.is_queued_for_deletion():
		return false
	return not clash_active or (is_instance_valid(challenger_fighter) and not challenger_fighter.is_queued_for_deletion())


func _process(delta: float) -> void:
	if not is_inside_tree() or is_queued_for_deletion() or not is_finite(delta) or delta < 0.0:
		return
	if not is_active:
		if _shatter >= 0.0 and delta > 0.0:
			_shatter += delta / SHATTER_SECONDS
			if _shatter >= 1.0:
				cancel_all()
			else:
				_visual_rig.update_shatter(_shatter)
				_clash_rig.update_shatter(delta, _shatter, _headless, _low_perf, _visual_rig.get_expiry_center(), _visual_rig.get_expiry_radius())
				var fade: float = 1.0 - smoothstep(0.0, 0.82, _shatter)
				_sync_blend(smoothstep(0.0, 0.85, expand) * fade)
		return
	if not _participants_valid():
		cancel_all()
		return
	if delta == 0.0 and duration_left > 0.000001:
		return

	_elapsed += delta
	if clash_active:
		clash_duration_left = maxf(0.0, clash_duration_left - delta)
		duration_left = clash_duration_left
		if clash_count >= 3:
			var rate: float = MultiFx.QUAD_INSTABILITY_RATE if clash_count >= 4 else MultiFx.TRIPLE_INSTABILITY_RATE
			clash_instability = minf(1.0, clash_instability + delta * rate)
	else:
		expand = minf(1.0, _elapsed / EXPAND_SECONDS)
		_tick_time += minf(delta, maxf(duration_left, 0.0))
		duration_left = maxf(0.0, duration_left - delta)
		var activation: int = _activation_id
		while _tick_time + 0.000001 >= TICK_SECONDS:
			_tick_time -= TICK_SECONDS
			var arena: Node = get_parent()
			if arena and arena.has_method("apply_domain_tick"):
				arena.apply_domain_tick(owner_fighter, active_char_id)
				# 伤害回调中可能直接重开另一轮单人领域，旧帧不能继续推进新领域的特效。
				if not is_active or activation != _activation_id or is_queued_for_deletion():
					return
				if not _participants_valid():
					cancel_all()
					return
	if _elapsed >= _next_quality_check:
		_next_quality_check = _elapsed + 0.25
		var low: bool = _is_low_perf_mode()
		if low != _low_perf:
			_apply_detail(low)
	_update_visuals()
	if _clash_rig.has_active_updates(clash_active):
		_clash_rig.update(delta, _elapsed, clash_active, _low_perf, _headless, owner_fighter, challenger_fighter, center_pos, active_radius)
		if clash_active and clash_count >= 3:
			_clash_rig.update_multi(_elapsed, clash_count, clash_instability, clash_duration_left, _low_perf, _headless, clash_casters, center_pos)
	if duration_left <= 0.000001:
		duration_left = 0.0
		clash_duration_left = 0.0
		_finish()


func _finish() -> void:
	if not is_active:
		return
	if not _participants_valid() or not is_instance_valid(_visual_rig.canopy):
		cancel_all()
		return
	duration_left = 0.0
	clash_duration_left = 0.0
	# 先退出判定，再回调。结算引发的伤害、重开或取消不能重复结算。
	var was_clash: bool = clash_active
	last_clash_snapshot = {"count": clash_count, "casters": clash_casters.duplicate(), "participants": clash_participants.duplicate(true), "instability": clash_instability} if was_clash else {}
	is_active = false
	clash_active = false
	_clear_multi_clash_state()
	_shatter = 0.0
	_visual_rig.enter_shatter(_shatter, _low_perf, _clash_rig.magic_circle, _clash_rig.sw_ring)
	_clash_rig.enter_shatter(_accent, _shatter, _headless, _low_perf, _visual_rig.get_expiry_center(), _visual_rig.get_expiry_radius())
	AudioManager.play("impact_domain", 2.0, 0.04)
	var arena: Node = get_parent()
	if was_clash:
		if arena and arena.has_method("apply_domain_clash_result"):
			arena.apply_domain_clash_result(owner_fighter, challenger_fighter, clash_balance)
	elif arena and arena.has_method("apply_domain_collapse"):
		arena.apply_domain_collapse(owner_fighter, active_char_id)
