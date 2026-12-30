extends RefCounted
## 展示台角色模型挂载、动作库安装与轮播待机动作状态机。

const Cc0Anims = preload("res://scripts/combat/Cc0AnimLoader.gd")

const SHOWCASE_BLEND: float = 0.32
const SHOWCASE_HOP_TIME: float = 0.60
const SPELL_ENTER: String = "cc0/cc0_spell_enter"
const SPELL_SHOOT: String = "cc0/cc0_spell_shoot"
const DOMAIN_RAISE: String = "cc0/cc0_domain_raise"
const NINJA_JUMP: String = "cc0/cc0_ninja_jump"
const SLOW_CLIPS: Array[String] = [SPELL_ENTER, SPELL_SHOOT, "Melee_1", "Jump_Rise", "Jump_Land"]
const SHOWCASE_FALLBACKS: Dictionary = {
	SPELL_ENTER: "Skill_Q",
	SPELL_SHOOT: "Cast_Forward",
	DOMAIN_RAISE: "Domain_Pose",
	NINJA_JUMP: "Jump_Rise",
}
const SHOWCASE_NAMES: Dictionary = {
	"Idle": "待机呼吸",
	"Victory": "登场致意",
	SPELL_ENTER: "施法起手",
	SPELL_SHOOT: "术式释放",
	DOMAIN_RAISE: "领域起势",
	NINJA_JUMP: "凌空跃起",
	"Jump_Rise": "凌空跃起",
	"Jump_Land": "轻盈落地",
	"Cast_Forward": "向前施法",
	"Melee_1": "体术起手",
	"Melee_2": "连段展示",
	"Melee_3": "重击变招",
	"Melee_4": "终结招式",
	"Skill_Q": "技能1 演示",
	"Skill_E": "技能2 演示",
	"Skill_R": "技能3 演示",
	"Domain_Pose": "领域结印",
}
const SHOWCASE_REEL: Array[String] = [
	"Domain_Pose", "Melee_1", "Skill_Q", "Jump_Rise", "Skill_R", "Melee_2", "Victory", "Melee_3",
]

var preview_node: Node3D = null
var preview_ap: AnimationPlayer = null
var preview_char_id: String = ""

var showcase_idx: int = 0
var showcase_idle_left: float = 3.8
var showcase_clip_left: float = 0.0
var showcase_active_clip: String = "Idle"

func release() -> void:
	if is_instance_valid(preview_ap) and not preview_ap.is_queued_for_deletion():
		preview_ap.clear_queue()
		preview_ap.stop(true)
	preview_ap = null
	if is_instance_valid(preview_node) and not preview_node.is_queued_for_deletion():
		preview_node.hide()
		preview_node.queue_free()
	preview_node = null
	preview_char_id = ""
	showcase_idx = 0
	showcase_idle_left = 3.8
	showcase_active_clip = "Idle"
	showcase_clip_left = 0.0

func load_model(turntable: Node3D, char_id: String, path: String) -> bool:
	if path.is_empty() or not ResourceLoader.exists(path):
		return false
	var sc: PackedScene = load(path) as PackedScene
	var inst: Node = sc.instantiate() if sc != null and sc.can_instantiate() else null
	if inst == null:
		return false
	preview_node = Node3D.new()
	turntable.add_child(preview_node)
	preview_node.add_child(inst)
	preview_char_id = char_id
	preview_ap = find_ap(inst)
	if not is_ready():
		preview_ap = null
		return false
	Cc0Anims.install_on(preview_ap)
	# 只在当前播放器循环，避免改写与战斗角色共享的原生 Animation。
	preview_ap.animation_set_next("Idle", "Idle")
	return true

func advance_zero() -> void:
	if is_instance_valid(preview_ap):
		preview_ap.advance(0.0)

func has_animation(clip_name: String) -> bool:
	return is_instance_valid(preview_ap) and preview_ap.has_animation(clip_name)

func is_ready() -> bool:
	return (is_instance_valid(preview_node) and not preview_node.is_queued_for_deletion()
		and is_instance_valid(preview_ap) and preview_ap.is_inside_tree()
		and not preview_ap.is_queued_for_deletion() and preview_ap.has_animation("Idle"))

func find_ap(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n
	for c: Node in n.get_children():
		var f: AnimationPlayer = find_ap(c)
		if f != null:
			return f
	return null

func trigger_clip(clip_name: String = "") -> String:
	if not is_ready():
		return ""
	var target: String = clip_name
	if target == "":
		target = SHOWCASE_REEL[showcase_idx % SHOWCASE_REEL.size()]
		showcase_idx += 1
	if not preview_ap.has_animation(target):
		target = str(SHOWCASE_FALLBACKS.get(target, "Idle"))
	return play_clip(target if preview_ap.has_animation(target) else "Idle")

func play_clip(clip_name: String) -> String:
	if not is_ready() or not preview_ap.has_animation(clip_name):
		return ""
	var anim: Animation = preview_ap.get_animation(clip_name)
	if anim == null:
		return ""
	# 施法两段各只有 0.5 秒，稍放慢给手势留出时间。亮相只走一遍。
	var speed: float = 1.0
	if clip_name in SLOW_CLIPS:
		speed = 0.80
	elif clip_name == "Victory":
		speed = 1.15
	# 短动作的淡入、淡出各最多占三成，给起跳和落地留出完整姿态。
	var duration: float = anim.length / speed
	var fade: float = minf(SHOWCASE_BLEND, duration * 0.30)
	var blend: float = fade
	if showcase_active_clip != "Idle":
		# 按上一段的剩余时间收尾。掉帧越过片尾时只保留短过渡。
		var remaining: float = 0.0
		var playing_speed: float = preview_ap.get_playing_speed()
		if playing_speed > 0.0:
			remaining = (preview_ap.current_animation_length - preview_ap.current_animation_position) / playing_speed
		blend = minf(blend, maxf(0.08, remaining))
	var replay: bool = preview_ap.current_animation == clip_name
	preview_ap.play(clip_name, blend, speed)
	if replay and clip_name != "Idle":
		preview_ap.seek(0.0)
	showcase_active_clip = clip_name
	if clip_name == "Idle":
		showcase_clip_left = 0.0
		showcase_idle_left = 3.6 + 0.4 * (showcase_idx % 3)
	else:
		showcase_clip_left = duration - fade
		if clip_name == NINJA_JUMP:
			showcase_clip_left = minf(showcase_clip_left, SHOWCASE_HOP_TIME)
	return "动作：%s" % str(SHOWCASE_NAMES.get(clip_name, clip_name))

func update(delta: float, pause_idle: bool) -> String:
	if not is_finite(delta) or delta <= 0.0 or not is_instance_valid(preview_ap):
		return ""
	if showcase_active_clip == "Idle":
		if pause_idle:
			return ""
		showcase_idle_left -= delta
		if showcase_idle_left <= 0.0:
			return trigger_clip()
		return ""

	# 只根据当前动作接续。中途点其他动作时，旧动作没有延迟回调抢回播放权。
	showcase_clip_left -= delta
	if showcase_clip_left > 0.0 and preview_ap.is_playing():
		return ""
	if showcase_active_clip == SPELL_ENTER and preview_ap.has_animation(SPELL_SHOOT):
		return play_clip(SPELL_SHOOT)
	if (showcase_active_clip == NINJA_JUMP or showcase_active_clip == "Jump_Rise") and preview_ap.has_animation("Jump_Land"):
		return play_clip("Jump_Land")
	return play_clip("Idle")
