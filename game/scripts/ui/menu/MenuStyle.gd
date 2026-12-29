extends RefCounted
## 大厅各页共用的控件工厂。每个按钮独立持有样式，选中和悬停时可单独改色。

# 分辨率无关的通用顶部头肩归一化裁剪（新角色缺失 portrait_crop_uv 时的兜底）。
const GENERIC_PORTRAIT_UV := Rect2(0.08, 0.055, 0.80, 0.23)

static func style_box(bg: Color, border: Color, bw: int = 1, radius: int = 10, left_accent: int = 0) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = bg
	st.border_color = border
	st.set_border_width_all(bw)
	if left_accent > 0:
		st.border_width_left = left_accent
	st.set_corner_radius_all(radius)
	return st

static func style_button(btn: Button, bg: Color, hover_bg: Color, border: Color, hover_border: Color, radius: int = 8, left_bar: int = 0) -> void:
	var n := style_box(bg, border, 1, radius, left_bar)
	var h := style_box(hover_bg, hover_border, 2 if left_bar == 0 else 1, radius, left_bar)
	var p := style_box(hover_bg.darkened(0.12), hover_border.lightened(0.15), 2, radius, left_bar)
	var d := style_box(Color(0.06, 0.07, 0.11, 0.45), Color(0.22, 0.26, 0.34, 0.4), 1, radius, left_bar)
	btn.add_theme_stylebox_override("normal", n)
	btn.add_theme_stylebox_override("hover", h)
	btn.add_theme_stylebox_override("pressed", p)
	btn.add_theme_stylebox_override("focus", h)
	btn.add_theme_stylebox_override("disabled", d)

static func load_portrait(cid: String) -> Texture2D:
	var info := GameState.get_char(cid)
	var path := str(info.get("portrait", ""))
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	var source := load(path) as Texture2D
	if source == null:
		return source
	var size: Vector2 = source.get_size()
	if size.x <= 0.0 or size.y <= 0.0:
		return source
	# 分辨率无关归一化 UV 裁剪：唯一真源为 GameState.CHARACTERS[id].portrait_crop_uv；全新角色回退通用顶部头肩。
	var uid := str(info.get("id", cid))
	var uv: Rect2 = GENERIC_PORTRAIT_UV
	var data_uv: Variant = GameState.CHARACTERS.get(uid, {}).get("portrait_crop_uv")
	if data_uv is Rect2:
		uv = data_uv
	var region := Rect2(uv.position * size, uv.size * size)
	# 安全 clamp 到纹理边界内，永不越界。
	region.position.x = clampf(region.position.x, 0.0, size.x)
	region.position.y = clampf(region.position.y, 0.0, size.y)
	region.size.x = clampf(region.size.x, 0.0, size.x - region.position.x)
	region.size.y = clampf(region.size.y, 0.0, size.y - region.position.y)
	var thumbnail := AtlasTexture.new()
	thumbnail.atlas = source
	thumbnail.region = region
	return thumbnail

# ---- 单一真源读取助手：统一从 GameState 读取，杜绝本地重复表。 ----

static func fighter_playstyle(info: Dictionary) -> String:
	var uid := str(info.get("id", ""))
	var fallback := str(info.get("tag", "均衡 · 全能型"))
	return str(GameState.CHARACTERS.get(uid, {}).get("playstyle", fallback))

static func stage_bgm_mood(sid: String) -> String:
	return str(GameState.STAGE_META.get(sid, {}).get("bgm_mood", ""))

static func stage_short_tag(sid: String, fallback: String = "") -> String:
	return str(GameState.STAGE_META.get(sid, {}).get("short_tag", fallback))

static func modal_close_text() -> String:
	return "关闭" if GameState.is_touch_controls_active() else "关闭   Esc"

static func is_touch_input_active() -> bool:
	if GameState.has_method("is_touch_controls_active"):
		return bool(GameState.call("is_touch_controls_active"))
	var mode_value: Variant = GameState.get("touch_control_mode")
	return mode_value != null and int(mode_value) == 1

static func history_button(parent: Control, caption: String, width: int, callback: Callable = Callable(), radius: int = 6) -> Button:
	var btn := Button.new()
	btn.text = caption
	btn.custom_minimum_size = Vector2(width, 34)
	btn.add_theme_font_size_override("font_size", 14)
	btn.add_theme_color_override("font_color", Color("#ffdf98"))
	style_button(btn, Color("#241f1c"), Color("#443421"), Color("#907043"), Color("#ffda80"), radius)
	if callback.is_valid():
		btn.pressed.connect(callback)
	parent.add_child(btn)
	return btn

static func make_label(parent: Control, caption: String, font_size: int, tint: Color) -> Label:
	var label := Label.new()
	label.text = caption
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", tint)
	parent.add_child(label)
	return label

static func modal_card(overlay: ColorRect, fit_card: Callable) -> PanelContainer:
	var card := PanelContainer.new()
	overlay.add_child(card)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card.grow_vertical = Control.GROW_DIRECTION_BOTH
	card.resized.connect(fit_card.bind(card))
	return card

static func nav_card(title_txt: String, desc_txt: String, accent: Color, primary: bool, on_click: Callable) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, 74 if primary else 66)
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	var bg := Color(0.10, 0.09, 0.06, 0.84) if primary else Color(0.05, 0.07, 0.14, 0.78)
	var hbg := Color(0.18, 0.15, 0.06, 0.94) if primary else Color(0.09, 0.12, 0.22, 0.92)
	style_button(btn, bg, hbg, Color(accent.r, accent.g, accent.b, 0.55 if primary else 0.36), Color(accent.r, accent.g, accent.b, 0.98), 8, 5)

	var mg := MarginContainer.new()
	mg.set_anchors_preset(Control.PRESET_FULL_RECT)
	mg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mg.add_theme_constant_override("margin_left", 20); mg.add_theme_constant_override("margin_right", 16)
	mg.add_theme_constant_override("margin_top", 10); mg.add_theme_constant_override("margin_bottom", 10)
	btn.add_child(mg)

	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_theme_constant_override("separation", 2)
	mg.add_child(vb)

	var tl := Label.new()
	tl.text = title_txt
	tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tl.add_theme_font_size_override("font_size", 22 if primary else 19)
	tl.add_theme_color_override("font_color", Color(1.0, 0.90, 0.54) if primary else Color(0.95, 0.97, 1.0))
	vb.add_child(tl)

	var dl := Label.new()
	dl.text = desc_txt
	dl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dl.add_theme_font_size_override("font_size", 12)
	dl.add_theme_color_override("font_color", Color(0.76, 0.84, 0.94, 0.88))
	vb.add_child(dl)

	btn.pressed.connect(func():
		AudioManager.play("ui_click")
		on_click.call()
	)
	return btn

# 五字场地名按 12 px 排版，左右各留 6 px，两页共用同一行宽下限。
static func stage_button(sid: String, height: int) -> Button:
	var btn := Button.new()
	var stage: Dictionary = GameState.STAGE_META.get(sid, {})
	btn.text = stage.get("name", sid)
	btn.tooltip_text = "%s · %s\n♪ 专属配乐：%s" % [btn.text, stage.get("tag", ""), stage_bgm_mood(sid)]
	btn.custom_minimum_size = Vector2(72, height)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.add_theme_font_size_override("font_size", 12)
	return btn

static func style_domain_capsule(btn: Button, selected: bool) -> void:
	var radius := maxi(8, int(btn.custom_minimum_size.y * 0.5))
	if selected:
		style_button(btn, Color(0.40, 0.30, 0.12, 0.98), Color(0.50, 0.38, 0.16, 1.0), Color(0.98, 0.80, 0.38, 1.0), Color(1.0, 0.90, 0.58, 1.0), radius)
		btn.add_theme_color_override("font_color", Color("#ffe7ad"))
	else:
		style_button(btn, Color(0.12, 0.10, 0.07, 0.94), Color(0.22, 0.17, 0.09, 0.98), Color(0.50, 0.39, 0.20, 0.88), Color(0.88, 0.70, 0.34, 0.96), radius)
		btn.add_theme_color_override("font_color", Color(0.80, 0.73, 0.58))

# -------------------- 卡片组件 --------------------
static func portrait_card(cid: String, w: int, h: int, show_tag: bool, on_click: Callable) -> Button:
	var info := GameState.get_char(cid)
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(w, h)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.clip_contents = true
	style_button(btn, Color(0.08, 0.10, 0.19, 0.92), Color(0.14, 0.17, 0.28, 0.98), Color(0.34, 0.42, 0.60, 0.55), Color(info["accent"].r, info["accent"].g, info["accent"].b, 0.95), 10)

	var bg_tex := TextureRect.new()
	bg_tex.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg_tex.offset_left = 3; bg_tex.offset_top = 3; bg_tex.offset_right = -3; bg_tex.offset_bottom = -38 if show_tag else -28
	bg_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg_tex.texture = load_portrait(cid)
	bg_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(bg_tex)

	var footer := ColorRect.new()
	footer.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	footer.offset_top = -38 if show_tag else -28
	footer.color = Color(0.04, 0.05, 0.12, 0.92)
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(footer)

	var accent_line := ColorRect.new()
	accent_line.name = "AccentLine"
	accent_line.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	accent_line.offset_top = -3
	accent_line.color = info["accent"]
	accent_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(accent_line)

	var fvb := VBoxContainer.new()
	fvb.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	fvb.offset_top = -36 if show_tag else -26; fvb.offset_bottom = -4
	fvb.alignment = BoxContainer.ALIGNMENT_CENTER
	fvb.add_theme_constant_override("separation", 0)
	fvb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var nm := Label.new()
	nm.text = str(info["short"])
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.add_theme_font_size_override("font_size", 14)
	nm.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0))
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fvb.add_child(nm)
	if show_tag:
		var tg := Label.new()
		tg.text = str(info["domain"]["name"])
		tg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tg.add_theme_font_size_override("font_size", 11)
		tg.add_theme_color_override("font_color", info["accent"].lightened(0.25))
		tg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		fvb.add_child(tg)
	btn.add_child(fvb)

	btn.pivot_offset = Vector2(w, h) * 0.5
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.resized.connect(func():
		if is_instance_valid(btn):
			btn.pivot_offset = btn.size * 0.5
	)
	btn.mouse_entered.connect(func(): animate_card_hover(btn, cid, true))
	btn.mouse_exited.connect(func(): animate_card_hover(btn, cid, false))

	btn.pressed.connect(on_click)
	return btn

static func card_rest_border_color(cid: String) -> Color:
	var info := GameState.get_char(cid)
	return info["accent"] if cid == GameState.local_char_id else Color(0.32, 0.40, 0.56, 0.50)

static func animate_card_hover(btn: Button, cid: String, hovered: bool) -> void:
	if not is_instance_valid(btn) or not btn.is_inside_tree():
		return
	if btn.has_meta("hover_tw"):
		var prev_tw: Tween = btn.get_meta("hover_tw") as Tween
		if prev_tw != null and prev_tw.is_valid():
			prev_tw.kill()

	btn.pivot_offset = btn.size * 0.5
	var target_scale := Vector2(1.035, 1.035) if hovered else Vector2.ONE
	var target_col := card_rest_border_color(cid)
	if hovered:
		var accent: Color = GameState.get_char(cid)["accent"]
		target_col = accent.lightened(0.22)
		target_col.a = 1.0

	var n := btn.get_theme_stylebox("normal") as StyleBoxFlat
	var h := btn.get_theme_stylebox("hover") as StyleBoxFlat
	var p := btn.get_theme_stylebox("pressed") as StyleBoxFlat
	if hovered and h != null and n != null:
		h.border_color = n.border_color

	var tw := btn.create_tween().set_parallel(true).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(btn, "scale", target_scale, 0.10)
	for st in [n, h, p]:
		if st is StyleBoxFlat:
			tw.tween_property(st, "border_color", target_col, 0.10)
	btn.set_meta("hover_tw", tw)

static func mini_avatar(cid: String, on_click: Callable) -> Button:
	var info := GameState.get_char(cid)
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, 44)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	style_button(btn, Color(0.08, 0.10, 0.19, 0.88), Color(0.14, 0.18, 0.30, 0.96), Color(0.32, 0.40, 0.56, 0.55), info["accent"], 8)

	var hb := HBoxContainer.new()
	hb.set_anchors_preset(Control.PRESET_FULL_RECT)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_theme_constant_override("separation", 8)
	var mg := MarginContainer.new()
	mg.set_anchors_preset(Control.PRESET_FULL_RECT)
	mg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mg.add_theme_constant_override("margin_left", 6); mg.add_theme_constant_override("margin_right", 6)
	mg.add_theme_constant_override("margin_top", 4); mg.add_theme_constant_override("margin_bottom", 4)
	mg.add_child(hb)
	btn.add_child(mg)

	var tr := TextureRect.new()
	tr.custom_minimum_size = Vector2(34, 34)
	tr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tr.texture = load_portrait(cid)
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(tr)

	var lb := Label.new()
	lb.text = str(info["short"])
	lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lb.add_theme_font_size_override("font_size", 13)
	lb.add_theme_color_override("font_color", Color(0.94, 0.96, 1.0))
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(lb)

	btn.pressed.connect(on_click)
	return btn

static func stat_bar(title_txt: String, fill_col: Color) -> Dictionary:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 2)
	var row := HBoxContainer.new()
	var lb := Label.new()
	lb.text = title_txt
	lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lb.add_theme_font_size_override("font_size", 12)
	lb.add_theme_color_override("font_color", Color(0.72, 0.80, 0.92))
	var vl := Label.new()
	vl.add_theme_font_size_override("font_size", 12)
	vl.add_theme_color_override("font_color", fill_col.lightened(0.2))
	row.add_child(lb); row.add_child(vl)
	box.add_child(row)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 7)
	bar.add_theme_stylebox_override("background", style_box(Color(0.03, 0.05, 0.10, 0.9), Color(0, 0, 0, 0), 0, 4))
	bar.add_theme_stylebox_override("fill", style_box(fill_col, Color(0, 0, 0, 0), 0, 4))
	box.add_child(bar)
	return {"box": box, "bar": bar, "val": vl}
