class_name CardView
extends Control
## One hand card. Readable at 7 cards / 1280x720: art, name, a type badge (shape + colour + label)
## and a short tagline. The full rules text is shown by CardPreview on hover (BattleScreen) and in
## the hint panel while the card is selected.
## Left-click = play/select, right-click = Dead Hero Relief discard.

signal clicked(uid: int)
signal right_clicked(uid: int)
signal hovered(uid: int, on: bool)

var uid: int = -1
var card_id: String = ""
var def: Dictionary = {}
var playable: bool = false
var selected: bool = false
var relief_ok: bool = false
var hotkey: String = ""
var tutorial_glow: bool = false
var _hover: bool = false


func setup(p_uid: int, p_card_id: String, p_def: Dictionary) -> void:
	uid = p_uid
	card_id = p_card_id
	def = p_def
	custom_minimum_size = Vector2(150, 176)
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_entered.connect(func(): _hover = true; hovered.emit(uid, true); queue_redraw())
	mouse_exited.connect(func(): _hover = false; hovered.emit(uid, false); queue_redraw())


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			clicked.emit(uid)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			right_clicked.emit(uid)
		accept_event()


func _draw() -> void:
	var lift := -10.0 if (selected or (_hover and playable)) else 0.0
	var r := Rect2(Vector2(0, 10 + lift), Vector2(size.x, size.y - 12))
	var glow := Color(1.0, 0.85, 0.25).lerp(Color.WHITE, 0.5 + 0.5 * sin(Time.get_ticks_msec() / 160.0)) if tutorial_glow and not selected else Color(0, 0, 0, 0)
	UIKit.draw_card_frame(self, r, def, playable, selected, glow)
	if hotkey != "":
		UIKit.text_outlined(self, r.position + Vector2(r.size.x - 12, 22), hotkey, 13, UIKit.MUTED.lightened(0.2))
	if relief_ok:
		draw_rect(Rect2(r.position + Vector2(4, r.size.y - 22), Vector2(r.size.x - 8, 18)), Color(0.6, 0.3, 0.1, 0.92))
		UIKit.text(self, r.position + Vector2(4, r.size.y - 9), "Right-click: Relief +1", 11, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, r.size.x - 8)


## Large card shown while the mouse is over a hand card: full name, art, type, hero and rules text,
## plus why it can't be played right now (if so).
class CardPreview extends Control:
	var def: Dictionary = {}
	var note: String = ""

	func show_card(p_def: Dictionary, p_note: String) -> void:
		def = p_def
		note = p_note
		visible = true
		queue_redraw()

	func _draw() -> void:
		if def.is_empty():
			return
		var r := Rect2(Vector2.ZERO, size)
		draw_rect(Rect2(r.position + Vector2(6, 8), r.size), Color(0, 0, 0, 0.45))
		UIKit.draw_card_frame(self, r, def, true, false, Color(0, 0, 0, 0), true)
		var y := r.position.y + 262.0
		var hero := String(def.get("hero", ""))
		if hero != "":
			UIKit.text(self, Vector2(16, y), "Played by: %s (must be alive)" % hero.capitalize(), 15, UIKit.GOLD)
			y += 22.0
		draw_multiline_string(UIKit.font(), Vector2(16, y + 4), String(def.get("text", "")), HORIZONTAL_ALIGNMENT_LEFT, size.x - 32, 17, 6, UIKit.TEXT)
		if note != "":
			draw_multiline_string(UIKit.font(), Vector2(16, size.y - 44), note, HORIZONTAL_ALIGNMENT_LEFT, size.x - 32, 14, 2, UIKit.HP_RED.lightened(0.2))
