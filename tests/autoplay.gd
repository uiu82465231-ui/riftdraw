extends SceneTree
## Headless AI-vs-AI balance harness.
##   godot --headless --path <project> -s res://tests/autoplay.gd -- --matches 6 --cap 3 --save
## Prints per-match telemetry and an aggregate (match length, first-boss win rate, slow %, traps destroyed %).


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var matches := 6
	var cap := 2
	var save := false
	var seed0 := 1000
	for i in args.size():
		match args[i]:
			"--matches":
				matches = int(args[i + 1])
			"--cap":
				cap = int(args[i + 1])
			"--seed":
				seed0 = int(args[i + 1])
			"--save":
				save = true
	var pers := ["rusher", "trapper", "counter"]
	var results: Array = []
	for m in matches:
		var seed_value := seed0 + m
		var sim := RDSim.new(RDData.load_default(), {"seed": seed_value, "max_chain_responses": cap})
		var pb: String = pers[m % 3]
		var pr: String = pers[(m + 1) % 3]
		sim.controllers[0] = RDAI.new(0, pb, sim.data, seed_value)
		sim.controllers[1] = RDAI.new(1, pr, sim.data, seed_value + 1)
		var t0 := Time.get_ticks_msec()
		var guard := 0
		while sim.phase != "over" and sim.game_time < 1800.0 and guard < 200000:
			sim.step()
			guard += 1
		if sim.phase != "over":
			sim.end_match(2, "time_cap")
		var s := sim.telemetry.summary(sim)
		s["blue_ai"] = pb
		s["red_ai"] = pr
		s["deck_left"] = [sim.players[0].deck.size(), sim.players[1].deck.size()]
		s["levels"] = [_max_level(sim, 0), _max_level(sim, 1)]
		results.append(s)
		if save:
			RDTelemetry.append_history(s)
		print("match %d seed %d  %-7s vs %-7s  %s  winner=%s  %-22s  boss1=%s  kills=%s towers=%s  slow=%.1f%%  timeouts=%d  traps set=%d trig=%d destroyed=%.0f%%  deck=%s lv=%s  (%.1fs real)" % [
			m, seed_value, pb, pr, RDSim.fmt_time(float(s["duration"])), RDSim.team_name(int(s["winner"])), s["end_reason"],
			str(s["first_boss_team"]), str(s["hero_kills"]), str(s["towers_destroyed"]), float(s["slow_pct"]), int(s["window_timeouts"]),
			int(s["traps_set"]), int(s["traps_triggered"]), float(s["trap_destroyed_pct"]), str(s["deck_left"]), str(s["levels"]),
			(Time.get_ticks_msec() - t0) / 1000.0])
	var agg := RDTelemetry.aggregate(results)
	print("\nAGGREGATE: %d matches, avg %s, first-boss team win rate %s (%d with boss), avg slow %.1f%%, traps destroyed before trigger %.1f%%" % [
		agg["matches"], RDSim.fmt_time(float(agg["avg_duration"])),
		"n/a" if float(agg["first_boss_win_rate"]) < 0.0 else "%.0f%%" % float(agg["first_boss_win_rate"]),
		agg["matches_with_boss"], float(agg["avg_slow_pct"]), float(agg["trap_destroyed_pct"])])
	quit(0)


func _max_level(sim: RDSim, team: int) -> int:
	var lv := 0
	for uid in sim.combat.heroes[team]:
		lv = maxi(lv, sim.unit_by_id[uid].level)
	return lv
