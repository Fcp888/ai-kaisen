extends RefCounted
## 连击数字、评级和连段伤害。HUD 维护统计基线和两个 Tween 的生命周期。

const HudStyle = preload("res://scripts/ui/hud/HudStyle.gd")

const COMBO_RANK_COLORS := {
	"B": Color("#38BDF8"), "A": Color("#2ED5A8"),
	"S": Color("#FBBF24"), "SS": Color("#FB7185"),
}

var label: Label
var rank: Label
var damage_label: Label

func build(root: Control) -> void:
	label = Label.new()
	label.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	label.offset_left = 48; label.offset_top = -120; label.offset_right = 320
	label.add_theme_font_size_override("font_size", 46)
	label.add_theme_color_override("font_color", Color(1.0, 0.84, 0.22))
	label.text = ""
	root.add_child(label)
	rank = Label.new()
	rank.add_theme_font_size_override("font_size", 34)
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
	layout_damage()

func show_count(host: Node, count: int, previous: Tween) -> Tween:
	label.text = ("%d COMBO!" % count) if count >= 2 else ""
	if previous:
		previous.kill()
	label.scale = Vector2.ONE
	rank.visible = count >= 3
	if rank.visible:
		var grade := "B" if count < 5 else "A" if count < 8 else "S" if count < 12 else "SS"
		rank.text = grade
		rank.add_theme_color_override("font_color", COMBO_RANK_COLORS[grade])
		rank.add_theme_color_override("font_outline_color", Color("#FDE047") if grade == "SS" else Color("#251724"))
		var text_size := label.get_minimum_size()
		rank.position = Vector2(text_size.x + 12, 0)
		rank.size = Vector2(0, text_size.y)
	else:
		rank.text = ""
	if count < 2:
		return previous
	var ink := Color.WHITE if count < 5 else Color("#ffcf69")
	label.add_theme_color_override("font_color", Color("#ff5646") if count >= 10 else ink)
	label.add_theme_color_override("font_outline_color", HudStyle.LOCK_COLOR if count >= 10 else Color("#251724"))
	label.add_theme_constant_override("outline_size", 4)
	label.pivot_offset = Vector2(0, 32)
	var peak := 1.22 + minf(count, 10) * 0.015
	previous = host.create_tween().set_ignore_time_scale(true)
	previous.tween_property(label, "scale", Vector2.ONE * peak, 0.075).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	previous.tween_property(label, "scale", Vector2.ONE, 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	return previous

func layout_damage() -> void:
	if damage_label == null or not is_instance_valid(damage_label) or label == null:
		return
	damage_label.offset_left = label.offset_left
	damage_label.offset_top = label.offset_top + label.get_minimum_size().y - 2.0
	damage_label.offset_right = damage_label.offset_left + 220.0
	damage_label.offset_bottom = damage_label.offset_top + 22.0

func hide_damage(previous: Tween) -> void:
	if previous:
		previous.kill()
	damage_label.scale = Vector2.ONE
	damage_label.text = ""
	damage_label.visible = false

func show_damage(host: Node, damage: float, bounce: bool, previous: Tween) -> Tween:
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
