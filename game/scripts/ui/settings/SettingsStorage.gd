extends RefCounted
## 设置面板持久化读写、快照去重、默认恢复、流畅画质与移动端安全区应用。

const StateScript = preload("res://scripts/autoload/GameState.gd")
const SAVE_PATH: String = StateScript.SETTINGS_PATH
const CFG_SECTION: String = StateScript.SETTINGS_SECTION
const MIN_VOLUME_DB: float = -30.0
const MAX_VOLUME_DB: float = 0.0
const DEFAULT_BGM_VOLUME_DB: float = -10.0

static func load_settings(panel: Variant) -> void:
	panel.bgm_enabled = not AudioManager.bgm_muted
	panel.glow_enabled = true
	panel.perf_mode_enabled = false
	var has_saved_touch_mode: bool = false
	var touch_mode: int = int(GameState.touch_control_mode)
	var touch_opacity_lvl: int = 1
	var touch_scale_lvl: int = 1
	var touch_floating: bool = false
	var volume_db: float = clampf(AudioManager.bgm_volume_db, MIN_VOLUME_DB, MAX_VOLUME_DB)

	var cfg: ConfigFile = GameState.load_settings_config()
	if cfg != null:
		GameState.load_haptics(cfg)
		GameState.load_camera_prefs(cfg)
		if cfg.has_section_key(CFG_SECTION, "bgm_muted"):
			panel.bgm_enabled = not bool(cfg.get_value(CFG_SECTION, "bgm_muted"))
		elif cfg.has_section_key(CFG_SECTION, "bgm_enabled"):
			panel.bgm_enabled = bool(cfg.get_value(CFG_SECTION, "bgm_enabled"))
		if cfg.has_section_key(CFG_SECTION, "bgm_volume_db"):
			volume_db = clampf(float(cfg.get_value(CFG_SECTION, "bgm_volume_db")), MIN_VOLUME_DB, MAX_VOLUME_DB)
		if cfg.has_section_key(CFG_SECTION, "glow_enabled"):
			panel.glow_enabled = bool(cfg.get_value(CFG_SECTION, "glow_enabled"))
		panel.perf_mode_enabled = bool(cfg.get_value(CFG_SECTION, "perf_mode_enabled", false))
		if cfg.has_section_key(CFG_SECTION, "touch_control_mode"):
			has_saved_touch_mode = true
			touch_mode = int(cfg.get_value(CFG_SECTION, "touch_control_mode", GameState.TouchControlMode.AUTO))
		touch_opacity_lvl = int(cfg.get_value(CFG_SECTION, "touch_opacity_level", 1))
		touch_scale_lvl = int(cfg.get_value(CFG_SECTION, "touch_scale_level", 1))
		touch_floating = bool(cfg.get_value(CFG_SECTION, "touch_floating_stick", false))

		AudioManager.set_sfx_muted(bool(cfg.get_value(CFG_SECTION, "sfx_muted", AudioManager.sfx_muted)))
		AudioManager.set_sfx_volume_db(float(cfg.get_value(CFG_SECTION, "sfx_volume_db", AudioManager.sfx_volume_db)))
		AudioManager.camera_shake_enabled = bool(cfg.get_value(CFG_SECTION, "camera_shake_enabled", AudioManager.camera_shake_enabled))

	AudioManager.set_bgm_muted(not panel.bgm_enabled)
	AudioManager.set_bgm_volume_db(volume_db)
	if has_saved_touch_mode:
		GameState.set_touch_control_mode(touch_mode)
	if GameState.has_method("set_touch_prefs"):
		GameState.set_touch_prefs(touch_opacity_lvl, touch_floating, touch_scale_lvl)
	apply_perf_mode(panel)
	panel._sync_controls()
	if cfg != null:
		panel._last_saved_snapshot = build_snapshot(panel)

static func build_snapshot(panel: Variant) -> Dictionary:
	return {
		"haptics_enabled": GameState.is_haptics_enabled(),
		"bgm_muted": AudioManager.bgm_muted,
		"bgm_volume_db": snappedf(clampf(AudioManager.bgm_volume_db, MIN_VOLUME_DB, MAX_VOLUME_DB), 0.01),
		"glow_enabled": panel.glow_enabled,
		"perf_mode_enabled": panel.perf_mode_enabled,
		"touch_control_mode": int(GameState.touch_control_mode),
		"touch_opacity_level": int(GameState.touch_opacity_level),
		"touch_scale_level": int(GameState.touch_scale_level),
		"touch_floating_stick": bool(GameState.touch_floating_stick),
		"sfx_muted": AudioManager.sfx_muted,
		"sfx_volume_db": snappedf(AudioManager.sfx_volume_db, 0.01),
		"camera_shake_enabled": AudioManager.camera_shake_enabled,
		"camera_view_mode": int(GameState.camera_view_mode),
		"camera_height_level": int(GameState.camera_height_level),
		"camera_distance_level": int(GameState.camera_distance_level),
		"camera_sensitivity": snappedf(GameState.camera_sensitivity, 0.001),
		"camera_invert_y": bool(GameState.camera_invert_y),
		"output_device": str(AudioManager.output_device_pref),
	}

static func save_settings_impl(panel: Variant, force: bool = false) -> void:
	panel.bgm_enabled = not AudioManager.bgm_muted
	var snap: Dictionary = build_snapshot(panel)
	if not force and not panel._last_saved_snapshot.is_empty() and snap == panel._last_saved_snapshot and FileAccess.file_exists(SAVE_PATH):
		return
	var cfg: ConfigFile = GameState.load_settings_config()
	if cfg == null:
		return
	cfg.set_value(CFG_SECTION, "haptics_enabled", GameState.is_haptics_enabled())
	cfg.set_value(CFG_SECTION, "bgm_muted", AudioManager.bgm_muted)
	cfg.set_value(CFG_SECTION, "bgm_volume_db", clampf(AudioManager.bgm_volume_db, MIN_VOLUME_DB, MAX_VOLUME_DB))
	cfg.set_value(CFG_SECTION, "glow_enabled", panel.glow_enabled)
	cfg.set_value(CFG_SECTION, "perf_mode_enabled", panel.perf_mode_enabled)
	cfg.set_value(CFG_SECTION, "touch_control_mode", int(GameState.touch_control_mode))
	cfg.set_value(CFG_SECTION, "touch_opacity_level", int(GameState.touch_opacity_level))
	cfg.set_value(CFG_SECTION, "touch_scale_level", GameState.touch_scale_level)
	cfg.set_value(CFG_SECTION, "touch_floating_stick", bool(GameState.touch_floating_stick))
	cfg.set_value(CFG_SECTION, "sfx_muted", AudioManager.sfx_muted)
	cfg.set_value(CFG_SECTION, "sfx_volume_db", AudioManager.sfx_volume_db)
	cfg.set_value(CFG_SECTION, "camera_shake_enabled", AudioManager.camera_shake_enabled)
	GameState.save_camera_prefs(cfg)
	cfg.set_value(AudioManager.AUDIO_SETTINGS_SECTION, "output_device", AudioManager.output_device_pref)
	if cfg.save(SAVE_PATH) != OK:
		push_warning("设置保存失败")
	else:
		panel._last_saved_snapshot = snap

static func restore_defaults(panel: Variant) -> void:
	GameState.apply_haptics_enabled(true)
	panel.bgm_enabled = true
	panel.glow_enabled = true
	panel.perf_mode_enabled = false
	GameState.set_touch_control_mode(GameState.TouchControlMode.AUTO)
	if GameState.has_method("set_touch_prefs"):
		GameState.set_touch_prefs(1, false, 1)
	GameState.reset_camera_prefs()
	apply_perf_mode(panel)
	AudioManager.set_sfx_muted(false)
	AudioManager.set_sfx_volume_db(0.0)
	AudioManager.camera_shake_enabled = true
	AudioManager.set_bgm_muted(false)
	AudioManager.set_bgm_volume_db(DEFAULT_BGM_VOLUME_DB)
	if AudioManager.output_device_pref != "Auto":
		AudioManager.set_output_device_pref("Auto", false) # 交给下方 save_settings 一次写入
	panel._sync_controls()
	panel.save_settings()
	panel._play_ui("confirm")
	panel.glow_changed.emit(panel.glow_enabled)
	panel.bgm_mute_changed.emit(AudioManager.bgm_muted)
	panel.sfx_mute_changed.emit(AudioManager.sfx_muted)

static func apply_perf_mode(panel: Variant) -> void:
	if panel._is_headless or not panel.is_inside_tree():
		return
	var target_state: int = 1 if panel.perf_mode_enabled else 0
	if panel._applied_perf_mode == target_state:
		return
	panel._applied_perf_mode = target_state
	var viewport: Viewport = panel.get_viewport()
	viewport.scaling_3d_scale = 0.78 if panel.perf_mode_enabled else 1.0
	# 主菜单和对战共用根视口，切换场景后仍按项目原画质恢复。
	var msaa: int = int(ProjectSettings.get_setting_with_override("rendering/anti_aliasing/quality/msaa_3d"))
	viewport.msaa_3d = Viewport.MSAA_DISABLED if panel.perf_mode_enabled else msaa as Viewport.MSAA
	const FILTER := "rendering/lights_and_shadows/directional_shadow/soft_shadow_filter_quality"
	if ProjectSettings.has_setting(FILTER):
		var quality: int = int(ProjectSettings.get_setting_with_override(FILTER))
		if panel.perf_mode_enabled:
			quality = maxi(0, quality - 1)
		RenderingServer.directional_soft_shadow_filter_set_quality(quality as RenderingServer.ShadowQuality)

static func apply_safe_area(panel: Variant) -> void:
	if panel._safe_center == null or not panel.is_inside_tree():
		return
	# 屏幕安全区是物理屏幕坐标。桌面窗口、无头和独立 SubViewport 不继承手机内缩。
	var inset: Vector4 = Vector4.ZERO
	var viewport: Viewport = panel.get_viewport()
	if panel._is_mobile and not panel._is_headless and viewport == panel.get_tree().root:
		var window_rect: Rect2i = Rect2i(DisplayServer.window_get_position(), DisplayServer.window_get_size())
		var safe: Rect2i = window_rect.intersection(DisplayServer.get_display_safe_area())
		if safe.has_area():
			var ratio: Vector2 = viewport.get_visible_rect().size / Vector2(window_rect.size)
			var start: Vector2 = Vector2(safe.position - window_rect.position) * ratio
			var end: Vector2 = Vector2(safe.end - window_rect.end) * ratio
			inset = Vector4(start.x, start.y, end.x, end.y)
	if inset == panel._last_safe_inset:
		return
	panel._last_safe_inset = inset
	panel._safe_center.offset_left = inset.x
	panel._safe_center.offset_top = inset.y
	panel._safe_center.offset_right = inset.z
	panel._safe_center.offset_bottom = inset.w
