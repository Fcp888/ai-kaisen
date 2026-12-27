class_name MatchHistory
extends RefCounted

const _GAME_STATE_SCRIPT = preload("res://scripts/autoload/GameState.gd")
const PATH := "user://match_history.json"
const LIMIT := 20
const TEXT_FIELDS := ["time_str", "player_char", "enemy_char", "stage_name", "format_label", "diff_name", "rule_tag"]
const STAT_FIELDS := ["duration_sec", "max_combo", "damage_dealt", "domains"]
const RANKS: Array[String] = ["S+", "S", "A", "B"]

static func _number(value: Variant) -> float:
	if (value is float or value is int) and is_finite(float(value)):
		return maxf(0.0, float(value))
	return 0.0

static func _normalize(entry: Dictionary) -> Dictionary:
	if entry.get("result") not in ["胜", "负", "平"]:
		return {}
	var row := {"result": entry.result}
	for key in TEXT_FIELDS:
		row[key] = entry[key] if entry.get(key) is String else ""
	var rank_value: Variant = entry.get("rank", "")
	var clean_rank: String = rank_value.strip_edges() if rank_value is String else ""
	row["rank"] = clean_rank if clean_rank in RANKS else ""
	for key in STAT_FIELDS:
		row[key] = _number(entry.get(key))
	row.max_combo = int(row.max_combo)
	row.domains = int(row.domains)
	return row

static func _empty() -> Dictionary:
	return {"entries": [], "career": {"total": 0, "wins": 0, "losses": 0, "best_combo": 0, "best_damage": 0.0}}

static func _count(stats: Dictionary, row: Dictionary) -> void:
	stats.total += 1
	stats.wins += int(row.result == "胜")
	stats.losses += int(row.result == "负")
	stats.best_combo = maxi(stats.best_combo, row.max_combo)
	stats.best_damage = maxf(stats.best_damage, row.damage_dealt)

static func _read() -> Dictionary:
	var data := _empty()
	if not FileAccess.file_exists(PATH):
		return data
	var file := FileAccess.open(PATH, FileAccess.READ)
	if file == null:
		data.error = FileAccess.get_open_error()
		return data
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		return data
	var parsed: Variant = json.data
	if not parsed is Dictionary or not parsed.get("entries") is Array:
		return data
	for item in parsed.entries:
		if not item is Dictionary:
			continue
		var row := _normalize(item)
		if not row.is_empty():
			data.entries.append(row)
			_count(data.career, row)
			if data.entries.size() == LIMIT:
				break
	# Lifetime counters survive eviction of the oldest detail.
	if parsed.get("career") is Dictionary:
		var stats: Dictionary = parsed.career
		for key in data.career:
			if _number(stats.get(key)) < data.career[key]:
				return data
		if _number(stats.get("wins")) + _number(stats.get("losses")) <= _number(stats.get("total")):
			for key in data.career:
				var value := _number(stats.get(key))
				data.career[key] = value if key == "best_damage" else int(value)
	return data

static func _save(data: Dictionary) -> Error:
	var temp := PATH + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	var written := file.store_string(JSON.stringify(data))
	file.flush()
	var err := file.get_error()
	file.close()
	if not written or err != OK:
		DirAccess.remove_absolute(temp)
		return ERR_FILE_CANT_WRITE
	err = DirAccess.rename_absolute(temp, PATH)
	if err != OK:
		DirAccess.remove_absolute(temp)
	return err

static func record_match(entry: Dictionary) -> Error:
	var row := _normalize(entry)
	if row.is_empty():
		return ERR_INVALID_PARAMETER
	if row.time_str.is_empty():
		row.time_str = Time.get_datetime_string_from_system(false, true)
	var data := _read()
	if data.has("error"):
		return data.error
	_count(data.career, row)
	data.entries.push_front(row)
	if data.entries.size() > LIMIT:
		data.entries.pop_back()
	return _save(data)

static func load_entries() -> Array:
	return _read().entries

static func get_career_summary() -> Dictionary:
	var data := _read()
	var stats: Dictionary = data.career
	stats.win_rate = 100.0 * stats.wins / stats.total if stats.total else 0.0
	var win_streak := 0
	var rank_counts := {"S+": 0, "S": 0, "A": 0, "B": 0}
	var entries: Array = data.entries
	for i in entries.size():
		var row: Dictionary = entries[i]
		if i == win_streak and row.result == "胜":
			win_streak += 1
		if rank_counts.has(row.rank):
			rank_counts[row.rank] += 1
	stats.win_streak = win_streak
	stats.rank_counts = rank_counts
	return stats

static func format_share_summary() -> String:
	var stats := get_career_summary()
	if stats.total == 0:
		return "AI拟人乱斗：暂无战绩，来开一局！"
	var summary := "AI拟人乱斗 %s 生涯战绩：%d 场 · 胜 %d（%.1f%%）· 最高连击 %d · 单局最高伤害 %s" % [
		_GAME_STATE_SCRIPT.APP_VERSION, stats.total, stats.wins, stats.win_rate, stats.best_combo, String.num(stats.best_damage, 1)
	]
	if stats.win_streak >= 2:
		summary += " · 当前 %d 连胜" % stats.win_streak
	var s_plus := int(stats.rank_counts.get("S+", 0))
	if s_plus > 0:
		summary += " · S+×%d" % s_plus
	var highlights: Array[String] = []
	var seen := {}
	for row in load_entries():
		var rank := str(row.get("rank", ""))
		var rule_tag := str(row.get("rule_tag", ""))
		var item := ""
		if not rank.is_empty() and not rule_tag.is_empty():
			item = "%s（%s）" % [rank, rule_tag]
		elif not rank.is_empty():
			item = rank
		elif not rule_tag.is_empty():
			item = rule_tag
		if not item.is_empty() and not seen.has(item):
			seen[item] = true
			highlights.append(item)
	if not highlights.is_empty():
		summary += " · 近期对局：" + " / ".join(highlights)
	return summary

static func clear_history() -> Error:
	return _save(_empty())
