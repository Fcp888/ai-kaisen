extends PanelContainer
## 训练面板负责控件布局。站位、木桩模式和数值历史由 HUD 持有。

const HudStyle = preload("res://scripts/ui/hud/HudStyle.gd")
const TrainingMeter = preload("res://scripts/ui/hud/TrainingMeter.gd")

var body: VBoxContainer
var toggle_button: Button
var reset_button: Button
var spot_button: Button
var dummy_button: Button
var frame_adv_label: Label
var dps_heading: Label
var meter: TrainingMeter
var hit_telemetry_label: Label

## 最近一次受击的 8 类中文标签，与 CombatFeelConfig.HIT_KIND_* 一一对应。
const HIT_KIND_LABELS := {
	"light_slash": "轻击",
	"heavy_finisher": "重击终结",
	"launch_air": "挑飞浮空",
	"projectile": "飞行物",
	"beam_tick": "光束持续",
	"shockwave": "冲击波",
	"guard_shield": "护盾格挡",
	"ko_blow": "终结击倒",
}

static func hit_kind_label(kind: String) -> String:
	return str(HIT_KIND_LABELS.get(kind.strip_edges(), ""))

func _init() -> void:
	position = Vector2(36, 132)
	add_theme_stylebox_override("panel", HudStyle.gold_frame(Color("#0c111edb"), 6))

func build(values: Array[Label], dummy_name: String, option_changed: Signal) -> void:
	var rows := VBoxContainer.new()
	add_child(rows)
	_build_header(rows)
	body = VBoxContainer.new()
	rows.add_child(body)
	_build_stats(values, option_changed)
	_build_actions(dummy_name)
	_build_hit_telemetry()
	meter = TrainingMeter.new()
	body.add_child(meter)
	var legend := HudStyle.centered_label(12)
	legend.text = "上 P1 / 下 P2    绿=起手  红=判定  蓝=后摇  青=闪避  橙=硬直"
	legend.add_theme_color_override("font_color", Color("#cbd5e1"))
	body.add_child(legend)

## 紧凑单行受击遥测：类型 + 单次伤害 + 硬直/浮空状态。默认 --，重置清空，不占折叠条与安全区外空间。
func _build_hit_telemetry() -> void:
	hit_telemetry_label = HudStyle.centered_label(12)
	hit_telemetry_label.text = "最近受击: --"
	hit_telemetry_label.add_theme_color_override("font_color", Color("#A8C5E8"))
	body.add_child(hit_telemetry_label)

## 木桩最近一次受击：类型 + 单次伤害 + 硬直/浮空状态。未知类型按清空处理。
func update_hit_telemetry(kind: String, damage: float, stunned: bool, airborne: bool) -> void:
	if hit_telemetry_label == null or not is_instance_valid(hit_telemetry_label):
		return
	var label := hit_kind_label(kind)
	if label.is_empty():
		clear_hit_telemetry()
		return
	var text := "最近受击: %s %d" % [label, maxi(0, roundi(damage))]
	if stunned:
		text += " · 硬直"
	if airborne:
		text += " · 浮空"
	if hit_telemetry_label.text != text:
		hit_telemetry_label.text = text
		hit_telemetry_label.add_theme_color_override("font_color", Color("#FFD166"))

func clear_hit_telemetry() -> void:
	if hit_telemetry_label == null or not is_instance_valid(hit_telemetry_label):
		return
	if hit_telemetry_label.text != "最近受击: --":
		hit_telemetry_label.text = "最近受击: --"
		hit_telemetry_label.add_theme_color_override("font_color", Color("#A8C5E8"))

func _build_header(rows: VBoxContainer) -> void:
	# 顶部小条：训练场标题 + 收起/展开按钮（收起时仅保留此条，方便手机/小屏无遮挡练连招；默认展开）
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	rows.add_child(header)
	var header_title := Label.new()
	header_title.text = "训练场"
	header_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header_title.add_theme_font_size_override("font_size", 12)
	header_title.add_theme_color_override("font_color", Color("#ffe2a3"))
	header.add_child(header_title)
	frame_adv_label = Label.new()
	frame_adv_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	frame_adv_label.add_theme_font_size_override("font_size", 12)
	header.add_child(frame_adv_label)
	toggle_button = HudStyle.action_button("收起")
	toggle_button.name = "TrainingCollapseButton"
	toggle_button.add_theme_font_size_override("font_size", 12)
	toggle_button.custom_minimum_size = Vector2(88, 26)
	toggle_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	header.add_child(toggle_button)

func _build_stats(values: Array[Label], option_changed: Signal) -> void:
	var stats := HBoxContainer.new()
	body.add_child(stats)
	for caption in ["DPS", "当前连伤", "最高连伤"]:
		var column := VBoxContainer.new()
		column.custom_minimum_size.x = 62
		column.add_theme_constant_override("separation", 0)
		stats.add_child(column)
		var heading := Label.new()
		heading.text = caption
		if caption == "DPS":
			dps_heading = heading
			column.custom_minimum_size.x = 112
			heading.clip_text = true
		heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		heading.add_theme_font_size_override("font_size", 13)
		heading.add_theme_color_override("font_color", Color("#afe4ff"))
		column.add_child(heading)
		var value := Label.new()
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		value.add_theme_color_override("font_color", Color("#ffe2a3"))
		column.add_child(value)
		values.append(value)
	var switches := HBoxContainer.new()
	stats.add_child(switches)
	switches.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for key: String in ["infinite_mp_ult", "zero_cd"]:
		var button := HudStyle.action_button("无限蓝/大招" if key == "infinite_mp_ult" else "零CD")
		button.toggle_mode = true
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.toggled.connect(func(on: bool): option_changed.emit(key, on))
		switches.add_child(button)

func _build_actions(dummy_name: String) -> void:
	var actions := HBoxContainer.new()
	body.add_child(actions)
	dummy_button = HudStyle.action_button("木桩: " + dummy_name)
	dummy_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(dummy_button)
	reset_button = HudStyle.action_button("重置站位 [F2]")
	actions.add_child(reset_button)
	spot_button = HudStyle.action_button("")
	spot_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(spot_button)

static func show_advantage(label: Label, adv_frames: int) -> void:
	if adv_frames > 0:
		label.text = "帧差 +%dF（有利）" % adv_frames
		label.add_theme_color_override("font_color", Color("#52F2A8"))
	elif adv_frames < 0:
		label.text = "帧差 %dF（不利）" % adv_frames
		label.add_theme_color_override("font_color", Color("#FF7A85"))
	else:
		label.text = "帧差 ±0F（均势）"
		label.add_theme_color_override("font_color", Color("#A8C5E8"))
