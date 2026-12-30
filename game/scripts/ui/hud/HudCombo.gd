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
var _cached_grade := ""
var _cached_label_ink := Color(-1.0, -1.0, -1.0, -1.0)
var _cached_rank_ink := Color(-1.0, -1.0, -1.0, -1.0)
var _cached_count := -1
var _cached_damage := -1
var _compact_mode := false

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
	layout_damage()

## 多人混战时适度收敛连击字号，避免遮挡侧面来袭提示；单挑保持全幅冲击力。
func set_compact_mode(compact: bool) -> void:
	if _compact_mode == compact or label == null or not is_instance_valid(label):
		return
	_compact_mode = compact
	label.add_theme_font_size_override("font_size", 38 if compact else 46)
	rank.add_theme_font_size_override("font_size", 26 if compact else 32)
	label.modulate.a = 0.92 if compact else 1.0
	damage_label.modulate.a = 0.92 if compact else 1.0
	layout_damage()

## 读取战斗时钟，不用独立 Tween 倒数。顿帧、慢放和暂停时剩余窗口与判定完全一致。
func sync_decay(remaining: float, restart: bool = false) -> void:
	var left := maxf(0.0, remaining) if is_finite(remaining) else 0.0
	if restart or left > _decay_window:
		_decay_window = left
	var should_show := left > 0.0
	if decay_bar.visible != should_show:
		decay_bar.visible = should_show
	var next_val := left / _decay_window if _decay_window > 0.0 else 0.0
	if not is_equal_approx(decay_bar.value, next_val):
		decay_bar.value = next_val
	var tint := Color("#FF806E") if decay_bar.value < 0.20 else _combo_ink
	if _decay_fill.bg_color != tint:
		_decay_fill.bg_color = tint

func _read_decay(host: Node, restart: bool) -> void:
	var hud := host as HUD
	var fighter := hud._valid_local_fighter() if hud != null else null
	sync_decay(fighter.combo_decay if fighter != null else 0.0, restart)

func show_count(host: Node, count: int, previous: Tween) -> Tween:
	if _cached_count != count:
		_cached_count = count
		label.text = ("%d COMBO!" % count) if count >= 2 else ""
	if previous:
		previous.kill()
	label.scale = Vector2.ONE
	var grade := rank_for_hits(count)
	var promoted := not grade.is_empty() and grade != _cached_grade
	_cached_grade = grade
	if rank.text != grade:
		rank.text = grade
	var show_rank := not grade.is_empty()
	if rank.visible != show_rank:
		rank.visible = show_rank
	rank.scale = Vector2.ONE
	_combo_ink = COMBO_RANK_COLORS.get(grade, Color.WHITE)
	if show_rank:
		if _cached_rank_ink != _combo_ink:
			_cached_rank_ink = _combo_ink
			rank.add_theme_color_override("font_color", _combo_ink)
		var text_size := label.get_minimum_size()
		rank.position = Vector2(text_size.x + 12, 0)
		rank.size = Vector2(rank.get_minimum_size().x, text_size.y)
		rank.pivot_offset = Vector2(0, text_size.y * 0.5)
	if count < 2:
		sync_decay(0.0, true)
		return null
	layout_damage()
	_read_decay(host, true)
	var label_ink := _combo_ink.lightened(0.18)
	if _cached_label_ink != label_ink:
		_cached_label_ink = label_ink
		label.add_theme_color_override("font_color", label_ink)
	label.pivot_offset = Vector2(0, label.get_minimum_size().y * 0.5)
	# 命中当帧就放大。晋级时额外弹出评级，高段位(S/SS/SSS)弹势更干脆，连打中断旧补间时总从绝对比例起步。
	var tier := mini(4, floori(float(count) / 5.0))
	var burst_scale := 1.08 if _compact_mode else 1.10
	label.scale = Vector2.ONE * (burst_scale + 0.025 * tier + (0.06 if promoted else 0.0))
	var tween := host.create_tween().set_ignore_time_scale(true).set_parallel(true)
	tween.tween_property(label, "scale", Vector2.ONE, 0.21).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if promoted:
		var rank_pop := 1.44 if grade == "SSS" else (1.36 if grade in ["S", "SS"] else 1.28)
		rank.scale = Vector2.ONE * rank_pop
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
	decay_bar.offset_bottom = decay_bar.offset_top + 6.0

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
	var dmg_int := maxi(0, roundi(damage))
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
	damage_label.scale = Vector2.ONE * 1.15
	var tween := host.create_tween().set_ignore_time_scale(true)
	tween.tween_property(damage_label, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	return tween
