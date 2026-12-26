extends CanvasLayer
class_name DomainCutin
## 外挂领域展开动画/过场视频播放槽（可选）。
## 当 res://assets/cutins/<char_id>_domain.ogv 或 user://cutins/<char_id>_domain.ogv 存在时自动播放；
## 缺失时不报错、不阻塞、不显示占位框，直接衔接角色骨骼领域动作与 SDF 修仙大阵。

signal finished(char_id: String)

var _player: VideoStreamPlayer = null
var _backdrop: ColorRect = null
var _skip_label: Label = null
var _active: bool = false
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
		return false
	var stream: VideoStream = null
	if path.begins_with("res://"):
		stream = load(path) as VideoStream
	else:
		var ogv := VideoStreamTheora.new()
		ogv.file = path
		stream = ogv
	if stream == null:
		return false
	_player.stream = stream
	_active = true
	_active_char = char_id
	_elapsed = 0.0
	visible = true
	_player.play()
	return true

func stop_cutin() -> void:
	if not _active:
		return
	var done_char := _active_char
	_active = false
	_active_char = ""
	if _player != null:
		_player.stop()
	visible = false
	finished.emit(done_char)

func is_playing_cutin() -> bool:
	return _active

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
