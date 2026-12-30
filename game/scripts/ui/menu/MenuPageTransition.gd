extends RefCounted
## 主菜单面板切页缓动、外部单例信号订阅管理与局域网房间快照去重。

const MenuRosterPage = preload("res://scripts/ui/menu/MenuRosterPage.gd")

var active_panel_tween: Tween = null
var _sliding_panel: Control = null
var _panel_rest_x: float = 0.0

func finish_panel_transition(page_roster: Control, page_lan: Control) -> void:
	if active_panel_tween != null and active_panel_tween.is_valid():
		active_panel_tween.kill()
	if is_instance_valid(_sliding_panel):
		_sliding_panel.modulate.a = 1.0
		_sliding_panel.position.x = _panel_rest_x
		# 滑动中若父控件已重算 offset_right，恢复 x 后按新的安全区重新定宽。
		if _sliding_panel == page_roster or _sliding_panel == page_lan:
			MenuRosterPage.fit_setup_page(_sliding_panel)
	on_panel_transition_finished()

func on_panel_transition_finished() -> void:
	active_panel_tween = null
	_sliding_panel = null

func animate_panel_in(host: Node, active_ctrl: Control) -> void:
	_sliding_panel = active_ctrl
	_panel_rest_x = active_ctrl.position.x
	active_ctrl.modulate.a = 0.0
	active_ctrl.position.x = _panel_rest_x - 24.0
	active_panel_tween = host.create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	active_panel_tween.tween_property(active_ctrl, "modulate:a", 1.0, 0.22)
	active_panel_tween.tween_property(active_ctrl, "position:x", _panel_rest_x, 0.24)
	active_panel_tween.finished.connect(on_panel_transition_finished, CONNECT_ONE_SHOT)

func set_external_signals(menu: Node, enabled: bool) -> void:
	var vp: Viewport = menu.get_viewport()
	if is_instance_valid(vp):
		set_subscription(vp.size_changed, Callable(menu, &"_apply_safe_area"), enabled)
	if is_instance_valid(KeybindManager):
		set_subscription(KeybindManager.bindings_changed, Callable(menu, &"_refresh_roster_skills"), enabled)
	if is_instance_valid(GameState) and GameState.has_signal("touch_mode_changed"):
		set_subscription(GameState.touch_mode_changed, Callable(menu, &"_on_touch_mode_changed"), enabled)
	if not is_instance_valid(NetworkManager):
		return
	set_subscription(NetworkManager.rooms_updated, Callable(menu, &"_on_rooms_updated"), enabled)
	set_subscription(NetworkManager.peer_connected_game, Callable(menu, &"_on_peer_connected"), enabled)
	set_subscription(NetworkManager.peer_disconnected_game, Callable(menu, &"_on_peer_disconnected"), enabled)
	set_subscription(NetworkManager.connection_failed_game, Callable(menu, &"_on_conn_failed"), enabled)
	set_subscription(NetworkManager.start_match_signal, Callable(menu, &"_on_start_match_rpc"), enabled)
	set_subscription(NetworkManager.remote_char_selected, Callable(menu, &"_on_remote_char_selected"), enabled)
	set_subscription(NetworkManager.match_config_changed, Callable(menu, &"_on_match_config_changed"), enabled)
	set_subscription(NetworkManager.lobby_updated, Callable(menu, &"_on_lobby_updated"), enabled)
	set_subscription(NetworkManager.ping_updated, Callable(menu, &"_on_ping_updated"), enabled)
	if NetworkManager.has_signal("slot_configs_updated"):
		set_subscription(NetworkManager.slot_configs_updated, Callable(menu, &"_on_slot_configs_updated"), enabled)

func set_subscription(source: Signal, callback: Callable, enabled: bool) -> void:
	if not enabled:
		disconnect_if_connected(source, callback)
	elif not source.is_connected(callback):
		source.connect(callback)

func disconnect_if_connected(source: Signal, callback: Callable) -> void:
	if source.is_connected(callback):
		source.disconnect(callback)

# 探活时间不影响房间按钮。保留顺序与端口等信息，刷新同一列表不打断按压和焦点。
func build_rooms_snapshot(rooms: Array) -> Array:
	var snapshot: Array = []
	for room in rooms:
		if room is Dictionary:
			var entry: Dictionary = (room as Dictionary).duplicate()
			entry.erase("time")
			snapshot.append(entry)
	return snapshot
