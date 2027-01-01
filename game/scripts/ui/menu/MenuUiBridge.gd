extends RefCounted
## 主菜单 UI 树组装、内部模块信号接线、顶栏/弹窗/音频设置联动与输入桥接。

const MenuStyle = preload("res://scripts/ui/menu/MenuStyle.gd")

const PAGE_HOME: int = 0
const PAGE_ROSTER: int = 1

static func connect_internal_signals(menu: Node3D, lan_page: int) -> void:
	menu._home.roster_requested.connect(menu._open_roster)
	menu._home.lan_requested.connect(menu._switch_page.bind(lan_page))
	menu._home.keybinds_requested.connect(menu._open_keybinds)
	menu._home.quick_match_requested.connect(menu._quick_match)
	menu._roster.keybinds_requested.connect(menu._open_keybinds)
	menu._roster.preview_requested.connect(menu._refresh_preview)
	menu._roster.clip_requested.connect(menu.trigger_showcase_clip)
	menu._roster.config_changed.connect(menu._refresh_stage_fmt_btns)
	menu._roster.launch_requested.connect(menu._launch_arena)
	menu._lan.preview_requested.connect(menu._refresh_preview)
	menu._lan.config_changed.connect(menu._refresh_stage_fmt_btns)
	menu._history.reopen_requested.connect(menu._on_history_reopened)
	menu._history.launch_requested.connect(menu._launch_arena)
	menu._showcase.preview_changed.connect(menu._refresh_character_ui)

static func ensure_built(menu: Node3D) -> void:
	if is_instance_valid(menu.ui_root):
		return
	menu._showcase.build_stage()
	build_ui(menu)
	menu.keybind_panel = KeybindPanel.new()
	menu.add_child(menu.keybind_panel)
	menu.settings_panel = SettingsPanel.new()
	menu.add_child(menu.settings_panel)
	menu.keybind_panel.visibility_changed.connect(menu._cancel_stage_drag)
	menu.settings_panel.visibility_changed.connect(menu._cancel_stage_drag)
	menu.settings_panel.glow_changed.connect(menu._on_glow_changed)
	menu.settings_panel.bgm_mute_changed.connect(menu._on_bgm_mute_changed)

static func build_ui(menu: Node3D) -> void:
	var canvas: CanvasLayer = CanvasLayer.new()
	menu.add_child(canvas)
	var root: Control = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(root)
	menu.ui_root = root

	build_top_bar(menu, root)
	menu._showcase.build_plaque(root)
	menu._home.build(root, menu._make_input_mode_capsule("HomeInputModeCapsule"))
	menu._roster.build(root, menu._make_input_mode_capsule("RosterInputModeCapsule"))
	menu._refresh_roster_mode_ui()
	menu._lan.build(root)
	menu._guide.build(root, menu._fit_modal, menu._toggle_guide)

static func build_top_bar(menu: Node3D, root: Control) -> void:
	var refs: Dictionary = menu._chrome.build_top_bar(
		root, menu._on_back_pressed, menu._on_bgm_pressed, menu._on_settings_pressed, menu._toggle_guide, menu._open_history
	)
	menu.top_bar = refs["top_bar"] as Control
	menu.back_btn = refs["back_btn"] as Button
	menu.page_badge_panel = refs["page_badge_panel"] as PanelContainer
	menu.page_badge_label = refs["page_badge_label"] as Label
	menu.bgm_btn = refs["bgm_btn"] as Button
	menu.settings_btn = refs["settings_btn"] as Button
	menu.guide_btn = refs["guide_btn"] as Button
	menu.history_btn = refs["history_btn"] as Button

static func has_modal_open(menu: Node3D) -> bool:
	return (
		is_instance_valid(menu.history_overlay)
		or (is_instance_valid(menu.guide_overlay) and menu.guide_overlay.visible)
		or (is_instance_valid(menu.keybind_panel) and menu.keybind_panel.visible)
		or (is_instance_valid(menu.settings_panel) and menu.settings_panel.visible)
	)

static func handle_input(menu: Node3D, event: InputEvent) -> void:
	if menu._scene_change_requested:
		return
	var cta_disabled: bool = menu.roster_mode_cta != null and menu.roster_mode_cta.disabled
	menu._stage_input.handle_input(
		menu,
		event,
		menu._showcase,
		menu.keybind_panel,
		menu.settings_panel,
		menu.history_overlay,
		menu.guide_overlay,
		int(menu.current_page) == PAGE_HOME,
		int(menu.current_page) == PAGE_ROSTER,
		cta_disabled,
		[menu.page_home, menu.page_roster, menu.page_lan, menu.top_bar, menu.stage_plaque],
		menu._close_history,
		menu._toggle_guide,
		menu._roster.start_roster_match,
		menu._switch_to_home,
		menu._on_stage_action_pressed
	)

static func on_bgm_pressed(menu: Node3D) -> void:
	AudioManager.play("ui_click", -1.5)
	AudioManager.toggle_bgm_mute()
	menu._refresh_bgm_button()
	if menu.settings_panel != null:
		menu.settings_panel.sync_bgm_from_audio(true)

static func on_settings_pressed(menu: Node3D) -> void:
	AudioManager.play("ui_click", -1.5)
	if menu.settings_panel != null:
		menu.settings_panel.open_panel()

static func open_history(menu: Node3D) -> void:
	if is_instance_valid(menu.history_overlay) or menu.guide_overlay.visible or menu.keybind_panel.visible or menu.settings_panel.visible:
		return
	menu._cancel_stage_drag()
	menu._history.open_history(menu.ui_root, menu._fit_modal)

static func toggle_guide(menu: Node3D) -> void:
	if is_instance_valid(menu.history_overlay) or menu.keybind_panel.visible or menu.settings_panel.visible:
		return
	AudioManager.play("ui_click", -1.5)
	menu._cancel_stage_drag()
	menu._guide.toggle()

static func apply_safe_area(menu: Node3D) -> void:
	if menu.ui_root == null:
		return
	menu._finish_panel_transition()
	menu._cancel_stage_drag()
	var overlays: Array[ColorRect] = [menu.guide_overlay, menu.history_overlay]
	menu._chrome.apply_safe_area(menu, menu.ui_root, menu.top_bar, overlays)

static func open_input_mode_settings(menu: Node3D) -> void:
	AudioManager.play("ui_click", -1.5)
	menu._cancel_stage_drag()
	if menu.settings_panel != null and menu.settings_panel.has_method("open_panel"):
		menu.settings_panel.open_panel()

static func on_touch_mode_changed(menu: Node3D) -> void:
	var touch: bool = MenuStyle.is_touch_input_active()
	if menu._touch_layout == int(touch):
		return
	menu._touch_layout = int(touch)
	menu._chrome.apply_touch_mode(
		touch, menu.input_mode_buttons, [menu.page_roster, menu.page_lan], menu.guide_close, menu.history_close
	)
