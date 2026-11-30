extends SceneTree
## Plays every Challenge strategy headless and prints win / timeout + time, for tuning.
##   godot --headless --path <project> -s res://tools/challenge_tune.gd -- [mid_hp] [top_hp] [time_limit] [hero_level] [gap]
## The battlefield is frozen until the first command (planning phase), so the clock starts at the
## first action; [gap] = seconds between the follow-up clicks of a multi-step plan.

func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var params := {}
	var keys := ["mid_hp", "top_hp", "time_limit", "hero_level", "gap"]
	for i in mini(a.size(), keys.size()):
		params[keys[i]] = float(a[i])
	if params.has("hero_level"):
		params["hero_level"] = int(params["hero_level"])
	print("params ", params)
	for strat in ["combo_only", "top_no_combo", "brute_mid", "plan_a", "plan_b"]:
		var r := run(strat, params)
		print("%-12s %-8s t=%5.1fs  trap_fired=%s  mid_hp=%d top_hp=%d" % [strat, r["status"], r["t"], str(r["trap"]), r["mid_hp"], r["top_hp"]])
	quit()


static func _order_all(sim: RDSim, lane: String) -> void:
	for h in sim.combat.heroes[0]:
		sim.submit({"type": "order_hero", "team": 0, "hero": h, "assignment": lane})


static func run(strat: String, params: Dictionary) -> Dictionary:
	var sc := ChallengeScenario.build(params)
	var sim: RDSim = sc["sim"]
	var u: Dictionary = sc["uids"]
	var gap := float(params.get("gap", 0.0))
	var trap_fired := false
	var top_uid := int(sc["targets"]["top"])
	# first action at clock 0 (the battlefield starts when the player acts)
	match strat:
		"brute_mid":
			_order_all(sim, "mid")
		"plan_a":
			sim.submit({"type": "play_card", "team": 0, "uid": int(u["backrow_breaker"]), "target": {"slot": int(sc["trap_slot"])}})
		"top_no_combo", "plan_b":
			_order_all(sim, "top")
		"combo_only":
			sim.submit({"type": "play_card", "team": 0, "uid": int(u["mark_for_siege"]), "target": {"unit": top_uid}})
	ChallengeScenario.start_clock(sc)
	var t0: float = sc["start_time"]
	var step2_done := false
	var struck := false
	var marked_at := -1.0
	var guard := 0
	while ChallengeScenario.status(sc) == "" and guard < 8000:
		var t := sim.game_time - t0
		if not step2_done and t >= gap and not sim.cards.chain_active():
			step2_done = true
			if strat == "plan_a":
				_order_all(sim, "mid")
			elif strat == "plan_b":
				sim.submit({"type": "play_card", "team": 0, "uid": int(u["mark_for_siege"]), "target": {"unit": top_uid}})
		if (strat == "plan_b" or strat == "combo_only") and not struck and not sim.cards.chain_active():
			var tw := sim.unit(top_uid)
			if tw.marked_until > sim.game_time:
				if marked_at < 0.0:
					marked_at = sim.game_time
				if sim.game_time - marked_at >= gap:
					struck = sim.submit({"type": "play_card", "team": 0, "uid": int(u["siege_strike"]), "target": {"unit": top_uid}})["ok"]
		for e in sim.events:
			if e["type"] == "trap_triggered" and int(e["team"]) == 1 and e["cause"] == "hero":
				trap_fired = true
		sim.events = []
		sim.step()
		guard += 1
	return {"status": ChallengeScenario.status(sc), "t": sim.game_time - t0, "trap": trap_fired,
		"mid_hp": int(sim.unit(int(sc["targets"]["mid"])).hp), "top_hp": int(sim.unit(top_uid).hp)}
