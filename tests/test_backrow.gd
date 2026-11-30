extends RDTestBase
## Backrow Breaker vs Armed / Unarmed False Crossing and Snare Decoy, counter-activation rules, Destroy != Negate.

const MID := 2   # bridge index of the Mid Bridge


func _sim() -> RDSim:
	var sim := make_sim()
	sim.debug_clear_hand(0)
	sim.debug_clear_hand(1)
	return sim


func _blue_on_mid_bridge(sim: RDSim) -> RDUnit:
	return sim.debug_place_hero(0, "knight", "mid", sim.map.length("mid") * 0.5)


func test_breaker_vs_unarmed_false_crossing() -> void:
	var sim := _sim()
	var kn := _blue_on_mid_bridge(sim)
	var slot := sim.debug_set_trap(1, "false_crossing", MID, sim.game_time, sim.round_num)   # just set -> unarmed
	var bb := sim.debug_give_card(0, "backrow_breaker")
	var r := play(sim, 0, bb, {"slot": slot})
	check(r["ok"], "breaker played: " + r["reason"])
	check(sim.cards.chain_active(), "Red holds a face-down card -> anti-tell delay, no instant pass")
	steps(sim, 31)
	check(not sim.cards.chain_active(), "resolved after the 1.5s anti-tell auto-pass")
	check(sim.players[1].backrow[slot] == null, "trap destroyed")
	eq(sim.telemetry.traps_destroyed_untriggered, 1, "destroyed before triggering")
	eq(sim.telemetry.traps_triggered, 0, "unarmed trap did not counter-activate")
	check(kn.root_until <= sim.game_time, "knight not rooted")


func test_breaker_vs_armed_false_crossing_with_hero_on_bridge() -> void:
	var sim := _sim()
	var kn := _blue_on_mid_bridge(sim)
	var slot := sim.debug_set_trap(1, "false_crossing", MID, sim.game_time - 20.0, sim.round_num - 1)   # armed
	var bb := sim.debug_give_card(0, "backrow_breaker")
	play(sim, 0, bb, {"slot": slot})
	check(not sim.cards.chain_active(), "resolved")
	eq(sim.telemetry.traps_triggered, 1, "armed + condition true + open slot -> counter-activated")
	eq(sim.cards.last_resolution_order, [2, 1], "trap (L2) resolves before Breaker (L1)")
	check(kn.root_until > sim.game_time, "knight rooted by the trap")
	check(sim.cards.resolution_log[1].find("fizzles") >= 0, "Breaker fizzles - trap already left the field")
	eq(sim.telemetry.traps_destroyed_untriggered, 0, "not counted as destroyed-before-trigger")


func test_breaker_vs_armed_false_crossing_condition_false() -> void:
	var sim := _sim()
	var slot := sim.debug_set_trap(1, "false_crossing", MID, sim.game_time - 20.0, sim.round_num - 1)
	var bb := sim.debug_give_card(0, "backrow_breaker")
	play(sim, 0, bb, {"slot": slot})
	steps(sim, 31)
	eq(sim.telemetry.traps_triggered, 0, "no enemy hero on the bridge -> no counter-activation")
	eq(sim.telemetry.traps_destroyed_untriggered, 1, "destroyed without triggering")


func test_armed_snare_decoy_reacts_to_removal() -> void:
	var sim := _sim()
	var slot := sim.debug_set_trap(1, "snare_decoy", MID, sim.game_time - 20.0, sim.round_num - 1)
	var bb := sim.debug_give_card(0, "backrow_breaker")
	play(sim, 0, bb, {"slot": slot})
	eq(sim.telemetry.traps_triggered, 1, "reactive bait triggers when targeted (no hero needed)")
	eq(sim.telemetry.traps_destroyed_untriggered, 0, "bait was not destroyed un-triggered")
	check(sim.players[1].backrow[slot] == null, "slot cleared after resolution")
	check(sim.cards.resolution_log[1].find("fizzles") >= 0, "Breaker fizzles")


func test_unarmed_snare_decoy_is_destroyed() -> void:
	var sim := _sim()
	sim.debug_advance(46.0)   # round 2, but trap set now -> not armed (needs next round AND 10s)
	var slot := sim.debug_set_trap(1, "snare_decoy", MID, sim.game_time - 30.0, sim.round_num)
	var bb := sim.debug_give_card(0, "backrow_breaker")
	play(sim, 0, bb, {"slot": slot})
	steps(sim, 31)
	eq(sim.telemetry.traps_triggered, 0, "same-round snare is not armed")
	eq(sim.telemetry.traps_destroyed_untriggered, 1, "destroyed")


func test_arming_needs_ten_seconds_too() -> void:
	var sim := _sim()
	var slot := sim.debug_set_trap(1, "snare_decoy", MID, sim.game_time - 5.0, sim.round_num - 1)
	var bb := sim.debug_give_card(0, "backrow_breaker")
	play(sim, 0, bb, {"slot": slot})
	eq(sim.telemetry.traps_triggered, 0, "next round but < 10s -> not armed")


func test_counter_activation_needs_open_chain_slot() -> void:
	var sim := _sim()
	var slot := sim.debug_set_trap(1, "snare_decoy", MID, sim.game_time - 20.0, sim.round_num - 1)
	var arc := sim.debug_place_hero(1, "archer", "top", 300.0)
	var rb := sim.debug_give_card(0, "rift_burst")
	var br := sim.debug_give_card(1, "brace")
	var bb := sim.debug_give_card(0, "backrow_breaker")
	play(sim, 0, rb, {"pos": arc.pos})          # L1
	play(sim, 1, br, {"hero": arc.uid})         # L2
	var r := play(sim, 0, bb, {"slot": slot})   # L3 = last allowed link (cap 2)
	check(r["ok"], "breaker as L3: " + r["reason"])
	check(not sim.cards.chain_active(), "resolved")
	eq(sim.telemetry.traps_triggered, 0, "no open slot -> armed bait cannot counter-activate")
	eq(sim.telemetry.traps_destroyed_untriggered, 1, "destroyed without triggering")


func test_destroy_does_not_negate_activated_trap() -> void:
	var sim := _sim()
	var kn := _blue_on_mid_bridge(sim)
	var slot := sim.debug_set_trap(1, "false_crossing", MID, sim.game_time - 5.0, sim.round_num)
	var bb := sim.debug_give_card(0, "backrow_breaker")
	sim.cards.update_traps()                    # knight on the bridge -> trap opens chain as Link 1
	check(sim.cards.chain_active(), "trap opened a chain")
	if not sim.cards.chain_active():
		return
	eq(sim.cards.chain[0]["kind"], "trap", "trap is Link 1 (opener)")
	eq(sim.cards.priority, 0, "victim gets the response window")
	var r := play(sim, 0, bb, {"slot": slot})   # L2 targets the activated trap
	check(r["ok"], "breaker responds: " + r["reason"])
	check(not sim.cards.chain_active(), "resolved")
	eq(sim.cards.last_resolution_order, [2, 1], "LIFO")
	check(sim.cards.resolution_log[0].find("still resolves") >= 0, "Breaker destroyed the activated card")
	check(kn.root_until > sim.game_time, "Destroy != Negate: knight still rooted")
	check(sim.players[1].discard.has("false_crossing"), "trap card in discard")
	check(sim.players[1].backrow[slot] == null, "slot empty")


func test_phase_step_escapes_trap_zone() -> void:
	var sim := _sim()
	var kn := _blue_on_mid_bridge(sim)
	sim.debug_set_trap(1, "false_crossing", MID, sim.game_time - 5.0, sim.round_num)
	var ps := sim.debug_give_card(0, "phase_step")
	sim.cards.update_traps()
	play(sim, 0, ps, {"hero": kn.uid})
	check(not sim.cards.chain_active(), "resolved")
	check(kn.root_until <= sim.game_time, "teleported out before the trap resolved -> no root")


func test_one_trap_per_bridge_per_side() -> void:
	var sim := _sim()
	var a := sim.debug_give_card(0, "false_crossing")
	var b := sim.debug_give_card(0, "snare_decoy")
	check(play(sim, 0, a, {"bridge": MID})["ok"], "first trap on mid")
	var r := play(sim, 0, b, {"bridge": MID})
	check(not r["ok"], "second trap on the same bridge rejected")
	var c := sim.debug_give_card(1, "false_crossing")
	check(play(sim, 1, c, {"bridge": MID})["ok"], "the other side may still trap the same bridge")
