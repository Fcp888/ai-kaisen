extends RefCounted
## HUD 生命周期接线、安全区与触控开关、顶部/训练场按钮回调以及帮助卡/按键输入分派。

const HudLayout = preload("res://scripts/ui/hud/HudLayout.gd")
const HudSkillFan = preload("res://scripts/ui/hud/HudSkillFan.gd")
const HudHelpCards = preload("res://scripts/ui/hud/HudHelpCards.gd")
const HudTrainingPanel = preload("res://scripts/ui/hud/HudTrainingPanel.gd")
const HudUiBuilder = preload("res://scripts/ui/hud/HudUiBuilder.gd")

static func setup_ready(hud: Variant) -> void:
	hud._build_ui()
	var kb_panel: KeybindPanel = KeybindPanel.new()
	hud.keybind_panel = kb_panel
	hud.add_child(kb_panel)
	kb_panel.visibility_changed.connect(hud._refresh_touch_active)
	var cam_panel: CameraSettingsPanel = CameraSettingsPanel.new()
	hud.camera_settings_panel = cam_panel
	hud.add_child(cam_panel)
	cam_panel.visibility_changed.connect(hud._refresh_touch_active)
	KeybindManager.bindings_changed.connect(hud._refresh_keybind_labels)
	hud._apply_safe_area()
	var vp: Viewport = hud.get_viewport()
	if vp != null and not vp.size_changed.is_connected(hud._on_viewport_size_changed):
		vp.size_changed.connect(hud._on_viewport_size_changed)
	if GameState.has_signal("touch_mode_changed") and not GameState.is_connected("touch_mode_changed", hud._on_touch_mode_changed):
		GameState.connect("touch_mode_changed", hud._on_touch_mode_changed)
	# 初始触控模式与 GameState 同步（AUTO 手机自动开 / ALWAYS_ON 强制开 / ALWAYS_OFF 关闭）
	var touch_init: bool = false
	if GameState.has_method("is_touch_controls_active"):
		touch_init = bool(GameState.call("is_touch_controls_active"))
	hud._apply_touch_mode(touch_init)

static func disconnect_fighters(hud: Variant) -> void:
	var local_f: FighterController = hud._local_fighter
	if is_instance_valid(local_f) and local_f.combo_changed.is_connected(hud._on_combo_changed):
		local_f.combo_changed.disconnect(hud._on_combo_changed)
	var duel_t: FighterController = hud._duel_target
	if is_instance_valid(duel_t) and duel_t.hp_changed.is_connected(hud._track_duel_hp):
		duel_t.hp_changed.disconnect(hud._track_duel_hp)

static func teardown_exit_tree(hud: Variant) -> void:
	disconnect_fighters(hud)
	hud._clear_events()
	var tweens: Array = [
		hud._ko_fade,
		hud._cutin_fade,
		hud._banner_tween,
		hud._result_tween,
		hud._result_rank_tween,
		hud._combo_tween,
		hud._combo_dmg_tween,
	]
	for item: Variant in tweens:
		var tween: Tween = item as Tween
		if tween != null and tween.is_valid():
			tween.kill()
	hud._ko_fade = null
	hud._cutin_fade = null
	hud._banner_tween = null
	hud._result_tween = null
	hud._result_rank_tween = null
	hud._combo_tween = null
	hud._combo_dmg_tween = null
	if is_instance_valid(KeybindManager) and KeybindManager.bindings_changed.is_connected(hud._refresh_keybind_labels):
		KeybindManager.bindings_changed.disconnect(hud._refresh_keybind_labels)
	if is_instance_valid(GameState) and GameState.touch_mode_changed.is_connected(hud._on_touch_mode_changed):
		GameState.touch_mode_changed.disconnect(hud._on_touch_mode_changed)
	var kb_panel: KeybindPanel = hud.keybind_panel
	if is_instance_valid(kb_panel) and kb_panel.visibility_changed.is_connected(hud._refresh_touch_active):
		kb_panel.visibility_changed.disconnect(hud._refresh_touch_active)
	var cam_panel: CameraSettingsPanel = hud.camera_settings_panel
	if is_instance_valid(cam_panel) and cam_panel.visibility_changed.is_connected(hud._refresh_touch_active):
		cam_panel.visibility_changed.disconnect(hud._refresh_touch_active)
	var vp: Viewport = hud.get_viewport()
	if is_instance_valid(vp) and vp.size_changed.is_connected(hud._on_viewport_size_changed):
		vp.size_changed.disconnect(hud._on_viewport_size_changed)
	var dirs: Array[Dictionary] = hud._hit_directions
	dirs.clear()
	var pending: Dictionary = hud._pending_skills
	pending.clear()
	hud._banner_color = Color(-1.0, -1.0, -1.0, -1.0)
	# 复位三套遮罩状态位：HUD 被 remove_child 后若再次 add_child，不得带着旧暗场 / 特写 / 模态封锁重入。
	hud._cutin_dimmed = false
	hud._cinematic = false
	hud._modal_blocked = false

static func apply_safe_area(hud: Variant) -> void:
	var combat: Control = hud._combat
	var safe_root: Control = hud._safe_root
	if combat == null or safe_root == null:
		return
	var insets: Vector4 = HudLayout.safe_insets(hud)
	var modal_root: Control = hud._modal_root
	for target: Control in [safe_root, modal_root]:
		target.offset_left = insets.x
		target.offset_top = insets.y
		target.offset_right = -insets.z
		target.offset_bottom = -insets.w
	hud._fit_responsive_hud()
	hud._fit_hud_modals()
	hud._layout_fan()
	hud._queue_touch_skill_sync()

static func layout_fan(hud: Variant) -> void:
	var fan: Control = hud._fan_layer
	if not is_instance_valid(fan):
		return
	var safe_root: Control = hud._safe_root
	fan.pivot_offset = fan.size
	fan.scale = Vector2.ONE * MobileTouchControls.layout_scale_for(safe_root.size)

static func toggle_touch_mute(hud: Variant) -> void:
	AudioManager.set_bgm_muted(not AudioManager.bgm_muted)
	if not AudioManager.sfx_muted:
		AudioManager.play("ui_click")
	refresh_touch_mute(hud)

static func refresh_touch_mute(hud: Variant) -> void:
	var muted: bool = AudioManager.bgm_muted
	hud._last_bgm_muted = muted
	var btn: Button = hud._touch_mute_btn
	btn.text = "♪ 静" if muted else "♪ 音"
	var tint: Color = Color("#94A3B8") if muted else Color("#FFD166")
	for key: String in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		btn.add_theme_color_override(key, tint)

static func set_modal_blocked(hud: Variant, blocked: bool) -> void:
	if bool(hud._modal_blocked) == blocked:
		return
	hud._modal_blocked = blocked
	hud._refresh_touch_active()

static func touch_blocked(hud: Variant) -> bool:
	var rp: PanelContainer = hud.result_panel
	var kb: KeybindPanel = hud.keybind_panel
	var cam: CameraSettingsPanel = hud.camera_settings_panel
	return bool(hud._cutin_dimmed) or bool(hud._cinematic) or bool(hud._modal_blocked) \
		or (rp != null and rp.visible) or bool(hud.help_card_visible()) \
		or (kb != null and kb.visible) or (cam != null and cam.visible)

static func refresh_touch_active(hud: Variant) -> void:
	var tc: MobileTouchControls = hud.touch_controls
	if not is_instance_valid(tc):
		return
	var rp: PanelContainer = hud.result_panel
	var modal: bool = bool(hud.help_card_visible()) or (is_instance_valid(rp) and rp.visible)
	var modal_root: Control = hud._modal_root
	modal_root.mouse_filter = Control.MOUSE_FILTER_STOP if modal else Control.MOUSE_FILTER_IGNORE
	var active: bool = bool(hud._touch_mode_enabled) and not touch_blocked(hud)
	if not active:
		tc.reset_touches()
	tc.set_controls_active(active)

static func reset_touch_ult_ready(hud: Variant) -> void:
	hud._touch_ult_fighter = null
	hud._touch_ult_char_id = ""
	var tc: MobileTouchControls = hud.touch_controls
	if tc != null and is_instance_valid(tc) and tc.has_method("set_ult_ready_state"):
		tc.set_ult_ready_state(false, false)

static func queue_touch_skill_sync(hud: Variant) -> void:
	if not bool(hud._touch_sync_pending):
		hud._touch_sync_pending = true
		hud.call_deferred("_sync_touch_skill_rects")

static func sync_touch_skill_rects(hud: Variant) -> void:
	hud._touch_sync_pending = false
	var tc: MobileTouchControls = hud.touch_controls
	if tc == null or not is_instance_valid(tc) or not tc.is_inside_tree():
		return
	hud._layout_fan()
	HudSkillFan.sync_touch_rects(tc, hud._fan_layer, hud.melee_disc, hud.skill_cards)

static func on_keybind_btn_pressed(hud: Variant) -> void:
	AudioManager.play("ui_click")
	var kb: KeybindPanel = hud.keybind_panel
	if kb != null:
		kb.open_panel()

static func on_camera_settings_btn_pressed(hud: Variant) -> void:
	AudioManager.play("ui_click")
	var cam: CameraSettingsPanel = hud.camera_settings_panel
	if cam != null:
		cam.open_panel()

static func on_dummy_btn_pressed(hud: Variant) -> void:
	var mode: int = (int(hud._dummy_mode) + 1) % HudUiBuilder.DUMMY_NAMES.size()
	hud._dummy_mode = mode
	var lab: HudTrainingPanel = hud._lab
	if is_instance_valid(lab) and lab.dummy_button != null:
		lab.dummy_button.text = "木桩: " + str(HudUiBuilder.DUMMY_NAMES[mode])
	hud.training_toggle_changed.emit("dummy_mode", mode)

static func on_training_reset_pressed(hud: Variant) -> void:
	hud.clear_training_hit_telemetry()
	hud.training_reset_pos_requested.emit()

static func request_settings(hud: Variant) -> void:
	var help_card: PanelContainer = hud._help_card
	help_card.hide()
	AudioManager.play("ui_click")
	hud.settings_requested.emit()

static func toggle_help_card(hud: Variant) -> void:
	var rp: PanelContainer = hud.result_panel
	if rp.visible or KeybindManager.is_rebind_open or bool(hud._modal_blocked) or bool(hud._cinematic) or bool(hud._cutin_dimmed):
		return
	var tip_card: PanelContainer = hud._tip_card
	var help_card: PanelContainer = hud._help_card
	tip_card.hide()
	help_card.visible = not help_card.visible
	if help_card.visible:
		HudHelpCards.reset_rect(help_card)
	hud._refresh_touch_active()

static func handle_unhandled_input(hud: Variant, event: InputEvent) -> void:
	var rp: PanelContainer = hud.result_panel
	if not bool(hud.visible) or KeybindManager.is_rebind_open or rp.visible:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F1:
		hud.toggle_help_card()
		hud.get_viewport().set_input_as_handled()
