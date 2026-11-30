class_name BattleScreen
extends Control
## Playable battlefield + HUD. Drives RDSim in fixed ticks, renders it, and turns player input
## into sim.submit() commands. Contains no game rules.

signal back_to_menu
signal rematch_requested
signal change_setup_requested

const ME := 0
const ENEMY := 1

var sim: RDSim
var speed: float = 1.0
var paused: bool = false
var acc: float = 0.0
var selected_uid: int = -1
var selected_mode: String = ""
var autopilot: RDAI = null
var saved_telemetry: bool = false

var map_view: BattleView3D
var hero_panels: Array = []
var hand_box: HBoxContainer
var deck_widget: HudWidgets.DeckWidget
var backrow_view: HudWidgets.BackrowView
var enemy_panel: HudWidgets.EnemyPanel
var chain_view: HudWidgets.ChainView
var log_label: RichTextLabel
var top_label: Label
var pass_btn: Button
var status_label: Label
var hint_label: Label
var toast_label: Label
var toast_t: float = 0.0
var banner_label: Label
var banner_t: float = 0.0
var respawn_panel: PanelContainer
var respawn_label: Label
var respawn_uid: int = -1
var result_panel: PanelContainer
var result_label: RichTextLabel   # full post-match report (collapsed under "Match details")
var result_title: Label
var result_reason: Label
var result_summary: Label
var result_note: Label
var rematch_btn: Button
var change_btn: Button
var result_menu_btn: Button
var details_btn: Button
## Settings this normal match was started with (empty for Tutorial / Challenge / tests):
## enables Rematch and Change Deck / Lineup on the result screen.
var match_settings: Dictionary = {}
var _post_choice_made: bool = false
var debug_panel: PanelContainer
var debug_label: Label
var debug_card_opt: OptionButton
var cap_btn: Button
var discard_label: Label
var hand_sig: String = ""
var debug_t: float = 0.0
var log_count: int = -1
var response_bar: HudWidgets.ResponseBar
var tutorial: BattleDirector = null   # TutorialDirector / ChallengeDirector
var _chain_sig: String = ""
var pressure_label: Label
var lethal_panel: PanelContainer
var lethal_label: Label
var card_preview: CardView.CardPreview
var feedback: MatchFeedback
var sound_btn: Button
var _hover_card_uid: int = -1
var _lethal_sig: String = ""
var _lethal_until: float = 0.0


## Optional tutorial overlay (TutorialDirector). Tutorial matches never write telemetry history.
func attach_tutorial(d: BattleDirector) -> void:
	tutorial = d
	saved_telemetry = true
	add_child(d)


func start(p_sim: RDSim, p_autopilot: bool) -> void:
	sim = p_sim
	if p_autopilot:
		autopilot = RDAI.new(ME, "counter", sim.data, sim.seed_value + 77)
		sim.controllers[ME] = autopilot
	_build()


# ================================================================== layout

func _build() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = UIKit.make_theme()
	var bg := ColorRect.new()
	bg.color = UIKit.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	# top bar
	top_label = UIKit.label("", 18)
	top_label.position = Vector2(14, 10)
	add_child(top_label)
	var x := 1360.0
	for sp in [["II", 0.0], ["1x", 1.0], ["2x", 2.0], ["4x", 4.0]]:
		var b := UIKit.button(sp[0], func(): _set_speed(sp[1]), Vector2(46, 32))
		b.position = Vector2(x, 6)
		add_child(b)
		x += 50.0
	pressure_label = UIKit.label("", 16, UIKit.GOLD)
	pressure_label.position = Vector2(700, 12)
	pressure_label.size = Vector2(650, 24)
	pressure_label.clip_text = true
	pressure_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(pressure_label)
	var dbg := UIKit.button("Debug (F3)", _toggle_debug, Vector2(110, 32))
	dbg.position = Vector2(x + 6, 6)
	add_child(dbg)
	var menu := UIKit.button("Menu", func(): back_to_menu.emit(), Vector2(80, 32))
	menu.position = Vector2(x + 124, 6)
	add_child(menu)
	sound_btn = UIKit.button("", _toggle_sound, Vector2(110, 32))
	sound_btn.position = Vector2(x + 210, 6)
	add_child(sound_btn)
	_update_sound_btn()

	# map
	map_view = BattleView3D.new()
	map_view.sim = sim
	map_view.my_team = ME
	map_view.position = Vector2(334, 48)
	map_view.size = Vector2(1252, 783)
	map_view.world_clicked.connect(_on_map_click)
	add_child(map_view)
	feedback = MatchFeedback.new()
	feedback.sim = sim
	feedback.view = map_view
	feedback.me = ME
	feedback.banner_cb = banner
	# bottom-right corner of the map (forest): clear of the Tutorial / Challenge panels, lanes, towers and the hand
	feedback.position = Vector2(1080, 626)
	feedback.size = Vector2(500, 72)
	feedback.visible = false
	add_child(feedback)

	# hero panels
	for i in sim.combat.heroes[ME].size():
		var hp := HudWidgets.HeroPanel.new()
		hp.position = Vector2(4, 48 + i * 197)
		hp.size = Vector2(326, 193)
		add_child(hp)
		hp.setup(sim, sim.combat.heroes[ME][i])
		hp.hero_clicked.connect(_on_hero_panel_clicked)
		hp.order.connect(func(uid, a): _submit({"type": "order_hero", "hero": uid, "assignment": a}))
		hp.hold.connect(func(uid): _submit({"type": "hold", "hero": uid, "seconds": 6.0}))
		hp.path_changed.connect(func(uid, idx): _submit({"type": "set_path", "hero": uid, "path": idx}))
		hero_panels.append(hp)

	# right column
	enemy_panel = HudWidgets.EnemyPanel.new()
	enemy_panel.sim = sim
	enemy_panel.position = Vector2(1592, 48)
	enemy_panel.size = Vector2(324, 300)
	enemy_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	enemy_panel.slot_clicked.connect(_on_enemy_slot_clicked)
	add_child(enemy_panel)
	chain_view = HudWidgets.ChainView.new()
	chain_view.sim = sim
	chain_view.position = Vector2(1592, 352)
	chain_view.size = Vector2(324, 260)
	chain_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(chain_view)
	log_label = RichTextLabel.new()
	log_label.position = Vector2(1592, 616)
	log_label.size = Vector2(324, 218)
	log_label.scroll_following = true
	log_label.add_theme_font_size_override("normal_font_size", 11)
	log_label.add_theme_stylebox_override("normal", UIKit.box(UIKit.PANEL, UIKit.BORDER, 10, 1))
	add_child(log_label)

	# bottom: discard / hint
	var info := PanelContainer.new()
	info.position = Vector2(4, 840)
	info.size = Vector2(326, 236)
	add_child(info)
	var iv := VBoxContainer.new()
	info.add_child(iv)
	discard_label = UIKit.label("", 13, UIKit.MUTED)
	iv.add_child(discard_label)
	hint_label = UIKit.label("", 12, UIKit.MUTED)
	hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint_label.custom_minimum_size = Vector2(300, 0)
	iv.add_child(hint_label)

	backrow_view = HudWidgets.BackrowView.new()
	backrow_view.sim = sim
	backrow_view.position = Vector2(336, 842)
	backrow_view.size = Vector2(900, 48)
	add_child(backrow_view)
	hand_box = HBoxContainer.new()
	hand_box.position = Vector2(336, 896)
	hand_box.size = Vector2(1086, 180)
	hand_box.add_theme_constant_override("separation", 6)
	add_child(hand_box)
	deck_widget = HudWidgets.DeckWidget.new()
	deck_widget.sim = sim
	deck_widget.position = Vector2(1430, 842)
	deck_widget.size = Vector2(158, 234)
	deck_widget.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(deck_widget)
	pass_btn = UIKit.button("PASS (Space)", _on_pass, Vector2(324, 64))
	pass_btn.position = Vector2(1592, 842)
	pass_btn.add_theme_font_size_override("font_size", 20)
	add_child(pass_btn)
	status_label = UIKit.label("", 13, UIKit.TEXT)
	status_label.position = Vector2(1596, 914)
	status_label.size = Vector2(318, 160)
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(status_label)

	response_bar = HudWidgets.ResponseBar.new()
	response_bar.sim = sim
	response_bar.my_team = ME
	response_bar.position = Vector2(336, 738)
	response_bar.size = Vector2(1086, 98)
	response_bar.pass_pressed.connect(_on_pass)
	add_child(response_bar)

	lethal_panel = PanelContainer.new()
	lethal_panel.add_theme_stylebox_override("panel", UIKit.box(Color(0.30, 0.04, 0.04, 0.96), UIKit.HP_RED, 10, 3))
	lethal_panel.position = Vector2(336, 652)
	lethal_panel.custom_minimum_size = Vector2(1086, 0)
	lethal_panel.visible = false
	lethal_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(lethal_panel)
	lethal_label = UIKit.label("", 16, Color(1, 0.85, 0.8))
	lethal_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lethal_panel.add_child(lethal_label)

	card_preview = CardView.CardPreview.new()
	card_preview.size = Vector2(300, 470)
	card_preview.visible = false
	card_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(card_preview)

	# overlays
	toast_label = UIKit.label("", 18, Color(1, 0.9, 0.6))
	toast_label.position = Vector2(334, 700)
	toast_label.size = Vector2(1252, 30)
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_label.add_theme_constant_override("outline_size", 6)
	toast_label.add_theme_color_override("font_outline_color", Color.BLACK)
	toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(toast_label)
	# thin strip at the top edge of the map: never over the towers, bridges or the hand
	banner_label = UIKit.label("", 26, Color.WHITE)
	banner_label.position = Vector2(334, 50)
	banner_label.size = Vector2(1252, 44)
	banner_label.add_theme_stylebox_override("normal", UIKit.box(Color(0.02, 0.03, 0.05, 0.72), Color(0, 0, 0, 0), 0, 0))
	banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner_label.add_theme_constant_override("outline_size", 10)
	banner_label.add_theme_color_override("font_outline_color", Color.BLACK)
	banner_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(banner_label)

	respawn_panel = PanelContainer.new()
	respawn_panel.add_theme_stylebox_override("panel", UIKit.box(UIKit.PANEL, UIKit.TEAL, 12, 2))
	respawn_panel.position = Vector2(700, 60)
	respawn_panel.visible = false
	add_child(respawn_panel)
	var rv := VBoxContainer.new()
	rv.alignment = BoxContainer.ALIGNMENT_CENTER
	respawn_panel.add_child(rv)
	respawn_label = UIKit.label("CHOOSE RESPAWN LANE", 20, UIKit.TEAL)
	respawn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rv.add_child(respawn_label)
	var rh := HBoxContainer.new()
	rh.alignment = BoxContainer.ALIGNMENT_CENTER
	rv.add_child(rh)
	for ln in ["top", "mid", "bot"]:
		rh.add_child(UIKit.button(ln.to_upper(), func(): _respawn(ln), Vector2(150, 44)))
	var rn := UIKit.label("Spawns behind that lane's Outer Tower - or at the Inner Base if the tower has fallen.", 12, UIKit.MUTED)
	rv.add_child(rn)

	result_panel = PanelContainer.new()
	result_panel.add_theme_stylebox_override("panel", UIKit.box(Color(0.08, 0.09, 0.12, 0.97), UIKit.GOLD, 14, 3))
	result_panel.position = Vector2(340, 70)
	result_panel.custom_minimum_size = Vector2(1240, 0)
	result_panel.visible = false
	add_child(result_panel)
	var resv := VBoxContainer.new()
	resv.add_theme_constant_override("separation", 10)
	result_panel.add_child(resv)
	result_title = UIKit.label("", 56, UIKit.GOLD)
	result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	resv.add_child(result_title)
	result_reason = UIKit.label("", 22, UIKit.TEXT)
	result_reason.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	result_reason.custom_minimum_size = Vector2(1220, 0)
	resv.add_child(result_reason)
	result_summary = UIKit.label("", 15, UIKit.MUTED)
	result_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	resv.add_child(result_summary)
	var brow := HBoxContainer.new()
	brow.alignment = BoxContainer.ALIGNMENT_CENTER
	brow.add_theme_constant_override("separation", 18)
	resv.add_child(brow)
	rematch_btn = UIKit.button("REMATCH", func(): _post_choice(rematch_requested), Vector2(340, 64))
	rematch_btn.add_theme_font_size_override("font_size", 26)
	rematch_btn.add_theme_stylebox_override("normal", UIKit.box(Color(0.45, 0.25, 0.12), UIKit.GOLD, 10, 2))
	brow.add_child(rematch_btn)
	change_btn = UIKit.button("CHANGE DECK / LINEUP", func(): _post_choice(change_setup_requested), Vector2(340, 64))
	change_btn.add_theme_font_size_override("font_size", 20)
	brow.add_child(change_btn)
	result_menu_btn = UIKit.button("MENU", func(): _post_choice(back_to_menu), Vector2(180, 64))
	result_menu_btn.add_theme_font_size_override("font_size", 20)
	brow.add_child(result_menu_btn)
	result_note = UIKit.label("", 13, UIKit.MUTED)
	result_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	resv.add_child(result_note)
	details_btn = UIKit.button("Match details  >", _toggle_details, Vector2(0, 34))
	resv.add_child(details_btn)
	result_label = RichTextLabel.new()
	result_label.bbcode_enabled = true
	result_label.scroll_active = true
	result_label.custom_minimum_size = Vector2(1220, 500)
	result_label.add_theme_font_size_override("normal_font_size", 14)
	result_label.add_theme_font_size_override("bold_font_size", 14)
	result_label.visible = false
	resv.add_child(result_label)

	_build_debug()


func _build_debug() -> void:
	debug_panel = PanelContainer.new()
	debug_panel.add_theme_stylebox_override("panel", UIKit.box(Color(0.06, 0.06, 0.09, 0.95), UIKit.PURPLE, 10, 2))
	debug_panel.position = Vector2(1236, 54)
	debug_panel.custom_minimum_size = Vector2(346, 0)
	debug_panel.visible = false
	add_child(debug_panel)
	var v := VBoxContainer.new()
	debug_panel.add_child(v)
	v.add_child(UIKit.label("DEBUG & TELEMETRY", 16, UIKit.PURPLE))
	debug_label = UIKit.label("", 12)
	debug_label.custom_minimum_size = Vector2(330, 0)
	debug_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(debug_label)
	cap_btn = UIKit.button("", _toggle_cap)
	v.add_child(cap_btn)
	var row := HBoxContainer.new()
	v.add_child(row)
	debug_card_opt = OptionButton.new()
	debug_card_opt.focus_mode = Control.FOCUS_NONE
	for cid in sim.data.card_order:
		debug_card_opt.add_item(sim.data.card_name(cid))
	row.add_child(debug_card_opt)
	row.add_child(UIKit.button("Give card", func():
		sim.debug_give_card(ME, sim.data.card_order[debug_card_opt.selected])))
	var row2 := HBoxContainer.new()
	v.add_child(row2)
	row2.add_child(UIKit.button("+500 gold", func(): sim.combat.give_gold(ME, 500.0)))
	row2.add_child(UIKit.button("+1 Lv all", func():
		for uid in sim.combat.heroes[ME]:
			var u: RDUnit = sim.unit_by_id[uid]
			sim.combat.set_level(u, u.level + 1)))
	row2.add_child(UIKit.button("Reveal AI", func(): enemy_panel.debug_reveal = not enemy_panel.debug_reveal))
	var row3 := HBoxContainer.new()
	v.add_child(row3)
	row3.add_child(UIKit.button("Autopilot Blue", _toggle_autopilot))
	row3.add_child(UIKit.button("Spawn boss", func():
		if sim.combat.boss() == null:
			sim.combat.spawn_boss_unit()))
	row3.add_child(UIKit.button("Zones", func(): map_view.show_zones = not map_view.show_zones))


# ================================================================== loop

func _process(delta: float) -> void:
	if sim == null:
		return
	if not paused and sim.phase != "over":
		acc += delta * speed
		var n := 0
		while acc >= sim.tick_seconds and n < 16:
			sim.step()
			acc -= sim.tick_seconds
			n += 1
		if n >= 16:
			acc = 0.0
	_drain_events()
	_refresh(delta)
	WebHooks.tick(sim, delta, speed, paused, tutorial.telemetry_extra() if tutorial else {"mode": "match"})


func _set_speed(s: float) -> void:
	if s <= 0.0:
		paused = not paused
	else:
		paused = false
		speed = s


func _toggle_debug() -> void:
	debug_panel.visible = not debug_panel.visible


func _toggle_cap() -> void:
	sim.max_chain_responses = 3 if sim.max_chain_responses == 2 else 2


func _toggle_sound() -> void:
	Sfx.set_muted(not Sfx.muted)
	_update_sound_btn()


func _update_sound_btn() -> void:
	sound_btn.text = "Sound OFF" if Sfx.muted else "Sound ON"


func _toggle_autopilot() -> void:
	if sim.controllers[ME] == null:
		autopilot = RDAI.new(ME, "counter", sim.data, sim.seed_value + 77)
		autopilot.deployed = true
		sim.controllers[ME] = autopilot
		toast("Autopilot ON - Blue is played by the Counter AI")
	else:
		sim.controllers[ME] = null
		autopilot = null
		toast("Autopilot OFF")


# ================================================================== input

func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var k: int = event.keycode
	if k >= KEY_1 and k <= KEY_7:
		var idx := k - KEY_1
		var hand: Array = sim.players[ME].hand
		if idx < hand.size():
			_on_card_clicked(int(hand[idx]["uid"]))
	elif k == KEY_SPACE:
		_on_pass()
	elif k == KEY_ESCAPE:
		_cancel_target()
	elif k == KEY_F3:
		_toggle_debug()
	elif k == KEY_P:
		paused = not paused


## Deck Out guard: a play / relief that completes Draw Progress 2/2 with an empty deck loses the
## match on the spot. The first attempt only warns; the same command again within 6s confirms.
func _guard_lethal(cmd: Dictionary) -> bool:
	var t := String(cmd.get("type", ""))
	if t != "play_card" and t != "relief_discard":
		return false
	cmd["team"] = ME
	var risk: Dictionary = sim.cards.draw_risk(ME)
	if not risk["next_play_loses"]:
		if risk["next_play_empties"]:
			toast("This play draws your LAST card - your deck will be empty")
		return false
	var sig := str(cmd)
	var now := Time.get_ticks_msec() / 1000.0
	if sig == _lethal_sig and now < _lethal_until:
		_lethal_sig = ""
		lethal_panel.visible = false
		return false
	_lethal_sig = sig
	_lethal_until = now + 6.0
	lethal_label.text = "DECK OUT WARNING: this completes Draw Progress 2/2 and forces a draw from your EMPTY deck - you lose immediately.\nRepeat the same action within 6s to confirm, or press Esc to cancel."
	lethal_panel.visible = true
	return true


func _submit(cmd: Dictionary, lethal_confirmed: bool = false) -> Dictionary:
	cmd["team"] = ME
	if not lethal_confirmed and _guard_lethal(cmd):
		return RDSim.fail("Confirm the Deck Out warning")
	if tutorial:
		var why := tutorial.filter_command(cmd)
		if why != "":
			toast(why)
			return RDSim.fail(why)
	var r := sim.submit(cmd)
	if not r["ok"]:
		toast(r["reason"])
	elif tutorial:
		tutorial.on_command_ok(cmd)
	return r


func _on_card_clicked(uid: int) -> void:
	if sim.phase != "battle":
		return
	if selected_uid == uid:
		_cancel_target()
		return
	var chk := sim.cards.can_play(ME, uid)
	if not chk["ok"]:
		toast(chk["reason"])
		return
	var pl: RDPlayer = sim.players[ME]
	var def: Dictionary = sim.data.cards[pl.hand[pl.hand_index(uid)]["id"]]
	if tutorial:
		var why := tutorial.filter_select(String(def["id"]))
		if why != "":
			toast(why)
			return
	selected_uid = uid
	selected_mode = String(def["target"])
	map_view.target_mode = selected_mode
	map_view.target_radius = float(def.get("radius", 0))
	map_view.structure_card = String(def["id"]) if selected_mode == "enemy_structure" else ""
	enemy_panel.targeting = selected_mode == "enemy_backrow"
	for hp in hero_panels:
		hp.targetable = selected_mode == "ally_hero"


func _on_card_right_clicked(uid: int) -> void:
	var r := _submit({"type": "relief_discard", "uid": uid})
	if r["ok"]:
		toast("Dead Hero Relief: card discarded, +1 Draw Progress")


func _cancel_target() -> void:
	_lethal_sig = ""
	if lethal_panel:
		lethal_panel.visible = false
	selected_uid = -1
	selected_mode = ""
	map_view.target_mode = ""
	map_view.structure_card = ""
	enemy_panel.targeting = false
	for hp in hero_panels:
		hp.targetable = false


func _play_selected(target: Dictionary) -> void:
	var uid := selected_uid
	var cmd := {"type": "play_card", "uid": uid, "target": target}
	if _guard_lethal(cmd):
		return   # keep the selection: clicking the same target again confirms
	_cancel_target()
	_submit(cmd, true)


func _on_map_click(world: Vector2, button: int) -> void:
	if button == MOUSE_BUTTON_RIGHT:
		_cancel_target()
		return
	if button != MOUSE_BUTTON_LEFT:
		return
	match selected_mode:
		"":
			var u := map_view.pick_unit(world, func(x): return x.kind == "hero" and x.team == ME)
			map_view.selected_hero_uid = u.uid if u else -1
		"area":
			_play_selected({"pos": world})
		"ally_hero", "enemy_hero":
			var want := ME if selected_mode == "ally_hero" else ENEMY
			var u := map_view.pick_unit(world, func(x): return x.kind == "hero" and x.team == want)
			if u:
				_play_selected({"hero": u.uid})
			else:
				toast("Click a %s hero." % ("friendly" if want == ME else "enemy"))
		"bridge":
			var b := map_view.pick_bridge(world)
			if b >= 0:
				_play_selected({"bridge": b})
			else:
				toast("Click a bridge or ford.")
		"enemy_backrow":
			var slot := map_view.pick_pin(world, ENEMY)
			if slot >= 0:
				_play_selected({"slot": slot})
			else:
				toast("Click an enemy Backrow pin (or a slot in the enemy panel).")
		"enemy_structure":
			var s := map_view.pick_unit(world, func(x): return x.is_structure() and x.team == ENEMY, 50.0)
			if s:
				_play_selected({"unit": s.uid})
			else:
				toast("Click an enemy Tower or Base.")


func _on_hero_panel_clicked(uid: int) -> void:
	if selected_mode == "ally_hero":
		_play_selected({"hero": uid})
	else:
		map_view.selected_hero_uid = uid


func _on_enemy_slot_clicked(slot: int) -> void:
	if selected_mode == "enemy_backrow":
		_play_selected({"slot": slot})


func _on_pass() -> void:
	if sim.cards.chain_active() and sim.cards.priority == ME:
		_submit({"type": "pass"})


func _respawn(lane: String) -> void:
	if respawn_uid >= 0:
		_submit({"type": "respawn", "hero": respawn_uid, "lane": lane})


# ================================================================== feedback

func toast(msg: String) -> void:
	toast_label.text = msg
	toast_t = 2.6


func banner(msg: String, col: Color = Color.WHITE) -> void:
	banner_label.text = msg
	banner_label.add_theme_color_override("font_color", col)
	banner_t = 2.2


func _event_pos(e: Dictionary) -> Vector2:
	var t: Dictionary = e.get("target", {})
	if t.has("pos"):
		return t["pos"]
	for key in ["hero", "unit"]:
		if t.has(key):
			var u := sim.unit(int(t[key]))
			if u:
				return u.pos
	if t.has("slot") and t.has("team"):
		var tr = sim.players[int(t["team"])].backrow[int(t["slot"])]
		if tr != null:
			return sim.map.bridges[int(tr["bridge"])]["pos"]
	return Vector2(800, 500)


func _drain_events() -> void:
	var evs: Array = sim.events
	sim.events = []
	for e in evs:
		if tutorial:
			tutorial.on_event(e)
		feedback.on_event(e)   # sounds, map effects, Resolving strip (presentation only)
		match String(e["type"]):
			"chain_resolved":
				chain_view.last_log = e["log"]
			"trap_triggered":
				banner("TRAP! %s" % sim.data.card_name(e["card"]), Color(1, 0.9, 0.4))
			"chain_open":
				if not sim.pause_mode:
					toast("Chain opened - Tactical Slow")
			"trap_set":
				if int(e["team"]) == ENEMY:
					toast("Enemy Set a face-down card: slot %d -> %s" % [int(e["slot"]) + 1, sim.map.bridges[int(e["bridge"])]["name"]])
			"hero_killed":
				var u := sim.unit(int(e["uid"]))
				if u:
					map_view.add_fx(u.pos, "SLAIN", UIKit.HP_RED, 1.6, 20)
				if float(e.get("bounty", 0.0)) > 0.0:
					toast("Comeback bounty +%d gold!" % int(e["bounty"]))
			"level_up":
				var u := sim.unit(int(e["uid"]))
				if u and u.team == ME:
					if int(e["level"]) == 6:
						map_view.add_fx(u.pos, "LV.6 - SKILL 2 UNLOCKED!", UIKit.GOLD, 2.4, 20)
					else:
						map_view.add_fx(u.pos, "Lv.%d" % int(e["level"]), UIKit.GOLD, 1.2, 14)
			"round":
				banner("ROUND %d - both players draw 1" % int(e["round"]), UIKit.TEAL)
			"draw":
				if int(e["team"]) == ME and e["reason"] == "bonus":
					toast("+1 card (Play 2 -> Draw 1)")
			"burn":
				if int(e["team"]) == ME:
					toast("Hand full (7) - drawn %s discarded" % sim.data.card_name(e["card"]))
			"boss_spawn":
				banner("THE RIFT WARDEN AWAKENS (North Ford)", UIKit.PURPLE)
			"boss_killed":
				banner("%s TAKES THE BOSS BUFF (%ds)" % [RDSim.team_name(int(e["team"])).to_upper(), int(sim.data.waves["boss"]["buff"]["duration"])], UIKit.team_color(int(e["team"])))
			"tower_destroyed":
				var exposed := "  -  INNER BASE NOW ATTACKABLE" if sim.combat.base_vulnerable(int(e["team"])) else ""
				banner("%s %s TOWER DESTROYED%s" % [RDSim.team_name(int(e["team"])).to_upper(), String(e["lane"]).to_upper(), exposed], UIKit.team_color(1 - int(e["team"])))
			"deck_out":
				banner("%s DECKED OUT!" % RDSim.team_name(int(e["team"])).to_upper(), UIKit.HP_RED)
			"respawned":
				var u := sim.unit(int(e["uid"]))
				if u:
					map_view.add_fx(u.pos, "RESPAWN%s" % (" (Inner Base)" if e["at_base"] else ""), UIKit.TEAL, 1.6, 15)
			"match_over":
				_show_result()


func _show_result() -> void:
	if not saved_telemetry:
		saved_telemetry = true
		var s := sim.telemetry.summary(sim)
		s["human"] = autopilot == null
		RDTelemetry.append_history(s)
	result_title.text = PostMatch.headline(sim, ME)
	result_title.add_theme_color_override("font_color", PostMatch.headline_color(sim, ME))
	result_reason.text = PostMatch.reason_text(sim)
	result_summary.text = PostMatch.summary_line(sim)
	result_label.text = PostMatch.build(sim, ME)
	result_label.visible = false
	details_btn.text = "Match details  >"
	var normal := not match_settings.is_empty() and tutorial == null
	rematch_btn.visible = normal
	change_btn.visible = normal
	if normal:
		var fixed := bool(match_settings.get("seed_fixed", false))
		result_note.text = "Rematch = same deck, lineup, build paths and bot options with %s.   Change Deck / Lineup = back to Deploy with these choices filled in." % (
			"the same fixed seed %d" % int(match_settings.get("seed", 0)) if fixed else "a new random seed")
	else:
		result_note.text = ""
	lethal_panel.visible = false
	_cancel_target()
	result_panel.visible = true


func _toggle_details() -> void:
	result_label.visible = not result_label.visible
	details_btn.text = "Match details  v" if result_label.visible else "Match details  >"


## Result-screen buttons fire once: a rapid double-click never starts two matches.
func _post_choice(sig: Signal) -> void:
	if _post_choice_made:
		return
	_post_choice_made = true
	sig.emit()


# ================================================================== refresh

func _refresh(delta: float) -> void:
	var me: RDPlayer = sim.players[ME]
	var buff := "   BOSS BUFF %ds" % int(me.boss_buff_until - sim.game_time) if sim.combat.has_boss_buff(ME) else ""
	top_label.text = "RIFTDRAW   %s   Round %d (next draw %ds)   Gold %d%s   %s%s" % [
		RDSim.fmt_time(sim.game_time), sim.round_num, int(ceil(sim.round_time_left())), int(me.gold), buff,
		"PAUSED" if paused else "x%d" % int(speed), "   AUTOPILOT" if autopilot != null else ""]
	discard_label.text = "Played / Discard: %d     Relief: %s" % [me.discard.size(), "available" if sim.cards.relief_available(ME) else ("used" if me.relief_round == sim.round_num else "-")]
	_refresh_chain_state()
	var press: Array = UIKit.deck_pressure(sim, ME)
	pressure_label.text = String(press[0][0]) if not press.is_empty() else ""
	if not press.is_empty():
		pressure_label.add_theme_color_override("font_color", press[0][1])
	if lethal_panel.visible and Time.get_ticks_msec() / 1000.0 > _lethal_until:
		lethal_panel.visible = false
		_lethal_sig = ""
	_refresh_hand()
	_refresh_chain_controls()
	_refresh_pin_links()
	_refresh_respawn()
	toast_t -= delta
	toast_label.visible = toast_t > 0.0
	banner_t -= delta
	banner_label.visible = banner_t > 0.0
	banner_label.modulate.a = clampf(banner_t, 0.0, 1.0)
	if sim.log_lines.size() != log_count:
		log_count = sim.log_lines.size()
		log_label.text = "\n".join(sim.log_lines.slice(maxi(0, sim.log_lines.size() - 40)))
	debug_t -= delta
	if debug_panel.visible and debug_t <= 0.0:
		debug_t = 0.25
		_refresh_debug()


## When the window times out, priority flips, or the Chain ends, drop any half-made selection.
func _refresh_chain_state() -> void:
	var c := sim.cards
	var sig := "%d|%d|%d|%s" % [c.chain_id, c.chain.size(), c.priority, str(c.chain_active())]
	if sig != _chain_sig:
		_chain_sig = sig
		if selected_uid >= 0:
			_cancel_target()


## Pin <-> Backrow linking, both directions: hovering either side highlights its partner.
func _refresh_pin_links() -> void:
	var hl := Vector2i(-1, -1)
	if map_view.hover_pin.x >= 0:
		hl = map_view.hover_pin
	elif backrow_view.hover_slot >= 0:
		hl = Vector2i(ME, backrow_view.hover_slot)
	elif enemy_panel.hover_slot >= 0:
		hl = Vector2i(ENEMY, enemy_panel.hover_slot)
	elif tutorial and tutorial.force_highlight.x >= 0:
		hl = tutorial.force_highlight
	if hl.x >= 0 and sim.players[hl.x].backrow[hl.y] == null:
		hl = Vector2i(-1, -1)
	map_view.highlight_pin = hl
	backrow_view.highlight_slot = hl.y if hl.x == ME else -1
	enemy_panel.highlight_slot = hl.y if hl.x == ENEMY else -1


func _refresh_hand() -> void:
	var me: RDPlayer = sim.players[ME]
	var sig := ""
	for c in me.hand:
		sig += str(c["uid"]) + ","
	if sig != hand_sig:
		hand_sig = sig
		for ch in hand_box.get_children():
			ch.queue_free()
		var i := 0
		for c in me.hand:
			var cv := CardView.new()
			cv.setup(int(c["uid"]), String(c["id"]), sim.data.cards[c["id"]])
			cv.hotkey = str(i + 1)
			cv.clicked.connect(_on_card_clicked)
			cv.right_clicked.connect(_on_card_right_clicked)
			cv.hovered.connect(_on_card_hovered)
			hand_box.add_child(cv)
			i += 1
		if me.hand_index(selected_uid) < 0:
			_cancel_target()
	for cv in hand_box.get_children():
		if cv.is_queued_for_deletion():
			continue
		var cvv: CardView = cv
		cvv.playable = sim.cards.can_play(ME, cvv.uid)["ok"]
		cvv.selected = cvv.uid == selected_uid
		var h := String(cvv.def.get("hero", ""))
		cvv.relief_ok = h != "" and not sim.combat.hero_alive(ME, h) and sim.cards.relief_available(ME)
		cvv.tutorial_glow = tutorial != null and tutorial.glow_card_id == cvv.card_id
		cvv.queue_redraw()


func _refresh_chain_controls() -> void:
	var c := sim.cards
	var my_window := c.chain_active() and c.priority == ME
	pass_btn.disabled = not my_window
	pass_btn.text = "PASS (Space)  %.1fs" % c.window_left if my_window and c.auto_pass_left < 0.0 else "PASS (Space)"
	var lines: Array = []
	if selected_mode != "":
		lines.append("TARGETING: " + {"area": "click an area on the map", "ally_hero": "click a friendly hero (map or left panel)",
			"enemy_hero": "click an enemy hero", "bridge": "click a bridge/ford to Set the trap",
			"enemy_backrow": "click an enemy Backrow pin or slot", "enemy_structure": "click an enemy Tower/Base"}.get(selected_mode, selected_mode) + "  (Esc / right-click cancels)")
	if my_window:
		if c.auto_pass_left >= 0.0:
			lines.append("No legal response - auto-passing...")
		else:
			lines.append("YOUR RESPONSE WINDOW: play a Response / Removal card or Pass.")
	elif c.chain_active():
		lines.append("Enemy is deciding on a response...")
	status_label.text = "\n".join(lines)
	var names: Array = []
	if my_window:
		for cv in hand_box.get_children():
			if not cv.is_queued_for_deletion() and (cv as CardView).playable:
				names.append(String((cv as CardView).def["name"]))
	response_bar.playable_names = names
	response_bar.targeting_text = "" if selected_mode == "" else {"area": "Click an area on the map", "ally_hero": "Click a friendly hero (map or left panel)",
		"enemy_hero": "Click an enemy hero", "bridge": "Click a glowing bridge / ford to Set the trap",
		"enemy_backrow": "Click an enemy pin on the map or an enemy Backrow slot (right panel)",
		"enemy_structure": "Click an enemy Tower / Base"}.get(selected_mode, selected_mode) + "   (Esc / right-click cancels)"
	var sel_i: int = sim.players[ME].hand_index(selected_uid)
	if sel_i >= 0:
		var sd: Dictionary = sim.data.cards[sim.players[ME].hand[sel_i]["id"]]
		hint_label.text = "SELECTED: %s  (%s)\n%s" % [sd["name"], UIKit.card_type_label(String(sd["type"])), sd.get("text", "")]
		hint_label.add_theme_color_override("font_color", UIKit.TEXT)
	else:
		hint_label.text = "Click a card, then its target. Keys 1-7 select cards, Space passes, P pauses. Hero Commands need their hero alive (8s per-hero cooldown). Traps are Set on a bridge/ford (1 per bridge). Right-click a dead hero's card for Relief (+1, once per Round)."
		hint_label.add_theme_color_override("font_color", UIKit.MUTED)
	_refresh_card_preview()


func _on_card_hovered(uid: int, on: bool) -> void:
	if on:
		_hover_card_uid = uid
	elif _hover_card_uid == uid:
		_hover_card_uid = -1


## Hover = full card above the hand (never while targeting: the map must stay clear).
func _refresh_card_preview() -> void:
	var i: int = sim.players[ME].hand_index(_hover_card_uid)
	if i < 0 or selected_mode != "" or result_panel.visible:
		card_preview.visible = false
		return
	var cid := String(sim.players[ME].hand[i]["id"])
	var cp: Dictionary = sim.cards.can_play(ME, _hover_card_uid)
	var note := "" if cp["ok"] else "Can't play now: " + String(cp.get("reason", ""))
	for cv in hand_box.get_children():
		if cv is CardView and (cv as CardView).uid == _hover_card_uid:
			card_preview.position = Vector2(clampf((cv as Control).global_position.x - 75.0, 336.0, 1586.0 - card_preview.size.x), 896.0 - card_preview.size.y - 6.0)
	card_preview.show_card(sim.data.cards[cid], note)


func _refresh_respawn() -> void:
	respawn_uid = -1
	for uid in sim.combat.heroes[ME]:
		var u: RDUnit = sim.unit_by_id[uid]
		if not u.alive and u.awaiting_respawn:
			respawn_uid = uid
			var left := float(sim.bal["respawn_auto_pick_seconds"]) - (sim.game_time - u.awaiting_since)
			respawn_label.text = "%s READY - CHOOSE RESPAWN LANE  (auto %.0fs)" % [sim.data.hero_name(u.def_id).to_upper(), maxf(0.0, left)]
			break
	respawn_panel.visible = respawn_uid >= 0 and autopilot == null and sim.phase == "battle"


func _refresh_debug() -> void:
	var tl := sim.telemetry
	var agg := RDTelemetry.aggregate(RDTelemetry.load_history())
	var ai_note := ""
	var red_ai = sim.controllers[ENEMY]
	if red_ai != null:
		ai_note = "Red AI: %s   last bridge call: %s" % [red_ai.personality, red_ai.last_decision_note]
	debug_label.text = "Match %s   tick %d   seed %d\nTactical Slow: %.1f%% of ticks\nChains %d   windows %d   window timeouts %d\nTraps set %d   triggered %d   destroyed before trigger %d (%.0f%%)\nFirst boss team: %s   boss kills %s\nHero kills %s   towers destroyed %s\nDecks B/R: %d / %d   bonus draws %d / %d\n%s\n\nHISTORY (%d matches): avg %s, first-boss team win rate %s, avg slow %.1f%%, traps destroyed %.0f%%" % [
		RDSim.fmt_time(sim.game_time), sim.tick, sim.seed_value, tl.slow_pct(), tl.chains_opened, tl.windows_opened, tl.window_timeouts,
		tl.traps_set, tl.traps_triggered, tl.traps_destroyed_untriggered, tl.trap_destroyed_pct(),
		"-" if tl.first_boss_team < 0 else RDSim.team_name(tl.first_boss_team), str(tl.boss_kills), str(tl.hero_kills), str(tl.towers_destroyed),
		sim.players[0].deck.size(), sim.players[1].deck.size(), sim.players[0].bonus_draws, sim.players[1].bonus_draws, ai_note,
		agg["matches"], RDSim.fmt_time(float(agg["avg_duration"])),
		"n/a" if float(agg["first_boss_win_rate"]) < 0.0 else "%.0f%%" % float(agg["first_boss_win_rate"]),
		float(agg["avg_slow_pct"]), float(agg["trap_destroyed_pct"])]
	cap_btn.text = "Chain cap: 1 + %d responses  (toggle 2 / 3)" % sim.max_chain_responses
