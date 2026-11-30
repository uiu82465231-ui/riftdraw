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
