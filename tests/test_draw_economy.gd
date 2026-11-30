extends RDTestBase
## 45s Round Draw, Hand Limit 7, Play 2 -> Draw 1 (post-chain), Dead Hero Relief, Deck Out, 8s Hero Command CD, anti-tell.


func test_starting_state() -> void:
	var sim := make_sim()
	for t in 2:
		eq(sim.players[t].hand.size(), 4, "starting hand 4")
		eq(sim.players[t].deck.size(), 20, "24-card deck minus 4")


func test_round_draw_every_45s() -> void:
	var sim := make_sim()
	sim.debug_advance(44.9)
	eq(sim.players[0].hand.size(), 4, "no draw before 45s")
	sim.debug_advance(0.2)
	eq(sim.round_num, 2, "round 2 begins at 45s")
	for t in 2:
		eq(sim.players[t].hand.size(), 5, "both players drew 1")
		eq(sim.players[t].deck.size(), 19, "deck down by 1")


func test_hand_limit_seven_discards_overflow() -> void:
	var sim := make_sim()
	for i in 3:
		sim.debug_give_card(0, "brace")
	eq(sim.players[0].hand.size(), 7, "hand at 7")
	var deck0: int = sim.players[0].deck.size()
	var disc0: int = sim.players[0].discard.size()
	sim.cards.draw(0, "test")
	eq(sim.players[0].hand.size(), 7, "hand stays at 7")
	eq(sim.players[0].discard.size(), disc0 + 1, "8th card discarded immediately")
	eq(sim.players[0].deck.size(), deck0 - 1, "deck still consumed")


func test_play_two_draw_one_immediate() -> void:
	var sim := make_sim()
	sim.debug_clear_hand(0)
	var a := sim.debug_give_card(0, "false_crossing")
	var b := sim.debug_give_card(0, "snare_decoy")
	var deck0: int = sim.players[0].deck.size()
	check(play(sim, 0, a, {"bridge": 0})["ok"], "set trap 1")
	eq(sim.players[0].progress, 1, "progress 1/2")
	check(play(sim, 0, b, {"bridge": 2})["ok"], "set trap 2")
	eq(sim.players[0].progress, 0, "progress wrapped to 0")
	eq(sim.players[0].hand.size(), 1, "drew 1 bonus card")
	eq(sim.players[0].deck.size(), deck0 - 1, "deck -1")


func test_bonus_draw_waits_for_chain_end() -> void:
	var sim := make_sim()
	sim.debug_clear_hand(0)
	sim.debug_clear_hand(1)
	var tr := sim.debug_give_card(0, "false_crossing")
	play(sim, 0, tr, {"bridge": 0})
	eq(sim.players[0].progress, 1, "progress 1 after set")
	var arc := sim.debug_place_hero(1, "archer", "mid", sim.map.length("mid") * 0.5)
	var rb := sim.debug_give_card(0, "rift_burst")
	var ps := sim.debug_give_card(1, "phase_step")
	play(sim, 0, rb, {"pos": arc.pos})
	check(sim.cards.chain_active(), "chain open")
	eq(sim.players[0].progress, 2, "progress reached 2 inside the chain")
	eq(sim.players[0].hand.size(), 0, "no draw while the chain is open")
	sim.submit({"type": "pass", "team": 1})
	check(not sim.cards.chain_active(), "chain resolved")
	eq(sim.players[0].hand.size(), 1, "bonus draw right after the chain")
	eq(sim.players[0].progress, 0, "progress reduced by 2")
	check(ps > 0, "unused")


func test_set_trap_counts_once() -> void:
	var sim := make_sim()
	sim.debug_clear_hand(0)
	sim.debug_clear_hand(1)
	var tr := sim.debug_give_card(0, "false_crossing")
	play(sim, 0, tr, {"bridge": 2})
	eq(sim.players[0].progress, 1, "set counts +1")
	sim.debug_advance(3.0)
	sim.debug_place_hero(1, "knight", "mid", sim.map.length("mid") * 0.5)
	sim.cards.update_traps()
	check(sim.telemetry.traps_triggered == 1, "trap triggered by enemy hero")
	steps(sim, 2)
	eq(sim.players[0].progress, 1, "trigger does NOT add progress")


func test_dead_hero_relief_once_per_round() -> void:
	var sim := make_sim()
	sim.debug_clear_hand(0)
	var c1 := sim.debug_give_card(0, "rift_burst")
	var c2 := sim.debug_give_card(0, "rift_burst")
	var k := sim.debug_give_card(0, "siege_strike")
	var r := sim.submit({"type": "relief_discard", "team": 0, "uid": c1})
	check(not r["ok"], "cannot relief-discard while Vesper is alive")
	sim.debug_kill_hero(0, "vesper")
	r = sim.submit({"type": "relief_discard", "team": 0, "uid": c1})
	check(r["ok"], "relief discard of dead Vesper's card: " + r["reason"])
	eq(sim.players[0].progress, 1, "relief counts +1")
	r = sim.submit({"type": "relief_discard", "team": 0, "uid": c2})
	check(not r["ok"], "only once per Round")
	r = sim.submit({"type": "relief_discard", "team": 0, "uid": k})
	check(not r["ok"], "Knight alive -> his card can't be relieved")
	sim.debug_advance(45.1)
	var uv := sim.combat.hero_unit(0, "vesper")
	if uv.alive:
		sim.debug_kill_hero(0, "vesper")
	r = sim.submit({"type": "relief_discard", "team": 0, "uid": c2})
	check(r["ok"], "available again next Round: " + r["reason"])


func test_deck_out_on_round_draw() -> void:
	var sim := make_sim()
	sim.players[0].deck.clear()
	sim.debug_advance(46.0)
	eq(sim.phase, "over", "match over")
	eq(sim.winner, 1, "Blue decked out -> Red wins")
	eq(sim.end_reason, "deck_out", "reason deck_out")


func test_deck_out_on_bonus_draw() -> void:
	var sim := make_sim()
	sim.debug_clear_hand(0)
	sim.players[0].deck.clear()
	var a := sim.debug_give_card(0, "false_crossing")
	var b := sim.debug_give_card(0, "snare_decoy")
	play(sim, 0, a, {"bridge": 0})
	eq(sim.phase, "battle", "still alive at 1/2")
	play(sim, 0, b, {"bridge": 1})
	eq(sim.phase, "over", "bonus draw from empty deck ends the match")
	eq(sim.winner, 1, "Red wins")


func test_simultaneous_deck_out_tiebreak() -> void:
	var sim := make_sim()
	sim.players[0].deck.clear()
	sim.players[1].deck.clear()
	sim.combat.tower(1, "top").hp -= 500.0
	sim.debug_advance(46.0)
	eq(sim.phase, "over", "both decked out")
	eq(sim.winner, 0, "tiebreak on structure HP -> Blue")


func test_hero_command_cooldown_8s() -> void:
	var sim := make_sim()
	sim.debug_clear_hand(0)
	sim.debug_clear_hand(1)
	var a := sim.debug_give_card(0, "rift_burst")
	var b := sim.debug_give_card(0, "rift_burst")
	check(play(sim, 0, a, {"pos": Vector2(800, 500)})["ok"], "first Rift Burst")
	check(not sim.cards.chain_active(), "resolved (Red has no cards)")
	var r := play(sim, 0, b, {"pos": Vector2(800, 500)})
	check(not r["ok"], "second Hero Command to Vesper within 8s rejected")
	sim.debug_advance(8.05)
	r = play(sim, 0, b, {"pos": Vector2(800, 500)})
	check(r["ok"], "allowed after 8s: " + r["reason"])
	var b1 := sim.debug_give_card(0, "brace")
	var b2 := sim.debug_give_card(0, "brace")
	var kn := sim.combat.hero_unit(0, "knight")
	check(play(sim, 0, b1, {"hero": kn.uid})["ok"], "Response 1")
	check(play(sim, 0, b2, {"hero": kn.uid})["ok"], "Response 2 right away (exempt from cooldown)")


func test_anti_tell_delay() -> void:
	var sim := make_sim()
	sim.debug_clear_hand(0)
	sim.debug_clear_hand(1)
	sim.debug_give_card(1, "siege_strike")   # a card, but not a legal response
	var a := sim.debug_give_card(0, "rift_burst")
	play(sim, 0, a, {"pos": Vector2(800, 500)})
	check(sim.cards.chain_active(), "chain waits even though Red has no legal response")
	steps(sim, 29)   # 1.45 s
	check(sim.cards.chain_active(), "not auto-passed before 1.5s")
	steps(sim, 2)
	check(not sim.cards.chain_active(), "auto-passed at 1.5s")
	eq(sim.telemetry.window_timeouts, 0, "anti-tell auto-pass is not a timeout")
	# empty hand + empty backrow -> instant
	sim.debug_clear_hand(1)
	sim.debug_advance(8.1)
	var b := sim.debug_give_card(0, "rift_burst")
	play(sim, 0, b, {"pos": Vector2(800, 500)})
	check(not sim.cards.chain_active(), "no cards at all -> immediate pass")
