extends Node

# Exercise the real pause handlers without spawning a stage or fighters.
class TestArena extends ArenaMain:
	func _ready() -> void:
		set_process(false)
		set_process_unhandled_input(false)

class TestSettings extends SettingsPanel:
	func save_settings() -> void:
		pass

const History = preload("res://scripts/autoload/MatchHistory.gd")
const UiQaMenuChecks = preload("res://scripts/qa/UiQaMenuChecks.gd")
const UiQaLanAndHudChecks = preload("res://scripts/qa/UiQaLanAndHudChecks.gd")

# Keep the original bytes off the write path. The callback must never await.
static func with_empty_history(run_test: Callable) -> bool:
	const BACKUP := History.PATH + ".qa-backup"
	if FileAccess.file_exists(BACKUP) or FileAccess.file_exists(History.PATH + ".tmp"):
		push_error("战绩备份或临时文件已存在，跳过写入")
		return false
	var original: bool = FileAccess.file_exists(History.PATH)
	if original and DirAccess.rename_absolute(History.PATH, BACKUP) != OK:
		push_error("无法备份战绩，跳过写入")
		return false
	var passed: Variant = run_test.call()
	if original:
		if DirAccess.rename_absolute(BACKUP, History.PATH) != OK:
			push_error("战绩恢复失败，原件保留在 " + BACKUP)
			return false
	elif FileAccess.file_exists(History.PATH) and DirAccess.remove_absolute(History.PATH) != OK:
		push_error("无法移除测试战绩")
		return false
	return passed == true

var failures: int = 0
var checks: int = 0

func check(ok: bool, reason: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(reason)

func _wait_real_ms(ms: int) -> void:
	var deadline: int = Time.get_ticks_usec() + ms * 1000
	while Time.get_ticks_usec() < deadline:
		await get_tree().process_frame
	await get_tree().process_frame

func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	call_deferred("_run")

func _run() -> void:
	var arena := TestArena.new()
	add_child(arena)
	arena.hud = HUD.new()
	arena.add_child(arena.hud)
	arena.settings_panel = TestSettings.new()
	arena.hud.add_child(arena.settings_panel)
	arena.settings_panel.closed.connect(arena._on_settings_closed)
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	for legacy: String in ["", "unknown_legacy"]:
		var stage: Dictionary = StageCatalog.get_stage(legacy)
		check(stage.get("id") == "star_temple" and stage == StageCatalog.get_stage("star_temple"),
			"legacy stage fallback [%s]" % legacy)
	check(with_empty_history(func() -> bool: return UiQaMenuChecks.run_match_history(self)), "history fixture and cleanup")
	UiQaLanAndHudChecks.run_lan_ips(self)
	UiQaMenuChecks.run_menu_pages(self)
	UiQaLanAndHudChecks.run_lan_lobby(self)
	UiQaLanAndHudChecks.run_lan_resilience(self)
	UiQaMenuChecks.run_audio(self)
	UiQaMenuChecks.run_audio_output_devices(self)
	_settings(arena)
	_keys(arena.hud.keybind_panel)
	_keybind_exit()
	UiQaMenuChecks.run_mirror_tips(self)
	_props()
	UiQaMenuChecks.run_menu_portraits(self)
	UiQaMenuChecks.run_habit_recency_decay(self)
	await UiQaLanAndHudChecks.run_match_features(self, arena.hud)
	await UiQaLanAndHudChecks.run_hud(self, arena.hud)
	AudioManager.stop_bgm(0.0)
	arena.queue_free()
	# Allow the audio mixer to retire stopped playback before autoload teardown.
	await _wait_real_ms(120)
	print("UI checks=", checks, " failures=", failures)
	print("UI_SYSTEMS_QA=PASS" if failures == 0 else "UI_SYSTEMS_QA=FAIL")
	get_tree().quit(0 if failures == 0 else 1)

func _settings(arena: ArenaMain) -> void:
	var panel: SettingsPanel = arena.settings_panel
	for lan: bool in [false, true]:
		GameState.mode = GameState.GameMode.LAN_HOST if lan else GameState.GameMode.VS_AI
		arena._toggle_in_match_settings()
		check(panel.visible and panel.in_match_mode and get_tree().paused != lan, "pause mode")
		check(panel._restart_btn.disabled == lan and panel._badge.text.contains("不暂停") == lan, "LAN restart and badge")
		for enabled: bool in [false, true]:
			panel.glow_toggle.button_pressed = enabled
			panel.shake_toggle.button_pressed = enabled
			check(panel.glow_enabled == enabled and AudioManager.camera_shake_enabled == enabled, "glow and shake")
		arena._toggle_in_match_settings()
		check(not panel.visible and not get_tree().paused, "resume")
	GameState.mode = GameState.GameMode.VS_AI

func _keys(panel: KeybindPanel) -> void:
	# Presets save immediately. Preserve custom bindings and even the absence of a file.
	var path: String = KeybindManager.SAVE_PATH
	if FileAccess.file_exists(path + ".tmp"):
		check(false, "keybinding temporary file already exists")
		return
	var existed: bool = FileAccess.file_exists(path)
	var original: PackedByteArray = FileAccess.get_file_as_bytes(path) if existed else PackedByteArray()
	if existed and FileAccess.get_open_error() != OK:
		check(false, "cannot snapshot keybindings")
		return
	var bindings: Dictionary = KeybindManager.current_bindings.duplicate(true)
	var damaged := ConfigFile.new()
	damaged.set_value(KeybindManager.CFG_SECTION, "move_forward", ["key:90"])
	damaged.set_value(KeybindManager.CFG_SECTION, "skill_q", ["key:invalid"])
	var saved: Error = damaged.save(path)
	KeybindManager.current_bindings["attack"] = []
	KeybindManager.load_bindings()
	check(saved == OK and KeybindManager.current_bindings == KeybindManager.DEFAULT_BINDINGS,
		"invalid key config drops stale and partially loaded bindings")
	panel.open_panel()
	for laptop: bool in [false, true, false]:
		panel._apply_preset(laptop)
		var keys: Array = KeybindPanel.LAPTOP if laptop else KeybindPanel.NUMPAD
		for i: int in keys.size():
			check(KeybindManager.get_specs(KeybindPanel.COMBAT_ACTIONS[i]).has("key:%d" % keys[i]), "preset key %d" % i)
	var duplicate: String = "key:%d" % KEY_KP_4
	KeybindManager.current_bindings["skill_q"] = [duplicate]
	check(panel._refresh_conflicts().has(duplicate) and panel.conflict_label.visible, "conflict warning")
	panel.close_panel()
	KeybindManager.current_bindings = bindings
	KeybindManager.apply_all()
	if existed:
		var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
		if file:
			file.store_buffer(original)
			file.close()
		check(file != null and FileAccess.get_file_as_bytes(path) == original, "restore keybindings")
	else:
		check(DirAccess.remove_absolute(ProjectSettings.globalize_path(path)) == OK, "remove QA bindings")

func _keybind_exit() -> void:
	var kp := KeybindPanel.new()
	add_child(kp)
	var connected: bool = KeybindManager.bindings_changed.is_connected(kp._rebuild_rows)
	kp.listening_action = "skill_q"
	kp.listening_idx = 0
	kp.listen_armed = true
	remove_child(kp)
	check(connected and not KeybindManager.bindings_changed.is_connected(kp._rebuild_rows)
		and not get_viewport().size_changed.is_connected(kp._apply_safe_area)
		and kp.listening_action.is_empty() and kp.listening_idx == -1 and not kp.listen_armed,
		"detached keybind panel stops listening and disconnects signals")
	kp.free()

func _props() -> void:
	for kind: String in ["crystal_pillar", "cooling_core"]:
		var prop := StageProps.DestructibleProp.new()
		add_child(prop)
		prop.setup(Vector3.ZERO, 1, 3, 100, kind, "mp")
		var healthy: Color = prop._mat.emission
		prop.take_prop_damage(40)
		check(prop._mat.emission == healthy, "60 percent healthy")
		prop.take_prop_damage(1)
		prop._process(0.03)
		check(absf(prop._visual.rotation.z) > 0.01, "tilt")
		prop._process(0.09)
		check(is_zero_approx(prop._visual.rotation.z), "recoil reset")
		prop.take_prop_damage(29)
		check(prop._mat.emission.g > 0.5 and prop._mat.emission.b < 0.2, "30 percent amber")
		prop.take_prop_damage(1)
		var energy: float = prop._mat.emission_energy_multiplier
		prop._process(0.05)
		check(prop._mat.emission.g < 0.1 and not is_equal_approx(energy, prop._mat.emission_energy_multiplier), "crimson pulse")
		energy = prop._mat.emission_energy_multiplier
		prop.set_domain_dim(1.0)
		check(is_equal_approx(prop._mat.emission_energy_multiplier, energy * 0.12), "domain dim")
		prop.set_domain_dim(0.0)
		check(is_equal_approx(prop._mat.emission_energy_multiplier, energy), "restore glow")
		prop.free()
