extends Control
## 训练场最近 60 帧的双人动作状态，按环形缓冲区顺序绘制。

const COUNT := 60
const DODGE := 5 # 仅用于配色，角色仍导出判定状态 2。
const INK := [Color("#1e293b"), Color("#22C55E"), Color("#EF4444"),
	Color("#3B82F6"), Color("#F59E0B"), Color("#06B6D4")]
var history := PackedByteArray()
var cursor := 0

func _init() -> void:
	custom_minimum_size = Vector2(440, 18)
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	history.resize(COUNT * 2)

func push(top: int, bottom: int) -> void:
	history[cursor] = clampi(top, 0, INK.size() - 1)
	history[cursor + COUNT] = clampi(bottom, 0, INK.size() - 1)
	cursor = (cursor + 1) % COUNT
	queue_redraw()

func clear() -> void:
	history.fill(0)
	cursor = 0
	queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("#060a12"))
	var step := (size.x - 2.0) / COUNT
	for i in COUNT:
		var idx := (cursor + i) % COUNT
		var x := 1 + roundi(i * step)
		var width := roundi((i + 1) * step) - x
		draw_rect(Rect2(x, 1, width, 7), INK[history[idx]])
		draw_rect(Rect2(x, 10, width, 7), INK[history[idx + COUNT]])
		if i > 0 and i % 10 == 0:
			draw_rect(Rect2(x - 1, 1, 1, 16), Color(1, 1, 1, 0.48))
