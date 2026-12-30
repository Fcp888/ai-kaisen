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
var _decay_window := 0.0
var _combo_ink := Color.WHITE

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
	label.text = ""
	root.add_child(label)
	rank = Label.new()
	rank.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rank.add_theme_font_size_override("font_size", 32)
	rank.add_theme_constant_override("outline_size", 4)
	rank.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	rank.hide()
	label.add_child(rank)
	damage_label = Label.new()
	damage_label.name = "ComboDamageLabel"
	damage_label.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	damage_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	damage_label.add_theme_font_size_override("font_size", 16)
	damage_label.add_theme_color_override("font_color", Color("#ffc857"))
	damage_label.add_theme_color_override("font_outline_color", Color("#251724"))
	damage_label.add_theme_constant_override("outline_size", 4)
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
	decay_bar.add_theme_stylebox_override("background", HudStyle.flat(Color("#0A1323DC"), 2))
	_decay_fill = HudStyle.flat(Color.WHITE, 2)
	decay_bar.add_theme_stylebox_override("fill", _decay_fill)
	decay_bar.hide()
	root.add_child(decay_bar)
	layout_damage()

## 读取战斗时钟，不用独立 Tween 倒数。顿帧、慢放和暂停时剩余窗口与判定完全一致。
func sync_decay(remaining: float, restart: bool = false) -> void:
	var left := maxf(0.0, remaining) if is_finite(remaining) else 0.0
	if restart or left > _decay_window:
		_decay_window = left
	decay_bar.visible = left > 0.0
	decay_bar.value = left / _decay_window if _decay_window > 0.0 else 0.0
	var tint := Color("#FF806E") if decay_bar.value < 0.20 else _combo_ink
	if _decay_fill.bg_color != tint:
		_decay_fill.bg_color = tint

func _read_decay(host: Node, restart: bool) -> void:
	var hud := host as HUD
	var fighter := hud._valid_local_fighter() if hud != null else null
	sync_decay(fighter.combo_decay if fighter != null else 0.0, restart)

func show_count(host: Node, count: int, previous: Tween) -> Tween:
	label.text = ("%d COMBO!" % count) if count >= 2 else ""
	if previous:
		previous.kill()
	label.scale = Vector2.ONE
	var grade := rank_for_hits(count)
	var promoted := not grade.is_empty() and grade != rank.text
	rank.text = grade
	rank.visible = not grade.is_empty()
	rank.scale = Vector2.ONE
	_combo_ink = COMBO_RANK_COLORS.get(grade, Color.WHITE)
	if rank.visible:
		rank.add_theme_color_override("font_color", _combo_ink)
		rank.add_theme_color_override("font_outline_color", Color("#1B1027"))
		var text_size := label.get_minimum_size()
		rank.position = Vector2(text_size.x + 12, 0)
		rank.size = Vector2(rank.get_minimum_size().x, text_size.y)
		rank.pivot_offset = Vector2(0, text_size.y * 0.5)
	if count < 2:
		sync_decay(0.0, true)
		return null
	layout_damage()
	_read_decay(host, true)
	label.add_theme_color_override("font_color", _combo_ink.lightened(0.15))
	label.add_theme_color_override("font_outline_color", Color("#191126"))
	label.add_theme_constant_override("outline_size", 4)
	label.pivot_offset = Vector2(0, 32)
	# 命中当帧就放大。晋级时额外弹出评级，连打中断旧补间时总从绝对比例起步。
	var tier := mini(4, floori(float(count) / 5.0))
	label.scale = Vector2.ONE * (1.10 + 0.025 * tier + (0.055 if promoted else 0.0))
	var tween := host.create_tween().set_ignore_time_scale(true).set_parallel(true)
	tween.tween_property(label, "scale", Vector2.ONE, 0.21).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if promoted:
		rank.scale = Vector2.ONE * 1.30
		tween.tween_property(rank, "scale", Vector2.ONE, 0.30).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	return tween

func layout_damage() -> void:
	if damage_label == null or not is_instance_valid(damage_label) or label == null:
		return
	damage_label.offset_left = label.offset_left
	damage_label.offset_top = label.offset_top + label.get_minimum_size().y + 2.0
	damage_label.offset_right = damage_label.offset_left + 220.0
	damage_label.offset_bottom = damage_label.offset_top + 22.0
	decay_bar.offset_left = damage_label.offset_left
	decay_bar.offset_right = damage_label.offset_left + 194.0
	decay_bar.offset_top = damage_label.offset_bottom + 4.0
	decay_bar.offset_bottom = decay_bar.offset_top + 5.0

func hide_damage(previous: Tween) -> void:
	if previous:
		previous.kill()
	damage_label.scale = Vector2.ONE
	damage_label.text = ""
	damage_label.visible = false
	sync_decay(0.0, true)

func show_damage(host: Node, damage: float, bounce: bool, previous: Tween) -> Tween:
	_read_decay(host, bounce)
	if bounce or not damage_label.visible:
		layout_damage()
	damage_label.text = "连段伤害 %d" % maxi(0, roundi(damage))
	damage_label.visible = true
	if not bounce:
		return previous
	if previous:
		previous.kill()
	damage_label.pivot_offset = Vector2(0.0, damage_label.get_minimum_size().y * 0.5)
	damage_label.scale = Vector2.ONE * 1.15
	var tween := host.create_tween().set_ignore_time_scale(true)
	tween.tween_property(damage_label, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	return tween
