extends Node

const ARENA := preload("res://scenes/Arena.tscn")
const IDS := ["whale", "claude", "chatgpt", "gemini"]
const REPORT := "res://../agents_workspace/balance_report.md"
const LIMIT := 45.0
const DEFAULT_STAGE := "star_temple"

var rounds := 1
var speed := 8.0
var limit := LIMIT
var stage_id := DEFAULT_STAGE
var stage_ids := StageCatalog.get_all_ids()
var difficulty := 1
var scale_name := "standard"
var domain_name := "closed"
var no_report := false
var arena: ArenaMain
var previous_owner: FighterController
var previous_clash := false
var domains := [0, 0]
var clashes := 0
var deadline: int
var rows := PackedStringArray()
var stats := {}

func _ready() -> void:
	var old_scale := Engine.time_scale
	var old_ticks := Engine.physics_ticks_per_second
	var old_steps := Engine.max_physics_steps_per_frame
	var code := await _run()
	# 包括启动失败、超时和报告写入失败。此处已离开对战回调，可以同步销毁整棵子树。
	_release_arena()
	Engine.time_scale = old_scale
	Engine.physics_ticks_per_second = old_ticks
	Engine.max_physics_steps_per_frame = old_steps
	if not is_inside_tree():
		return
	# stop_all_audio 会清空音频库，只能在全部场次结束时调用。与 CombatMechanicsQA 一样
	# 保持主循环运行，让混音线程和主线程共同回收最后一批 WAV 播放实例。
	AudioManager.stop_all_audio()
	if code != 2:
		await get_tree().create_timer(0.5, true, false, true).timeout
	if is_inside_tree():
		get_tree().quit(code)

func _env_int(key: String, low: int, high: int, fallback: int) -> int:
	var raw := OS.get_environment(key).strip_edges()
	if not raw.is_valid_int():
		return fallback
	var value := raw.to_int()
	return value if value >= low and value <= high else fallback

func _run() -> int:
	# 环境变量仅提供默认值，已有命令行选项保留优先级与原有校验规则。
	rounds = _env_int("BALANCE_ROUNDS", 1, 4, 1)
	difficulty = _env_int("BALANCE_DIFF", 0, 6, 1)
	var requested := OS.get_environment("BALANCE_STAGE").strip_edges().to_lower()
	if requested == "all" or requested in stage_ids:
		stage_id = requested
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg.begins_with("--rounds="):
			rounds = arg.get_slice("=", 1).to_int()
		elif arg.begins_with("--max-time="):
			limit = arg.get_slice("=", 1).to_float()
		elif arg.begins_with("--time-scale="):
			speed = arg.get_slice("=", 1).to_float()
		elif arg == "--fast":
			speed = 8.0
		elif arg.begins_with("--stage="):
			stage_id = arg.get_slice("=", 1)
		elif arg.begins_with("--scale="):
			scale_name = arg.get_slice("=", 1)
		elif arg.begins_with("--domain="):
			domain_name = arg.get_slice("=", 1)
		elif arg == "--no-report":
			no_report = true
	if rounds < 1 or limit <= 0.0 or speed not in [4.0, 8.0]:
		push_error("Expected --rounds=N (positive), --max-time=T (positive) and --time-scale=4 or 8")
		return 2
	if stage_id != "all" and stage_id not in stage_ids:
		push_error("Unknown --stage=%s (expected %s/all)" % [stage_id, "/".join(stage_ids)])
		return 2
	if scale_name not in ["standard", "giant"]:
		push_error("Expected --scale=standard or --scale=giant")
		return 2
	if domain_name not in ["closed", "open"]:
		push_error("Expected --domain=closed or --domain=open")
		return 2
	process_priority = 1000
	Engine.physics_ticks_per_second = int(60 * speed)
	Engine.max_physics_steps_per_frame = int(8 * speed)
	GameState.mode = GameState.GameMode.VS_AI
	GameState.match_format = GameState.MatchFormat.DUEL_1V1
	GameState.match_rounds_to_win = 1
	GameState.ai_difficulty = difficulty
	GameState.arena_scale_mode = GameState.ArenaScaleMode.GIANT if scale_name == "giant" else GameState.ArenaScaleMode.STANDARD
	GameState.domain_barrier_mode = GameState.DomainBarrierMode.OPEN if domain_name == "open" else GameState.DomainBarrierMode.CLOSED
	for character in IDS:
		stats[character] = {"wins": 0, "losses": 0, "draws": 0, "seconds": 0.0,
			"win_hp": 0.0, "loss_hp": 0.0, "damage": 0.0, "domains": 0, "clashes": 0}
	for cycle in rounds:
		for first in IDS.size():
			for second in range(first + 1, IDS.size()):
				for side in 2:
					var pair := [IDS[first], IDS[second]]
					if side == 1:
						pair.reverse()
					if not await _play_fight(pair):
						return 1
					_release_arena()
					await get_tree().process_frame
					if not is_inside_tree() or is_queued_for_deletion():
						return 1
	return _write_report()

func _play_fight(pair: Array) -> bool:
	GameState.selected_stage_id = stage_ids[rows.size() % stage_ids.size()] if stage_id == "all" else stage_id
	GameState.local_char_id = pair[0]
	GameState.remote_char_id = pair[1]
	domains = [0, 0]
	clashes = 0
	previous_clash = false
	arena = ARENA.instantiate()
	if is_instance_valid(arena):
		add_child(arena)
	if not _fight_available():
		push_error("Arena initialization failed for %s vs %s" % pair)
		return false
	arena.p1.is_local_player = false
	arena.p1.is_ai = true
	var brain := FighterAI.new()
	arena.p1.add_child(brain)
	if not brain.is_inside_tree():
		brain.free()
		push_error("Could not attach P1 AI")
		return false
	brain.setup(arena.p1, difficulty)
	deadline = Time.get_ticks_msec() + int(maxf(90000.0, limit * 2000.0) / speed)
	Engine.time_scale = speed
	while arena.match_time < limit and arena.p1.hp > 0 and arena.p2.hp > 0:
		await get_tree().process_frame
		if not _fight_available():
			push_error("Arena unloaded during %s vs %s" % pair)
			return false
		_sample()
		if Time.get_ticks_msec() > deadline:
			push_error("Wall clock limit reached for %s vs %s" % pair)
			return false
	_record(pair)
	return true

func _fight_available() -> bool:
	return is_inside_tree() and not is_queued_for_deletion() \
		and is_instance_valid(arena) and arena.is_inside_tree() and not arena.is_queued_for_deletion() \
		and is_instance_valid(arena.p1) and arena.p1.is_inside_tree() and not arena.p1.is_queued_for_deletion() \
		and is_instance_valid(arena.p2) and arena.p2.is_inside_tree() and not arena.p2.is_queued_for_deletion()

func _release_arena() -> void:
	previous_owner = null
	var old := arena
	arena = null
	if is_instance_valid(old):
		old.free()  # 包括挂在 P1 下的 FighterAI，不等待下一帧的删除队列。
	# 未成功入树的场景不会收到 _exit_tree，最终退出前也再检查一次缓存。
	ArenaMain.clear_combat_caches()

func _process(_delta: float) -> void:
	if is_instance_valid(arena) and Engine.time_scale == 1.0:
		Engine.time_scale = speed

func _sample() -> void:
	var owner_now := arena.get_domain_owner()
	if owner_now != previous_owner and owner_now != null:
		domains[0 if owner_now == arena.p1 else 1] += 1
	previous_owner = owner_now
	var active := arena.is_clash_active()
	if active and not previous_clash:
		clashes += 1
	previous_clash = active

func _record(pair: Array) -> void:
	var fighters := [arena.p1, arena.p2]
	var health := []
	var damage := []
	for fighter in fighters:
		health.append(100.0 * maxf(0, fighter.hp) / fighter.max_hp)
		damage.push_front(fighter.max_hp - maxf(0, fighter.hp))
	var winner := -1 if is_equal_approx(health[0], health[1]) else int(health[1] > health[0])
	var duration := minf(limit, arena.match_time)
	for side in 2:
		var total: Dictionary = stats[pair[side]]
		total.seconds += duration
		total.damage += damage[side]
		total.domains += domains[side]
		total.clashes += clashes
		if winner == -1:
			total.draws += 1
		elif winner == side:
			total.wins += 1
			total.win_hp += health[side]
		else:
			total.losses += 1
			total.loss_hp += health[side]
	rows.append("| %d | %s | %s | %s | %s | %.2f | %.1f / %.1f | %.1f / %.1f | %d / %d | %d |" % [
		rows.size() + 1, pair[0], pair[1], pair[winner] if winner >= 0 else "Draw",
		"KO" if health.min() <= 0 else "Time", duration, health[0], health[1],
		damage[0], damage[1], domains[0], domains[1], clashes])

func _write_report() -> int:
	var cfg_tag := "all (%s)" % ", ".join(stage_ids) if stage_id == "all" else stage_id
	var ai_tag := "Standard AI (1)" if difficulty == 1 else "AI (%d)" % difficulty
	if scale_name != "standard" or domain_name != "closed":
		cfg_tag += " | scale=%s | domain=%s" % [scale_name, domain_name]
	var lines := PackedStringArray(["# AI combat balance", "",
		"%d fights | %s | %.0fx | %.0f s limit, higher HP %% wins | %s" % [rows.size(), ai_tag, speed, limit, cfg_tag], "",
		"| Fighter | W-L-D | Win % | Avg s | Avg HP % in wins / losses | Damage | Domains | Clashes |",
		"|---|---|---:|---:|---|---:|---:|---:|"])
	for character in IDS:
		var total: Dictionary = stats[character]
		var games: int = total.wins + total.losses + total.draws
		lines.append("| %s | %d-%d-%d | %.1f | %.2f | %s / %s | %.1f | %d | %d |" % [
			character, total.wins, total.losses, total.draws, 100.0 * total.wins / games,
			total.seconds / games, "%.1f" % (total.win_hp / total.wins) if total.wins else "-",
			"%.1f" % (total.loss_hp / total.losses) if total.losses else "-",
			total.damage, total.domains, total.clashes])
	lines.append_array(PackedStringArray(["", "Damage = opponent net HP lost. Clashes count for both participants. Paired values follow P1 / P2 order.", "",
		"| # | P1 | P2 | Winner | End | Seconds | HP % | Damage | Domains | Clashes |",
		"|---:|---|---|---|---|---:|---|---|---|---:|"]))
	lines.append_array(rows)
	var report := "\n".join(lines) + "\n"
	print(report)
	if no_report:
		return 0
	var output := FileAccess.open(ProjectSettings.globalize_path(REPORT).simplify_path(), FileAccess.WRITE)
	if not output:
		push_error("Cannot open balance report")
		return 1
	output.store_string(report)
	output.flush()
	var err := output.get_error()
	output.close()
	return 0 if err == OK else 1
