extends SceneTree
## Dev helper: render screens at the window size and save PNGs (needs a rendering driver, not --headless).
##   godot --path <project> --resolution 1280x720 -s res://tools/shot_screens.gd -- <out_dir> <screen> [<screen> ...]
## screens: menu, deploy, deploy_legacy, battle, battle_chain, result

var out_dir := "user://"


func _initialize() -> void:
	_run.call_deferred()


func _shot(name: String) -> void:
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	var path := out_dir.path_join("shot_%s.png" % name)
	root.get_texture().get_image().save_png(path)
	print("saved ", path)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	for i in range(1, args.size()):
		var n := String(args[i])
		var node: Node = null
		match n:
			"menu":
				node = MainMenu.new()
			"deploy":
				node = PrematchScreen.new()
			"deploy_legacy":
				var p := PrematchScreen.new()
				p.prefill = {"lineup": {"knight": "mid", "vesper": "top", "archer": "bot", "lantern": "jungle"}, "paths": {}, "deck": "legacy",
					"ai_deck": "legacy", "personality": "counter", "max_chain_responses": 2, "pause_mode": false, "seed": 5, "seed_fixed": false}
				node = p
			"chain_demo", "tower_down":
				var sim2 := RDSim.new(RDData.load_default(), {"seed": 3, "spawn_waves": false, "spawn_jungle": false, "spawn_boss": false})
				sim2.quick_deploy()
				sim2.debug_advance(14.0)
				sim2.events = []
				if n == "chain_demo":
					sim2.debug_clear_hand(0)
					sim2.debug_clear_hand(1)
					var kn := sim2.combat.hero_unit(0, "knight")
					var rb := sim2.debug_give_card(1, "rift_burst")
					var br := sim2.debug_give_card(0, "brace")
					print(sim2.submit({"type": "play_card", "team": 1, "uid": rb, "target": {"pos": kn.pos}}))
					print(sim2.submit({"type": "play_card", "team": 0, "uid": br, "target": {"hero": kn.uid}}))
					for k in 400:
						sim2.step()
						if not sim2.cards.chain_active():
							break
				else:
					var tw := sim2.combat.tower(1, "mid")
					sim2.combat.apply_damage(tw, tw.hp + 5000.0, 0, -1, 0.0, true)
				var b2 := BattleScreen.new()
				root.add_child(b2)
				b2.start(sim2, false)
				b2.paused = true
				for k in (14 if n == "chain_demo" else 10):
					await process_frame
				await _shot(n)
				b2.queue_free()
				continue
			"battle", "battle_chain", "result", "battle_hover":
				var sim := RDSim.new(RDData.load_default(), {"seed": 3, "decks": ["siege", "crossing"]})
				sim.controllers[0] = RDAI.new(0, "trapper", sim.data, 5)
				sim.controllers[1] = RDAI.new(1, "counter", sim.data, 6)
				sim.quick_deploy()
				for k in (2400 if n != "battle_chain" else 1200):
					sim.step()
					if n == "battle_chain" and sim.cards.chain_active() and sim.cards.chain.size() >= 2:
						break
				sim.controllers[0] = null
				var b := BattleScreen.new()
				b.match_settings = {"seed": 3, "seed_fixed": false, "deck": "siege"}
				node = b
				root.add_child(b)
				b.start(sim, false)
				b.paused = true
				if n == "result":
					sim.end_match(0, "base_destroyed")
				if n == "battle_hover":
					for k in 4:
						await process_frame
					b._hover_card_uid = int(sim.players[0].hand[min(2, sim.players[0].hand.size() - 1)]["uid"])
				for k in 30:
					await process_frame
				await _shot(n)
				b.queue_free()
				continue
		if node:
			root.add_child(node)
			for k in 40:
				await process_frame
			await _shot(n)
			node.queue_free()
			await process_frame
	quit()
