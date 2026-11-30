extends SceneTree
## Dev helper: average / worst FPS of a real BattleScreen at 1x (needs a window, not --headless).
##   godot --path <project> --resolution 1280x720 -s res://tools/fps_probe.gd [-- <seconds> <speed>]
## Runs an AI-vs-AI match (Blue autopilot) on the full HUD + 3D map + effects + sounds.

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var secs := float(args[0]) if args.size() > 0 else 30.0
	var spd := float(args[1]) if args.size() > 1 else 1.0
	var sim := RDSim.new(RDData.load_default(), {"seed": 1, "decks": ["siege", "crossing"]})
	sim.controllers[1] = RDAI.new(1, "counter", sim.data, 2)
	sim.submit({"type": "deploy", "team": 0, "lineup": RDSim.default_lineup(), "paths": {}})
	var b := BattleScreen.new()
	root.add_child(b)
	b.start(sim, true)
	b.speed = spd
	for i in 30:
		await process_frame
	var t0 := Time.get_ticks_usec()
	var last := t0
	var frames := 0
	var worst := 0.0
	var slow := 0
	while (Time.get_ticks_usec() - t0) / 1e6 < secs:
		await process_frame
		var now := Time.get_ticks_usec()
		var dt := (now - last) / 1e6
		last = now
		frames += 1
		worst = maxf(worst, dt)
		if dt > 1.0 / 30.0:
			slow += 1
	var el := (Time.get_ticks_usec() - t0) / 1e6
	print("FPS_PROBE renderer=%s size=%s speed=%.0fx secs=%.1f frames=%d avg_fps=%.1f worst_frame_ms=%.1f frames_over_33ms=%d game_time=%s fx=%d" % [
		RenderingServer.get_current_rendering_method(), str(root.size), spd, el, frames, frames / el, worst * 1000.0, slow,
		RDSim.fmt_time(sim.game_time), b.map_view.fx.size()])
	quit()
