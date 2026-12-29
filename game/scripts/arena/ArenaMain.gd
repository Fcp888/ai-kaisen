extends Node3D
class_name ArenaMain
## 主战斗场景：1:30 大圆形角斗场 + 双方角色 + 电影感镜头 + 全套特效/星雨/领域/局域网结算

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const SkillKits = preload("res://scripts/fighter/SkillKits.gd")
const VfxLib = preload("res://scripts/combat/VfxLibrary.gd")
const Cc0Anims = preload("res://scripts/combat/Cc0AnimLoader.gd")
const ScreenFxLayer = preload("res://scripts/combat/ScreenFxLayer.gd")
var screen_fx: ScreenFxLayer = null

var _stage_fireflies: Node3D
var _firefly_stage := ""
var _exiting := false

var arena_builder: ArenaBuilder = null
var domain_overlay: DomainOverlay = null
var domain_cutin: DomainCutin = null
var p1: FighterController = null
var p2: FighterController = null
var fighters: Array[FighterController] = []
var ai_controllers: Array[FighterAI] = []
var p2_ai: FighterAI = null
var camera: Camera3D = null
var hud: HUD = null
var settings_panel: SettingsPanel
var _mouse_before_settings := Input.MOUSE_MODE_VISIBLE

var shake_amount: float = 0.0
var _shake_noise := FastNoiseLite.new()
var _shake_time := 0.0
const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")
const Sight = preload("res://scripts/combat/ObstacleSight.gd")
var _push := Vector3.ZERO
var _push_time := 0
var hitstop_timer: float = 0.0
var _lan_match := false
const MAX_IMPACT_HITSTOP := 0.035
const FOV_RELEASE_MS := 180
var _fov_punch := 0.0
var _fov_peak := 0.0
var _fov_release_at := 0
var base_fov: float = 60.0
var match_state: String = "intro"  # intro, fighting, ko, over
var intro_timer: float = 1.6
var _entry_fade: Tween
var match_time: float = 0.0
var fx_particles: Array[Dictionary] = []
var shockwaves: Array[Dictionary] = []
var slash_arcs: Array[Dictionary] = []
var dmg_labels: Array[Dictionary] = []
var rain_timers: Array[Dictionary] = []
# 3D 浮动伤害数字体系：扇形错位槽位、活跃上限、世界空间像素缩放与分级阈值。
const POPUP_PIXEL_SIZE := 0.008
const POPUP_MAX_ACTIVE := 18
const POPUP_FAN_OFFSETS := [-0.55, 0.55, -0.28, 0.28]
const POPUP_FAN_RESET_MSEC := 260
const POPUP_DAMAGE_HEAVY_MIN := 70
const POPUP_DAMAGE_BURST_MIN := 140
var _popup_slot_idx: int = 0
var _popup_last_spawn_ms: int = -100000

var cam_current_pos: Vector3 = Vector3(0, 5.5, 11.5)
var cam_current_look: Vector3 = Vector3(0, 1.4, 0)
var cam_user_yaw: float = 0.0
var cam_user_pitch: float = -0.22
var free_cam_yaw: float = 0.0
var _camera_yaw := 0.0
var _was_locked: bool = true
const CAMERA_MARGIN := 0.45
const CAMERA_SKIN := 0.14
const MOUSE_YAW_SENS := 0.0038
const MOUSE_PITCH_SENS := 0.0030
const LOCK_CAM_YAW_LIMIT := 0.78
const LOCK_CAM_RECENTER_DELAY := 1.6
const DOUBLE_TAB_SWITCH_MSEC := 650
const WHEEL_SWITCH_DEBOUNCE_MSEC := 110
const SOFT_LOCK_CONE_DEG := 38.0
const SOFT_LOCK_MAX_DIST := 66.0
const RETICLE_COLOR_HARD := Color(1.0, 0.84, 0.30, 0.92)
const RETICLE_COLOR_SOFT := Color(0.36, 0.92, 1.0, 0.68)
var _camera_probe := PhysicsShapeQueryParameters3D.new()
var _camera_recovery: float = 0.0
var _giant_cam_pull: float = 0.0
var _giant_cam_lift: float = 0.0
var lock_reticle: Node3D = null
var _reticle_diamond: MeshInstance3D = null
var _reticle_ring: MeshInstance3D = null
var _reticle_mat: StandardMaterial3D = null
var soft_lock_target: FighterController = null
var _fp_hidden_fighter: FighterController = null
var _last_unlock_ms: int = -100000
var _last_unlocked_target: FighterController = null
var _last_wheel_switch_ms: int = -100000
var _cam_mouse_idle_time: float = 0.0
var _window_focused: bool = true
var _mouse_capture_armed: bool = true
var _last_lock_hud_target: String = ""
var clash_tick_timer: float = 0.0
const GEMINI_DOMAIN_STAR_DAMAGE := 24.0
const DOMAIN_COLLAPSE_TITLES := {
	CombatIds.CHAR_CHATGPT: "白洞坍缩！",
	CombatIds.CHAR_WHALE: "账单结算！",
	CombatIds.CHAR_CLAUDE: "终审封禁！",
}
var gemini_node_timer: float = 0.0
var claude_pulse_timer: float = 0.0
# 封闭结界：开圈瞬间被封的敌方 instance_id，以及撞壁反馈节流（按物理帧计 0.35s = 21 帧）。
var _domain_trapped_ids: Dictionary = {}
var _domain_wall_last_fx_frame: Dictionary = {}
var _active_domain_radius_cache: float = GameState.DOMAIN_RADIUS_OPEN
var _active_domain_closed_cache: bool = true
# ChatGPT 领域施加的过载目标，用于开放领域出圈时只清领域来源的过载、保留散热核心爆炸造成的过载。
var _domain_overload_ids: Dictionary = {}
const DOMAIN_WALL_FX_INTERVAL_FRAMES := 21
const DOMAIN_WALL_REBOUND_SPEED := 3.2

const HistoryStore := preload("res://scripts/autoload/MatchHistory.gd")
var _history_queued := false
var _format_label := "1v1"
var _to_win := 1
var _ko_started := 0
var _bgm_ducked := false
var _last_cutin_dim := false
var _next_lan_badge_ms := 0
var _next_minimap_ms: int = 0
var _winner: FighterController
var _ko_loser: FighterController
var _orbit_angle := 0.0
var _combo_age := 0.0
var _combo_idle := 0.0
var _current_combo_dmg := 0.0
var _max_combo_dmg := 0.0
var _dummy_hp := 0.0
var _training_spot := 0
var _spectate_target: FighterController = null
var _spectate_hint_text: String = ""
var _hp_watch_prev: Dictionary = {}

static func clear_combat_caches() -> void:
	Projectile.clear_visual_cache()
	VfxLib.clear_cache()
	Cc0Anims.clear_cache()

static func _live(node: Variant) -> bool:
	return is_instance_valid(node) and node.is_inside_tree() and not node.is_queued_for_deletion()

func _arena_live() -> bool:
	return not _exiting and is_inside_tree() and not is_queued_for_deletion()

func _ready() -> void:
	# 断开连接时 NetworkManager 会先重置 mode，离场清理仍须遵守本局的联机限制。
	_lan_match = GameState.mode in [GameState.GameMode.LAN_HOST, GameState.GameMode.LAN_CLIENT]
	# 在角色（priority=0）物理步进之后执行结界壁钳制与训练帧采样，保证本帧位置不被二次推出。
	process_physics_priority = 1
	GameState.reset_round_scores()
	if GameState.mode == GameState.GameMode.VS_AI and not NetworkManager.is_lan_active() and GameState.match_format != GameState.MatchFormat.FFA_4P:
		_to_win = maxi(1, GameState.match_rounds_to_win)
	Projectile.preload_props()
	arena_builder = ArenaBuilder.new()
	add_child(arena_builder)

	domain_overlay = DomainOverlay.new()
	domain_overlay.arena_ref = arena_builder
	add_child(domain_overlay)

	camera = Camera3D.new()
	camera.fov = base_fov
	camera.far = 220.0
	add_child(camera)

	_spawn_fighters()
	var fighter_rids: Array[RID] = []
	for f in fighters:
		fighter_rids.append(f.get_rid())
	var lens := SphereShape3D.new()
	lens.radius = CAMERA_SKIN
	_camera_probe.shape = lens
	_camera_probe.exclude = fighter_rids
	_camera_probe.collision_mask = CombatIds.LAYER_WORLD
	_shake_noise.frequency = 1.0
	_shake_noise.fractal_type = FastNoiseLite.FRACTAL_NONE
	_create_lock_reticle()

	hud = HUD.new()
	add_child(hud)
	hud.bind_all_fighters(fighters)
	if GameState.mode == GameState.GameMode.TRAINING:
		_setup_training()
	var stage: Dictionary = GameState.STAGE_META.get(arena_builder.current_stage_id, {})
	if GameState.match_format == GameState.MatchFormat.TEAM_2V2:
		_format_label = "2v2"
	elif GameState.match_format == GameState.MatchFormat.FFA_4P:
		_format_label = "4P"
	elif GameState.mode == GameState.GameMode.TRAINING:
		_format_label = "训练"
	hud.set_stage_label(stage.get("name", arena_builder.current_stage_id), _format_label)
	_sync_score()
	domain_cutin = DomainCutin.new()
	add_child(domain_cutin)
	# 第三批全屏屏效层（layer=35，闲时 0 开销）；低配探针指向 SettingsPanel.perf_mode_enabled。
	screen_fx = ScreenFxLayer.new()
	screen_fx.low_perf_probe = _is_low_perf
	# 屏效按 delta / Engine.time_scale 计时。先消费本帧 delta，再由竞技场切换下一帧的倍率。
	screen_fx.process_priority = process_priority - 1
	add_child(screen_fx)
	_update_camera(0.0, true)
	if hud.has_signal("rematch_requested"):
		hud.connect("rematch_requested", _restart_match)
	elif hud.has_signal("rematch_pressed"):
		hud.connect("rematch_pressed", _restart_match)
	if hud.has_signal("return_lobby_requested"):
		hud.connect("return_lobby_requested", _return_to_menu)
	elif hud.has_signal("menu_pressed"):
		hud.connect("menu_pressed", _return_to_menu)
	# 触控摇杆 / 动作 / 右半屏视角（has_signal 守卫，兼容 HUD 并行接入顺序）
	if hud.has_signal("touch_move_changed"):
		hud.connect("touch_move_changed", _on_touch_move_changed)
	if hud.has_signal("touch_action_triggered"):
		hud.connect("touch_action_triggered", _on_touch_action_triggered)
	if hud.has_signal("touch_camera_dragged"):
		hud.connect("touch_camera_dragged", _on_touch_camera_dragged)
	# Route F1 through the arena so it respects the settings overlay in LAN.
	hud.set_process_unhandled_input(false)
	hud.settings_requested.connect(_toggle_in_match_settings)
	# SettingsPanel handles Esc in PROCESS_MODE_ALWAYS while combat is paused.
	settings_panel = SettingsPanel.new()
	hud.add_child(settings_panel)
	settings_panel.restart_requested.connect(_restart_match)
	settings_panel.return_menu_requested.connect(_return_to_menu)
	settings_panel.closed.connect(_on_settings_closed)
	settings_panel.glow_changed.connect(_on_glow_changed)
	settings_panel.shake_toggle.toggled.connect(_on_shake_changed)
	_on_glow_changed(settings_panel.glow_enabled)
	_sync_stage_fireflies()
	if DisplayServer.get_name() != "headless" and not _is_low_perf():
		VfxLib.preload_combat_core()
	# 常规非训练局与训练首次进入：亮青 READY（0.65s）弹性横幅 -> intro 结束时金辉 FIGHT!。
	# 训练中途重置位置不再弹 READY/FIGHT!；QA 手动切 fighting 并清空 banner_label 后无任何回调重弹。
	hud.show_banner("READY", Color(0.35, 0.88, 1.0), 0.65)
	_show_round_intro(1)
	AudioManager.play("buff", -2.0)

	NetworkManager.peer_disconnected_game.connect(_on_peer_left)
	NetworkManager.start_match_signal.connect(_on_lan_rematch_started)
	_setup_entry_fade()

func _setup_entry_fade() -> void:
	# 入场黑金淡入：0.26s 丝滑淡出后自毁；无头模式直接跳过，不影响任何无头 QA / 截图帧。
	if DisplayServer.get_name() == "headless":
		return
	var layer := CanvasLayer.new()
	layer.name = "EntryBlackGoldFade"
	layer.layer = 40
	add_child(layer)

	var curtain := Control.new()
	curtain.name = "Curtain"
	curtain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(curtain)
	curtain.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var bg := ColorRect.new()
	bg.color = Color(0.028, 0.024, 0.018, 1.0)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	curtain.add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var gold_line := ColorRect.new()
	gold_line.anchor_left = 0.31
	gold_line.anchor_right = 0.69
	gold_line.anchor_top = 0.5
	gold_line.anchor_bottom = 0.5
	gold_line.offset_top = -1.0
	gold_line.offset_bottom = 1.0
	gold_line.color = Color(0.88, 0.70, 0.32, 0.85)
	gold_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	curtain.add_child(gold_line)

	curtain.modulate.a = 1.0
	_entry_fade = layer.create_tween()
	_entry_fade.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_entry_fade.tween_property(curtain, "modulate:a", 0.0, 0.26)
	_entry_fade.tween_callback(layer.queue_free)

func _spawn_fighters() -> void:
	fighters.clear()
	ai_controllers.clear()
	var is_lan := NetworkManager.is_lan_active()
	var spawns := arena_builder.get_spawn_points()
	var roster := GameState.get_match_roster()
	# 兼容单人直接切入训练场/VS_AI，确保 slot 0 为本地玩家、slot 1..N 为对手/队友
	if roster.is_empty():
		roster = [
			{"slot": 0, "char_id": GameState.local_char_id, "team": 0, "peer_id": 1, "is_ai": false},
			{"slot": 1, "char_id": GameState.remote_char_id, "team": 1, "peer_id": 0, "is_ai": true},
		]
	var local_peer_id := multiplayer.get_unique_id() if is_lan else 1
	for i in range(roster.size()):
		var entry: Dictionary = roster[i]
		var slot: int = int(entry.get("slot", i))
		var cid: String = str(entry.get("char_id", CombatIds.ALL_CHARS[slot % CombatIds.ALL_CHARS.size()]))
		var team: int = int(entry.get("team", slot))
		var peer_id: int = int(entry.get("peer_id", 0))
		var is_local: bool = (peer_id == local_peer_id) if is_lan else (slot == 0)
		var is_ai_slot: bool = (not is_local) and (not is_lan or peer_id == 0)
		if GameState.mode == GameState.GameMode.TRAINING and slot > 0:
			is_ai_slot = true

		var f := FighterController.new()
		f.name = "Fighter_P%d" % (slot + 1)
		f.position = spawns[slot % spawns.size()]
		f.rotation.y = atan2(-f.position.x, -f.position.z)
		add_child(f)
		f.setup_fighter(cid, slot, is_local, is_ai_slot, self)
		f.team_id = team
		f.defeated.connect(_on_fighter_defeated)
		f.hp_changed.connect(_on_fighter_hp_changed_direction.bind(f))
		# 空中位移次数信号（并行 agent 新增，has_signal + 4 参守卫，零竞态）：仅本地角色转发 HUD 豆点徽章。
		if is_local and f.has_signal("air_charges_changed"):
			for sig: Dictionary in f.get_signal_list():
				if str(sig.get("name", "")) == "air_charges_changed" and (sig.get("args", []) as Array).size() == 4:
					f.connect("air_charges_changed", _on_air_charges_changed)
					break
		_hp_watch_prev[f.get_instance_id()] = f.hp
		fighters.append(f)

		if is_ai_slot:
			var ai := FighterAI.new()
			add_child(ai)
			ai.setup(f, 0 if GameState.mode == GameState.GameMode.TRAINING else GameState.ai_difficulty)
			ai_controllers.append(ai)

	p1 = fighters[0] if fighters.size() > 0 else null
	p2 = fighters[1] if fighters.size() > 1 else null
	p2_ai = ai_controllers[0] if ai_controllers.size() > 0 else null

	for f in fighters:
		f.opponent = _pick_initial_enemy(f)

	_connect_stage_props()

	var me: FighterController = get_local_fighter()
	var foe: FighterController = me.opponent if me != null else null
	if me and foe:
		var back: Vector3 = (me.global_position - foe.global_position).normalized()
		var cam_offset: Vector3 = back * 8.6 + Vector3(0, 4.2, 0)
		free_cam_yaw = atan2(cam_offset.x, cam_offset.z)
		cam_current_pos = me.global_position + cam_offset
		cam_current_look = foe.global_position + Vector3(0, 1.3, 0)

func _connect_stage_props() -> void:
	for prop in arena_builder.get_destructibles():
		if not prop.prop_broken.is_connected(_on_stage_prop_broken):
			prop.prop_broken.connect(_on_stage_prop_broken)

func _pick_initial_enemy(me: FighterController) -> FighterController:
	var best: FighterController = null
	var best_d := 99999.0
	for cand in fighters:
		if not _live(cand) or cand == me or cand.is_dead or cand.hp <= 0.0 or not cand.global_position.is_finite():
			continue
		if GameState.are_allies(me.team_id, cand.team_id, GameState.match_format):
			continue
		var d := me.global_position.distance_to(cand.global_position)
		if d < best_d:
			best_d = d
			best = cand
	return best

func _living_enemies(me: FighterController) -> Array[FighterController]:
	var enemies: Array[FighterController] = []
	if not _live(me):
		return enemies
	for cand in fighters:
		if not _live(cand) or cand == me or cand.is_dead or cand.hp <= 0.0 or not cand.global_position.is_finite():
			continue
		if GameState.are_allies(me.team_id, cand.team_id, GameState.match_format):
			continue
		enemies.append(cand)
	return enemies

func _sorted_living_enemies(me: FighterController) -> Array[FighterController]:
	var enemies := _living_enemies(me)
	if enemies.size() <= 1:
		return enemies
	var origin := me.global_position
	# 按围绕玩家的世界方位角排序（与镜头当前旋转无关），确保 4P 混战连续切换遍历所有对手不回弹。
	enemies.sort_custom(func(a: FighterController, b: FighterController) -> bool:
		var ang_a := atan2(a.global_position.x - origin.x, a.global_position.z - origin.z)
		var ang_b := atan2(b.global_position.x - origin.x, b.global_position.z - origin.z)
		if not is_equal_approx(ang_a, ang_b):
			return ang_a < ang_b
		return a.fighter_slot < b.fighter_slot)
	return enemies

func find_camera_target(me: FighterController, max_angle_deg: float = SOFT_LOCK_CONE_DEG, max_dist: float = SOFT_LOCK_MAX_DIST, exclude: FighterController = null, sticky_target: FighterController = null) -> FighterController:
	if not _live(me) or not me.global_position.is_finite():
		return null
	var enemies := _living_enemies(me)
	if enemies.is_empty():
		return null
	var cam_pos := me.global_position + Vector3(sin(_camera_yaw) * 8.0, 4.0, cos(_camera_yaw) * 8.0)
	var cam_fwd := Vector3(-sin(_camera_yaw), 0.0, -cos(_camera_yaw)).normalized()
	var use_camera := _live(camera) and camera.is_inside_tree() and camera.global_transform.is_finite()
	if use_camera:
		cam_pos = camera.global_position
		var raw_fwd := -camera.global_transform.basis.z
		if raw_fwd.is_finite() and raw_fwd.length_squared() > 0.0001:
			cam_fwd = raw_fwd.normalized()
	var world := get_world_3d()
	var my_chest := me.global_position + Vector3.UP * 1.15
	var best: FighterController = null
	var best_score := INF
	for cand in enemies:
		if cand == exclude:
			continue
		var player_dist := me.global_position.distance_to(cand.global_position)
		if not is_finite(player_dist) or player_dist > max_dist:
			continue
		var chest := cand.global_position + Vector3.UP * 1.10
		if use_camera and max_angle_deg <= 89.0 and camera.is_position_behind(chest):
			continue
		var to_cand := chest - cam_pos
		if to_cand.length_squared() < 0.0001:
			continue
		var ang_deg := rad_to_deg(acos(clampf(cam_fwd.dot(to_cand.normalized()), -1.0, 1.0)))
		if ang_deg > max_angle_deg:
			continue
		var score := ang_deg * 1.65 + player_dist * 0.20
		if cand == sticky_target:
			score -= 5.0
		if world != null and world.direct_space_state != null:
			var excl: Array[RID] = [me.get_rid(), cand.get_rid()]
			if Sight.has_melee_los(world, my_chest, chest, excl):
				score -= 6.0
		if score < best_score:
			best_score = score
			best = cand
	return best

func get_soft_lock_target(fighter: FighterController = null) -> FighterController:
	var me := fighter if _live(fighter) else get_local_fighter()
	if not _live(me) or me != get_local_fighter():
		return null
	var sticky := soft_lock_target if (_live(soft_lock_target) and not soft_lock_target.is_dead and soft_lock_target.hp > 0.0) else null
	soft_lock_target = find_camera_target(me, SOFT_LOCK_CONE_DEG, SOFT_LOCK_MAX_DIST, null, sticky)
	return soft_lock_target

func get_camera_aim_direction(_from_pos: Vector3 = Vector3.ZERO) -> Vector3:
	var flat_fwd := Vector3(-sin(_camera_yaw), 0.0, -cos(_camera_yaw))
	if _live(camera) and camera.is_inside_tree() and camera.global_transform.is_finite():
		var cf := -camera.global_transform.basis.z
		cf.y = 0.0
		if cf.length_squared() > 0.0001:
			flat_fwd = cf.normalized()
	if flat_fwd.length_squared() < 0.0001:
		flat_fwd = Vector3.FORWARD
	else:
		flat_fwd = flat_fwd.normalized()
	# 中性俯角 (-0.22) 对应水平平射，向上抬视角可瞄准屋顶/空中目标，避免平射时子弹扎地。
	var rel_pitch := clampf(cam_user_pitch + 0.22, -0.35, 0.55)
	var dir := (flat_fwd * cos(rel_pitch) + Vector3.UP * sin(rel_pitch)).normalized()
	return dir if dir.is_finite() and dir.length_squared() > 0.0001 else Vector3.FORWARD

func _fighter_short_name(f: FighterController) -> String:
	if not _live(f):
		return ""
	var info: Dictionary = GameState.get_char(f.char_id)
	return str(info.get("short", info.get("name", f.char_id)))

func _notify_target_switched(target: FighterController) -> void:
	if not _live(target):
		return
	spawn_shockwave(target.global_position + Vector3.UP * 0.08, Color(1.0, 0.78, 0.22), 2.4, 0.26)
	if is_instance_valid(AudioManager):
		AudioManager.play("ui_click", -3.0)

func cycle_local_target(step: int = 1) -> bool:
	var me := get_local_fighter()
	if not _live(me):
		return false
	var enemies := _sorted_living_enemies(me)
	if enemies.is_empty():
		return false
	var prev_opp := me.opponent
	var next_target: FighterController = enemies[0]
	if enemies.size() >= 2:
		var cur_idx := enemies.find(me.opponent)
		if cur_idx < 0:
			var cam_foe := find_camera_target(me, 65.0, 100.0)
			next_target = cam_foe if cam_foe != null else enemies[0]
		else:
			var delta_idx := 1 if step >= 0 else -1
			next_target = enemies[posmod(cur_idx + delta_idx, enemies.size())]
	me.opponent = next_target
	cam_user_yaw = 0.0
	_cam_mouse_idle_time = 0.0
	soft_lock_target = null
	me.set_lock_on(true, prev_opp == next_target)
	if next_target != prev_opp:
		_notify_target_switched(next_target)
	return true

func handle_local_lock_toggle(me: FighterController) -> void:
	if not _live(me):
		return
	if me.lock_on:
		_last_unlock_ms = Time.get_ticks_msec()
		_last_unlocked_target = me.opponent
		me.set_lock_on(false, true)
		soft_lock_target = find_camera_target(me, SOFT_LOCK_CONE_DEG, SOFT_LOCK_MAX_DIST)
		return
	var now_ms := Time.get_ticks_msec()
	var quick_double_tap := (now_ms - _last_unlock_ms) <= DOUBLE_TAB_SWITCH_MSEC
	var enemies := _sorted_living_enemies(me)
	var picked: FighterController = null
	if enemies.size() >= 2:
		var cam_foe := find_camera_target(me, 48.0, 95.0)
		if quick_double_tap and (cam_foe == null or cam_foe == _last_unlocked_target):
			var base_idx := enemies.find(_last_unlocked_target)
			if base_idx < 0:
				base_idx = enemies.find(me.opponent)
			picked = enemies[(base_idx + 1) % enemies.size()] if base_idx >= 0 else enemies[0]
		elif cam_foe != null:
			picked = cam_foe
		else:
			picked = find_camera_target(me, 179.0, 140.0)
			if picked == null:
				picked = _pick_initial_enemy(me)
	elif enemies.size() == 1:
		picked = enemies[0]
	var prev_opp := me.opponent
	if picked != null:
		me.opponent = picked
	cam_user_yaw = 0.0
	_cam_mouse_idle_time = 0.0
	soft_lock_target = null
	me.set_lock_on(true, true)
	if picked != null and picked != prev_opp and enemies.size() >= 2:
		_notify_target_switched(picked)

func _on_stage_prop_broken(prop: Node3D, pos: Vector3, kind: String, _drop: String) -> void:
	if not _arena_live() or not _live(prop):
		return
	var is_core := (kind == "cooling_core")
	spawn_shockwave(pos + Vector3(0, 0.3, 0), Color(1.0, 0.44, 0.22) if is_core else Color(0.32, 0.88, 1.0), 8.5 if is_core else 5.2)
	spawn_fx_burst(pos + Vector3(0, 1.2, 0), Color(1.0, 0.56, 0.24) if is_core else Color(0.42, 0.90, 1.0), 20, 0.45, 0.55)
	if is_core:
		add_screen_shake(0.42)
		for f in get_fighters():
			if f == null or not is_instance_valid(f) or f.is_dead:
				continue
			if f.global_position.distance_to(pos) <= 7.2 and f.invuln_timer <= 0.0:
				var away: Vector3 = (f.global_position - pos)
				away.y = 0.0
				away = away.normalized() if away.length_squared() > 0.01 else Vector3.RIGHT
				f.apply_overload(1.4)
				f.take_hit(65.0, away * 12.0 + Vector3(0, 4.5, 0), true, null, 0.0)

func _on_fighter_hp_changed_direction(hp: float, max_hp: float, victim: FighterController) -> void:
	if not _arena_live() or not _live(victim):
		return
	var id := victim.get_instance_id()
	var prev_hp := float(_hp_watch_prev.get(id, maxf(hp, max_hp)))
	_hp_watch_prev[id] = hp
	if hp >= prev_hp - 0.001:
		return
	var me := get_local_fighter()
	if victim != me and not victim.is_local_player:
		return
	if not _live(hud) or not hud.has_method("show_hit_direction"):
		return
	var info := _resolve_hit_direction_source(victim)
	if bool(info.get("found", false)):
		hud.call("show_hit_direction", info["pos"] as Vector3, bool(info.get("heavy", false)))

func _resolve_hit_direction_source(victim: FighterController) -> Dictionary:
	var vpos := victim.global_position
	var vcenter := vpos + Vector3(0, 0.95, 0)
	# 1. 优先匹配刚命中本地玩家的敌方弹道（queue_free 为帧末延迟销毁，hp_changed 触发时仍在树内）。
	var best_proj: Projectile = null
	var best_proj_d2 := INF
	for child in get_children():
		if not (child is Projectile) or child.is_queued_for_deletion():
			continue
		var p := child as Projectile
		if p.owner_fighter == victim:
			continue
		if _live(p.owner_fighter) and p.owner_fighter is FighterController and GameState.are_allies(victim.team_id, (p.owner_fighter as FighterController).team_id, GameState.match_format):
			continue
		var hit_r := maxf(p.radius, 0.6) + 2.4
		var d2 := p.global_position.distance_squared_to(vcenter)
		if d2 <= hit_r * hit_r and d2 < best_proj_d2:
			best_proj = p
			best_proj_d2 = d2
	if best_proj != null:
		var src_pos := Vector3.ZERO
		if _live(best_proj.owner_fighter) and best_proj.owner_fighter is Node3D and best_proj.owner_fighter != victim:
			src_pos = (best_proj.owner_fighter as Node3D).global_position
		else:
			var back_dir := Vector3(best_proj.direction.x, 0.0, best_proj.direction.z)
			src_pos = best_proj.global_position if back_dir.length_squared() < 0.01 else vpos - back_dir.normalized() * 10.0
		var proj_heavy := best_proj.proj_type in ["giant_whale", "fengjin", "gemini_super_star"]
		return {"found": true, "pos": src_pos, "heavy": proj_heavy}

	# 2. 近战/近身技能：选取附近最可能的敌方攻击者。
	var best_foe: FighterController = null
	var best_score := INF
	for f in fighters:
		if not _live(f) or f == victim or f.is_dead or f.hp <= 0.0:
			continue
		if GameState.are_allies(victim.team_id, f.team_id, GameState.match_format):
			continue
		var dist := f.global_position.distance_to(vpos)
		if dist > 8.5:
			continue
		var score := dist - (2.5 if f.state_name in ["attack", "cast"] else 0.0)
		if score < best_score:
			best_score = score
			best_foe = f
	if best_foe != null:
		return {"found": true, "pos": best_foe.global_position, "heavy": best_foe.attack_step >= 3}

	# 3. 领域持续伤害/扣血：来源为敌方阵主。
	if domain_overlay != null and is_instance_valid(domain_overlay) and domain_overlay.is_active \
			and domain_overlay.owner_fighter != null and is_instance_valid(domain_overlay.owner_fighter) \
			and domain_overlay.owner_fighter is Node3D and domain_overlay.owner_fighter != victim \
			and is_enemy_affected_by_domain(domain_overlay.owner_fighter, victim):
		return {"found": true, "pos": (domain_overlay.owner_fighter as Node3D).global_position, "heavy": false}
	return {"found": false}

func get_local_fighter() -> FighterController:
	for f in fighters:
		if _live(f) and f.is_local_player:
			return f
	return p1 if _live(p1) else null

func get_fighters() -> Array:
	var out: Array = []
	for f in fighters:
		if _live(f):
			out.append(f)
	return out

func is_match_running() -> bool:
	return _arena_live() and match_state == "fighting"

func get_cam_basis() -> Basis:
	return camera.global_transform.basis if _live(camera) else Basis.IDENTITY

func _toggle_in_match_settings() -> void:
	if not _arena_live() or not _live(settings_panel) or not _live(hud):
		return
	if settings_panel.visible:
		settings_panel.close_panel()
		return
	if match_state == "ko" or hud.result_panel.visible or KeybindManager.is_rebind_open:
		return
	if hud.help_card_visible():
		hud.toggle_help_card()
	var lan_live := NetworkManager.is_lan_active()
	settings_panel.set_in_match_mode(true, lan_live)
	_mouse_before_settings = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_clear_local_virtual_move()
	if hud != null and hud.has_method("set_modal_blocked"):
		hud.set_modal_blocked(true)
	if not lan_live:
		get_tree().paused = true
	settings_panel.open_panel()

## 战斗内镜头设置（F4 / HUD 左下角按钮）：与键位面板一致不暂停战斗，
## 打开即释放鼠标指针并屏蔽触控层，关闭后由 _sync_mouse_capture 按上下文恢复捕获。
func _toggle_camera_settings() -> void:
	if not _arena_live() or not _live(hud) or not _live(hud.camera_settings_panel):
		return
	var panel := hud.camera_settings_panel
	if panel.visible:
		panel.close_panel()
		return
	if match_state in ["ko", "over"] or hud.result_panel.visible or KeybindManager.is_rebind_open:
		return
	if _live(settings_panel) and settings_panel.visible:
		settings_panel.close_panel()
	if hud.help_card_visible():
		hud.toggle_help_card()
	_clear_local_virtual_move()
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	panel.open_panel()

func _camera_height_offset() -> float:
	match GameState.camera_height_level:
		0:
			return -0.85
		2:
			return 1.25
		_:
			return 0.0

func _camera_distance_factor() -> float:
	match GameState.camera_distance_level:
		0:
			return 0.82
		2:
			return 1.26
		_:
			return 1.0

## 第一人称隐藏本地头模防挡镜头；切回第三人称 / 越肩、观战、KO / 胜利环绕或退场时务必恢复可见。
func _sync_first_person_model(me: FighterController, hide: bool) -> void:
	if hide and _live(me) and is_instance_valid(me.model_root):
		if _fp_hidden_fighter != null and _fp_hidden_fighter != me:
			if is_instance_valid(_fp_hidden_fighter) and is_instance_valid(_fp_hidden_fighter.model_root):
				_fp_hidden_fighter.model_root.visible = true
		me.model_root.visible = false
		_fp_hidden_fighter = me
	elif _fp_hidden_fighter != null:
		if is_instance_valid(_fp_hidden_fighter) and is_instance_valid(_fp_hidden_fighter.model_root):
			_fp_hidden_fighter.model_root.visible = true
		_fp_hidden_fighter = null

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_window_focused = false
		_mouse_capture_armed = false
		_release_mouse_capture()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_window_focused = true

func _can_capture_mouse_context() -> bool:
	if not _arena_live() or DisplayServer.get_name() == "headless":
		return false
	if OS.has_feature("mobile") or GameState.is_touch_controls_active():
		return false
	if get_tree() == null or get_tree().current_scene != self:
		return false
	if match_state != "fighting" or not _window_focused:
		return false
	if _touch_settings_or_keybind_open():
		return false
	if _live(hud):
		if hud.has_method("help_card_visible") and bool(hud.call("help_card_visible")):
			return false
		if hud.result_panel != null and hud.result_panel.visible:
			return false
	if _live(domain_cutin) and domain_cutin.is_playing_cutin():
		return false
	return true

func _release_mouse_capture() -> void:
	if DisplayServer.get_name() != "headless" and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _sync_mouse_capture() -> void:
	if DisplayServer.get_name() == "headless" or not _arena_live():
		return
	if get_tree() == null or get_tree().current_scene != self:
		return
	if _mouse_capture_armed and _can_capture_mouse_context() and not Input.is_key_pressed(KEY_ALT):
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func apply_mouse_camera_delta(rel: Vector2) -> void:
	if not rel.is_finite() or _touch_settings_or_keybind_open():
		return
	var me := get_local_fighter()
	var locked_active := _live(me) and me.is_soft_locked() and not _can_spectate_local(me)
	_cam_mouse_idle_time = 0.0
	var sens := GameState.camera_sensitivity
	var pitch_input := rel.y * (-1.0 if GameState.camera_invert_y else 1.0)
	if locked_active:
		cam_user_yaw = clampf(cam_user_yaw - rel.x * MOUSE_YAW_SENS * sens, -LOCK_CAM_YAW_LIMIT, LOCK_CAM_YAW_LIMIT)
		cam_user_pitch = clampf(cam_user_pitch - pitch_input * MOUSE_PITCH_SENS * sens, -0.48, 0.30)
	else:
		cam_user_yaw = wrapf(cam_user_yaw - rel.x * MOUSE_YAW_SENS * sens, -PI, PI)
		cam_user_pitch = clampf(cam_user_pitch - pitch_input * MOUSE_PITCH_SENS * sens, -0.55, 0.36)

func _on_settings_closed() -> void:
	if not _arena_live():
		return
	if _live(hud) and hud.has_method("set_modal_blocked"):
		hud.set_modal_blocked(false)
	if not NetworkManager.is_lan_active():
		get_tree().paused = false
	if _can_capture_mouse_context():
		_mouse_capture_armed = true
		_sync_mouse_capture()
	else:
		Input.mouse_mode = _mouse_before_settings

func _touch_settings_or_keybind_open() -> bool:
	if KeybindManager.is_rebind_open:
		return true
	if settings_panel != null and is_instance_valid(settings_panel) and settings_panel.visible:
		return true
	if hud != null and is_instance_valid(hud):
		var kb_panel: Variant = hud.get("keybind_panel")
		if _live(kb_panel) and kb_panel.visible:
			return true
		var cam_panel: Variant = hud.get("camera_settings_panel")
		if _live(cam_panel) and cam_panel.visible:
			return true
	return false

func _touch_move_blocked() -> bool:
	if match_state != "fighting" or _touch_settings_or_keybind_open():
		return true
	if hud != null and is_instance_valid(hud):
		if hud.has_method("help_card_visible") and bool(hud.call("help_card_visible")):
			return true
		var result_panel_v: Variant = hud.get("result_panel")
		if result_panel_v is Control and (result_panel_v as Control).visible:
			return true
	return false

func _clear_local_virtual_move() -> void:
	var me := get_local_fighter()
	if me != null and is_instance_valid(me) and me.has_method("set_virtual_move"):
		me.set_virtual_move(Vector2.ZERO)

func _on_touch_move_changed(vec: Vector2) -> void:
	var me := get_local_fighter()
	if me == null or not is_instance_valid(me) or not me.has_method("set_virtual_move"):
		return
	me.set_virtual_move(Vector2.ZERO if _touch_move_blocked() else vec)

func _on_touch_action_triggered(action: String) -> void:
	if action == "camera_recenter":
		cam_user_yaw = 0.0
		cam_user_pitch = 0.0
		if is_instance_valid(AudioManager):
			AudioManager.play("ui_click", -10.0)
		return
	if action == "cycle_target":
		if not _cycle_spectate_target():
			cycle_local_target()
		return
	if match_state != "fighting":
		return
	var me := get_local_fighter()
	if me != null and is_instance_valid(me) and me.has_method("trigger_virtual_action"):
		me.trigger_virtual_action(action)

func _on_touch_camera_dragged(delta: Vector2) -> void:
	if not delta.is_finite() or _touch_settings_or_keybind_open():
		return
	var me := get_local_fighter()
	var locked_active := _live(me) and me.is_soft_locked() and not _can_spectate_local(me)
	_cam_mouse_idle_time = 0.0
	var sens := GameState.camera_sensitivity
	var pitch_input := delta.y * (-1.0 if GameState.camera_invert_y else 1.0)
	if locked_active:
		cam_user_yaw = clampf(cam_user_yaw - delta.x * 0.0065 * sens, -LOCK_CAM_YAW_LIMIT, LOCK_CAM_YAW_LIMIT)
		cam_user_pitch = clampf(cam_user_pitch - pitch_input * 0.0045 * sens, -0.48, 0.30)
	else:
		cam_user_yaw = wrapf(cam_user_yaw - delta.x * 0.0065 * sens, -PI, PI)
		cam_user_pitch = clampf(cam_user_pitch - pitch_input * 0.0045 * sens, -0.55, 0.36)

func _on_glow_changed(enabled: bool) -> void:
	if not _arena_live() or not _live(arena_builder):
		return
	var world_env := arena_builder.world_env
	if _live(world_env) and world_env.environment:
		world_env.environment.glow_enabled = enabled

func _unhandled_input(event: InputEvent) -> void:
	if not _arena_live() or not _live(hud) or not _live(settings_panel) or match_state == "ko":
		return
	if GameState.mode == GameState.GameMode.TRAINING and event is InputEventKey and event.pressed and not event.echo:
		if not KeybindManager.is_rebind_open and not settings_panel.visible and not hud.help_card_visible():
			if event.keycode == KEY_F3 or event.physical_keycode == KEY_F3:
				get_viewport().set_input_as_handled()
				hud.cycle_training_spot()
				return
			if event.keycode == KEY_F2 or event.physical_keycode == KEY_F2 or event.keycode == KEY_BACKSPACE:
				get_viewport().set_input_as_handled()
				_reset_training()
				return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			if _live(hud.camera_settings_panel) and hud.camera_settings_panel.visible:
				hud.camera_settings_panel.close_panel()
			elif _live(hud.keybind_panel) and hud.keybind_panel.visible:
				hud.keybind_panel.close_panel()
			elif hud.help_card_visible():
				hud.toggle_help_card()
			elif hud.result_panel.visible:
				_return_to_menu()
			else:
				_toggle_in_match_settings()
			return
		if event.keycode == KEY_F1 or event.physical_keycode == KEY_F1:
			if not settings_panel.visible and hud.has_method("toggle_help_card"):
				hud.toggle_help_card()
				get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_F4 or event.physical_keycode == KEY_F4:
			get_viewport().set_input_as_handled()
			_toggle_camera_settings()
			return
	if KeybindManager.is_rebind_open or settings_panel.visible:
		return
	if event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_M or event.physical_keycode == KEY_M):
		if AudioManager.has_method("toggle_mute_all"):
			var muted: bool = AudioManager.toggle_mute_all()
			if hud != null and hud.has_method("push_event"):
				hud.push_event("已静音全部音频 [M]" if muted else "已恢复音频 [M]", Color("#f5b942") if muted else Color("#2ed5a8"))
			get_viewport().set_input_as_handled()
			return
	if event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and match_state == "fighting":
			var now_w := Time.get_ticks_msec()
			if now_w - _last_wheel_switch_ms >= WHEEL_SWITCH_DEBOUNCE_MSEC:
				_last_wheel_switch_ms = now_w
				if not _cycle_spectate_target():
					cycle_local_target(-1 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1)
			get_viewport().set_input_as_handled()
			return
		if mb.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE] and not Input.is_key_pressed(KEY_ALT):
			if _can_capture_mouse_context() and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
				_mouse_capture_armed = true
				_sync_mouse_capture()
	if event is InputEventMouseMotion and event.relative.is_finite():
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			apply_mouse_camera_delta(event.relative)
	if event is InputEventKey and event.pressed and not event.echo:
		var kc: Key = event.keycode
		var pkc: Key = event.physical_keycode
		var is_cycle_key: bool = kc in [KEY_G, KEY_KP_ADD] or pkc in [KEY_G, KEY_KP_ADD]
		var is_tab_key: bool = kc == KEY_TAB or pkc == KEY_TAB
		if is_cycle_key or (is_tab_key and _can_spectate_local(get_local_fighter())):
			if _cycle_spectate_target():
				get_viewport().set_input_as_handled()
			elif is_cycle_key:
				cycle_local_target(1)

func _set_cutin_dim(playing: bool) -> void:
	if playing:
		_clear_local_virtual_move()
	if playing == _last_cutin_dim:
		return
	_last_cutin_dim = playing
	if hud != null and hud.has_method("set_cutin_dim"):
		hud.call("set_cutin_dim", playing)

func _is_low_perf() -> bool:
	return is_instance_valid(settings_panel) and settings_panel.perf_mode_enabled

func _sync_stage_fireflies() -> void:
	if not _arena_live() or not _live(arena_builder):
		return
	var stage_id := arena_builder.current_stage_id
	var has_fireflies: bool = stage_id in [CombatIds.STAGE_BAMBOO_VALLEY, CombatIds.STAGE_STAR_TEMPLE]
	var target: String = stage_id if has_fireflies and not _is_low_perf() else ""
	if target == _firefly_stage:
		return
	_firefly_stage = target
	if is_instance_valid(_stage_fireflies):
		_stage_fireflies.hide()
		_stage_fireflies.queue_free()
		_stage_fireflies = null
	if not target.is_empty():
		_stage_fireflies = VfxLib.spawn_stage_fireflies(self, Vector3(0, 1.6, 0), 1.6, false)

func _process(delta: float) -> void:
	if not _arena_live() or not _live(hud) or not _live(arena_builder):
		return
	_sync_stage_fireflies()
	_update_spectator_state()
	_update_fov()
	var playing_cutin := _live(domain_cutin) and domain_cutin.is_playing_cutin()
	_set_cutin_dim(match_state == "fighting" and playing_cutin)
	if _touch_move_blocked() or playing_cutin:
		_clear_local_virtual_move()
	if NetworkManager.is_hosting or NetworkManager.is_client_connected:
		var now := Time.get_ticks_msec()
		if now >= _next_lan_badge_ms:
			_next_lan_badge_ms = now + 500
			if hud != null and hud.has_method("set_lan_status_badge"):
				hud.call("set_lan_status_badge", NetworkManager.get_status_badge_text())
	# 战术雷达小地图：50ms（0.05s）节流同步；has_method + call 保护，兼容 HUD 并行接口。
	var now_ms := Time.get_ticks_msec()
	if now_ms >= _next_minimap_ms:
		_next_minimap_ms = now_ms + 50
		if hud != null and hud.has_method("update_minimap"):
			var arena_r := get_arena_radius()
			var has_domain := domain_overlay != null and is_instance_valid(domain_overlay)
			var dom_col := Color(0.35, 0.88, 1.0)
			if has_domain:
				var dom_cid := domain_overlay.active_char_id
				if dom_cid == "" and domain_overlay.owner_fighter != null and is_instance_valid(domain_overlay.owner_fighter):
					dom_cid = str(domain_overlay.owner_fighter.get("char_id"))
				if dom_cid != "":
					dom_col = GameState.get_domain(dom_cid).get("primary", dom_col)
			var domain_info := {
				"active": has_domain and domain_overlay.is_active,
				"center": get_active_domain_center(),
				"radius": float(domain_overlay.active_radius) if has_domain else GameState.DOMAIN_RADIUS_OPEN,
				"closed": bool(domain_overlay.is_closed_barrier) if has_domain else true,
				"color": dom_col,
			}
			hud.call("update_minimap", arena_r, fighters, get_local_fighter(), domain_info, get_tree().get_nodes_in_group("pickup"))
	if match_state == "ko":
		_tick_ko()
		if match_state == "over":
			return
	elif match_state == "over":
		if _live(_winner) and _live(camera):
			_orbit_winner(delta)
		_update_fx(delta)
		return
	elif hitstop_timer > 0.0 and _allows_global_slowmo():
		hitstop_timer = maxf(0.0, hitstop_timer - delta / maxf(Engine.time_scale, 0.0001))
		Engine.time_scale = 0.08 if hitstop_timer > 0.0 else 1.0

	if match_state == "intro":
		intro_timer -= delta
		if intro_timer <= 0.0:
			match_state = "fighting"
			_mouse_capture_armed = true
			for f in fighters:
				if _live(f):
					f.set_physics_process(true)
			if GameState.mode != GameState.GameMode.TRAINING or match_time == 0.0:
				AudioManager.play_round_start()
				hud.show_banner("FIGHT!", Color(1.0, 0.86, 0.25), 0.9)
	elif match_state == "fighting":
		match_time += delta
		hud.update_timer(match_time)
	_sync_mouse_capture()

	# 目标倒地后自动切换锁定下一个存活敌人（优先镜头内目标）
	var me_cur := get_local_fighter()
	if me_cur != null and match_state == "fighting" and (not _live(me_cur.opponent) or me_cur.opponent.is_dead or me_cur.opponent.hp <= 0.0):
		var cam_next := find_camera_target(me_cur, 75.0, 120.0)
		me_cur.opponent = cam_next if cam_next != null else _pick_initial_enemy(me_cur)

	_update_camera(delta)
	_update_fx(delta)
	if match_state == "fighting":
		_update_rain(delta)
		_update_domain_gameplay(delta)
	if match_state == "ko":
		return

	# 全屏氛围状态暗角反馈（克制不糊眼，保证阵法线条锐利可读）
	# 清理已离场/失效或过载计时结束的追踪项，避免字典残留。
	for tracked_id in _domain_overload_ids.keys():
		var tracked_obj := instance_from_id(int(tracked_id))
		if not is_instance_id_valid(int(tracked_id)) or not (tracked_obj is FighterController) or (tracked_obj as FighterController).overload_timer <= 0.0:
			_domain_overload_ids.erase(tracked_id)
	if hud and hud.has_method("set_screen_fx"):
		var me := get_local_fighter()
		if me != null and is_instance_valid(me):
			if me.silence_timer > 0.0:
				hud.set_screen_fx("ban", clampf(me.silence_timer * 0.45, 0.20, 0.72))
			elif me.overload_timer > 0.0:
				hud.set_screen_fx("overload", 0.55)
			elif me.domain_debuff_id == CombatIds.CHAR_WHALE and is_position_in_domain(me.global_position):
				hud.set_screen_fx("billing", 0.65)
			elif me.domain_debuff_id == CombatIds.CHAR_CLAUDE and is_position_in_domain(me.global_position):
				hud.set_screen_fx("audit", 0.65)
			else:
				hud.set_screen_fx("none", 0.0)

	if GameState.mode == GameState.GameMode.TRAINING:
		_tick_training(delta)

func _physics_process(_delta: float) -> void:
	if not _arena_live() or match_state != "fighting":
		return
	if is_domain_active() and not domain_overlay.clash_active:
		_enforce_closed_domain_barrier()
	if GameState.mode == GameState.GameMode.TRAINING and _live(hud) and _live(p1) and _live(p2):
		hud.push_training_frame(p1.get_training_frame_state(), p2.get_training_frame_state())

func _setup_training() -> void:
	if hud.has_method("set_training_visible"):
		hud.set_training_visible(true)
	if hud.has_signal("training_toggle_changed"):
		hud.connect("training_toggle_changed", _training_option)
	if hud.has_signal("training_reset_pos_requested"):
		hud.connect("training_reset_pos_requested", _reset_training)
	# HUD 的按钮初始状态需要与跨场景保留的训练选项一致。
	if hud.get("_lab") != null:
		hud._dummy_mode = GameState.training_dummy_mode
		for button in hud._lab.find_children("*", "Button", true, false):
			if button.text == "无限蓝/大招":
				button.set_pressed_no_signal(GameState.training_infinite_mp)
			elif button.text == "零CD":
				button.set_pressed_no_signal(GameState.training_zero_cd)
			elif button.text.begins_with("木桩"):
				button.text = "木桩: " + HUD.DUMMY_NAMES[hud._dummy_mode]
	_dummy_hp = p2.hp
	p2.hp_changed.connect(_track_dummy_hp)

func _training_option(key: String, value: Variant) -> void:
	match key:
		"infinite_mp_ult":
			GameState.training_infinite_mp = bool(value)
		"zero_cd":
			GameState.training_zero_cd = bool(value)
		"spot":
			if match_state in ["intro", "fighting"]:
				_training_spot = clampi(int(value), 0, HUD.TRAINING_SPOTS.size() - 1)
				hud.set_training_spot(_training_spot)
				_reset_training()
		"dummy_mode":
			GameState.training_dummy_mode = clampi(int(value), 0, 2)

func _track_dummy_hp(hp: float, maximum: float) -> void:
	var damage := _dummy_hp - hp
	_dummy_hp = hp
	if damage <= 0.0 or match_state in ["ko", "over"]:
		return
	_combo_idle = 0.0
	_current_combo_dmg += damage
	_max_combo_dmg = maxf(_max_combo_dmg, _current_combo_dmg)
	# 在 FighterController 检查致死伤害之前补血，避免单次爆发结束训练。
	if hp < maximum * 0.2:
		p2.hp = maximum
		p2.hp_changed.emit(maximum, maximum)

func _tick_training(delta: float) -> void:
	# FighterController 每个物理帧执行无限资源和零 CD，FighterAI 读取木桩模式。
	if _current_combo_dmg > 0.0:
		_combo_age += delta
		_combo_idle += delta
		if _combo_idle >= 2.2:
			_current_combo_dmg = 0.0
			_combo_age = 0.0
	if hud.has_method("update_training_stats"):
		hud.update_training_stats(_current_combo_dmg / maxf(1.0, _combo_age), _current_combo_dmg, _max_combo_dmg)

func _apply_training_spot(spawns: Array[Vector3]) -> void:
	if spawns.size() < 2 or arena_builder == null or not is_instance_valid(arena_builder):
		return
	var arena_r := get_arena_radius()
	if _training_spot == 2:
		for platform in arena_builder.stage_info.get("platforms", []):
			var box: Vector3 = platform["size"]
			var center: Vector3 = platform["pos"]
			if box.x < 7.0 or box.z < 3.0 or center.y + box.y * 0.5 <= 0.5:
				continue
			# 靠近台沿，给台心的风垫留出空间；超大场台体放大后仍需避开台顶晶石与风垫。
			var edge := center + Vector3(0, box.y * 0.5 + 0.15, 1.2 - box.z * 0.5)
			var half_span := minf(3.0, box.x * 0.25)
			var mid_top := Vector3(center.x, edge.y, center.z)
			var p0 := edge + Vector3.LEFT * 2.5
			var p1 := edge + Vector3.RIGHT * 2.5
			if _is_training_point_clear(p0, arena_r) and _is_training_point_clear(p1, arena_r):
				spawns[0] = p0
				spawns[1] = p1
				return
			p0 = mid_top + Vector3.LEFT * half_span
			p1 = mid_top + Vector3.RIGHT * half_span
			if _is_training_point_clear(p0, arena_r) and _is_training_point_clear(p1, arena_r):
				spawns[0] = p0
				spawns[1] = p1
				return
		_apply_training_midfield(spawns, arena_r)
		return
	if _training_spot == 1:
		# 边墙直接跟随实际场地半径 arena_r 贴外墙：木桩背靠外墙（距墙 1.2m），玩家在其靠场内 2.5m 处。
		# 内缩同时避开外墙碰撞内表面（约 arena_r + 0.2）与坐标限位（arena_r - 0.85），并校验不压平台/晶柱/风垫。
		var dum_r := maxf(2.0, arena_r - 1.2)
		var pl_r := maxf(1.0, dum_r - 2.5)
		for step in range(16):
			var ang := -PI * 0.5 + float(step) * (TAU / 16.0)
			var outward := Vector3(cos(ang), 0.0, sin(ang))
			var p0 := outward * pl_r + Vector3.UP * 0.15
			var p1 := outward * dum_r + Vector3.UP * 0.15
			if _is_training_point_clear(p0, arena_r) and _is_training_point_clear(p1, arena_r):
				spawns[0] = p0
				spawns[1] = p1
				return
	_apply_training_midfield(spawns, arena_r)

func _apply_training_midfield(spawns: Array[Vector3], arena_r: float) -> void:
	# 超大场 spawns 已被 ArenaBuilder 按 k 平面外扩：先还原标准场中场间距，避开超大场中心放大台体后再搜索安全点。
	var base_r := maxf(1.0, float(arena_builder.stage_info.get("arena_radius", arena_r)))
	var k := maxf(0.05, arena_r / base_r)
	var s0 := Vector3(spawns[0].x / k, spawns[0].y, spawns[0].z / k)
	var s1 := Vector3(spawns[1].x / k, spawns[1].y, spawns[1].z / k)
	if _is_training_point_clear(s0, arena_r) and _is_training_point_clear(s1, arena_r):
		spawns[0] = s0
		spawns[1] = s1
		return
	var dir0 := Vector3(s0.x, 0.0, s0.z)
	dir0 = dir0.normalized() if dir0.length_squared() > 0.01 else Vector3.RIGHT
	for step in range(16):
		var dir := dir0.rotated(Vector3.UP, float(step) * (PI / 8.0))
		for half_d in [7.5, 9.5, 11.5, 13.5, 15.5]:
			var p0 := dir * float(half_d) + Vector3.UP * 0.15
			var p1 := -dir * float(half_d) + Vector3.UP * 0.15
			if _is_training_point_clear(p0, arena_r) and _is_training_point_clear(p1, arena_r):
				spawns[0] = p0
				spawns[1] = p1
				return

func _is_training_point_clear(p: Vector3, arena_r: float) -> bool:
	# 胶囊半径 0.45m，水平额外留 0.6m 余量；场界点保持在坐标限位与外墙碰撞面内侧。
	if Vector2(p.x, p.z).length() > maxf(1.0, arena_r - 1.1):
		return false
	var clearance := 0.6
	for platform in arena_builder.stage_info.get("platforms", []):
		var center: Vector3 = platform["pos"]
		var box: Vector3 = platform["size"]
		var top := center.y + box.y * 0.5
		var bottom := center.y - box.y * 0.5
		if p.y >= top - 0.05 or p.y + 1.9 <= bottom:
			continue
		var dx := maxf(0.0, absf(p.x - center.x) - box.x * 0.5)
		var dz := maxf(0.0, absf(p.z - center.z) - box.z * 0.5)
		if dx * dx + dz * dz < clearance * clearance:
			return false
	for d in arena_builder.stage_info.get("destructibles", []):
		var dpos: Vector3 = d["pos"]
		var dheight := float(d.get("height", 3.5))
		if p.y + 1.8 <= dpos.y or p.y >= dpos.y + dheight + 0.2:
			continue
		var dr := float(d.get("radius", 1.0)) + clearance
		if Vector2(p.x - dpos.x, p.z - dpos.z).length_squared() < dr * dr:
			return false
	for jp in arena_builder.stage_info.get("jump_pads", []):
		var jpos: Vector3 = jp["pos"]
		if absf(p.y - jpos.y) > 1.5:
			continue
		var jr := float(jp.get("radius", 1.6)) + 0.5
		if Vector2(p.x - jpos.x, p.z - jpos.z).length_squared() < jr * jr:
			return false
	return true

func _reset_training() -> void:
	if not _arena_live() or not _live(hud) or match_state not in ["intro", "fighting"]:
		return
	_current_combo_dmg = 0.0
	_combo_age = 0.0
	_combo_idle = 0.0
	hud.clear_training_frames()
	_reset_field()
	# 跳过重置按键所在的物理帧。
	match_state = "intro"
	intro_timer = 0.05

func _add_reticle_mesh(parent: Node3D, mesh: Mesh, gold: StandardMaterial3D) -> MeshInstance3D:
	var part: MeshInstance3D = MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = gold
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(part)
	return part

func _create_lock_reticle() -> void:
	lock_reticle = Node3D.new()
	lock_reticle.hide()
	add_child(lock_reticle)
	var gold: StandardMaterial3D = StandardMaterial3D.new()
	gold.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gold.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gold.albedo_color = RETICLE_COLOR_HARD
	gold.no_depth_test = true
	gold.render_priority = 1
	_reticle_mat = gold

	# 四段圆环形成外菱形，内环的四枚刻度随环反向转动。
	var diamond: TorusMesh = TorusMesh.new()
	diamond.rings = 4
	diamond.ring_segments = 6
	diamond.inner_radius = 0.78
	diamond.outer_radius = 0.84
	_reticle_diamond = _add_reticle_mesh(lock_reticle, diamond, gold)
	_reticle_diamond.rotation.x = PI * 0.5

	var ring: TorusMesh = TorusMesh.new()
	ring.rings = 48
	ring.ring_segments = 6
	ring.inner_radius = 0.37
	ring.outer_radius = 0.41
	_reticle_ring = _add_reticle_mesh(lock_reticle, ring, gold)
	_reticle_ring.rotation.x = PI * 0.5
	var bar: BoxMesh = BoxMesh.new()
	bar.size = Vector3(0.12, 0.02, 0.055)
	for i: int in range(4):
		var tick: MeshInstance3D = _add_reticle_mesh(_reticle_ring, bar, gold)
		tick.rotation.y = i * PI * 0.5
		tick.position = tick.basis.x * 0.47

func _has_vertical_enemy(me: FighterController) -> bool:
	for foe in fighters:
		if not _live(foe) or foe == me or foe.is_dead:
			continue
		if GameState.are_allies(me.team_id, foe.team_id, GameState.match_format):
			continue
		if absf(foe.global_position.y - me.global_position.y) > 1.8:
			return true
	return false

func _clear_camera_path(pivot: Vector3, endpoint: Vector3) -> Vector3:
	if not pivot.is_finite():
		return cam_current_pos if cam_current_pos.is_finite() else Vector3.UP * 1.5
	if not endpoint.is_finite() or pivot.distance_squared_to(endpoint) < 0.000001:
		return pivot
	var world := get_world_3d()
	if world == null or world.direct_space_state == null:
		return endpoint
	# 球扫覆盖近裁剪面，斜擦墙角时不能只保护镜头中心。正撞保留原 0.45m 余量。
	var extra := CAMERA_MARGIN - CAMERA_SKIN
	var arm := endpoint - pivot
	_camera_probe.transform = Transform3D(Basis.IDENTITY, pivot)
	_camera_probe.motion = arm + arm.normalized() * extra
	var cast := world.direct_space_state.cast_motion(_camera_probe)
	if cast.size() != 2 or cast[0] >= 1.0:
		return endpoint
	return pivot.move_toward(endpoint, maxf(0.0, _camera_probe.motion.length() * cast[0] - extra))

func _camera_bounds(pos: Vector3, max_radius: float) -> Vector3:
	var flat := Vector2(pos.x, pos.z).limit_length(max_radius)
	return Vector3(flat.x, maxf(pos.y, 1.35), flat.y)

func _place_camera(pivot: Vector3, shake: Vector3, max_radius: float) -> void:
	# 插值、震屏与胜利环绕都走最终硬限位，受阻后从实际机位逐步拉回。
	var requested := _camera_bounds(cam_current_pos + shake, max_radius)
	var safe := _clear_camera_path(pivot, requested)
	if not safe.is_equal_approx(requested):
		cam_current_pos = safe
		_camera_recovery = 0.45
	camera.global_position = safe
	var target := cam_current_look + shake * 0.35
	var view := target - safe
	if not view.is_finite() or view.length_squared() < 0.000001:
		return
	# 俯视正下方时保持原来的水平朝向，避免 look_at 的前向与上轴共线。
	if Vector2(view.x, view.z).length_squared() < 0.0001:
		target = safe + Vector3.UP * view.y + Vector3.FORWARD.rotated(Vector3.UP, _camera_yaw) * 0.01
	camera.look_at(target, Vector3.UP)

# ====================== 多人对局阵亡观战 ======================
func _can_spectate_local(me: FighterController) -> bool:
	return me != null and is_instance_valid(me) and me.is_dead and fighters.size() > 2 and match_state == "fighting"

func _is_spectate_target_alive() -> bool:
	return (_live(_spectate_target) and not _spectate_target.is_dead and _spectate_target.hp > 0.0
		and _spectate_target.global_position.is_finite())

func _push_spectator_hint(txt: String) -> void:
	if txt == _spectate_hint_text:
		return
	_spectate_hint_text = txt
	if hud != null and is_instance_valid(hud) and hud.has_method("set_spectator_hint"):
		hud.call("set_spectator_hint", txt)

func _clear_spectate() -> void:
	_spectate_target = null
	_push_spectator_hint("")

func _pick_initial_spectate_target(me: FighterController) -> FighterController:
	if GameState.match_format == GameState.MatchFormat.TEAM_2V2:
		# 2v2：第一个存活队友
		for cand in fighters:
			if not _live(cand) or cand == me or cand.is_dead:
				continue
			if GameState.are_allies(me.team_id, cand.team_id, GameState.match_format):
				return cand
	# 4P：距离本地玩家最近的存活战斗者（2v2 队友也已退场时同样兜底到最近存活者）
	var best: FighterController = null
	var best_d: float = INF
	for cand in fighters:
		if not _live(cand) or cand == me or cand.is_dead:
			continue
		var d := me.global_position.distance_to(cand.global_position)
		if d < best_d:
			best_d = d
			best = cand
	return best

func _update_spectator_state() -> void:
	var me := get_local_fighter()
	if not _can_spectate_local(me):
		_clear_spectate()
		return
	if not _is_spectate_target_alive() or _spectate_target == me:
		_spectate_target = _pick_initial_spectate_target(me)
	if not _is_spectate_target_alive():
		_clear_spectate()
		return
	var info: Dictionary = GameState.get_char(_spectate_target.char_id)
	var label_name := str(info.get("short", info.get("name", _spectate_target.char_id)))
	var hp_pct := roundi(clampf(_spectate_target.hp / maxf(_spectate_target.max_hp, 1.0), 0.0, 1.0) * 100.0)
	var switch_tip := "点「切」切换视角" if GameState.is_touch_controls_active() else "[G/Tab] 切换视角"
	_push_spectator_hint("观战中：%s (%d%%) · %s" % [label_name, hp_pct, switch_tip])

func _cycle_spectate_target() -> bool:
	var me := get_local_fighter()
	if not _can_spectate_local(me):
		return false
	var alive: Array[FighterController] = []
	for cand in fighters:
		if _live(cand) and not cand.is_dead and cand != me:
			alive.append(cand)
	if alive.is_empty():
		_clear_spectate()
		return true
	var cur_idx := alive.find(_spectate_target)
	_spectate_target = alive[(cur_idx + 1) % alive.size()]
	_spectate_hint_text = ""  # 强制同帧同步最新观战目标提示
	_update_spectator_state()
	return true

func _update_camera(delta: float, initial: bool = false) -> void:
	if not _arena_live() or not _live(camera) or not _live(lock_reticle) or not is_finite(delta) or delta < 0.0:
		return
	var me := get_local_fighter()
	if not _live(me):
		_sync_first_person_model(null, false)
		lock_reticle.hide()
		return
	_update_spectator_state()
	var spectating := _can_spectate_local(me) and _is_spectate_target_alive() and _spectate_target != me
	var finishing := match_state == "ko" and _live(_winner) and _live(_ko_loser)
	var anchor := _spectate_target if spectating else me
	# 多人局最后一击不一定发生在本地玩家身边。
	if finishing and anchor != _winner:
		anchor = _ko_loser
	var origin := anchor.global_position
	if not origin.is_finite():
		_sync_first_person_model(null, false)
		lock_reticle.hide()
		return
	var foe := anchor.opponent
	if finishing:
		foe = _ko_loser if anchor == _winner else _winner
		delta /= maxf(Engine.time_scale, 0.001)
	delta = minf(delta, 0.1)
	var locked := not spectating and (me.is_soft_locked() or finishing)
	var has_target := _live(foe) and foe.global_position.is_finite() and (finishing or (not foe.is_dead and foe.hp > 0.0))
	initial = initial or not cam_current_pos.is_finite() or not cam_current_look.is_finite()
	if initial:
		_camera_recovery = 0.0
		_camera_yaw = free_cam_yaw
	if _was_locked and not locked:
		free_cam_yaw = _camera_yaw
		cam_user_yaw = 0.0
		_cam_mouse_idle_time = 0.0
	elif not _was_locked and locked:
		cam_user_yaw = 0.0
		_cam_mouse_idle_time = 0.0
		soft_lock_target = null

	var arena_r := get_arena_radius()
	var max_cam_r := arena_r + 1.8
	var tracking := has_target and (locked or spectating)
	var offset := foe.global_position - origin if tracking else Vector3.ZERO
	var flat_dist := Vector2(offset.x, offset.z).length()
	var dist := maxf(offset.length(), 1.0)
	# 锁定时允许鼠标微调偏移，松手 1.6s 后平滑回中；自由视角则完全由鼠标/触控旋转控制。
	if locked and not spectating and not finishing:
		if not is_zero_approx(cam_user_yaw):
			_cam_mouse_idle_time += delta
			if _cam_mouse_idle_time > LOCK_CAM_RECENTER_DELAY:
				cam_user_yaw = lerpf(cam_user_yaw, 0.0, 1.0 - exp(-4.5 * delta))
				if absf(cam_user_yaw) < 0.004:
					cam_user_yaw = 0.0
	# 切到背后目标时让机位和视线沿同一个圆弧转动，重叠或垂直交错时保留上一个方位。
	var yaw := wrapf(free_cam_yaw + cam_user_yaw, -PI, PI)
	if tracking:
		yaw = _camera_yaw
		if flat_dist > 0.25:
			yaw = wrapf(atan2(-offset.x, -offset.z) + cam_user_yaw, -PI, PI)
	elif locked:
		yaw = _camera_yaw
	var turn := wrapf(yaw - _camera_yaw, -PI, PI)
	var turn_rate := 16.0 if not tracking else 9.0
	_camera_yaw = yaw if initial else wrapf(_camera_yaw + clampf(turn, -turn_rate * delta, turn_rate * delta), -PI, PI)
	var back := Vector3(sin(_camera_yaw), 0.0, cos(_camera_yaw))
	var far_t := 0.0
	if tracking and GameState.is_giant_radius(arena_r):
		far_t = clampf((dist - 16.0) / 18.0, 0.0, 1.0)
	var pull_w := 1.0 if initial else 1.0 - exp(-3.5 * delta)
	_giant_cam_pull = lerpf(_giant_cam_pull, 2.8 * far_t, pull_w)
	_giant_cam_lift = lerpf(_giant_cam_lift, 0.9 * far_t, pull_w)

	# 个性化镜头偏好：默认档位（第三人称 + 中高度 + 中距离）系数为 1.0 / 0.0，机位与改前完全一致。
	var view_mode: int = GameState.camera_view_mode
	var over_shoulder: bool = view_mode == GameState.CameraViewMode.OVER_SHOULDER
	var first_person: bool = view_mode == GameState.CameraViewMode.FIRST_PERSON and not spectating and not finishing
	var height_off := _camera_height_offset()
	var dist_factor := _camera_distance_factor()

	var desired_pos: Vector3
	var desired_look := origin + Vector3.UP * 1.35
	if tracking or spectating:
		var cam_dist := clampf(6.8 + dist * 0.16, 6.8, 12.2)
		var cam_h := clampf(3.3 + dist * 0.08, 3.3, 5.8)
		var shoulder := 1.15
		var weight := 0.50 if is_clash_active() else 0.56
		if spectating:
			var span := flat_dist if tracking else 8.0
			cam_dist = clampf(8.6 + span * 0.14, 8.6, 13.6)
			cam_h = clampf(4.5 + span * 0.06 - cam_user_pitch * 2.0, 3.8, 7.2)
			shoulder = 0.0
			weight = 0.35
		elif finishing:
			weight = 0.68 if anchor == _winner else 0.32
		else:
			cam_h = clampf(cam_h - (cam_user_pitch + 0.22) * 2.8, 2.0, 7.6)
			if fighters.size() > 2 and _has_vertical_enemy(anchor):
				cam_dist += 1.2
				cam_h += 0.55
		if is_domain_active():
			cam_dist += 2.2 if spectating else 2.6
			cam_h += 1.0 if spectating else 1.4
		cam_dist += _giant_cam_pull
		cam_h += _giant_cam_lift
		if not spectating and not finishing:
			if over_shoulder:
				cam_dist *= 0.72
				shoulder = 1.38
				cam_h -= 0.55
			cam_dist *= dist_factor
			cam_h += height_off
		desired_pos = origin + back * cam_dist + Vector3.UP.cross(back) * shoulder + Vector3.UP * cam_h
		# 超远距离不把焦点推到半个场地外，近身仍然按双方实际距离取景。
		desired_look -= back * minf(flat_dist * weight, cam_dist)
		desired_look.y += clampf(offset.y * weight, -2.5, 3.5)
	else:
		# 自由第三人称球面轨道镜头：支持鼠标/触控 360° 水平旋转 + 上下俯仰，并沿镜头轴防穿墙。
		var pitch_clamped := clampf(cam_user_pitch, -0.55, 0.36)
		var flat := Vector3(origin.x, 0.0, origin.z)
		var along := flat.dot(back)
		var wall_dist := sqrt(maxf(0.0, along * along + max_cam_r * max_cam_r - flat.length_squared())) - along
		var base_dist := clampf(wall_dist, 0.0, 8.6) * dist_factor
		var horiz_dist := base_dist * cos(pitch_clamped)
		var cam_h := clampf(3.5 - sin(pitch_clamped) * 5.0, 1.45, 7.6) + height_off
		var free_shoulder := 0.0
		if over_shoulder:
			horiz_dist *= 0.72
			cam_h -= 0.55
			free_shoulder = 1.38
		desired_pos = origin + back * horiz_dist + Vector3.UP.cross(back) * free_shoulder + Vector3.UP * cam_h
		desired_look = origin + Vector3.UP * (1.42 + sin(pitch_clamped) * 2.6) - back * 4.5

	if first_person:
		# 眼部机位：高度档仅做 ±0.12m 微调；朝向锁敌目标或镜头前方。
		desired_pos = origin + Vector3.UP * (1.56 + float(GameState.camera_height_level - 1) * 0.12) - back * 0.24
		if has_target:
			desired_look = foe.global_position + Vector3.UP * 1.35
		else:
			desired_look = origin + Vector3.UP * 1.5 - back * 8.0
	_sync_first_person_model(me, first_person)

	var pivot := origin + Vector3.UP * 1.5
	desired_pos = _camera_bounds(desired_pos, max_cam_r)
	var clear_pos := _clear_camera_path(pivot, desired_pos)
	var rate := 5.5 if spectating else (14.0 if not tracking else 7.5)
	if not clear_pos.is_equal_approx(desired_pos):
		# 背贴墙时从肩膀向上找空间，避免镜头退到头模内。
		var lift := 1.4 - pivot.distance_to(clear_pos)
		if lift > 0.0:
			clear_pos = _clear_camera_path(pivot, clear_pos + Vector3.UP * lift)
		_camera_recovery = 0.45
		rate = 24.0 if pivot.distance_squared_to(clear_pos) < pivot.distance_squared_to(cam_current_pos) else 4.5
	elif _camera_recovery > 0.0:
		_camera_recovery = maxf(0.0, _camera_recovery - delta)
		rate = 4.5
	cam_current_pos = clear_pos if initial else cam_current_pos.lerp(clear_pos, 1.0 - exp(-rate * delta))
	var look_rate := 9.5 if locked and has_target else 14.0
	cam_current_look = desired_look if initial else cam_current_look.lerp(desired_look, 1.0 - exp(-look_rate * delta))

	var shake_off := Vector3.ZERO
	if not AudioManager.camera_shake_enabled:
		shake_amount = 0.0
	elif shake_amount > 0.0:
		_shake_time += delta * 15.0
		shake_off = Vector3(
			_shake_noise.get_noise_2d(_shake_time, 0.0),
			_shake_noise.get_noise_2d(_shake_time, 37.0),
			_shake_noise.get_noise_2d(_shake_time, 73.0)
		) * shake_amount * shake_amount
		shake_amount = maxf(0.0, shake_amount - delta * 2.2)

	if AudioManager.camera_shake_enabled:
		shake_off += _push * _punch_remaining()
	_place_camera(pivot, shake_off, max_cam_r)

	# 自由镜头实时扫描视野内最佳敌方目标，供技能/攻击自动锁定；硬锁时关闭软锁。
	var reticle_target: FighterController = null
	var is_hard_reticle := false
	if locked and has_target and not finishing:
		soft_lock_target = null
		reticle_target = foe
		is_hard_reticle = true
	elif not locked and not spectating and not finishing:
		var prev_soft := soft_lock_target if (_live(soft_lock_target) and not soft_lock_target.is_dead and soft_lock_target.hp > 0.0) else null
		soft_lock_target = find_camera_target(me, SOFT_LOCK_CONE_DEG, SOFT_LOCK_MAX_DIST, null, prev_soft)
		if _live(soft_lock_target):
			reticle_target = soft_lock_target
	else:
		soft_lock_target = null

	var hud_target_name := ""
	if locked and has_target and fighters.size() > 2:
		hud_target_name = _fighter_short_name(foe)
	elif not locked and _live(soft_lock_target):
		hud_target_name = _fighter_short_name(soft_lock_target)
	if initial or locked != _was_locked or hud_target_name != _last_lock_hud_target:
		_last_lock_hud_target = hud_target_name
		if _live(hud) and hud.has_method("set_lock_mode"):
			hud.set_lock_mode(locked, hud_target_name)
	_was_locked = locked

	lock_reticle.visible = _live(reticle_target)
	if lock_reticle.visible:
		lock_reticle.global_position = reticle_target.global_position + Vector3(0, 1.15, 0)
		lock_reticle.global_basis = camera.global_basis
		var distance: float = camera.global_position.distance_to(lock_reticle.global_position)
		var base_scale := clampf(distance * 0.05, 0.6, 2.5)
		lock_reticle.scale = Vector3.ONE * (base_scale if is_hard_reticle else base_scale * 0.82)
		if _reticle_mat != null:
			_reticle_mat.albedo_color = RETICLE_COLOR_HARD if is_hard_reticle else RETICLE_COLOR_SOFT
		if _live(_reticle_diamond):
			_reticle_diamond.visible = is_hard_reticle
			if is_hard_reticle:
				_reticle_diamond.rotate_z(delta * 0.45)
		if _live(_reticle_ring):
			_reticle_ring.rotate_z(-delta * (0.75 if is_hard_reticle else 0.55))

# ====================== 技能与特效工厂 ======================
func spawn_projectile(params: Dictionary) -> Projectile:
	if not _arena_live():
		return null
	var owner_node: Variant = params.get("owner")
	if not is_same(owner_node, null) and not _live(owner_node):
		return null
	var caster := owner_node as Node3D
	match params.get("type", ""):
		"giant_whale":
			spawn_skill_cast_burst(caster, CombatIds.CHAR_WHALE, CombatIds.SLOT_E)
		"fengjin":
			spawn_skill_cast_burst(caster, CombatIds.CHAR_CLAUDE, CombatIds.SLOT_E)
	var p := Projectile.new()
	add_child(p)
	if not p.is_inside_tree():
		p.free()
		return null
	p.setup(params)
	return p if _live(p) else null

func is_domain_active() -> bool:
	return _live(domain_overlay) and domain_overlay.is_active

func is_clash_active() -> bool:
	return _live(domain_overlay) and domain_overlay.clash_active

func get_domain_owner() -> Node:
	if is_domain_active() and _live(domain_overlay.owner_fighter):
		return domain_overlay.owner_fighter
	return null

# ====================== 动态场地半径与领域参数（兼容并行接口） ======================

func get_arena_radius() -> float:
	# 优先取当前舞台实际构建半径（标准舞台约 25.0~28.0m，超大场约 53m），缺失时回退 GameState helper / 常量。
	if arena_builder != null and is_instance_valid(arena_builder):
		var built_r := float(arena_builder.arena_radius)
		if is_finite(built_r) and built_r > 0.0:
			return built_r
	if GameState.has_method("get_active_arena_radius"):
		return maxf(1.0, float(GameState.call("get_active_arena_radius")))
	return float(GameState.ARENA_RADIUS)

func _game_state_domain_radius(closed: bool) -> float:
	return GameState.DOMAIN_RADIUS_CLOSED if closed else GameState.DOMAIN_RADIUS_OPEN

func get_active_domain_center() -> Vector3:
	# 坍缩回调时 is_active 已关闭，仍需读取节点保留的世界圆心。
	if domain_overlay != null and is_instance_valid(domain_overlay):
		return domain_overlay.global_position if domain_overlay.is_inside_tree() else domain_overlay.position
	return Vector3.ZERO

func get_active_domain_radius() -> float:
	if domain_overlay != null and is_instance_valid(domain_overlay):
		var ov_r: Variant = domain_overlay.get("active_radius")
		if ov_r != null and float(ov_r) > 0.0:
			return float(ov_r)
	if _active_domain_radius_cache > 0.0:
		return _active_domain_radius_cache
	return _game_state_domain_radius(is_domain_closed_barrier())

func is_domain_closed_barrier() -> bool:
	if domain_overlay != null and is_instance_valid(domain_overlay) and domain_overlay.is_active:
		var ov_closed: Variant = domain_overlay.get("is_closed_barrier")
		if ov_closed != null:
			return bool(ov_closed)
	if GameState.has_method("is_closed_domain"):
		return bool(GameState.call("is_closed_domain"))
	var mode_v: Variant = GameState.get("domain_barrier_mode")
	return int(mode_v) != 1 if mode_v != null else _active_domain_closed_cache

func _domain_barrier_label(closed: bool) -> String:
	return "封闭结界" if closed else "开放领域"

func _is_enemy_of(caster: Node, target: Node) -> bool:
	if not _live(caster) or not _live(target) or caster == target:
		return false
	if caster is FighterController and target is FighterController:
		return not GameState.are_allies((caster as FighterController).team_id, (target as FighterController).team_id, GameState.match_format)
	return true

func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

func is_position_in_domain(pos: Vector3, include_grace: bool = false) -> bool:
	if not is_domain_active():
		return false
	return _flat_distance(pos, get_active_domain_center()) <= get_active_domain_radius() + (0.5 if include_grace else 0.0)

# 领域负面效果只对「圈内敌方」生效；开放领域跑出 d_r 圈外立即不受负面效果，封闭结界被钳在圈内则持续生效。
func is_enemy_affected_by_domain(caster: Node, target: Node) -> bool:
	if target == null or not is_instance_valid(target) or not _is_enemy_of(caster, target):
		return false
	if not is_domain_active() or domain_overlay.clash_active:
		return false
	var target_node := target as Node3D
	return target_node != null and is_position_in_domain(target_node.global_position, false)

# 供角色控制器查询自身是否仍受当前领域负面效果影响（开放领域出圈后按量计费等立即停扣）。
func is_domain_debuff_active_on(target: Node) -> bool:
	return domain_overlay != null and is_instance_valid(domain_overlay) and is_enemy_affected_by_domain(domain_overlay.owner_fighter, target)

func _spawn_domain_portal(caster: FighterController) -> void:
	var yaw := caster.global_rotation.y
	var caster_pos := caster.global_position + Vector3.BACK.rotated(Vector3.UP, yaw) * 1.2
	# 克劳德专属暖橙红漩涡（匹配建模 #E8824A / Color(0.94,0.32,0.28)）；其余角色保持默认紫。
	var tint: Dictionary = {}
	if caster.char_id == CombatIds.CHAR_CLAUDE:
		tint = {
			"void_core": Color(0.94, 0.36, 0.16, 1.0),
			"void_mid": Color(0.45, 0.11, 0.05, 1.0),
			"void_edge": Color(0.06, 0.01, 0.01, 1.0),
			"swirl_core": Color(1.0, 0.88, 0.64, 1.0),
			"swirl_mid": Color(0.96, 0.44, 0.20, 1.0),
			"swirl_edge": Color(0.80, 0.16, 0.10, 1.0),
			"rim_core": Color(1.0, 0.90, 0.68, 1.0),
			"rim_mid": Color(0.95, 0.48, 0.24, 1.0),
			"rim_edge": Color(0.82, 0.18, 0.12, 1.0),
			"mote_color": Color(1.0, 0.56, 0.26, 1.0),
			"light_color": Color(0.96, 0.44, 0.22, 1.0),
		}
	VfxLib.spawn_arcane_portal(self, caster_pos, yaw, 1.35, 1.8, _is_low_perf(), tint)

## 3D 世界坐标 → 屏幕归一化 UV（钳制 [0.15, 0.85]）；相机无效或点在相机背后时回退屏幕中心。
func _world_to_screen_uv(world_pos: Vector3) -> Vector2:
	var vp := get_viewport()
	if not world_pos.is_finite() or not _live(camera) or vp == null:
		return Vector2(0.5, 0.5)
	if camera.is_position_behind(world_pos):
		return Vector2(0.5, 0.5)
	var sz := vp.get_visible_rect().size
	if sz.x <= 1.0 or sz.y <= 1.0:
		return Vector2(0.5, 0.5)
	var px := camera.unproject_position(world_pos)
	if not px.is_finite():
		return Vector2(0.5, 0.5)
	return Vector2(clampf(px.x / sz.x, 0.15, 0.85), clampf(px.y / sz.y, 0.15, 0.85))

func _on_air_charges_changed(jumps_left: int, max_jumps: int, air_dashes_left: int, max_air_dashes: int) -> void:
	if _live(hud) and hud.has_method("update_air_charges"):
		hud.update_air_charges(jumps_left, max_jumps, air_dashes_left, max_air_dashes)

func activate_domain(caster: FighterController, center: Vector3) -> bool:
	if not _arena_live() or not _live(caster) or not _live(domain_overlay) or not _live(hud):
		return false
	# 预检和生效相隔一个前摇，另一名角色可能已经开阵或发起对顶。
	if caster.is_dead or caster.hp <= 0.0 or not center.is_finite() or domain_overlay.clash_active:
		return false
	if domain_overlay.is_active and not _is_enemy_of(domain_overlay.owner_fighter, caster):
		return false
	var cid := caster.char_id
	var d_info := GameState.get_domain(cid)
	var d_col: Color = d_info.get("primary", Color(0.35, 0.85, 1.0))

	# 若对方已经展开单人领域 → 触发「阵法对顶 / 双领域对抗」！
	if domain_overlay.is_active:
		_clear_domain_trap_state()
		if _live(domain_cutin):
			domain_cutin.try_play(cid, true)
			if domain_cutin.has_method("is_playing_cutin") and domain_cutin.is_playing_cutin():
				_clear_local_virtual_move()
		_spawn_domain_portal(caster)
		domain_overlay.start_clash(domain_overlay.owner_fighter, caster, 5.0)
		clash_tick_timer = 0.0
		hud.show_banner("阵法对顶 · 双领域展开！", Color(1.0, 0.90, 0.45), 1.6)
		# HUD.show_banner 对「阵法对顶」前缀已自动 push_event，无需重复推送。
		add_screen_shake(0.55)
		trigger_fov_punch(-4.5)
		if hud.has_method("set_screen_fx"):
			hud.set_screen_fx("ult_flash", 0.55)
		spawn_shockwave(get_active_domain_center() + Vector3.UP * 0.25, Color(1.0, 0.92, 0.65), 24.0)
		spawn_shockwave(caster.global_position + Vector3(0, 0.28, 0), d_col, 16.0)
		# 阵法对顶：以双方中点屏幕 UV 为圆心的更强一档双冲击感（冲击波+径向模糊+色散+短促故障）。
		if is_instance_valid(screen_fx):
			var owner_f := domain_overlay.owner_fighter as Node3D
			var mid: Vector3 = (owner_f.global_position + caster.global_position) * 0.5 + Vector3.UP * 1.2
			var clash_uv := _world_to_screen_uv(mid)
			screen_fx.trigger_shockwave(clash_uv, 0.72, 0.072, 0.042)
			screen_fx.trigger_radial_blur(clash_uv, 0.072, 0.58)
			screen_fx.trigger_chromatic(9.5, 0.36)
			screen_fx.trigger_glitch(0.24, 0.22)
		return domain_overlay.clash_active

	# 读取模式开关（兼容旧版 GameState 缺少 helper / 字段的情况）。
	var closed: bool = true
	if GameState.has_method("is_closed_domain"):
		closed = bool(GameState.call("is_closed_domain"))
	else:
		var mode_v: Variant = GameState.get("domain_barrier_mode")
		closed = int(mode_v) != 1 if mode_v != null else true
	var d_r: float = _game_state_domain_radius(closed)
	_active_domain_closed_cache = closed
	_active_domain_radius_cache = d_r
	_spawn_domain_portal(caster)

	if _live(domain_cutin):
		domain_cutin.try_play(cid)
		if domain_cutin.has_method("is_playing_cutin") and domain_cutin.is_playing_cutin():
			_clear_local_virtual_move()
	domain_overlay.activate(caster, center, float(d_info.get("duration", 6.0)), cid, d_r, closed)
	_active_domain_radius_cache = get_active_domain_radius()
	_active_domain_closed_cache = is_domain_closed_barrier()
	var mode_tag := _domain_barrier_label(_active_domain_closed_cache)
	_domain_trapped_ids.clear()
	_domain_wall_last_fx_frame.clear()
	gemini_node_timer = 0.0
	claude_pulse_timer = 0.0

	if _active_domain_closed_cache:
		_capture_initial_domain_enemies(caster)

	var title_txt := str(d_info.get("title", "领域展开！"))
	hud.show_banner("%s（%s）" % [title_txt, mode_tag], d_col, 1.6)
	# 若横幅文本不以「领域展开」开头，HUD.show_banner 不会自动推战报，这里统一兜底补推带模式标签的战报。
	if not title_txt.begins_with("领域展开") and hud != null and hud.has_method("push_event"):
		hud.push_event("%s 展开「%s」（%s）" % [GameState.get_char(cid)["short"], str(d_info.get("name", "领域")), mode_tag], d_col)
	add_screen_shake(0.45)
	trigger_fov_punch(-4.5)
	if hud.has_method("set_screen_fx"):
		hud.set_screen_fx("ult_flash", 0.48)
	spawn_shockwave(get_active_domain_center() + Vector3(0, 0.22, 0), d_col, maxf(8.0, get_active_domain_radius() - 0.5))
	# 普通展开：以施法者屏幕 UV 为圆心的全屏冲击波 + 径向模糊 + 轻微色散（克制不过曝）。
	if is_instance_valid(screen_fx):
		var cast_uv := _world_to_screen_uv(caster.global_position + Vector3.UP * 1.2)
		screen_fx.trigger_shockwave(cast_uv, 0.64, 0.058, 0.032)
		screen_fx.trigger_radial_blur(cast_uv, 0.052, 0.46)
		screen_fx.trigger_chromatic(5.5, 0.24)
	return domain_overlay.is_active and domain_overlay.owner_fighter == caster

func _capture_initial_domain_enemies(owner_f: FighterController) -> void:
	if owner_f == null or not is_instance_valid(owner_f):
		return
	var center := get_active_domain_center()
	var catch_r := get_active_domain_radius() + 0.5
	for f in get_fighters():
		if f == null or not is_instance_valid(f) or f.is_dead or not _is_enemy_of(owner_f, f):
			continue
		if _flat_distance(f.global_position, center) <= catch_r:
			_domain_trapped_ids[f.get_instance_id()] = true

func _clear_domain_trap_state() -> void:
	_domain_trapped_ids.clear()
	_domain_wall_last_fx_frame.clear()
	# 领域结束/取消时，清理由 ChatGPT 领域 tick 施加但尚未自然衰减完的过载（出圈或领域消失不应继续吃减速）。
	for tracked_id in _domain_overload_ids.keys():
		var obj := instance_from_id(int(tracked_id))
		if obj is FighterController and is_instance_valid(obj) and not obj.is_dead:
			(obj as FighterController).overload_timer = 0.0
	_domain_overload_ids.clear()

func _domain_clear_position(f: FighterController, rim: Vector3, outward: Vector3, radius: float) -> Vector3:
	# 用角色实际碰撞体检查落点。略抬探测起点，避免把贴地接触当作嵌墙。
	var probe := f.global_transform
	for i in range(ceili(radius / 0.35)):
		var candidate := rim - outward * (i * 0.35)
		probe.origin = candidate + Vector3.UP * 0.01
		if not f.test_move(probe, Vector3.DOWN * 0.01, null, 0.001, true):
			return candidate
		if not f.test_move(probe, Vector3.ZERO, null, 0.001, true):
			return probe.origin
	return rim

func _enforce_closed_domain_barrier() -> void:
	if domain_overlay == null or not is_instance_valid(domain_overlay) or not domain_overlay.is_active or domain_overlay.clash_active:
		_clear_domain_trap_state()
		return
	if not is_domain_closed_barrier():
		_clear_domain_trap_state()
		return
	var owner_f: FighterController = domain_overlay.owner_fighter as FighterController
	if owner_f == null or not is_instance_valid(owner_f):
		return

	# 只限制展开瞬间被封的敌人。圈外敌人之后擦边或穿过结界都不补抓。
	var center := get_active_domain_center()
	var wall_r := maxf(0.5, get_active_domain_radius() - 0.8)
	var now_frame := Engine.get_physics_frames()
	for f in get_fighters():
		if f == null or not is_instance_valid(f) or f.is_dead or not _is_enemy_of(owner_f, f):
			continue
		var id: int = f.get_instance_id()
		if not _domain_trapped_ids.has(id):
			continue
		var offset := Vector3(f.global_position.x - center.x, 0.0, f.global_position.z - center.z)
		var dist := offset.length()
		var outward: Vector3 = offset / dist if dist > 0.001 else Vector3.RIGHT
		var radial_v: float = f.velocity.x * outward.x + f.velocity.z * outward.z
		# 超过壁面立即钳制；若已被压回壁内边缘但仍持续向外推挤（dash/闪避速度），也给予壁面阻尼与节流波纹。
		var pressing_wall: bool = dist >= wall_r - 0.25 and radial_v > 2.0
		var parkour: ParkourController = f.parkour
		var traversing := is_instance_valid(parkour) and (parkour.is_climbing or parkour.is_mantling)
		var crossing := false
		if traversing:
			# 翻越直接插值坐标且速度为零，必须在首次插值前检查落点。
			var next_pos: Vector3 = parkour.mantle_target if parkour.is_mantling else f.global_position + f.velocity * get_physics_process_delta_time()
			crossing = Vector2(next_pos.x - center.x, next_pos.z - center.z).length_squared() > wall_r * wall_r
		if dist <= wall_r and not pressing_wall and not crossing:
			continue
		if traversing:
			parkour.cancel_traversal()
			f.velocity.y = minf(f.velocity.y, 0.0)

		# 水平钳制回 d_r - 0.8，消除向外径向速度并附加轻微向内弹性回推（纵向速度保留）。
		if dist > wall_r:
			var clamped: Vector3 = center + outward * wall_r
			clamped.y = f.global_position.y
			f.global_position = _domain_clear_position(f, clamped, outward, wall_r)
		if radial_v > 0.0:
			f.velocity -= outward * radial_v
		f.velocity -= outward * maxf(4.0 if traversing else 1.2, minf(radial_v * 0.25, DOMAIN_WALL_REBOUND_SPEED))

		# 每 0.35s（21 物理帧）节流触发一次结界波纹与「结界封锁!」飘字。
		var last_fx: int = int(_domain_wall_last_fx_frame.get(id, -100000))
		if now_frame - last_fx >= DOMAIN_WALL_FX_INTERVAL_FRAMES:
			_domain_wall_last_fx_frame[id] = now_frame
			var fx_pos: Vector3 = center + outward * wall_r
			spawn_fx_burst(Vector3(fx_pos.x + outward.x * 0.6, f.global_position.y + 1.2, fx_pos.z + outward.z * 0.6), Color(0.45, 0.90, 1.0, 0.9), 8, 0.24, 0.36)
			spawn_shockwave(Vector3(fx_pos.x, f.global_position.y + 0.2, fx_pos.z), Color(0.55, 0.92, 1.0), 2.6, 0.28)
			# 封闭结界弹回被困敌人：触发结界命中涟漪（has_method 探测，并行接入零竞态）。
			if domain_overlay != null and domain_overlay.has_method("trigger_barrier_ripple"):
				var push_pos := Vector3(fx_pos.x, f.global_position.y + 0.2, fx_pos.z)
				domain_overlay.call("trigger_barrier_ripple", push_pos)
			spawn_status_text(f.global_position, "结界封锁!", Color("#5ee7ff"))

func report_clash_damage(attacker: Node, dmg: float) -> void:
	if not is_clash_active() or not _live(attacker) or dmg <= 0.0:
		return
	var push := dmg / 160.0
	if attacker == domain_overlay.owner_fighter:
		domain_overlay.add_clash_pressure(push)
	elif attacker == domain_overlay.challenger_fighter:
		domain_overlay.add_clash_pressure(-push)

func _duck_bgm(active: bool) -> void:
	if active != _bgm_ducked:
		_bgm_ducked = active
		if _live(AudioManager):
			AudioManager.set_bgm_duck(active)

func _update_domain_gameplay(delta: float) -> void:
	if not _arena_live() or not _live(hud):
		return
	# 重置双方领域 buff/debuff 标签
	for f in get_fighters():
		if f != null and is_instance_valid(f):
			f.domain_buff_id = ""
			f.domain_debuff_id = ""

	if not is_domain_active():
		_clear_domain_trap_state()
		_duck_bgm(false)
		if hud and hud.has_method("update_domain_clash"):
			hud.update_domain_clash(false, "", "", Color.WHITE, Color.WHITE, 0.0, 0.0)
		if hud:
			hud.clear_domain_badges()
		return
	_duck_bgm(true)

	var owner_f: FighterController = domain_overlay.owner_fighter as FighterController
	var chal_f: FighterController = domain_overlay.challenger_fighter as FighterController

	if domain_overlay.clash_active:
		_clear_domain_trap_state()
		if not _live(owner_f) or not _live(chal_f):
			if hud:
				hud.clear_domain_badges()
			return
		var d1 := GameState.get_domain(owner_f.char_id)
		var d2 := GameState.get_domain(chal_f.char_id)
		# 对峙期间双方各自获得本阵增益，交锋压制分界线！
		owner_f.domain_buff_id = owner_f.char_id
		chal_f.domain_buff_id = chal_f.char_id
		if hud and hud.has_method("update_domain_clash"):
			hud.update_domain_clash(
				true,
				str(d1.get("name", "")),
				str(d2.get("name", "")),
				d1.get("primary", Color.CYAN),
				d2.get("primary", Color.RED),
				domain_overlay.clash_balance,
				maxf(0.0, domain_overlay.clash_duration_left)
			)
		if hud and hud.has_method("set_domain_badge"):
			hud.set_domain_badge(owner_f.fighter_slot, "【%s】" % str(d1.get("name", "")), d1.get("primary", Color.CYAN))
			hud.set_domain_badge(chal_f.fighter_slot, "【%s】" % str(d2.get("name", "")), d2.get("primary", Color.RED))
		clash_tick_timer += delta
		if clash_tick_timer >= 0.35:
			clash_tick_timer = 0.0
			var clash_half := 20.0 * (get_active_domain_radius() / GameState.DOMAIN_RADIUS_OPEN)
			var split_x := lerpf(-clash_half, clash_half, clampf(domain_overlay.clash_balance * 0.5 + 0.5, 0.0, 1.0))
			spawn_fx_burst(get_active_domain_center() + Vector3(split_x, 0.8, randf_range(-8.0, 8.0)), Color(1.0, 0.92, 0.62), 4, 0.16, 0.25)
		return

	# 单人领域：施法者本人及友方获得己方 buff（不受结界壁限制）；敌方 debuff 仅对当前水平距离 <= d_r 的圈内敌人生效。
	# 开放领域下 ChatGPT 过载若来源于本领域且目标已跑出圈外，立即解除剩余过载减速。
	for tracked_id in _domain_overload_ids.keys():
		var obj := instance_from_id(int(tracked_id))
		if obj is FighterController and is_instance_valid(obj) and not obj.is_dead:
			var f_ov := obj as FighterController
			if not is_enemy_affected_by_domain(owner_f, f_ov):
				f_ov.overload_timer = 0.0
				_domain_overload_ids.erase(tracked_id)
	if hud and hud.has_method("update_domain_clash"):
		hud.update_domain_clash(false, "", "", Color.WHITE, Color.WHITE, 0.0, 0.0)
	if _live(owner_f):
		var cid := domain_overlay.active_char_id if domain_overlay.active_char_id != "" else owner_f.char_id
		var dinfo := GameState.get_domain(cid)
		owner_f.domain_buff_id = cid
		var mode_tag := _domain_barrier_label(is_domain_closed_barrier())
		var barrier_tag := "封闭" if domain_overlay.is_closed_barrier else "开放"
		var time_left := domain_overlay.duration_left
		var p_col: Color = dinfo.get("primary", Color.CYAN)

		# 遍历所有非友方存活角色（兼容 1v1 与 4P/2v2 多敌），只有站在领域半径 d_r 内才挂 debuff。
		var in_domain_enemies: Array[FighterController] = []
		for cand in get_fighters():
			var foe := cand as FighterController
			if foe == null or not is_instance_valid(foe) or foe.is_dead or not _is_enemy_of(owner_f, foe):
				continue
			var in_domain := is_enemy_affected_by_domain(owner_f, foe)
			if in_domain:
				foe.domain_debuff_id = cid
				in_domain_enemies.append(foe)
			if hud and hud.has_method("set_domain_badge"):
				var badge_txt: String = str(dinfo.get("effect_tag", "")) if in_domain else "已脱离%s范围" % mode_tag
				var badge_col: Color = dinfo.get("secondary", Color.WHITE) if in_domain else Color(0.62, 0.68, 0.76)
				hud.set_domain_badge(foe.fighter_slot, badge_txt, badge_col, time_left, barrier_tag)
		if hud and hud.has_method("set_domain_badge"):
			hud.set_domain_badge(owner_f.fighter_slot, "【%s·%s】阵主" % [str(dinfo.get("name", "")), mode_tag], p_col, time_left, barrier_tag)

		# Gemini 阵法：对圈内全部存活敌方降下紫星（主锁定目标 2 颗、其余圈内敌方各 1 颗，1v1 保持 2 颗不变）。
		if cid == CombatIds.CHAR_GEMINI:
			if not in_domain_enemies.is_empty():
				gemini_node_timer += delta
				if gemini_node_timer >= 0.85:
					gemini_node_timer = 0.0
					var primary_enemy: FighterController = owner_f.opponent if in_domain_enemies.has(owner_f.opponent) else in_domain_enemies[0]
					spawn_star_rain(owner_f, primary_enemy.global_position, 2, GEMINI_DOMAIN_STAR_DAMAGE)
					for extra_foe in in_domain_enemies:
						if extra_foe != primary_enemy:
							spawn_star_rain(owner_f, extra_foe.global_position, 1, GEMINI_DOMAIN_STAR_DAMAGE)
		# Claude 阵法：周期合规脉冲击退 + 短暂封技 0.45s，覆盖圈内全部存活敌方。
		elif cid == CombatIds.CHAR_CLAUDE:
			if not in_domain_enemies.is_empty():
				claude_pulse_timer += delta
				if claude_pulse_timer >= 1.8:
					claude_pulse_timer = 0.0
					for foe in in_domain_enemies:
						foe.take_hit(23.0, Vector3(0, 1.0, 0), false, owner_f, 0.45)
						spawn_shockwave(foe.global_position + Vector3(0, 0.15, 0), Color(0.92, 0.18, 0.24), 4.2)

func apply_domain_tick(caster: Node, char_id: String = "") -> void:
	if not _arena_live() or not _live(caster):
		return
	# 阵法对顶中不触发单人领域持续扣费/过载 tick。
	if domain_overlay != null and is_instance_valid(domain_overlay) and domain_overlay.clash_active:
		return
	var cid := char_id if char_id != "" else str(caster.get("char_id"))
	var dinfo := GameState.get_domain(cid)
	var pcol: Color = dinfo.get("primary", Color(0.45, 0.88, 1.0))
	for f in get_fighters():
		# 必须先判定目标水平距离 <= d_r：跑出领域圈外立即不再吃到按量计费底费、ChatGPT 过载减速等持续效果。
		if f == null or not is_instance_valid(f) or f.is_dead or not is_enemy_affected_by_domain(caster, f):
			continue
		match cid:
			CombatIds.CHAR_CHATGPT:
				f.apply_overload(0.60)
				_domain_overload_ids[f.get_instance_id()] = true
				f.show_combat_status("过载减速!", Color("#ffb536"))
				f.take_hit(28.0, Vector3(0, 0.4, 0), false, caster, 0.0)
				spawn_fx_burst(f.global_position + Vector3(0, 1.2, 0), pcol, 4, 0.18, 0.3)
			CombatIds.CHAR_WHALE:
				# 按量计费：除了行动扣费外，每周期稳定计收底费（仅限圈内）
				if f.has_method("take_domain_drain"):
					f.take_domain_drain(11.0, 4.0)
				else:
					f.take_hit(11.0, Vector3.ZERO, false, caster, 0.0)
			CombatIds.CHAR_CLAUDE:
				f.take_hit(12.0, Vector3.ZERO, false, caster, 0.0)
			CombatIds.CHAR_GEMINI:
				pass  # Gemini 主要靠星阵周期落星精准轰炸

func apply_domain_collapse(caster: Node, char_id: String = "") -> void:
	if not _arena_live() or not _live(caster) or not _live(hud):
		return
	# 保留领域最后的中心与半径快照（DomainOverlay._finish 已将 is_active 置 false，但节点位置与 active_radius 仍在）。
	var center := get_active_domain_center()
	var radius := get_active_domain_radius()
	var cid := char_id if char_id != "" else str(caster.get("char_id"))
	var dinfo := GameState.get_domain(cid)
	var collapse_dmg: float = float(dinfo.get("collapse_dmg", 115.0))
	var title_txt: String = DOMAIN_COLLAPSE_TITLES.get(cid, "星穹归寂！")
	hud.show_banner(title_txt, dinfo.get("secondary", Color.WHITE), 1.0)
	add_screen_shake(0.62)
	spawn_shockwave(center + Vector3(0, 0.3, 0), dinfo.get("primary", Color.CYAN), radius)
	for f in get_fighters():
		if f == null or not is_instance_valid(f) or f.is_dead or not _is_enemy_of(caster, f):
			continue
		# 收束/坍缩伤害同样要求目标在收束瞬间仍处于领域半径 d_r 内，开放领域跑出圈外即可规避。
		if _flat_distance(f.global_position, center) > radius:
			continue
		var away: Vector3 = f.global_position - center
		away.y = 0.0
		var push: Vector3 = (away.normalized() if away.length_squared() > 0.01 else Vector3.RIGHT) * 14.0 + Vector3(0, 7.0, 0)
		var sil := 1.0 if cid == CombatIds.CHAR_CLAUDE else 0.0
		f.take_hit(collapse_dmg, push, true, caster, sil)
	_clear_domain_trap_state()

func apply_domain_clash_result(defender: Node, challenger: Node, balance: float) -> void:
	if not _arena_live() or not _live(hud):
		return
	if hud and hud.has_method("update_domain_clash"):
		hud.update_domain_clash(false, "", "", Color.WHITE, Color.WHITE, 0.0, 0.0)
	add_screen_shake(0.75)
	# 对顶胜负碎裂：以阵心 UV 再次触发全屏冲击波 + 径向模糊。
	if is_instance_valid(screen_fx):
		var break_uv := _world_to_screen_uv(get_active_domain_center() + Vector3.UP * 0.8)
		screen_fx.trigger_shockwave(break_uv, 0.65, 0.055, 0.038)
		screen_fx.trigger_radial_blur(break_uv, 0.058, 0.42)
	if balance >= 0.15 and _live(defender) and _live(challenger):
		var d_win := GameState.get_domain(str(defender.get("char_id")))
		hud.show_banner("阵法压制 · %s胜！" % str(d_win.get("name", "")), d_win.get("primary", Color.CYAN), 1.3)
		var push: Vector3 = (challenger.global_position - defender.global_position).normalized() * 16.0 + Vector3(0, 8.0, 0)
		challenger.take_hit(145.0, push, true, defender, 0.8 if str(defender.get("char_id")) == CombatIds.CHAR_CLAUDE else 0.0)
		spawn_shockwave(challenger.global_position + Vector3(0, 0.3, 0), d_win.get("primary", Color.CYAN), 22.0)
	elif balance <= -0.15 and _live(defender) and _live(challenger):
		var c_win := GameState.get_domain(str(challenger.get("char_id")))
		hud.show_banner("阵法反压 · %s胜！" % str(c_win.get("name", "")), c_win.get("primary", Color.RED), 1.3)
		var push: Vector3 = (defender.global_position - challenger.global_position).normalized() * 16.0 + Vector3(0, 8.0, 0)
		defender.take_hit(145.0, push, true, challenger, 0.8 if str(challenger.get("char_id")) == CombatIds.CHAR_CLAUDE else 0.0)
		spawn_shockwave(defender.global_position + Vector3(0, 0.3, 0), c_win.get("primary", Color.RED), 22.0)
	else:
		hud.show_banner("双阵抵消 · 崩解！", Color(1.0, 0.92, 0.55), 1.2)
		var center := get_active_domain_center()
		spawn_shockwave(center + Vector3.UP * 0.3, Color(1.0, 0.92, 0.65), 24.0)
		for f in [defender, challenger]:
			if _live(f) and not f.is_dead:
				var away: Vector3 = f.global_position - center
				away.y = 0.0
				if away.is_zero_approx():
					away = Vector3.LEFT if f == defender else Vector3.RIGHT
				away = away.normalized() * 12.0 + Vector3.UP * 6.0
				f.take_hit(70.0, away, true, null, 0.0)

func spawn_star_rain(caster: FighterController, target_pos: Vector3, count: int, dmg: float) -> bool:
	if not _arena_live() or not _live(caster) or count <= 0 or not target_pos.is_finite() or not is_finite(dmg):
		return false
	for i in range(count):
		rain_timers.append({
			"delay": i * 0.11,
			"caster": caster,
			"pos": target_pos + Vector3(randf_range(-5.5, 5.5), 14.0 + randf_range(0, 4.0), randf_range(-5.5, 5.5)),
			"dmg": dmg,
			"type": "gemini_star",
		})
	return true

func spawn_gemini_supernova(caster: FighterController, aim: Vector3, count: int, dmg: float) -> bool:
	if not _arena_live() or not _live(caster) or not _live(hud) or count <= 0 or not is_finite(dmg):
		return false
	if not caster.global_position.is_finite() or not aim.is_finite() or aim.is_zero_approx():
		return false
	aim = Feel.safe_hit_dir(Vector3.ZERO, aim)
	spawn_skill_cast_burst(caster, caster.char_id, CombatIds.SLOT_E)
	hud.show_banner("超新星 · 紫星风暴！", Color(0.82, 0.46, 1.0), 1.3)
	var right := aim.cross(Vector3.UP).normalized()
	if right.length_squared() < 0.01: right = Vector3.RIGHT
	var caster_chest := caster.global_position + Vector3.UP * 1.25
	var caster_exc: Array[RID] = [caster.get_rid()]
	for i in range(count):
		var arc_ang := lerpf(-1.15, 1.15, float(i) / float(count - 1)) if count > 1 else 0.0
		var ring_off := right * sin(arc_ang) * 3.8 + Vector3.UP * (1.2 + cos(arc_ang) * 2.1 + (i % 3) * 0.55)
		var start_p := caster.global_position + ring_off + aim * 1.6
		# 贴墙释放时夹逼星辰出生点，杜绝外环星弹直接刷进建筑背面穿模。
		start_p = Sight.clamp_spawn(get_world_3d(), caster_chest, start_p, caster_exc)
		var spread := right * sin(arc_ang) * 0.22 + Vector3.UP * randf_range(-0.08, 0.14)
		var d: Vector3 = (aim + spread).normalized()
		rain_timers.append({
			"delay": float(i) * 0.02 + randf_range(0.0, 0.04),
			"caster": caster,
			"pos": start_p,
			"dir": d,
			"dmg": dmg,
			"type": "gemini_super_star" if i % 3 == 0 else "gemini_star",
			"speed": randf_range(17.5, 23.0),
		})
	return true

func _update_rain(delta: float) -> void:
	for i in range(rain_timers.size() - 1, -1, -1):
		var r := rain_timers[i]
		r["delay"] = float(r["delay"]) - delta
		if float(r["delay"]) <= 0.0:
			if _live(r["caster"]):
				var caster: FighterController = r["caster"]
				if r.has("dir"):
					spawn_projectile({
						"type": r["type"], "owner": caster, "arena": self,
						"pos": r["pos"], "dir": r["dir"], "speed": r["speed"],
						"damage": r["dmg"], "radius": 1.1 if r["type"] == "gemini_super_star" else 0.72,
						"life": 2.4, "knockback": 7.5, "knockup": 2.5, "pierce": false,
						"color": Color(0.76, 0.40, 1.0), "homing_target": caster._resolve_living_enemy(), "homing_strength": 3.4,
					})
				else:
					spawn_projectile({
						"type": r["type"], "owner": caster, "arena": self,
						"pos": r["pos"], "dir": Vector3(randf_range(-0.15, 0.15), -1.0, randf_range(-0.15, 0.15)).normalized(),
						"speed": 26.0, "damage": r["dmg"], "radius": 0.95,
						"life": 1.4, "knockback": 4.0, "knockup": 2.0, "pierce": false,
						"color": Color(0.84, 0.45, 1.0),
					})
			rain_timers.remove_at(i)

func _punch_remaining() -> float:
	return 1.0 - smoothstep(0.0, Feel.CAMERA_PUNCH_MS, float(Time.get_ticks_msec() - _push_time))

func trigger_camera_punch(dir: Vector3, strength: float, fov_kick: float = 0.0) -> void:
	if not _live(camera) or not AudioManager.camera_shake_enabled or match_state in ["ko", "over"]:
		return
	if not is_finite(strength) or not is_finite(fov_kick):
		return
	var force := clampf(strength, 0.0, 0.65)
	if force * 0.32 >= _push.length() * _punch_remaining():
		_push = Feel.safe_hit_dir(Vector3.ZERO, dir) * force * 0.32
		_push_time = Time.get_ticks_msec()
	add_screen_shake(force * 0.6)
	var kick := minf(absf(fov_kick), Feel.HEAVY_IMPACT_FOV)
	if kick > absf(_fov_punch):
		trigger_fov_punch(-kick)

func spawn_skill_cast_burst(caster: Node3D, char_id: String, slot: String) -> void:
	if not _arena_live() or not _live(caster):
		return
	var p := Feel.get_skill_profile(char_id, slot)
	var dir := -caster.global_basis.z
	if caster is FighterController:
		dir = Feel.safe_hit_dir(Vector3.ZERO, caster.cast_aim, dir)
	var tint: Color = Feel.get_accent_pair(char_id).rim if char_id == CombatIds.CHAR_CHATGPT else p.cast_color
	var pos := caster.global_position
	if slot == CombatIds.SLOT_E:
		SkillKits.spawn_e_cast_fx(self, caster, char_id, _is_low_perf())
	spawn_combat_burst(pos + Vector3.UP * 1.15, dir, tint, p.core_color,
		p.cast_ring_scale, p.cast_ring_count, p.cast_spark_count, p.ground_ripple)
	trigger_camera_punch(dir, p.cast_shake, p.cast_fov_kick)

func spawn_dragon_surge_hit(pos: Vector3, dir: Vector3, p: Dictionary) -> void:
	spawn_combat_burst(pos, dir, Feel.get_accent_pair(CombatIds.CHAR_CHATGPT).rim, p.core_color,
		p.hit_ring_scale, p.cast_ring_count, p.hit_spark_count, p.ground_ripple)
	trigger_camera_punch(dir, p.hit_shake, p.cast_fov_kick)

func spawn_combat_burst(pos: Vector3, dir: Vector3, primary: Color, core: Color, ring_scale: float, ring_count: int, spark_count: int, ground_ripple: bool = false) -> void:
	if not _arena_live():
		return
	var axis := Feel.safe_hit_dir(Vector3.ZERO, dir)
	var low := _is_low_perf()
	VfxLib.spawn_hit_spark(self, pos, ring_count >= 2, "", low)
	var white := core.lerp(Color.WHITE, 0.85)
	for i in range(ring_count + 1):
		var radius := ring_scale * (0.85 if i == 0 else 1.3 + 0.48 * i)
		spawn_shockwave(pos + axis * (0.16 * i), white if i == 0 else primary.lerp(core, 0.18 * (i - 1)), radius, 0.16 + 0.085 * i)
		var ring: MeshInstance3D = shockwaves.back()["node"]
		ring.quaternion = Quaternion(Vector3.UP, axis)
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if ground_ripple:
		spawn_dust_ring(Vector3(pos.x, 0.09, pos.z), primary, ring_scale * 2.65)
	var shard := PrismMesh.new()
	shard.size = Vector3(0.085, ring_scale * 0.44, 0.065)
	var side := axis.cross(Vector3.UP).normalized()
	if side.is_zero_approx():
		side = Vector3.RIGHT
	var up := side.cross(axis)
	var count := ceili(spark_count * 0.5) if low else spark_count
	for i in range(count):
		var angle := i * 2.39996
		var radial := side * cos(angle) + up * sin(angle)
		var ray := (axis * (0.35 + (i % 5) * 0.32) + radial).normalized()
		var m := MeshInstance3D.new()
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = [white, core, primary][i % 3]
		m.mesh = shard
		m.material_override = mat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.quaternion = Quaternion(Vector3.UP, ray)
		m.position = pos + ray * 0.42
		add_child(m)
		var life := 0.22 + (i % 7) * 0.025
		fx_particles.append({"node": m, "mat": mat, "vel": ray * (8.0 + i % 9) * sqrt(ring_scale),
			"life": life, "max_life": life})

func spawn_fx_burst(pos: Vector3, color: Color, count: int, size_s: float = 0.35, life: float = 0.45) -> void:
	if not _arena_live():
		return
	# 龙翼突进仅在释放帧发出这次特效，无投射物。
	if count == 18 and is_equal_approx(size_s, 0.42):
		for f in fighters:
			if not _live(f) or f.char_id != CombatIds.CHAR_CHATGPT or f.state_name != "dodge":
				continue
			if f.cast_slot == CombatIds.SLOT_E and f.cast_fired and pos.is_equal_approx(f.global_position + Vector3.UP):
				spawn_skill_cast_burst(f, CombatIds.CHAR_CHATGPT, CombatIds.SLOT_E)
				return
	for i in range(count):
		var m := MeshInstance3D.new()
		var sp := SphereMesh.new()
		sp.radius = size_s * randf_range(0.5, 1.1)
		sp.height = sp.radius * 2.0
		sp.radial_segments = 6; sp.rings = 4
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = color
		m.mesh = sp; m.material_override = mat
		m.position = pos
		add_child(m)
		fx_particles.append({
			"node": m, "mat": mat,
			"vel": Vector3(randf_range(-7.5, 7.5), randf_range(1.5, 8.5), randf_range(-7.5, 7.5)),
			"life": life * randf_range(0.7, 1.25), "max_life": life,
		})

func spawn_shockwave(pos: Vector3, color: Color, max_r: float, duration: float = 0.42) -> void:
	if not _arena_live():
		return
	var m := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.72; tm.outer_radius = 1.0
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(color.r, color.g, color.b, 0.9)
	m.mesh = tm; m.material_override = mat
	m.position = pos
	m.scale = Vector3(0.4, 0.25, 0.4)
	add_child(m)
	shockwaves.append({"node": m, "mat": mat, "age": 0.0, "dur": duration, "max_r": max_r})

func spawn_slash_arc(pos: Vector3, yaw: float, color: Color, heavy: bool) -> void:
	if not _arena_live():
		return
	VfxLib.spawn_melee_slash(self, pos, yaw, 4 if heavy else 1, heavy, _is_low_perf())
	if heavy:
		VfxLib.spawn_sword_slash_arc(self, pos, yaw, color, true, false, _is_low_perf())
	var m := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 1.15 if heavy else 0.75
	tm.outer_radius = 1.55 if heavy else 0.98
	tm.rings = 32; tm.ring_segments = 6
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(color.r, color.g, color.b, 0.88)
	m.mesh = tm; m.material_override = mat
	m.position = pos
	m.rotation = Vector3(randf_range(-0.3, 0.3), yaw, 0.35 if heavy else -0.25)
	m.scale = Vector3(1.0, 0.14, 1.0)
	add_child(m)
	slash_arcs.append({"node": m, "mat": mat, "age": 0.0, "dur": 0.20})

func _popup_fan_axis() -> Vector3:
	# 沿镜头水平右方向展开扇面，任意机位下左右交错都落在屏幕横向。
	if _live(camera):
		var cam_x := camera.global_transform.basis.x
		cam_x.y = 0.0
		if cam_x.length_squared() > 0.0001:
			return cam_x.normalized()
	return Vector3.RIGHT

func _popup_lateral_busy(lateral: float) -> bool:
	for d in dmg_labels:
		if absf(float(d["lateral"]) - lateral) > 0.01:
			continue
		var t := float(d["age"]) / maxf(0.05, float(d["dur"]))
		# 只避让仍贴近出字点、还清晰可见的旧字；已飘到高处的旧字不占位。
		if t < 0.45:
			return true
	return false

func _next_popup_slot() -> int:
	var now := Time.get_ticks_msec()
	var rapid := now - _popup_last_spawn_ms <= POPUP_FAN_RESET_MSEC
	var count: int = POPUP_FAN_OFFSETS.size()
	if dmg_labels.is_empty():
		_popup_slot_idx = 0
	elif not rapid:
		# 新一轮出字重新从扇面外侧起扇；目标扇位仍有旧字时顺延，避免叠字。
		var probe := 0
		while probe < count and _popup_lateral_busy(float(POPUP_FAN_OFFSETS[probe])):
			probe += 1
		_popup_slot_idx = probe % count
	var slot: int = _popup_slot_idx % count
	_popup_slot_idx = (_popup_slot_idx + 1) % count
	_popup_last_spawn_ms = now
	return slot

func _register_popup(lb: Label3D, d: Dictionary) -> void:
	# 同时活跃飘字上限：超限回收最旧节点，杜绝群殴叠字掉帧与 ObjectDB 残留。
	while dmg_labels.size() >= POPUP_MAX_ACTIVE:
		var oldest: Dictionary = dmg_labels.pop_front()
		_retire_fx(oldest.get("node"))
	dmg_labels.append(d)
	_apply_popup_pose(lb, d)

func _retire_fx(node: Variant) -> void:
	if not is_instance_valid(node):
		return
	if node.get_parent() == null:
		node.free()
	elif not _exiting and node.get_parent() == self and not node.is_queued_for_deletion():
		node.hide()
		node.queue_free()

func _clear_popups() -> void:
	for d in dmg_labels:
		_retire_fx(d.get("node"))
	dmg_labels.clear()
	_popup_slot_idx = 0
	_popup_last_spawn_ms = -100000

func _clear_round_fx() -> void:
	_clear_popups()
	for effects in [fx_particles, shockwaves, slash_arcs]:
		for effect in effects:
			_retire_fx(effect.get("node"))
		effects.clear()

func _apply_popup_pose(lb: Label3D, d: Dictionary) -> void:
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

func spawn_status_text(pos: Vector3, message: String, tint: Color) -> void:
	if not _arena_live():
		return
	var lb := Label3D.new()
	lb.text = message
	lb.font_size = 80
	lb.outline_size = 22
	lb.outline_modulate = Color(0.0, 0.0, 0.0, 1.0)
	lb.pixel_size = POPUP_PIXEL_SIZE
	lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lb.no_depth_test = true
	lb.render_priority = 13
	lb.modulate = tint
	add_child(lb)
	var slot := _next_popup_slot()
	var lateral: float = float(POPUP_FAN_OFFSETS[slot])
	var right := _popup_fan_axis()
	var origin := pos + Vector3.UP * 3.05
	lb.position = origin + right * lateral
	_register_popup(lb, {
		"node": lb, "age": 0.0, "dur": 0.88,
		"origin": origin, "right": right,
		"lateral": lateral, "drift": 0.20, "rise": 1.40,
		"base_color": tint,
		"pop_amp": 0.22, "pop_damp": 10.0, "pop_freq": 20.0,
		"flash": 0.0, "flash_color": tint,
	})

func spawn_damage_text(pos: Vector3, amount: int, heavy: bool, is_ban: bool) -> void:
	if not _arena_live():
		return
	# 三级伤害分级：<70 普攻白字；70–139 重击/技能金橙；>=140 高爆发/大招/破阵炽金红。
	var tier := 0
	if amount >= POPUP_DAMAGE_BURST_MIN:
		tier = 2
	elif amount >= POPUP_DAMAGE_HEAVY_MIN or heavy or is_ban:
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
	lb.pixel_size = POPUP_PIXEL_SIZE
	lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lb.no_depth_test = true
	lb.render_priority = priority
	lb.modulate = color
	add_child(lb)
	var slot := _next_popup_slot()
	var lateral: float = float(POPUP_FAN_OFFSETS[slot])
	var right := _popup_fan_axis()
	lb.position = pos + right * lateral
	_register_popup(lb, {
		"node": lb, "age": 0.0, "dur": dur,
		"origin": pos, "right": right,
		"lateral": lateral, "drift": drift, "rise": rise,
		"tier": tier, "base_color": color,
		"pop_amp": pop_amp, "pop_damp": pop_damp, "pop_freq": pop_freq,
		"flash": flash, "flash_color": flash_color,
	})

func add_screen_shake(v: float) -> void:
	if not is_finite(v) or not AudioManager.camera_shake_enabled:
		return
	shake_amount = minf(1.0, maxf(shake_amount, v))

func on_fighter_perfect_dodge(f: FighterController) -> void:
	if not _arena_live() or not _live(f):
		return
	var human_duel := GameState.match_format == GameState.MatchFormat.DUEL_1V1 and not f.is_ai
	if f.is_local_player or human_duel:
		trigger_hitstop(0.055)
	if is_instance_valid(hud):
		hud.push_event("⚡ %s 触发极限闪避！" % GameState.get_char(f.char_id)["short"], Color("#78F2FF"))

func _allows_global_slowmo() -> bool:
	return (not _lan_match and GameState.mode not in [GameState.GameMode.LAN_HOST, GameState.GameMode.LAN_CLIENT]
		and fighters.size() == 2 and GameState.match_format == GameState.MatchFormat.DUEL_1V1)

func trigger_hitstop(dur: float) -> void:
	if _allows_global_slowmo() and is_finite(dur) and dur > 0.0:
		hitstop_timer = maxf(hitstop_timer, dur)

func trigger_local_hitstop(attacker: FighterController, victim: FighterController, profile: Dictionary) -> void:
	if not is_match_running():
		return
	var local := Feel.get_local_hitstop_profile(profile)
	var duration := float(local.local_hitstop)
	if duration <= 0.0:
		return
	var attacker_alive := _live(attacker) and not attacker.is_dead and attacker.hp > 0.0
	var victim_alive := _live(victim) and not victim.is_dead and victim.hp > 0.0
	if not attacker_alive and not victim_alive:
		return
	var rate := float(local.local_time_scale)
	var crit := bool(local.black_flash_crit)
	var flash := float(profile.get("flash_strength", 0.9))
	if attacker_alive:
		attacker.apply_local_hitstop(duration, rate, crit, flash)
	if victim_alive and victim != attacker:
		victim.apply_local_hitstop(duration, rate, crit, flash)
	if crit:
		if victim_alive:
			var slash_yaw := attacker.rotation.y if attacker_alive else victim.rotation.y
			VfxLib.spawn_sword_slash_arc(self, victim.global_position + Vector3.UP * 1.15, slash_yaw, Color(1.0, 0.18, 0.14), true, true, _is_low_perf())
		if is_instance_valid(screen_fx) and not screen_fx.is_queued_for_deletion():
			screen_fx.trigger_chromatic(4.8, Feel.BLACK_FLASH_CHROMATIC_SECONDS)
		if GameState.mode != GameState.GameMode.TRAINING:
			trigger_hitstop(minf(duration, MAX_IMPACT_HITSTOP))

func _on_shake_changed(enabled: bool) -> void:
	# 设置面板打开时战斗可能已暂停，立即撤销镜头效果。
	if not enabled:
		shake_amount = 0.0
		_fov_peak = 0.0
		_fov_punch = 0.0
		_push = Vector3.ZERO
		_fov_release_at = 0
		if _live(camera):
			camera.fov = base_fov

func trigger_fov_punch(delta_fov: float) -> void:
	if not _arena_live() or not _live(camera) or not is_finite(delta_fov):
		return
	if not AudioManager.camera_shake_enabled:
		_on_shake_changed(false)
		return
	# 忽略旧的出招拉远请求，只在命中或领域展开时推近。
	if delta_fov >= 0.0 or delta_fov > _fov_punch:
		return
	_fov_peak = delta_fov
	_fov_release_at = Time.get_ticks_msec()
	_update_fov()

func _update_fov() -> void:
	if not _live(camera):
		return
	if not AudioManager.camera_shake_enabled:
		_on_shake_changed(false)
		return
	# 用真实时间消除顿帧影响，KO 慢放结束后再回弹。
	var elapsed := Time.get_ticks_msec() - _fov_release_at
	_fov_punch = _fov_peak * (1.0 - smoothstep(0.0, float(FOV_RELEASE_MS), float(elapsed)))
	camera.fov = clampf(base_fov + _fov_punch, base_fov - 6.0, base_fov + 2.0)

func spawn_dust_ring(pos: Vector3, color: Color = Color(0.76, 0.82, 0.92), max_r: float = 2.8) -> void:
	if not _arena_live():
		return
	var m := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.55; tm.outer_radius = 0.95
	tm.rings = 24; tm.ring_segments = 6
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(color.r, color.g, color.b, 0.45)
	m.mesh = tm; m.material_override = mat
	m.position = Vector3(pos.x, maxf(0.08, pos.y), pos.z)
	m.scale = Vector3(0.35, 0.16, 0.35)
	add_child(m)
	shockwaves.append({"node": m, "mat": mat, "age": 0.0, "dur": 0.34, "max_r": max_r})

func _update_fx(delta: float) -> void:
	if not _arena_live():
		return
	for i in range(fx_particles.size() - 1, -1, -1):
		var p := fx_particles[i]
		p["life"] = float(p["life"]) - delta
		if float(p["life"]) <= 0.0 or not _live(p["node"]):
			_retire_fx(p["node"])
			fx_particles.remove_at(i)
			continue
		var m: MeshInstance3D = p["node"]
		var v: Vector3 = p["vel"]; v.y -= 14.0 * delta; p["vel"] = v
		m.position += v * delta
		var t := float(p["life"]) / float(p["max_life"])
		m.scale = Vector3.ONE * t
		p["mat"].albedo_color.a = t
	for i in range(shockwaves.size() - 1, -1, -1):
		var s := shockwaves[i]
		s["age"] = float(s["age"]) + delta
		var t := float(s["age"]) / maxf(0.0001, float(s["dur"]))
		if t >= 1.0 or not _live(s["node"]):
			_retire_fx(s["node"])
			shockwaves.remove_at(i)
			continue
		var m: MeshInstance3D = s["node"]
		var r := lerpf(0.6, float(s["max_r"]), 1.0 - pow(1.0 - t, 3.0))
		m.scale = Vector3(r, 0.25, r)
		s["mat"].albedo_color.a = (1.0 - t) * 0.9
	for i in range(slash_arcs.size() - 1, -1, -1):
		var a := slash_arcs[i]
		a["age"] = float(a["age"]) + delta
		var t := float(a["age"]) / maxf(0.0001, float(a["dur"]))
		if t >= 1.0 or not _live(a["node"]):
			_retire_fx(a["node"])
			slash_arcs.remove_at(i)
			continue
		var m: MeshInstance3D = a["node"]
		m.scale = Vector3(1.0 + t * 0.85, 0.14, 1.0 + t * 0.85)
		a["mat"].albedo_color.a = (1.0 - t) * 0.9
	for i in range(dmg_labels.size() - 1, -1, -1):
		var d := dmg_labels[i]
		var lb = d.get("node")
		var age := float(d["age"]) + delta
		d["age"] = age
		if age >= float(d["dur"]) or not _live(lb):
			_retire_fx(lb)
			dmg_labels.remove_at(i)
			continue
		_apply_popup_pose(lb as Label3D, d)

func _on_fighter_defeated(loser: FighterController) -> void:
	if not _arena_live() or not _live(loser) or not _live(hud) or not _live(p1) or match_state in ["over", "ko"]:
		return
	var alive: Array[FighterController] = []
	var alive_teams: Array[int] = []
	for f in fighters:
		if _live(f) and not f.is_dead:
			alive.append(f)
			if f.team_id not in alive_teams:
				alive_teams.append(f.team_id)
	var finished := (alive_teams.size() <= 1) if GameState.match_format == GameState.MatchFormat.TEAM_2V2 else (alive.size() <= 1)
	if not finished:
		var loser_name := str(GameState.get_char(loser.char_id)["short"])
		hud.show_banner("%s 退场！" % loser_name, Color(1.0, 0.45, 0.40), 1.1)
		if hud != null and hud.has_method("push_event"):
			hud.push_event("%s 退场！" % loser_name, Color("#ff6b61"))
		return
	if _live(settings_panel):
		settings_panel.close_panel()
	_clear_local_virtual_move()
	_clear_spectate()
	if alive.is_empty():
		match_state = "over"
		_show_match_result("平局", "", "平")
		return
	_winner = alive[0]
	_ko_loser = loser
	if hud != null and hud.has_method("push_event"):
		hud.push_event("%s 击倒 %s！" % [GameState.get_char(_winner.char_id)["short"], GameState.get_char(loser.char_id)["short"]], Color("#ff6b61"))
	if _winner.team_id == p1.team_id:
		GameState.round_wins_p1 += 1
	else:
		GameState.round_wins_p2 += 1
	_sync_score()
	match_state = "ko"
	AudioManager.play_ko_impact()
	_ko_started = Time.get_ticks_msec()
	if _allows_global_slowmo():
		hitstop_timer = 0.0
		Engine.time_scale = 0.22
		AudioManager.set_ko_slowmo(true)
	_duck_bgm(true)
	add_screen_shake(0.45)
	trigger_fov_punch(-5.5)
	# KO 终结瞬间：轻微全屏冲击波 + 径向模糊（以倒地方屏幕 UV 为圆心）。
	if is_instance_valid(screen_fx):
		var ko_uv := _world_to_screen_uv(loser.global_position + Vector3.UP * 1.0)
		screen_fx.trigger_shockwave(ko_uv, 0.55, 0.05, 0.025)
		screen_fx.trigger_radial_blur(ko_uv, 0.045, 0.36)
	_fov_release_at = _ko_started + 1100
	if hud.has_method("set_cinematic_ko"):
		hud.set_cinematic_ko(true)
	for f in alive:
		f.set_physics_process(false)
		f.stop_round_actions()
		f.invuln_timer = 10.0
	_clear_attacks()
	hud.clear_domain_badges()
	hud.update_domain_clash(false, "", "", Color.WHITE, Color.WHITE, 0.0, 0.0)

func _clear_attacks() -> void:
	# take_hit() 可在弹体自身的 _process 中同步触发 KO，不能在此 free() 正在执行的弹体。
	for child in get_children():
		if child is Projectile and not child.is_queued_for_deletion():
			child.hide()
			child.queue_free()
	rain_timers.clear()
	if _live(domain_overlay):
		domain_overlay.cancel_all()
	if _live(domain_cutin):
		domain_cutin.stop_cutin()
		domain_cutin._stop_banner_only()
	_set_cutin_dim(false)

func _sync_score() -> void:
	if hud.has_method("set_round_score"):
		hud.set_round_score(GameState.round_wins_p1, GameState.round_wins_p2, _to_win)
	# 四人 HUD 不绘制计分圆点，队战比分放在场地栏。
	if _to_win > 1 and GameState.match_format == GameState.MatchFormat.TEAM_2V2:
		var stage: Dictionary = GameState.STAGE_META.get(arena_builder.current_stage_id, {})
		hud.set_stage_label(stage.get("name", arena_builder.current_stage_id), "2v2  %d : %d" % [GameState.round_wins_p1, GameState.round_wins_p2])

func _restore_normal_speed() -> void:
	hitstop_timer = 0.0
	if _allows_global_slowmo():
		Engine.time_scale = 1.0
	if _live(AudioManager):
		AudioManager.set_ko_slowmo(false)

func _show_round_intro(number: int) -> void:
	if GameState.mode == GameState.GameMode.TRAINING:
		return
	var stage: Dictionary = GameState.STAGE_META.get(arena_builder.current_stage_id, {})
	var subtitle := _format_label + " · " + ("第一局" if number == 1 else "第 %d 局" % number)
	if _to_win > 1 and maxi(GameState.round_wins_p1, GameState.round_wins_p2) == _to_win - 1:
		subtitle = "赛点局 · 一决胜负"
	hud.show_stage_intro(stage.get("name", arena_builder.current_stage_id), subtitle)


func _reset_field() -> void:
	if not _arena_live() or not _live(arena_builder) or not _live(hud):
		return
	_clear_spectate()
	_clear_attacks()
	_clear_round_fx()
	if is_instance_valid(screen_fx):
		screen_fx.clear_all()
	_update_domain_gameplay(0.0)
	clash_tick_timer = 0.0
	gemini_node_timer = 0.0
	claude_pulse_timer = 0.0
	_on_shake_changed(false)
	_restore_normal_speed()
	# build_stage 将旧场地留到帧末删除，重建前即停收旧掩体的破坏信号。
	for prop in arena_builder.destructibles:
		if is_instance_valid(prop) and prop.prop_broken.is_connected(_on_stage_prop_broken):
			prop.prop_broken.disconnect(_on_stage_prop_broken)
	arena_builder.build_stage(arena_builder.current_stage_id)
	_sync_stage_fireflies()
	_connect_stage_props()
	var spawns := arena_builder.get_spawn_points()
	if GameState.mode == GameState.GameMode.TRAINING:
		_apply_training_spot(spawns)
	var present := get_fighters()
	for f in present:
		f.set_physics_process(false)
		f.global_position = spawns[f.fighter_slot % spawns.size()]
		f.is_dead = false
		f.hp = f.max_hp
	for f in present:
		f.opponent = _pick_initial_enemy(f)
		f.reset_for_new_round(f.global_position, f.opponent.global_position if f.opponent != null else Vector3.ZERO)
	for ai in ai_controllers:
		if _live(ai):
			ai.reset_timers()
	_winner = null
	_ko_loser = null
	_update_camera(0.0, true)

func _tick_ko() -> void:
	var elapsed := Time.get_ticks_msec() - _ko_started
	if elapsed < 1100:
		if _allows_global_slowmo():
			Engine.time_scale = lerpf(0.22, 1.0, smoothstep(950.0, 1100.0, float(elapsed)))
		return
	_restore_normal_speed()
	_duck_bgm(false)
	if hud.has_method("set_cinematic_ko"):
		hud.set_cinematic_ko(false)
	if maxi(GameState.round_wins_p1, GameState.round_wins_p2) < _to_win:
		match_state = "intro"
		intro_timer = 1.6
		_reset_field()
		var number := 1 + GameState.round_wins_p1 + GameState.round_wins_p2
		GameState.current_round_num = number
		var banner := "第 %d 回合" % number
		if number == 2 * _to_win - 1:
			banner += " · 决胜！"
		hud.show_banner(banner, Color(1.0, 0.86, 0.25), 1.4)
		_show_round_intro(number)
		return
	match_state = "over"
	var winner := _winner
	if not _live(winner) or not _live(camera) or not _live(get_local_fighter()):
		return
	var offset := camera.global_position - winner.global_position
	_orbit_angle = atan2(offset.x, offset.z)
	if _live(lock_reticle):
		lock_reticle.hide()
	for f in fighters:
		if _live(f) and not f.is_dead:
			f.play_victory()
	var me := get_local_fighter()
	var won := winner == me or GameState.are_allies(winner.team_id, me.team_id, GameState.match_format)
	var win_text := "VICTORY!" if won else "K.O. — 败北"
	var sub_txt := "%s 获胜！" % GameState.get_char(winner.char_id)["name"]
	if GameState.match_format == GameState.MatchFormat.TEAM_2V2:
		sub_txt = "队伍 %d 获胜！" % (winner.team_id + 1)
	if _to_win > 1:
		sub_txt += "  %d : %d" % [GameState.round_wins_p1, GameState.round_wins_p2]
	_show_match_result(win_text, sub_txt, "胜" if won else "负")

func _orbit_winner(delta: float) -> void:
	if not is_finite(delta) or delta <= 0.0 or not _live(_winner) or not _winner.global_position.is_finite():
		return
	_orbit_angle = wrapf(_orbit_angle + deg_to_rad(22.0) * delta, -PI, PI)
	var focus := _winner.global_position + Vector3.UP * 1.3
	var offset := Vector3(sin(_orbit_angle) * 3.8, 0.55, cos(_orbit_angle) * 3.8)
	var blend := 1.0 - exp(-3.5 * delta)
	cam_current_look = cam_current_look.lerp(focus, blend)
	cam_current_pos = cam_current_pos.lerp(focus + offset, blend)
	_place_camera(focus, Vector3.ZERO, get_arena_radius() + 1.8)

func _queue_match_history(me: FighterController, result: String) -> void:
	if _history_queued or result.is_empty() or match_state != "over":
		return
	if Engine.is_editor_hint() or get_tree().current_scene != self or scene_file_path != "res://scenes/Arena.tscn":
		return
	if GameState.mode not in [GameState.GameMode.VS_AI, GameState.GameMode.LAN_HOST, GameState.GameMode.LAN_CLIENT]:
		return
	var enemies := PackedStringArray()
	for f in fighters:
		if f != me and not GameState.are_allies(f.team_id, me.team_id, GameState.match_format):
			enemies.append(GameState.get_char(f.char_id)["name"])
	var stage_id := arena_builder.current_stage_id
	var diff := "局域网"
	if GameState.mode == GameState.GameMode.VS_AI:
		diff = MainMenu.ROSTER_DIFF_NAMES[clampi(GameState.ai_difficulty, 0, MainMenu.ROSTER_DIFF_NAMES.size() - 1)]
	var entry := {
		"result": result, "player_char": GameState.get_char(me.char_id)["name"],
		"enemy_char": "、".join(enemies), "stage_name": GameState.STAGE_META.get(stage_id, {}).get("name", stage_id),
		"format_label": _format_label, "diff_name": diff, "duration_sec": match_time,
		"max_combo": me.max_combo_reached, "damage_dealt": me.total_damage_dealt, "domains": me.domains_cast_count,
		"rank": _compute_history_rank(me, result), "rule_tag": _history_rule_tag(),
	}
	_history_queued = true
	_save_match.call_deferred(entry)

# 复用 MatchHistory 单源评级公式，消除 ArenaMain 与 HUD 双份权重漂移。
func _compute_history_rank(me: FighterController, result: String) -> String:
	if not is_instance_valid(me):
		return ""
	var has_hp := me.max_hp > 0.0
	var hp_ratio := clampf(me.hp / me.max_hp, 0.0, 1.0) if has_hp else 0.0
	return HistoryStore.compute_result_rank(result, has_hp, hp_ratio, me.max_combo_reached, float(roundi(me.total_damage_dealt)), me.domains_cast_count)

func _history_rule_tag() -> String:
	var domain_tag := "封闭" if GameState.domain_barrier_mode == GameState.DomainBarrierMode.CLOSED else "开放"
	var scale_tag := "1×" if GameState.arena_scale_mode == GameState.ArenaScaleMode.STANDARD else "4.5×"
	return domain_tag + "·" + scale_tag

static func _save_match(entry: Dictionary) -> void:
	var err := HistoryStore.record_match(entry)
	if err != OK:
		push_warning("战绩保存失败 %s" % error_string(err))

func _show_match_result(title: String, sub: String, result: String = "") -> void:
	_clear_spectate()
	_clear_local_virtual_move()
	var me := get_local_fighter()
	var stats := {"match_time": match_time}
	if is_instance_valid(me):
		stats["max_combo"] = me.max_combo_reached
		stats["damage_dealt"] = roundi(me.total_damage_dealt)
		stats["domain_count"] = me.domains_cast_count
		_queue_match_history(me, result)
	stats["winner_char_id"] = _winner.char_id if result in ["胜", "负"] and is_instance_valid(_winner) else ""
	hud.show_result(title, sub, stats)

func _on_peer_left(_id: int) -> void:
	if not _arena_live() or not _live(hud):
		return
	match_state = "over"
	_clear_attacks()
	for f in get_fighters():
		f.stop_round_actions()
		f.set_physics_process(false)
	_clear_spectate()
	_clear_local_virtual_move()
	_winner = null
	_ko_loser = null
	_restore_normal_speed()
	_duck_bgm(false)
	if _live(settings_panel):
		settings_panel.close_panel()
	_show_match_result("对手已断开连接", "点击返回大厅重新建房或单人开打")

func _on_lan_rematch_started(_p1_char: String, _p2_char: String) -> void:
	if not _arena_live() or not NetworkManager.is_lan_active() or NetworkManager.is_hosting:
		return
	_clear_spectate()
	get_tree().paused = false
	_restore_normal_speed()
	get_tree().reload_current_scene()

func _disconnect_match_signals() -> void:
	if is_instance_valid(NetworkManager):
		if NetworkManager.peer_disconnected_game.is_connected(_on_peer_left):
			NetworkManager.peer_disconnected_game.disconnect(_on_peer_left)
		if NetworkManager.start_match_signal.is_connected(_on_lan_rematch_started):
			NetworkManager.start_match_signal.disconnect(_on_lan_rematch_started)
	# 使用连接时的原始 Callable，包含 hp_changed.bind(f) 和 HUD 的兼容信号。
	# 只处理本场子树发往 Arena 的连接，保留外部观察者及子节点自己的清理逻辑。
	for link in get_incoming_connections():
		var event: Signal = link["signal"]
		var source := event.get_object() as Node
		var callback: Callable = link["callable"]
		if is_instance_valid(source) and is_ancestor_of(source) and event.is_connected(callback):
			event.disconnect(callback)

func _exit_tree() -> void:
	_exiting = true
	_restore_normal_speed()
	_disconnect_match_signals()
	if _entry_fade != null and _entry_fade.is_valid():
		_entry_fade.kill()
	_entry_fade = null
	# 子节点已先离树。不要再触发领域结算、操作相机、重建 HUD 或逐个释放仍挂在父节点下的子树。
	# 弹体、独立命中特效和子 Timer 都由父节点递归销毁。
	rain_timers.clear()
	_clear_round_fx()
	if is_instance_valid(screen_fx):
		screen_fx.clear_all()
	_domain_trapped_ids.clear()
	_domain_wall_last_fx_frame.clear()
	_domain_overload_ids.clear()
	_hp_watch_prev.clear()
	_winner = null
	_ko_loser = null
	_spectate_target = null
	soft_lock_target = null
	_last_unlocked_target = null
	_reticle_mat = null
	# 第一人称隐藏的头模在退场前务必恢复，避免角色以隐形状态进入下一场景。
	if _fp_hidden_fighter != null and is_instance_valid(_fp_hidden_fighter) and is_instance_valid(_fp_hidden_fighter.model_root):
		_fp_hidden_fighter.model_root.visible = true
	_fp_hidden_fighter = null
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# 只兜底回收本场创建、已失去父节点的对象，已被重新挂载的节点归新父节点管理。
	var owned := [arena_builder, domain_overlay, domain_cutin, screen_fx, camera, lock_reticle,
		_reticle_diamond, _reticle_ring, _stage_fireflies, settings_panel, hud]
	if is_instance_valid(hud):
		owned.append(hud.keybind_panel)
		owned.append(hud.camera_settings_panel)
	owned.append_array(fighters)
	owned.append_array(ai_controllers)
	for node in owned:
		if is_instance_valid(node) and node.get_parent() == null and not node.is_inside_tree():
			node.free()
	fighters.clear()
	ai_controllers.clear()
	p1 = null
	p2 = null
	p2_ai = null
	camera = null
	lock_reticle = null
	_reticle_diamond = null
	_reticle_ring = null
	_stage_fireflies = null
	arena_builder = null
	domain_overlay = null
	domain_cutin = null
	screen_fx = null
	settings_panel = null
	hud = null
	clear_combat_caches()
	_duck_bgm(false)
	if is_inside_tree():
		get_tree().paused = false

func _restart_match() -> void:
	if not _arena_live():
		return
	_clear_spectate()
	get_tree().paused = false
	_restore_normal_speed()
	if NetworkManager.is_lan_active() and NetworkManager.is_hosting:
		NetworkManager.host_start_match()
	get_tree().reload_current_scene()

func _return_to_menu() -> void:
	if not _arena_live():
		return
	get_tree().paused = false
	NetworkManager.close_connection()
	_restore_normal_speed()
	get_tree().change_scene_to_file("res://scenes/MainMenu.tscn")
