extends RefCounted

const CombatFeelConfig = preload("res://scripts/combat/CombatFeelConfig.gd")

# World-space inputs. Persistent effects belong to the supplied parent.
const SCENES := {
	"slash": "res://addons/reeboo_vfx/effects/slash.tscn",
	"gold": "res://addons/reeboo_vfx/effects/hit_spark.tscn",
	"pickup": "res://addons/reeboo_vfx/effects/pickup_sparkle.tscn",
	"azure": "res://addons/edgeflux_fx/presets/3d/slash_crescent_azure.tscn",
	"steel": "res://addons/edgeflux_fx/presets/3d/hit_spark_steel.tscn",
	"trail": "res://addons/edgeflux_fx/presets/3d/trail_steel.tscn",
	"bolt": "res://addons/glyphlux_fx/presets/3d/dark_bolt_orb_heavy.tscn",
	"impact": "res://addons/glyphlux_fx/presets/3d/dark_impact.tscn",
	"fireflies": "res://addons/atmolux_fx/presets/3d/fireflies_forest_night.tscn",
	"lightning": "res://addons/emberset/effects/lightning/lightning_strike.tscn",
	"portal": "res://addons/emberset/effects/portal/arcane_portal.tscn",
	"loot": "res://addons/emberset/effects/loot/loot_beam_rare.tscn",
	"campfire": "res://addons/emberset/effects/fire/campfire.tscn",
}
const COMBAT_CORE := ["lightning", "impact", "azure", "steel", "gold"]
static var _scene_cache: Dictionary = {}


## 在战斗加载阶段调用。仅缓存场景资源，重复调用不会创建节点或计时器。
static func preload_combat_core() -> void:
	for key in COMBAT_CORE:
		_load_scene(key)


## 只返回计数快照，避免 QA 持有资源引用影响清理。
static func get_cache_stats() -> Dictionary:
	var core_cached := 0
	for key in COMBAT_CORE:
		if _scene_cache.has(SCENES[key]):
			core_cached += 1
	return {
		"cached_count": _scene_cache.size(),
		"total_count": SCENES.size(),
		"core_cached": core_cached,
		"core_total": COMBAT_CORE.size(),
	}


# Call from ArenaMain._exit_tree().
static func clear_cache() -> void:
	_scene_cache.clear()
	# 手动清空时也解除独立场景的退出兜底，下次首次加载再挂接。
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and is_instance_valid(tree.root) and tree.root.tree_exiting.is_connected(clear_cache):
		tree.root.tree_exiting.disconnect(clear_cache)


static func _live(node: Node) -> bool:
	return is_instance_valid(node) and not node.is_queued_for_deletion() and node.is_inside_tree()


static func _after(inst: Node3D, seconds: float, action: Callable) -> void:
	if not _live(inst) or not action.is_valid():
		return
	# 先确认归属再启动。提前拆场时，未触发的 Timer 和连接都随特效销毁。
	var timer := Timer.new()
	timer.one_shot = true
	inst.add_child(timer)
	if not timer.is_inside_tree():
		timer.free()
		return
	timer.timeout.connect(action, Object.CONNECT_ONE_SHOT)
	# 门停止发射后仍会淡出，已触发的计时器无需等到整组特效销毁。
	timer.timeout.connect(timer.queue_free, Object.CONNECT_ONE_SHOT)
	timer.start(maxf(seconds, 0.01))


static func _attach_and_auto_free(parent: Node, inst: Node3D, max_life: float) -> Node3D:
	if not is_instance_valid(inst) or inst.is_queued_for_deletion():
		return null
	if not _live(parent):
		inst.free()
		return null
	if inst.has_signal(&"finished"):
		inst.connect(&"finished", inst.queue_free, Object.CONNECT_ONE_SHOT)
	parent.add_child(inst)
	if not _live(inst) or not _live(parent):
		if is_instance_valid(inst) and not inst.is_queued_for_deletion():
			inst.free()
		return null
	# Zero means parent-owned, with no expiry while playing.
	if max_life > 0.0:
		_after(inst, max_life, inst.queue_free)
	return inst


static func _load_scene(key: String) -> PackedScene:
	if not SCENES.has(key):
		return null
	var path: String = SCENES[key]
	var scene := _scene_cache.get(path) as PackedScene
	if scene == null:
		if not ResourceLoader.exists(path, "PackedScene"):
			return null
		scene = ResourceLoader.load(path, "PackedScene") as PackedScene
		if scene == null:
			return null
		# 独立舞台测试也会生成拾取特效，但没有 ArenaMain._exit_tree()。
		if _scene_cache.is_empty():
			var tree := Engine.get_main_loop() as SceneTree
			if tree != null and is_instance_valid(tree.root) and not tree.root.tree_exiting.is_connected(clear_cache):
				tree.root.tree_exiting.connect(clear_cache, Object.CONNECT_ONE_SHOT)
		_scene_cache[path] = scene
	return scene


static func _set_strike_glow(fx: Node3D, path: NodePath, emission: float, hot: float) -> void:
	var layer := fx.get_node_or_null(path) as GPUParticles3D
	if layer != null and layer.material_override is ShaderMaterial:
		var mat := layer.material_override as ShaderMaterial
		mat.set_shader_parameter(&"emission", emission)
		mat.set_shader_parameter(&"hot", hot)


static func _spawn(key: String, parent: Node, pos: Vector3, yaw: float, factor: float, life: float) -> Node3D:
	if not _live(parent):
		return null
	var scene := _load_scene(key)
	if scene == null:
		return null
	var root := scene.instantiate()
	if not root is Node3D:
		if is_instance_valid(root):
			root.free()
		return null
	var fx := root as Node3D
	if key == "lightning":
		# Emberset caches peak energy in _ready() before starting the flash.
		for child in fx.find_children("*", "OmniLight3D", true, false):
			var light := child as OmniLight3D
			light.light_energy *= 0.12
			light.light_specular *= 0.06
	# Place before _ready so autoplay particles start at the correct origin.
	var s := maxf(factor, 0.05)
	if key in ["lightning", "portal", "loot", "impact"]:
		fx.set(&"size", float(fx.get(&"size")) * s)
		s = 1.0
	if key in ["azure", "steel"]:
		fx.set(&"autoplay", false)
	var pose := Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * s), pos)
	if parent is Node3D:
		pose = (parent as Node3D).global_transform.affine_inverse() * pose
	fx.transform = pose
	if _attach_and_auto_free(parent, fx, life) == null:
		return null
	match key:
		"lightning":
			# Emberset 在 _ready() 中复制材质。分开控制贴地环和两层叠加光，保留 Bolt / Forks。
			_set_strike_glow(fx, ^"Ring", 0.85, 0.0)
			_set_strike_glow(fx, ^"Flash", 0.42, 0.08)
			_set_strike_glow(fx, ^"Afterglow", 0.36, 0.06)
		"azure":
			fx.call(&"slash", false)
		"steel":
			fx.call(&"play")
		"impact":
			fx.call(&"trigger")
	return fx


static func spawn_melee_slash(parent: Node, pos: Vector3, yaw: float, step: int, heavy: bool = false, low_perf: bool = false) -> Node3D:
	if low_perf:
		return null
	if heavy or step in [3, 4]:
		return _spawn("slash", parent, pos, yaw, 1.35 if heavy else 1.15, 1.5)
	return _spawn("azure", parent, pos, yaw, 0.95 if step == 2 else 0.85, 1.5)


static func spawn_hit_spark(parent: Node, pos: Vector3, heavy: bool, char_id: String = "", low_perf: bool = false) -> Node3D:
	if low_perf:
		return null
	var gold := heavy or _spark_style(char_id) == "gold"
	return _spawn("gold" if gold else "steel", parent, pos, 0.0, 1.15 if heavy else 0.85, 1.5)


## 数据驱动火花风格：优先 GameState.CHARACTERS.spark_style，兼容 CombatFeelConfig 注册的自定义风格。
## 未来新角色只需写数据，无需改本文件；未知角色安全回退钢色。
static func _spark_style(char_id: String) -> String:
	var id := char_id.strip_edges().to_lower()
	if id.is_empty():
		return ""
	var style: String = str(GameState.CHARACTERS.get(id, {}).get("spark_style", ""))
	if style.is_empty():
		style = str(CombatFeelConfig.get_skill_profile(id, "E").get("spark_style", ""))
	return style


static func spawn_pickup_sparkle(parent: Node, pos: Vector3, low_perf: bool = false) -> Node3D:
	if low_perf:
		return null
	return _spawn("pickup", parent, pos, 0.0, 1.0, 3.0)


static func spawn_lightning_strike(parent: Node, pos: Vector3, scale_val: float = 1.0, low_perf: bool = false, max_scale: float = 0.48) -> Node3D:
	if low_perf:
		return null
	return _spawn("lightning", parent, pos, 0.0, minf(scale_val, max_scale), 1.8)


static func spawn_arcane_portal(parent: Node, pos: Vector3, yaw: float = 0.0, scale_val: float = 1.0, duration: float = 1.6, low_perf: bool = false) -> Node3D:
	if low_perf:
		return null
	var hold := maxf(duration, 0.01)
	var fx := _spawn("portal", parent, pos, yaw, scale_val, hold + 2.0)
	if fx != null:
		_after(fx, hold, Callable(fx, &"stop"))
	return fx


static func spawn_loot_beam(parent: Node, pos: Vector3, scale_val: float = 0.85, low_perf: bool = false) -> Node3D:
	if low_perf:
		return null
	return _spawn("loot", parent, pos, 0.0, scale_val, 0.0)


static func spawn_dark_orb_impact(parent: Node, pos: Vector3, scale_val: float = 1.0, low_perf: bool = false) -> Node3D:
	if low_perf:
		return null
	return _spawn("impact", parent, pos, 0.0, scale_val, 2.0)


static func spawn_stage_fireflies(parent: Node, center: Vector3, scale_val: float = 1.0, low_perf: bool = false) -> Node3D:
	if low_perf:
		return null
	return _spawn("fireflies", parent, center, 0.0, scale_val, 0.0)
