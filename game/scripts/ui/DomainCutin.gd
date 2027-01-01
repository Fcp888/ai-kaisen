extends CanvasLayer
class_name DomainCutin
## 外挂领域展开动画/过场视频播放槽 + 国漫烫金文字过场（无外部 .ogv 时自动显示全面屏极速字幕斩入）。
## v0.11.6 全面屏适配：暗幕、斜切色带、8 道速度线与角色立绘按视口比例铺满 16:9 ~ 20:9（无两侧露边、立绘整幅不裁头），
## 文字组（大招名 / 角色名 / 封闭·开放领域副标）与双环暗金篆印统一对齐 SafeArea 安全中心。

signal finished(char_id: String)

const CutinRibbonDraw = preload("res://scripts/ui/cutin/CutinRibbonDraw.gd")
const CutinPortraitMesh = preload("res://scripts/ui/cutin/CutinPortraitMesh.gd")
const CutinBannerFlow = preload("res://scripts/ui/cutin/CutinBannerFlow.gd")

const STREAK_OFFSETS: Array[float] = CutinBannerFlow.STREAK_OFFSETS
const MAX_DURATION: float = 6.0
const BAND_H: float = CutinBannerFlow.BAND_H
const STRIP_H: float = CutinBannerFlow.STRIP_H
const RIBBON_H: float = CutinBannerFlow.RIBBON_H
const RIBBON_SLOPE: float = CutinBannerFlow.RIBBON_SLOPE
const RIBBON_BLEED: float = CutinBannerFlow.RIBBON_BLEED
const SEAL_SIZE: float = CutinBannerFlow.SEAL_SIZE
const SEAL_GAP: float = CutinBannerFlow.SEAL_GAP
const TEXT_BLOCK_W: float = CutinBannerFlow.TEXT_BLOCK_W
const BRACKET_PAD_X: float = CutinBannerFlow.BRACKET_PAD_X
const BRACKET_HALF_H: float = CutinBannerFlow.BRACKET_HALF_H

var _player: VideoStreamPlayer = null
var _backdrop: ColorRect = null
var _skip_label: Label = null
var _banner_wrap: Control = null
var _cutin_canvas: CutinRibbonDraw.CutinVeil = null
var _banner_bar: CutinRibbonDraw.SlantRibbon = null
var _fx_clip: Control = null
var _content: Control = null
var _banner_vb: VBoxContainer = null
var _seal: CutinRibbonDraw.SealEmblem = null
var _portrait_root: Node2D = null
var _portrait_poly: Polygon2D = null
var _portrait_line_a: Line2D = null
var _portrait_line_b: Line2D = null
var _portrait_tex: Texture2D = null
var _portrait_pri: Color = Color(0.35, 0.85, 1.0)
var _portrait_sec: Color = Color(0.90, 0.72, 0.30)
var _banner_sub: Label = null
var _banner_title: Label = null
var _banner_rule_row: HBoxContainer = null
var _banner_mode_badge: PanelContainer = null
var _banner_mode_tag: Label = null
var _banner_rule: Label = null
var _brackets: Array[ColorRect] = []
var _speedlines: Array[ColorRect] = []
var _banner_tween: Tween = null
var _active: bool = false
var _banner_active: bool = false
var _active_char: String = ""
var _elapsed: float = 0.0
var _badge_style: StyleBoxFlat = null
var _is_headless: bool = false
var _is_mobile: bool = false
var _last_portrait_key: String = ""
## 桌面 QA 模拟刘海/挖孔安全区（left/top/right/bottom 逻辑像素）；x < 0 时走真实 DisplayServer 换算。
var debug_safe_insets: Vector4 = Vector4(-1.0, -1.0, -1.0, -1.0)

func _ready() -> void:
	_is_headless = DisplayServer.get_name() == "headless"
	_is_mobile = OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios")
	set_process(false)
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
	_skip_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_skip_label.offset_left = -260.0
	_skip_label.offset_right = -24.0
	_skip_label.offset_top = -44.0
	_skip_label.offset_bottom = -16.0
	_skip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_skip_label.add_theme_font_size_override("font_size", 14)
	_skip_label.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.72))
	add_child(_skip_label)

	# 无外挂 .ogv 时使用的全面屏国漫烫金斩入（不阻挡鼠标/操作）
	_banner_wrap = Control.new()
	_banner_wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	_banner_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_wrap.visible = false
	add_child(_banner_wrap)

	# 1) 全屏暗幕底纹 + 2) 斜切色带 + 速度线/四角折线 + 双环暗金篆印
	_cutin_canvas = CutinRibbonDraw.create_veil()
	_banner_wrap.add_child(_cutin_canvas)
	_banner_bar = CutinRibbonDraw.create_ribbon(BAND_H, RIBBON_SLOPE, RIBBON_H, RIBBON_BLEED)
	_banner_wrap.add_child(_banner_bar)
	_content = Control.new()
	_fx_clip = CutinRibbonDraw.build_fx_and_brackets(
		_banner_bar, _content, BAND_H, STRIP_H, STREAK_OFFSETS.size(), _speedlines, _brackets
	)
	_seal = CutinRibbonDraw.create_seal(SEAL_SIZE)
	_content.add_child(_seal)

	# 文字组与领域形态角标
	var text_parts: Dictionary = CutinPortraitMesh.build_text_group(_content)
	_banner_vb = text_parts["vb"] as VBoxContainer
	_banner_sub = text_parts["sub"] as Label
	_banner_title = text_parts["title"] as Label
	_banner_rule_row = text_parts["rule_row"] as HBoxContainer
	_banner_mode_badge = text_parts["mode_badge"] as PanelContainer
	_badge_style = text_parts["badge_style"] as StyleBoxFlat
	_banner_mode_tag = text_parts["mode_tag"] as Label
	_banner_rule = text_parts["rule"] as Label

	# 3) 角色立绘窗：整幅立绘按比例斜切映射到右侧（盖在色带右端之上，不遮文字、不裁头）。
	var portrait_parts: Dictionary = CutinPortraitMesh.build_portrait_nodes(_banner_wrap)
	_portrait_root = portrait_parts["root"] as Node2D
	_portrait_poly = portrait_parts["poly"] as Polygon2D
	_portrait_line_a = portrait_parts["line_a"] as Line2D
	_portrait_line_b = portrait_parts["line_b"] as Line2D

	_banner_wrap.resized.connect(_layout_banner)
	var vp: Viewport = get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_viewport_size_changed):
		vp.size_changed.connect(_on_viewport_size_changed)
	call_deferred("_layout_banner")

func _exit_tree() -> void:
	_active = false
	_active_char = ""
	set_process(false)
	_stop_banner_only()
	if is_instance_valid(_player):
		_player.stop()
		_player.stream = null
	var vp: Viewport = get_viewport()
	if vp != null and vp.size_changed.is_connected(_on_viewport_size_changed):
		vp.size_changed.disconnect(_on_viewport_size_changed)

# ====================== 全面屏布局 / SafeArea ======================

func _on_viewport_size_changed() -> void:
	_layout_banner()

func _compute_safe_insets() -> Vector4:
	return CutinPortraitMesh.compute_safe_insets(self, debug_safe_insets, _is_headless, _is_mobile)

## 按当前视口逻辑尺寸 + SafeArea 重新排布：暗幕/斜切色带/立绘全屏铺满，文字组居中于安全区。
func _layout_banner() -> void:
	CutinBannerFlow.layout_banner(self)

func _load_portrait(c_info: Dictionary) -> void:
	_last_portrait_key = ""
	_portrait_tex = CutinPortraitMesh.load_portrait_texture(c_info)

func _layout_portrait(w: float, h: float, content_right: float, safe_r: float, cy: float) -> void:
	_last_portrait_key = CutinPortraitMesh.layout_portrait(
		_portrait_root, _portrait_poly, _portrait_line_a, _portrait_line_b,
		_portrait_tex, _portrait_pri, _portrait_sec, _last_portrait_key,
		w, h, content_right, safe_r, cy
	)

func _cutin_palette(char_id: String, d_info: Dictionary) -> Array[Color]:
	return CutinPortraitMesh.resolve_palette(char_id, d_info)

func _cutin_rule(char_id: String, d_info: Dictionary) -> String:
	return CutinPortraitMesh.resolve_rule(char_id, d_info)

static func _as_color(value: Variant, fallback: Color) -> Color:
	return CutinPortraitMesh.as_color(value, fallback)

static func resolve_cutin_path(char_id: String) -> String:
	if char_id.is_empty() or not char_id.is_valid_filename() or char_id.contains(".."):
		return ""
	var fname: String = "%s_domain.ogv" % char_id
	var res_path: String = "res://assets/cutins/%s" % fname
	if ResourceLoader.exists(res_path):
		return res_path
	var user_path: String = "user://cutins/%s" % fname
	if FileAccess.file_exists(user_path):
		return user_path
	return ""

static func has_cutin(char_id: String) -> bool:
	return resolve_cutin_path(char_id) != ""

func try_play(char_id: String, clash_counter: bool = false, caster_slot: int = -1) -> bool:
	if not is_inside_tree() or is_queued_for_deletion() or not is_instance_valid(_player):
		return false
	stop_cutin()
	if not is_inside_tree() or is_queued_for_deletion() or is_playing_cutin():
		return false
	var path: String = resolve_cutin_path(char_id)
	if path == "":
		_play_banner_cutin(char_id, clash_counter, caster_slot)
		return false
	var stream: VideoStream = null
	if path.begins_with("res://"):
		stream = load(path) as VideoStream
	else:
		var ogv: VideoStreamTheora = VideoStreamTheora.new()
		ogv.file = path
		stream = ogv
	if stream == null:
		_play_banner_cutin(char_id, clash_counter, caster_slot)
		return false
	_layout_banner()
	_backdrop.visible = true
	_player.visible = true
	_skip_label.text = "轻触屏幕跳过动画" if GameState.is_touch_controls_active() else "按任意键 / 点击跳过动画"
	_skip_label.visible = true
	_player.stream = stream
	_active = true
	_active_char = char_id
	_elapsed = 0.0
	set_process(true)
	visible = true
	_player.play()
	return true

func _play_banner_sound(force_clash: bool = false) -> void:
	CutinBannerFlow.play_banner_sound(self, force_clash)

func _move_speedlines(progress: float) -> void:
	if is_queued_for_deletion() or not is_instance_valid(_banner_bar):
		return
	# 速度线横穿整个视口宽度（20:9 超宽屏也一路滑到最右缘），首尾循环无缝。
	var span: float = _banner_bar.size.x + 280.0
	for i: int in _speedlines.size():
		var phase: float = fposmod(STREAK_OFFSETS[i] + progress, 1.0)
		if not is_instance_valid(_speedlines[i]):
			continue
		_speedlines[i].position = Vector2(phase * span, -44.0)

## 释放者形态回退链：显式槽位 → 开阵瞬间缓存 → 当前领域释放者槽位 → 已激活结界的 is_closed_barrier → 全局默认。
func _is_closed_domain_mode(caster_slot: int = -1) -> bool:
	return CutinBannerFlow.is_closed_domain_mode(self, caster_slot)

func _apply_domain_mode_badge(clash_counter: bool = false, caster_slot: int = -1) -> bool:
	var closed: bool = _is_closed_domain_mode(caster_slot)
	_badge_style = CutinPortraitMesh.apply_mode_badge(
		_banner_mode_badge, _banner_mode_tag, _badge_style, closed, clash_counter
	)
	return closed

func _play_banner_cutin(char_id: String, clash_counter: bool = false, caster_slot: int = -1) -> void:
	CutinBannerFlow.play_banner_cutin(self, char_id, clash_counter, caster_slot)

func _stop_banner_only() -> void:
	CutinBannerFlow.stop_banner_only(self)

func stop_cutin() -> void:
	if _banner_active:
		_stop_banner_only()
	if not _active:
		return
	var done_char: String = _active_char
	_active = false
	_active_char = ""
	_elapsed = 0.0
	set_process(false)
	_backdrop.hide()
	_skip_label.hide()
	if is_instance_valid(_player):
		_player.hide()
		_player.stop()
		_player.stream = null
	visible = _banner_active
	finished.emit(done_char)

func is_playing_cutin() -> bool:
	return _active or _banner_active

func _process(delta: float) -> void:
	if not _active:
		return
	_elapsed += delta
	if _elapsed >= MAX_DURATION or not is_instance_valid(_player) or not _player.is_playing():
		stop_cutin()

func _input(event: InputEvent) -> void:
	if not _active:
		return
	# 视频保护期内也要消费按下事件，避免 Esc 穿透到暂停菜单。取消与模拟鼠标不算跳过。
	if not (event is InputEventKey or event is InputEventMouseButton or event is InputEventScreenTouch):
		return
	if not event.is_pressed() and not event.is_canceled():
		return
	get_viewport().set_input_as_handled()
	if _elapsed < 0.2 or event.is_canceled() or event.is_echo() or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	stop_cutin()
