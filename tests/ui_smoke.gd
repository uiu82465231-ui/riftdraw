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


## Step the battle screen exactly n sim ticks (headless frames are too short to rely on real time).
func _tick(b: BattleScreen, n: int) -> void:
	var left := n
	while left > 0:
		var k := mini(left, 15)
		b.acc += k * 0.05 + 0.0001
		left -= k
		await process_frame


func _key(b: BattleScreen, code: int) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	b._unhandled_key_input(ev)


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

	# pin <-> Backrow linking, both directions (real Backrow slot numbers)
	if sim.players[0].backrow[0] == null:
		sim.debug_set_trap(0, "false_crossing", 0, sim.game_time, sim.round_num)
	await _frames(2)
	var mv := InputEventMouseMotion.new()
	mv.position = v.pin_screen(0, 0)
	v._gui_input(mv)
	await _frames(2)
	ck(v.hover_pin == Vector2i(0, 0) and b.backrow_view.highlight_slot == 0, "hovering map pin 1 highlights our Backrow slot 1")
	mv.position = v.pin_screen(1, ps)
	v._gui_input(mv)
	await _frames(2)
	ck(b.enemy_panel.highlight_slot == ps and b.backrow_view.highlight_slot == -1, "hovering an enemy pin highlights the same-numbered enemy Backrow slot")
	mv.position = Vector2(3, 3)
	v._gui_input(mv)
	var bm := InputEventMouseMotion.new()
	bm.position = b.backrow_view.slot_rect(0).get_center()
	b.backrow_view._gui_input(bm)
	await _frames(2)
	ck(v.highlight_pin == Vector2i(0, 0), "hovering Backrow slot 1 highlights map pin 1 (reverse direction)")
	bm.position = Vector2(-500, -500)
	b.backrow_view._gui_input(bm)
	var em := InputEventMouseMotion.new()
	em.position = b.enemy_panel.slot_rect(ps).get_center()
	b.enemy_panel._gui_input(em)
	await _frames(2)
	ck(v.highlight_pin == Vector2i(1, ps), "hovering an enemy Backrow slot highlights its map pin")
	ck(RDView.public_backrow(sim, 0, 1)[ps]["card_id"] == "", "enemy pin/slot UI source hides the face-down card")
	em.position = Vector2(-500, -500)
	b.enemy_panel._gui_input(em)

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

	# --- response bar above the hand
	var sim3 := RDSim.new(RDData.load_default(), {"seed": 5, "spawn_waves": false, "spawn_jungle": false, "spawn_boss": false})
	sim3.quick_deploy()
	var b3 := BattleScreen.new()
	root.add_child(b3)
	b3.start(sim3, false)
	await _frames(4)
	sim3.debug_clear_hand(0)
	sim3.debug_clear_hand(1)
	var brace3 := sim3.debug_give_card(0, "brace")
	sim3.debug_give_card(0, "siege_strike")
	var kn3 := sim3.combat.hero_unit(0, "knight")
	var rb3 := sim3.debug_give_card(1, "rift_burst")
	sim3.submit({"type": "play_card", "team": 1, "uid": rb3, "target": {"pos": kn3.pos}})
	await _frames(3)
	ck(b3.response_bar.visible and b3.response_bar.state == "respond", "response bar appears above the hand on our priority")
	var lt: String = b3.response_bar.latest_link_text()
	ck(lt.find("Rift Burst") >= 0 and lt.find("Knight") >= 0, "bar names the latest Chain card and its target (%s)" % lt)
	ck(b3.response_bar.pass_btn.visible, "Pass button sits in the bar")
	ck(b3.response_bar.playable_names == ["Brace"], "only the legal response lights up (Brace yes, Siege Strike no)")
	b3._on_card_clicked(brace3)
	await _frames(2)
	ck(b3.selected_uid == brace3 and b3.response_bar.targeting_text != "", "selecting Brace shows the target prompt")
	await _tick(b3, 90)
	ck(not sim3.cards.chain_active(), "4s window timed out")
	ck(b3.selected_uid == -1 and b3.map_view.target_mode == "", "selection + target highlights cleared when the window ended")
	await _frames(2)
	ck(not b3.response_bar.visible, "bar hides after the chain")
	sim3.players[1].hero_cmd_ready["vesper"] = 0.0
	var rb4 := sim3.debug_give_card(1, "rift_burst")
	sim3.submit({"type": "play_card", "team": 1, "uid": rb4, "target": {"pos": kn3.pos}})
	await _frames(2)
	_key(b3, KEY_SPACE)
	await _frames(2)
	ck(not sim3.cards.chain_active(), "Space passes the response window")
	# anti-tell: the enemy's window looks the same whether or not they hold a legal response
	var states: Array = []
	for enemy_card in ["siege_strike", "brace"]:
		sim3.debug_clear_hand(1)
		sim3.debug_give_card(1, enemy_card)
		sim3.players[0].hero_cmd_ready["vesper"] = 0.0
		var my_rb := sim3.debug_give_card(0, "rift_burst")
		var red_vesper := sim3.combat.hero_unit(1, "vesper")
		b3._submit({"type": "play_card", "uid": my_rb, "target": {"pos": red_vesper.pos}})
		await _frames(2)
		states.append([b3.response_bar.state, b3.chain_view.footer_text(), b3.response_bar.pass_btn.visible])
		await _tick(b3, 40)
		if sim3.cards.chain_active():
			sim3.submit({"type": "pass", "team": 1})
		await _frames(2)
	ck(states[0] == ["waiting", "", false] and states[0] == states[1], "enemy window shows the same waiting state with or without a legal response %s" % str(states))
	sim3.debug_clear_hand(0)
	sim3.debug_clear_hand(1)
	var my_slot := sim3.debug_set_trap(0, "false_crossing", 0, sim3.game_time, sim3.round_num)   # not counter-ready
	sim3.debug_give_card(0, "anchor_sigil")
	sim3.debug_give_card(0, "phase_step")
	var red_bb := sim3.debug_give_card(1, "backrow_breaker")
	sim3.submit({"type": "play_card", "team": 1, "uid": red_bb, "target": {"slot": my_slot}})
	await _frames(3)
	ck(b3.response_bar.state == "respond" and b3.response_bar.advice().find("None of your cards can stop Backrow Breaker") >= 0, "enemy Breaker on our trap -> bar says no response can save it")
	ck(b3.response_bar.pass_btn.modulate != Color.WHITE and b3.response_bar.playable_names.size() == 2, "Pass emphasised while legal cards still light up (%s)" % str(b3.response_bar.playable_names))
	_key(b3, KEY_SPACE)
	await _frames(2)
	ck(sim3.players[0].backrow[my_slot] == null and b3.response_bar.advice() == "", "Pass -> trap destroyed, advice cleared")
	ck(errs.count == 0, "no script errors in response-bar flows" + ("" if errs.count == 0 else ": " + errs.last))
	b3.queue_free()
	await _frames(2)

	# --- tutorial: Deploy -> trap -> Chain (Pass fail, timeout fail, Retry) -> Brace -> Draw -> Win -> real match
	var main_script: GDScript = load("res://scenes/main.gd")
	var m: Node = main_script.new()
	root.add_child(m)
	await _frames(3)
	ck(m.current is MainMenu, "start screen = Main Menu")
	(m.current as MainMenu).tutorial_btn.emit_signal("pressed")
	await _frames(3)
	var tp: PrematchScreen = m.current
	ck(tp.tutorial_mode and tp.confirm_btn.disabled, "tutorial 1/5: Confirm waits for the Knight's lane")
	tp.choose_lane("knight", "bot")
	ck(not tp.confirm_btn.disabled, "one lane pick enables Confirm Lineup (others recommended)")
	tp._confirm()
	await _frames(5)
	var tb: BattleScreen = m.current
	var td: TutorialDirector = tb.tutorial
	ck(td != null and td.step == "trap" and tb.map_view.tutorial_bridge == 4, "tutorial 2/5: Bot Bridge highlighted for a Bot-lane Knight")
	var tsim: RDSim = tb.sim
	tb._on_card_clicked(int(td.uids["siege_strike"]))
	ck(tb.selected_uid == -1, "tutorial blocks other cards")
	tb._on_card_clicked(int(td.uids["false_crossing"]))
	tb._on_map_click(tsim.map.bridges[2]["pos"], MOUSE_BUTTON_LEFT)
	ck(tsim.players[0].backrow_count() == 0, "wrong crossing is rejected without breaking the tutorial")
	tb._on_card_clicked(int(td.uids["false_crossing"]))
	tb._on_map_click(tsim.map.bridges[4]["pos"], MOUSE_BUTTON_LEFT)
	await _frames(3)
	ck(td.step == "trap_done" and tb.backrow_view.highlight_slot == 0 and tb.map_view.highlight_pin == Vector2i(0, 0), "trap Set: Backrow 1 and pin 1 highlighted together")
	td._on_next()
	var g := 0
	while td.step != "chain" and g < 30:
		await _tick(tb, 4)
		g += 1
	ck(td.step == "chain" and tb.response_bar.state == "respond", "tutorial 3/5: scripted enemy opened a Chain, response bar up")
	_key(tb, KEY_SPACE)
	await _frames(3)
	ck(td.step == "fail" and td.fail_reason.find("passed") >= 0, "passing instead of Brace -> fail panel with Retry")
	td._retry_btn.emit_signal("pressed")
	await _frames(5)
	tb = m.current
	td = tb.tutorial
	g = 0
	while td.step != "chain" and g < 30:
		await _tick(tb, 4)
		g += 1
	await _tick(tb, 250)
	await _frames(2)
	ck(td.step == "fail" and td.fail_reason.find("Time ran out") >= 0, "timing out -> fail panel (no soft-lock)")
	td._retry_btn.emit_signal("pressed")
	await _frames(5)
	tb = m.current
	td = tb.tutorial
	g = 0
	while td.step != "chain" and g < 30:
		await _tick(tb, 4)
		g += 1
	tb._on_card_clicked(int(td.uids["brace"]))
	tb._on_hero_panel_clicked(td.knight_uid)
	await _frames(3)
	ck(td.step == "brace_ok" and td._result_text.find("absorbed") >= 0, "Brace on the Knight -> result explains the absorbed damage")
	ck(td._result_text.find("Archer") >= 0 and td._result_text.find("Brace shields only the one hero") >= 0, "same blast also hit the Archer -> result reports both heroes (%s)" % td._result_text)
	var bonus_txt := "Deck %d -> %d" % [td._bonus_before, td._bonus_after]
	ck(td._bonus_before - td._bonus_after == 1, "bonus draw captured from the draw event (%s)" % bonus_txt)
	await _tick(tb, int(2.2 * float(tb.sim.bal["round_seconds"]) / 0.05))   # wait two Round draws before Next
	td._on_next()
	await _frames(1)
	ck(td.step == "draw" and td._body.text.find(bonus_txt) >= 0, "after waiting two Rounds the text still shows that one bonus draw (%s)" % bonus_txt)
	td._on_next()
	ck(td.step == "win" and td._body.text.find("Outer Tower") >= 0 and td._body.text.find("empty deck") >= 0, "tutorial 5/5: two-line win summary")
	td._play_btn.emit_signal("pressed")
	await _frames(5)
	var nb: BattleScreen = m.current
	ck(nb.tutorial == null and not nb.sim.pause_mode and nb.sim.max_chain_responses == 2 and nb.sim.controllers[1] is RDAI, "real match after the tutorial uses normal settings (Tactical Slow, 1+2, standard AI)")
	# Skip mid-tutorial -> normal Deploy -> normal match
	m.show_tutorial_deploy()
	await _frames(3)
	(m.current as PrematchScreen).choose_lane("knight", "top")
	(m.current as PrematchScreen)._confirm()
	await _frames(5)
	(m.current as BattleScreen).tutorial._skip_btn.emit_signal("pressed")
	await _frames(4)
	ck(m.current is PrematchScreen and not m.current.tutorial_mode, "Skip returns to the normal Deploy screen")
	(m.current as PrematchScreen)._confirm()
	await _frames(5)
	ck(m.current is BattleScreen and (m.current as BattleScreen).tutorial == null and not (m.current as BattleScreen).sim.pause_mode, "normal match after Skip carries no tutorial state")
	ck(errs.count == 0, "no script errors in the tutorial flow" + ("" if errs.count == 0 else ": " + errs.last))
	m.queue_free()
	await _frames(3)

	# --- Phase 3: Deck Out pressure, lethal-play confirmation, structure preview
	var sim4 := RDSim.new(RDData.load_default(), {"seed": 6, "spawn_waves": false, "spawn_jungle": false, "spawn_boss": false})
	sim4.quick_deploy()
	var b4 := BattleScreen.new()
	root.add_child(b4)
	b4.start(sim4, false)
	await _frames(4)
	sim4.players[1].deck.clear()
	await _frames(2)
	ck(b4.pressure_label.text.find("RED DECK EMPTY") >= 0, "top bar: Red loses at the next draw (%s)" % b4.pressure_label.text)
	sim4.players[1].deck = ["brace", "brace"]
	sim4.debug_clear_hand(1)   # Red holds nothing -> chains resolve at once
	# structure preview wiring
	var tw4 := sim4.combat.tower(1, "mid")
	var ss4 := sim4.debug_give_card(0, "siege_strike")
	await _frames(2)
	b4._on_card_clicked(ss4)
	ck(b4.map_view.structure_card == "siege_strike", "aiming Siege Strike switches the map to structure preview")
	var smv := InputEventMouseMotion.new()
	smv.position = b4.map_view._unit_screen(tw4)
	b4.map_view._gui_input(smv)
	await _frames(2)
	ck(b4.map_view.hover_structure_uid == tw4.uid, "hovering the Red Mid tower selects it for the preview card")
	var pv4: Dictionary = sim4.cards.structure_preview(0, tw4)
	var hp4 := tw4.hp
	b4._on_map_click(tw4.pos, MOUSE_BUTTON_LEFT)
	await _tick(b4, 40)
	ck(absf((hp4 - tw4.hp) - float(pv4["strike_damage"])) < 0.01, "real Siege Strike damage == previewed %d" % int(pv4["strike_damage"]))
	ck(b4.map_view.structure_card == "", "preview mode cleared after firing")
	# lethal play guard
	sim4.players[0].deck.clear()
	sim4.players[0].progress = 1
	var br4 := sim4.debug_give_card(0, "brace")
	var kn4 := sim4.combat.hero_unit(0, "knight")
	await _frames(2)
	ck(b4.pressure_label.text.find("BOTH DECKS") >= 0 or b4.pressure_label.text.find("YOUR DECK IS EMPTY") >= 0, "top bar warns about our empty deck")
	b4._on_card_clicked(br4)
	b4._on_hero_panel_clicked(kn4.uid)
	await _frames(2)
	ck(b4.lethal_panel.visible and sim4.players[0].hand_index(br4) >= 0 and b4.selected_uid == br4, "lethal play blocked once: warning shown, card + selection kept")
	_key(b4, KEY_ESCAPE)
	await _frames(1)
	ck(not b4.lethal_panel.visible and b4.selected_uid == -1, "Esc cancels the lethal warning")
	b4._on_card_clicked(br4)
	b4._on_hero_panel_clicked(kn4.uid)
	b4._on_hero_panel_clicked(kn4.uid)
	await _frames(3)
	ck(sim4.phase == "over" and sim4.winner == 1 and sim4.end_reason == "deck_out", "confirming the same play draws from the empty deck and loses (as warned)")
	b4.queue_free()
	await _frames(2)

	# --- Challenge: planning pause, Plan B through the real UI, timeout, retry, leave
	var mc: Node = load("res://scenes/main.gd").new()
	root.add_child(mc)
	await _frames(3)
	mc.start_challenge()
	await _frames(4)
	var cb: BattleScreen = mc.current
	var cd: ChallengeDirector = cb.tutorial
	ck(cb.paused and not bool(cd.sc.get("clock_started", false)), "challenge starts paused for planning, clock not running")
	ck(cb.map_view.highlight_pin == Vector2i(1, int(cd.sc["trap_slot"])), "the guarding enemy pin is highlighted during planning")
	cd._top_btn.emit_signal("pressed")
	await _frames(2)
	ck(not cb.paused and bool(cd.sc.get("clock_started", false)), "first order (Squad -> Top) starts the battle and the clock")
	var top4 := cb.sim.unit(int(cd.sc["targets"]["top"]))
	cb._on_card_clicked(int(cd.sc["uids"]["mark_for_siege"]))
	cb._on_map_click(top4.pos, MOUSE_BUTTON_LEFT)
	var gg := 0
	while top4.marked_until <= cb.sim.game_time and gg < 60:
		await _tick(cb, 4)
		gg += 1
	ck(top4.marked_until > cb.sim.game_time, "Mark for Siege landed on the Top tower")
	cb._on_card_clicked(int(cd.sc["uids"]["siege_strike"]))
	cb._on_map_click(top4.pos, MOUSE_BUTTON_LEFT)
	gg = 0
	while cd.result == "" and gg < 400:
		await _tick(cb, 15)
		gg += 1
	ck(cd.result == "win" and cd.plan == "B" and cd._title.text.find("PLAN B") >= 0, "Plan B through the UI wins and is named in the debrief (%s, %s)" % [cd.result, cd.plan])
	ck(cd._body.text.find("False Crossing") >= 0, "debrief reveals the hidden card afterwards")
	cd._retry_btn.emit_signal("pressed")
	await _frames(4)
	cb = mc.current
	cd = cb.tutorial
	cd._top_btn.emit_signal("pressed")
	gg = 0
	while cd.result == "" and gg < 400:
		await _tick(cb, 15)
		gg += 1
	ck(cd.result == "timeout" and cd._title.text == "OUT OF TIME", "Top without the siege combo runs out of time (fail panel with Retry)")
	cd._menu_btn.emit_signal("pressed")
	await _frames(3)
	ck(mc.current is MainMenu, "leaving the challenge returns to the Main Menu")
	ck(errs.count == 0, "no script errors in Phase 3 flows" + ("" if errs.count == 0 else ": " + errs.last))
	mc.queue_free()
	await _frames(3)

	# --- Phase 4: deck presets on the Deploy screen
	var md: Node = load("res://scenes/main.gd").new()
	root.add_child(md)
	await _frames(3)
	var mm: MainMenu = md.current
	mm.play_btn.emit_signal("pressed")
	mm.play_btn.emit_signal("pressed")   # double-click on the menu
	await _frames(3)
	ck(md.current is PrematchScreen and md.current != mm, "Main Menu Play opens Deploy (once)")
	(md.current as PrematchScreen).back_requested.emit()
	await _frames(3)
	ck(md.current is MainMenu, "Deploy Back returns to the Main Menu")
	(md.current as MainMenu).challenge_btn.emit_signal("pressed")
	await _frames(3)
	ck(md.current is BattleScreen and (md.current as BattleScreen).tutorial is ChallengeDirector, "Main Menu Break the Line opens the Challenge")
	(md.current as BattleScreen).back_to_menu.emit()
	await _frames(3)
	ck(md.current is MainMenu, "in-battle Menu returns to the Main Menu")
	(md.current as MainMenu).play_btn.emit_signal("pressed")
	await _frames(3)
	var dp: PrematchScreen = md.current
	ck(dp.deck_buttons.size() == 2 and dp.deck_buttons.has("siege") and dp.deck_buttons.has("crossing"), "Deploy shows the Siege and Crossing Control presets")
	ck(dp.deck_id == "siege" and (dp.deck_buttons["siege"] as Button).button_pressed, "Siege is selected by default")
	var card_txt := ""
	for l in (dp.deck_buttons["crossing"] as Button).get_child(0).get_children():
		card_txt += (l as Label).text + " | "
	ck(card_txt.find("Crossing Control   (24 cards)") >= 0 and card_txt.find("Key cards: False Crossing x4") >= 0, "preset card shows name, total and key cards: " + card_txt.left(120))
	(dp.deck_buttons["crossing"] as Button).emit_signal("pressed")
	ck(dp.deck_id == "crossing" and (dp.deck_buttons["crossing"] as Button).button_pressed and not (dp.deck_buttons["siege"] as Button).button_pressed, "clicking a preset selects it")
	var starts := [0]
	dp.confirmed.connect(func(_s): starts[0] += 1)
	dp._confirm()
	dp._confirm()   # rapid double-click
	ck(starts[0] == 1, "double-click on Confirm starts the match once")
	await _frames(4)
	var db: BattleScreen = md.current
	ck(db is BattleScreen and db.sim.deck_ids == ["crossing", "legacy"], "match uses the chosen deck (Blue Crossing Control, bot legacy): %s" % str(db.sim.deck_ids if db else []))
	var comp := {}
	for cid in db.sim.players[0].deck:
		comp[cid] = int(comp.get(cid, 0)) + 1
	for c in db.sim.players[0].hand:
		comp[c["id"]] = int(comp.get(c["id"], 0)) + 1
	ck(int(comp.get("false_crossing", 0)) == 4 and int(comp.get("snare_decoy", 0)) == 4 and int(comp.get("mark_for_siege", 0)) == 1, "Blue's 24 cards are the Crossing Control list")
	ck(db.sim.telemetry.summary(db.sim)["decks"] == ["crossing", "legacy"], "telemetry records the decks")
	ck(errs.count == 0, "no script errors in the deck preset flow" + ("" if errs.count == 0 else ": " + errs.last))
	md.queue_free()
	await _frames(3)

	# --- Phase 4: result screen -> Rematch / Change Deck / Lineup
	var mr: Node = load("res://scenes/main.gd").new()
	root.add_child(mr)
	await _frames(2)
	var lu := {"knight": "mid", "vesper": "top", "archer": "bot", "lantern": "jungle"}
	mr._start({"lineup": lu, "paths": {"knight": 1}, "personality": "rusher", "max_chain_responses": 3,
		"pause_mode": false, "seed": 777, "seed_fixed": false, "autopilot": false, "deck": "siege", "ai_deck": "crossing"})
	await _frames(3)
	var r1: BattleScreen = mr.current
	await _tick(r1, 40)
	r1.sim.debug_clear_hand(0)
	var stale := r1.sim.debug_give_card(0, "brace")
	await _frames(2)
	r1._on_card_clicked(stale)
	r1.lethal_panel.visible = true
	var bsb := r1.sim.combat.base(0)
	r1.sim.combat.kill_unit(bsb, 1, -1)
	await _frames(3)
	ck(r1.result_panel.visible and r1.result_title.text == "DEFEAT", "result screen leads with the result: %s" % r1.result_title.text)
	ck(r1.result_reason.text.find("Blue's Inner Base was destroyed") >= 0, "reason under the headline: %s" % r1.result_reason.text)
	ck(r1.result_summary.text.find("Siege") >= 0 and r1.result_summary.text.find("Crossing Control") >= 0, "summary names both decks")
	ck(not r1.result_label.visible and r1.result_label.text.find("WHAT THE FAIR AI KNEW") >= 0, "full report is collapsed under Match details")
	r1.details_btn.emit_signal("pressed")
	ck(r1.result_label.visible and r1.details_btn.text.ends_with("v"), "Match details expands the report")
	ck(r1.rematch_btn.visible and r1.change_btn.visible and r1.result_note.text.find("new random seed") >= 0, "Rematch + Change Deck / Lineup offered; note says new seed")
	ck(not r1.lethal_panel.visible and r1.selected_uid == -1, "no stale selection / Deck Out warning on the result screen")
	r1.rematch_btn.emit_signal("pressed")
	r1.rematch_btn.emit_signal("pressed")   # rapid double-click
	await _frames(4)
	var r2: BattleScreen = mr.current
	var screens := 0
	for c in mr.get_children():
		if c is BattleScreen and not c.is_queued_for_deletion():
			screens += 1
	ck(r2 != r1 and screens == 1, "Rematch starts exactly one new match (double-click safe)")
	var kn2 := r2.sim.combat.hero_unit(0, "knight")
	ck(r2.sim.deck_ids == ["siege", "crossing"] and kn2.assignment == "mid" and kn2.path_index == 1 and r2.sim.max_chain_responses == 3
		and (r2.sim.controllers[1] as RDAI).personality == "rusher", "Rematch keeps decks, lineup, build path, chain cap and bot")
	ck(r2.sim.seed_value != 777 and r2.sim.phase != "over" and r2.sim.game_time < 1.0 and not r2.result_panel.visible, "Rematch = fresh sim with a new seed (%d)" % r2.sim.seed_value)
	ck(not r2.feedback.busy() and r2.map_view.fx.is_empty() and r2.map_view.active_bursts == 0 and not r2.banner_label.visible, "Rematch starts with no leftover effects, strip or banner")
	ck(r2.selected_uid == -1 and not r2.lethal_panel.visible and r2.sim.players[0].hand.size() == int(r2.sim.bal.get("starting_hand", r2.sim.players[0].hand.size())), "nothing carried over from the last match")
	# both decks out on the same draw -> real verdict
	r2.sim.players[0].deck.clear()
	r2.sim.players[1].deck.clear()
	r2.sim.debug_advance(r2.sim.round_time_left() + 0.2)
	await _frames(3)
	ck(r2.result_panel.visible and r2.sim.end_reason.begins_with("deck_out_both"), "simultaneous Deck Out ends the match (%s)" % r2.sim.end_reason)
	var want := "DRAW" if r2.sim.winner == 2 else ("VICTORY" if r2.sim.winner == 0 else "DEFEAT")
	ck(r2.result_title.text == want and r2.result_reason.text.find("Tower + Base HP") >= 0, "verdict: %s - %s" % [r2.result_title.text, r2.result_reason.text])
	ck(r2.pressure_label.text == "" and UIKit.deck_pressure_short(r2.sim, 0).is_empty(), "no stale Deck Out warning after the match ended: '%s'" % r2.pressure_label.text)
	r2.change_btn.emit_signal("pressed")
	await _frames(3)
	var pp: PrematchScreen = mr.current
	ck(pp is PrematchScreen and pp.deck_id == "siege" and pp.lineup["knight"] == "mid" and pp.paths["knight"] == 1, "Change Deck / Lineup reopens Deploy with deck, lineup and path filled in")
	ck(String(pp._ai_deck_ids[pp.ai_deck_opt.selected]) == "crossing" and pp.ai_opt.selected == 1 and pp.cap_opt.selected == 1, "Advanced options carried over (bot deck, personality, cap)")
	pp.choose_deck("crossing")
	pp._confirm()
	await _frames(4)
	var r3: BattleScreen = mr.current
	ck(r3 is BattleScreen and r3.sim.deck_ids == ["crossing", "crossing"] and r3.sim.combat.hero_unit(0, "knight").assignment == "mid", "restart with the new deck from the same lineup")
	# fixed seed survives Rematch and the note says so
	mr._start({"lineup": lu, "paths": {}, "personality": "counter", "max_chain_responses": 2, "pause_mode": false,
		"seed": 4242, "seed_fixed": true, "autopilot": false, "deck": "crossing"})
	await _frames(3)
	var r4: BattleScreen = mr.current
	r4.sim.end_match(0, "base_destroyed")
	await _frames(3)
	ck(r4.result_note.text.find("fixed seed 4242") >= 0, "note says the fixed seed is kept")
	r4.rematch_btn.emit_signal("pressed")
	await _frames(4)
	ck((mr.current as BattleScreen).sim.seed_value == 4242 and (mr.current as BattleScreen).sim.deck_ids == ["crossing", "legacy"], "fixed seed kept on Rematch")
	ck(errs.count == 0, "no script errors in the result / rematch flow" + ("" if errs.count == 0 else ": " + errs.last))
	mr.queue_free()
	await _frames(3)

	# --- Phase 5: legacy (Standard) deck survives Change Deck / Lineup
	var ml: Node = load("res://scenes/main.gd").new()
	root.add_child(ml)
	await _frames(2)
	ml._start(ml.normal_settings(RDSim.default_lineup()))   # e.g. "Play a real match" after the Tutorial: legacy deck
	await _frames(3)
	var lb: BattleScreen = ml.current
	ck(lb.sim.deck_ids[0] == "legacy", "match after Tutorial runs on Standard (legacy)")
	var art_ok := true
	for cid in ["rift_burst", "brace", "false_crossing", "backrow_breaker", "mark_for_siege", "siege_strike"]:
		art_ok = art_ok and UIKit.tex(String(lb.sim.data.cards[cid].get("art", ""))) != null
	var por_ok := true
	for hid in lb.sim.data.hero_order:
		por_ok = por_ok and UIKit.tex(String(lb.sim.data.heroes[hid].get("portrait", ""))) != null
	ck(art_ok and por_ok, "card art for the 6 main cards and 4 hero portraits load in the build")
	await _frames(2)
	var hov_uid := int(lb.sim.players[0].hand[0]["uid"])
	lb._on_card_hovered(hov_uid, true)
	lb._refresh_chain_controls()
	ck(lb.card_preview.visible and String(lb.card_preview.def.get("name", "")) == String(lb.sim.data.cards[lb.sim.players[0].hand[0]["id"]]["name"]), "hovering a hand card shows the full card preview")
	lb._on_card_hovered(hov_uid, false)
	lb._refresh_chain_controls()
	ck(not lb.card_preview.visible, "preview hides when the mouse leaves")
	lb.sim.end_match(1, "base_destroyed")
	await _frames(3)
	lb.change_btn.emit_signal("pressed")
	await _frames(3)
	var lp: PrematchScreen = ml.current
	ck(lp.deck_id == "legacy" and lp.deck_buttons.has("legacy") and (lp.deck_buttons["legacy"] as Button).button_pressed, "Change Deck / Lineup after a legacy match shows Standard as the current deck")
	ck(lp.confirm_btn.text.find("Standard") >= 0, "Confirm names the Standard deck: %s" % lp.confirm_btn.text)
	lp._confirm()
	await _frames(3)
	ck((ml.current as BattleScreen).sim.deck_ids[0] == "legacy", "Confirm keeps using Standard")
	(ml.current as BattleScreen).sim.end_match(0, "base_destroyed")
	await _frames(3)
	(ml.current as BattleScreen).change_btn.emit_signal("pressed")
	await _frames(3)
	lp = ml.current
	lp.choose_deck("crossing")
	lp.choose_lane("knight", "bot")
	lp._confirm()
	await _frames(3)
	var lb2: BattleScreen = ml.current
	ck(lb2.sim.deck_ids[0] == "crossing" and lb2.sim.combat.hero_unit(0, "knight").assignment == "bot", "picking Crossing Control + a new lane switches away from Standard")
	lb2.sim.end_match(0, "base_destroyed")
	await _frames(3)
	lb2.change_btn.emit_signal("pressed")
	await _frames(3)
	ck((ml.current as PrematchScreen).deck_id == "crossing" and not (ml.current as PrematchScreen).deck_buttons.has("legacy"), "after a preset match Standard is not offered")
	ml.show_prematch()
	await _frames(3)
	ck((ml.current as PrematchScreen).deck_id == "siege" and not (ml.current as PrematchScreen).deck_buttons.has("legacy"), "a fresh Deploy still defaults to Siege")
	ck(errs.count == 0, "no script errors in the menu / legacy flows" + ("" if errs.count == 0 else ": " + errs.last))
	ml.queue_free()
	await _frames(3)

	# --- Phase 5: match feedback from sim events (Chain order, traps, Breaker, towers, caps, mute)
	var fs := RDSim.new(RDData.load_default(), {"seed": 7, "spawn_waves": false, "spawn_jungle": false, "spawn_boss": false})
	fs.quick_deploy()
	fs.debug_advance(14.0)
	var fb := BattleScreen.new()
	root.add_child(fb)
	fb.start(fs, false)
	await _frames(3)
	var fd: MatchFeedback = fb.feedback
	fs.debug_clear_hand(0)
	fs.debug_clear_hand(1)
	var fkn := fs.combat.hero_unit(0, "knight")
	var frb := fs.debug_give_card(1, "rift_burst")
	var fbr := fs.debug_give_card(0, "brace")
	Sfx.played.clear()
	fs.submit({"type": "play_card", "team": 1, "uid": frb, "target": {"pos": fkn.pos}})
	fs.submit({"type": "play_card", "team": 0, "uid": fbr, "target": {"hero": fkn.uid}})
	var fg := 0
	while fs.cards.chain_active() and fg < 300:
		fs.step()
		fg += 1
	fd.shown.clear()
	await _frames(2)
	ck(fd.busy() and String(fd.current.get("card", "")) == "brace" and int(fd.current["link"]) == 2, "Resolving strip starts with L2 Brace (LIFO)")
	var tick0 := fs.tick
	await _tick(fb, 10)
	ck(fs.tick > tick0, "the sim keeps running while the strip replays the Chain (no command / clock delay)")
	fd._process(MatchFeedback.STEP + 0.05)
	fd._process(0.01)
	ck(fd.shown == ["L2 brace", "L1 rift_burst"], "links highlighted in real resolve order: %s" % str(fd.shown))
	var fx_txt := ""
	for f in fb.map_view.fx:
		fx_txt += String(f["text"]) + " | "
	ck(fx_txt.find("SHIELD") >= 0 and fx_txt.find("HIT") >= 0, "Brace shield and Rift Burst hits shown on the map: " + fx_txt.left(160))
	ck("chain_open" in Sfx.played and "chain_link" in Sfx.played and "card_play" in Sfx.played and "brace" in Sfx.played, "Chain sounds fired: %s" % str(Sfx.played))
	fd._process(MatchFeedback.HOLD + 0.1)
	fd._process(0.01)
	ck(not fd.busy() and not fd.visible, "strip clears after the last link")
	# enemy Sets a card: pin + sound, no card name anywhere (anti-tell)
	fb.map_view.fx.clear()
	var fcard := fs.debug_give_card(1, "false_crossing")
	var rset: Dictionary = fs.submit({"type": "play_card", "team": 1, "uid": fcard, "target": {"bridge": 2}})
	await _frames(2)
	fx_txt = ""
	for f in fb.map_view.fx:
		fx_txt += String(f["text"]) + " | "
	ck(rset["ok"] and "trap_set" in Sfx.played and fx_txt.find("False Crossing") < 0 and fb.toast_label.text.find("False Crossing") < 0 and fb.banner_label.text.find("False Crossing") < 0,
		"enemy Set: sound + pin pulse, the hidden card is never named (%s)" % fb.toast_label.text)
	# Breaker destroys the face-down card before it triggers
	var fslot := -1
	for i in fs.players[1].backrow.size():
		if fs.players[1].backrow[i] != null:
			fslot = i
	var fbb := fs.debug_give_card(0, "backrow_breaker")
	fs.submit({"type": "play_card", "team": 0, "uid": fbb, "target": {"slot": fslot}})
	fg = 0
	while fs.cards.chain_active() and fg < 300:
		fs.step()
		fg += 1
	await _frames(2)
	fd._process(MatchFeedback.STEP + 0.05)
	fx_txt = ""
	for f in fb.map_view.fx:
		fx_txt += String(f["text"]) + " | "
	ck(fx_txt.find("SET CARD DESTROYED") >= 0 and "breaker" in Sfx.played and fs.players[1].backrow[fslot] == null, "Breaker vs a Set card: shatter + 'SET CARD DESTROYED' (not a trap trigger)")
	fd._process(MatchFeedback.HOLD + 0.1)
	# Breaker answers an ACTIVATED trap: card destroyed, its effect still resolves
	var hk := fs.debug_place_hero(0, "knight", "mid", fs.map.length("mid") * 0.5)
	var aslot := fs.debug_set_trap(1, "false_crossing", 2, fs.game_time - 20.0, fs.round_num - 1)
	fg = 0
	while not fs.cards.chain_active() and fg < 100:
		fs.step()
		fg += 1
	await _frames(2)
	ck(fs.cards.chain_active() and "trap_trigger" in Sfx.played, "hero steps on the live trap -> trap sound + pillar on the crossing")
	var fbb2 := fs.debug_give_card(0, "backrow_breaker")
	var rbb: Dictionary = fs.submit({"type": "play_card", "team": 0, "uid": fbb2, "target": {"slot": aslot}})
	fg = 0
	while fs.cards.chain_active() and fg < 300:
		fs.step()
		fg += 1
	fd.shown.clear()
	fb.map_view.fx.clear()
	await _frames(2)
	fd._process(MatchFeedback.STEP + 0.05)
	fd._process(0.01)
	fx_txt = ""
	for f in fb.map_view.fx:
		fx_txt += String(f["text"]) + " | "
	ck(rbb["ok"] and fd.shown == ["L2 backrow_breaker", "L1 false_crossing"] and fx_txt.find("CARD DESTROYED - its effect still resolves") >= 0 and fx_txt.find("ROOTED") >= 0,
		"Breaker after activation: 'effect still resolves', then the root lands (%s / %s)" % [str(fd.shown), fx_txt.left(140)])
	ck(hk.root_until > fs.game_time, "and the knight really is rooted (Destroy != Negate)")
	fd._process(MatchFeedback.HOLD + 0.1)
	# a tower falls -> sound, shake, banner names tower + lane and the Base opening
	var rt := fs.combat.tower(1, "top")
	fs.combat.apply_damage(rt, rt.hp + 9999.0, 0, -1, 0.0, true)
	await _frames(2)
	ck(fb.banner_label.text.find("RED TOP TOWER DESTROYED") >= 0 and fb.banner_label.text.find("INNER BASE NOW ATTACKABLE") >= 0, "banner: %s" % fb.banner_label.text)
	fx_txt = ""
	for f in fb.map_view.fx:
		fx_txt += String(f["text"]) + " | "
	ck("tower_break" in Sfx.played and "base_open" in Sfx.played and fx_txt.find("INNER BASE EXPOSED") >= 0, "tower + base-open sounds and the base marker fire when the rule changes")
	# bursts at 4x never pile up
	for i in 40:
		fd.on_event({"type": "link_resolved", "link": 1, "card": "brace", "owner": 0, "text": "x", "target": {}, "units": [], "negated": false})
		fb.map_view.add_fx(Vector2(500, 500), "spam %d" % i, Color.WHITE)
	ck(fd.queue.size() <= MatchFeedback.MAX_QUEUE and fb.map_view.fx.size() <= BattleView3D.MAX_TEXT_FX, "effect queues are capped (%d strip, %d text)" % [fd.queue.size(), fb.map_view.fx.size()])
	# mute is real
	var was_muted := Sfx.muted
	fb._toggle_sound()
	ck(Sfx.muted != was_muted and AudioServer.is_bus_mute(0) == Sfx.muted and fb.sound_btn.text == ("Sound OFF" if Sfx.muted else "Sound ON"), "Sound button mutes / unmutes the master bus")
	fb._toggle_sound()
	ck(Sfx.muted == was_muted, "sound setting restored")
	ck(errs.count == 0, "no script errors in the match feedback flows" + ("" if errs.count == 0 else ": " + errs.last))
	fb.queue_free()
	await _frames(3)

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
	# presentation never touches the sim: the same match without any UI ends identically
	var hs := RDSim.new(RDData.load_default(), {"seed": 11})
	hs.controllers[1] = RDAI.new(1, "trapper", hs.data, 12)
	hs.submit({"type": "deploy", "team": 0, "lineup": RDSim.default_lineup(), "paths": {}})
	hs.controllers[0] = RDAI.new(0, "counter", hs.data, 11 + 77)
	var hg := 0
	while hs.phase != "over" and hg < 40000:
		hs.step()
		hg += 1
	ck(hs.state_hash() == sim2.state_hash() and hs.end_reason == sim2.end_reason and hs.tick == sim2.tick,
		"HUD + effects + sounds match == headless match (%s %s vs %s %s)" % [RDSim.fmt_time(hs.game_time), hs.end_reason, RDSim.fmt_time(sim2.game_time), sim2.end_reason])
	print("\nUI smoke: %d failure(s)" % fails.size())
	OS.remove_logger(errs)
	quit(1 if fails.size() > 0 else 0)
