extends RDTestBase
## Phase 3: Siege Strike preview == real damage, Deck Out pressure for both sides, Challenge outcomes.


func _strike(sim: RDSim, s: RDUnit) -> float:
	sim.debug_clear_hand(1)
	sim.players[0].hero_cmd_ready["knight"] = 0.0
	var uid := sim.debug_give_card(0, "siege_strike")
	var hp0 := s.hp
	var r := play(sim, 0, uid, {"unit": s.uid})
	check(r["ok"], "Siege Strike played: " + r["reason"])
	steps(sim, 40)
	return hp0 - s.hp


func test_strike_preview_matches_real_damage() -> void:
	var sim := make_sim()
	var tw := sim.combat.tower(1, "mid")
	var pv := sim.cards.structure_preview(0, tw)
	near(pv["strike_damage"], 320.0, 0.01, "unmarked preview = 320")
	near(_strike(sim, tw), float(pv["strike_damage"]), 0.01, "unmarked: preview == real damage")
	tw.marked_until = sim.game_time + 10.0
	pv = sim.cards.structure_preview(0, tw)
	check(pv["marked"] and absf(float(pv["mark_left"]) - 10.0) < 0.01, "mark timer exposed (%.2f)" % float(pv["mark_left"]))
	near(pv["strike_damage"], 720.0, 0.01, "marked preview = 720")
	near(_strike(sim, tw), float(pv["strike_damage"]), 0.01, "marked: preview == real damage")


func test_strike_preview_includes_boss_buff() -> void:
	var sim := make_sim()
	var tw := sim.combat.tower(1, "top")
	sim.players[0].boss_buff_until = sim.game_time + 30.0
	tw.marked_until = sim.game_time + 10.0
	var pv := sim.cards.structure_preview(0, tw)
	near(pv["strike_damage"], 720.0 * float(sim.data.waves["boss"]["buff"]["attack_damage_mult"]), 0.01, "boss buff multiplies the strike")
	near(_strike(sim, tw), float(pv["strike_damage"]), 0.01, "buffed: preview == real damage")


func test_protected_base_preview_is_zero_and_kill_flag() -> void:
	var sim := make_sim()
	var b := sim.combat.base(1)
	var pv := sim.cards.structure_preview(0, b)
	check(pv["protected"], "base protected while all towers stand")
	near(pv["strike_damage"], 0.0, 0.001, "protected base: no damage shown")
	var tw := sim.combat.tower(1, "bot")
	tw.hp = 300.0
	pv = sim.cards.structure_preview(0, tw)
	check(pv["kills"] and pv["hp_after_strike"] == 0.0, "kill flag when the strike finishes the tower")


func test_mark_may_expire_warning() -> void:
	var sim := make_sim()
	var tw := sim.combat.tower(1, "mid")
	tw.marked_until = sim.game_time + 0.6
	check(sim.cards.structure_preview(0, tw)["mark_may_expire"], "0.6s left < Tactical Slow window (1s of game time) -> warn")
	tw.marked_until = sim.game_time + 8.0
	check(not sim.cards.structure_preview(0, tw)["mark_may_expire"], "8s left -> no warning")


func test_draw_risk_and_deck_pressure_both_sides() -> void:
	var sim := make_sim()
	var r := sim.cards.draw_risk(0)
	check(not r["next_play_loses"], "fresh match: no risk")
	sim.players[0].deck.clear()
	sim.players[0].progress = 1
	r = sim.cards.draw_risk(0)
	check(r["next_play_loses"] and r["loses_next_round"], "deck 0 + 1/2 -> next play loses")
	var lines: Array = UIKit.deck_pressure(sim, 0)
	check(String(lines[0][0]).find("YOUR DECK IS EMPTY") >= 0, "own empty deck called out")
	check(String(lines[1][0]).find("DEFEAT") >= 0, "next-play defeat called out")
	var sim2 := make_sim()
	sim2.players[1].deck.clear()
	sim2.players[1].progress = 1
	lines = UIKit.deck_pressure(sim2, 0)
	check(String(lines[0][0]).find("RED DECK EMPTY") >= 0 and String(lines[0][0]).find("loses at the next Round draw") >= 0, "enemy empty deck called out: %s" % lines[0][0])
	check(String(lines[1][0]).find("one more card") >= 0, "enemy at 1/2 -> any play loses")
	eq(UIKit.deck_pressure_short(sim2, 0)[0], "RED loses at next draw", "short line next to the counter")
	sim2.players[0].deck.clear()
	check(String(UIKit.deck_pressure(sim2, 0)[0][0]).find("BOTH DECKS EMPTY") >= 0, "both empty -> HP tiebreak explained")
	var sim3 := make_sim()
	sim3.players[0].deck = ["brace"]
	sim3.players[0].progress = 1
	check(sim3.cards.draw_risk(0)["next_play_empties"], "deck 1 + 1/2 -> next play takes the last card")


func _challenge(strat: String) -> Dictionary:
	var tool: GDScript = load("res://tools/challenge_tune.gd")
	return tool.run(strat, {})


func test_challenge_intended_plans_win_and_shortcuts_fail() -> void:
	var a := _challenge("plan_a")
	var b := _challenge("plan_b")
	eq(a["status"], "win", "Plan A (Breaker, then push Mid) wins (%.1fs)" % float(a["t"]))
	check(not a["trap"], "Plan A never triggers the hidden card")
	eq(b["status"], "win", "Plan B (Top + Mark + Siege Strike) wins (%.1fs)" % float(b["t"]))
	check(float(a["t"]) <= ChallengeScenario.TIME_LIMIT - 15.0 and float(b["t"]) <= ChallengeScenario.TIME_LIMIT - 15.0, "both plans leave >= 15s spare")
	eq(_challenge("top_no_combo")["status"], "timeout", "going Top without the siege combo is too slow")
	eq(_challenge("combo_only")["status"], "timeout", "the combo alone (no squad) is not enough")
	var brute := _challenge("brute_mid")
	check(brute["trap"], "crossing Mid blind triggers the hidden card (graded as risky)")


func test_challenge_clock_waits_for_first_order() -> void:
	var sc := ChallengeScenario.build()
	var sim: RDSim = sc["sim"]
	near(ChallengeScenario.time_left(sc), ChallengeScenario.TIME_LIMIT, 0.001, "full time before the first order")
	steps(sim, 1400)   # 70s of simulation without any order
	eq(ChallengeScenario.status(sc), "", "no timeout while planning")
	ChallengeScenario.start_clock(sc)
	near(ChallengeScenario.time_left(sc), ChallengeScenario.TIME_LIMIT, 0.001, "clock starts at the first order")
	eq(RDView.public_backrow(sim, 0, 1)[int(sc["trap_slot"])]["card_id"], "", "the guarding card stays hidden")
	eq(ChallengeScenario.plan_used(sc, false, true, false), "A", "plan A detection")
	eq(ChallengeScenario.plan_used(sc, false, false, true), "B", "plan B detection")
	eq(ChallengeScenario.plan_used(sc, true, false, false), "brute", "blind crossing detection")
