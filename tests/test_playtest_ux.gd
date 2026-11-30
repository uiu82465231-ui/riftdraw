extends RDTestBase
## Phase 2 regressions: pin <-> Backrow slot mapping (public data), tutorial scenario (Brace effect,
## fail paths, determinism) and that tutorial settings never leak into normal matches.

const MID := 2
const BOT := 4
const TOP := 0


func test_pin_slot_is_backrow_slot_not_bridge() -> void:
	var sim := make_sim()
	sim.debug_clear_hand(0)
	var a := sim.debug_give_card(0, "false_crossing")
	var b := sim.debug_give_card(0, "snare_decoy")
	check(play(sim, 0, a, {"bridge": BOT})["ok"], "trap 1 on Bot Bridge")
	check(play(sim, 0, b, {"bridge": MID})["ok"], "trap 2 on Mid Bridge")
	var own: Array = RDView.public_backrow(sim, 0, 0)
	eq(own[0]["slot"], 0, "first trap -> Backrow 1 (slot 0)")
	eq(own[0]["bridge"], BOT, "Backrow 1 guards Bot Bridge (slot number != bridge order)")
	eq(own[0]["bridge_name"], "Bot Bridge", "crossing name exposed")
	eq(own[1]["bridge"], MID, "Backrow 2 guards Mid Bridge")
	eq(own[0]["card_id"], "false_crossing", "owner sees own card")
	var seen: Array = RDView.public_backrow(sim, 1, 0)
	check(seen[0]["occupied"] and seen[0]["bridge"] == BOT, "enemy sees the pin and its crossing")
	eq(seen[0]["card_id"], "", "enemy does not see the face-down card name")
	check(not seen[0]["known"], "enemy entry marked unknown")
	eq(seen[0]["armed"], own[0]["armed"], "arming state is public and identical for both sides")
	# RDView.build (the AI's view) uses exactly the same public data
	var v := RDView.build(sim, 1)
	eq(v["enemy"]["backrow"][0]["card_id"], "", "AI view hides it too")


func test_slot_reuse_updates_pin_after_destroy() -> void:
	var sim := make_sim()
	sim.debug_clear_hand(0)
	sim.debug_clear_hand(1)
	var a := sim.debug_give_card(0, "false_crossing")
	play(sim, 0, a, {"bridge": BOT})
	var bb := sim.debug_give_card(1, "backrow_breaker")
	play(sim, 1, bb, {"slot": 0})
	steps(sim, 40)   # Blue holds a face-down card -> anti-tell auto-pass, then resolve
	check(not sim.cards.chain_active(), "breaker resolved")
	check(not RDView.public_backrow(sim, 0, 0)[0]["occupied"], "slot 1 emptied after destroy")
	var c := sim.debug_give_card(0, "snare_decoy")
	play(sim, 0, c, {"bridge": TOP})
	var e: Dictionary = RDView.public_backrow(sim, 1, 0)[0]
	check(e["occupied"], "slot 1 reused")
	eq(e["bridge"], TOP, "reused slot now points at Top Bridge")
	eq(e["card_id"], "", "still hidden from the enemy")


func test_revealed_and_activated_states_are_public() -> void:
	var sim := make_sim()
	var slot := sim.debug_set_trap(1, "snare_decoy", MID, sim.game_time, sim.round_num)
	sim.cards.reveal_trap(1, slot)
	var e: Dictionary = RDView.public_backrow(sim, 0, 1)[slot]
	check(e["known"] and e["revealed"], "revealed trap becomes known")
	eq(e["card_id"], "snare_decoy", "revealed name visible to the opponent")


func _chain_ready(stage: int, lane: String = "top") -> Dictionary:
	var sc := TutorialScenario.build(TutorialScenario.recommended_lineup(lane), stage)
	var sim: RDSim = sc["sim"]
	sc["bot"].cue_cast = true
	var guard := 0
	while not sim.cards.chain_active() and guard < 40:
		sim.step()
		guard += 1
	return sc


func test_tutorial_scenario_brace_absorbs_and_bonus_draw() -> void:
	var sc := _chain_ready(TutorialScenario.STAGE_CHAIN, "bot")
	var sim: RDSim = sc["sim"]
	eq(int(sc["bridge"]), BOT, "trap crossing follows the Knight's lane")
	eq(RDView.public_backrow(sim, 0, 0)[0]["bridge"], BOT, "stage 3 starts with the trap Set in Backrow 1")
	eq(sim.players[0].progress, 1, "Set counted 1/2")
	check(sim.cards.chain_active(), "scripted bot opened a Chain via submit()")
	eq(sim.cards.chain[0]["card_id"], "rift_burst", "opener is Rift Burst")
	eq(sim.cards.priority, 0, "player gets the response window")
	check(sim.cards.has_legal_response(0), "Brace is a legal response")
	var kn := sim.combat.hero_unit(0, "knight")
	var hp0 := kn.hp
	var deck0: int = sim.players[0].deck.size()
	var r := play(sim, 0, int(sc["uids"]["brace"]), {"hero": kn.uid})
	check(r["ok"], "Brace on the Knight: " + r["reason"])
	check(not sim.cards.chain_active(), "chain resolved (bot had nothing left)")
	eq(sim.cards.last_resolution_order, [2, 1], "Brace (L2) before Rift Burst (L1)")
	near(kn.hp, hp0, 0.01, "Brace absorbed the whole blast")
	var bdef: Dictionary = sim.data.cards["brace"]
	check(kn.shield_total() < float(bdef["shield"]) + float(bdef["shield_per_level"]) * kn.level, "shield was consumed by the hit")
	eq(sim.players[0].progress, 0, "2 cards played -> progress reset")
	eq(sim.players[0].deck.size(), deck0 - 1, "bonus draw taken from the deck")


func test_tutorial_scenario_pass_means_knight_takes_damage() -> void:
	var sc := _chain_ready(TutorialScenario.STAGE_CHAIN)
	var sim: RDSim = sc["sim"]
	var kn := sim.combat.hero_unit(0, "knight")
	var hp0 := kn.hp
	check(sim.submit({"type": "pass", "team": 0})["ok"], "pass accepted")
	check(kn.hp < hp0 - 1.0, "unprotected Knight lost HP (%.0f)" % (hp0 - kn.hp))
	eq(sim.players[0].progress, 1, "no second card -> no bonus draw")


func test_tutorial_scenario_timeout_fails_safely() -> void:
	var sc := _chain_ready(TutorialScenario.STAGE_CHAIN)
	var sim: RDSim = sc["sim"]
	var kn := sim.combat.hero_unit(0, "knight")
	var hp0 := kn.hp
	var t0 := sim.game_time
	var ticks := 0
	while sim.cards.chain_active() and ticks < 1000:
		sim.step()
		ticks += 1
	check(not sim.cards.chain_active(), "window timed out and the chain resolved")
	near(ticks * sim.tick_seconds, float(sim.bal["pause_window_seconds"]), 0.06, "timed out after the tutorial window (12s real)")
	# only the tick in which the timeout resolved may advance the battlefield
	check(sim.game_time - t0 <= sim.tick_seconds + 0.0001, "battlefield stayed paused during the tutorial window")
	check(kn.hp < hp0, "Rift Burst hit after the timeout")


func test_tutorial_scenario_is_deterministic() -> void:
	var a := _chain_ready(TutorialScenario.STAGE_CHAIN)
	var b := _chain_ready(TutorialScenario.STAGE_CHAIN)
	eq((a["sim"] as RDSim).state_hash(), (b["sim"] as RDSim).state_hash(), "same tutorial state every time")
	var t := TutorialScenario.build(TutorialScenario.recommended_lineup("jungle"), TutorialScenario.STAGE_TRAP)
	eq(int(t["bridge"]), MID, "jungle Knight -> tutorial uses the Mid Bridge")
	eq((t["sim"] as RDSim).players[0].backrow_count(), 0, "stage 2 starts with an empty Backrow")


func test_normal_match_settings_never_inherit_tutorial() -> void:
	var main_script: GDScript = load("res://scenes/main.gd")
	var s: Dictionary = main_script.normal_settings({"knight": "bot", "vesper": "mid", "archer": "bot", "lantern": "jungle"})
	eq(s["pause_mode"], false, "normal match uses Tactical Slow, not the tutorial pause")
	eq(s["max_chain_responses"], 2, "normal match uses 1+2")
	eq(s["personality"], "counter", "normal match uses the standard bot")
	eq(s["autopilot"], false, "human-played")
