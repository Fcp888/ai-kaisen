extends RefCounted
## 音频输出设备偏好持久化与耳机优先路由辅助（无状态静态函数，不反向引用 AudioManager）。

const AUDIO_SETTINGS_PATH: String = "user://settings.cfg"
const AUDIO_SETTINGS_SECTION: String = "audio"
const HEADPHONE_KEYWORDS: Array[String] = [
	"耳机", "蓝牙", "headphone", "headset", "earphone", "earbud",
	"airpods", "buds", "enco", "freebuds", "bluetooth", "wh-", "wf-", "bose", "jbl",
]
const HANDSFREE_KEYWORDS: Array[String] = [
	"hands-free", "hands free", "handsfree", "ag audio", "免提", "通话",
]

static func load_output_device_pref(fallback: String = "Auto") -> String:
	var cfg: ConfigFile = ConfigFile.new()
	if FileAccess.file_exists(AUDIO_SETTINGS_PATH) and cfg.load(AUDIO_SETTINGS_PATH) == OK:
		var saved: Variant = cfg.get_value(AUDIO_SETTINGS_SECTION, "output_device", "Auto")
		if saved is String:
			var cleaned: String = (saved as String).strip_edges()
			if not cleaned.is_empty():
				return cleaned
	return fallback

static func save_output_device_pref(pref: String) -> void:
	var cfg: ConfigFile = ConfigFile.new()
	if FileAccess.file_exists(AUDIO_SETTINGS_PATH):
		var err: Error = cfg.load(AUDIO_SETTINGS_PATH)
		if err != OK:
			return
	cfg.set_value(AUDIO_SETTINGS_SECTION, "output_device", pref)
	cfg.save(AUDIO_SETTINGS_PATH)

static func get_available_output_devices() -> Array[String]:
	var out: Array[String] = ["Auto", "Default"]
	if DisplayServer.get_name() == "headless" or AudioServer.get_driver_name() == "Dummy":
		return out
	for dev: String in AudioServer.get_output_device_list():
		var name_s: String = str(dev)
		if not name_s.is_empty() and name_s != "Default" and not out.has(name_s):
			out.append(name_s)
	return out

static func get_output_device_label(pref: String, watch_enabled: bool, known_devices: PackedStringArray, last_output: String) -> String:
	if pref == "Auto":
		var cur: String = AudioServer.output_device
		if cur.is_empty() or cur == "Default":
			return "自动(耳机优先)"
		return "自动·%s" % cur
	if pref == "Default":
		return "跟随系统默认"
	if watch_enabled and not known_devices.has(pref):
		var active: String = "系统默认" if last_output in ["", "Default"] else last_output
		return "暂用 %s · 等待 %s" % [active, pref]
	return pref

static func is_handsfree_device(dev_name: String) -> bool:
	var lower: String = dev_name.to_lower()
	for kw: String in HANDSFREE_KEYWORDS:
		if lower.contains(kw):
			return true
	return false

static func pick_preferred_headphone(devices: PackedStringArray) -> String:
	var fallback_hf: String = ""
	for raw: String in devices:
		var dev: String = str(raw)
		if dev.is_empty() or dev == "Default":
			continue
		var lower: String = dev.to_lower()
		var matched: bool = false
		for kw: String in HEADPHONE_KEYWORDS:
			if lower.contains(kw):
				matched = true
				break
		if not matched:
			continue
		if not is_handsfree_device(dev):
			return dev
		if fallback_hf.is_empty():
			fallback_hf = dev
	return fallback_hf

static func resolve_output_device(pref: String, devices: PackedStringArray) -> String:
	if pref == "Default" or (pref != "Auto" and not pref.is_empty() and devices.has(pref)):
		return pref
	var hp: String = pick_preferred_headphone(devices)
	return hp if not hp.is_empty() else "Default"
