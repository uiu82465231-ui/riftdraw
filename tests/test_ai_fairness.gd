extends RDTestBase
## Fog fairness of the AI view, determinism + command-log replay, AI vs AI smoke run.


func test_view_hides_hidden_information() -> void:
	var sim := make_sim()
	sim.debug_set_trap(1, "false_crossing", 2, sim.game_time, sim.round_num)
	var v := RDView.build(sim, 0)
	var pin: Dictionary = v["enemy"]["backrow"][0]
	check(pin["occupied"], "pin is public")
	eq(pin["bridge"], 2, "pin -> bridge mapping is public")
	eq(pin["card_id"], "", "face-down trap identity hidden")
	check(not v["enemy"].has("hand"), "enemy hand contents not exposed")
	eq(v["enemy"]["hand_count"], sim.players[1].hand.size(), "enemy hand COUNT is public")
	sim.cards.reveal_trap(1, 0)
	v = RDView.build(sim, 0)
	eq(v["enemy"]["backrow"][0]["card_id"], "false_crossing", "revealed trap identity visible")


func test_trap_odds_from_public_info() -> void:
	var sim := make_sim()
	var ai := RDAI.new(0, "counter", sim.data, 1)
	var v := RDView.build(sim, 0)
	var odds := ai.trap_odds(v)
	near(odds["false_crossing"], 0.5, 0.001, "3 FC vs 3 SD unseen -> 50%")
	sim.players[1].discard.append("snare_decoy")
	sim.players[1].discard.append("snare_decoy")
	v = RDView.build(sim, 0)
	odds = ai.trap_odds(v)
	near(odds["false_crossing"], 0.75, 0.001, "2 Snares seen -> 3/(3+1)")


func _ai_sim(seed_value: int) -> RDSim:
	var sim := RDSim.new(RDData.load_default(), {"seed": seed_value})
	sim.controllers[0] = RDAI.new(0, "trapper", sim.data, seed_value)
	sim.controllers[1] = RDAI.new(1, "rusher", sim.data, seed_value + 1)
	return sim


func test_determinism_and_replay() -> void:
	var a := _ai_sim(99)
	var b := _ai_sim(99)
	for i in 2400:   # 2 real minutes of ticks
		a.step()
		b.step()
	eq(a.state_hash(), b.state_hash(), "same seed + same AI -> identical state")
	check(a.command_log.size() > 5, "AI issued commands (%d)" % a.command_log.size())
	# Replay: no controllers, just the logged commands at their ticks.
	var r := RDSim.new(RDData.load_default(), {"seed": 99})
	var log: Array = a.command_log
	var li := 0
	while li < log.size() and int(log[li]["tick"]) == 0:
		r.submit(log[li]["cmd"])
		li += 1
	for i in 2400:
		r.step()
		while li < log.size() and int(log[li]["tick"]) == r.tick:
			r.submit(log[li]["cmd"])
			li += 1
	eq(r.state_hash(), a.state_hash(), "command-log replay reproduces the match")


func test_post_match_reveal_and_ai_knowledge_log() -> void:
	var sim := _ai_sim(21)
	for i in 6000:
		sim.step()
		if sim.phase == "over":
			break
	if sim.phase != "over":
		sim.end_match(0, "base_destroyed")
	var ai: RDAI = sim.controllers[1]
	check(not ai.decision_log.is_empty(), "AI recorded key decisions (%d)" % ai.decision_log.size())
	for e in ai.decision_log:
		check(e.has("time") and e.has("knew") and e.has("chose"), "log entry has time/knew/chose")
		var knew := String(e["knew"])
		if knew.find("face-down") >= 0:
			check(knew.find("False Crossing") < 0 and knew.find("Snare Decoy") < 0,
				"face-down pin entries never name the hidden card: " + knew)
	var report := PostMatch.build(sim, 0)
	check(report.find(PostMatch.reason_text(sim)) >= 0, "report states the win reason")
	check(report.find("MATCH STATS") >= 0, "report has match stats")
	check(report.find("WHAT THE FAIR AI KNEW") >= 0, "report has the AI knowledge section")
	check(report.find("REVEALED AT MATCH END") >= 0, "report reveals hidden cards at the end")


func test_ai_vs_ai_progresses() -> void:
	var sim := _ai_sim(5)
	for i in 6000:   # 5 real minutes
		sim.step()
		if sim.phase == "over":
			break
	check(sim.game_time > 120.0, "game time advanced (%.0fs)" % sim.game_time)
	check(sim.telemetry.chains_opened > 0, "chains happened (%d)" % sim.telemetry.chains_opened)
	var lv := 0
	for uid in sim.combat.heroes[0]:
		lv = maxi(lv, sim.unit_by_id[uid].level)
	check(lv >= 3, "heroes leveled up (max Lv %d)" % lv)
