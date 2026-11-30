class_name ChallengeDirector
extends BattleDirector
## Challenge "Break the Line" overlay. The battlefield is paused (planning phase) until the first
## accepted command; then the 55s clock runs. Win = any Red Outer Tower destroyed in time.
## The debrief names the plan actually used and reveals the face-down card afterwards.

signal retry_requested
signal menu_requested
signal play_match_requested

var bs: BattleScreen
var sim: RDSim
var sc: Dictionary
var result: String = ""          # "", "win", "timeout"
var plan: String = ""
var trap_fired_on_us := false
var breaker_hit_pin := false
var strike_hit := false

var _panel: PanelContainer
var _title: Label
var _body: Label
var _clock: Label
var _row_play: HBoxContainer
var _row_end: HBoxContainer
var _retry_btn: Button
var _menu_btn: Button
var _match_btn: Button
var _skip_btn: Button
var _mid_btn: Button
var _top_btn: Button


func setup(p_bs: BattleScreen, scenario: Dictionary) -> void:
	bs = p_bs
	sc = scenario
	sim = sc["sim"]
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	bs.paused = true
	force_highlight = Vector2i(1, int(sc["trap_slot"]))
	_build()


func _build() -> void:
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", UIKit.box(Color(0.05, 0.06, 0.09, 0.95), Color(1.0, 0.5, 0.3), 12, 2))
	_panel.position = Vector2(560, 56)
	_panel.custom_minimum_size = Vector2(820, 0)
	add_child(_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	_panel.add_child(v)
	_title = UIKit.label("CHALLENGE - BREAK THE LINE", 20, Color(1.0, 0.6, 0.4))
	v.add_child(_title)
	_body = UIKit.label("", 15, UIKit.TEXT)
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.custom_minimum_size = Vector2(800, 0)
	v.add_child(_body)
	_clock = UIKit.label("", 17, UIKit.GOLD)
	v.add_child(_clock)
	_row_play = HBoxContainer.new()
	_row_play.add_theme_constant_override("separation", 10)
	v.add_child(_row_play)
	_mid_btn = UIKit.button("Squad -> Mid", func(): _order_squad("mid"), Vector2(170, 38))
	_top_btn = UIKit.button("Squad -> Top", func(): _order_squad("top"), Vector2(170, 38))
	_skip_btn = UIKit.button("Leave challenge", func(): menu_requested.emit(), Vector2(170, 38))
	for b in [_mid_btn, _top_btn, _skip_btn]:
		b.add_theme_font_size_override("font_size", 15)
		_row_play.add_child(b)
	_row_end = HBoxContainer.new()
	_row_end.add_theme_constant_override("separation", 10)
	_row_end.visible = false
	v.add_child(_row_end)
	_retry_btn = UIKit.button("Retry", func(): retry_requested.emit(), Vector2(150, 40))
	_match_btn = UIKit.button("Play a real match", func(): play_match_requested.emit(), Vector2(210, 40))
	_menu_btn = UIKit.button("Back to menu", func(): menu_requested.emit(), Vector2(170, 40))
	for b in [_retry_btn, _match_btn, _menu_btn]:
		b.add_theme_font_size_override("font_size", 16)
		_row_end.add_child(b)
	var slot := int(sc["trap_slot"]) + 1
	_body.text = "Break ONE Red Outer Tower in %ds. Red's heroes are away; face-down pin %d guards the Mid Bridge.\nA: Backrow Breaker the pin, then Squad -> Mid.    B: Squad -> Top, then Mark for Siege + Siege Strike the Top tower." % [int(sc["time_limit"]), slot]


func _order_squad(lane: String) -> void:
	for uid in sim.combat.heroes[0]:
		if sim.unit_by_id[uid].alive:
			bs._submit({"type": "order_hero", "hero": uid, "assignment": lane})


func on_command_ok(_cmd: Dictionary) -> void:
	if result != "":
		return
	if not bool(sc.get("clock_started", false)):
		ChallengeScenario.start_clock(sc)
		bs.paused = false
		force_highlight = Vector2i(-1, -1)
		_body.visible = false   # collapse to one line so the Red towers stay visible


func on_event(e: Dictionary) -> void:
	match String(e["type"]):
		"trap_triggered":
			if int(e["team"]) == 1 and e["cause"] == "hero":
				trap_fired_on_us = true
		"link_resolved":
			if int(e["owner"]) == 0 and e["card"] == "backrow_breaker" and String(e["text"]).begins_with("destroys"):
				breaker_hit_pin = true
			if int(e["owner"]) == 0 and e["card"] == "siege_strike" and String(e["text"]).begins_with("deals"):
				strike_hit = true


func _process(_d: float) -> void:
	if sim == null:
		return
	if result == "":
		var st := ChallengeScenario.status(sc)
		if st == "":
			var started: bool = sc.get("clock_started", false)
			_clock.text = "Time left %.1fs%s" % [ChallengeScenario.time_left(sc), "" if started else "   - paused: the clock starts with your first order or card"]
			return
		_finish(st)


func _finish(st: String) -> void:
	result = st
	bs.paused = true
	_body.visible = true
	_row_play.visible = false
	_row_end.visible = true
	var hidden := sim.data.card_name(ChallengeScenario.TRAP_CARD)
	var used := ChallengeScenario.time_left(sc)
	if st == "win":
		plan = ChallengeScenario.plan_used(sc, trap_fired_on_us, breaker_hit_pin, strike_hit)
		_match_btn.visible = true
		match plan:
			"A":
				_title.text = "BREACHED - PLAN A  ***"
				_body.text = "Your Breaker removed the hidden card before anyone crossed (it was a %s). The squad pushed Mid with %.1fs to spare." % [hidden, used]
			"B":
				_title.text = "SIEGE ROUTE - PLAN B  ***"
				_body.text = "You went around the guarded bridge and Mark + Siege Strike broke the Top tower with %.1fs to spare. The hidden card was a %s - you never had to face it." % [used, hidden]
			"brute":
				_title.text = "TOWER DOWN - BUT RISKY  *"
				_body.text = "You crossed the guarded bridge blind and walked into Red's %s (a hero was rooted). It only worked because Red's heroes were away - next time Breaker it first or go around." % hidden
			_:
				_title.text = "TOWER DOWN  **"
				_body.text = "A Red tower fell with %.1fs to spare. Try the intended plans: Breaker the pin (A) or Mark + Siege Strike from Top (B)." % used
	else:
		_match_btn.visible = false
		_title.text = "OUT OF TIME"
		_body.text = "No Red tower fell in %ds. Orders alone are not enough: either clear the pin and push Mid (A), or go Top and add Mark + Siege Strike (B). The hidden card was a %s." % [int(sc["time_limit"]), hidden]
	_clock.text = ""


func telemetry_extra() -> Dictionary:
	return {"mode": "challenge", "challenge_result": result, "challenge_plan": plan,
		"challenge_time_left": snappedf(ChallengeScenario.time_left(sc), 0.1), "challenge_started": bool(sc.get("clock_started", false))}
