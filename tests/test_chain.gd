extends RDTestBase
## LIFO chain: Rift Burst -> Phase Step -> Anchor Sigil (with and without Anchor Sigil), chain cap.


func _setup_burst(sim: RDSim) -> Dictionary:
	sim.debug_clear_hand(0)
	sim.debug_clear_hand(1)
	var L := sim.map.length("mid")
	var arc := sim.debug_place_hero(1, "archer", "mid", L * 0.5)   # standing on the Mid Bridge
	return {"arc": arc, "hp0": arc.hp, "pos0": arc.pos}


func test_lifo_with_anchor_sigil() -> void:
	var sim := make_sim()
	var s := _setup_burst(sim)
	var arc: RDUnit = s["arc"]
	var rb := sim.debug_give_card(0, "rift_burst")
	var ps := sim.debug_give_card(1, "phase_step")
	var an := sim.debug_give_card(0, "anchor_sigil")
	var r := play(sim, 0, rb, {"pos": arc.pos})
	check(r["ok"], "Rift Burst opens the chain: " + r["reason"])
	check(sim.cards.chain_active(), "chain open after Rift Burst")
	eq(sim.cards.priority, 1, "Red gets the response window")
	r = play(sim, 1, ps, {"hero": arc.uid})
	check(r["ok"], "Phase Step responds: " + r["reason"])
	eq(sim.cards.priority, 0, "Blue gets the next window")
	r = play(sim, 0, an, {"hero": arc.uid})
	check(r["ok"], "Anchor Sigil responds: " + r["reason"])
	check(not sim.cards.chain_active(), "chain at cap (1+2) resolves immediately")
	eq(sim.cards.last_resolution_order, [3, 2, 1], "resolves Last -> First")
	check(arc.pos.distance_to(s["pos0"]) < 0.5, "Phase Step negated: archer did not move")
	check(arc.hp < float(s["hp0"]), "Rift Burst hit the anchored archer")
	check(arc.root_until > sim.game_time, "archer is rooted")
	check(sim.cards.resolution_log[1].find("NEGATED") >= 0, "log shows Phase Step negated")
	eq(sim.players[1].progress, 1, "negated Phase Step still counts +1 draw progress")


func test_lifo_without_anchor_sigil() -> void:
	var sim := make_sim()
	var s := _setup_burst(sim)
	var arc: RDUnit = s["arc"]
	var rb := sim.debug_give_card(0, "rift_burst")
	var ps := sim.debug_give_card(1, "phase_step")
	play(sim, 0, rb, {"pos": arc.pos})
	var r := play(sim, 1, ps, {"hero": arc.uid})
	check(r["ok"], "Phase Step responds")
	# Blue has no cards and no backrow -> passes instantly -> chain resolves 2 -> 1.
	check(not sim.cards.chain_active(), "chain resolved when Blue had nothing")
	eq(sim.cards.last_resolution_order, [2, 1], "resolves Last -> First")
	check(arc.pos.distance_to(s["pos0"]) > 200.0, "Phase Step teleported the archer out")
	near(arc.hp, float(s["hp0"]), 0.01, "Rift Burst missed (archer escaped before it resolved)")


## Same fixture under both caps: Rift Burst (B) -> Phase Step (R) -> Anchor Sigil (B) -> Brace (R).
## 1+2 must close at card 3 (Brace stays in hand), 1+3 must accept Brace as card 4, resolve
## [4,3,2,1], and the Brace shield must really reduce the Archer's HP loss.
func test_chain_cap_toggle_three() -> void:
	var hp_loss := {}
	var brace_amt := 0.0
	for cap in [2, 3]:
		var sim := make_sim({"max_chain_responses": cap})
		var s := _setup_burst(sim)
		var arc: RDUnit = s["arc"]
		var rb := sim.debug_give_card(0, "rift_burst")
		var ps := sim.debug_give_card(1, "phase_step")
		var an := sim.debug_give_card(0, "anchor_sigil")
		var br := sim.debug_give_card(1, "brace")
		var bdef: Dictionary = sim.data.cards["brace"]
		brace_amt = float(bdef["shield"]) + float(bdef["shield_per_level"]) * arc.level
		play(sim, 0, rb, {"pos": arc.pos})
		play(sim, 1, ps, {"hero": arc.uid})
		play(sim, 0, an, {"hero": arc.uid})
		if cap == 2:
			check(not sim.cards.chain_active(), "1+2: chain closes at card 3")
			eq(sim.cards.last_resolution_order, [3, 2, 1], "1+2: 3-link LIFO")
			eq(sim.players[1].hand_index(br) >= 0, true, "1+2: Brace could not be chained and stays in hand")
			near(arc.shield_total(), 0.0, 0.001, "1+2: no shield on the Archer")
		else:
			check(sim.cards.chain_active(), "1+3: chain still open after card 3")
			eq(sim.cards.priority, 1, "1+3: defender gets the last word")
			var r := play(sim, 1, br, {"hero": arc.uid})
			check(r["ok"], "1+3: Brace accepted as card 4: " + r["reason"])
			eq(sim.cards.last_resolution_order, [4, 3, 2, 1], "1+3: 4-link LIFO")
			check(sim.cards.resolution_log[0].find("shields") >= 0, "1+3: Brace resolved first (L4)")
			check(arc.shield_total() < brace_amt - 0.5, "1+3: the shield absorbed part of the Rift Burst")
		hp_loss[cap] = float(s["hp0"]) - arc.hp
	check(float(hp_loss[2]) > 1.0, "without Brace the anchored Archer takes Rift Burst damage (%.1f)" % float(hp_loss[2]))
	check(float(hp_loss[3]) < float(hp_loss[2]), "Brace lowers the Archer's HP loss (%.1f < %.1f)" % [float(hp_loss[3]), float(hp_loss[2])])


func test_chain_full_rejects_extra_link() -> void:
	var sim := make_sim()
	var s := _setup_burst(sim)
	var arc: RDUnit = s["arc"]
	var rb := sim.debug_give_card(0, "rift_burst")
	var ps := sim.debug_give_card(1, "phase_step")
	sim.debug_give_card(1, "brace")
	var an := sim.debug_give_card(0, "anchor_sigil")
	play(sim, 0, rb, {"pos": arc.pos})
	play(sim, 1, ps, {"hero": arc.uid})
	play(sim, 0, an, {"hero": arc.uid})
	check(not sim.cards.chain_active(), "cap 2 closes the chain at 3 links, Red's Brace cannot be added")
	eq(sim.players[1].hand.size(), 1, "Red still holds Brace")


func test_hero_command_cannot_be_chained() -> void:
	var sim := make_sim()
	var s := _setup_burst(sim)
	var arc: RDUnit = s["arc"]
	var rb := sim.debug_give_card(0, "rift_burst")
	sim.debug_give_card(1, "phase_step")
	var ss := sim.debug_give_card(1, "siege_strike")
	play(sim, 0, rb, {"pos": arc.pos})
	var tw := sim.combat.tower(0, "mid")
	var r := play(sim, 1, ss, {"unit": tw.uid})
	check(not r["ok"], "Hero Command rejected inside a chain")


func test_tactical_slow_scales_game_time() -> void:
	var sim := make_sim()
	var s := _setup_burst(sim)
	var arc: RDUnit = s["arc"]
	var rb := sim.debug_give_card(0, "rift_burst")
	sim.debug_give_card(1, "phase_step")
	play(sim, 0, rb, {"pos": arc.pos})
	var t0 := sim.game_time
	steps(sim, 20)  # 1 real second
	near(sim.game_time - t0, 0.25, 0.01, "Tactical Slow: 1 real second = 0.25 game seconds")
	steps(sim, 64)  # past the 4s window -> timeout pass
	check(not sim.cards.chain_active(), "window times out after 4 real seconds")
	eq(sim.telemetry.window_timeouts, 1, "timeout counted in telemetry")


func test_pause_mode_freezes_battlefield() -> void:
	var sim := make_sim({"pause_mode": true})
	var s := _setup_burst(sim)
	var arc: RDUnit = s["arc"]
	var rb := sim.debug_give_card(0, "rift_burst")
	sim.debug_give_card(1, "phase_step")
	play(sim, 0, rb, {"pos": arc.pos})
	var t0 := sim.game_time
	steps(sim, 40)
	near(sim.game_time, t0, 0.0001, "Tutorial/Easy pause: game time frozen during chain window")
