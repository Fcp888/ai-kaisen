extends Node3D
class_name ArenaMain
## 竞技场负责场景装配、输入、每帧调度和离场清理。
## main/ 下的静态函数直接读写本场状态，不保留场景引用或另建节点树。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const SkillKits = preload("res://scripts/fighter/SkillKits.gd")
const VfxLib = preload("res://scripts/combat/VfxLibrary.gd")
const Cc0Anims = preload("res://scripts/combat/Cc0AnimLoader.gd")
const ScreenFxLayer = preload("res://scripts/combat/ScreenFxLayer.gd")
const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")
const Sight = preload("res://scripts/combat/ObstacleSight.gd")
const HistoryStore = preload("res://scripts/autoload/MatchHistory.gd")

const Spawning = preload("res://scripts/arena/main/ArenaSpawning.gd")
const HudSync = preload("res://scripts/arena/main/ArenaHudSync.gd")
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
var _firefly_stage: String = ""
var _exiting: bool = false
var _is_headless: bool = false
var _is_mobile: bool = false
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
var _mouse_before_settings: Input.MouseMode = Input.MOUSE_MODE_VISIBLE

var shake_amount: float = 0.0
var _shake_noise: FastNoiseLite = FastNoiseLite.new()
var _shake_time: float = 0.0
var _push: Vector3 = Vector3.ZERO
var _push_time: int = 0
var hitstop_timer: float = 0.0
var _lan_match: bool = false
const MAX_IMPACT_HITSTOP: float = 0.035
const FOV_RELEASE_MS: int = 180
var _fov_punch: float = 0.0
var _fov_peak: float = 0.0
var _fov_release_at: int = 0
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
const POPUP_PIXEL_SIZE: float = 0.008
const POPUP_MAX_ACTIVE: int = 18
const POPUP_FAN_OFFSETS: Array[float] = [-0.55, 0.55, -0.28, 0.28]
const POPUP_FAN_RESET_MSEC: int = 260
const POPUP_DAMAGE_HEAVY_MIN: int = 70
const POPUP_DAMAGE_BURST_MIN: int = 140
var _popup_slot_idx: int = 0
var _popup_last_spawn_ms: int = -100000

var cam_current_pos: Vector3 = Vector3(0, 5.5, 11.5)
var cam_current_look: Vector3 = Vector3(0, 1.4, 0)
var cam_user_yaw: float = 0.0
var cam_user_pitch: float = -0.22
var free_cam_yaw: float = 0.0
var _camera_yaw: float = 0.0
var _was_locked: bool = true
const CAMERA_MARGIN: float = 0.45
const CAMERA_SKIN: float = 0.14
const MOUSE_YAW_SENS: float = 0.0038
const MOUSE_PITCH_SENS: float = 0.0030
const LOCK_CAM_YAW_LIMIT: float = 0.78
const LOCK_CAM_RECENTER_DELAY: float = 1.6
const DOUBLE_TAB_SWITCH_MSEC: int = 650
const WHEEL_SWITCH_DEBOUNCE_MSEC: int = 110
const SOFT_LOCK_CONE_DEG: float = 38.0
const SOFT_LOCK_MAX_DIST: float = 66.0
const RETICLE_COLOR_HARD: Color = Color(1.0, 0.84, 0.30, 0.92)
const RETICLE_COLOR_SOFT: Color = Color(0.36, 0.92, 1.0, 0.68)
var _camera_probe: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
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
const GEMINI_DOMAIN_STAR_DAMAGE: float = 24.0
const DOMAIN_COLLAPSE_TITLES: Dictionary = {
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
const DOMAIN_WALL_FX_INTERVAL_FRAMES: int = 21
const DOMAIN_WALL_REBOUND_SPEED: float = 3.2

var _history_queued: bool = false
var _format_label: String = "1v1"
var _to_win: int = 1
var _ko_started: int = 0
var _bgm_ducked: bool = false
var _last_cutin_dim: bool = false
var _next_lan_badge_ms: int = 0
var _next_lan_vitals_ms: int = 0
var _next_minimap_ms: int = 0
var _winner: FighterController
var _ko_loser: FighterController
var _orbit_angle: float = 0.0
var _combo_age: float = 0.0
var _combo_idle: float = 0.0
var _current_combo_dmg: float = 0.0
var _max_combo_dmg: float = 0.0
var _dummy_hp: float = 0.0
var _training_spot: int = 0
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

# ---- 生命周期与角色生成 ----

func _ready() -> void:
	Spawning.ready(self)
func _setup_entry_fade() -> void:
	Spawning.setup_entry_fade(self)
func _spawn_fighters() -> void:
	Spawning.spawn_fighters(self)
func _connect_stage_props() -> void:
	Spawning.connect_stage_props(self)
func _on_stage_prop_broken(prop: Node3D, pos: Vector3, kind: String, _drop: String) -> void:
	Spawning.on_stage_prop_broken(self, prop, pos, kind, _drop)
func _on_fighter_hp_changed_direction(hp: float, max_hp: float, victim: FighterController) -> void:
	HitFeedback.on_fighter_hp_changed_direction(self, hp, max_hp, victim)

func get_local_fighter() -> FighterController:
	if _live(_local_fighter) and _local_fighter.is_local_player:
		return _local_fighter
	for f: FighterController in fighters:
		if _live(f) and f.is_local_player:
			_local_fighter = f
			return f
	_local_fighter = null
	return p1 if _live(p1) else null

func get_fighters() -> Array:
	var out: Array = []
	for f: FighterController in fighters:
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
		var built_r: float = float(arena_builder.arena_radius)
		if is_finite(built_r) and built_r > 0.0:
			return built_r
	if GameState.has_method("get_active_arena_radius"):
		return maxf(1.0, float(GameState.call("get_active_arena_radius")))
	return float(GameState.ARENA_RADIUS)

# ---- 设置面板、鼠标捕获与触控 ----

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_window_focused = false
		_mouse_capture_armed = false
		_release_mouse_capture()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_window_focused = true

func _toggle_in_match_settings() -> void:
	HudSync.toggle_in_match_settings(self)
func _toggle_camera_settings() -> void:
	HudSync.toggle_camera_settings(self)
func _can_capture_mouse_context() -> bool:
	return HudSync.can_capture_mouse_context(self)
func _release_mouse_capture() -> void:
	HudSync.release_mouse_capture(self)
func _sync_mouse_capture() -> void:
	HudSync.sync_mouse_capture(self)
func apply_mouse_camera_delta(rel: Vector2) -> void:
	CameraRig.apply_look_delta(self, rel, MOUSE_YAW_SENS, MOUSE_PITCH_SENS)
func _on_settings_closed() -> void:
	HudSync.on_settings_closed(self)
func _touch_settings_or_keybind_open() -> bool:
	return HudSync.touch_settings_or_keybind_open(self)
func _touch_move_blocked() -> bool:
	return HudSync.touch_move_blocked(self)
func _clear_local_virtual_move() -> void:
	HudSync.clear_local_virtual_move(self)
func _on_touch_move_changed(vec: Vector2) -> void:
	HudSync.on_touch_move_changed(self, vec)
func _on_touch_action_triggered(action: String) -> void:
	HudSync.on_touch_action_triggered(self, action)
func _on_touch_camera_dragged(delta: Vector2) -> void:
	CameraRig.apply_look_delta(self, delta, 0.0065, 0.0045)
func _on_glow_changed(enabled: bool) -> void:
	HudSync.on_glow_changed(self, enabled)
func _unhandled_input(event: InputEvent) -> void:
	HudSync.unhandled_input(self, event)

# ---- 逐帧调度 ----

func _set_cutin_dim(playing: bool) -> void:
	HudSync.set_cutin_dim(self, playing)
func _is_low_perf() -> bool:
	return is_instance_valid(settings_panel) and settings_panel.perf_mode_enabled
func _sync_stage_fireflies() -> void:
	HudSync.sync_stage_fireflies(self)
func _sync_match_hud() -> void:
	HudSync.sync_match_hud(self)

func _process(delta: float) -> void:
	if not _arena_live() or not _live(hud) or not _live(arena_builder):
		return
	_sync_stage_fireflies()
	_update_spectator_state()
	_update_fov()
	var playing_cutin: bool = _live(domain_cutin) and domain_cutin.is_playing_cutin()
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

# ---- 训练场 ----

func _setup_training() -> void:
	HudSync.setup_training(self)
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
	for effects: Array in [fx_particles, shockwaves, slash_arcs]:
		for effect: Dictionary in effects:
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

# ---- 回合、战绩、联机与离场清理 ----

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
	HudSync.queue_match_history(self, me, result)
func _compute_history_rank(me: FighterController, result: String) -> String:
	return HudSync.compute_history_rank(me, result)
func _history_diff_label() -> String:
	return HudSync.history_diff_label(self)
func _history_rule_tag() -> String:
	return HudSync.history_rule_tag(self)
static func _save_match(entry: Dictionary) -> void:
	HudSync.save_match(entry)
func _show_match_result(title: String, sub: String, result: String = "") -> void:
	HudSync.show_match_result(self, title, sub, result)
func _on_peer_left(_id: int) -> void:
	Spawning.on_peer_left(self, _id)

func get_fighter_by_slot(slot: int) -> FighterController:
	for f: FighterController in fighters:
		if _live(f) and f.fighter_slot == slot:
			return f
	return null

@rpc("authority", "reliable")
func _rpc_match_defeated(loser_slot: int, finished: bool, winner_slot: int, wins_p1: int, wins_p2: int) -> void:
	if not _arena_live() or NetworkManager.is_hosting:
		return
	MatchFlow.apply_authoritative_defeat(self, loser_slot, finished, winner_slot, wins_p1, wins_p2)

func _on_lan_rematch_started(_p1_char: String, _p2_char: String) -> void:
	Spawning.on_lan_rematch_started(self, _p1_char, _p2_char)
func _disconnect_match_signals() -> void:
	Spawning.disconnect_match_signals(self)
func _exit_tree() -> void:
	Spawning.exit_tree(self)
func _restart_match() -> void:
	Spawning.restart_match(self)
func _return_to_menu() -> void:
	Spawning.return_to_menu(self)
