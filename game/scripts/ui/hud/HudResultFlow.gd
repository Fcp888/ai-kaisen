extends RefCounted
## HUD 主循环驱动、回合/KO 过场、结算卡交互与评级动效、舞台/观战提示及训练场帧差控制。

const MinimapRadar = preload("res://scripts/ui/hud/MinimapRadar.gd")
const RankStamp = preload("res://scripts/ui/hud/RankStamp.gd")
const DomainClashBar = preload("res://scripts/ui/hud/DomainClashBar.gd")
const HudCombo = preload("res://scripts/ui/hud/HudCombo.gd")
const HudLayout = preload("res://scripts/ui/hud/HudLayout.gd")
const HudStageInfo = preload("res://scripts/ui/hud/HudStageInfo.gd")
const HudTrainingPanel = preload("res://scripts/ui/hud/HudTrainingPanel.gd")
const HudEventFeed = preload("res://scripts/ui/hud/HudEventFeed.gd")
const HudUiBuilder = preload("res://scripts/ui/hud/HudUiBuilder.gd")
const HudOverlayBridge = preload("res://scripts/ui/hud/HudOverlayBridge.gd")

static func tick_process(hud: Variant, delta: float) -> void:
	var all_f: Array[FighterController] = hud.all_fighters
	if all_f.size() > 2:
		hud._update_alive_caption()
	if bool(hud._touch_mode_enabled) and bool(hud._last_bgm_muted) != AudioManager.bgm_muted:
		hud._refresh_touch_mute()
	hud._update_status_badges()
	var event_rows: Array[Label] = hud._event_rows
	if not event_rows.is_empty():
		hud._update_events()
	var next_time: float = float(hud.ui_time) + delta
	hud.ui_time = next_time
	var minimap: MinimapRadar = hud._minimap
	if minimap != null and minimap.visible:
		minimap.anim_time = next_time
		minimap.queue_redraw()
	var goal: int = int(hud._goal)
	if goal > 1 and all_f.size() <= 2:
		var pop: Vector2 = hud._pop
		var wins: Vector2i = hud._wins
		if pop != Vector2.ZERO or wins.x == goal - 1 or wins.y == goal - 1:
			hud._pop = (pop - Vector2.ONE * delta).max(Vector2.ZERO)
			var timer_lbl: Label = hud.timer_label
			timer_lbl.queue_redraw()
	hud._update_hover()
	hud._update_edges(delta)
	hud._update_bars(delta)
	hud._update_combo_damage()
	hud._update_skills(delta)
	hud._sync_combo_decay()
	hud._update_training_telemetry()
	var b_timer: float = float(hud.banner_timer)
	if b_timer > 0.0:
		b_timer -= delta
		hud.banner_timer = b_timer
		if b_timer <= 0.0:
			var banner_lbl: Label = hud.banner_label
			banner_lbl.text = ""
	hud._update_screen_fx(delta)

static func on_rematch_pressed(hud: Variant) -> void:
	var rematch: Button = hud._rematch
	if rematch.disabled or NetworkManager.is_lan_active():
		return
	AudioManager.play("ui_click")
	hud._reset_touch_ult_ready()
	hud.rematch_requested.emit()
	hud.rematch_pressed.emit()

static func on_lobby_pressed(hud: Variant) -> void:
	AudioManager.play("ui_click")
	hud.return_lobby_requested.emit()
	hud.menu_pressed.emit()

static func on_result_visibility_changed(hud: Variant) -> void:
	var rp: PanelContainer = hud.result_panel
	if rp.visible:
		hud._clear_events()
		hud.set_spectator_hint("")
		var dirs: Array[Dictionary] = hud._hit_directions
		dirs.clear()
	hud._refresh_minimap_visibility()
	hud._refresh_touch_active()
	hud._refresh_air_badge_visibility()

static func set_round_score(hud: Variant, p1_w: int, p2_w: int, to_win: int) -> void:
	var next: Vector2i = Vector2i(maxi(0, p1_w), maxi(0, p2_w))
	var wins: Vector2i = hud._wins
	var goal: int = int(hud._goal)
	if next == wins and to_win == goal:
		return
	var pop: Vector2 = hud._pop
	for side: int in 2:
		if next[side] != wins[side] or goal != to_win:
			pop[side] = 0.26 if next[side] > wins[side] else 0.0
	hud._pop = pop
	hud._goal = to_win
	hud._wins = next
	var timer_lbl: Label = hud.timer_label
	timer_lbl.queue_redraw()

static func set_cinematic_ko(hud: Variant, active: bool) -> void:
	if bool(hud._cinematic) == active:
		return
	hud._cinematic = active
	hud._refresh_air_badge_visibility()
	hud._refresh_touch_active()
	var old_fade: Tween = hud._ko_fade
	if old_fade != null:
		old_fade.kill()
	var combat: Control = hud._combat
	combat.show()
	var fade: Tween = hud.create_tween().set_ignore_time_scale(true)
	fade.tween_property(combat, "modulate:a", 0.0 if active else 1.0, 0.28).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	if active:
		fade.tween_callback(combat.hide)
	hud._ko_fade = fade

static func update_domain_clash(hud: Variant, active: bool, p1_name_txt: String, p2_name_txt: String, p1_col: Color, p2_col: Color, balance: float, time_left: float) -> void:
	var bar: DomainClashBar = hud.domain_clash_bar
	if bar == null:
		return
	if bar.visible != active:
		bar.visible = active
	if active:
		bar.set_state(p1_name_txt, p2_name_txt, p1_col, p2_col, balance, time_left)

static func clear_domain_badges(hud: Variant) -> void:
	var b1: PanelContainer = hud.p1_domain_badge
	if is_instance_valid(b1) and b1.visible:
		b1.hide()
	var b2: PanelContainer = hud.p2_domain_badge
	if is_instance_valid(b2) and b2.visible:
		b2.hide()

static func set_lock_mode(hud: Variant, is_locked: bool, target_name: String) -> void:
	hud._is_locked_ui = is_locked
	hud._lock_target_name_ui = target_name
	var tc: MobileTouchControls = hud.touch_controls
	if is_instance_valid(tc):
		tc.set_lock_state(is_locked)
	hud._refresh_lock_badge_text()

static func set_stage_label(hud: Variant, stage_name: String, fmt_label: String) -> void:
	var caption: String = "%s · %s" % [stage_name, fmt_label]
	if str(hud._stage_caption) == caption:
		return
	hud._stage_caption = caption
	hud._refresh_stage_caption()

static func set_lan_status_badge(hud: Variant, text: String, accent: Color) -> void:
	var status: String = text.strip_edges()
	var ping_lbl: Label = hud.ping_label
	if not status.is_empty() and ping_lbl.get_theme_color("font_color") != accent:
		ping_lbl.add_theme_color_override("font_color", accent)
	if str(hud._lan_status) == status:
		return
	hud._lan_status = status
	hud._update_alive_caption(true)

static func update_alive_caption(hud: Variant, force_refresh: bool) -> void:
	var counts: Vector3i = HudStageInfo.alive_counts(hud.all_fighters, str(hud._lan_status))
	if counts == hud._alive_counts:
		if force_refresh:
			hud._refresh_stage_caption()
		return
	hud._alive_counts = counts
	hud._alive_caption_sig = HudStageInfo.alive_suffix(counts)
	hud._refresh_stage_caption()

static func refresh_stage_caption(hud: Variant) -> void:
	var lan_active: bool = NetworkManager.is_lan_active()
	var scale_mode: int = HudStageInfo.arena_scale_mode()
	hud._caption_lan_active = lan_active
	hud._caption_ping = NetworkManager.current_ping_ms
	hud._caption_scale = scale_mode
	HudStageInfo.refresh_caption(hud.ping_label, str(hud._stage_caption), str(hud._alive_caption_sig), str(hud._lan_status), scale_mode, lan_active)

static func set_spectator_hint(hud: Variant, text: String) -> void:
	var hint: Label = hud._spectator_hint
	if hint == null:
		return
	var clean: String = text.strip_edges()
	hint.text = clean
	var rp: PanelContainer = hud.result_panel
	var can_show: bool = not clean.is_empty() and (rp == null or not rp.visible)
	hint.visible = can_show
	if can_show:
		hud._layout_spectator_hint()

static func layout_spectator_hint(hud: Variant) -> void:
	var hint: Label = hud._spectator_hint
	var safe_root: Control = hud._safe_root
	if hint == null or not hint.visible or safe_root == null:
		return
	var rp: PanelContainer = hud.result_panel
	if rp != null and rp.visible:
		hud.set_spectator_hint("")
		return
	var raw_intro: Label = hud._stage_intro
	var intro: Label = raw_intro if is_instance_valid(raw_intro) else null
	HudLayout.layout_spectator_hint(hint, safe_root, intro, hud._minimap, hud.touch_controls)

static func set_training_frame_advantage(hud: Variant, adv_frames: int) -> void:
	var lbl: Label = hud._frame_adv_label
	if int(hud.last_frame_advantage) == adv_frames and lbl.text != "帧差 --":
		return
	hud.last_frame_advantage = adv_frames
	HudTrainingPanel.show_advantage(lbl, adv_frames)

static func reset_frame_advantage(hud: Variant) -> void:
	hud._previous_p2_stun = 0.0
	hud.last_frame_advantage = 0
	var lbl: Label = hud._frame_adv_label
	if lbl.text != "帧差 --":
		lbl.text = "帧差 --"
		lbl.add_theme_color_override("font_color", Color("#A8C5E8"))

static func clear_training_hit_telemetry(hud: Variant) -> void:
	hud._last_hit_damage = 0.0
	hud._hit_kind = ""
	hud._hit_display = Vector3i(-1, -1, -1)
	var lab: HudTrainingPanel = hud._lab
	if is_instance_valid(lab):
		lab.clear_hit_telemetry()

static func refresh_training_spot_text(hud: Variant) -> void:
	var btn: Button = hud._spot_button
	if btn != null:
		var format_text: String = "站位: %s" if bool(hud._touch_mode_enabled) else "站位: %s [F3]"
		btn.text = format_text % HudUiBuilder.TRAINING_SPOTS[int(hud._spot_index)]

static func track_duel_hp(hud: Variant, current: float) -> void:
	var damage: float = maxf(0.0, float(hud._last_hp) - current)
	hud._duel_damage = float(hud._duel_damage) + damage
	if damage > 0.0:
		hud._last_hit_damage = damage
	hud._last_hp = current

static func on_combo_changed(hud: Variant, count: int) -> void:
	var local_f: FighterController = hud._local_fighter
	if is_instance_valid(local_f):
		hud._combo_dmg_prop_count = int(local_f.combo_count)
	hud._sync_combo_damage(count)
	hud._peak_combo = maxi(int(hud._peak_combo), count)
	if count >= 1:
		hud._melee_flash = 1.0
	var combo_view: HudCombo = hud._combo_view
	hud._combo_tween = combo_view.show_count(hud, count, hud._combo_tween)

static func push_event(hud: Variant, text: String, accent: Color) -> void:
	var rp: PanelContainer = hud.result_panel
	if not bool(hud.is_node_ready()) or rp.visible or text.strip_edges().is_empty():
		return
	HudEventFeed.push(hud._event_feed, hud._event_rows, hud._event_times, text, accent)
	hud._update_events()

static func clear_events(hud: Variant) -> void:
	var rows: Array[Label] = hud._event_rows
	var times: Array[int] = hud._event_times
	while not rows.is_empty():
		HudEventFeed.drop(rows, times)

static func pop_banner(label: Label, previous: Tween) -> Tween:
	if previous != null:
		previous.kill()
	label.pivot_offset = label.size * 0.5
	label.scale = Vector2.ONE * 1.24
	var tween: Tween = label.create_tween().set_ignore_time_scale(true)
	tween.tween_property(label, "scale", Vector2.ONE, 0.2).from(Vector2.ONE * 1.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	return tween

static func apply_result_rank(hud: Variant, rank_key: String) -> void:
	var stamp: RankStamp = hud._result_rank_stamp
	if stamp == null:
		return
	var style: Dictionary = HudOverlayBridge.RESULT_RANK_STYLES.get(rank_key, HudOverlayBridge.RESULT_RANK_STYLES["B"])
	var col: Color = style["color"]
	stamp.set_rank(rank_key, str(style["epithet"]), col)
	stamp.show()

static func animate_rank_stamp(hud: Variant) -> void:
	if not bool(hud.is_inside_tree()):
		return
	var stamp: RankStamp = hud._result_rank_stamp
	if stamp == null or not is_instance_valid(stamp):
		return
	var rp: PanelContainer = hud.result_panel
	if rp == null or not rp.visible:
		return
	var old_tween: Tween = hud._result_rank_tween
	if old_tween != null and old_tween.is_valid():
		old_tween.kill()
	stamp.pivot_offset = stamp.size * 0.5
	stamp.scale = Vector2.ONE * 1.55
	stamp.modulate = Color.WHITE
	var tween: Tween = hud.create_tween().set_ignore_time_scale(true)
	tween.tween_property(stamp, "scale", Vector2.ONE, 0.26).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	hud._result_rank_tween = tween

static func update_minimap(hud: Variant, arena_r: float, fighters: Array, local_f: Node, domain_info: Dictionary, pickups: Array) -> void:
	var minimap: MinimapRadar = hud._minimap
	if minimap == null:
		return
	hud._minimap_should_show = minimap.update_from_arena(arena_r, fighters, local_f, hud._valid_local_fighter(), domain_info, pickups)
	hud._refresh_minimap_visibility()
