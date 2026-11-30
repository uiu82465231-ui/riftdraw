class_name MainMenu
extends Control
## Title screen. Live 3D backdrop: the real battlefield renderer showing a slow AI-vs-AI skirmish
## (towers, river, the four heroes) under a slowly orbiting camera. Three real entries:
## Play (-> Deploy), Tutorial, Break the Line (Challenge). Direct links (?tutorial, ?challenge,
## ?quickstart, ?autopilot) skip this screen - see main.gd.

signal play_requested
signal tutorial_requested
signal challenge_requested

const BACKDROP_SEED := 4

var backdrop_sim: RDSim
var view: BattleView3D
var play_btn: Button
var tutorial_btn: Button
var challenge_btn: Button
var sound_btn: Button
var _chosen: bool = false
var _acc: float = 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = UIKit.make_theme()
	var bg := ColorRect.new()
	bg.color = UIKit.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	_new_backdrop_sim()
	view = BattleView3D.new()
	view.sim = backdrop_sim
	view.my_team = 0
	view.showcase = true
	view.show_zones = false
	view.position = Vector2(560, 0)
	view.size = Vector2(1360, 1080)
	add_child(view)
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# left panel: dark stone fading into the battlefield
	var shade := ColorRect.new()
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.position = Vector2.ZERO
	shade.size = Vector2(1180, 1080)
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = "shader_type canvas_item;\nvoid fragment(){ float a = 1.0 - smoothstep(0.42, 1.0, UV.x); COLOR = vec4(0.035, 0.04, 0.055, a * 0.97); }"
	sm.shader = sh
	shade.material = sm
	add_child(shade)
	var deco := Control.new()
	deco.set_anchors_preset(Control.PRESET_FULL_RECT)
	deco.mouse_filter = Control.MOUSE_FILTER_IGNORE
	deco.draw.connect(_draw_deco.bind(deco))
	add_child(deco)

	var title := UIKit.label("RIFTDRAW", 124, UIKit.COPPER_LIGHT)
	title.add_theme_color_override("font_outline_color", Color(0.05, 0.28, 0.30))
	title.add_theme_constant_override("outline_size", 14)
	title.add_theme_color_override("font_shadow_color", Color(0.25, 0.95, 0.9, 0.35))
	title.add_theme_constant_override("shadow_offset_x", 0)
	title.add_theme_constant_override("shadow_offset_y", 6)
	title.position = Vector2(96, 92)
	add_child(title)
	var tag := UIKit.label("Three lanes. Face-down traps. One Chain to answer them all.", 24, UIKit.TEAL)
	tag.position = Vector2(104, 250)
	add_child(tag)

	var box := VBoxContainer.new()
	box.position = Vector2(96, 330)
	box.add_theme_constant_override("separation", 18)
	add_child(box)
	play_btn = _menu_button("PLAY", "Pick a deck, place your four heroes, break the enemy base.", true, func(): _choose(play_requested))
	box.add_child(play_btn)
	tutorial_btn = _menu_button("TUTORIAL", "About 3 minutes: traps, the Chain, Brace and drawing cards.", false, func(): _choose(tutorial_requested))
	box.add_child(tutorial_btn)
	challenge_btn = _menu_button("BREAK THE LINE", "Challenge: break one Red Outer Tower in 55 seconds.", false, func(): _choose(challenge_requested))
	box.add_child(challenge_btn)

	sound_btn = UIKit.button("", _toggle_sound, Vector2(220, 44))
	sound_btn.position = Vector2(96, 990)
	sound_btn.add_theme_font_size_override("font_size", 18)
	add_child(sound_btn)
	_update_sound_label()
	var hint := UIKit.label("Mouse wheel / WASD move the battle camera in a match.  F3 = debug.", 15, UIKit.MUTED)
	hint.position = Vector2(340, 1002)
	add_child(hint)


func _menu_button(head: String, sub: String, primary: bool, cb: Callable) -> Button:
	var b := UIKit.button("", cb, Vector2(640, 112 if primary else 96))
	var bg_col := Color(0.42, 0.22, 0.10, 0.95) if primary else Color(0.08, 0.10, 0.12, 0.92)
	var edge := UIKit.COPPER_LIGHT if primary else UIKit.TEAL.darkened(0.25)
	b.add_theme_stylebox_override("normal", UIKit.box(bg_col, edge, 12, 2))
	b.add_theme_stylebox_override("hover", UIKit.box(bg_col.lightened(0.12), UIKit.TEAL, 12, 3))
	b.add_theme_stylebox_override("pressed", UIKit.box(bg_col.darkened(0.2), UIKit.TEAL, 12, 3))
	var v := VBoxContainer.new()
	v.position = Vector2(26, 12)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(v)
	v.add_child(UIKit.label(head, 44 if primary else 34, UIKit.COPPER_LIGHT if primary else UIKit.TEXT))
	v.add_child(UIKit.label(sub, 19, UIKit.TEXT if primary else UIKit.MUTED))
	return b


## Each entry fires once (a fast double-click never opens two screens).
func _choose(sig: Signal) -> void:
	if _chosen:
		return
	_chosen = true
	Sfx.play("ui_click")
	sig.emit()


func _toggle_sound() -> void:
	Sfx.set_muted(not Sfx.muted)
	Sfx.play("ui_click")
	_update_sound_label()


func _update_sound_label() -> void:
	sound_btn.text = "Sound: OFF" if Sfx.muted else "Sound: ON"


func _draw_deco(c: Control) -> void:
	# copper rule under the title + team legend (shape AND color tell the sides apart)
	c.draw_line(Vector2(100, 238), Vector2(760, 238), UIKit.COPPER, 2.0)
	c.draw_circle(Vector2(100, 238), 4, UIKit.COPPER_LIGHT)
	c.draw_circle(Vector2(760, 238), 4, UIKit.COPPER_LIGHT)
	var y := 760.0
	UIKit.draw_team_symbol(c, Vector2(122, y), 0, 22.0)
	UIKit.text(c, Vector2(158, y - 4), "BLUE  -  you", 22, UIKit.BLUE.lightened(0.35))
	UIKit.text(c, Vector2(158, y + 20), "Round ward. Your heroes start bottom-left.", 16, UIKit.MUTED)
	UIKit.draw_team_symbol(c, Vector2(122, y + 84), 1, 22.0)
	UIKit.text(c, Vector2(158, y + 80), "RED  -  the Fair AI", 22, UIKit.RED.lightened(0.3))
	UIKit.text(c, Vector2(158, y + 104), "Spiked crest. It sees only what you could see.", 16, UIKit.MUTED)


func _new_backdrop_sim() -> void:
	backdrop_sim = RDSim.new(RDData.load_default(), {"seed": BACKDROP_SEED, "spawn_boss": false})
	backdrop_sim.controllers[0] = RDAI.new(0, "rusher", backdrop_sim.data, 11)
	backdrop_sim.controllers[1] = RDAI.new(1, "trapper", backdrop_sim.data, 12)
	# start a little into the match so the lanes already have creeps and heroes in them
	for i in 260:
		backdrop_sim.step()


func _process(delta: float) -> void:
	if backdrop_sim == null:
		return
	_acc += delta
	var n := 0
	while _acc >= backdrop_sim.tick_seconds and n < 4:
		backdrop_sim.step()
		_acc -= backdrop_sim.tick_seconds
		n += 1
	if n >= 4:
		_acc = 0.0
	backdrop_sim.events = []   # the backdrop shows no banners / sounds
	if backdrop_sim.phase == "over" or backdrop_sim.game_time > 240.0:
		_new_backdrop_sim()
		view.sim = backdrop_sim
		view.reset_units()
