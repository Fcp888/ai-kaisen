extends RefCounted
## 领域过场全面屏 SafeArea 排布、结界形态判定与字幕斩入播放/复位流程。

const CutinRibbonDraw = preload("res://scripts/ui/cutin/CutinRibbonDraw.gd")
const CutinDissolveFx = preload("res://scripts/ui/cutin/CutinDissolveFx.gd")
const CutinCharEmblem = preload("res://scripts/ui/cutin/CutinCharEmblem.gd")

const STREAK_OFFSETS: Array[float] = [0.0, 0.018, 0.17, 0.36, 0.39, 0.61, 0.78, 0.796]
const BAND_H: float = 140.0
const STRIP_H: float = 130.0
const RIBBON_H: float = 220.0
const RIBBON_SLOPE: float = 0.04
const RIBBON_BLEED: float = 96.0
const SEAL_SIZE: float = 88.0
const SEAL_GAP: float = 16.0
const TEXT_BLOCK_W: float = 500.0
const BRACKET_PAD_X: float = 26.0
const BRACKET_HALF_H: float = 59.0

static func layout_banner(dc: Variant) -> void:
	var banner_wrap: Control = dc._banner_wrap
	var banner_bar: CutinRibbonDraw.SlantRibbon = dc._banner_bar
	if not bool(dc.is_inside_tree()) or bool(dc.is_queued_for_deletion()) or not is_instance_valid(banner_wrap) or not is_instance_valid(banner_bar):
		return
	var w: float = banner_wrap.size.x
	var h: float = banner_wrap.size.y
	if w <= 1.0 or h <= 1.0:
		return
	var insets: Vector4 = dc._compute_safe_insets()
	var safe_l: float = insets.x
	var safe_t: float = insets.y
	var safe_r: float = insets.z
	var safe_b: float = insets.w
	var cx: float = safe_l + maxf(w - safe_l - safe_r, 1.0) * 0.5
	var cy: float = safe_t + maxf(h - safe_t - safe_b, 1.0) * 0.5
	banner_bar.offset_left = 0.0
	banner_bar.offset_right = 0.0
	banner_bar.offset_top = cy - BAND_H * 0.5
	banner_bar.offset_bottom = cy + BAND_H * 0.5
	banner_bar.pivot_offset = Vector2(0.0, BAND_H * 0.5)
	var banner_vb: VBoxContainer = dc._banner_vb
	var minimum: Vector2 = banner_vb.get_combined_minimum_size()
	var text_w: float = maxf(TEXT_BLOCK_W, minimum.x)
	var text_h: float = maxf(BAND_H, minimum.y)
	var group_w: float = SEAL_SIZE + SEAL_GAP + text_w
	var safe_w: float = maxf(1.0, w - safe_l - safe_r - 12.0)
	var safe_h: float = maxf(1.0, h - safe_t - safe_b - 12.0)
	var fit: float = minf(1.0, minf(safe_w / (group_w + BRACKET_PAD_X * 2.0), safe_h / (text_h * 1.15)))
	var content: Control = dc._content
	content.pivot_offset = Vector2(cx, BAND_H * 0.5)
	content.scale = Vector2.ONE * fit
	var group_left: float = cx - group_w * 0.5
	var bracket_hw: float = group_w * 0.5 + BRACKET_PAD_X
	var seal: CutinRibbonDraw.SealEmblem = dc._seal
	seal.position = Vector2(group_left, BAND_H * 0.5 - SEAL_SIZE * 0.5)
	seal.size = Vector2(SEAL_SIZE, SEAL_SIZE)
	seal.pivot_offset = Vector2(SEAL_SIZE, SEAL_SIZE) * 0.5
	banner_vb.position = Vector2(group_left + SEAL_SIZE + SEAL_GAP, (BAND_H - text_h) * 0.5)
	banner_vb.size = Vector2(text_w, text_h)
	CutinRibbonDraw.layout_brackets(dc._brackets, cx, BAND_H, bracket_hw, BRACKET_HALF_H)
	dc._layout_portrait(w, safe_h, cx + bracket_hw * fit, safe_r, cy)
	var skip_label: Label = dc._skip_label
	if skip_label != null:
		skip_label.pivot_offset = Vector2(236.0, 28.0)
		skip_label.scale = Vector2.ONE * clampf((safe_w - 24.0) / 236.0, 0.01, 1.0)
		skip_label.offset_left = -260.0 - safe_r
		skip_label.offset_right = -24.0 - safe_r
		skip_label.offset_top = -44.0 - safe_b
		skip_label.offset_bottom = -16.0 - safe_b
	var veil: CutinRibbonDraw.CutinVeil = dc._cutin_canvas
	if veil != null:
		veil.queue_redraw()
	banner_bar.queue_redraw()
	if seal != null:
		seal.queue_redraw()

static func play_banner_sound(dc: Variant, force_clash: bool) -> void:
	if bool(dc._active) or not is_instance_valid(AudioManager) or AudioManager.is_queued_for_deletion() or not AudioManager.has_method("play"):
		return
	var sound: String = "impact_domain" if force_clash else "skill_domain"
	for player: Node in AudioManager.get_children():
		if player is AudioStreamPlayer and not player.is_queued_for_deletion() and player.playing and player.stream != null:
			if player.stream.resource_path == "res://assets/audio/%s.wav" % sound:
				return
	if force_clash:
		AudioManager.play("impact_domain", -1.5, 0.04)
		return
	AudioManager.play("skill_domain", -3.0)

static func is_closed_domain_mode(dc: Variant, caster_slot: int) -> bool:
	if caster_slot >= 0 and GameState.has_method("is_closed_domain"):
		return bool(GameState.is_closed_domain(caster_slot))
	var arena: Node = dc.get_parent()
	if arena != null and is_instance_valid(arena) and "_active_domain_closed_cache" in arena:
		return bool(arena.get("_active_domain_closed_cache"))
	var owner_slot: int = _current_domain_owner_slot(arena)
	if owner_slot >= 0 and GameState.has_method("is_closed_domain"):
		return bool(GameState.is_closed_domain(owner_slot))
	var barrier_closed: Variant = _active_barrier_closed(arena)
	if barrier_closed != null:
		return bool(barrier_closed)
	if GameState.has_method("is_closed_domain"):
		return bool(GameState.call("is_closed_domain"))
	var mode_v: Variant = GameState.get("domain_barrier_mode")
	return true if mode_v == null else int(mode_v) == 0

static func _current_domain_owner_slot(arena: Node) -> int:
	if arena == null or not is_instance_valid(arena) or not arena.has_method("get_domain_owner"):
		return -1
	var owner: Variant = arena.call("get_domain_owner")
	if owner == null or not is_instance_valid(owner) or not ("fighter_slot" in owner):
		return -1
	return int(owner.get("fighter_slot"))

static func _active_barrier_closed(arena: Node) -> Variant:
	if arena == null or not is_instance_valid(arena) or not ("domain_overlay" in arena):
		return null
	var overlay: Variant = arena.get("domain_overlay")
	if overlay == null or not is_instance_valid(overlay) or not bool(overlay.get("is_active")):
		return null
	return overlay.get("is_closed_barrier")

static func play_banner_cutin(dc: Variant, char_id: String, clash_counter: bool, caster_slot: int) -> void:
	var banner_wrap: Control = dc._banner_wrap
	if not bool(dc.is_inside_tree()) or not is_instance_valid(banner_wrap) or bool(dc.is_queued_for_deletion()):
		return
	if bool(dc._banner_active):
		dc._stop_banner_only()
	dc._play_banner_sound(clash_counter)
	var c_info: Dictionary = GameState.get_char(char_id)
	var d_info: Dictionary = GameState.get_domain(char_id)
	var palette: Array[Color] = dc._cutin_palette(char_id, d_info)
	var pri: Color = palette[0]
	var sec: Color = palette[1]
	var closed_mode: bool = dc._apply_domain_mode_badge(clash_counter, caster_slot)
	var banner_rule: Label = dc._banner_rule
	banner_rule.text = dc._cutin_rule(char_id, d_info)
	banner_rule.visible = not banner_rule.text.is_empty()
	banner_rule.add_theme_color_override("font_color", sec.lerp(Color("#e4eafa"), 0.70))
	var brackets: Array[ColorRect] = dc._brackets
	for i: int in brackets.size():
		var bar: ColorRect = brackets[i]
		bar.color = sec if i % 4 < 2 else pri
		bar.pivot_offset.x = bar.size.x if i < 4 else 0.0
		bar.scale.x = 0.0
	var banner_sub: Label = dc._banner_sub
	banner_sub.text = ("领域反制 · 阵法对顶  ·  %s" if clash_counter else "领域展开  ·  %s") % str(c_info.get("short", char_id))
	banner_sub.add_theme_color_override("font_color", sec.lightened(0.2))
	var style: Dictionary = CutinCharEmblem.get_style(char_id)
	var banner_title: Label = dc._banner_title
	banner_title.text = "「 %s 」" % str(d_info.get("name", "领域展开"))
	banner_title.add_theme_color_override("font_color", style["title_color"] as Color)
	var banner_bar: CutinRibbonDraw.SlantRibbon = dc._banner_bar
	var seal: CutinRibbonDraw.SealEmblem = dc._seal
	CutinRibbonDraw.apply_ribbon_theme(banner_bar, seal, pri, sec, closed_mode, clash_counter, char_id)
	var burn_color: Color = CutinDissolveFx.resolve_burn_color(pri, sec, clash_counter)
	CutinDissolveFx.prepare_target(banner_bar, burn_color)
	var speedlines: Array[ColorRect] = dc._speedlines
	var streak_deg: float = float(style["streak_deg"])
	var cross_streaks: bool = bool(style["cross_streaks"])
	for i: int in speedlines.size():
		speedlines[i].color = Color(pri if i % 2 == 0 else sec, 0.18 if i % 3 == 0 else 0.28)
		speedlines[i].rotation_degrees = -streak_deg if (cross_streaks and i % 2 == 1) else streak_deg
	dc._portrait_pri = pri
	dc._portrait_sec = sec
	banner_wrap.visible = true
	dc._load_portrait(c_info)
	dc._layout_banner()
	dc._move_speedlines(0.0)
	dc._backdrop.visible = false
	dc._player.visible = false
	dc._skip_label.visible = false
	dc._banner_active = true
	dc.visible = true
	banner_wrap.modulate.a = 0.0
	banner_bar.scale = Vector2(1.0, float(style["bar_scale_y0"]))
	banner_bar.pivot_offset = Vector2(0.0, BAND_H * 0.5)
	var s0: float = float(style["seal_scale0"])
	seal.scale = Vector2(s0, s0)
	seal.rotation = float(style["seal_rot0"])
	seal.pivot_offset = Vector2(SEAL_SIZE, SEAL_SIZE) * 0.5
	var portrait_root: Node2D = dc._portrait_root
	portrait_root.position = Vector2(float(style["portrait_dx"]), 0.0)
	var bar_trans: Tween.TransitionType = int(style["bar_trans"]) as Tween.TransitionType
	var seal_trans: Tween.TransitionType = int(style["seal_trans"]) as Tween.TransitionType
	var port_trans: Tween.TransitionType = int(style["portrait_trans"]) as Tween.TransitionType
	var tw: Tween = dc.create_tween().set_ignore_time_scale(true)
	tw.set_parallel(true)
	tw.tween_property(banner_wrap, "modulate:a", 1.0, float(style["fade_dur"])).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(banner_bar, "scale:y", 1.0, float(style["bar_dur"])).set_trans(bar_trans).set_ease(Tween.EASE_OUT)
	tw.tween_property(seal, "scale", Vector2.ONE, float(style["seal_dur"])).set_trans(seal_trans).set_ease(Tween.EASE_OUT)
	if not is_zero_approx(seal.rotation):
		tw.tween_property(seal, "rotation", 0.0, float(style["seal_dur"])).set_trans(seal_trans).set_ease(Tween.EASE_OUT)
	tw.tween_property(portrait_root, "position", Vector2.ZERO, float(style["portrait_dur"])).set_trans(port_trans).set_ease(Tween.EASE_OUT)
	var b_dur: float = float(style["bracket_dur"])
	for bar: ColorRect in brackets:
		tw.tween_property(bar, "scale:x", 1.0, b_dur).set_trans(bar_trans).set_ease(Tween.EASE_OUT)
	tw.tween_method(dc._move_speedlines, 0.0, 1.0, 0.70)
	tw.set_parallel(false)
	tw.tween_property(banner_wrap, "modulate:a", 0.0, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(banner_bar, "scale:y", 0.08, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	CutinDissolveFx.bind_exit_tween(tw, banner_bar, burn_color, 0.22)
	tw.finished.connect(dc._stop_banner_only, CONNECT_ONE_SHOT)
	dc._banner_tween = tw

static func stop_banner_only(dc: Variant) -> void:
	var tw: Tween = dc._banner_tween
	if tw != null and tw.is_valid():
		tw.kill()
	dc._banner_tween = null
	dc._banner_active = false
	dc._portrait_tex = null
	dc._last_portrait_key = ""
	var portrait_poly: Polygon2D = dc._portrait_poly
	if is_instance_valid(portrait_poly):
		portrait_poly.texture = null
	var portrait_root: Node2D = dc._portrait_root
	if is_instance_valid(portrait_root):
		portrait_root.position = Vector2.ZERO
		portrait_root.hide()
	var banner_bar: CutinRibbonDraw.SlantRibbon = dc._banner_bar
	if is_instance_valid(banner_bar):
		banner_bar.scale = Vector2.ONE
		CutinDissolveFx.reset_target(banner_bar)
	var seal: CutinRibbonDraw.SealEmblem = dc._seal
	if is_instance_valid(seal):
		seal.scale = Vector2.ONE
		seal.rotation = 0.0
	var brackets: Array[ColorRect] = dc._brackets
	for bar: ColorRect in brackets:
		if is_instance_valid(bar):
			bar.scale = Vector2.ONE
	var banner_wrap: Control = dc._banner_wrap
	if is_instance_valid(banner_wrap):
		banner_wrap.modulate.a = 1.0
		banner_wrap.visible = false
	if not bool(dc._active):
		dc.visible = false
