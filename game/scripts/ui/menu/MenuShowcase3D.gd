extends RefCounted
## 展示台协调器：管理镜头、转台阻尼/拖拽、角色切换过渡，并将场景搭建与动作轮播委托给子模块。

signal preview_changed

const ShowcaseStageRig = preload("res://scripts/ui/menu/ShowcaseStageRig.gd")
const ShowcaseAnimPreview = preload("res://scripts/ui/menu/ShowcaseAnimPreview.gd")
const Cc0Anims = ShowcaseAnimPreview.Cc0Anims

const SHOWCASE_BLEND: float = ShowcaseAnimPreview.SHOWCASE_BLEND
const SHOWCASE_HOP_TIME: float = ShowcaseAnimPreview.SHOWCASE_HOP_TIME
const ENTRY_TIME: float = 0.34
const ENTRY_YAW: float = 0.30
const ENTRY_SCALE_DROP: float = 0.055
const SPIN_DRAG: float = 5.6
const ENTRY_MAX_SPEED: float = 5.6
const DETAIL_INTERVAL: float = 1.0 / 30.0
const CAMERA_SETTLE_SQ: float = 0.00000064
const ANGLE_EPS: float = 0.00025
const SPELL_ENTER: String = ShowcaseAnimPreview.SPELL_ENTER
const SPELL_SHOOT: String = ShowcaseAnimPreview.SPELL_SHOOT
const DOMAIN_RAISE: String = ShowcaseAnimPreview.DOMAIN_RAISE
const NINJA_JUMP: String = ShowcaseAnimPreview.NINJA_JUMP
const SLOW_CLIPS: Array[String] = ShowcaseAnimPreview.SLOW_CLIPS
const SHOWCASE_FALLBACKS: Dictionary = ShowcaseAnimPreview.SHOWCASE_FALLBACKS
const SHOWCASE_NAMES: Dictionary = ShowcaseAnimPreview.SHOWCASE_NAMES
const SHOWCASE_REEL: Array[String] = ShowcaseAnimPreview.SHOWCASE_REEL

var _stage_root: Node3D
var _rig: ShowcaseStageRig
var _anim: ShowcaseAnimPreview = ShowcaseAnimPreview.new()
var menu_time: float = 0.0

var accent_tween: Tween:
	get: return _rig.accent_tween
	set(value): _rig.accent_tween = value
var camera: Camera3D:
	get: return _rig.camera
	set(value): _rig.camera = value
var turntable: Node3D:
	get: return _rig.turntable
	set(value): _rig.turntable = value
var world_env: WorldEnvironment:
	get: return _rig.world_env
	set(value): _rig.world_env = value
var stage_plaque: PanelContainer:
	get: return _rig.stage_plaque
	set(value): _rig.stage_plaque = value
var preview_node: Node3D:
	get: return _anim.preview_node
	set(value): _anim.preview_node = value
var preview_ap: AnimationPlayer:
	get: return _anim.preview_ap
	set(value): _anim.preview_ap = value
var showcase_active_clip: String:
	get: return _anim.showcase_active_clip
	set(value): _anim.showcase_active_clip = value
var showcase_idx: int:
	get: return _anim.showcase_idx
	set(value): _anim.showcase_idx = value

var cam_target_pos: Vector3 = Vector3(-0.22, 1.32, 3.22)
var cam_target_look: Vector3 = Vector3(0.45, 0.96, 0.0)
var cam_cur_pos: Vector3 = Vector3(-0.22, 1.32, 3.22)
var cam_cur_look: Vector3 = Vector3(0.45, 0.96, 0.0)

var _entry_left: float = 0.0
var _turn_left: float = 0.0
var _turn_duration: float = ENTRY_TIME
var _turn_offset: float = 0.0
var _idle_turn_accum: float = 0.0
var _detail_accum: float = 0.0
var _detail_due: bool = true
var _camera_accum: float = 0.0
var _last_camera_pos: Vector3 = Vector3.ZERO
var _last_camera_look: Vector3 = Vector3.ZERO
var _last_drag_yaw: float = 0.0
var is_dragging_stage: bool = false:
	set(value):
		if value and not is_dragging_stage and is_instance_valid(_rig.turntable):
			_last_drag_yaw = _rig.turntable.rotation.y
			# 手指接管转向，模型缩放和灯光仍能自然收尾。
			_turn_left = 0.0
			_idle_turn_accum = 0.0
		is_dragging_stage = value
var drag_vel: float = 0.0
var drag_idle_cooldown: float = 0.0

func _init(stage_root: Node3D) -> void:
	_stage_root = stage_root
	_rig = ShowcaseStageRig.new(stage_root)

# ====================== 3D 展示台与铭牌 ======================
func build_stage() -> void:
	if not is_instance_valid(_stage_root) or _stage_root.is_queued_for_deletion() or is_instance_valid(_rig.turntable):
		return
	if not _stage_root.tree_exiting.is_connected(_on_stage_exit):
		_stage_root.tree_exiting.connect(_on_stage_exit)
	_rig.build_stage(cam_cur_pos, cam_cur_look)
	_last_camera_pos = cam_cur_pos
	_last_camera_look = cam_cur_look

func set_glow_enabled(enabled: bool) -> void:
	_rig.set_glow_enabled(enabled)

func build_plaque(root: Control) -> void:
	_rig.build_plaque(root, on_stage_action_pressed)

func tint_showcase(tint: Color) -> void:
	_rig.tint_showcase(tint)

func clear_preview() -> void:
	_release_preview()
	_rig.reset_visuals()

func _release_preview() -> void:
	_entry_left = 0.0
	_turn_left = 0.0
	_turn_duration = ENTRY_TIME
	_turn_offset = 0.0
	_idle_turn_accum = 0.0
	is_dragging_stage = false
	_last_drag_yaw = 0.0
	drag_vel = 0.0
	drag_idle_cooldown = 0.0
	_anim.release()
	_rig.set_pose_button_enabled(false)

func _on_stage_exit() -> void:
	# MainMenu 允许同一个实例再次挂树。只清临时对象，舞台和铭牌继续由根节点持有。
	if _anim.preview_node != null or _anim.preview_ap != null or _rig.accent_tween != null or is_dragging_stage or drag_idle_cooldown > 0.0:
		clear_preview()
	menu_time = 0.0
	_detail_accum = 0.0
	_detail_due = true
	_camera_accum = 0.0

# ====================== 角色切换与动作预览 ======================
func load_preview_model(char_id: String, path: String) -> void:
	_release_preview()
	if not _turntable_live():
		return
	if not _anim.load_model(_rig.turntable, char_id, path):
		return
	play_showcase("Idle")
	_anim.advance_zero()
	_rig.set_pose_button_enabled(true)

func showcase_color(char_id: String, fallback: Color) -> Color:
	var data: Variant = GameState.CHARACTERS.get(char_id, {}).get("showcase_color")
	if data is Color:
		return data
	if data is String and String(data).is_valid_html_color():
		return Color(data)
	return fallback

func refresh_preview(char_id: String, quiet_idle: bool = false) -> void:
	if not _turntable_live():
		return
	is_dragging_stage = false
	drag_idle_cooldown = 0.0
	drag_vel = 0.0
	_anim.showcase_idx = 0
	var info: Dictionary = GameState.get_char(char_id)
	var col: Color = info.get("color", Color(0.4, 0.8, 1.0))
	var acc: Color = info.get("accent", col)
	# 重复点当前角色只重播致意，不重新实例化模型和动作库。
	if char_id != _anim.preview_char_id or not showcase_ready():
		load_preview_model(char_id, str(info.get("model", "")))
		var front: float = stage_front_yaw()
		if not quiet_idle and is_instance_valid(_anim.preview_node):
			# 从当下的真实角度接力，包括上次未转完的亮相和拖拽惯性。大角度按限速延长回正。
			_turn_offset = angle_difference(front, _rig.turntable.rotation.y)
			_turn_duration = maxf(ENTRY_TIME, 1.5 * absf(_turn_offset) / ENTRY_MAX_SPEED)
			_turn_left = _turn_duration
			_entry_left = ENTRY_TIME
			_anim.preview_node.scale = Vector3.ONE * (1.0 - ENTRY_SCALE_DROP)
		else:
			_rig.turntable.rotation.y = front
	elif quiet_idle:
		_turn_left = 0.0
		_entry_left = 0.0
		_anim.preview_node.scale = Vector3.ONE
	tint_showcase(showcase_color(char_id, acc))
	_rig.set_dust_color(acc.lightened(0.35))
	var ready_to_play: bool = showcase_ready()
	_rig.set_pose_button_enabled(ready_to_play)
	if ready_to_play:
		if not quiet_idle:
			trigger_showcase_clip("Victory" if _anim.has_animation("Victory") else SPELL_ENTER)
		else:
			if _anim.showcase_active_clip != "Idle":
				play_showcase("Idle")
			_anim.showcase_idle_left = 3.6
	else:
		_rig.set_anim_text("动作：暂无预览")

	preview_changed.emit()
	_rig.update_plaque_character(info, acc)

func find_ap(n: Node) -> AnimationPlayer:
	return _anim.find_ap(n)

func stage_front_yaw() -> float:
	# 展示模型的正面为 +Z，镜头在转台左前方。
	if not is_instance_valid(_rig.turntable):
		return 0.0
	var to_camera: Vector3 = cam_cur_pos - _rig.turntable.position
	if not to_camera.is_finite() or Vector2(to_camera.x, to_camera.z).length_squared() < 0.000001:
		return 0.0
	return atan2(to_camera.x, to_camera.z)

func _turntable_live() -> bool:
	return is_instance_valid(_rig.turntable) and _rig.turntable.is_inside_tree() and not _rig.turntable.is_queued_for_deletion()

func on_stage_action_pressed() -> void:
	if not showcase_ready():
		return
	AudioManager.play("ui_click", -2.0)
	trigger_showcase_clip()

# 供 QA 与玩家按钮手动触发下一段展示动作
func trigger_showcase_clip(clip_name: String = "") -> void:
	var label_text: String = _anim.trigger_clip(clip_name)
	if not label_text.is_empty():
		_rig.set_anim_text(label_text)

func showcase_ready() -> bool:
	return _anim.is_ready()

func play_showcase(clip_name: String) -> void:
	var label_text: String = _anim.play_clip(clip_name)
	if not label_text.is_empty():
		_rig.set_anim_text(label_text)

func update_showcase(delta: float, modal_open: bool) -> void:
	var pause_idle: bool = is_dragging_stage or drag_idle_cooldown > 0.0 or modal_open
	var label_text: String = _anim.update(delta, pause_idle)
	if not label_text.is_empty():
		_rig.set_anim_text(label_text)

# ====================== 帧更新：时钟、镜头与转台阻尼 ======================
func advance_clock(delta: float) -> void:
	if not is_finite(delta) or delta <= 0.0:
		return
	# 触控和联机计时逐帧走。只有微光、星空和重心摆动共用低频刷新节拍。
	menu_time += delta
	_detail_accum += delta
	_detail_due = _detail_accum >= DETAIL_INTERVAL
	if _detail_due:
		_detail_accum = fmod(_detail_accum, DETAIL_INTERVAL)
		_rig.set_sky_time(menu_time)
	_rig.prune_accent_tween()
	if not _detail_due and _entry_left <= 0.0 and _rig.accent_tween == null:
		return
	_rig.update_rim_breath(menu_time, _entry_left / ENTRY_TIME)

func update_camera(delta: float) -> void:
	if not is_finite(delta) or delta <= 0.0 or not is_instance_valid(_rig.camera) or not _rig.camera.is_inside_tree() \
			or not cam_target_pos.is_finite() or not cam_target_look.is_finite():
		return
	# 页面切换逐帧跟随，进入呼吸范围后累积实际时间，避免降低刷新频率拖慢收敛。
	_camera_accum += delta
	if _camera_accum < DETAIL_INTERVAL and cam_cur_pos.distance_squared_to(cam_target_pos) < 0.0025 \
			and cam_cur_look.distance_squared_to(cam_target_look) < CAMERA_SETTLE_SQ:
		return
	delta = _camera_accum
	_camera_accum = 0.0
	var breathe: Vector3 = Vector3(sin(menu_time * 0.55) * 0.04, cos(menu_time * 0.42) * 0.025, 0.0)
	cam_cur_pos = cam_cur_pos.lerp(cam_target_pos + breathe, 1.0 - exp(-delta * 5.2)) if cam_cur_pos.is_finite() else cam_target_pos
	cam_cur_look = cam_cur_look.lerp(cam_target_look, 1.0 - exp(-delta * 6.0)) if cam_cur_look.is_finite() else cam_target_look
	if cam_cur_pos.distance_squared_to(_last_camera_pos) < CAMERA_SETTLE_SQ \
			and cam_cur_look.distance_squared_to(_last_camera_look) < CAMERA_SETTLE_SQ:
		return
	var view: Vector3 = cam_cur_look - cam_cur_pos
	if not is_finite(view.length_squared()) or Vector2(view.x, view.z).length_squared() < 0.000001:
		return
	_rig.camera.global_transform = Transform3D(Basis.looking_at(view, Vector3.UP), cam_cur_pos)
	_last_camera_pos = cam_cur_pos
	_last_camera_look = cam_cur_look

## 轻微越过正面后停稳，终点角速度为零。只动转台及模型外层，不改骨架或动画资源。
static func _entry_weight(left: float) -> float:
	var u: float = smoothstep(0.0, ENTRY_TIME, left) if is_finite(left) else 0.0
	return u * u * (2.4 * u - 1.4)

func update_turntable(delta: float) -> void:
	if not is_finite(delta) or delta <= 0.0 or not _turntable_live():
		return
	var entering: bool = _entry_left > 0.0
	if entering:
		_entry_left = maxf(0.0, _entry_left - delta)
	# 轻微移重心，脚底仍贴着台面。腾跃原片只有收腿姿势，补一段原地小跳。
	var breath: float = sin(menu_time * TAU / 3.2) if _detail_due else 0.0
	var pnode: Node3D = _anim.preview_node
	if is_instance_valid(pnode):
		if entering:
			pnode.scale = Vector3.ONE * (1.0 - ENTRY_SCALE_DROP * _entry_weight(_entry_left))
		if _detail_due and absf(pnode.rotation.z - 0.005 * breath) >= ANGLE_EPS:
			pnode.rotation.z = 0.005 * breath
		if _anim.showcase_active_clip == NINJA_JUMP:
			var t: float = clampf(_anim.showcase_clip_left / SHOWCASE_HOP_TIME, 0.0, 1.0)
			pnode.position.y = 0.16 * 4.0 * t * (1.0 - t)
		elif pnode.position.y != 0.0:
			pnode.position.y = move_toward(pnode.position.y, 0.0, delta * 1.1)
	if _detail_due:
		_rig.update_pedestal_breath(breath)

	if is_dragging_stage:
		# 触摸设备偶尔只上报位置。用帧间实际转角补足速度，停指后快速消除余速。
		var moved: float = angle_difference(_last_drag_yaw, _rig.turntable.rotation.y)
		_last_drag_yaw = _rig.turntable.rotation.y
		if absf(moved) > 0.0001 and delta > 0.0:
			var sample: float = clampf(moved / delta, -4.5, 4.5)
			drag_vel = lerpf(drag_vel, sample, 1.0 - exp(-delta * 42.0))
		else:
			drag_vel *= exp(-delta * 22.0)
		return
	if _turn_left > 0.0:
		_turn_left = maxf(0.0, _turn_left - delta)
		var weight: float = smoothstep(0.0, _turn_duration, _turn_left)
		# 已接近正面时保留亮相的小摆动。大角度只走最短弧，起止角速度均为零。
		var flourish: float = maxf(0.0, ENTRY_YAW - absf(_turn_offset)) * 4.0 * weight * (1.0 - weight)
		var target: float = stage_front_yaw() + _turn_offset * weight + flourish
		_rig.turntable.rotation.y += angle_difference(_rig.turntable.rotation.y, target)
		return
	if drag_idle_cooldown > 0.0:
		drag_idle_cooldown = maxf(0.0, drag_idle_cooldown - delta)
	if absf(drag_vel) > 0.002:
		var decay: float = exp(-delta * SPIN_DRAG)
		_rig.turntable.rotation.y += drag_vel * (1.0 - decay) / SPIN_DRAG
		drag_vel *= decay
		if absf(drag_vel) <= 0.002:
			drag_vel = 0.0
	elif drag_idle_cooldown <= 0.0:
		# 放手后留出观察时间，再缓慢回正。待机只小幅摆转，亮相始终面向镜头。
		var idle: bool = _anim.showcase_active_clip == "Idle"
		var target: float = stage_front_yaw() + (0.24 * sin(menu_time * 0.48) if idle else 0.0)
		var gap: float = angle_difference(_rig.turntable.rotation.y, target)
		if idle and absf(gap) < 0.12 and not _detail_due and _idle_turn_accum + delta < DETAIL_INTERVAL:
			_idle_turn_accum += delta
			return
		delta += _idle_turn_accum
		_idle_turn_accum = 0.0
		if absf(gap) >= ANGLE_EPS:
			var follow: float = 1.0 - exp(-delta * (1.6 if idle else 7.0))
			_rig.turntable.rotation.y += clampf(gap * follow, -delta * 1.8, delta * 1.8)
