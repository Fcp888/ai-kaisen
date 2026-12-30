extends RefCounted
## 连击数字、评级和连段伤害。HUD 维护统计基线和两个 Tween 的生命周期。

const HudStyle = preload("res://scripts/ui/hud/HudStyle.gd")

const COMBO_RANK_COLORS := {
	"B": Color("#73D7FF"), "A": Color("#52F2BB"),
	"S": Color("#FFD15E"), "SS": Color("#FF7889"), "SSS": Color("#E4A2FF"),
}

var label: Label
var rank: Label
var damage_label: Label
var decay_bar: ProgressBar
var _decay_fill: StyleBoxFlat
var _decay_window: float = 0.0
var _combo_ink: Color = Color.WHITE
var _cached_grade: String = ""
var _cached_label_ink: Color = Color(-1.0, -1.0, -1.0, -1.0)
var _cached_rank_ink: Color = Color(-1.0, -1.0, -1.0, -1.0)
var _cached_count: int = -1
var _cached_damage: int = -1
var _compact_mode: bool = false
var _layout_dirty: bool = true
var _cached_label_h: float = -1.0

static func rank_for_hits(hits: int) -> String:
	if hits >= 20:
		return "SSS"
	if hits >= 15:
		return "SS"
	if hits >= 10:
		return "S"
	if hits >= 5:
		return "A"
	return "B" if hits >= 3 else ""

func build(root: Control) -> void:
	label = Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	label.offset_left = 48; label.offset_top = -120; label.offset_right = 320
	label.add_theme_font_size_override("font_size", 46)
	label.add_theme_color_override("font_color", Color(1.0, 0.84, 0.22))
	label.add_theme_color_override("font_outline_color", Color("#191126"))
	label.add_theme_constant_override("outline_size", 5)
	label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.55))
	label.add_theme_constant_override("shadow_offset_x", 2)
	label.add_theme_constant_override("shadow_offset_y", 2)
	label.text = ""
	root.add_child(label)
	rank = Label.new()
	rank.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rank.add_theme_font_size_override("font_size", 32)
	rank.add_theme_color_override("font_outline_color", Color("#1B1027"))
	rank.add_theme_constant_override("outline_size", 5)
	rank.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.6))
	rank.add_theme_constant_override("shadow_offset_x", 2)
	rank.add_theme_constant_override("shadow_offset_y", 2)
	rank.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	rank.hide()
	label.add_child(rank)
	damage_label = Label.new()
	damage_label.name = "ComboDamageLabel"
	damage_label.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	damage_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	damage_label.add_theme_font_size_override("font_size", 16)
	damage_label.add_theme_color_override("font_color", Color("#ffd470"))
	damage_label.add_theme_color_override("font_outline_color", Color("#1e1220"))
	damage_label.add_theme_constant_override("outline_size", 4)
	damage_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.55))
	damage_label.add_theme_constant_override("shadow_offset_x", 1)
	damage_label.add_theme_constant_override("shadow_offset_y", 1)
	damage_label.text = ""
	damage_label.visible = false
	root.add_child(damage_label)
	decay_bar = ProgressBar.new()
	decay_bar.name = "ComboDecay"
	decay_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	decay_bar.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	decay_bar.show_percentage = false
	decay_bar.max_value = 1.0
	decay_bar.step = 0.0
	decay_bar.add_theme_stylebox_override("background", HudStyle.frame(Color("#0A1323DC"), Color(0.75, 0.86, 1.0, 0.24), 1, 3))
	_decay_fill = HudStyle.flat(Color.WHITE, 2)
	decay_bar.add_theme_stylebox_override("fill", _decay_fill)
	decay_bar.hide()
	root.add_child(decay_bar)
	_layout_dirty = true
	layout_damage()

## 多人混战或小屏移动端收敛连击字号与边距，避免遮挡侧面来袭提示；单挑桌面保持全幅冲击力。
func set_compact_mode(compact: bool) -> void:
	if _compact_mode == compact or label == null or not is_instance_valid(label):
		return
	_compact_mode = compact
	label.offset_left = 28.0 if compact else 48.0
	label.offset_right = 268.0 if compact else 320.0
	label.add_theme_font_size_override("font_size", 38 if compact else 46)
	rank.add_theme_font_size_override("font_size", 26 if compact else 32)
	damage_label.add_theme_font_size_override("font_size", 14 if compact else 16)
	label.modulate.a = 0.92 if compact else 1.0
	damage_label.modulate.a = 0.92 if compact else 1.0
	_layout_dirty = true
	layout_damage()

## 读取战斗时钟，不用独立 Tween 倒数。顿帧、慢放和暂停时剩余窗口与判定完全一致。
func sync_decay(remaining: float, restart: bool = false) -> void:
	var left: float = maxf(0.0, remaining) if is_finite(remaining) else 0.0
	if restart or left > _decay_window:
		_decay_window = left
	var should_show: bool = left > 0.0
	if decay_bar.visible != should_show:
		decay_bar.visible = should_show
	var next_val: float = left / _decay_window if _decay_window > 0.0 else 0.0
	if not is_equal_approx(decay_bar.value, next_val):
		decay_bar.value = next_val
	var tint: Color = Color("#FF806E") if decay_bar.value < 0.20 else _combo_ink
	if _decay_fill.bg_color != tint:
		_decay_fill.bg_color = tint

func _read_decay(host: Node, restart: bool) -> void:
	var hud: HUD = host as HUD
	var fighter: FighterController = hud._valid_local_fighter() if hud != null else null
	sync_decay(fighter.combo_decay if fighter != null else 0.0, restart)

func show_count(host: Node, count: int, previous: Tween) -> Tween:
	if _cached_count != count:
		_cached_count = count
		label.text = ("%d COMBO!" % count) if count >= 2 else ""
	if previous:
		previous.kill()
	label.scale = Vector2.ONE
	var grade: String = rank_for_hits(count)
	var promoted: bool = not grade.is_empty() and grade != _cached_grade
	_cached_grade = grade
	if rank.text != grade:
		rank.text = grade
	var show_rank: bool = not grade.is_empty()
	if rank.visible != show_rank:
		rank.visible = show_rank
	rank.scale = Vector2.ONE
	if not promoted and rank.modulate != Color.WHITE:
		rank.modulate = Color.WHITE
	_combo_ink = COMBO_RANK_COLORS.get(grade, Color.WHITE)
	if show_rank:
		if _cached_rank_ink != _combo_ink:
			_cached_rank_ink = _combo_ink
			rank.add_theme_color_override("font_color", _combo_ink)
		var text_size: Vector2 = label.get_minimum_size()
		rank.position = Vector2(text_size.x + (10.0 if _compact_mode else 12.0), 0.0)
		rank.size = Vector2(rank.get_minimum_size().x, text_size.y)
		rank.pivot_offset = Vector2(0.0, text_size.y * 0.5)
	if count < 2:
		sync_decay(0.0, true)
		return null
	layout_damage()
	_read_decay(host, true)
	var label_ink: Color = _combo_ink.lightened(0.18)
	if _cached_label_ink != label_ink:
		_cached_label_ink = label_ink
		label.add_theme_color_override("font_color", label_ink)
	label.pivot_offset = Vector2(0.0, label.get_minimum_size().y * 0.5)
	# 命中当帧弹出并以指数缓出干脆落位（不下冲发软）；晋级印章保留回弹与短促过曝闪光。
	var tier: int = mini(4, floori(float(count) / 5.0))
	var burst_scale: float = 1.10 if _compact_mode else 1.13
	label.scale = Vector2.ONE * (burst_scale + 0.025 * float(tier) + (0.07 if promoted else 0.0))
	var settle_sec: float = 0.15 if tier >= 2 else 0.19
	var tween: Tween = host.create_tween().set_ignore_time_scale(true).set_parallel(true)
	tween.tween_property(label, "scale", Vector2.ONE, settle_sec).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	if promoted:
		var rank_pop: float = 1.48 if grade == "SSS" else (1.38 if grade in ["S", "SS"] else 1.30)
		rank.scale = Vector2.ONE * rank_pop
		rank.modulate = Color(1.22, 1.22, 1.22, 1.0)
		tween.tween_property(rank, "scale", Vector2.ONE, 0.26).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tween.tween_property(rank, "modulate", Color.WHITE, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	return tween

func layout_damage() -> void:
	if damage_label == null or not is_instance_valid(damage_label) or label == null:
		return
	var label_h: float = label.get_minimum_size().y
	if not _layout_dirty and is_equal_approx(_cached_label_h, label_h):
		return
	_layout_dirty = false
	_cached_label_h = label_h
	var bar_w: float = 164.0 if _compact_mode else 194.0
	var bar_h: float = 7.0 if _compact_mode else 6.0
	damage_label.offset_left = label.offset_left
	damage_label.offset_top = label.offset_top + label_h + 2.0
	damage_label.offset_right = damage_label.offset_left + (196.0 if _compact_mode else 220.0)
	damage_label.offset_bottom = damage_label.offset_top + (20.0 if _compact_mode else 22.0)
	decay_bar.offset_left = damage_label.offset_left
	decay_bar.offset_right = damage_label.offset_left + bar_w
	decay_bar.offset_top = damage_label.offset_bottom + 4.0
	decay_bar.offset_bottom = decay_bar.offset_top + bar_h

func hide_damage(previous: Tween) -> void:
	if previous:
		previous.kill()
	damage_label.scale = Vector2.ONE
	_cached_damage = -1
	if not damage_label.text.is_empty():
		damage_label.text = ""
	if damage_label.visible:
		damage_label.visible = false
	sync_decay(0.0, true)

func show_damage(host: Node, damage: float, bounce: bool, previous: Tween) -> Tween:
	_read_decay(host, bounce)
	if bounce or not damage_label.visible:
		layout_damage()
	var dmg_int: int = maxi(0, roundi(damage))
	if _cached_damage != dmg_int:
		_cached_damage = dmg_int
		damage_label.text = "连段伤害 %d" % dmg_int
	if not damage_label.visible:
		damage_label.visible = true
	if not bounce:
		return previous
	if previous:
		previous.kill()
	damage_label.pivot_offset = Vector2(0.0, damage_label.get_minimum_size().y * 0.5)
	damage_label.scale = Vector2.ONE * (1.11 if _compact_mode else 1.13)
	var tween: Tween = host.create_tween().set_ignore_time_scale(true)
	tween.tween_property(damage_label, "scale", Vector2.ONE, 0.15).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	return tween
