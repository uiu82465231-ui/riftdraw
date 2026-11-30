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


# ------------------------------------------------------------------ deck presets

func _composition(sim: RDSim, team: int) -> Dictionary:
	var counts := {}
	var pl: RDPlayer = sim.players[team]
	for cid in pl.deck:
		counts[cid] = int(counts.get(cid, 0)) + 1
	for c in pl.hand:
		counts[c["id"]] = int(counts.get(c["id"], 0)) + 1
	return counts


func _nonzero(d: Dictionary) -> Dictionary:
	var out := {}
	for k in d:
		if int(d[k]) > 0:
			out[k] = int(d[k])
	return out


func test_presets_are_valid_24_card_decks() -> void:
	var data := RDData.load_default()
	eq(data.selectable_decks(), ["siege", "crossing"], "two selectable presets")
	for did in ["legacy", "siege", "crossing"]:
		eq(data.validate_deck(did), [], "%s passes validation" % did)
		eq(data.deck_list(did).size(), 24, "%s has 24 cards" % did)
	eq(data.deck_list("legacy"), data.starter_deck(), "legacy == the pre-preset starter list (same order -> same shuffle)")
	for did in ["siege", "crossing"]:
		var c := data.deck_counts(did)
		check(int(c["mark_for_siege"]) + int(c["siege_strike"]) > 0, "%s can attack towers" % did)
		check(int(c["brace"]) + int(c["phase_step"]) + int(c["anchor_sigil"]) > 0, "%s has basic responses" % did)
	check(int(data.deck_counts("siege")["siege_strike"]) > int(data.deck_counts("crossing")["siege_strike"]), "Siege leans on Siege Strike")
	check(int(data.deck_counts("crossing")["false_crossing"]) > int(data.deck_counts("siege")["false_crossing"]), "Crossing Control leans on traps")
	eq(data.resolve_deck_id("nope"), "legacy", "unknown id falls back to legacy")


func test_chosen_deck_is_really_used() -> void:
	var sim := RDSim.new(RDData.load_default(), {"seed": 11, "decks": ["siege", "crossing"]})
	eq(sim.deck_ids, ["siege", "crossing"], "deck ids stored")
	eq(_composition(sim, 0), _nonzero(sim.data.deck_counts("siege")), "Blue hand + deck = Siege preset")
	eq(_composition(sim, 1), _nonzero(sim.data.deck_counts("crossing")), "Red hand + deck = Crossing Control preset")
	eq(sim.telemetry.summary(sim)["decks"], ["siege", "crossing"], "telemetry records the decks")
	var old := RDSim.new(RDData.load_default(), {"seed": 11})
	eq(old.deck_ids, ["legacy", "legacy"], "setup without decks -> legacy")


func test_ai_view_uses_opponent_preset_counts_only() -> void:
	var sim := RDSim.new(RDData.load_default(), {"seed": 3, "decks": ["crossing", "siege"]})
	sim.quick_deploy()
	var v := RDView.build(sim, 1)   # Red AI's view
	eq(v["enemy"]["deck_id"], "crossing", "AI sees Blue's public preset id")
	eq(v["deck_list"], sim.data.deck_counts("crossing"), "AI odds use Blue's real preset counts")
	eq(v["my_deck_id"], "siege", "own preset for reference")
	check(not v["enemy"].has("hand") and not v["enemy"].has("deck"), "no enemy hand / deck order in the view")
	var ai := RDAI.new(1, "counter", sim.data, 1)
	var odds := ai.trap_odds(v)
	near(odds["false_crossing"], 0.5, 0.001, "Crossing Control 4 FC / 4 Snare -> 50%")
	var v2 := RDView.build(RDSim.new(RDData.load_default(), {"seed": 3, "decks": ["siege", "siege"]}), 1)
	near(ai.trap_odds(v2)["false_crossing"], 2.0 / 3.0, 0.001, "Siege 2 FC / 1 Snare -> 67%")


func _ai_match(setup: Dictionary) -> RDSim:
	var sim := RDSim.new(RDData.load_default(), setup.duplicate(true))
	sim.controllers[0] = RDAI.new(0, "trapper", sim.data, 5)
	sim.controllers[1] = RDAI.new(1, "rusher", sim.data, 6)
	for i in 1600:
		sim.step()
	return sim


func test_replay_new_deck_and_legacy_setups() -> void:
	var a := _ai_match({"seed": 21, "decks": ["siege", "crossing"]})
	var r := RDSim.replay(a.match_setup(), a.command_log, 1600)
	eq(r.state_hash(), a.state_hash(), "seed + setup (decks) + commands replays a preset match")
	eq(r.deck_ids, ["siege", "crossing"], "replay rebuilt the same decks")
	var b := _ai_match({"seed": 21})
	var old_setup := {"seed": 21}   # a pre-preset replay has no decks key
	var rb := RDSim.replay(old_setup, b.command_log, 1600)
	eq(rb.state_hash(), b.state_hash(), "old replay without decks still replays (legacy deck)")
	check(a.state_hash() != b.state_hash(), "different decks -> different match")


# ------------------------------------------------------------------ end-of-match states (harness)

func test_base_kill_ends_with_winner_and_reason() -> void:
	var sim := make_sim({"decks": ["siege", "crossing"]})
	var tw := sim.combat.tower(1, "mid")
	sim.combat.apply_damage(tw, tw.hp + 10000.0, 0, -1, 0.0, true)
	check(not tw.alive and sim.combat.base_vulnerable(1), "Red Mid tower down -> Red base exposed")
	var bs := sim.combat.base(1)
	sim.combat.apply_damage(bs, bs.hp + 10000.0, 0, -1, 0.0, true)
	eq(sim.phase, "over", "match over")
	eq([sim.winner, sim.end_reason], [0, "base_destroyed"], "Blue wins by base kill")
	check(PostMatch.reason_text(sim).find("Red's Inner Base was destroyed") >= 0, "reason names the base: %s" % PostMatch.reason_text(sim))
	eq(PostMatch.headline(sim, 0), "VICTORY", "headline for Blue")


func test_single_deck_out_loses() -> void:
	var sim := make_sim()
	sim.players[1].deck.clear()
	sim.debug_advance(sim.round_time_left() + 0.2)
	eq([sim.winner, sim.end_reason], [0, "deck_out"], "Red draws from an empty deck at the Round draw -> Blue wins")
	eq(PostMatch.headline(sim, 0), "VICTORY", "")


func test_both_decks_out_draw_or_tiebreak() -> void:
	var sim := make_sim()
	sim.players[0].deck.clear()
	sim.players[1].deck.clear()
	sim.debug_advance(sim.round_time_left() + 0.2)
	eq([sim.winner, sim.end_reason], [2, "deck_out_both"], "equal Tower + Base HP -> real draw")
	eq(PostMatch.headline(sim, 0), "DRAW", "headline DRAW")
	check(PostMatch.reason_text(sim).find("equal") >= 0, "reason explains the tie: %s" % PostMatch.reason_text(sim))
	var s2 := make_sim()
	var tw := s2.combat.tower(1, "top")
	s2.combat.apply_damage(tw, 300.0, 0, -1, 0.0, true)
	s2.players[0].deck.clear()
	s2.players[1].deck.clear()
	s2.debug_advance(s2.round_time_left() + 0.2)
	eq([s2.winner, s2.end_reason], [0, "deck_out_both_tiebreak"], "Blue has more Tower + Base HP -> Blue wins the tiebreak")
	var rt := PostMatch.reason_text(s2)
	check(rt.find("Blue wins on Tower + Base HP") >= 0 and rt.find("Blue %d vs Red %d" % [int(round(s2.combat.structure_hp_total(0))), int(round(s2.combat.structure_hp_total(1)))]) >= 0, "tiebreak reason shows both HP totals: %s" % rt)
	eq(PostMatch.headline(s2, 1), "DEFEAT", "Red sees DEFEAT")
