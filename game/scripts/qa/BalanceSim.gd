extends Node

const ARENA := preload("res://scenes/Arena.tscn")
const IDS := ["whale", "claude", "chatgpt", "gemini"]
const REPORT := "res://../agents_workspace/balance_report.md"
const LIMIT := 45.0

var rounds := 1
var speed := 8.0
var limit := LIMIT
var stage_id := "star_temple"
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
		get_tree().quit(2)
		return
	if not GameState.STAGE_META.has(stage_id):
		push_error("Unknown --stage=%s (expected star_temple/sky_islands/cyber_tower/frost_citadel/bamboo_valley)" % stage_id)
		get_tree().quit(2)
		return
	if scale_name not in ["standard", "giant"]:
		push_error("Expected --scale=standard or --scale=giant")
		get_tree().quit(2)
		return
	if domain_name not in ["closed", "open"]:
		push_error("Expected --domain=closed or --domain=open")
		get_tree().quit(2)
		return
	process_priority = 1000
	Engine.physics_ticks_per_second = int(60 * speed)
	Engine.max_physics_steps_per_frame = int(8 * speed)
	GameState.mode = GameState.GameMode.VS_AI
	GameState.match_format = GameState.MatchFormat.DUEL_1V1
	GameState.match_rounds_to_win = 1
	GameState.ai_difficulty = 1
	GameState.selected_stage_id = stage_id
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
					GameState.local_char_id = pair[0]
					GameState.remote_char_id = pair[1]
					domains = [0, 0]
					clashes = 0
					previous_owner = null
					previous_clash = false
					arena = ARENA.instantiate()
					add_child(arena)
					arena.p1.is_local_player = false
					arena.p1.is_ai = true
					var brain := FighterAI.new()
					arena.p1.add_child(brain)
					brain.setup(arena.p1, 1)
					deadline = Time.get_ticks_msec() + int(maxf(90000.0, limit * 2000.0) / speed)
					Engine.time_scale = speed
					while arena.match_time < limit and arena.p1.hp > 0 and arena.p2.hp > 0:
						await get_tree().process_frame
						_sample()
						if Time.get_ticks_msec() > deadline:
							push_error("Wall clock limit reached for %s vs %s" % pair)
							get_tree().quit(1)
							return
					_record(pair)
					arena.queue_free()
					arena = null
					await get_tree().process_frame
	_write_report()

func _process(_delta: float) -> void:
	if arena != null and Engine.time_scale == 1.0:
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

func _write_report() -> void:
	var cfg_tag := GameState.selected_stage_id
	if scale_name != "standard" or domain_name != "closed":
		cfg_tag += " | scale=%s | domain=%s" % [scale_name, domain_name]
	var lines := PackedStringArray(["# AI combat balance", "",
		"%d fights | Standard AI (1) | %.0fx | %.0f s limit, higher HP %% wins | %s" % [rows.size(), speed, limit, cfg_tag], "",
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
		get_tree().quit(0)
		return
	var output := FileAccess.open(ProjectSettings.globalize_path(REPORT).simplify_path(), FileAccess.WRITE)
	if not output:
		push_error("Cannot open balance report")
		get_tree().quit(1)
		return
	output.store_string(report)
	output.flush()
	get_tree().quit(0 if output.get_error() == OK else 1)
