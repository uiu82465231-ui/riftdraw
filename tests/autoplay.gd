extends SceneTree
## Headless AI-vs-AI balance harness.
##   godot --headless --path <project> -s res://tests/autoplay.gd -- --matches 6 --caps 2,3 [--seed 3000] [--save] [--reveal]
## Runs --matches per chain cap on the SAME seeds (paired comparison) and prints a summary table.
## Targets: first-boss team win rate <= 70%, traps destroyed before triggering 15%-40%.


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var matches := 6
	var caps: Array = [2]
	var save := false
	var reveal := false
	var seed0 := 3000
	for i in args.size():
		match args[i]:
			"--matches":
				matches = int(args[i + 1])
			"--cap":
				caps = [int(args[i + 1])]
			"--caps":
				caps = []
				for c in String(args[i + 1]).split(","):
					caps.append(int(c))
			"--seed":
				seed0 = int(args[i + 1])
			"--save":
				save = true
			"--reveal":
				reveal = true
	var pers := ["rusher", "trapper", "counter"]
	var table: Array = []
	var last_sim: RDSim = null
	for cap in caps:
		print("\n=== Chain cap 1+%d" % cap)
		var results: Array = []
		for m in matches:
			var seed_value := seed0 + m
			var sim := RDSim.new(RDData.load_default(), {"seed": seed_value, "max_chain_responses": cap})
			var pb: String = pers[m % 3]
			var pr: String = pers[(m + 1) % 3]
			sim.controllers[0] = RDAI.new(0, pb, sim.data, seed_value)
			sim.controllers[1] = RDAI.new(1, pr, sim.data, seed_value + 1)
			var guard := 0
			while sim.phase != "over" and sim.game_time < 1800.0 and guard < 200000:
				sim.step()
				guard += 1
			if sim.phase != "over":
				sim.end_match(2, "time_cap")
			var s := sim.telemetry.summary(sim)
			results.append(s)
			last_sim = sim
			if save:
				RDTelemetry.append_history(s)
			print("  seed %d  %-7s vs %-7s  %s  %-4s %-22s boss1=%-4s slow=%4.1f%%  traps %d/%d destroyed %3.0f%%" % [
				seed_value, pb, pr, RDSim.fmt_time(float(s["duration"])), RDSim.team_name(int(s["winner"])), s["end_reason"],
				"-" if int(s["first_boss_team"]) < 0 else RDSim.team_name(int(s["first_boss_team"])),
				float(s["slow_pct"]), int(s["traps_destroyed_untriggered"]), int(s["traps_set"]), float(s["trap_destroyed_pct"])])
		table.append(_row(cap, results))
	print("\n%-10s | %-9s | %-17s | %-22s | %-8s | %-22s" % ["Chain cap", "Avg time", "Base / DeckOut", "First-boss win (<=70%)", "Slow %", "Traps destroyed (15-40%)"])
	print("-".repeat(104))
	for r in table:
		print("%-10s | %-9s | %-17s | %-22s | %-8s | %-22s" % [r["cap"], r["avg"], r["split"], r["boss"], r["slow"], r["traps"]])
	if reveal and last_sim != null:
		print("\n--- Post-Match Reveal sample (last match) ---")
		var rx := RegEx.new()
		rx.compile("\\[/?[a-z_]+(=[^\\]]*)?\\]")
		print(rx.sub(PostMatch.build(last_sim, 0), "", true))
	quit(0)


func _row(cap: int, results: Array) -> Dictionary:
	var n := results.size()
	var dur := 0.0
	var base := 0
	var deck := 0
	var other := 0
	var with_boss := 0
	var boss_won := 0
	var slow := 0.0
	var traps := 0
	var destroyed := 0
	for s in results:
		dur += float(s["duration"])
		slow += float(s["slow_pct"])
		traps += int(s["traps_set"])
		destroyed += int(s["traps_destroyed_untriggered"])
		var reason := String(s["end_reason"])
		if reason == "base_destroyed":
			base += 1
		elif reason.begins_with("deck_out"):
			deck += 1
		else:
			other += 1
		var fb := int(s["first_boss_team"])
		var w := int(s["winner"])
		if fb >= 0 and w < 2:
			with_boss += 1
			if fb == w:
				boss_won += 1
	var boss_rate := -1.0 if with_boss == 0 else 100.0 * boss_won / with_boss
	var trap_rate := 0.0 if traps == 0 else 100.0 * destroyed / traps
	return {
		"cap": "1+%d" % cap,
		"avg": RDSim.fmt_time(dur / maxf(1, n)),
		"split": "%d / %d%s" % [base, deck, "" if other == 0 else " (+%d other)" % other],
		"boss": "n/a" if boss_rate < 0 else "%d/%d = %.0f%% %s" % [boss_won, with_boss, boss_rate, "OK" if boss_rate <= 70.0 else "HIGH"],
		"slow": "%.1f%%" % (slow / maxf(1, n)),
		"traps": "%d/%d = %.0f%% %s" % [destroyed, traps, trap_rate, "OK" if trap_rate >= 15.0 and trap_rate <= 40.0 else "OUT"],
	}
