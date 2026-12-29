extends RefCounted
## HUD 共用样式。每次创建独立资源，避免血条、徽章等运行时改色互相影响。

const LOCK_COLOR := Color("#ffda78")

static func flat(fill: Color, radius: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.set_corner_radius_all(radius)
	return style

## 负边距保留 StyleBox 的默认值，由边框宽度决定内容起点。
static func frame(fill: Color, border: Color, width: int, radius: int, pad_x: int = -1, pad_y: int = -1) -> StyleBoxFlat:
	var style := flat(fill, radius)
	style.border_color = border
	style.set_border_width_all(width)
	if pad_x >= 0:
		style.content_margin_left = pad_x
		style.content_margin_right = pad_x
	if pad_y >= 0:
		style.content_margin_top = pad_y
		style.content_margin_bottom = pad_y
	return style

static func gold_frame(fill: Color, padding: int, pad_x: int = -1) -> StyleBoxFlat:
	return frame(fill, Color("#b89657"), 1, 6, padding * 2 if pad_x < 0 else pad_x, padding)

static func action_button(caption: String) -> Button:
	var button := Button.new()
	button.text = caption
	button.focus_mode = Control.FOCUS_NONE
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.add_theme_font_size_override("font_size", 14)
	button.add_theme_color_override("font_color", Color("#ffe2a3"))
	button.add_theme_stylebox_override("normal", gold_frame(Color("#121725e8"), 4))
	button.add_theme_stylebox_override("hover", gold_frame(Color("#514022"), 4))
	button.add_theme_stylebox_override("pressed", gold_frame(Color("#78522f"), 4))
	return button

static func centered_label(points: int) -> Label:
	var label := Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", points)
	return label
