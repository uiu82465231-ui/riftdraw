class_name PrematchScreen
extends Control
## Deploy Heroes: choose each hero's starting lane (Top / Mid / Bot / Jungle) and Auto-Buy Build Path,
## pick AI personality, chain cap and pacing mode, then Confirm Lineup.

signal confirmed(settings: Dictionary)

const LANES := ["top", "mid", "bot", "jungle"]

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


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = UIKit.make_theme()
	data = RDData.load_default()
	preview_sim = RDSim.new(data, {"seed": 1, "spawn_waves": false})
	var bg := ColorRect.new()
	bg.color = UIKit.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var title := UIKit.label("RIFTDRAW  -  DEPLOY HEROES", 34, UIKit.GOLD)
	title.position = Vector2(40, 18)
	add_child(title)
	var sub := UIKit.label("Choose a starting lane and Auto-Buy Build Path for each hero, then Confirm Lineup.  Phase 1 prototype - single-player vs Fair Utility AI.", 15, UIKit.MUTED)
	sub.position = Vector2(42, 66)
	add_child(sub)

	map_view = MapView.new()
	map_view.sim = preview_sim
	map_view.preview_lineup = lineup
	map_view.show_zones = false
	map_view.position = Vector2(40, 100)
	map_view.size = Vector2(1120, 700)
	map_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(map_view)

	var side := VBoxContainer.new()
	side.position = Vector2(1190, 100)
	side.custom_minimum_size = Vector2(690, 0)
	side.add_theme_constant_override("separation", 8)
	add_child(side)
	for hid in data.hero_order:
		side.add_child(_hero_row(hid))

	var settings := PanelContainer.new()
	side.add_child(settings)
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 16)
	settings.add_child(g)
	g.add_child(UIKit.label("AI personality", 15))
	ai_opt = OptionButton.new()
	for k in ["Counter (holds responses)", "Rusher (lane pressure)", "Trapper (sets + bait)"]:
		ai_opt.add_item(k)
	g.add_child(ai_opt)
	g.add_child(UIKit.label("Chain cap", 15))
	cap_opt = OptionButton.new()
	cap_opt.add_item("1 opener + 2 responses (default)")
	cap_opt.add_item("1 opener + 3 responses (A/B)")
	g.add_child(cap_opt)
	g.add_child(UIKit.label("Chain pacing", 15))
	mode_opt = OptionButton.new()
	mode_opt.add_item("Tactical Slow (4s window, x0.25)")
	mode_opt.add_item("Tutorial / Easy (full pause, 12s)")
	g.add_child(mode_opt)
	g.add_child(UIKit.label("Seed", 15))
	seed_box = SpinBox.new()
	seed_box.min_value = 1
	seed_box.max_value = 999999
	seed_box.value = randi_range(1, 99999)
	g.add_child(seed_box)
	g.add_child(UIKit.label("Spectate", 15))
	auto_check = CheckBox.new()
	auto_check.text = "Autopilot Blue (watch AI vs AI)"
	g.add_child(auto_check)

	var go := UIKit.button("CONFIRM LINEUP", _confirm, Vector2(690, 70))
	go.add_theme_font_size_override("font_size", 26)
	go.add_theme_stylebox_override("normal", UIKit.box(Color(0.45, 0.25, 0.12), UIKit.GOLD, 10, 2))
	side.add_child(go)

	var rules := UIKit.label("Win: destroy the enemy Inner Base (protected until one of its Outer Towers falls) - or make the enemy draw from an empty deck.\nEvery 45s both players draw 1. Every 2 cards you play draw 1 more. Max hand 7.", 13, UIKit.MUTED)
	rules.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rules.position = Vector2(40, 820)
	rules.size = Vector2(1120, 80)
	add_child(rules)


func _hero_row(hid: String) -> Control:
	var d: Dictionary = data.heroes[hid]
	var pc := PanelContainer.new()
	var v := VBoxContainer.new()
	pc.add_child(v)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	v.add_child(h)
	var name := UIKit.label("%s  (%s)" % [d["name"], d["role"]], 16, Color(String(d["color"])).lightened(0.3))
	name.custom_minimum_size = Vector2(290, 0)
	h.add_child(name)
	var group := ButtonGroup.new()
	for ln in LANES:
		var b := Button.new()
		b.text = ln.to_upper()
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(86, 30)
		b.button_pressed = lineup[hid] == ln
		b.pressed.connect(func(): lineup[hid] = ln; map_view.queue_redraw())
		h.add_child(b)
	var h2 := HBoxContainer.new()
	v.add_child(h2)
	h2.add_child(UIKit.label("Build path:", 13, UIKit.MUTED))
	var opt := OptionButton.new()
	opt.focus_mode = Control.FOCUS_NONE
	for i in data.paths[hid].size():
		opt.add_item(String(data.paths[hid][i]["name"]), i)
	h2.add_child(opt)
	var items_lbl := UIKit.label("", 12, UIKit.GOLD)
	h2.add_child(items_lbl)
	path_labels[hid] = items_lbl
	opt.item_selected.connect(func(i): paths[hid] = i; _update_path_label(hid))
	_update_path_label(hid)
	var sk: Array = d["skills"]
	v.add_child(UIKit.label("S1 %s (Lv.1, %ds)   S2 %s (Lv.6, %ds)" % [sk[0]["name"], int(sk[0]["cooldown"]), sk[1]["name"], int(sk[1]["cooldown"])], 12, UIKit.MUTED))
	return pc


func _update_path_label(hid: String) -> void:
	var names: Array = []
	for it in data.paths[hid][paths[hid]]["items"]:
		names.append("%s %d" % [data.items[it]["name"], int(data.items[it]["cost"])])
	path_labels[hid].text = "  " + "  >  ".join(names)


func _confirm() -> void:
	var pers: String = ["counter", "rusher", "trapper"][ai_opt.selected]
	confirmed.emit({
		"lineup": lineup.duplicate(),
		"paths": paths.duplicate(),
		"personality": pers,
		"max_chain_responses": 2 if cap_opt.selected == 0 else 3,
		"pause_mode": mode_opt.selected == 1,
		"seed": int(seed_box.value),
		"autopilot": auto_check.button_pressed,
	})
