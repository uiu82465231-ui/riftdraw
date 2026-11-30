extends SceneTree
## Headless UI smoke test: builds the real BattleScreen, drives every card-targeting flow through the
## same click handlers the player uses, then runs an autopilot match through the HUD.
##   godot --headless --path <project> -s res://tests/ui_smoke.gd

class ErrorCounter extends Logger:
	var count := 0
	var last := ""
	func _log_error(function: String, file: String, line: int, code: String, rationale: String, editor_notify: bool, error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
		count += 1
		last = "%s (%s:%d) %s" % [code, file.get_file(), line, rationale]
	func _log_message(message: String, error: bool) -> void:
		pass

var errs := ErrorCounter.new()
var fails: Array = []


func ck(cond: bool, msg: String) -> void:
	print(("  PASS  " if cond else "  FAIL  ") + msg)
	if not cond:
		fails.append(msg)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _initialize() -> void:
	OS.add_logger(errs)
	_run()


func _run() -> void:
	# --- prematch screen builds
	var pm := PrematchScreen.new()
	root.add_child(pm)
	await _frames(3)
	ck(errs.count == 0, "Deploy screen builds without errors")
	pm.queue_free()

	# --- battle screen, manual flows
	var sim := RDSim.new(RDData.load_default(), {"seed": 3, "spawn_waves": false})
	sim.controllers[1] = RDAI.new(1, "counter", sim.data, 4)
	sim.submit({"type": "deploy", "team": 0, "lineup": RDSim.default_lineup(), "paths": {}})
	var b := BattleScreen.new()
	root.add_child(b)
	b.start(sim, false)
	var wait := 0
	while sim.phase == "deploy" and wait < 100:
		b.acc += 0.05
		await process_frame
		wait += 1
	ck(sim.phase == "battle", "battle started after both lineups confirmed (AI deployed itself)")
	sim.debug_clear_hand(0)
	sim.debug_clear_hand(1)

	# trap -> bridge click
	var tr := sim.debug_give_card(0, "false_crossing")
	await _frames(2)
	b._on_card_clicked(tr)
	ck(b.selected_mode == "bridge", "trap card enters bridge targeting")
	b._on_map_click(sim.map.bridges[0]["pos"], MOUSE_BUTTON_LEFT)
	ck(sim.players[0].backrow[0] != null, "click on Top Bridge Sets the trap in Backrow slot 1")

	# area -> rift burst
	var rb := sim.debug_give_card(0, "rift_burst")
	await _frames(2)
	b._on_card_clicked(rb)
	ck(b.selected_mode == "area", "Rift Burst enters area targeting")
	b._on_map_click(Vector2(800, 500), MOUSE_BUTTON_LEFT)
	ck(sim.players[0].hand_index(rb) < 0, "Rift Burst played via map click")
	await _frames(40)

	# ally hero via hero panel
	var br := sim.debug_give_card(0, "brace")
	await _frames(2)
	b._on_card_clicked(br)
	ck(b.selected_mode == "ally_hero", "Brace enters ally targeting")
	b._on_hero_panel_clicked(sim.combat.heroes[0][0])
	ck(sim.players[0].hand_index(br) < 0, "Brace played by clicking a hero panel")
	await _frames(40)

	# enemy structure
	var ms := sim.debug_give_card(0, "mark_for_siege")
	await _frames(2)
	b._on_card_clicked(ms)
	var tw := sim.combat.tower(1, "mid")
	b._on_map_click(tw.pos, MOUSE_BUTTON_LEFT)
	ck(tw.marked_until > sim.game_time or sim.cards.chain_active(), "Mark for Siege targets an enemy tower")
	await _frames(60)

	# enemy backrow via enemy panel
	sim.debug_set_trap(1, "snare_decoy", 2, sim.game_time, sim.round_num)
	var bb := sim.debug_give_card(0, "backrow_breaker")
	await _frames(2)
	b._on_card_clicked(bb)
	ck(b.selected_mode == "enemy_backrow", "Breaker enters enemy-backrow targeting")
	b._on_enemy_slot_clicked(0)
	ck(sim.players[0].hand_index(bb) < 0, "Breaker played by clicking the enemy panel slot")
	await _frames(80)

	# relief discard via right click
	var rb2 := sim.debug_give_card(0, "rift_burst")
	sim.debug_kill_hero(0, "vesper")
	await _frames(2)
	b._on_card_right_clicked(rb2)
	ck(sim.players[0].hand_index(rb2) < 0, "right-click relief-discards a dead hero's card")

	# respawn overlay
	var ve := sim.combat.hero_unit(0, "vesper")
	ve.respawn_at = sim.game_time
	await _frames(10)
	ck(b.respawn_panel.visible, "Choose Respawn Lane overlay shows")
	b._respawn("bot")
	ck(ve.alive and ve.assignment == "bot", "respawn button respawns in the chosen lane")

	# 3D picking: screen <-> map round trip and screen-space unit/pin/bridge picks
	var v: BattleView3D = b.map_view
	await _frames(5)
	var worst := 0.0
	for p in [sim.map.bridges[0]["pos"], sim.map.bridges[2]["pos"], sim.map.camps[1]["pos"], sim.map.boss_pos, sim.combat.tower(1, "top").pos]:
		var sp := v.world_to_screen(p, WorldMap3D.LANE_Y)
		worst = maxf(worst, v.screen_to_world(sp).distance_to(p))
	ck(worst < 2.0, "3D raycast maps screen clicks back onto map coords (max error %.2f units)" % worst)
	var tower := sim.combat.tower(1, "bot")
	v.last_click_screen = v._unit_screen(tower)
	var picked := v.pick_unit(Vector2.ZERO, func(x): return x.is_structure() and x.team == 1)
	ck(picked == tower, "screen-space click on a 3D tower picks that tower")
	var hero := sim.combat.hero_unit(1, "knight")
	if hero.alive:
		v.last_click_screen = v._unit_screen(hero)
		ck(v.pick_unit(Vector2.ZERO, func(x): return x.kind == "hero" and x.team == 1) == hero, "screen-space click on a 3D hero picks that hero")
	var ps := sim.debug_set_trap(1, "false_crossing", 4, sim.game_time, sim.round_num)
	v.last_click_screen = v.world_to_screen(v.pin_pos(1, 4), 0.42)
	ck(v.pick_pin(Vector2.ZERO, 1) == ps, "screen-space click on a 3D trap pin picks its Backrow slot")
	v.last_click_screen = Vector2(-1, -1)
	var bsp := v.world_to_screen(sim.map.bridges[3]["pos"], WorldMap3D.LANE_Y)
	ck(v.pick_bridge(v.screen_to_world(bsp)) == 3, "clicking the South Ford in 3D targets bridge 3")

	# orders + debug panel
	var kn := sim.combat.hero_unit(0, "knight")
	sim.submit({"type": "order_hero", "team": 0, "hero": kn.uid, "assignment": "jungle"})
	ck(kn.assignment == "jungle", "hero order applied")
	b._toggle_debug()
	await _frames(20)
	ck(b.debug_panel.visible and b.debug_label.text.find("Tactical Slow") >= 0, "debug & telemetry panel renders")
	ck(errs.count == 0, "no script errors in manual flows" + ("" if errs.count == 0 else ": " + errs.last))
	b.queue_free()
	await _frames(2)

	# --- autopilot match through the HUD at 4x
	var sim2 := RDSim.new(RDData.load_default(), {"seed": 11})
	sim2.controllers[1] = RDAI.new(1, "trapper", sim2.data, 12)
	sim2.submit({"type": "deploy", "team": 0, "lineup": RDSim.default_lineup(), "paths": {}})
	var b2 := BattleScreen.new()
	root.add_child(b2)
	b2.start(sim2, true)
	b2.speed = 4.0
	var e0 := errs.count
	var guard := 0
	while sim2.phase != "over" and guard < 40000:
		b2.acc += 0.8   # force ~16 ticks per frame regardless of headless frame time
		await process_frame
		guard += 1
	ck(sim2.phase == "over", "autopilot match finished through the HUD (%s, %s)" % [RDSim.fmt_time(sim2.game_time), sim2.end_reason])
	await _frames(3)
	ck(b2.result_panel.visible, "result screen shown")
	ck(b2.result_label.text.find("WHAT THE FAIR AI KNEW") >= 0 and b2.result_label.text.find("REVEALED AT MATCH END") >= 0,
		"post-match reveal shows win reason, stats, AI knowledge log and revealed cards")
	ck(errs.count == e0, "no script errors during full HUD match" + ("" if errs.count == e0 else ": " + errs.last))
	print("\nUI smoke: %d failure(s)" % fails.size())
	OS.remove_logger(errs)
	quit(1 if fails.size() > 0 else 0)
