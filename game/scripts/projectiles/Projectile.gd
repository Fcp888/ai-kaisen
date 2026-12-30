extends Node3D
class_name Projectile
## 统一技能弹体系统（电影感打磨版）：巨型蓝鲸破浪水幕、3D 立体「封禁」大字 + 猩红电弧锁链、
## Gemini 紫蓝渐变四角星 + 十字星芒、弯弧新月书页光刃、通用能量球

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")
const VfxLib = preload("res://scripts/combat/VfxLibrary.gd")
# 防穿模：实时扫掠判定（大建筑擦边放行 / 小掩体永久阻挡）。
const ObstacleSight = preload("res://scripts/combat/ObstacleSight.gd")
const Visuals = preload("res://scripts/projectiles/ProjectileVisuals.gd")
const Wake = preload("res://scripts/projectiles/ProjectileWake.gd")
const Impact = preload("res://scripts/projectiles/ProjectileImpact.gd")

const IMPACT_PALETTES := {
	"giant_whale": CombatIds.CHAR_WHALE,
	"water": CombatIds.CHAR_WHALE,
	CombatIds.CHAR_WHALE: CombatIds.CHAR_WHALE,
	"vortex": CombatIds.CHAR_WHALE,
	"whirlpool": CombatIds.CHAR_WHALE,
	"fengjin": CombatIds.CHAR_CLAUDE,
	"page": CombatIds.CHAR_CLAUDE,
	"blade": CombatIds.CHAR_CLAUDE,
	CombatIds.CHAR_CLAUDE: CombatIds.CHAR_CLAUDE,
	"gemini_super_star": CombatIds.CHAR_GEMINI,
	"gemini_star": CombatIds.CHAR_GEMINI,
	"dragon": CombatIds.CHAR_CHATGPT,
	CombatIds.CHAR_CHATGPT: CombatIds.CHAR_CHATGPT,
}
const LIGHT_BOLTS := ["water", "page", "dragon", "gemini_star", "orb", "blade"]
const HEAVY_BOLTS := ["giant_whale", "fengjin"]
# 超新星有重击反馈，但不参与重弹对撞和穿透判定。
const HEAVY_IMPACT_TYPES := ["giant_whale", "fengjin", "gemini_super_star"]
const DEFAULT_HITS := {
	"giant_whale": Feel.HIT_KIND_SHOCKWAVE, "fengjin": Feel.HIT_KIND_SHOCKWAVE,
	"gemini_super_star": Feel.HIT_KIND_HEAVY,
	"vortex": Feel.HIT_KIND_BEAM, "whirlpool": Feel.HIT_KIND_BEAM,
}

var _heavy_bolt: bool = false
var _can_clash: bool = false
var _low_perf: bool = false
var _has_fighters: bool = false
var _has_arena_radius: bool = false
var _prop_builder: Node = null
var _fengjin_arcs: Array[MeshInstance3D] = []
var _trail_mat: StandardMaterial3D = null

var proj_type: String = "orb"
var hit_kind: String = Feel.HIT_KIND_PROJECTILE
var _visual_id: String = ""
var _trail_mark: MeshInstance3D = null
var owner_fighter: Node = null
var direction: Vector3 = Vector3.FORWARD
var speed: float = 22.0
var damage: float = 40.0
var radius: float = 0.65
var life_left: float = 3.0
var knockback: float = 6.0
var knockup: float = 1.5
var silence_duration: float = 0.0
var hit_targets: Array = []
var pierce: bool = false
var homing_target: Node = null
var homing_strength: float = 0.0
var visual_root: Node3D = null
var anim_player: AnimationPlayer = null
var age: float = 0.0
var tint_color: Color = Color(0.3, 0.8, 1.0)
var arena_ref: Node = null

# 防穿模状态：grace_rids 为允许平滑穿过的大型建筑 RID（1~2 身位擦边放行）。
var grace_rids: Array[RID] = []
var _sight_evaluated: bool = false

# 打磨版附加节点引用
var whale_rings: Array[MeshInstance3D] = []     # 巨鲸两侧尾流波纹环（脉动扩张）
var whale_ring_mats: Array[StandardMaterial3D] = []
var bow_shield: MeshInstance3D = null           # 巨鲸头部破浪水幕锥形能量罩
var bow_shield_mat: ShaderMaterial = null
var fengjin_arc_root: Node3D = null             # 封禁四周跳跃的猩红电弧锁链光环容器
var star_flare_mat: ShaderMaterial = null       # Gemini 十字交叉星芒
var blade_trail_mats: Array[StandardMaterial3D] = []  # 新月刃渐变拖尾片

var _ground_ring: MeshInstance3D = null
var _wake: MultiMesh = null
var _wake_origins := PackedVector3Array()
var _wake_seeds := PackedVector4Array()
var _last_wake_age: float = 0.0
var _previous_count: int = 0
var _seal: Node3D = null
var _orbit: Node3D = null
var _ripples: Array[Node3D] = []
var _accent: Color = Color.WHITE
var _primary: Color = Color.WHITE

static var _last_clash_popup_ms: int = -10000


static func clear_visual_cache() -> void:
	Visuals.clear_visual_cache()
	Wake.clear_shader_cache()
	_last_clash_popup_ms = -10000


static func preload_props() -> void:
	# 也支持不经过 ArenaMain 的独立弹体。根节点只订阅一次，回调不捕获弹体实例。
	if not Visuals.has_cached_props():
		var tree: SceneTree = Engine.get_main_loop() as SceneTree
		if tree != null and is_instance_valid(tree.root) and not tree.root.tree_exiting.is_connected(clear_visual_cache):
			tree.root.tree_exiting.connect(clear_visual_cache, Object.CONNECT_ONE_SHOT)
	Visuals.preload_props()


func _node_available(node: Variant) -> bool:
	return is_instance_valid(node) and node is Node and not node.is_queued_for_deletion() and node.is_inside_tree()


func _retire() -> void:
	# 受击或爆炸回调可能已经清场。保留命中反馈自己的生命周期，弹体子树统一帧末释放。
	if is_queued_for_deletion():
		return
	set_process(false)
	hide()
	queue_free()


func _exit_tree() -> void:
	# top_level 只改变坐标系，地环、尾迹与模型仍由弹体递归销毁。不要逐发清共享缓存。
	arena_ref = null
	owner_fighter = null
	homing_target = null
	_prop_builder = null
	hit_targets.clear()
	whale_rings.clear()
	whale_ring_mats.clear()
	blade_trail_mats.clear()
	_ripples.clear()
	_fengjin_arcs.clear()
	_wake = null
	_trail_mark = null
	_trail_mat = null
	bow_shield_mat = null
	star_flare_mat = null
	visual_root = null
	anim_player = null
	bow_shield = null
	fengjin_arc_root = null
	_ground_ring = null
	_seal = null
	_orbit = null
	grace_rids.clear()


func _is_low_perf() -> bool:
	if OS.has_feature("mobile") or not _node_available(arena_ref):
		return true
	if arena_ref.has_method("_is_low_perf"):
		return bool(arena_ref._is_low_perf())
	var panel: Variant = arena_ref.get("settings_panel")
	return is_instance_valid(panel) and panel.get("perf_mode_enabled") == true


func setup(params: Dictionary) -> void:
	if not _node_available(self):
		return
	var source: Variant = params.get("owner")
	var arena: Variant = params.get("arena")
	var start: Vector3 = params.get("pos", Vector3.ZERO)
	var heading: Vector3 = params.get("dir", Vector3.FORWARD)
	if (not is_same(source, null) and not _node_available(source)) or (not is_same(arena, null) and not _node_available(arena)) \
			or not start.is_finite() or not heading.is_finite():
		_retire()
		return
	owner_fighter = source
	arena_ref = arena
	_low_perf = _is_low_perf()
	_has_arena_radius = arena_ref != null and arena_ref.has_method("get_arena_radius")
	_has_fighters = arena_ref != null and arena_ref.has_method("get_fighters")
	if arena_ref != null:
		var builder: Node = arena_ref.get("arena_builder") as Node
		if _node_available(builder) and builder.has_method("query_hit_destructibles"):
			_prop_builder = builder
	proj_type = str(params.get("type", "orb"))
	# 延迟星雨/领域弹沿用旧工厂，按弹型补齐。近距离命中也不会被误判为平 A。
	var explicit: String = str(params.get("hit_kind", "")).strip_edges().to_lower()
	hit_kind = explicit if Feel.HIT_PROFILES.has(explicit) else str(DEFAULT_HITS.get(proj_type, Feel.HIT_KIND_PROJECTILE))
	_visual_id = str(IMPACT_PALETTES.get(proj_type, ""))
	if _visual_id.is_empty() and owner_fighter is FighterController:
		_visual_id = (owner_fighter as FighterController).char_id
	_heavy_bolt = proj_type in HEAVY_BOLTS
	_can_clash = _heavy_bolt or proj_type in LIGHT_BOLTS
	direction = Feel.safe_hit_dir(Vector3.ZERO, heading)
	speed = float(params.get("speed", 22.0))
	damage = float(params.get("damage", 40.0))
	radius = float(params.get("radius", 0.7))
	life_left = float(params.get("life", 2.8))
	if GameState.is_giant_radius(_get_arena_boundary_radius()):
		life_left *= 1.35  # 仅超大场温和放大寿命，标准场保持原值
	knockback = float(params.get("knockback", 7.0))
	knockup = float(params.get("knockup", 2.0))
	silence_duration = float(params.get("silence", 0.0))
	pierce = bool(params.get("pierce", false))
	var candidate: Variant = params.get("homing_target")
	homing_target = candidate if _node_available(candidate) and candidate is Node3D else null
	homing_strength = float(params.get("homing_strength", 0.0))
	if not is_finite(speed) or not is_finite(damage) or not is_finite(radius) or not is_finite(life_left) or not is_finite(homing_strength):
		_retire()
		return
	if _can_clash:
		add_to_group("projectiles")
	if _heavy_bolt or proj_type in ["gemini_star", "gemini_super_star"]:
		preload_props()
	# 防穿模：调用方已评估过视线时直接沿用其 grace_rids，并跳过弹体自身的首次评估。
	if params.has("grace_rids"):
		_sight_evaluated = true
		var grace_src: Variant = params.get("grace_rids")
		if grace_src is Array:
			for item: Variant in grace_src:
				if item is RID and (item as RID).is_valid() and not grace_rids.has(item):
					grace_rids.append(item as RID)
	tint_color = params.get("color", Color(0.3, 0.8, 1.0))

	global_position = start
	visual_root = Node3D.new()
	add_child(visual_root)
	_primary = Visuals.safe_color(tint_color)
	_accent = _primary.lerp(Color(0.94, 0.88, 0.82), 0.52)
	if _visual_id in CombatIds.ALL_CHARS:
		var colors: Dictionary = VfxLib.combat_colors(_visual_id)
		_primary = Visuals.safe_color(colors.primary)
		_accent = Visuals.safe_color(colors.core)
	Visuals.build_visual(self)
	Wake.build_wake(self)
	_orient_to_dir()
	if proj_type in HEAVY_IMPACT_TYPES:
		Wake.build_ground_ring(self)
		if not _low_perf:
			Wake.build_speed_streaks(self)


func _get_arena_boundary_radius() -> float:
	if _has_arena_radius:
		return float(arena_ref.get_arena_radius())
	return GameState.get_active_arena_radius()


func _orient_to_dir() -> void:
	if direction.length_squared() > 0.001:
		var up: Vector3 = Vector3.RIGHT if absf(direction.y) > 0.99999 else Vector3.UP
		look_at(global_position + direction, up)


func _lost_context() -> bool:
	if not is_same(owner_fighter, null) and not _node_available(owner_fighter):
		return true
	return not is_same(arena_ref, null) and not _node_available(arena_ref)


func _process(delta: float) -> void:
	if is_queued_for_deletion() or not is_inside_tree() or not is_finite(delta) or delta < 0.0:
		return
	if _lost_context() or not _node_available(visual_root) or _wake == null:
		_retire()
		return
	if delta == 0.0 and life_left > 0.0:
		return
	age += delta
	life_left -= delta
	if life_left <= 0.0:
		Impact.spawn_expire_burst(self)
		_retire()
		return

	var prev: Vector3 = global_position
	var world: World3D = get_world_3d()
	var target_pos: Vector3 = Vector3.INF
	if not is_same(homing_target, null):
		if _node_available(homing_target) and homing_target is Node3D:
			var dead: bool = (homing_target as FighterController).is_dead if homing_target is FighterController else bool(homing_target.get("is_dead"))
			if not dead:
				target_pos = (homing_target as Node3D).global_position + Vector3.UP
		if not target_pos.is_finite():
			homing_target = null
	if not _sight_evaluated:
		Impact.auto_eval_sight(self, world, prev, target_pos)

	if homing_target != null and homing_strength > 0.0:
		var to_t: Vector3 = Feel.safe_hit_dir(prev, target_pos, direction)
		var heading: Vector3 = Feel.safe_hit_dir(Vector3.ZERO, direction.lerp(to_t, minf(1.0, homing_strength * delta)), to_t)
		if heading != direction:
			direction = heading
			_orient_to_dir()

	var next: Vector3 = prev + direction * speed * delta
	if not next.is_finite():
		_retire()
		return
	# 静止弹仍可对撞、命中掩体和角色，只跳过零长度扫掠。
	if next != prev:
		var obstacle: Dictionary = ObstacleSight.blocking_hit(world, prev, next, grace_rids)
		if not obstacle.is_empty():
			# 裁在墙前，先结算本段上的角色，避免漏掉低帧率下墙前的对手。
			var surface: Vector3 = obstacle.position
			global_position = surface.move_toward(prev, 0.001)
			Impact.hit_fighters(self, world, prev)
			if _node_available(self):
				Impact.hit_obstacle(self, obstacle)
			return
		global_position = next

	var limit: float = _get_arena_boundary_radius() + 2.5
	if next.y < -4.0 or next.x * next.x + next.z * next.z > limit * limit:
		Impact.spawn_expire_burst(self)
		_retire()
		return

	if _can_clash:
		Impact.resolve_clashes(self)
		if is_queued_for_deletion():
			return
	if _node_available(_prop_builder):
		var hit_cnt: int = _prop_builder.query_hit_destructibles(next, radius, damage)
		# 核心爆炸可能同步 KO 并清场。
		if is_queued_for_deletion():
			return
		if hit_cnt > 0:
			if not _lost_context():
				Impact.impact(self, next)
			_retire()
			return

	Impact.hit_fighters(self, world, prev)
	if is_queued_for_deletion() or not is_inside_tree():
		return
	# 只有仍在飞行的弹体才提交本帧的姿态和尾迹。
	if _ground_ring != null:
		Wake.sync_ground_ring(self)
	Wake.update_flight_pose(self, delta)
	Wake.update_wake(self, delta)


func _spawn_impact_rings(pos: Vector3) -> void:
	Impact.spawn_impact_rings(self, pos)


func _resolve_clashes() -> void:
	Impact.resolve_clashes(self)


func _hit_fighters(world: World3D, prev: Vector3) -> void:
	Impact.hit_fighters(self, world, prev)


func _auto_eval_sight(world: World3D, origin: Vector3, target_pos: Vector3) -> void:
	Impact.auto_eval_sight(self, world, origin, target_pos)


func _hit_obstacle(hit: Dictionary) -> void:
	Impact.hit_obstacle(self, hit)


func _impact(pos: Vector3, victim: FighterController = null, heavy_clash: bool = false) -> void:
	Impact.impact(self, pos, victim, heavy_clash)


func _on_hit(target: FighterController) -> void:
	Impact.on_hit(self, target)


func _spawn_fengjin_cross(pos: Vector3) -> void:
	Impact.spawn_fengjin_cross(self, pos)


func _spawn_expire_burst() -> void:
	Impact.spawn_expire_burst(self)
