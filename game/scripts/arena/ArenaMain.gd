extends Node3D
class_name ArenaMain
## 竞技场负责场景装配、输入、每帧调度和离场清理。
## main/ 下的静态函数直接读写本场状态，不保留场景引用或另建节点树。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const SkillKits = preload("res://scripts/fighter/SkillKits.gd")
const VfxLib = preload("res://scripts/combat/VfxLibrary.gd")
const Cc0Anims = preload("res://scripts/combat/Cc0AnimLoader.gd")
const ScreenFxLayer = preload("res://scripts/combat/ScreenFxLayer.gd")

const Targeting = preload("res://scripts/arena/main/ArenaTargeting.gd")
const Spectator = preload("res://scripts/arena/main/ArenaSpectator.gd")
const CameraRig = preload("res://scripts/arena/main/ArenaCameraRig.gd")
const Training = preload("res://scripts/arena/main/ArenaTraining.gd")
const DomainBarrier = preload("res://scripts/arena/main/ArenaDomainBarrier.gd")
const DomainFlow = preload("res://scripts/arena/main/ArenaDomainFlow.gd")
const Projectiles = preload("res://scripts/arena/main/ArenaProjectiles.gd")
const CombatFx = preload("res://scripts/arena/main/ArenaCombatFx.gd")
const Popups = preload("res://scripts/arena/main/ArenaPopups.gd")
const HitFeedback = preload("res://scripts/arena/main/ArenaHitFeedback.gd")
const MatchFlow = preload("res://scripts/arena/main/ArenaMatchFlow.gd")

var screen_fx: ScreenFxLayer = null

var _stage_fireflies: Node3D
var _firefly_stage := ""
var _exiting := false
var _is_headless := false
var _is_mobile := false
var _local_fighter: FighterController = null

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
var _next_lan_vitals_ms := 0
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
	_is_headless = DisplayServer.get_name() == "headless"
	_is_mobile = OS.has_feature("mobile")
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
	if not _is_headless and not _is_low_perf():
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
	if _is_headless:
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
	_local_fighter = null
	var is_lan := NetworkManager.is_lan_active()
	var spawns := arena_builder.get_spawn_points()
	var roster := GameState.get_match_roster()
	# 兼容单人直接切入训练场/VS_AI，确保 slot 0 为本地玩家、slot 1..N 为对手/队友
	if roster.is_empty():
		roster = [
			{"slot": 0, "char_id": GameState.get_slot_char(0), "team": 0, "peer_id": 1, "is_ai": false,
				"barrier_mode": GameState.get_slot_domain_barrier(0), "ai_difficulty": GameState.get_slot_ai_difficulty(0)},
			{"slot": 1, "char_id": GameState.get_slot_char(1), "team": 1, "peer_id": 0, "is_ai": true,
				"barrier_mode": GameState.get_slot_domain_barrier(1), "ai_difficulty": GameState.get_slot_ai_difficulty(1)},
		]
	var local_peer_id := multiplayer.get_unique_id() if is_lan else 1
	for i in range(roster.size()):
		var entry: Dictionary = roster[i]
		var slot: int = int(entry.get("slot", i))
		var cid: String = str(entry.get("char_id", GameState.get_slot_char(slot)))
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
		f.owner_peer_id = peer_id
		f.domain_barrier_mode = int(entry.get("barrier_mode", GameState.get_slot_domain_barrier(slot)))
		f.net_target_pos = f.global_position
		f.net_target_yaw = f.rotation.y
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
		if is_local:
			_local_fighter = f

		# 联机局内仅房主创建并驱动 AI，客机只同步房主的 AI 状态与招式；每个 AI 槽位采用独立难度。
		if is_ai_slot and (not is_lan or NetworkManager.is_hosting):
			var ai := FighterAI.new()
			add_child(ai)
			var slot_diff: int = 0 if GameState.mode == GameState.GameMode.TRAINING else int(entry.get("ai_difficulty", GameState.get_slot_ai_difficulty(slot)))
			ai.setup(f, slot_diff)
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

func _on_stage_prop_broken(prop: Node3D, pos: Vector3, kind: String, _drop: String) -> void:
	if not _arena_live() or not _live(prop):
		return
	var is_core := (kind == "cooling_core")
	spawn_shockwave(pos + Vector3(0, 0.3, 0), Color(1.0, 0.44, 0.22) if is_core else Color(0.32, 0.88, 1.0), 8.5 if is_core else 5.2)
	spawn_fx_burst(pos + Vector3(0, 1.2, 0), Color(1.0, 0.56, 0.24) if is_core else Color(0.42, 0.90, 1.0), 20, 0.45, 0.55)
	if is_core:
		add_screen_shake(0.42)
		# 联机局内散热核心爆炸的过载/伤害由房主权威结算，客机只播特效，杜绝双端过载状态漂移。
		if NetworkManager.is_lan_active() and not NetworkManager.is_hosting:
			return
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
	HitFeedback.on_fighter_hp_changed_direction(self, hp, max_hp, victim)

func get_local_fighter() -> FighterController:
	if _live(_local_fighter) and _local_fighter.is_local_player:
		return _local_fighter
	for f in fighters:
		if _live(f) and f.is_local_player:
			_local_fighter = f
			return f
	_local_fighter = null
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

func _on_air_charges_changed(jumps_left: int, max_jumps: int, air_dashes_left: int, max_air_dashes: int) -> void:
	if _live(hud) and hud.has_method("update_air_charges"):
		hud.update_air_charges(jumps_left, max_jumps, air_dashes_left, max_air_dashes)

func get_arena_radius() -> float:
	# 优先取当前舞台实际构建半径（标准舞台约 25.0~28.0m，超大场约 53m），缺失时回退 GameState helper / 常量。
	if arena_builder != null and is_instance_valid(arena_builder):
		var built_r := float(arena_builder.arena_radius)
		if is_finite(built_r) and built_r > 0.0:
			return built_r
	if GameState.has_method("get_active_arena_radius"):
		return maxf(1.0, float(GameState.call("get_active_arena_radius")))
	return float(GameState.ARENA_RADIUS)

# ---- 设置面板、鼠标捕获与触控 ----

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
	if not _is_headless:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	panel.open_panel()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_window_focused = false
		_mouse_capture_armed = false
		_release_mouse_capture()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_window_focused = true

func _can_capture_mouse_context() -> bool:
	if not _arena_live() or _is_headless:
		return false
	if _is_mobile or GameState.is_touch_controls_active():
		return false
	if get_tree() == null or get_tree().current_scene != self:
		return false
	if match_state != "fighting" or not _window_focused:
		return false
	if _touch_settings_or_keybind_open():
		return false
	if _live(hud):
		if hud.help_card_visible():
			return false
		if hud.result_panel != null and hud.result_panel.visible:
			return false
	if _live(domain_cutin) and domain_cutin.is_playing_cutin():
		return false
	return true

func _release_mouse_capture() -> void:
	if not _is_headless and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _sync_mouse_capture() -> void:
	if _is_headless or not _arena_live():
		return
	if get_tree() == null or get_tree().current_scene != self:
		return
	if _mouse_capture_armed and _can_capture_mouse_context() and not Input.is_key_pressed(KEY_ALT):
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func apply_mouse_camera_delta(rel: Vector2) -> void:
	CameraRig.apply_look_delta(self, rel, MOUSE_YAW_SENS, MOUSE_PITCH_SENS)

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
		if _live(hud.keybind_panel) and hud.keybind_panel.visible:
			return true
		if _live(hud.camera_settings_panel) and hud.camera_settings_panel.visible:
			return true
	return false

func _touch_move_blocked() -> bool:
	if match_state != "fighting" or _touch_settings_or_keybind_open():
		return true
	if hud != null and is_instance_valid(hud):
		if hud.help_card_visible():
			return true
		if hud.result_panel != null and hud.result_panel.visible:
			return true
	return false

func _clear_local_virtual_move() -> void:
	var me := get_local_fighter()
	if me != null and is_instance_valid(me) and me.virtual_move_vec != Vector2.ZERO:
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
	CameraRig.apply_look_delta(self, delta, 0.0065, 0.0045)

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

# ---- 逐帧调度 ----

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
	var has_fireflies: bool = stage_id == CombatIds.STAGE_BAMBOO_VALLEY or stage_id == CombatIds.STAGE_STAR_TEMPLE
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
	_sync_match_hud()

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

	MatchFlow.update_clock(self, delta)
	_sync_mouse_capture()
	Targeting.refresh_opponent(self)
	_update_camera(delta)
	_update_fx(delta)
	if match_state == "fighting":
		_update_rain(delta)
		_update_domain_gameplay(delta)
	if match_state == "ko":
		return

	DomainFlow.update_status_fx(self)
	if GameState.mode == GameState.GameMode.TRAINING:
		_tick_training(delta)

func _physics_process(_delta: float) -> void:
	if not _arena_live() or match_state != "fighting":
		return
	# 仅封闭结界需要每物理帧钳制圈内敌人；开放领域不应调用以免 _clear_domain_trap_state 立即清掉 ChatGPT 过载减速。
	if is_domain_active() and not domain_overlay.clash_active and is_domain_closed_barrier():
		_enforce_closed_domain_barrier()
	if GameState.mode == GameState.GameMode.TRAINING and _live(hud) and _live(p1) and _live(p2):
		hud.push_training_frame(p1.get_training_frame_state(), p2.get_training_frame_state())

func _sync_match_hud() -> void:
	var now := Time.get_ticks_msec()
	if NetworkManager.is_hosting or NetworkManager.is_client_connected:
		if now >= _next_lan_badge_ms:
			_next_lan_badge_ms = now + 500
			if hud != null and hud.has_method("set_lan_status_badge"):
				hud.call("set_lan_status_badge", NetworkManager.get_status_badge_text())
		# 房主每 150ms 兜底向全房同步所有角色的权威血蓝/生死/状态，防止任何角色血条或状态漂移。
		if NetworkManager.is_lan_active() and NetworkManager.is_hosting and match_state == "fighting" \
				and now >= _next_lan_vitals_ms and not multiplayer.get_peers().is_empty():
			_next_lan_vitals_ms = now + 150
			for f in fighters:
				if _live(f):
					f.rpc("_rpc_apply_auth_vitals", f.hp, f.mp, f.ult, f.is_dead, f.silence_timer, f.overload_timer, "", Color.WHITE)
	# 战术雷达小地图：50ms（0.05s）节流同步；has_method + call 保护，兼容 HUD 并行接口。
	if now >= _next_minimap_ms:
		_next_minimap_ms = now + 50
		if hud != null and hud.has_method("update_minimap"):
			var arena_r := get_arena_radius()
			var has_domain := domain_overlay != null and is_instance_valid(domain_overlay)
			var dom_active := has_domain and domain_overlay.is_active
			var dom_col := Color(0.35, 0.88, 1.0)
			if dom_active:
				var dom_cid := domain_overlay.active_char_id
				if dom_cid == "" and domain_overlay.owner_fighter != null and is_instance_valid(domain_overlay.owner_fighter):
					dom_cid = str(domain_overlay.owner_fighter.get("char_id"))
				if dom_cid != "":
					dom_col = GameState.get_domain(dom_cid).get("primary", dom_col)
			var domain_info := {
				"active": dom_active,
				"center": get_active_domain_center() if dom_active else Vector3.ZERO,
				"radius": float(domain_overlay.active_radius) if dom_active else GameState.DOMAIN_RADIUS_OPEN,
				"closed": bool(domain_overlay.is_closed_barrier) if dom_active else true,
				"color": dom_col,
			}
			hud.call("update_minimap", arena_r, fighters, get_local_fighter(), domain_info, get_tree().get_nodes_in_group("pickup"))

# ---- 训练场 ----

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
	Training.set_option(self, key, value)

func _track_dummy_hp(hp: float, maximum: float) -> void:
	Training.track_dummy_hp(self, hp, maximum)

func _tick_training(delta: float) -> void:
	Training.tick(self, delta)

func _apply_training_spot(spawns: Array[Vector3]) -> void:
	Training.apply_spot(self, spawns)

func _apply_training_midfield(spawns: Array[Vector3], arena_r: float) -> void:
	Training.apply_midfield(self, spawns, arena_r)

func _is_training_point_clear(p: Vector3, arena_r: float) -> bool:
	return Training.is_point_clear(self, p, arena_r)

func _reset_training() -> void:
	Training.reset(self)

# ---- 选敌与观战 ----

func _pick_initial_enemy(me: FighterController) -> FighterController:
	return Targeting.pick_initial_enemy(self, me)

func _living_enemies(me: FighterController) -> Array[FighterController]:
	return Targeting.living_enemies(self, me)

func _sorted_living_enemies(me: FighterController) -> Array[FighterController]:
	return Targeting.sorted_living_enemies(self, me)

func find_camera_target(me: FighterController, max_angle_deg: float = SOFT_LOCK_CONE_DEG, max_dist: float = SOFT_LOCK_MAX_DIST, exclude: FighterController = null, sticky_target: FighterController = null) -> FighterController:
	return Targeting.find_camera_target(self, me, max_angle_deg, max_dist, exclude, sticky_target)

func get_soft_lock_target(fighter: FighterController = null) -> FighterController:
	return Targeting.get_soft_lock_target(self, fighter)

func _fighter_short_name(f: FighterController) -> String:
	return Targeting.fighter_short_name(f)

func _notify_target_switched(target: FighterController) -> void:
	Targeting.notify_target_switched(self, target)

func cycle_local_target(step: int = 1) -> bool:
	return Targeting.cycle_local_target(self, step)

func handle_local_lock_toggle(me: FighterController) -> void:
	Targeting.handle_local_lock_toggle(self, me)

func _can_spectate_local(me: FighterController) -> bool:
	return Spectator.can_spectate_local(self, me)

func _is_spectate_target_alive() -> bool:
	return Spectator.target_is_alive(self)

func _push_spectator_hint(txt: String) -> void:
	Spectator.push_hint(self, txt)

func _clear_spectate() -> void:
	Spectator.clear_target(self)

func _pick_initial_spectate_target(me: FighterController) -> FighterController:
	return Spectator.pick_initial_target(self, me)

func _update_spectator_state() -> void:
	Spectator.update(self)

func _cycle_spectate_target() -> bool:
	return Spectator.cycle_target(self)

# ---- 视角、碰撞与准星 ----

func get_camera_aim_direction(_from_pos: Vector3 = Vector3.ZERO) -> Vector3:
	return CameraRig.get_camera_aim_direction(self, _from_pos)

func _camera_height_offset() -> float:
	return CameraRig.height_offset()

func _camera_distance_factor() -> float:
	return CameraRig.distance_factor()

func _sync_first_person_model(me: FighterController, hide: bool) -> void:
	CameraRig.sync_first_person_model(self, me, hide)

func _add_reticle_mesh(parent: Node3D, mesh: Mesh, gold: StandardMaterial3D) -> MeshInstance3D:
	return CameraRig.add_reticle_mesh(parent, mesh, gold)

func _create_lock_reticle() -> void:
	CameraRig.create_lock_reticle(self)

func _has_vertical_enemy(me: FighterController) -> bool:
	return CameraRig.has_vertical_enemy(self, me)

func _clear_camera_path(pivot: Vector3, endpoint: Vector3) -> Vector3:
	return CameraRig.clear_path(self, pivot, endpoint)

func _camera_bounds(pos: Vector3, max_radius: float) -> Vector3:
	return CameraRig.bounds(pos, max_radius)

func _place_camera(pivot: Vector3, shake: Vector3, max_radius: float) -> void:
	CameraRig.place_camera(self, pivot, shake, max_radius)

func _update_camera(delta: float, initial: bool = false) -> void:
	CameraRig.update(self, delta, initial)

func _world_to_screen_uv(world_pos: Vector3) -> Vector2:
	return CameraRig.world_to_screen_uv(self, world_pos)

func _orbit_winner(delta: float) -> void:
	CameraRig.orbit_winner(self, delta)

# ---- 结界范围、领域展开与对顶 ----

func is_domain_active() -> bool:
	return _live(domain_overlay) and domain_overlay.is_active

func is_clash_active() -> bool:
	return _live(domain_overlay) and domain_overlay.clash_active

func get_domain_owner() -> Node:
	if is_domain_active() and _live(domain_overlay.owner_fighter):
		return domain_overlay.owner_fighter
	return null

func _game_state_domain_radius(closed: bool) -> float:
	return DomainBarrier.configured_radius(closed)

func get_active_domain_center() -> Vector3:
	return DomainBarrier.get_active_domain_center(self)

func get_active_domain_radius() -> float:
	return DomainBarrier.get_active_domain_radius(self)

func is_domain_closed_barrier() -> bool:
	return DomainBarrier.is_domain_closed_barrier(self)

func _domain_barrier_label(closed: bool) -> String:
	return DomainBarrier.barrier_label(closed)

func _is_enemy_of(caster: Node, target: Node) -> bool:
	return DomainBarrier.is_enemy_of(caster, target)

func _flat_distance(a: Vector3, b: Vector3) -> float:
	return DomainBarrier.flat_distance(a, b)

func is_position_in_domain(pos: Vector3, include_grace: bool = false) -> bool:
	return DomainBarrier.is_position_in_domain(self, pos, include_grace)

func is_enemy_affected_by_domain(caster: Node, target: Node) -> bool:
	return DomainBarrier.is_enemy_affected_by_domain(self, caster, target)

func is_domain_debuff_active_on(target: Node) -> bool:
	return DomainBarrier.is_domain_debuff_active_on(self, target)

func _spawn_domain_portal(caster: FighterController) -> void:
	DomainFlow.spawn_portal(self, caster)

func activate_domain(caster: FighterController, center: Vector3) -> bool:
	return DomainFlow.activate_domain(self, caster, center)

func _capture_initial_domain_enemies(owner_f: FighterController) -> void:
	DomainBarrier.capture_initial_enemies(self, owner_f)

func _clear_domain_trap_state() -> void:
	DomainBarrier.clear_trap_state(self)

func _domain_clear_position(f: FighterController, rim: Vector3, outward: Vector3, radius: float) -> Vector3:
	return DomainBarrier.clear_position(f, rim, outward, radius)

func _enforce_closed_domain_barrier() -> void:
	DomainBarrier.enforce_closed_barrier(self)

func report_clash_damage(attacker: Node, dmg: float) -> void:
	DomainFlow.report_clash_damage(self, attacker, dmg)

func _duck_bgm(active: bool) -> void:
	if active != _bgm_ducked:
		_bgm_ducked = active
		if _live(AudioManager):
			AudioManager.set_bgm_duck(active)

func _update_domain_gameplay(delta: float) -> void:
	DomainFlow.update(self, delta)

func apply_domain_tick(caster: Node, char_id: String = "") -> void:
	DomainFlow.apply_domain_tick(self, caster, char_id)

func apply_domain_collapse(caster: Node, char_id: String = "") -> void:
	DomainFlow.apply_domain_collapse(self, caster, char_id)

func apply_domain_clash_result(defender: Node, challenger: Node, balance: float) -> void:
	DomainFlow.apply_domain_clash_result(self, defender, challenger, balance)

# ---- 弹体、星雨与战斗特效 ----

func spawn_projectile(params: Dictionary) -> Projectile:
	return Projectiles.spawn_projectile(self, params)

func spawn_star_rain(caster: FighterController, target_pos: Vector3, count: int, dmg: float) -> bool:
	return Projectiles.spawn_star_rain(self, caster, target_pos, count, dmg)

func spawn_gemini_supernova(caster: FighterController, aim: Vector3, count: int, dmg: float) -> bool:
	return Projectiles.spawn_gemini_supernova(self, caster, aim, count, dmg)

func _update_rain(delta: float) -> void:
	Projectiles.update_rain(self, delta)

func spawn_skill_cast_burst(caster: Node3D, char_id: String, slot: String) -> void:
	CombatFx.spawn_skill_cast_burst(self, caster, char_id, slot)

func spawn_dragon_surge_hit(pos: Vector3, dir: Vector3, p: Dictionary) -> void:
	CombatFx.spawn_dragon_surge_hit(self, pos, dir, p)

func spawn_combat_burst(pos: Vector3, dir: Vector3, primary: Color, core: Color, ring_scale: float, ring_count: int, spark_count: int, ground_ripple: bool = false) -> void:
	CombatFx.spawn_combat_burst(self, pos, dir, primary, core, ring_scale, ring_count, spark_count, ground_ripple)

func spawn_fx_burst(pos: Vector3, color: Color, count: int, size_s: float = 0.35, life: float = 0.45) -> void:
	CombatFx.spawn_fx_burst(self, pos, color, count, size_s, life)

func spawn_shockwave(pos: Vector3, color: Color, max_r: float, duration: float = 0.42) -> void:
	CombatFx.spawn_shockwave(self, pos, color, max_r, duration)

func spawn_slash_arc(pos: Vector3, yaw: float, color: Color, heavy: bool) -> void:
	CombatFx.spawn_slash_arc(self, pos, yaw, color, heavy)

func spawn_sword_slash_arc(pos: Vector3, yaw: float, color: Color, heavy: bool = false, black_flash: bool = false) -> Node3D:
	if not _arena_live():
		return null
	return VfxLib.spawn_sword_slash_arc(self, pos, yaw, color, heavy, black_flash, _is_low_perf())

func spawn_dust_ring(pos: Vector3, color: Color = Color(0.76, 0.82, 0.92), max_r: float = 2.8) -> void:
	CombatFx.spawn_dust_ring(self, pos, color, max_r)

func _popup_fan_axis() -> Vector3:
	return Popups.fan_axis(self)

func _popup_lateral_busy(lateral: float) -> bool:
	return Popups.lateral_busy(self, lateral)

func _next_popup_slot() -> int:
	return Popups.next_slot(self)

func _register_popup(lb: Label3D, d: Dictionary) -> void:
	Popups.register_popup(self, lb, d)

func _apply_popup_pose(lb: Label3D, d: Dictionary) -> void:
	Popups.apply_pose(lb, d)

func spawn_status_text(pos: Vector3, message: String, tint: Color) -> void:
	Popups.spawn_status_text(self, pos, message, tint)

func spawn_damage_text(pos: Vector3, amount: int, heavy: bool, is_ban: bool) -> void:
	Popups.spawn_damage_text(self, pos, amount, heavy, is_ban)

func _update_fx(delta: float) -> void:
	if not _arena_live():
		return
	CombatFx.update(self, delta)
	Popups.update(self, delta)

func _retire_fx(node: Variant) -> void:
	if not is_instance_valid(node):
		return
	if node.get_parent() == null:
		node.free()
	elif not _exiting and node.get_parent() == self and not node.is_queued_for_deletion():
		node.hide()
		node.queue_free()

func _clear_popups() -> void:
	Popups.clear_popups(self)

func _clear_round_fx() -> void:
	_clear_popups()
	for effects in [fx_particles, shockwaves, slash_arcs]:
		for effect in effects:
			_retire_fx(effect.get("node"))
		effects.clear()

# ---- 命中反馈与时间倍率 ----

func _resolve_hit_direction_source(victim: FighterController) -> Dictionary:
	return HitFeedback.resolve_hit_direction_source(self, victim)

func _punch_remaining() -> float:
	return HitFeedback.punch_remaining(self)

func trigger_camera_punch(dir: Vector3, strength: float, fov_kick: float = 0.0) -> void:
	HitFeedback.trigger_camera_punch(self, dir, strength, fov_kick)

func add_screen_shake(v: float) -> void:
	HitFeedback.add_screen_shake(self, v)

func on_fighter_perfect_dodge(f: FighterController) -> void:
	HitFeedback.on_fighter_perfect_dodge(self, f)

func _allows_global_slowmo() -> bool:
	return (not _lan_match and GameState.mode != GameState.GameMode.LAN_HOST and GameState.mode != GameState.GameMode.LAN_CLIENT
		and fighters.size() == 2 and GameState.match_format == GameState.MatchFormat.DUEL_1V1)

func trigger_hitstop(dur: float) -> void:
	if _allows_global_slowmo() and is_finite(dur) and dur > 0.0:
		hitstop_timer = maxf(hitstop_timer, dur)

func trigger_local_hitstop(attacker: FighterController, victim: FighterController, profile: Dictionary) -> void:
	HitFeedback.trigger_local_hitstop(self, attacker, victim, profile)

func _on_shake_changed(enabled: bool) -> void:
	HitFeedback.on_shake_changed(self, enabled)

func trigger_fov_punch(delta_fov: float) -> void:
	HitFeedback.trigger_fov_punch(self, delta_fov)

func _update_fov() -> void:
	HitFeedback.update_fov(self)

func _restore_normal_speed() -> void:
	hitstop_timer = 0.0
	if _allows_global_slowmo():
		Engine.time_scale = 1.0
	if _live(AudioManager):
		AudioManager.set_ko_slowmo(false)

# ---- 回合与战绩 ----

func _on_fighter_defeated(loser: FighterController) -> void:
	MatchFlow.on_fighter_defeated(self, loser)

func _clear_attacks() -> void:
	MatchFlow.clear_attacks(self)

func _sync_score() -> void:
	MatchFlow.sync_score(self)

func _show_round_intro(number: int) -> void:
	MatchFlow.show_round_intro(self, number)

func _reset_field() -> void:
	MatchFlow.reset_field(self)

func _tick_ko() -> void:
	MatchFlow.tick_ko(self)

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
		diff = _history_diff_label()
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

func _history_diff_label() -> String:
	var min_d := GameState.AI_DIFFICULTY_MAX
	var max_d := 0
	var found := false
	for f in fighters:
		if _live(f) and f.is_ai:
			var d := GameState.get_slot_ai_difficulty(f.fighter_slot)
			min_d = mini(min_d, d)
			max_d = maxi(max_d, d)
			found = true
	if not found:
		return GameState.get_ai_difficulty_name(GameState.ai_difficulty)
	if min_d == max_d:
		return GameState.get_ai_difficulty_name(min_d)
	return "%s~%s" % [GameState.get_ai_difficulty_name(min_d), GameState.get_ai_difficulty_name(max_d)]

func _history_rule_tag() -> String:
	var has_closed := false
	var has_open := false
	for f in fighters:
		if _live(f):
			if GameState.get_slot_domain_barrier(f.fighter_slot) == GameState.DomainBarrierMode.OPEN:
				has_open = true
			else:
				has_closed = true
	var domain_tag := "封闭"
	if has_closed and has_open:
		domain_tag = "混合"
	elif has_open:
		domain_tag = "开放"
	elif not has_closed:
		domain_tag = "封闭" if GameState.domain_barrier_mode == GameState.DomainBarrierMode.CLOSED else "开放"
	var scale_tag := "1×" if GameState.arena_scale_mode == GameState.ArenaScaleMode.STANDARD else "4.5×"
	return domain_tag + "·" + scale_tag

static func _save_match(entry: Dictionary) -> void:
	var err := HistoryStore.record_match(entry)
	if err != OK:
		push_warning("战绩保存失败 %s" % error_string(err))

func _show_match_result(title: String, sub: String, result: String = "") -> void:
	_clear_spectate()
	_clear_local_virtual_move()
	_mouse_capture_armed = false
	_release_mouse_capture()
	var me := get_local_fighter()
	var stats := {"match_time": match_time}
	if is_instance_valid(me):
		stats["max_combo"] = me.max_combo_reached
		stats["damage_dealt"] = roundi(me.total_damage_dealt)
		stats["domain_count"] = me.domains_cast_count
		_queue_match_history(me, result)
	stats["winner_char_id"] = _winner.char_id if result in ["胜", "负"] and is_instance_valid(_winner) else ""
	hud.show_result(title, sub, stats)

# ---- 联机事件与离场清理 ----

func _on_peer_left(_id: int) -> void:
	if not _arena_live() or not _live(hud):
		return
	match_state = "over"
	_clear_attacks()
	_clear_domain_trap_state()
	_clear_popups()
	if is_instance_valid(screen_fx):
		screen_fx.clear_all()
	for f in get_fighters():
		f._clear_orbit_orbs()
		f.stop_round_actions()
		f.set_physics_process(false)
	_clear_spectate()
	_clear_local_virtual_move()
	_sync_first_person_model(null, false)
	Targeting.reset_targeting(self)
	if _live(lock_reticle):
		lock_reticle.hide()
	hud.clear_domain_badges()
	if hud.has_method("update_domain_clash"):
		hud.update_domain_clash(false, "", "", Color.WHITE, Color.WHITE, 0.0, 0.0)
	_winner = null
	_ko_loser = null
	_restore_normal_speed()
	_duck_bgm(false)
	if _live(settings_panel):
		settings_panel.close_panel()
	_show_match_result("对手已断开连接", "点击返回大厅重新建房或单人开打")

func get_fighter_by_slot(slot: int) -> FighterController:
	for f in fighters:
		if _live(f) and f.fighter_slot == slot:
			return f
	return null

@rpc("authority", "reliable")
func _rpc_match_defeated(loser_slot: int, finished: bool, winner_slot: int, wins_p1: int, wins_p2: int) -> void:
	if not _arena_live() or NetworkManager.is_hosting:
		return
	MatchFlow.apply_authoritative_defeat(self, loser_slot, finished, winner_slot, wins_p1, wins_p2)

func _on_lan_rematch_started(_p1_char: String, _p2_char: String) -> void:
	if not _arena_live() or not NetworkManager.is_lan_active() or NetworkManager.is_hosting:
		return
	_exiting = true
	_clear_attacks()
	_clear_spectate()
	_clear_local_virtual_move()
	_mouse_capture_armed = false
	_release_mouse_capture()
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
	if not _is_headless:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_camera_probe.exclude = []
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
	_local_fighter = null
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
	_exiting = true
	_clear_attacks()
	_clear_spectate()
	_clear_local_virtual_move()
	_mouse_capture_armed = false
	_release_mouse_capture()
	get_tree().paused = false
	_restore_normal_speed()
	if NetworkManager.is_lan_active() and NetworkManager.is_hosting:
		NetworkManager.host_start_match()
	get_tree().reload_current_scene()

func _return_to_menu() -> void:
	if not _arena_live():
		return
	_exiting = true
	_clear_attacks()
	_clear_spectate()
	_clear_local_virtual_move()
	_mouse_capture_armed = false
	_release_mouse_capture()
	get_tree().paused = false
	NetworkManager.close_connection()
	_restore_normal_speed()
	get_tree().change_scene_to_file("res://scenes/MainMenu.tscn")
