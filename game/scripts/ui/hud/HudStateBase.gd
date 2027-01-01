extends CanvasLayer
## HUD 节点引用、显示状态与动画句柄基类，供 HUD.gd 继承以保持全量属性契约。
## 仅声明状态字段与轻量内部状态类，不反向加载 HUD 或业务桥接脚本。

const _DomainClashBar = preload("res://scripts/ui/hud/DomainClashBar.gd")
const _SkillDisc = preload("res://scripts/ui/hud/SkillDisc.gd")
const _RankStamp = preload("res://scripts/ui/hud/RankStamp.gd")
const _MinimapRadar = preload("res://scripts/ui/hud/MinimapRadar.gd")
const _OverheadPlate = preload("res://scripts/ui/hud/OverheadPlate.gd")
const _TrainingMeter = preload("res://scripts/ui/hud/TrainingMeter.gd")
const _HudTrainingPanel = preload("res://scripts/ui/hud/HudTrainingPanel.gd")
const _HudCombo = preload("res://scripts/ui/hud/HudCombo.gd")
const _HudSkillFan = preload("res://scripts/ui/hud/HudSkillFan.gd")

## 只存显示状态。角色换位时重新采样，复活、护盾和结界切换仍由当前帧决定。
class _HeaderState:
	var ko: int = -1
	var status: Vector3i = Vector3i.ZERO
	var domain_text: String = ""
	var domain_tag: String = ""
	var domain_color: Color = Color.WHITE
	var domain_tenths: int = -1
	var domain_urgent: bool = false

var _left_state: _HeaderState = _HeaderState.new()
var _right_state: _HeaderState = _HeaderState.new()
var _clock_second: int = -1
var _caption_ping: int = -1
var _touch_sync_pending: bool = false
var _touch_mode_applied: bool = false
var _combat: Control
var _safe_root: Control
var _fan_layer: Control
var _modal_root: Control
var touch_controls: MobileTouchControls = null
var _touch_mode_enabled: bool = false
var _event_feed: Control
var _event_rows: Array[Label] = []
var _event_times: Array[int] = []
var _stage_intro: Label
var _ko_fade: Tween
var _cutin_fade: Tween
var _cutin_dimmed: bool = false
var _modal_blocked: bool = false
var _pip_alpha: float = 1.0
var _cinematic: bool = false
var _wins: Vector2i = Vector2i.ZERO
var _goal: int = 1
var _pop: Vector2 = Vector2.ZERO
var _spot_button: Button
var _spot_index: int = 0
var _meter: _TrainingMeter
var _lab: _HudTrainingPanel
var _lab_body: VBoxContainer = null
var _lab_toggle_btn: Button = null
var _training_reset_btn: Button = null
var _frame_adv_label: Label = null
var last_frame_advantage: int = 0
var _previous_p2_stun: float = 0.0
var _lab_collapsed: bool = false
var _last_hit_damage: float = 0.0
var _lab_values: Array[Label] = []
var _training_peak_dps: float = 0.0
var _training_display: Vector4i = Vector4i(-1, -1, -1, -1)
var _hit_kind: String = ""
var _hit_display: Vector3i = Vector3i(-1, -1, -1)
var _dps_heading: Label
var _dummy_mode: int = 0
var settings_btn: Button
var _help_btn: Button = null
var _touch_mute_btn: Button = null
var _last_bgm_muted: bool = false
var _help_card: PanelContainer
var _tip_card: PanelContainer
var _tip_title: Label
var _tip_body: Label
var _help_keys: Label
var _skill_rows: Dictionary = {}
var _hover_slot: String = ""
var _combo_view: _HudCombo = _HudCombo.new()
var _combo_tween: Tween
var _combo_dmg_tween: Tween = null
var _combo_damage: float = 0.0
var _combo_damage_base: float = 0.0
var _combo_dmg_count: int = 0
var _combo_dmg_prop_count: int = 0
var _combo_dmg_bounce_count: int = 0
var _combo_rank: Label
var _edges: Control
var _urgency: float = 0.0
var _hit_directions: Array[Dictionary] = []
var p1: FighterController = null
var p2: FighterController = null
var all_fighters: Array[FighterController] = []
var _local_fighter: FighterController
var _minimap: _MinimapRadar = null
var _minimap_should_show: bool = false
var _plate_layer: Control
var _plates: Array[_OverheadPlate] = []
var _stage_caption: String = ""
var _alive_caption_sig: String = ""
var _alive_counts: Vector3i = Vector3i.ZERO
var _caption_scale: int = -1
var _caption_lan_active: bool = false
var extra_fighters: Array[FighterController] = []
var extra_cards_box: VBoxContainer = null
var extra_bars: Array[Dictionary] = []
var stamina_bar: ProgressBar = null
var _stamina_fill: StyleBoxFlat
var p1_hp: ProgressBar
var p2_hp: ProgressBar
var p1_hp_ghost: ProgressBar
var p2_hp_ghost: ProgressBar
var p1_mp: ProgressBar
var p1_ult: ProgressBar
var p2_ult: ProgressBar
var p1_name: Label
var p2_name: Label
var _p1_base_title: String = ""
var _p2_base_title: String = ""
var _top_bar_box: HBoxContainer = null
var _top_mid_panel: PanelContainer = null
var timer_label: Label
var _spectator_hint: Label = null
var ping_label: Label
var _lan_status: String = ""
var combo_label: Label
var _combo_dmg_label: Label = null
var banner_label: Label
var banner_timer: float = 0.0
var _banner_color: Color = Color(-1.0, -1.0, -1.0, -1.0)
var _banner_tween: Tween
var _result_tween: Tween
var skill_cards: Dictionary = {}
var result_panel: PanelContainer
var result_title: Label
var result_sub: Label
var _result_quote: Label
var _result_mvp: Label
var _result_rank_stamp: _RankStamp = null
var _result_rank_tween: Tween = null
var _result_stats: HBoxContainer
var _stat_values: Array[Label] = []
var _rematch: Button
var _peak_combo: int = 0
var _domain_count: int = 0
var _domain_fired: bool = false
var _duel_target: FighterController
var _last_hp: float = 0.0
var _duel_damage: float = 0.0
var _elapsed: float = 0.0
var melee_title_label: Label = null
var hint_line1: Label = null
var hint_line2: Label = null
var keybind_panel: KeybindPanel = null
var camera_settings_panel: CameraSettingsPanel = null
var lock_badge: PanelContainer = null
var lock_badge_label: Label = null
var air_badge: PanelContainer = null
var air_badge_label: Label = null
var air_badge_style: StyleBoxFlat = null
var keybind_btn: Button = null
var camera_settings_btn: Button = null
var melee_disc: _SkillDisc = null
var _hint_bg: PanelContainer = null
var _is_locked_ui: bool = true
var _lock_target_name_ui: String = ""
var _melee_flash: float = 0.0
var _melee_prev_state: String = ""
var _melee_prev_step: int = 0
var _bound_char_id: String = ""
var _touch_ult_fighter: FighterController = null
var _touch_ult_char_id: String = ""
var _movement_readout: _HudSkillFan.MovementReadout
var _skill_costs: Dictionary = {}
var _pending_skills: Dictionary = {}
var _fan_dirty: bool = true
var _last_charge: float = -1.0
var _skills_cleared: bool = false
var domain_clash_bar: _DomainClashBar = null
var p1_domain_badge: PanelContainer = null
var p2_domain_badge: PanelContainer = null
var p1_status_badge: PanelContainer = null
var p2_status_badge: PanelContainer = null
var p1_ghost_val: float = -1.0
var p2_ghost_val: float = -1.0
var p1_ghost_delay: float = 0.0
var p2_ghost_delay: float = 0.0
var fx_rect: ColorRect = null
var fx_mat: ShaderMaterial = null
var fx_mode: int = 0
var fx_intensity: float = 0.0
var fx_time: float = 0.0
var fx_flash_left: float = 0.0
var _fx_sent_mode: int = -1
var _fx_sent_intensity: float = -1.0
var ui_time: float = 0.0
