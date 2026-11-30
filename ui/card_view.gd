class_name CardView
extends Control
## One hand card (placeholder art). Left-click = play/select, right-click = Dead Hero Relief discard.

signal clicked(uid: int)
signal right_clicked(uid: int)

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
	tooltip_text = "%s\n%s\n\n%s" % [def["name"], UIKit.card_type_label(def["type"]), def.get("text", "")]
	mouse_entered.connect(func(): _hover = true; queue_redraw())
	mouse_exited.connect(func(): _hover = false; queue_redraw())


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
	var type := String(def["type"])
	var tc := UIKit.card_color(type)
	var border := tc if playable else UIKit.BORDER
	if selected:
		border = Color(1, 1, 0.6)
	if tutorial_glow and not selected:
		border = Color(1.0, 0.85, 0.25).lerp(Color.WHITE, 0.5 + 0.5 * sin(Time.get_ticks_msec() / 160.0))
	draw_style_box(UIKit.box(Color(0.13, 0.14, 0.18) if playable else Color(0.10, 0.10, 0.12), border, 10, 3 if (playable or selected) else 1), r)
	# art band
	var art := Rect2(r.position + Vector2(8, 30), Vector2(r.size.x - 16, 54))
	draw_rect(art, tc.darkened(0.55 if playable else 0.75))
	var c := art.get_center()
	match type:
		"hero_command":
			draw_circle(c, 18, tc.darkened(0.1))
			draw_line(c + Vector2(-14, 14), c + Vector2(14, -14), Color.WHITE, 3)
		"response":
			draw_arc(c, 18, PI * 0.8, PI * 2.2, 16, Color.WHITE, 3)
			draw_line(c + Vector2(10, -16), c + Vector2(18, -6), Color.WHITE, 3)
		"removal":
			draw_line(c + Vector2(-14, -14), c + Vector2(14, 14), Color.WHITE, 4)
			draw_line(c + Vector2(14, -14), c + Vector2(-14, 14), Color.WHITE, 4)
		"trap":
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, -20), c + Vector2(20, 0), c + Vector2(0, 20), c + Vector2(-20, 0)]), tc.darkened(0.2))
			UIKit.text(self, c + Vector2(-20, 6), "?", 18, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 40)
	var txt_col := UIKit.TEXT if playable else UIKit.MUTED
	UIKit.text(self, r.position + Vector2(8, 22), String(def["name"]), 15, txt_col, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 16)
	UIKit.text(self, r.position + Vector2(8, 100), UIKit.card_type_label(type), 11, tc)
	var hero := String(def.get("hero", ""))
	if hero != "":
		UIKit.text(self, r.position + Vector2(8, 114), hero.capitalize(), 11, UIKit.GOLD)
	draw_multiline_string(UIKit.font(), r.position + Vector2(8, 130), String(def.get("text", "")), HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 16, 10, 3, Color(txt_col, 0.85))
	if hotkey != "":
		UIKit.text(self, r.position + Vector2(r.size.x - 18, 22), hotkey, 12, UIKit.MUTED)
	if relief_ok:
		draw_rect(Rect2(r.position + Vector2(4, r.size.y - 20), Vector2(r.size.x - 8, 16)), Color(0.6, 0.3, 0.1, 0.85))
		UIKit.text(self, r.position + Vector2(4, r.size.y - 8), "Right-click: Relief +1", 10, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, r.size.x - 8)
