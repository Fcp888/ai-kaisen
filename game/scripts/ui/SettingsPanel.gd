extends CanvasLayer
class_name SettingsPanel
## 精简设置弹窗：BGM 开关/音量与辉光开关即时生效，自动持久化到 user://settings.cfg

signal glow_changed(enabled: bool)
signal bgm_mute_changed(muted: bool)
signal closed()

const SAVE_PATH: String = "user://settings.cfg"
const CFG_SECTION: String = "settings"
const MIN_VOLUME_DB: float = -30.0
const MAX_VOLUME_DB: float = 0.0
const DEFAULT_BGM_VOLUME_DB: float = -10.0

var bgm_enabled: bool = true
var glow_enabled: bool = true

var backdrop: ColorRect = null
var bgm_toggle: CheckButton = null
var volume_slider: HSlider = null
var volume_value_label: Label = null
var glow_toggle: CheckButton = null

func _ready() -> void:
	layer = 30
	visible = false
	_build_ui()
	load_settings()

func _build_ui() -> void:
	backdrop = ColorRect.new()
	backdrop.name = "Backdrop"
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.02, 0.03, 0.08, 0.68)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.add_child(center)

	var panel := PanelContainer.new()
	panel.name = "SettingsCard"
	panel.custom_minimum_size = Vector2(520, 0)
	panel.add_theme_stylebox_override("panel", _box(Color(0.05, 0.07, 0.14, 0.96), Color(0.95, 0.78, 0.34, 0.86), 2, 14))
	center.add_child(panel)

	var mg := MarginContainer.new()
	mg.add_theme_constant_override("margin_left", 26)
	mg.add_theme_constant_override("margin_right", 26)
	mg.add_theme_constant_override("margin_top", 20)
	mg.add_theme_constant_override("margin_bottom", 20)
	panel.add_child(mg)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	mg.add_child(vb)

	var title := _label("设置", 24, Color(1.0, 0.88, 0.50))
	vb.add_child(title)
	vb.add_child(_label("音频与画面偏好 · 修改即时生效并自动保存", 12, Color(0.68, 0.84, 1.0, 0.86)))

	# 背景音乐开关（按钮按下 = 音乐开启）
	var bgm_row := _make_row(vb)
	bgm_row.add_child(_label("背景音乐开关", 16, Color(0.95, 0.97, 1.0), true))
	bgm_toggle = CheckButton.new()
	bgm_toggle.name = "BgmToggle"
	bgm_toggle.custom_minimum_size = Vector2(112, 36)
	bgm_toggle.text = "开启"
	_style_check(bgm_toggle)
	bgm_toggle.toggled.connect(_on_bgm_toggled)
	bgm_row.add_child(bgm_toggle)

	# 背景音乐音量（-30 ~ 0 dB）
	var vol_row := _make_row(vb)
	vol_row.add_child(_label("背景音乐音量", 16, Color(0.95, 0.97, 1.0)))
	volume_slider = HSlider.new()
	volume_slider.name = "BgmVolumeSlider"
	volume_slider.min_value = MIN_VOLUME_DB
	volume_slider.max_value = MAX_VOLUME_DB
	volume_slider.step = 0.5
	volume_slider.value = DEFAULT_BGM_VOLUME_DB
	volume_slider.custom_minimum_size = Vector2(190, 30)
	volume_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	volume_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	volume_slider.value_changed.connect(_on_volume_changed)
	vol_row.add_child(volume_slider)
	volume_value_label = _label("", 13, Color(1.0, 0.86, 0.44))
	volume_value_label.custom_minimum_size = Vector2(132, 0)
	volume_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	vol_row.add_child(volume_value_label)

	# 辉光特效开关
	var glow_row := _make_row(vb)
	glow_row.add_child(_label("辉光特效开关", 16, Color(0.95, 0.97, 1.0), true))
	glow_toggle = CheckButton.new()
	glow_toggle.name = "GlowToggle"
	glow_toggle.custom_minimum_size = Vector2(112, 36)
	glow_toggle.text = "开启"
	_style_check(glow_toggle)
	glow_toggle.toggled.connect(_on_glow_toggled)
	glow_row.add_child(glow_toggle)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_END
	btn_row.add_theme_constant_override("separation", 14)
	vb.add_child(btn_row)

	var reset_btn := Button.new()
	reset_btn.name = "ResetButton"
	reset_btn.text = "恢复默认"
	reset_btn.custom_minimum_size = Vector2(118, 40)
	reset_btn.add_theme_font_size_override("font_size", 14)
	reset_btn.add_theme_color_override("font_color", Color(0.94, 0.90, 0.80))
	_style_button(reset_btn, Color(0.08, 0.11, 0.20, 0.92), Color(0.15, 0.18, 0.28, 0.96), Color(0.95, 0.78, 0.34, 0.52), Color(1.0, 0.84, 0.40, 0.95))
	reset_btn.pressed.connect(func():
		AudioManager.play("ui_click", -1.5)
		restore_defaults()
	)
	btn_row.add_child(reset_btn)

	var close_btn := Button.new()
	close_btn.name = "CloseButton"
	close_btn.text = "关闭"
	close_btn.custom_minimum_size = Vector2(118, 40)
	close_btn.add_theme_font_size_override("font_size", 14)
	close_btn.add_theme_color_override("font_color", Color(0.10, 0.07, 0.02))
	_style_button(close_btn, Color(0.95, 0.78, 0.32, 0.96), Color(1.0, 0.88, 0.48, 1.0), Color(1.0, 0.92, 0.62, 0.95), Color(1.0, 0.98, 0.85, 1.0))
	close_btn.pressed.connect(func():
		AudioManager.play("ui_click", -1.5)
		close_panel()
	)
	btn_row.add_child(close_btn)

	_sync_controls()

func open_panel() -> void:
	# 顶栏快捷静音按钮可能已直接改过 AudioManager，打开时以运行时状态为准
	sync_bgm_from_audio(false)
	if glow_toggle != null:
		glow_toggle.text = "开启" if glow_enabled else "关闭"
		glow_toggle.set_pressed_no_signal(glow_enabled)
	_update_volume_label()
	visible = true

func close_panel() -> void:
	if not visible:
		return
	save_settings()
	visible = false
	closed.emit()

func load_settings() -> void:
	bgm_enabled = not AudioManager.bgm_muted
	glow_enabled = true
	var volume_db := clampf(AudioManager.bgm_volume_db, MIN_VOLUME_DB, MAX_VOLUME_DB)

	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		if cfg.has_section_key(CFG_SECTION, "bgm_muted"):
			bgm_enabled = not bool(cfg.get_value(CFG_SECTION, "bgm_muted"))
		elif cfg.has_section_key(CFG_SECTION, "bgm_enabled"):
			bgm_enabled = bool(cfg.get_value(CFG_SECTION, "bgm_enabled"))
		if cfg.has_section_key(CFG_SECTION, "bgm_volume_db"):
			volume_db = clampf(float(cfg.get_value(CFG_SECTION, "bgm_volume_db")), MIN_VOLUME_DB, MAX_VOLUME_DB)
		if cfg.has_section_key(CFG_SECTION, "glow_enabled"):
			glow_enabled = bool(cfg.get_value(CFG_SECTION, "glow_enabled"))

	AudioManager.set_bgm_muted(not bgm_enabled)
	AudioManager.set_bgm_volume_db(volume_db)
	_sync_controls()

func save_settings() -> void:
	bgm_enabled = not AudioManager.bgm_muted
	var cfg := ConfigFile.new()
	# 若已有文件则先读入，保留未来其他设置项
	cfg.load(SAVE_PATH)
	cfg.set_value(CFG_SECTION, "bgm_muted", AudioManager.bgm_muted)
	cfg.set_value(CFG_SECTION, "bgm_volume_db", clampf(AudioManager.bgm_volume_db, MIN_VOLUME_DB, MAX_VOLUME_DB))
	cfg.set_value(CFG_SECTION, "glow_enabled", glow_enabled)
	cfg.save(SAVE_PATH)

func restore_defaults() -> void:
	bgm_enabled = true
	glow_enabled = true
	AudioManager.set_bgm_muted(false)
	AudioManager.set_bgm_volume_db(DEFAULT_BGM_VOLUME_DB)
	_sync_controls()
	save_settings()
	glow_changed.emit(glow_enabled)
	bgm_mute_changed.emit(AudioManager.bgm_muted)

func sync_bgm_from_audio(persist: bool = false) -> void:
	bgm_enabled = not AudioManager.bgm_muted
	if bgm_toggle != null:
		bgm_toggle.set_pressed_no_signal(bgm_enabled)
		bgm_toggle.text = "开启" if bgm_enabled else "关闭"
	if volume_slider != null:
		volume_slider.set_value_no_signal(clampf(AudioManager.bgm_volume_db, MIN_VOLUME_DB, MAX_VOLUME_DB))
	_update_volume_label()
	if persist:
		save_settings()

func _sync_controls() -> void:
	if bgm_toggle != null:
		bgm_toggle.set_pressed_no_signal(bgm_enabled)
		bgm_toggle.text = "开启" if bgm_enabled else "关闭"
	if volume_slider != null:
		volume_slider.set_value_no_signal(clampf(AudioManager.bgm_volume_db, MIN_VOLUME_DB, MAX_VOLUME_DB))
	if glow_toggle != null:
		glow_toggle.set_pressed_no_signal(glow_enabled)
		glow_toggle.text = "开启" if glow_enabled else "关闭"
	_update_volume_label()

func _update_volume_label() -> void:
	if volume_value_label == null or volume_slider == null:
		return
	var db := float(volume_slider.value)
	var pct := roundi((db - MIN_VOLUME_DB) / (MAX_VOLUME_DB - MIN_VOLUME_DB) * 100.0)
	volume_value_label.text = "%d%% · %.1f dB" % [pct, db]

func _on_bgm_toggled(button_pressed: bool) -> void:
	bgm_enabled = button_pressed
	AudioManager.set_bgm_muted(not button_pressed)
	bgm_toggle.text = "开启" if button_pressed else "关闭"
	save_settings()
	bgm_mute_changed.emit(not button_pressed)

func _on_volume_changed(value: float) -> void:
	var db := clampf(value, MIN_VOLUME_DB, MAX_VOLUME_DB)
	AudioManager.set_bgm_volume_db(db)
	_update_volume_label()
	save_settings()

func _on_glow_toggled(button_pressed: bool) -> void:
	glow_enabled = button_pressed
	glow_toggle.text = "开启" if button_pressed else "关闭"
	save_settings()
	glow_changed.emit(glow_enabled)

func _input(event: InputEvent) -> void:
	if not visible or not (event is InputEventKey):
		return
	var ke := event as InputEventKey
	if ke.pressed and not ke.echo and (ke.keycode == KEY_ESCAPE or ke.physical_keycode == KEY_ESCAPE):
		get_viewport().set_input_as_handled()
		AudioManager.play("ui_click", -2.0)
		close_panel()

# ====================== 样式辅助 ======================
func _make_row(parent: Control) -> HBoxContainer:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _box(Color(0.08, 0.11, 0.20, 0.88), Color(0.95, 0.78, 0.34, 0.24), 1, 8))
	parent.add_child(card)
	var mg := MarginContainer.new()
	mg.add_theme_constant_override("margin_left", 14)
	mg.add_theme_constant_override("margin_right", 14)
	mg.add_theme_constant_override("margin_top", 8)
	mg.add_theme_constant_override("margin_bottom", 8)
	card.add_child(mg)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	mg.add_child(hb)
	return hb

func _label(txt: String, font_size: int, col: Color, expand: bool = false) -> Label:
	var lb := Label.new()
	lb.text = txt
	lb.add_theme_font_size_override("font_size", font_size)
	lb.add_theme_color_override("font_color", col)
	if expand:
		lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return lb

func _style_check(btn: CheckButton) -> void:
	btn.add_theme_font_size_override("font_size", 14)
	btn.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))
	btn.add_theme_color_override("font_hover_color", Color(1.0, 0.88, 0.50))
	btn.add_theme_color_override("font_pressed_color", Color(1.0, 0.88, 0.50))

func _box(bg: Color, border: Color, bw: int, radius: int) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = bg
	st.border_color = border
	st.set_border_width_all(bw)
	st.set_corner_radius_all(radius)
	if bw >= 2:
		st.shadow_color = Color(0, 0, 0, 0.48)
		st.shadow_size = 12
	return st

func _style_button(btn: Button, bg: Color, hover_bg: Color, border: Color, hover_border: Color) -> void:
	btn.add_theme_stylebox_override("normal", _box(bg, border, 1, 8))
	btn.add_theme_stylebox_override("hover", _box(hover_bg, hover_border, 2, 8))
	btn.add_theme_stylebox_override("pressed", _box(hover_bg.darkened(0.12), hover_border, 2, 8))
	btn.add_theme_stylebox_override("focus", _box(hover_bg, hover_border, 2, 8))
