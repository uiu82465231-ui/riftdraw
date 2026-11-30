class_name RDTelemetry
extends RefCounted
## Per-match counters + a persistent history file for cross-match stats (e.g. First-Boss team win rate).

const HISTORY_PATH := "user://riftdraw_telemetry.json"

var total_ticks: int = 0
var slow_ticks: int = 0
var chains_opened: int = 0
var windows_opened: int = 0
var window_timeouts: int = 0
var traps_set: int = 0
var traps_triggered: int = 0
var traps_destroyed_untriggered: int = 0
var first_boss_team: int = -1
var boss_kills: Array = [0, 0]
var hero_kills: Array = [0, 0]
var towers_destroyed: Array = [0, 0]
var duration: float = 0.0


func slow_pct() -> float:
	return 0.0 if total_ticks == 0 else 100.0 * float(slow_ticks) / float(total_ticks)


func trap_destroyed_pct() -> float:
	return 0.0 if traps_set == 0 else 100.0 * float(traps_destroyed_untriggered) / float(traps_set)


func summary(sim) -> Dictionary:
	return {
		"seed": sim.seed_value,
		"duration": snappedf(duration, 0.1),
		"winner": sim.winner,
		"end_reason": sim.end_reason,
		"first_boss_team": first_boss_team,
		"boss_kills": boss_kills.duplicate(),
		"hero_kills": hero_kills.duplicate(),
		"towers_destroyed": towers_destroyed.duplicate(),
		"slow_pct": snappedf(slow_pct(), 0.01),
		"chains_opened": chains_opened,
		"windows_opened": windows_opened,
		"window_timeouts": window_timeouts,
		"traps_set": traps_set,
		"traps_triggered": traps_triggered,
		"traps_destroyed_untriggered": traps_destroyed_untriggered,
		"trap_destroyed_pct": snappedf(trap_destroyed_pct(), 0.01),
		"rounds": sim.round_num,
		"max_chain_responses": sim.max_chain_responses,
		"decks": sim.deck_ids.duplicate(),
	}


static func load_history() -> Array:
	if not FileAccess.file_exists(HISTORY_PATH):
		return []
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(HISTORY_PATH))
	return parsed if parsed is Array else []


static func append_history(entry: Dictionary) -> void:
	var hist := load_history()
	hist.append(entry)
	var f := FileAccess.open(HISTORY_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(hist, " "))


static func aggregate(hist: Array) -> Dictionary:
	var n := hist.size()
	var with_boss := 0
	var boss_won := 0
	var dur := 0.0
	var slow := 0.0
	var timeouts := 0
	var traps := 0
	var destroyed := 0
	for e in hist:
		dur += float(e.get("duration", 0))
		slow += float(e.get("slow_pct", 0))
		timeouts += int(e.get("window_timeouts", 0))
		traps += int(e.get("traps_set", 0))
		destroyed += int(e.get("traps_destroyed_untriggered", 0))
		var fb := int(e.get("first_boss_team", -1))
		if fb >= 0 and int(e.get("winner", -1)) >= 0:
			with_boss += 1
			if fb == int(e.get("winner", -1)):
				boss_won += 1
	return {
		"matches": n,
		"avg_duration": 0.0 if n == 0 else dur / n,
		"first_boss_win_rate": -1.0 if with_boss == 0 else 100.0 * boss_won / with_boss,
		"matches_with_boss": with_boss,
		"avg_slow_pct": 0.0 if n == 0 else slow / n,
		"total_window_timeouts": timeouts,
		"trap_destroyed_pct": 0.0 if traps == 0 else 100.0 * destroyed / traps,
	}
