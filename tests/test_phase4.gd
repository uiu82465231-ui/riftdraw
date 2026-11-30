extends RDTestBase
## Phase 4: trap clocks + event facts used by UI text, deck presets (counts, ids, AI view, replay),
## end-of-match states.

const MID := 2


func test_trap_clocks_live_vs_counter_from_balance() -> void:
	var sim := make_sim({}, {"trap_natural_trigger_delay": 3.0, "trap_arm_min_seconds": 7.0})
	var slot := sim.debug_set_trap(0, "false_crossing", MID, sim.game_time, sim.round_num)
	var e: Dictionary = RDView.public_backrow(sim, 1, 0)[slot]
	check(not e["live"] and absf(float(e["live_in"]) - 3.0) < 0.01, "live in 3s (from balance, not hard-coded)")
	check(not e["armed"] and float(e["counter_in"]) >= sim.round_time_left() - 0.01, "counter waits for the next Round in the same Round")
	var lines: Array = UIKit.backrow_detail_lines(sim, e)
	check(String(lines[0]).find("3s after Set") >= 0, "steps line uses the sim value: %s" % lines[0])
	check(String(lines[1]).find("7s after Set") >= 0, "breaker line uses the sim value: %s" % lines[1])
	sim.debug_advance(3.1)
	e = RDView.public_backrow(sim, 1, 0)[slot]
	check(e["live"] and not e["armed"], "LIVE before COUNTER READY")
	check(UIKit.backrow_status(sim, e).begins_with("LIVE - counter in"), "status names both clocks: %s" % UIKit.backrow_status(sim, e))
	sim.debug_advance(sim.round_time_left() + 0.2)
	sim.debug_advance(7.1)
	e = RDView.public_backrow(sim, 1, 0)[slot]
	check(e["armed"] and UIKit.backrow_status(sim, e) == "LIVE - COUNTER READY", "counter ready next Round + 7s")
	eq(e["card_id"], "", "enemy view still hides the card")
	var own: Dictionary = RDView.public_backrow(sim, 0, 0)[slot]
	check(String(UIKit.backrow_detail_lines(sim, own)[1]).find("only if an enemy hero") >= 0, "owner sees the card-specific Breaker note")


func test_draw_and_link_events_carry_facts() -> void:
	var sim := make_sim()
	sim.events = []
	var before: int = sim.players[0].deck.size()
	sim.cards.draw(0, "bonus")
	var ev: Dictionary = {}
	for e in sim.events:
		if e["type"] == "draw":
			ev = e
	eq(int(ev.get("deck_before", -1)), before, "draw event: deck before")
	eq(int(ev.get("deck_after", -1)), before - 1, "draw event: deck after")
	sim.debug_clear_hand(0)
	sim.debug_clear_hand(1)
	var kn := sim.combat.hero_unit(0, "knight")
	var br := sim.debug_give_card(0, "brace")
	sim.events = []
	play(sim, 0, br, {"hero": kn.uid})
	var amount := -1.0
	for e in sim.events:
		if e["type"] == "link_resolved" and e["card"] == "brace":
			amount = float(e["amount"])
	near(amount, float(sim.data.cards["brace"]["shield"]) + float(sim.data.cards["brace"]["shield_per_level"]) * kn.level, 0.01, "brace link carries its real shield amount")
