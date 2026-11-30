extends Node
## App shell: Main Menu -> Deploy -> Battle, Tutorial (Deploy step -> scripted lessons) or Challenge.
## Direct links (?tutorial, ?challenge, ?quickstart, ?autopilot / --quickstart) skip the menu.
## Tutorial settings live only in the tutorial's own RDSim; normal matches always start from fresh settings.

var current: Control
var sim: RDSim
var tutorial_lineup: Dictionary = {}
var last_settings: Dictionary = {}   # the last normal match (Rematch / Change Deck / Lineup)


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
			"pause_mode": false, "seed": 12345, "seed_fixed": true, "autopilot": "--autopilot" in args})
	elif "--tutorial" in args or str(web.get("tutorial", "0")) in ["1", "true"]:
		show_tutorial_deploy()
	elif "--challenge" in args or str(web.get("challenge", "0")) in ["1", "true"]:
		start_challenge()
	elif not web_settings.is_empty():
		_start(web_settings)
	else:
		show_main_menu()


func _shot_later(path: String, seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("screenshot saved: ", path)
	get_tree().quit()


func _swap(c: Control) -> void:
	if current:
		current.queue_free()
	Sfx.stop_all()   # nothing from the previous screen keeps ringing (Retry / Rematch / Menu)
	current = c
	add_child(c)


func show_main_menu() -> void:
	var m := MainMenu.new()
	m.play_requested.connect(func(): show_prematch())
	m.tutorial_requested.connect(show_tutorial_deploy)
	m.challenge_requested.connect(start_challenge)
	_swap(m)


## prefill = last match settings for Change Deck / Lineup; Menu always opens a fresh Deploy screen.
func show_prematch(prefill: Dictionary = {}) -> void:
	var p := PrematchScreen.new()
	p.prefill = prefill.duplicate(true)
	p.confirmed.connect(_start)
	p.tutorial_requested.connect(show_tutorial_deploy)
	p.challenge_requested.connect(start_challenge)
	p.back_requested.connect(func(): if current == p: show_main_menu())
	_swap(p)


## Challenge "Break the Line": fixed squad, planning phase, two intended plans.
func start_challenge() -> void:
	var sc := ChallengeScenario.build()
	sim = sc["sim"]
	var b := BattleScreen.new()
	b.back_to_menu.connect(func(): if current == b: show_main_menu())
	_swap(b)
	b.start(sim, false)
	var d := ChallengeDirector.new()
	d.setup(b, sc)
	b.attach_tutorial(d)
	d.retry_requested.connect(func(): if current == b: start_challenge())
	d.menu_requested.connect(func(): if current == b: show_main_menu())
	d.play_match_requested.connect(func(): _start(normal_settings(RDSim.default_lineup())))


func show_tutorial_deploy() -> void:
	var p := PrematchScreen.new()
	p.tutorial_mode = true
	p.confirmed.connect(func(s: Dictionary):
		tutorial_lineup = s["lineup"]
		start_tutorial(TutorialScenario.STAGE_TRAP))
	p.skip_requested.connect(show_prematch)
	p.back_requested.connect(func(): if current == p: show_main_menu())
	_swap(p)


func start_tutorial(stage: int) -> void:
	if tutorial_lineup.is_empty():
		tutorial_lineup = RDSim.default_lineup()
	var sc := TutorialScenario.build(tutorial_lineup, stage)
	sim = sc["sim"]
	var b := BattleScreen.new()
	b.back_to_menu.connect(func(): if current == b: show_main_menu())
	_swap(b)
	b.start(sim, false)
	var d := TutorialDirector.new()
	d.setup(b, sc, stage)
	b.attach_tutorial(d)
	d.retry_requested.connect(start_tutorial)
	d.skip_requested.connect(show_prematch)
	d.menu_requested.connect(func(): if current == b: show_main_menu())
	d.challenge_requested.connect(start_challenge)
	d.play_match_requested.connect(func(): _start(normal_settings(tutorial_lineup)))


## Fresh default settings for a normal match (never inherits tutorial pause mode, seed or bot).
static func normal_settings(lineup: Dictionary) -> Dictionary:
	return {"lineup": lineup.duplicate(), "paths": {}, "personality": "counter", "max_chain_responses": 2,
		"pause_mode": false, "seed": randi_range(1, 99999), "seed_fixed": false, "autopilot": false}


## Same deck, lineup, build paths and bot options, fresh sim. New seed unless it was fixed.
func rematch() -> void:
	if last_settings.is_empty():
		show_prematch()
		return
	var s := last_settings.duplicate(true)
	if not bool(s.get("seed_fixed", false)):
		var old := int(s["seed"])
		while int(s["seed"]) == old:
			s["seed"] = randi_range(1, 99999)
	_start(s)


func _start(p_settings: Dictionary) -> void:
	var settings := p_settings.duplicate(true)
	last_settings = settings
	var data := RDData.load_default()
	# No "deck" in the settings (old links, --quickstart, Autopilot, Tutorial -> match) = legacy deck.
	sim = RDSim.new(data, {
		"seed": int(settings["seed"]),
		"max_chain_responses": int(settings["max_chain_responses"]),
		"pause_mode": bool(settings["pause_mode"]),
		"decks": [String(settings.get("deck", data.default_deck)), String(settings.get("ai_deck", data.default_deck))],
	})
	sim.controllers[1] = RDAI.new(1, String(settings["personality"]), data, int(settings["seed"]) + 1)
	var r := sim.submit({"type": "deploy", "team": 0, "lineup": settings["lineup"], "paths": settings["paths"]})
	if not r["ok"]:
		push_error(r["reason"])
	var b := BattleScreen.new()
	b.match_settings = settings
	b.back_to_menu.connect(func(): if current == b: show_main_menu())
	b.rematch_requested.connect(func(): if current == b: rematch())
	b.change_setup_requested.connect(func(): if current == b: show_prematch(last_settings))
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
