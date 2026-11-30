class_name UIKit
extends RefCounted
## Shared placeholder-art palette and widget helpers (rendering layer only).

const BG := Color(0.07, 0.08, 0.10)
const PANEL := Color(0.105, 0.115, 0.145, 0.96)
const PANEL_LIGHT := Color(0.16, 0.175, 0.215, 1.0)
const BORDER := Color(0.30, 0.33, 0.40)
const TEXT := Color(0.92, 0.93, 0.95)
const MUTED := Color(0.62, 0.65, 0.72)
const BLUE := Color(0.31, 0.58, 1.0)
const RED := Color(1.0, 0.36, 0.31)
const NEUTRAL := Color(0.62, 0.85, 0.40)
const GOLD := Color(1.0, 0.80, 0.30)
const TEAL := Color(0.25, 0.85, 0.80)
const HP_GREEN := Color(0.36, 0.86, 0.42)
const HP_RED := Color(0.95, 0.35, 0.30)
const EXP := Color(0.45, 0.62, 1.0)
const SHIELD := Color(0.95, 0.95, 1.0)
const PURPLE := Color(0.70, 0.45, 1.0)
const COPPER := Color(0.72, 0.42, 0.22)
const COPPER_LIGHT := Color(0.95, 0.66, 0.38)


static func font() -> Font:
	return ThemeDB.fallback_font


static func team_color(t: int) -> Color:
	if t == 0:
		return BLUE
	if t == 1:
		return RED
	return NEUTRAL


## Team crest: shape AND color tell the sides apart (colour-blind safe).
## Blue = round ward (circle + inner ring), Red = spiked crest (downward triangle with a notch).
static func draw_team_symbol(ci: CanvasItem, c: Vector2, team: int, r: float) -> void:
	var col := team_color(team)
	if team == 0:
		ci.draw_circle(c, r, Color(0.04, 0.06, 0.10, 0.9))
		ci.draw_arc(c, r, 0, TAU, 32, col, maxf(2.0, r * 0.16))
		ci.draw_arc(c, r * 0.52, 0, TAU, 24, col.lightened(0.3), maxf(1.5, r * 0.12))
		ci.draw_circle(c, r * 0.18, col.lightened(0.4))
	else:
		var pts := PackedVector2Array([c + Vector2(-r, -r * 0.8), c + Vector2(-r * 0.25, -r * 0.8), c + Vector2(0, -r * 0.35),
			c + Vector2(r * 0.25, -r * 0.8), c + Vector2(r, -r * 0.8), c + Vector2(0, r)])
		ci.draw_colored_polygon(pts, Color(0.10, 0.04, 0.04, 0.9))
		var closed := pts.duplicate()
		closed.append(pts[0])
		ci.draw_polyline(closed, col, maxf(2.0, r * 0.16))
		ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 0.35, -r * 0.2), c + Vector2(r * 0.35, -r * 0.2), c + Vector2(0, r * 0.45)]), col.lightened(0.2))


static func card_color(type: String) -> Color:
	match type:
		"hero_command":
			return Color(0.95, 0.55, 0.20)
		"response":
			return Color(0.30, 0.62, 1.0)
		"removal":
			return Color(0.75, 0.40, 1.0)
		"trap":
			return Color(0.30, 0.80, 0.45)
	return MUTED


static var _tex_cache: Dictionary = {}


## Texture from a data path (card "art", hero "portrait"); null if the file is missing, so a new
## image can be dropped in under the same name without code changes.
static func tex(path: String) -> Texture2D:
	if path == "":
		return null
	if not _tex_cache.has(path):
		_tex_cache[path] = load(path) if ResourceLoader.exists(path) else null
	return _tex_cache[path]


## Card type badge: the SHAPE differs per type as well as the colour.
## Hero Command = round + sword, Response = shield + ward, Removal = octagon + shatter, Trap = diamond + eye.
static func draw_type_badge(ci: CanvasItem, c: Vector2, type: String, r: float) -> void:
	var col := card_color(type)
	var dark := Color(0.06, 0.06, 0.08)
	match type:
		"hero_command":
			ci.draw_circle(c, r, col)
			ci.draw_arc(c, r, 0, TAU, 24, dark, 1.5)
			ci.draw_line(c + Vector2(-r * 0.5, r * 0.5), c + Vector2(r * 0.55, -r * 0.55), dark, maxf(2.0, r * 0.22))
			ci.draw_line(c + Vector2(-r * 0.45, -r * 0.05), c + Vector2(-r * 0.05, r * 0.45), dark, maxf(2.0, r * 0.2))
		"response":
			var pts := PackedVector2Array([c + Vector2(-r, -r * 0.85), c + Vector2(r, -r * 0.85), c + Vector2(r * 0.9, r * 0.2),
				c + Vector2(0, r), c + Vector2(-r * 0.9, r * 0.2)])
			ci.draw_colored_polygon(pts, col)
			ci.draw_arc(c + Vector2(0, -r * 0.05), r * 0.42, PI * 0.15, PI * 0.85, 10, dark, maxf(2.0, r * 0.18))
		"removal":
			var oct := PackedVector2Array()
			for k in 8:
				var a := PI / 8.0 + k * TAU / 8.0
				oct.append(c + Vector2(cos(a), sin(a)) * r)
			ci.draw_colored_polygon(oct, col)
			ci.draw_line(c + Vector2(-r * 0.5, -r * 0.5), c + Vector2(r * 0.5, r * 0.5), dark, maxf(2.0, r * 0.22))
			ci.draw_line(c + Vector2(r * 0.5, -r * 0.5), c + Vector2(-r * 0.5, r * 0.5), dark, maxf(2.0, r * 0.22))
		"trap":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -r * 1.1), c + Vector2(r * 1.1, 0), c + Vector2(0, r * 1.1), c + Vector2(-r * 1.1, 0)]), col)
			ci.draw_arc(c, r * 0.42, 0, TAU, 16, dark, maxf(2.0, r * 0.16))
			ci.draw_circle(c, r * 0.16, dark)
		_:
			ci.draw_circle(c, r, col)


static func card_tagline(def: Dictionary) -> String:
	return String(def.get("tagline", card_type_label(String(def.get("type", "")))))


## Shared card frame (hand card + preview): coloured border, art window, name bar, type badge + label,
## tagline. `big` = preview layout.
static func draw_card_frame(ci: CanvasItem, r: Rect2, def: Dictionary, playable: bool, selected: bool, glow: Color, big: bool = false) -> void:
	var type := String(def.get("type", ""))
	var tc := card_color(type)
	var border := tc if playable else tc.darkened(0.55)
	if selected:
		border = Color(1, 1, 0.6)
	if glow.a > 0.0:
		border = glow
	var bw := 3 if (playable or selected) else 2
	ci.draw_style_box(box(Color(0.10, 0.10, 0.13) if playable else Color(0.08, 0.08, 0.10), border, 10, bw + (1 if big else 0)), r)
	var pad := 6.0 if not big else 10.0
	var name_h := 24.0 if not big else 40.0
	var art := Rect2(r.position + Vector2(pad, name_h + 4.0), Vector2(r.size.x - pad * 2.0, 74.0 if not big else 170.0))
	var t := tex(String(def.get("art", "")))
	if t:
		# centre-crop the illustration to the art window
		var ts := t.get_size()
		var want := art.size.x / art.size.y
		var src := Rect2(Vector2.ZERO, ts)
		if ts.x / ts.y > want:
			src.size.x = ts.y * want
			src.position.x = (ts.x - src.size.x) * 0.5
		else:
			src.size.y = ts.x / want
			src.position.y = (ts.y - src.size.y) * 0.5
		ci.draw_texture_rect_region(t, art, src, Color.WHITE if playable else Color(0.55, 0.55, 0.6))
	else:
		ci.draw_rect(art, tc.darkened(0.6))
	ci.draw_rect(art, tc.darkened(0.2), false, 1.5)
	# name bar
	var name_col := TEXT if playable else MUTED
	var nm := String(def.get("name", ""))
	var nw := r.size.x - pad * 2.0 - (16.0 if not big else 0.0)
	var fs := 15 if not big else 26
	while fs > 10 and font().get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > nw:
		fs -= 1
	text(ci, r.position + Vector2(pad + 2.0, name_h - 6.0 + (2.0 if big else 0.0)), nm, fs, name_col, HORIZONTAL_ALIGNMENT_LEFT, nw)
	# type badge sits on the art's bottom-left corner + label strip
	var strip_y := art.end.y + 3.0
	var br := 10.0 if not big else 15.0
	draw_type_badge(ci, Vector2(r.position.x + pad + br + 1.0, strip_y + br - 2.0), type, br)
	text(ci, Vector2(r.position.x + pad + br * 2.0 + 7.0, strip_y + br + 3.0), card_type_label(type), 12 if not big else 18, tc.lightened(0.15) if playable else tc.darkened(0.3))
	if not big:
		text(ci, Vector2(r.position.x + pad, strip_y + br * 2.0 + 18.0), card_tagline(def), 13, name_col, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - pad * 2.0)


static func card_type_label(type: String) -> String:
	match type:
		"hero_command":
			return "HERO COMMAND"
		"response":
			return "RESPONSE"
		"removal":
			return "REMOVAL"
		"trap":
			return "TRAP"
	return type.to_upper()


static func card_short(cid: String) -> String:
	match cid:
		"false_crossing":
			return "FC"
		"snare_decoy":
			return "SD"
	return "?"


static func box(bg: Color, border: Color = BORDER, radius: int = 8, bw: int = 2) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.content_margin_left = 8
	s.content_margin_right = 8
	s.content_margin_top = 6
	s.content_margin_bottom = 6
	return s


static func make_theme() -> Theme:
	var th := Theme.new()
	th.default_font_size = 16
	th.set_color("font_color", "Label", TEXT)
	th.set_stylebox("normal", "Button", box(PANEL_LIGHT, BORDER, 6, 1))
	th.set_stylebox("hover", "Button", box(PANEL_LIGHT.lightened(0.12), TEAL, 6, 1))
	th.set_stylebox("pressed", "Button", box(PANEL_LIGHT.darkened(0.2), TEAL, 6, 1))
	th.set_stylebox("disabled", "Button", box(PANEL.darkened(0.2), BORDER.darkened(0.3), 6, 1))
	th.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	th.set_color("font_color", "Button", TEXT)
	th.set_color("font_disabled_color", "Button", MUTED.darkened(0.3))
	th.set_stylebox("normal", "OptionButton", box(PANEL_LIGHT, BORDER, 6, 1))
	th.set_stylebox("hover", "OptionButton", box(PANEL_LIGHT.lightened(0.12), TEAL, 6, 1))
	th.set_stylebox("pressed", "OptionButton", box(PANEL_LIGHT.darkened(0.2), TEAL, 6, 1))
	th.set_stylebox("focus", "OptionButton", StyleBoxEmpty.new())
	th.set_stylebox("panel", "PanelContainer", box(PANEL, BORDER, 10, 2))
	th.set_stylebox("panel", "Panel", box(PANEL, BORDER, 10, 2))
	return th


static func button(text: String, cb: Callable, min_size: Vector2 = Vector2(0, 0)) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	return b


static func label(text: String, size: int = 16, color: Color = TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


## Draw a horizontal bar with background, fill and optional overlay (shield).
static func bar(ci: CanvasItem, r: Rect2, frac: float, col: Color, bg: Color = Color(0, 0, 0, 0.6), overlay_frac: float = 0.0) -> void:
	ci.draw_rect(r, bg)
	var f := clampf(frac, 0.0, 1.0)
	ci.draw_rect(Rect2(r.position, Vector2(r.size.x * f, r.size.y)), col)
	if overlay_frac > 0.0:
		var o := clampf(overlay_frac, 0.0, 1.0 - f)
		ci.draw_rect(Rect2(r.position + Vector2(r.size.x * f, 0), Vector2(r.size.x * o, r.size.y)), SHIELD)


static func text(ci: CanvasItem, pos: Vector2, s: String, size: int = 14, col: Color = TEXT, align: int = HORIZONTAL_ALIGNMENT_LEFT, width: float = -1.0) -> void:
	ci.draw_string(font(), pos, s, align, width, size, col)


static func text_outlined(ci: CanvasItem, pos: Vector2, s: String, size: int, col: Color, align: int = HORIZONTAL_ALIGNMENT_CENTER, width: float = -1.0) -> void:
	ci.draw_string_outline(font(), pos, s, align, width, size, 4, Color(0, 0, 0, 0.85))
	ci.draw_string(font(), pos, s, align, width, size, col)


## Role marker readable without color: Tank = shield, Mage = diamond, Ranged = arrow, Support = cross.
static func draw_role_icon(ci: CanvasItem, c: Vector2, role: String, r: float, ring: Color) -> void:
	ci.draw_circle(c, r + 2.5, Color(0.05, 0.06, 0.08, 0.92))
	ci.draw_arc(c, r + 2.5, 0, TAU, 24, ring, 2.0)
	var w := Color(0.97, 0.97, 1.0)
	match role:
		"Tank":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.62, -0.62) * r, c + Vector2(0.62, -0.62) * r,
				c + Vector2(0.62, 0.05) * r, c + Vector2(0, 0.78) * r, c + Vector2(-0.62, 0.05) * r]), w)
		"Mage":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -0.8) * r, c + Vector2(0.58, 0) * r,
				c + Vector2(0, 0.8) * r, c + Vector2(-0.58, 0) * r]), w)
			ci.draw_circle(c, r * 0.18, Color(0.05, 0.06, 0.08))
		"Ranged":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -0.82) * r, c + Vector2(0.6, -0.05) * r,
				c + Vector2(-0.6, -0.05) * r]), w)
			ci.draw_rect(Rect2(c + Vector2(-0.16, -0.1) * r, Vector2(0.32, 0.9) * r), w)
		"Support":
			ci.draw_rect(Rect2(c + Vector2(-0.2, -0.72) * r, Vector2(0.4, 1.44) * r), w)
			ci.draw_rect(Rect2(c + Vector2(-0.72, -0.2) * r, Vector2(1.44, 0.4) * r), w)
		_:
			ci.draw_circle(c, r * 0.45, w)


## Short status for a public Backrow entry (RDView.public_backrow). Two separate clocks:
## LIVE = fires when an enemy hero steps on its crossing; COUNTER = may answer a Backrow Breaker.
static func backrow_status(_sim: RDSim, e: Dictionary) -> String:
	if not e.get("occupied", false):
		return "empty"
	if e["state"] == "activated":
		return "ACTIVATED"
	var live := "LIVE" if e["live"] else "live in %ds" % int(ceil(float(e["live_in"])))
	var counter := "COUNTER READY" if e["armed"] else "counter in %ds" % int(ceil(float(e["counter_in"])))
	return "%s - %s" % [live, counter]


## Longer explanation for pin cards / tutorial text. Card-specific notes only when the card is known.
static func backrow_detail_lines(sim: RDSim, e: Dictionary) -> Array:
	var out: Array = []
	if not e.get("occupied", false) or e["state"] == "activated":
		return out
	var bal: Dictionary = sim.bal
	if e["live"]:
		out.append("Steps: LIVE - fires when an enemy hero steps on %s" % e["bridge_name"])
	else:
		out.append("Steps: live in %ds (%.0fs after Set)" % [int(ceil(float(e["live_in"]))), float(bal["trap_natural_trigger_delay"])])
	var note := ""
	if e["known"]:
		var kind := String(sim.data.cards[e["card_id"]].get("trap_kind", ""))
		note = " - only if an enemy hero is on the crossing" if kind == "position" else " - reacts even with no hero there"
	if e["armed"]:
		out.append("Vs Breaker: COUNTER READY%s" % note)
	else:
		out.append("Vs Breaker: counter in %ds (next Round + %.0fs after Set)" % [int(ceil(float(e["counter_in"]))), float(bal["trap_arm_min_seconds"])])
	return out


static func backrow_card_label(sim: RDSim, e: Dictionary) -> String:
	if not e.get("occupied", false):
		return "-"
	return sim.data.card_name(e["card_id"]) if e["known"] else "Face-down card"


## Deck Out pressure for BOTH sides, from public info (deck counts + draw progress).
## Returns [[text, color], ...] most important first.
static func deck_pressure(sim: RDSim, me: int) -> Array:
	var out: Array = []
	if sim.phase == "over":
		return out   # the result screen says how it ended; no stale "next draw" warnings
	var mine: Dictionary = sim.cards.draw_risk(me)
	var theirs: Dictionary = sim.cards.draw_risk(1 - me)
	var secs := int(ceil(sim.round_time_left()))
	var en := RDSim.team_name(1 - me)
	if int(mine["deck"]) == 0 and int(theirs["deck"]) == 0:
		out.append(["BOTH DECKS EMPTY: next draw (%ds) ends it - more Tower+Base HP wins" % secs, GOLD])
	elif int(theirs["deck"]) == 0:
		out.append(["%s DECK EMPTY: %s loses at the next Round draw (%ds)" % [en.to_upper(), en, secs], HP_GREEN])
		if theirs["next_play_draws"]:
			out.append(["...or the moment %s plays one more card (Draw %d/2)" % [en, int(theirs["progress"])], HP_GREEN])
	elif int(mine["deck"]) == 0:
		out.append(["YOUR DECK IS EMPTY: you lose at the next Round draw (%ds)" % secs, HP_RED])
	if mine["next_play_loses"]:
		out.append(["Your next card play forces a draw from your empty deck = DEFEAT", HP_RED])
	elif mine["next_play_empties"]:
		out.append(["Your next card play draws your LAST card", GOLD])
	return out


## One short line for the deck widget (next to the round counter).
static func deck_pressure_short(sim: RDSim, me: int) -> Array:
	if sim.phase == "over":
		return []
	var mine: Dictionary = sim.cards.draw_risk(me)
	var theirs: Dictionary = sim.cards.draw_risk(1 - me)
	var en := RDSim.team_name(1 - me).to_upper()
	if int(mine["deck"]) == 0 and int(theirs["deck"]) == 0:
		return ["Both empty: HP decides", GOLD]
	if int(theirs["deck"]) == 0:
		return ["%s loses at next draw" % en, HP_GREEN]
	if int(mine["deck"]) == 0:
		return ["YOU lose at next draw", HP_RED]
	if mine["next_play_loses"]:
		return ["Next play = DEFEAT", HP_RED]
	return []
