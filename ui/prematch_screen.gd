class_name PrematchScreen
extends Control
## Start + Deploy screen. Pick a lane per hero and Confirm Lineup to play, or start the optional
## Tutorial. Build Paths, Seed, Chain Cap, pacing, bot personality and spectating live under Advanced.
## tutorial_mode = Tutorial step 1/5: choose the Knight's lane only, others use recommended lanes.
## Normal mode: pick one of the deck presets (Siege / Crossing Control) under the map.
## prefill = settings of the last match (Change Deck / Lineup): deck, lineup, paths and Advanced
## options come back as they were; the seed is kept only if it was fixed (Advanced / URL).

signal confirmed(settings: Dictionary)
signal tutorial_requested
signal challenge_requested
signal skip_requested
signal back_requested

const LANES := ["top", "mid", "bot", "jungle"]

var tutorial_mode: bool = false
var prefill: Dictionary = {}
var deck_id: String = "siege"
var deck_buttons: Dictionary = {}   # deck id -> Button
var ai_deck_opt: OptionButton
var _ai_deck_ids: Array = []
var _initial_seed: int = 0
var _seed_fixed_in: bool = false
var _confirmed: bool = false
var data: RDData
var preview_sim: RDSim
var map_view: MapView
var lineup := {"knight": "top", "vesper": "mid", "archer": "bot", "lantern": "jungle"}
var paths := {"knight": 0, "vesper": 0, "archer": 0, "lantern": 0}
var ai_opt: OptionButton
var cap_opt: OptionButton
var mode_opt: OptionButton
var seed_box: SpinBox
var auto_check: CheckBox
var path_labels: Dictionary = {}
var path_rows: Array = []
var advanced_box: Control
var advanced_btn: Button
var confirm_btn: Button
var lane_buttons: Dictionary = {}


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = UIKit.make_theme()
	data = RDData.load_default()
	preview_sim = RDSim.new(data, {"seed": 1, "spawn_waves": false})
	if tutorial_mode:
		lineup["knight"] = ""
	elif not prefill.is_empty():
		for hid in prefill.get("lineup", {}):
			lineup[hid] = String(prefill["lineup"][hid])
		for hid in prefill.get("paths", {}):
			paths[hid] = int(prefill["paths"][hid])
		# Back from a legacy (Standard) match: keep Standard as the current deck - it is shown as a
		# third card only in this case, and Confirm keeps using it until the player picks a preset.
		deck_id = data.resolve_deck_id(String(prefill.get("deck", data.default_deck)))
	if prefill.is_empty() and not deck_id in data.selectable_decks():
		deck_id = String(data.selectable_decks()[0])
	var bg := ColorRect.new()
	bg.color = UIKit.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var title := UIKit.label("RIFTDRAW  -  TUTORIAL 1/5: DEPLOY" if tutorial_mode else "RIFTDRAW  -  DEPLOY HEROES", 36, UIKit.COPPER_LIGHT)
	title.position = Vector2(40, 14)
	add_child(title)
	var sub_text := "Pick a lane for the Tower-Shield Knight (Tank), then press Confirm Lineup. The other heroes use recommended lanes." if tutorial_mode \
		else "Choose your deck under the map and a lane for each hero, then Confirm."
	var sub := UIKit.label(sub_text, 19, UIKit.TEAL)
	sub.position = Vector2(42, 62)
	add_child(sub)

	map_view = MapView.new()
	map_view.sim = preview_sim
	map_view.preview_lineup = lineup
	map_view.show_zones = false
	map_view.position = Vector2(40, 100)
	map_view.size = Vector2(1120, 628)
	map_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(map_view)

	var side := VBoxContainer.new()
	side.position = Vector2(1190, 100)
	side.custom_minimum_size = Vector2(690, 0)
	side.add_theme_constant_override("separation", 8)
	add_child(side)

	# Tutorial / Challenge live on the Main Menu now; Back returns there.
	var back := UIKit.button("<  Back to menu", func(): back_requested.emit(), Vector2(690, 44))
	back.add_theme_font_size_override("font_size", 19)
	side.add_child(back)

	for hid in data.hero_order:
		side.add_child(_hero_row(hid))

	if not tutorial_mode:
		advanced_btn = UIKit.button("Advanced options  >", _toggle_advanced, Vector2(690, 34))
		side.add_child(advanced_btn)
		advanced_box = _build_advanced()
		advanced_box.visible = false
		side.add_child(advanced_box)

	confirm_btn = UIKit.button("CONFIRM LINEUP", _confirm, Vector2(690, 70))
	confirm_btn.add_theme_font_size_override("font_size", 26)
	confirm_btn.add_theme_stylebox_override("normal", UIKit.box(Color(0.45, 0.25, 0.12), UIKit.GOLD, 10, 2))
	side.add_child(confirm_btn)
	if tutorial_mode:
		var skip := UIKit.button("Skip tutorial", func(): skip_requested.emit(), Vector2(690, 40))
		side.add_child(skip)
	_update_confirm()

	var rules := UIKit.label("Win: break one enemy Outer Tower to expose their Inner Base, then destroy it - or win when the enemy must draw from an empty deck.\nEvery 45s both players draw 1. Every 2 cards you play draw 1 more. Max hand 7.", 15, UIKit.MUTED)
	rules.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rules.position = Vector2(40, 734)
	rules.size = Vector2(1120, 44)
	add_child(rules)
	if not tutorial_mode:
		_build_deck_picker()
		_update_confirm()


## Two preset cards under the map: name, play style, key cards and the rest of the 24-card list.
func _build_deck_picker() -> void:
	var head := UIKit.label("YOUR DECK  -  pick one (%d cards each)" % data.deck_size, 20, UIKit.GOLD)
	head.position = Vector2(40, 784)
	add_child(head)
	var group := ButtonGroup.new()
	var ids: Array = data.selectable_decks().duplicate()
	if not deck_id in ids:
		ids.append(deck_id)   # Standard (legacy), only when coming back from a legacy match
	var compact := ids.size() > 2
	var w := (1120.0 - 16.0 * (ids.size() - 1)) / float(ids.size())
	for i in ids.size():
		var did := String(ids[i])
		var d: Dictionary = data.decks[did]
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = Control.FOCUS_NONE
		b.position = Vector2(40 + i * (w + 16), 818)
		b.size = Vector2(w, 250)
		b.add_theme_stylebox_override("normal", UIKit.box(UIKit.PANEL, UIKit.BORDER, 10, 1))
		b.add_theme_stylebox_override("hover", UIKit.box(UIKit.PANEL_LIGHT, UIKit.TEAL, 10, 2))
		b.add_theme_stylebox_override("pressed", UIKit.box(Color(0.30, 0.22, 0.10), UIKit.GOLD, 10, 3))
		b.add_theme_stylebox_override("hover_pressed", UIKit.box(Color(0.34, 0.25, 0.12), UIKit.GOLD, 10, 3))
		b.button_pressed = did == deck_id
		b.pressed.connect(func(): choose_deck(did))
		var v := VBoxContainer.new()
		v.position = Vector2(14, 8)
		v.size = Vector2(w - 28, 234)
		v.add_theme_constant_override("separation", 2)
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(v)
		var counts := data.deck_counts(did)
		var total := 0
		for cid in counts:
			total += int(counts[cid])
		v.add_child(UIKit.label("%s   (%d cards)" % [String(d["name"]), total], 24 if compact else 27, UIKit.GOLD))
		var style := UIKit.label(String(d.get("style", "")), 16 if compact else 18, UIKit.TEXT)
		style.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		style.custom_minimum_size = Vector2(w - 28, 0)
		v.add_child(style)
		var key_ids: Array = d.get("key_cards", [])
		var keys: Array = []
		for cid in key_ids:
			keys.append("%s x%d" % [data.card_name(cid), int(counts.get(cid, 0))])
		var kl := UIKit.label(("Key: " if compact else "Key cards: ") + ", ".join(keys), 16 if compact else 18, UIKit.TEAL)
		kl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		kl.custom_minimum_size = Vector2(w - 28, 0)
		v.add_child(kl)
		var rest: Array = []
		for cid in data.card_order:
			if int(counts[cid]) > 0 and not cid in key_ids:
				rest.append("%s %d" % [data.card_name(cid), int(counts[cid])])
		var rl := UIKit.label("Also: " + ", ".join(rest), 14 if compact else 15, UIKit.MUTED)
		rl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rl.custom_minimum_size = Vector2(w - 28, 0)
		v.add_child(rl)
		for c in v.get_children():
			(c as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(b)
		deck_buttons[did] = b


func choose_deck(did: String) -> void:
	## Same as clicking a deck card (used by tests / automation).
	if not deck_buttons.has(did):
		return
	deck_id = did
	(deck_buttons[did] as Button).button_pressed = true
	_update_confirm()


func _build_advanced() -> Control:
	var settings := PanelContainer.new()
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 16)
	settings.add_child(g)
	g.add_child(UIKit.label("Bot personality", 15))
	ai_opt = OptionButton.new()
	for k in ["Counter (holds responses)", "Rusher (lane pressure)", "Trapper (sets + bait)"]:
		ai_opt.add_item(k)
	g.add_child(ai_opt)
	g.add_child(UIKit.label("Chain cap", 15))
	cap_opt = OptionButton.new()
	cap_opt.add_item("1 opener + 2 responses (default)")
	cap_opt.add_item("1 opener + 3 responses (A/B test)")
	g.add_child(cap_opt)
	g.add_child(UIKit.label("Chain pacing", 15))
	mode_opt = OptionButton.new()
	mode_opt.add_item("Tactical Slow (4s window, x0.25)")
	mode_opt.add_item("Easy (full pause, 12s)")
	g.add_child(mode_opt)
	g.add_child(UIKit.label("Bot deck", 15))
	ai_deck_opt = OptionButton.new()
	_ai_deck_ids = [data.default_deck]
	for did in data.selectable_decks():
		if not did in _ai_deck_ids:
			_ai_deck_ids.append(did)
	for did in _ai_deck_ids:
		ai_deck_opt.add_item(data.deck_name(did))
	g.add_child(ai_deck_opt)
	g.add_child(UIKit.label("Seed", 15))
	seed_box = SpinBox.new()
	seed_box.min_value = 1
	seed_box.max_value = 999999
	_seed_fixed_in = bool(prefill.get("seed_fixed", false))
	seed_box.value = int(prefill["seed"]) if _seed_fixed_in and prefill.has("seed") else randi_range(1, 99999)
	_initial_seed = int(seed_box.value)
	g.add_child(seed_box)
	g.add_child(UIKit.label("Spectate", 15))
	auto_check = CheckBox.new()
	auto_check.text = "Autopilot Blue (watch AI vs AI)"
	g.add_child(auto_check)
	if not prefill.is_empty():
		ai_opt.selected = maxi(0, ["counter", "rusher", "trapper"].find(String(prefill.get("personality", "counter"))))
		cap_opt.selected = 1 if int(prefill.get("max_chain_responses", 2)) == 3 else 0
		mode_opt.selected = 1 if bool(prefill.get("pause_mode", false)) else 0
		auto_check.button_pressed = bool(prefill.get("autopilot", false))
		ai_deck_opt.selected = maxi(0, _ai_deck_ids.find(data.resolve_deck_id(String(prefill.get("ai_deck", data.default_deck)))))
	return settings


func _toggle_advanced() -> void:
	advanced_box.visible = not advanced_box.visible
	for r in path_rows:
		r.visible = advanced_box.visible
	advanced_btn.text = "Advanced options  v" if advanced_box.visible else "Advanced options  >"


func _hero_row(hid: String) -> Control:
	var d: Dictionary = data.heroes[hid]
	var locked := tutorial_mode and hid != "knight"
	var pc := PanelContainer.new()
	var v := VBoxContainer.new()
	pc.add_child(v)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	v.add_child(h)
	var por := TextureRect.new()
	por.texture = UIKit.tex(String(d.get("portrait", "")))
	por.custom_minimum_size = Vector2(40, 40)
	por.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	por.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	h.add_child(por)
	var name := UIKit.label(("%s  (recommended)" % d["name"]) if locked else ("%s  (%s)" % [d["name"], d["role"]]), 17 if locked else 19, Color(String(d["color"])).lightened(0.3))
	name.custom_minimum_size = Vector2(272, 0)
	name.clip_text = true
	h.add_child(name)
	var group := ButtonGroup.new()
	lane_buttons[hid] = []
	for ln in LANES:
		var b := Button.new()
		b.text = ln.to_upper()
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(86, 38)
		b.add_theme_font_size_override("font_size", 17)
		b.button_pressed = lineup[hid] == ln
		b.disabled = locked
		b.pressed.connect(func(): lineup[hid] = ln; map_view.queue_redraw(); _update_confirm())
		h.add_child(b)
		lane_buttons[hid].append(b)
	var h2 := HBoxContainer.new()
	h2.visible = false
	v.add_child(h2)
	path_rows.append(h2)
	h2.add_child(UIKit.label("Build path:", 13, UIKit.MUTED))
	var opt := OptionButton.new()
	opt.focus_mode = Control.FOCUS_NONE
	for i in data.paths[hid].size():
		opt.add_item(String(data.paths[hid][i]["name"]), i)
	h2.add_child(opt)
	var items_lbl := UIKit.label("", 12, UIKit.GOLD)
	h2.add_child(items_lbl)
	path_labels[hid] = items_lbl
	opt.selected = int(paths[hid])
	opt.item_selected.connect(func(i): paths[hid] = i; _update_path_label(hid))
	_update_path_label(hid)
	var sk: Array = d["skills"]
	v.add_child(UIKit.label("S1 %s (Lv.1)   S2 %s (Lv.6)" % [sk[0]["name"], sk[1]["name"]], 15, UIKit.MUTED))
	return pc


func _update_path_label(hid: String) -> void:
	var names: Array = []
	for it in data.paths[hid][paths[hid]]["items"]:
		names.append("%s %d" % [data.items[it]["name"], int(data.items[it]["cost"])])
	path_labels[hid].text = "  " + "  >  ".join(names)


func _update_confirm() -> void:
	if confirm_btn == null:
		return
	var ready := true
	for hid in data.hero_order:
		if not String(lineup[hid]) in LANES:
			ready = false
	confirm_btn.disabled = not ready or _confirmed
	var deck_txt := "" if tutorial_mode or deck_buttons.is_empty() else "   -   %s deck" % data.deck_name(deck_id)
	confirm_btn.text = ("CONFIRM LINEUP" + deck_txt) if ready else "PICK A LANE FOR THE KNIGHT"


func choose_lane(hid: String, lane: String) -> void:
	## Same as clicking the lane button (used by tests / automation).
	var i := LANES.find(lane)
	if i >= 0:
		(lane_buttons[hid][i] as Button).button_pressed = true
		lineup[hid] = lane
		_update_confirm()


func _confirm() -> void:
	if confirm_btn.disabled or _confirmed:
		return   # one start per screen, even on a rapid double-click
	_confirmed = true
	confirm_btn.disabled = true
	if tutorial_mode:
		confirmed.emit({"tutorial": true, "lineup": lineup.duplicate()})
		return
	confirmed.emit(current_settings())


func current_settings() -> Dictionary:
	var pers: String = ["counter", "rusher", "trapper"][ai_opt.selected]
	return {
		"lineup": lineup.duplicate(),
		"paths": paths.duplicate(),
		"personality": pers,
		"max_chain_responses": 2 if cap_opt.selected == 0 else 3,
		"pause_mode": mode_opt.selected == 1,
		"seed": int(seed_box.value),
		# "Fixed" = typed in Advanced, or carried over fixed from a URL / the last match.
		# Rematch keeps a fixed seed; otherwise every Rematch rolls a new one.
		"seed_fixed": _seed_fixed_in or int(seed_box.value) != _initial_seed,
		"autopilot": auto_check.button_pressed,
		"deck": deck_id,
		"ai_deck": String(_ai_deck_ids[ai_deck_opt.selected]),
	}
