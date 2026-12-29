extends Container
## 只占血条上方分给文字的空间。按钮仍由外层 HBox 按原来的最小宽度排布。

const NAME_GAP := 18.0
const BADGE_GAP := 6.0
const NAME_SIZE := 22
const SMALL_NAME_SIZE := 16
const DOMAIN_MAX_WIDTH := 176.0
const STATUS_MAX_WIDTH := 212.0
var title := Label.new()
var domain: PanelContainer
var status: PanelContainer
var right_side: bool

func _init(is_right: bool, domain_badge: PanelContainer, status_badge: PanelContainer) -> void:
	right_side = is_right
	domain = domain_badge
	status = status_badge
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 留出结界和一项附加状态的宽度，文字本身不能撑大血条。
	custom_minimum_size = Vector2(232, 30)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.clip_text = true
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if right_side else HORIZONTAL_ALIGNMENT_LEFT
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", NAME_SIZE)
	add_child(title)
	add_child(domain)
	add_child(status)
	sort_children.connect(_layout)

func _width(label: Label, points: int) -> float:
	var font := label.get_theme_font("font")
	if font == null:
		return float(label.text.length() * points)
	return ceilf(font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x) + 4.0

func _badge_width(badge: PanelContainer, limit: float) -> float:
	if not badge.visible or badge.get_child_count() == 0:
		return 0.0
	var label := badge.get_child(0) as Label
	if label == null:
		return 0.0
	var padding := badge.get_theme_stylebox("panel").get_minimum_size().x
	return minf(limit, _width(label, label.get_theme_font_size("font_size")) + padding)

# 坐标从两侧各自的外沿向计时器计算。
func _place(item: Control, x: float, y: float, w: float, h: float) -> void:
	item.size = Vector2(w, h)
	item.position = Vector2(size.x - x - w if right_side else x, floorf(y))

func _layout() -> void:
	if size.x <= 0.0 or not (is_instance_valid(title) and is_instance_valid(domain) and is_instance_valid(status)):
		return
	var domain_w := _badge_width(domain, DOMAIN_MAX_WIDTH)
	var status_w := _badge_width(status, STATUS_MAX_WIDTH)
	var gap := BADGE_GAP if domain_w > 0.0 and status_w > 0.0 else 0.0
	var badges_w := domain_w + gap + status_w
	var room := size.x - (NAME_GAP + badges_w if badges_w > 0.0 else 0.0)
	var points := NAME_SIZE
	var name_w := minf(224.0, _width(title, points))
	if room < name_w and name_w > 0.0:
		points = clampi(floori(NAME_SIZE * room / name_w), SMALL_NAME_SIZE, NAME_SIZE)
		name_w = _width(title, points)
	var wrap := badges_w > 0.0 and room < name_w
	if wrap:
		points = SMALL_NAME_SIZE
	if title.get_theme_font_size("font_size") != points:
		title.add_theme_font_size_override("font_size", points)
	var domain_h := domain.get_combined_minimum_size().y if domain_w > 0.0 else 0.0
	var status_h := status.get_combined_minimum_size().y if status_w > 0.0 else 0.0
	var name_h := title.get_combined_minimum_size().y
	var badge_h := maxf(domain_h, status_h)
	# 顶栏在安全区内有 20px 上边距。双行最多借用 16px，给高字形回退字体留余量。
	custom_minimum_size.y = maxf(30.0, name_h + 4.0 + badge_h - 16.0 if wrap else name_h)
	var top := size.y - badge_h - 4.0 - name_h if wrap else 0.0
	_place(title, 0.0, top, minf(size.x, name_w), name_h if wrap else size.y)
	# 双徽章放不下时，尝试让其中一个和姓名同排，另一项独占下一行。
	if badges_w > size.x:
		var beside := name_w + NAME_GAP
		if beside + domain_w <= size.x:
			_place(domain, beside, top, domain_w, domain_h)
			_place(status, 0.0, size.y - status_h, status_w, status_h)
			return
		if beside + status_w <= size.x:
			_place(status, beside, top, status_w, status_h)
			_place(domain, 0.0, size.y - domain_h, domain_w, domain_h)
			return
	var x := 0.0 if wrap else name_w + NAME_GAP
	var cy := size.y - badge_h * 0.5 if wrap else size.y * 0.5
	if domain_w > 0.0:
		_place(domain, x, cy - domain_h * 0.5, domain_w, domain_h)
	if status_w > 0.0:
		x += domain_w + gap
		_place(status, x, cy - status_h * 0.5, minf(status_w, size.x - x), status_h)
