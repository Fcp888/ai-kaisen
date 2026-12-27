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
		var source := _load_clip(CLIP_FILES[slot])
		if source == null:
			continue
		var clip := _remap(source, skeleton, target)
		if clip.get_track_count() > 0 and library.add_animation(key, clip) == OK:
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


static func _load_clip(path: String) -> Animation:
	if _cache.has(path):
		return _cache[path]
	if not ResourceLoader.exists(path):
		return null
	var scene := ResourceLoader.load(path) as PackedScene
	if scene == null:
		return null
	var instance := scene.instantiate()
	if instance == null:
		return null
	var clip: Animation
	for child in instance.find_children("*", "AnimationPlayer", true, false):
		var player := child as AnimationPlayer
		for key in player.get_animation_list():
			if key.get_file() != "RESET":
				clip = player.get_animation(key)
				break
		if clip != null:
			break
	instance.free()
	if clip != null:
		_cache[path] = clip
	return clip


static func _remap(source: Animation, skeleton: Skeleton3D, target: NodePath) -> Animation:
	# 导入路径为 RIG_C01_Full/Skeleton3D:骨名。只在角色副本上改路径。
	var clip := source.duplicate() as Animation
	for i in range(clip.get_track_count() - 1, -1, -1):
		var path := clip.track_get_path(i)
		if path.get_subname_count() != 1 or clip.track_get_type(i) not in [
			Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D
		]:
			clip.remove_track(i)
			continue
		var bone := path.get_subname(0)
		if skeleton.find_bone(bone) < 0:
			clip.remove_track(i)
			continue
		clip.track_set_path(i, NodePath("%s:%s" % [target, bone]))
	return clip
