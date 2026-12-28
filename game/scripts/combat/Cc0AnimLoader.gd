extends RefCounted
## const Cc0AnimLoader = preload("res://scripts/combat/Cc0AnimLoader.gd")
## CC0-1.0: Quaternius / Kay Lousberg，来源见 animations_cc0/mapping.json。

const LIBRARY := &"cc0"
const CLIP_FILES := {
	"cc0_spell_enter": "res://assets/animations_cc0/Spell_Simple_Enter.glb",
	"cc0_spell_shoot": "res://assets/animations_cc0/Spell_Simple_Shoot.glb",
	"cc0_sword": "res://assets/animations_cc0/Sword_Attack.glb",
	"cc0_jump_start": "res://assets/animations_cc0/Jump_Start.glb",
	"cc0_jump_land": "res://assets/animations_cc0/Jump_Land.glb",
	"cc0_dodge_fwd": "res://assets/animations_cc0/kay-dodge-forward.glb",
	"cc0_domain_raise": "res://assets/animations_cc0/kay-ranged-magic-raise.glb",
	"cc0_ninja_jump": "res://assets/animations_cc0/ual-ninja-jump-start.glb",
}
## 可选改名，如 {"cc0_sword": "slash"}。仅作用于 cc0 库，保留已有同名动作。
const SLOT_OVERRIDES := {}

static var _cache: Dictionary = {}


## skeleton_path 相对播放器的 root_node。返回本次新增数量，重复安装跳过已有槽位。
static func install_on(anim_player: AnimationPlayer, skeleton_path: String = "") -> int:
	if not is_instance_valid(anim_player):
		return 0
	var root := anim_player.get_node_or_null(anim_player.root_node)
	if root == null:
		return 0
	var skeleton: Skeleton3D
	if not skeleton_path.is_empty():
		skeleton = root.get_node_or_null(NodePath(skeleton_path)) as Skeleton3D
	elif root is Skeleton3D:
		skeleton = root as Skeleton3D
	else:
		var candidates := root.find_children("*", "Skeleton3D", true, false)
		if candidates.size() == 1:
			skeleton = candidates[0] as Skeleton3D
	if skeleton == null:
		return 0

	var dst_rig := _rig(skeleton)
	if dst_rig.is_empty():
		return 0
	var target := root.get_path_to(skeleton)
	var library := AnimationLibrary.new()
	var existing := anim_player.has_animation_library(LIBRARY)
	if existing:
		library = anim_player.get_animation_library(LIBRARY)
	var added := 0
	for slot in CLIP_FILES:
		var key := StringName(SLOT_OVERRIDES.get(slot, slot))
		if library.has_animation(key):
			continue
		var entry := _load_entry(CLIP_FILES[slot])
		if entry.is_empty():
			continue
		var clip := _retarget(entry, dst_rig, target, slot)
		if clip != null and clip.get_track_count() > 0 and library.add_animation(key, clip) == OK:
			added += 1
	if added > 0 and not existing:
		if anim_player.add_animation_library(LIBRARY, library) != OK:
			return 0
	return added


## 返回可直接传给 play() 的完整名称，例如 cc0/cc0_spell_enter。
static func get_installed_names(anim_player: AnimationPlayer) -> Array[String]:
	var names: Array[String] = []
	if is_instance_valid(anim_player):
		for slot in CLIP_FILES:
			var full_name := "%s/%s" % [LIBRARY, SLOT_OVERRIDES.get(slot, slot)]
			if anim_player.has_animation(full_name) and not names.has(full_name):
				names.append(full_name)
	return names


static func clear_cache() -> void:
	_cache.clear()


static func _load_entry(path: String) -> Dictionary:
	if _cache.has(path):
		return _cache[path]
	if not ResourceLoader.exists(path):
		return {}
	var scene := ResourceLoader.load(path) as PackedScene
	if scene == null:
		return {}
	var instance := scene.instantiate()
	if instance == null:
		return {}
	var clip: Animation
	for child in instance.find_children("*", "AnimationPlayer", true, false):
		var player := child as AnimationPlayer
		for key in player.get_animation_list():
			if key.get_file() != "RESET":
				clip = player.get_animation(key)
				break
		if clip != null:
			break

	var rigs := instance.find_children("*", "Skeleton3D", true, false)
	var entry: Dictionary = {}
	if clip != null and rigs.size() == 1:
		entry = _rig(rigs[0] as Skeleton3D)
	instance.free()
	if not entry.is_empty():
		entry.clip = clip
		_cache[path] = entry
	return entry


# All world transforms below are relative to Skeleton3D, independent of actor facing.
static func _rig(skeleton: Skeleton3D) -> Dictionary:
	if skeleton == null:
		return {}
	var rig := {
		"rest_l": {}, "rest_w": {}, "rest_p": {}, "parents": {}, "order": [],
	}
	var pending := skeleton.get_parentless_bones()
	var cursor := 0
	var positions := {}
	while cursor < pending.size():
		var index := pending[cursor]
		cursor += 1
		pending.append_array(skeleton.get_bone_children(index))
		var b := String(skeleton.get_bone_name(index))
		var parent := skeleton.get_bone_parent(index)
		var up := String(skeleton.get_bone_name(parent)) if parent >= 0 else ""
		var rest := skeleton.get_bone_rest(index)
		if not rest.is_finite() or is_zero_approx(rest.basis.determinant()):
			return {}
		var q := rest.basis.get_rotation_quaternion()
		if not q.is_finite() or not q.is_normalized():
			return {}
		var parent_q: Quaternion = rig.rest_w.get(up, Quaternion.IDENTITY)
		var parent_p: Vector3 = positions.get(up, Vector3.ZERO)
		rig.order.append(b)
		rig.parents[b] = up
		rig.rest_l[b] = q
		rig.rest_w[b] = (parent_q * q).normalized()
		rig.rest_p[b] = rest.origin
		positions[b] = parent_p + parent_q * rest.origin
	if not positions.has_all(["root", "pelvis"]):
		return {}
	var pelvis: Vector3 = rig.rest_p["pelvis"]
	if pelvis.y <= 0.00001:
		return {}
	rig.pelvis_y = pelvis.y
	if positions.has_all(["foot.L", "foot.R"]):
		rig.foot_y = minf(positions["foot.L"].y, positions["foot.R"].y)
	return rig


static func _source_world(entry: Dictionary, tracks: Dictionary, t: float) -> Dictionary:
	var source: Animation = entry.clip
	var world := {}
	for b in entry.order:
		var local: Quaternion = entry.rest_l[b]
		if tracks.has(b):
			var q := source.rotation_track_interpolate(tracks[b], t)
			if q.is_finite() and q.length_squared() > 0.000001 and is_finite(q.length_squared()):
				local = q.normalized()
		var parent: Quaternion = world.get(entry.parents[b], Quaternion.IDENTITY)
		world[b] = (parent * local).normalized()
	return world


# The shipped rigs have unit scale and pelvis -> thigh -> shin -> foot chains.
# Reduce leg flexion only when pelvis travel alone cannot reach the floor.
static func _foot_height(rig: Dictionary, world: Dictionary, factor: float) -> float:
	var lowest := INF
	for side in [".L", ".R"]:
		var thigh: String = "thigh" + str(side)
		var shin: String = "shin" + str(side)
		var hip: Quaternion = rig.rest_w[thigh]
		var knee: Quaternion = rig.rest_w[shin]
		var ankle: Vector3 = hip.slerp(world[thigh], factor) * rig.rest_p[shin]
		ankle += knee.slerp(world[shin], factor) * rig.rest_p["foot" + side]
		ankle += world["pelvis"] * rig.rest_p[thigh]
		lowest = minf(lowest, ankle.y)
	return lowest


static func _fit_legs(rig: Dictionary, world: Dictionary, height: float) -> void:
	if _foot_height(rig, world, 1.0) <= height:
		return
	var lo := 0.0
	var hi := 1.0
	for iteration in range(12):
		var mid := (lo + hi) * 0.5
		if _foot_height(rig, world, mid) <= height:
			lo = mid
		else:
			hi = mid
	for b in ["thigh.L", "thigh.R", "shin.L", "shin.R"]:
		var rest: Quaternion = rig.rest_w[b]
		world[b] = rest.slerp(world[b], lo).normalized()


static func _retarget(entry: Dictionary, dst_rig: Dictionary, target: NodePath, slot: String) -> Animation:
	var source: Animation = entry.clip
	if source == null or not is_finite(source.length) or source.length <= 0.0:
		return null
	var stamps := {0.0: true}
	stamps[source.length] = true
	var rotations := {}
	var pelvis_track := -1
	for i in range(source.get_track_count()):
		var kind := source.track_get_type(i)
		if kind not in [Animation.TYPE_ROTATION_3D, Animation.TYPE_POSITION_3D]:
			continue
		var path := source.track_get_path(i)
		if path.get_subname_count() != 1 or not source.track_is_enabled(i):
			continue
		var b := String(path.get_subname(0))
		if not entry.rest_l.has(b) or source.track_get_key_count(i) == 0:
			continue
		for k in range(source.track_get_key_count(i)):
			var time := source.track_get_key_time(i, k)
			if is_finite(time) and time >= 0.0 and time <= source.length:
				stamps[time] = true
		if kind == Animation.TYPE_ROTATION_3D:
			rotations[b] = i
		elif b == "pelvis":
			pelvis_track = i
	if rotations.is_empty() and pelvis_track < 0:
		return null
	var times := stamps.keys()
	times.sort()
	var clip := Animation.new()
	clip.length = source.length
	clip.loop_mode = source.loop_mode
	clip.step = source.step
	var outputs := {}
	for b in dst_rig.order:
		var track := clip.add_track(Animation.TYPE_ROTATION_3D)
		clip.track_set_path(track, NodePath("%s:%s" % [target, b]))
		outputs[b] = track
	var root_out := clip.add_track(Animation.TYPE_POSITION_3D)
	clip.track_set_path(root_out, NodePath("%s:root" % target))
	clip.position_track_insert_key(root_out, 0.0, dst_rig.rest_p["root"])
	var pelvis_out := clip.add_track(Animation.TYPE_POSITION_3D)
	clip.track_set_path(pelvis_out, NodePath("%s:pelvis" % target))

	var rising := slot in ["cc0_jump_start", "cc0_ninja_jump"]
	var jumping := rising or slot == "cc0_jump_land"
	var weight := 0.72 if rising else 0.56
	var radius := 0.035 if slot == "cc0_dodge_fwd" else 0.075
	var low := -0.14 if jumping else -0.11
	var high := 0.14 if jumping else 0.10
	var ratio: float = dst_rig.pelvis_y / entry.pelvis_y
	var previous := {}
	for t in times:
		var src_w := _source_world(entry, rotations, t)
		var dst_w := {}
		var grounded := not rising and dst_rig.has("foot_y")
		for b in dst_rig.order:
			if not src_w.has(b):
				continue
			var delta: Quaternion = src_w[b] * entry.rest_w[b].inverse()
			if jumping and String(b).get_slice(".", 0) in [
				"thigh", "shin", "foot", "spine", "chest"
			]:
				delta = Quaternion.IDENTITY.slerp(delta.normalized(), weight)
			dst_w[b] = (delta * dst_rig.rest_w[b]).normalized()
		if grounded and dst_w.has_all([
			"pelvis", "thigh.L", "thigh.R", "shin.L", "shin.R"
		]):
			var base: Vector3 = dst_rig.rest_p["root"] + dst_rig.rest_p["pelvis"]
			_fit_legs(dst_rig, dst_w, dst_rig.foot_y - base.y - low)

		var positions := {}
		for b in dst_rig.order:
			var up: String = dst_rig.parents[b]
			var parent: Quaternion = dst_w.get(up, Quaternion.IDENTITY)
			var local: Quaternion = dst_rig.rest_l[b]
			if dst_w.has(b):
				local = (parent.inverse() * dst_w[b]).normalized()
			if previous.has(b) and local.dot(previous[b]) < 0.0:
				local = -local
			previous[b] = local
			clip.rotation_track_insert_key(outputs[b], t, local)
			dst_w[b] = (parent * local).normalized()
			var origin: Vector3 = positions.get(up, Vector3.ZERO)
			positions[b] = origin + parent * dst_rig.rest_p[b]

		var offset := Vector3.ZERO
		if pelvis_track >= 0:
			offset = (source.position_track_interpolate(pelvis_track, t) - entry.rest_p["pelvis"]) * ratio
			if not offset.is_finite():
				offset = Vector3.ZERO
		var lateral := Vector2(offset.x, offset.z).limit_length(radius)
		offset.x = lateral.x
		offset.z = lateral.y
		# FK used rest translations. Solve for local Y after applying horizontal motion.
		if grounded:
			var foot := minf(positions["foot.L"].y, positions["foot.R"].y)
			var basis_q: Quaternion = dst_w.get(dst_rig.parents["pelvis"], Quaternion.IDENTITY)
			var vertical := (basis_q * Vector3.UP).y
			if absf(vertical) > 0.0001:
				var drift := (basis_q * Vector3(offset.x, 0.0, offset.z)).y
				offset.y = (dst_rig.foot_y - foot - drift) / vertical
		offset.y = clampf(offset.y, low, high)
		clip.position_track_insert_key(pelvis_out, t, dst_rig.rest_p["pelvis"] + offset)
	return clip
