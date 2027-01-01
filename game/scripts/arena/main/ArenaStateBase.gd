extends Node3D
## 竞技场纯运行态标量与容器字段基类（零 preload、零自定义类依赖，避免与 ArenaMain 产生循环解析）。

var _firefly_stage: String = ""
var _exiting: bool = false
var _is_headless: bool = false
var _is_mobile: bool = false
var _mouse_before_settings: Input.MouseMode = Input.MOUSE_MODE_VISIBLE

var shake_amount: float = 0.0
var _shake_noise: FastNoiseLite = FastNoiseLite.new()
var _shake_time: float = 0.0
var _push: Vector3 = Vector3.ZERO
var _push_time: int = 0
var hitstop_timer: float = 0.0
var _lan_match: bool = false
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
var _popup_slot_idx: int = 0
var _popup_last_spawn_ms: int = -100000

var cam_current_pos: Vector3 = Vector3(0, 5.5, 11.5)
var cam_current_look: Vector3 = Vector3(0, 1.4, 0)
var cam_user_yaw: float = 0.0
var cam_user_pitch: float = -0.22
var free_cam_yaw: float = 0.0
var _camera_yaw: float = 0.0
var _was_locked: bool = true
var _camera_probe: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
var _camera_recovery: float = 0.0
var _giant_cam_pull: float = 0.0
var _giant_cam_lift: float = 0.0
var _last_unlock_ms: int = -100000
var _last_wheel_switch_ms: int = -100000
var _cam_mouse_idle_time: float = 0.0
var _window_focused: bool = true
var _mouse_capture_armed: bool = true
var _last_lock_hud_target: String = ""

var clash_tick_timer: float = 0.0
var gemini_node_timer: float = 0.0
var claude_pulse_timer: float = 0.0
# 封闭结界：开圈瞬间被封的敌方 instance_id，以及撞壁反馈节流（按物理帧计 0.35s = 21 帧）。
var _domain_trapped_ids: Dictionary = {}
var _domain_wall_last_fx_frame: Dictionary = {}
var _active_domain_radius_cache: float = GameState.DOMAIN_RADIUS_OPEN
var _active_domain_closed_cache: bool = true
# ChatGPT 领域施加的过载目标，用于开放领域出圈时只清领域来源的过载、保留散热核心爆炸造成的过载。
var _domain_overload_ids: Dictionary = {}

var _history_queued: bool = false
var _format_label: String = "1v1"
var _to_win: int = 1
var _ko_started: int = 0
var _bgm_ducked: bool = false
var _last_cutin_dim: bool = false
var _next_lan_badge_ms: int = 0
var _next_lan_vitals_ms: int = 0
var _next_minimap_ms: int = 0
var _orbit_angle: float = 0.0
var _combo_age: float = 0.0
var _combo_idle: float = 0.0
var _current_combo_dmg: float = 0.0
var _max_combo_dmg: float = 0.0
var _dummy_hp: float = 0.0
var _training_spot: int = 0
var _spectate_hint_text: String = ""
var _hp_watch_prev: Dictionary = {}
