extends CanvasLayer
class_name DomainCutin
## 外挂领域展开动画/过场视频播放槽 + 国漫烫金文字过场（无外部 .ogv 时自动显示不挡视野的极速字幕斩入）。

signal finished(char_id: String)

var _player: VideoStreamPlayer = null
var _backdrop: ColorRect = null
var _skip_label: Label = null
var _banner_wrap: Control = null
var _banner_bar: ColorRect = null
var _banner_line_top: ColorRect = null
var _banner_line_bot: ColorRect = null
var _banner_sub: Label = null
var _banner_title: Label = null
var _banner_rule_row: HBoxContainer = null
var _banner_mode_badge: PanelContainer = null
var _banner_mode_tag: Label = null
var _banner_rule: Label = null
var _brackets: Array[ColorRect] = []
var _speedlines: Array[ColorRect] = []
const STREAK_OFFSETS := [0.0, 0.018, 0.17, 0.36, 0.39, 0.61, 0.78, 0.796]
const RULES := {
	"whale": "敌方动即扣血扣蓝 · 自身回蓝加速",
	"claude": "全域合规沉默脉冲 · 强封对手技能",
	"chatgpt": "高频算力过载领域 · 压制移速与节奏",
	"gemini": "星轨矩阵自动落击 · 技能冷却大幅加快",
}
const ACCENTS := {
	"whale": [Color("#37cce1"), Color("#e6ba56")],
	"claude": [Color("#df374c"), Color("#e8b352")],
	"chatgpt": [Color("#36cd95"), Color("#52d8e3")],
	"gemini": [Color("#9862ed"), Color("#c6caff")],
}
var _banner_tween: Tween = null
var _active: bool = false
var _banner_active: bool = false
var _active_char: String = ""
var _elapsed: float = 0.0
const MAX_DURATION: float = 6.0

func _ready() -> void:
	layer = 40
	visible = false
	_backdrop = ColorRect.new()
	_backdrop.color = Color(0.02, 0.02, 0.05, 0.85)
	_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_backdrop)

	_player = VideoStreamPlayer.new()
	_player.set_anchors_preset(Control.PRESET_FULL_RECT)
	_player.expand = true
	_player.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_player.finished.connect(stop_cutin)
	add_child(_player)

	_skip_label = Label.new()
	_skip_label.text = "按任意键 / 点击跳过动画"
	_skip_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_skip_label.offset_left = -220
	_skip_label.offset_right = -24
	_skip_label.offset_top = -44
	_skip_label.offset_bottom = -16
	_skip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_skip_label.add_theme_font_size_override("font_size", 14)
	_skip_label.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.72))
	add_child(_skip_label)

	# 无外挂 .ogv 时使用的极速国漫烫金斩入字条（不阻挡鼠标/操作，不盖满屏）
	_banner_wrap = Control.new()
	_banner_wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	_banner_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_wrap.visible = false
	add_child(_banner_wrap)

	_banner_bar = ColorRect.new()
	_banner_bar.color = Color(0.012, 0.016, 0.04, 0.90)
	_banner_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_banner_bar.offset_top = -248
	_banner_bar.offset_bottom = -108
	_banner_bar.anchor_top = 0.5
	_banner_bar.anchor_bottom = 0.5
	_banner_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_bar.clip_contents = true
	_banner_wrap.add_child(_banner_bar)

	# 先画斜线，让边框、角标和文字始终在上层。
	for i in STREAK_OFFSETS.size():
		var streak := ColorRect.new()
		streak.mouse_filter = Control.MOUSE_FILTER_IGNORE
		streak.size = Vector2(3 if i % 3 == 0 else 1.5, 200)
		streak.rotation_degrees = 32.0
		_banner_bar.add_child(streak)
		_speedlines.append(streak)

	_banner_line_top = ColorRect.new()
	_banner_line_top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_banner_line_top.offset_bottom = 3
	_banner_line_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_bar.add_child(_banner_line_top)

	_banner_line_bot = ColorRect.new()
	_banner_line_bot.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_banner_line_bot.offset_top = -3
	_banner_line_bot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_bar.add_child(_banner_line_bot)

	# 四角短折线围住文字，左右从中心向外展开。
	for x in [-1, 1]:
		for y in [-1, 1]:
			for length in [Vector2(44, 2), Vector2(2, 16)]:
				var bar := ColorRect.new()
				bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
				_banner_bar.add_child(bar)
				bar.set_anchors_preset(Control.PRESET_CENTER)
				bar.size = length
				bar.position = _banner_bar.size * 0.5 + Vector2(x * (336 - length.x / 2), y * (59 - length.y / 2)) - length / 2
				_brackets.append(bar)

	var vb := VBoxContainer.new()
	vb.set_anchors_preset(Control.PRESET_FULL_RECT)
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 3)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_bar.add_child(vb)

	_banner_sub = Label.new()
	_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_sub.add_theme_font_size_override("font_size", 15)
	_banner_sub.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.92))
	_banner_sub.add_theme_constant_override("outline_size", 3)
	vb.add_child(_banner_sub)

	_banner_title = Label.new()
	_banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_title.add_theme_font_size_override("font_size", 42)
	_banner_title.add_theme_color_override("font_outline_color", Color(0.02, 0.02, 0.05, 0.96))
	_banner_title.add_theme_constant_override("outline_size", 6)
	vb.add_child(_banner_title)

	_banner_rule_row = HBoxContainer.new()
	_banner_rule_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_banner_rule_row.add_theme_constant_override("separation", 12)
	_banner_rule_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(_banner_rule_row)

	_banner_mode_badge = PanelContainer.new()
	_banner_mode_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_mode_badge.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_banner_mode_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_banner_rule_row.add_child(_banner_mode_badge)

	_banner_mode_tag = Label.new()
	_banner_mode_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_mode_tag.add_theme_font_size_override("font_size", 15)
	_banner_mode_tag.add_theme_constant_override("outline_size", 3)
	_banner_mode_tag.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.06, 0.95))
	_banner_mode_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_mode_badge.add_child(_banner_mode_tag)

	_banner_rule = Label.new()
	_banner_rule.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_rule.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_banner_rule.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_banner_rule.add_theme_font_size_override("font_size", 17)
	_banner_rule.add_theme_constant_override("outline_size", 3)
	_banner_rule.add_theme_color_override("font_outline_color", Color("#08101d"))
	_banner_rule_row.add_child(_banner_rule)

static func resolve_cutin_path(char_id: String) -> String:
	var fname := "%s_domain.ogv" % char_id
	var res_path := "res://assets/cutins/%s" % fname
	if ResourceLoader.exists(res_path):
		return res_path
	var user_path := "user://cutins/%s" % fname
	if FileAccess.file_exists(user_path):
		return user_path
	return ""

static func has_cutin(char_id: String) -> bool:
	return resolve_cutin_path(char_id) != ""

func try_play(char_id: String) -> bool:
	var path := resolve_cutin_path(char_id)
	if path == "":
		_play_banner_cutin(char_id)
		return false
	var stream: VideoStream = null
	if path.begins_with("res://"):
		stream = load(path) as VideoStream
	else:
		var ogv := VideoStreamTheora.new()
		ogv.file = path
		stream = ogv
	if stream == null:
		_play_banner_cutin(char_id)
		return false
	_stop_banner_only()
	_backdrop.visible = true
	_player.visible = true
	_skip_label.visible = true
	_player.stream = stream
	_active = true
	_active_char = char_id
	_elapsed = 0.0
	visible = true
	_player.play()
	return true

func _play_banner_sound() -> void:
	if _active or not AudioManager.has_method("play"):
		return
	# ????????????????????????
	for player in AudioManager.get_children():
		if player is AudioStreamPlayer and player.playing and player.stream != null:
			if player.stream.resource_path == "res://assets/audio/skill_domain.wav":
				return
	AudioManager.play("skill_domain", -3.0)

func _move_speedlines(progress: float) -> void:
	var span := _banner_bar.size.x + 120.0
	for i in _speedlines.size():
		var phase := fposmod(STREAK_OFFSETS[i] + progress, 1.0)
		_speedlines[i].position = Vector2(phase * span, -18.0)

func _is_closed_domain_mode() -> bool:
	if GameState.has_method("is_closed_domain"):
		return bool(GameState.call("is_closed_domain"))
	var mode_v: Variant = GameState.get("domain_barrier_mode")
	return true if mode_v == null else int(mode_v) == 0

func _apply_domain_mode_badge() -> void:
	var closed := _is_closed_domain_mode()
	_banner_mode_tag.text = "【封闭结界 · 困敌】" if closed else "【开放领域 · 无壁】"
	_banner_mode_tag.add_theme_color_override("font_color", Color("#ffc466") if closed else Color("#64d8ff"))
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.20, 0.08, 0.03, 0.68) if closed else Color(0.03, 0.12, 0.21, 0.68)
	box.border_color = Color(1.0, 0.55, 0.24, 0.78) if closed else Color(0.32, 0.82, 1.0, 0.78)
	box.set_border_width_all(1)
	box.set_corner_radius_all(3)
	box.content_margin_left = 9.0
	box.content_margin_right = 9.0
	box.content_margin_top = 1.0
	box.content_margin_bottom = 1.0
	_banner_mode_badge.add_theme_stylebox_override("panel", box)

func _play_banner_cutin(char_id: String) -> void:
	if _banner_wrap == null:
		return
	_play_banner_sound()
	var c_info: Dictionary = GameState.get_char(char_id)
	var d_info: Dictionary = GameState.get_domain(char_id)
	var palette: Array = ACCENTS.get(char_id, [d_info.get("primary", Color.SKY_BLUE), d_info.get("secondary", Color.GOLD)])
	var pri: Color = palette[0]
	var sec: Color = palette[1]
	_apply_domain_mode_badge()
	_banner_rule.text = str(RULES.get(char_id, ""))
	_banner_rule.visible = not _banner_rule.text.is_empty()
	_banner_rule.add_theme_color_override("font_color", sec.lerp(Color("#e4eafa"), 0.70))
	for i in _brackets.size():
		var bar := _brackets[i]
		bar.color = sec if i % 4 < 2 else pri
		bar.pivot_offset.x = bar.size.x if i < 4 else 0.0
		bar.scale.x = 0.0
	_banner_sub.text = "领域展开  ·  %s" % str(c_info.get("short", char_id))
	_banner_sub.add_theme_color_override("font_color", sec.lightened(0.2))
	_banner_title.text = "「 %s 」" % str(d_info.get("name", "领域展开"))
	_banner_title.add_theme_color_override("font_color", Color("#f1dfc3"))
	_banner_line_top.color = pri
	_banner_line_bot.color = sec
	for i in _speedlines.size():
		_speedlines[i].color = Color(pri if i % 2 == 0 else sec, 0.18 if i % 3 == 0 else 0.26)
	_move_speedlines(0.0)
	_backdrop.visible = false
	_player.visible = false
	_skip_label.visible = false
	_banner_wrap.visible = true
	_banner_active = true
	visible = true
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()
	_banner_wrap.modulate.a = 0.0
	_banner_bar.scale = Vector2(1.0, 0.12)
	_banner_bar.pivot_offset = Vector2(0.0, _banner_bar.size.y * 0.5)
	_banner_tween = create_tween()
	_banner_tween.set_parallel(true)
	_banner_tween.tween_property(_banner_wrap, "modulate:a", 1.0, 0.10).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_banner_tween.tween_property(_banner_bar, "scale:y", 1.0, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	for bar in _brackets:
		_banner_tween.tween_property(bar, "scale:x", 1.0, 0.21).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	# 与角标展开并行，保留原来的 0.21 秒展开和 0.50 秒停留。
	_banner_tween.tween_method(_move_speedlines, 0.0, 1.0, 0.71)
	_banner_tween.chain().set_parallel(true)
	_banner_tween.tween_property(_banner_wrap, "modulate:a", 0.0, 0.24).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_banner_tween.tween_property(_banner_bar, "scale:y", 0.08, 0.24).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_banner_tween.chain().tween_callback(_stop_banner_only)

func _stop_banner_only() -> void:
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()
	_banner_active = false
	if _banner_wrap != null:
		_banner_wrap.visible = false
	if not _active:
		visible = false

func stop_cutin() -> void:
	if _banner_active:
		_stop_banner_only()
	if not _active:
		return
	var done_char := _active_char
	_active = false
	_active_char = ""
	if _player != null:
		_player.stop()
	visible = _banner_active
	finished.emit(done_char)

func is_playing_cutin() -> bool:
	return _active or _banner_active

func _process(delta: float) -> void:
	if not _active:
		return
	_elapsed += delta
	if _elapsed >= MAX_DURATION or not _player.is_playing():
		stop_cutin()

func _input(event: InputEvent) -> void:
	if not _active:
		return
	if _elapsed < 0.2:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		stop_cutin()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed:
		stop_cutin()
		get_viewport().set_input_as_handled()
