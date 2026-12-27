extends Node
## 全局键位管理器：支持小键盘默认布局、鼠标/键盘任意自定义、冲突自动迁移与持久化保存

signal bindings_changed()

const SAVE_PATH: String = "user://keybindings.cfg"
const CFG_SECTION: String = "bindings"

const ACTION_META: Array[Dictionary] = [
	{"id": "attack", "label": "普攻（体术4连击）"},
	{"id": "skill_q", "label": "技能1（Q）"},
	{"id": "skill_e", "label": "技能2（E/L）"},
	{"id": "skill_r", "label": "技能3（原U/R）"},
	{"id": "skill_f", "label": "招牌大招（F/I）"},
	{"id": "dodge", "label": "闪避无敌"},
	{"id": "jump", "label": "跳跃 / 二段跳"},
	{"id": "move_forward", "label": "向上移动 / 前进"},
	{"id": "move_back", "label": "向下移动 / 后退"},
	{"id": "move_left", "label": "向左移动"},
	{"id": "move_right", "label": "向右移动"},
	{"id": "lock_toggle", "label": "锁定 / 自由朝向切换"},
]

const DEFAULT_BINDINGS: Dictionary = {
	"move_forward": ["key:87", "key:4194320"],
	"move_back": ["key:83", "key:4194322"],
	"move_left": ["key:65", "key:4194319"],
	"move_right": ["key:68", "key:4194321"],
	"jump": ["key:32"],
	"dodge": ["key:4194325", "mouse:8"],
	"attack": ["key:4194442", "mouse:1", "key:74"],
	"skill_q": ["key:4194443", "mouse:2", "key:75", "key:81"],
	"skill_e": ["key:4194445", "key:69", "key:76"],
	"skill_r": ["key:4194444", "key:85", "key:82"],
	"skill_f": ["key:4194446", "mouse:3", "key:70", "key:73", "key:79", "mouse:9"],
	"lock_toggle": ["key:4194306", "key:4194447"],
}

var current_bindings: Dictionary = {}
var is_rebind_open: bool = false

func _ready() -> void:
	load_bindings()
	apply_all()

func get_action_label(action: String) -> String:
	for item in ACTION_META:
		if str(item["id"]) == action:
			return str(item["label"])
	return action

func get_specs(action: String) -> Array[String]:
	var out: Array[String] = []
	var arr: Array = current_bindings.get(action, [])
	for s in arr:
		out.append(str(s))
	return out

func _clone_defaults() -> Dictionary:
	var out: Dictionary = {}
	for k in DEFAULT_BINDINGS.keys():
		var src: Array = DEFAULT_BINDINGS[k]
		var dst: Array[String] = []
		for s in src:
			dst.append(str(s))
		out[str(k)] = dst
	return out

func load_bindings() -> void:
	current_bindings = _clone_defaults()
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return
	# Validate before committing. Empty arrays are intentional unbindings.
	var pending := _clone_defaults()
	var used := {}
	for aid in pending:
		var raw: Variant = cfg.get_value(CFG_SECTION, aid, pending[aid])
		if not raw is Array:
			return
		var cleaned: Array[String] = []
		for entry in raw:
			if not entry is String:
				return
			var spec := str(entry).strip_edges()
			if not _valid_spec(spec):
				return
			if spec in cleaned:
				continue
			if used.has(spec):
				return
			used[spec] = true
			cleaned.append(spec)
		pending[aid] = cleaned
	current_bindings = pending

func save_bindings() -> void:
	var cfg := ConfigFile.new()
	for item in ACTION_META:
		var aid: String = str(item["id"])
		cfg.set_value(CFG_SECTION, aid, current_bindings.get(aid, []))
	var temp := SAVE_PATH + ".tmp"
	var err := cfg.save(temp)
	if err == OK:
		err = DirAccess.rename_absolute(temp, SAVE_PATH)
	if err != OK:
		push_warning("Could not save key bindings: %s" % error_string(err))

func apply_all() -> void:
	for item in ACTION_META:
		var aid: String = str(item["id"])
		_apply_action(aid)
	bindings_changed.emit()

func _apply_action(action: String) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.2)
	InputMap.action_erase_events(action)
	var specs: Array = current_bindings.get(action, [])
	for s in specs:
		var ev := spec_to_event(str(s))
		if ev != null:
			InputMap.action_add_event(action, ev)

func _valid_spec(spec: String) -> bool:
	if spec.begins_with("mouse:"):
		return spec in ["mouse:1", "mouse:2", "mouse:3", "mouse:8", "mouse:9"]
	if not spec.begins_with("key:") or spec.length() > 11:
		return false
	var digits := spec.substr(4)
	if not digits.is_valid_int():
		return false
	var code := int(digits)
	if str(code) != digits:
		return false
	if code >= KEY_ESCAPE and code < KEY_UNKNOWN:
		return OS.get_keycode_string(code as Key) != ""
	return (code >= 32 and code <= 126) or (code >= 160 and code <= 0x10FFFF and (code < 0xD800 or code > 0xDFFF))

func spec_to_event(spec: String) -> InputEvent:
	if not _valid_spec(spec):
		return null
	if spec.begins_with("key:"):
		var code := int(spec.substr(4))
		var ev := InputEventKey.new()
		ev.physical_keycode = code as Key
		return ev
	elif spec.begins_with("mouse:"):
		var btn := int(spec.substr(6))
		var mb := InputEventMouseButton.new()
		mb.button_index = btn as MouseButton
		return mb
	return null

func event_to_spec(event: InputEvent) -> String:
	if event is InputEventKey:
		var ke := event as InputEventKey
		var code: int = int(ke.physical_keycode) if ke.physical_keycode != 0 else int(ke.keycode)
		var key_spec := "key:%d" % code
		return key_spec if _valid_spec(key_spec) else ""
	elif event is InputEventMouseButton:
		var mouse_spec := "mouse:%d" % int(event.button_index)
		return mouse_spec if _valid_spec(mouse_spec) else ""
	return ""

func _strip_conflict(spec: String, skip_action: String) -> String:
	var removed_from: Array[String] = []
	for item in ACTION_META:
		var aid: String = str(item["id"])
		if aid == skip_action:
			continue
		var arr: Array = current_bindings.get(aid, [])
		if spec in arr:
			arr.erase(spec)
			current_bindings[aid] = arr
			_apply_action(aid)
			removed_from.append(str(item["label"]))
	return "、".join(removed_from)

func set_binding_at(action: String, idx: int, spec: String) -> String:
	if not DEFAULT_BINDINGS.has(action) or not _valid_spec(spec):
		return ""
	var conflict := _strip_conflict(spec, action)
	var arr: Array[String] = get_specs(action)
	# 移除当前动作里已存在的重复键
	var dup := arr.find(spec)
	if dup != -1 and dup != idx:
		arr.remove_at(dup)
		if dup < idx:
			idx -= 1
	if idx >= 0 and idx < arr.size():
		arr[idx] = spec
	else:
		arr.append(spec)
	current_bindings[action] = arr
	_apply_action(action)
	save_bindings()
	bindings_changed.emit()
	return conflict

func add_binding(action: String, spec: String) -> String:
	return set_binding_at(action, -1, spec)

func remove_binding_at(action: String, idx: int) -> void:
	var arr: Array[String] = get_specs(action)
	if idx < 0 or idx >= arr.size():
		return
	arr.remove_at(idx)
	current_bindings[action] = arr
	_apply_action(action)
	save_bindings()
	bindings_changed.emit()

func reset_action(action: String) -> void:
	if not DEFAULT_BINDINGS.has(action):
		return
	var arr: Array[String] = []
	var src: Array = DEFAULT_BINDINGS[action]
	for s in src:
		arr.append(str(s))
	# 若默认键被其他动作占用了，自动从其他动作移除
	for s in arr:
		_strip_conflict(s, action)
	current_bindings[action] = arr
	_apply_action(action)
	save_bindings()
	bindings_changed.emit()

func reset_all() -> void:
	current_bindings = _clone_defaults()
	save_bindings()
	apply_all()

func format_spec_full(spec: String) -> String:
	if spec.begins_with("mouse:"):
		var b := int(spec.substr(6))
		match b:
			MOUSE_BUTTON_LEFT: return "鼠标左键"
			MOUSE_BUTTON_RIGHT: return "鼠标右键"
			MOUSE_BUTTON_MIDDLE: return "鼠标中键"
			MOUSE_BUTTON_XBUTTON1: return "鼠标侧键4"
			MOUSE_BUTTON_XBUTTON2: return "鼠标侧键5"
			_: return "鼠标键%d" % b
	elif spec.begins_with("key:"):
		var k := int(spec.substr(4))
		match k:
			KEY_KP_0: return "小键盘0"
			KEY_KP_1: return "小键盘1"
			KEY_KP_2: return "小键盘2"
			KEY_KP_3: return "小键盘3"
			KEY_KP_4: return "小键盘4"
			KEY_KP_5: return "小键盘5"
			KEY_KP_6: return "小键盘6"
			KEY_KP_7: return "小键盘7"
			KEY_KP_8: return "小键盘8"
			KEY_KP_9: return "小键盘9"
			KEY_KP_ENTER: return "小键盘回车"
			KEY_KP_ADD: return "小键盘+"
			KEY_KP_SUBTRACT: return "小键盘-"
			KEY_KP_MULTIPLY: return "小键盘*"
			KEY_KP_DIVIDE: return "小键盘/"
			KEY_KP_PERIOD: return "小键盘."
			KEY_ESCAPE: return "Esc"
			KEY_SPACE: return "空格"
			KEY_SHIFT: return "Shift"
			KEY_CTRL: return "Ctrl"
			KEY_ALT: return "Alt"
			KEY_TAB: return "Tab"
			KEY_UP: return "↑"
			KEY_DOWN: return "↓"
			KEY_LEFT: return "←"
			KEY_RIGHT: return "→"
			_:
				var nm := OS.get_keycode_string(k as Key)
				return nm if nm != "" else ("键%d" % k)
	return spec

func format_spec_compact(spec: String) -> String:
	if spec.begins_with("mouse:"):
		var b := int(spec.substr(6))
		match b:
			MOUSE_BUTTON_LEFT: return "左键"
			MOUSE_BUTTON_RIGHT: return "右键"
			MOUSE_BUTTON_MIDDLE: return "中键"
			MOUSE_BUTTON_XBUTTON1: return "侧4"
			MOUSE_BUTTON_XBUTTON2: return "侧5"
			_: return "鼠%d" % b
	elif spec.begins_with("key:"):
		var k := int(spec.substr(4))
		match k:
			KEY_KP_0: return "小0"
			KEY_KP_1: return "小1"
			KEY_KP_2: return "小2"
			KEY_KP_3: return "小3"
			KEY_KP_4: return "小4"
			KEY_KP_5: return "小5"
			KEY_KP_6: return "小6"
			KEY_KP_7: return "小7"
			KEY_KP_8: return "小8"
			KEY_KP_9: return "小9"
			KEY_KP_ENTER: return "小回车"
			KEY_KP_ADD: return "小+"
			KEY_KP_SUBTRACT: return "小-"
			KEY_KP_MULTIPLY: return "小*"
			KEY_KP_DIVIDE: return "小/"
			KEY_KP_PERIOD: return "小."
			_: return format_spec_full(spec)
	return spec

func format_action_compact(action: String, max_items: int = 3) -> String:
	var specs := get_specs(action)
	if specs.is_empty():
		return "未绑定"
	var parts: Array[String] = []
	var cnt := mini(specs.size(), max_items)
	for i in range(cnt):
		parts.append(format_spec_compact(specs[i]))
	return "/".join(parts)

func format_action_full(action: String, max_items: int = 4) -> String:
	var specs := get_specs(action)
	if specs.is_empty():
		return "未绑定"
	var parts: Array[String] = []
	var cnt := mini(specs.size(), max_items)
	for i in range(cnt):
		parts.append(format_spec_full(specs[i]))
	return " / ".join(parts)
