extends Node
## App shell: Deploy screen -> Battle screen -> back. Owns the RDSim instance for a match.

var current: Control
var sim: RDSim


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	# Dev helper:  -- --shot <png path> <seconds>   saves a screenshot and quits.
	var si := args.find("--shot")
	if si >= 0 and si + 2 < args.size():
		_shot_later(args[si + 1], float(args[si + 2]))
	var web := WebHooks.query_params()
	var web_settings := WebHooks.settings_from_params(web)
	if "--quickstart" in args:
		_start({"lineup": RDSim.default_lineup(), "paths": {}, "personality": "counter", "max_chain_responses": 2,
			"pause_mode": false, "seed": 12345, "autopilot": "--autopilot" in args})
	elif not web_settings.is_empty():
		_start(web_settings)
	else:
		_show_prematch()


func _shot_later(path: String, seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("screenshot saved: ", path)
	get_tree().quit()


func _swap(c: Control) -> void:
	if current:
		current.queue_free()
	current = c
	add_child(c)


func _show_prematch() -> void:
	var p := PrematchScreen.new()
	p.confirmed.connect(_start)
	_swap(p)


func _start(settings: Dictionary) -> void:
	var data := RDData.load_default()
	sim = RDSim.new(data, {
		"seed": int(settings["seed"]),
		"max_chain_responses": int(settings["max_chain_responses"]),
		"pause_mode": bool(settings["pause_mode"]),
	})
	sim.controllers[1] = RDAI.new(1, String(settings["personality"]), data, int(settings["seed"]) + 1)
	var r := sim.submit({"type": "deploy", "team": 0, "lineup": settings["lineup"], "paths": settings["paths"]})
	if not r["ok"]:
		push_error(r["reason"])
	var b := BattleScreen.new()
	b.back_to_menu.connect(_show_prematch)
	_swap(b)
	b.start(sim, bool(settings["autopilot"]))
	var args := OS.get_cmdline_user_args()
	var sp := args.find("--speed")   # dev helper: -- --speed 16
	if sp >= 0 and sp + 1 < args.size():
		b.speed = float(args[sp + 1])
	var web_speed := WebHooks.speed_from_params(WebHooks.query_params())   # web: ?speed=4
	if web_speed >= 0.0:
		b.paused = web_speed == 0.0
		b.speed = maxf(web_speed, 0.25)
