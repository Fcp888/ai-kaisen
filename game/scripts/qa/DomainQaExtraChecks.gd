extends Node
## 领域配置、状态切换、镜影历史和独立结界探针。实战用例沿用这里的断言计数。

const StateProbe = preload("res://scripts/autoload/GameState.gd")
const MultiFx = preload("res://scripts/arena/domain/MultiDomainClashFx.gd")
const ClashBarScript = preload("res://scripts/ui/hud/DomainClashBar.gd")

var checks: int = 0
var failures: int = 0

func _check(ok: bool, label: String) -> bool:
	checks += 1
	if ok:
		print("[DomainModesQA] PASS  %s" % label)
	else:
		failures += 1
		printerr("[DomainModesQA] FAIL  %s" % label)
	return ok

# ---------------------------------------------------------------------------
# 1. GameState 配置与面积比
# ---------------------------------------------------------------------------
func _check_game_state() -> void:
	print("[DomainModesQA] ===== 1. GameState 配置与面积比 =====")
	_check(is_equal_approx(GameState.DOMAIN_RADIUS_CLOSED, 17.5), "GameState.DOMAIN_RADIUS_CLOSED = 17.5m")
	_check(is_equal_approx(GameState.DOMAIN_RADIUS_OPEN, 25.5), "GameState.DOMAIN_RADIUS_OPEN = 25.5m")
	# 标准场沿用既有 ARENA_RADIUS（25.5m，W1-A 约定保留旧常量不破坏），约 25m 档。
	_check(GameState.ARENA_RADIUS >= 25.0 and GameState.ARENA_RADIUS <= 25.5,
		"GameState.ARENA_RADIUS (STANDARD) = %.2fm（≈25m 档，沿用旧值兼容）" % GameState.ARENA_RADIUS)
	_check(is_equal_approx(GameState.ARENA_RADIUS_GIANT, 53.0), "GameState.ARENA_RADIUS_GIANT = 53.0m")

	GameState.arena_scale_mode = GameState.ArenaScaleMode.STANDARD
	var standard_r: float = GameState.get_active_arena_radius()
	GameState.arena_scale_mode = GameState.ArenaScaleMode.GIANT
	var giant_r: float = GameState.get_active_arena_radius()
	_check(standard_r >= 25.0 and standard_r <= 25.5, "get_active_arena_radius() STANDARD = %.2fm（≈25m 档）" % standard_r)
	_check(is_equal_approx(giant_r, 53.0), "get_active_arena_radius() GIANT = %.2fm" % giant_r)

	GameState.domain_barrier_mode = GameState.DomainBarrierMode.CLOSED
	var closed_r: float = GameState.get_domain_radius()
	var closed_flag: bool = GameState.is_closed_domain()
	GameState.domain_barrier_mode = GameState.DomainBarrierMode.OPEN
	var open_r: float = GameState.get_domain_radius()
	var open_flag: bool = GameState.is_closed_domain()
	_check(is_equal_approx(closed_r, 17.5) and closed_flag, "domain_barrier_mode=CLOSED -> get_domain_radius()=%.2fm, is_closed_domain()=true" % closed_r)
	_check(is_equal_approx(open_r, 25.5) and not open_flag, "domain_barrier_mode=OPEN -> get_domain_radius()=%.2fm, is_closed_domain()=false" % open_r)
	_check(is_equal_approx(GameState.get_domain_radius(GameState.DomainBarrierMode.CLOSED), 17.5)
		and is_equal_approx(GameState.get_domain_radius(GameState.DomainBarrierMode.OPEN), 25.5),
		"get_domain_radius(mode) 显式参数 CLOSED=17.5 / OPEN=25.5")

	# 领域半径不随场地规模放大：GIANT 下仍为 17.5 / 25.5。
	GameState.domain_barrier_mode = GameState.DomainBarrierMode.OPEN
	var giant_open_r: float = GameState.get_domain_radius()
	GameState.domain_barrier_mode = GameState.DomainBarrierMode.CLOSED
	var giant_closed_r: float = GameState.get_domain_radius()
	_check(is_equal_approx(giant_open_r, 25.5) and is_equal_approx(giant_closed_r, 17.5),
		"GIANT 场地中领域半径保持 OPEN=%.2fm / CLOSED=%.2fm（不随场地放大）" % [giant_open_r, giant_closed_r])

	var standard_area: float = standard_r * standard_r
	var giant_area: float = giant_r * giant_r
	var giant_ratio: float = giant_area / standard_area
	_check(giant_ratio >= 4.0 and giant_ratio <= 5.0, "GIANT / STANDARD 面积比 = %.2f× ∈ [4.0, 5.0]" % giant_ratio)

	var open_ratio: float = (giant_open_r * giant_open_r) / giant_area
	var closed_ratio: float = (giant_closed_r * giant_closed_r) / giant_area
	_check(open_ratio < 0.25, "GIANT 下 OPEN 领域面积 / 超大场面积 = %.3f < 0.25（约 1/4–1/5）" % open_ratio)
	_check(closed_ratio < 0.15, "GIANT 下 CLOSED 领域面积 / 超大场面积 = %.3f < 0.15" % closed_ratio)

# 独立实例不入树，不改大厅选项或读写用户设置。
func _check_state_transitions() -> void:
	var state: StateProbe = StateProbe.new()
	state.set_best_of(3)
	state.round_wins_p1 = 1
	state.current_round_num = 2
	state.reset_round_scores()
	_check(state.match_rounds_to_win == 2 and state.round_wins_p1 == 0 and state.current_round_num == 1, "BO3 重开保留胜局目标")
	state.round_wins_p2 = 1
	state.mode = GameState.GameMode.TRAINING
	state.training_dummy_mode = 99
	state.training_zero_cd = true
	state.training_infinite_mp = false
	state.ai_difficulty = 99
	_check(state.match_rounds_to_win == 1 and state.round_wins_p2 == 0 and state.training_dummy_mode == 2
		and state.ai_difficulty == FighterAI.DIFF_MAX, "训练切换清比分，难度与木桩模式限幅")
	state.mode = GameState.GameMode.LAN_CLIENT
	state.match_format = GameState.MatchFormat.TEAM_2V2
	state.slot_chars.clear()
	state.sync_lan_peers({1: {"slot": 0, "char": "whale"}, 9: {"slot": 2, "char": "gemini"},
		7: {"slot": 2, "char": "claude"}, 3: {"slot": -1}, 4: {"slot": 4}}, 7)
	var roster: Array[Dictionary] = state.get_match_roster()
	_check(state.training_dummy_mode == 0 and state.training_infinite_mp and not state.training_zero_cd
		and state.local_char_id == "claude" and roster[2].peer_id == 7 and roster[3].is_ai and roster[2].team == 1,
		"短选角数组和越界、重复 LAN 槽不污染队伍，退出训练复位")
	state.mode = GameState.GameMode.VS_AI
	roster = state.get_match_roster()
	_check(roster[0].peer_id == 1 and roster[0].char_id == "claude" and roster[1].char_id == "whale"
		and roster[2].is_ai and roster[3].is_ai, "断线保留本地选角，清除旧归属")
	var unknown: Dictionary = state.get_character_meta("custom")
	_check(unknown.id == "custom" and unknown.skills.has("F") and unknown.max_hp > 0.0
		and unknown.domain == state.get_domain("custom"), "自定义角色展示与战斗兜底一致")
	state.free()

func _check_mirror_history() -> void:
	var legacy: Dictionary = {"matches_learned": 200, "dodge_left_count": 999, "opening_skill_hist": {"Q": 200},
		"combo_len_hist": [999, 0, 0, 0], "domain_count": 200, "domain_hp_sum": 18000}
	var history: Dictionary = PlayerHabitTracker._sanitize(legacy)
	_check(history.schema_version == PlayerHabitTracker.SCHEMA_VERSION and history.dodge_left_count == 16.0
		and history.domain_count == 12.0 and history.domain_hp_sum == 1080.0, "镜影旧档限重，领域血量均值不变")
	var newer: Dictionary = {"schema_version": PlayerHabitTracker.SCHEMA_VERSION + 1, "matches_learned": 9, "opening_skill_hist": {"Q": 9}}
	_check(PlayerHabitTracker._sanitize(newer).matches_learned == 0 and PlayerHabitTracker.get_opening_slot(newer).is_empty(),
		"未知版本不生成伪倾向")
	var recent: Dictionary = {"matches_learned": 200, "dodge_right_count": 999, "opening_skill_hist": {"E": 999}, "combo_len_hist": [0, 0, 999, 0]}
	history = PlayerHabitTracker._merge_match(history, recent)
	_check(history.dodge_right_count == 4.0 and history.opening_skill_hist.E == 1.0 and history.combo_len_hist[2] == 4,
		"伪造累计局数不能绕过单局预算")
	for _i: int in range(2):
		history = PlayerHabitTracker._merge_match(history, recent)
	_check(history.dodge_right_count > history.dodge_left_count and PlayerHabitTracker.get_opening_slot(history) == "E"
		and history.combo_len_hist[2] > history.combo_len_hist[0] and history.matches_learned == 203,
		"持续换打法 3 局可反超饱和旧习惯")

# ---------------------------------------------------------------------------
# 2. DomainOverlay 参数化表现
# ---------------------------------------------------------------------------
func _check_overlay_parameters() -> void:
	print("[DomainModesQA] ===== 2. DomainOverlay 参数化表现 =====")
	var probe_root: Node3D = Node3D.new()
	probe_root.name = "DomainOverlayProbe"
	add_child(probe_root)
	var overlay: DomainOverlay = DomainOverlay.new()
	overlay.name = "DomainOverlay"
	probe_root.add_child(overlay)
	var caster: Node = Node.new()
	var challenger: Node = Node.new()
	add_child(caster)
	add_child(challenger)

	# 2a) 封闭结界：17.5m + 阵壁可见
	overlay.activate(caster, Vector3.ZERO, 30.0, "whale", 17.5, true)
	var cage_nodes: Array[Node] = []
	for path: String in ["Canopy/Pillars", "Canopy/Meridians", "Canopy/LatitudeRings"]:
		var n: Node3D = overlay.get_node_or_null(path) as Node3D
		if n != null:
			cage_nodes.append(n)
	var beam: Node3D = overlay.get_node_or_null("Canopy/OpenEyeBeam") as Node3D
	_check(cage_nodes.size() == 3, "封闭结界阵壁节点齐全（Pillars/Meridians/LatitudeRings x%d）" % cage_nodes.size())
	_check(is_equal_approx(overlay.active_radius, 17.5), "activate(..., 17.5, true) -> active_radius=%.2fm ≈ 17.5" % overlay.active_radius)
	_check(overlay.is_closed_barrier, "activate(..., 17.5, true) -> is_closed_barrier == true")
	var all_cage_visible: bool = cage_nodes.size() == 3
	for n: Node in cage_nodes:
		if not (n as Node3D).is_visible_in_tree():
			all_cage_visible = false
	_check(all_cage_visible, "封闭结界下阵壁节点全部可见")
	_check(beam != null and not beam.is_visible_in_tree(), "封闭结界下开放领域中心光柱隐藏")

	# 2b) 开放领域：25.5m + 围壁圆柱笼隐藏
	overlay.activate(caster, Vector3.ZERO, 30.0, "whale", 25.5, false)
	_check(is_equal_approx(overlay.active_radius, 25.5), "activate(..., 25.5, false) -> active_radius=%.2fm ≈ 25.5" % overlay.active_radius)
	_check(not overlay.is_closed_barrier, "activate(..., 25.5, false) -> is_closed_barrier == false")
	var all_cage_hidden: bool = cage_nodes.size() == 3
	for n: Node in cage_nodes:
		if (n as Node3D).is_visible_in_tree():
			all_cage_hidden = false
	_check(all_cage_hidden, "开放领域下围壁圆柱笼（Pillars/Meridians/LatitudeRings）全部隐藏")
	_check(beam != null and beam.is_visible_in_tree(), "开放领域下中心阵眼光柱可见")

	# 2c) 阵法对顶：取标准较大半径 25.5m
	overlay.start_clash(caster, challenger, 5.0)
	_check(overlay.clash_active and is_equal_approx(overlay.active_radius, 25.5), "start_clash() -> active_radius=%.2fm ≈ 25.5（对顶不穿模）" % overlay.active_radius)

	overlay.cancel_all()
	caster.queue_free()
	challenger.queue_free()
	probe_root.queue_free()
	await get_tree().process_frame
	await _check_multi_domain_clash()


# ---------------------------------------------------------------------------
# 2d. 3人/4人多重领域对抗（三角共振 / 四极湮灭 / 坍缩清场 / HUD 零泄漏）
# ---------------------------------------------------------------------------
func _sum_participant_shares(parts: Array[Dictionary]) -> float:
	var total: float = 0.0
	for p: Dictionary in parts:
		total += float(p.get("share", 0.0))
	return total


func _check_multi_domain_clash() -> void:
	print("[DomainModesQA] ===== 2d. 3人/4人多重领域对抗与 HUD 回归 =====")
	var probe_root: Node3D = Node3D.new()
	probe_root.name = "MultiDomainClashProbe"
	add_child(probe_root)
	var overlay: DomainOverlay = DomainOverlay.new()
	overlay.name = "MultiDomainOverlay"
	probe_root.add_child(overlay)
	var casters: Array[Node3D] = []
	var offsets: Array[Vector3] = [
		Vector3(-4.0, 0.0, 0.0), Vector3(4.0, 0.0, 0.0),
		Vector3(0.0, 0.0, -4.0), Vector3(0.0, 0.0, 4.0), Vector3(6.0, 0.0, 6.0),
	]
	for i: int in range(offsets.size()):
		var node: Node3D = Node3D.new()
		node.name = "MockCaster%d" % i
		probe_root.add_child(node)
		node.global_position = offsets[i]
		casters.append(node)

	# 1) 2人起手 -> join_clash 推进至 3人「三角共振」与 4人「四极湮灭」
	overlay.start_clash(casters[0], casters[1], 5.0)
	_check(overlay.clash_active and overlay.clash_count == 2 and overlay.clash_participants.size() == 2
		and is_zero_approx(overlay.clash_instability)
		and is_equal_approx(overlay.active_radius, GameState.DOMAIN_RADIUS_OPEN),
		"2人起手对顶：clash_count=2, instability=0, active_radius=25.5m")

	var joined3: bool = overlay.join_clash(casters[2])
	var dup3_rejected: bool = not overlay.join_clash(casters[2])
	var share_before_p3: float = float(overlay.clash_participants[2].get("share", 0.0)) if overlay.clash_participants.size() == 3 else 0.0
	var instab3: float = overlay.clash_instability
	var sum3_init: float = _sum_participant_shares(overlay.clash_participants)
	overlay.add_multi_clash_pressure(casters[2], 0.14)
	var share_after_p3: float = float(overlay.clash_participants[2].get("share", 0.0)) if overlay.clash_participants.size() == 3 else 0.0
	var sum3_after: float = _sum_participant_shares(overlay.clash_participants)
	_check(joined3 and dup3_rejected and overlay.clash_count == 3 and overlay.clash_participants.size() == 3
		and is_equal_approx(instab3, 0.28) and is_equal_approx(sum3_init, 1.0)
		and share_after_p3 > share_before_p3 + 0.05 and is_equal_approx(sum3_after, 1.0)
		and MultiFx.format_clash_title(3, 0.28, 3.0) == "三重领域对抗"
		and MultiFx.format_clash_title(3, 0.80, 3.0) == "三重领域坍缩临界",
		"3人三角共振：join_clash/add_multi_clash_pressure 正确推进人数、占比与不稳定度")

	var parts3_snap: Array[Dictionary] = overlay.clash_participants.duplicate(true)
	var joined4: bool = overlay.join_clash(casters[3])
	var cap5_rejected: bool = not overlay.join_clash(casters[4])
	var instab4: float = overlay.clash_instability
	var share_before_p4: float = float(overlay.clash_participants[3].get("share", 0.0)) if overlay.clash_participants.size() == 4 else 0.0
	overlay.add_multi_clash_pressure(casters[3], 0.16)
	var share_after_p4: float = float(overlay.clash_participants[3].get("share", 0.0)) if overlay.clash_participants.size() == 4 else 0.0
	var sum4_after: float = _sum_participant_shares(overlay.clash_participants)
	_check(joined4 and cap5_rejected and overlay.clash_count == 4 and overlay.clash_participants.size() == 4
		and instab4 > instab3 and is_equal_approx(instab4, 0.70)
		and share_after_p4 > share_before_p4 + 0.05 and is_equal_approx(sum4_after, 1.0)
		and MultiFx.format_clash_title(4, instab4, 3.0) == "四重领域坍缩临界",
		"4人四极湮灭：上限锁4人、不稳定度跃升、占比推进且总和恒为 1.0")
	var parts4_snap: Array[Dictionary] = overlay.clash_participants.duplicate(true)

	# 2) start_multi_clash 直接启动与 _process 不稳定度推进速率（4人 > 3人）
	var direct3: bool = overlay.start_multi_clash([casters[0], casters[1], casters[2]], 3.0)
	overlay._process(0.5)
	var triple_tick_instab: float = overlay.clash_instability
	var direct4: bool = overlay.start_multi_clash([casters[0], casters[1], casters[2], casters[3]], 1.0)
	overlay._process(0.5)
	var quad_tick_instab: float = overlay.clash_instability
	_check(direct3 and direct4 and overlay.clash_count == 4 and overlay.clash_participants.size() == 4
		and is_equal_approx(triple_tick_instab, 0.5 * MultiFx.TRIPLE_INSTABILITY_RATE)
		and is_equal_approx(quad_tick_instab, 0.5 * MultiFx.QUAD_INSTABILITY_RATE)
		and quad_tick_instab > triple_tick_instab,
		"start_multi_clash 3/4人直启与不稳定度时间累积速率正确（四重 > 三重）")

	# 3) 僵局/临界触发多重领域坍缩：全清结界、状态归零不残留
	var tie_eval: Dictionary = MultiFx.evaluate_resolution(overlay.clash_participants, overlay.clash_count)
	var win3_eval: Dictionary = MultiFx.evaluate_resolution([{"share": 0.52}, {"share": 0.24}, {"share": 0.24}], 3)
	_check(bool(tie_eval["collapse"]) and int(tie_eval["winner_idx"]) == -1
		and not bool(win3_eval["collapse"]) and int(win3_eval["winner_idx"]) == 0,
		"MultiDomainClashFx.evaluate_resolution 僵局判坍缩、达标领先判独霸")
	overlay._process(0.6)
	var cleared_on_finish: bool = not overlay.is_active and not overlay.clash_active and overlay.clash_count == 0 \
		and overlay.clash_casters.is_empty() and overlay.clash_participants.is_empty() \
		and overlay.clash_shares.is_empty() and is_zero_approx(overlay.clash_instability) \
		and int(overlay.last_clash_snapshot.get("count", 0)) == 4
	overlay._process(DomainOverlay.SHATTER_SECONDS + 0.1)
	var cleared_after_shatter: bool = not overlay.visible and overlay.last_clash_snapshot.is_empty() \
		and overlay.owner_fighter == null and overlay.challenger_fighter == null \
		and overlay.center_pos.is_zero_approx()
	_check(cleared_on_finish and cleared_after_shatter,
		"多重领域坍缩与碎裂完成后全清结界、状态归零无残留")

	# 4) 既有 2人对顶与半径常量（17.5m / 25.5m）不受多重对抗污染
	overlay.activate(casters[0], Vector3.ZERO, 6.0, "whale", GameState.DOMAIN_RADIUS_CLOSED, true)
	var closed_ok: bool = overlay.is_active and overlay.is_closed_barrier \
		and is_equal_approx(overlay.active_radius, 17.5) and overlay.clash_count == 0
	overlay.start_clash(casters[0], casters[1], 5.0)
	var dual_ok: bool = overlay.clash_active and overlay.clash_count == 2 \
		and is_equal_approx(overlay.active_radius, 25.5) \
		and is_equal_approx(GameState.DOMAIN_RADIUS_CLOSED, 17.5) \
		and is_equal_approx(GameState.DOMAIN_RADIUS_OPEN, 25.5)
	_check(closed_ok and dual_ok, "多重对抗坍缩后 2人对顶与 17.5m/25.5m 半径常量保持无污染")
	overlay.cancel_all()

	# 5) DomainClashBar.set_multi_state 接收 3/4人数据、切回 2人且零节点泄漏
	var bar: Control = ClashBarScript.new()
	bar.size = Vector2(560.0, 44.0)
	probe_root.add_child(bar)
	var bar_children: int = bar.get_child_count()
	var bar_ref: WeakRef = weakref(bar)
	bar.call("set_multi_state", parts3_snap, 3.2, "三重领域对抗")
	var bar3_ok: bool = bool(bar.get("_multi_mode")) and not (bar.get("left_label") as Label).visible \
		and not (bar.get("right_label") as Label).visible \
		and (bar.get("title_label") as Label).text == "三重领域对抗  ·  3.2s" \
		and bar.get_child_count() == bar_children
	bar.call("set_multi_state", parts4_snap, 1.1, "四重领域坍缩临界")
	var bar4_ok: bool = bool(bar.get("_multi_mode")) \
		and (bar.get("title_label") as Label).text == "四重领域坍缩临界  ·  1.1s" \
		and bar.get_child_count() == bar_children
	bar.call("set_state", "阵A", "阵B", Color.CYAN, Color.ORANGE, 0.2, 2.5)
	var bar2_ok: bool = not bool(bar.get("_multi_mode")) and (bar.get("left_label") as Label).visible \
		and (bar.get("right_label") as Label).visible and bar.get_child_count() == bar_children
	bar.call("reset_state")
	_check(bar3_ok and bar4_ok and bar2_ok,
		"DomainClashBar.set_multi_state 兼容 3/4人并可切回 2人，子节点数恒定无膨胀")

	probe_root.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	_check(bar_ref.get_ref() == null, "DomainClashBar 与多重对抗探针释放后零节点泄漏")
