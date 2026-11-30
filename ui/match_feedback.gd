class_name MatchFeedback
extends Control
## Event-driven presentation for a match: sounds, map effects and the "Resolving" strip.
## Fed ONLY from sim events after they happened (BattleScreen._drain_events). It never submits
## commands, never changes the Chain clock or LIFO order, and keeps no state the sim reads, so
## determinism / replays are untouched.
##
## The Chain resolves inside one sim tick; the strip replays those links one by one in the real
## LIFO order (about 0.6s each) and fires each link's map effect + sound as it is highlighted.
## Anti-tell: only public facts are shown (played cards, pins, revealed traps, results).

const STEP := 0.62          # seconds per highlighted link (real time)
const HOLD := 1.4           # keep the last result on screen
const MAX_QUEUE := 8

var sim: RDSim
var view: BattleView3D
var me: int = 0
var queue: Array = []       # pending resolved links
var current: Dictionary = {}
var _t: float = 0.0
var _chain_total: int = 0
var _chain_index: int = 0
var shown: Array = []       # log of highlighted links (tests / debug): "L2 brace"
var base_announced := [false, false]
var banner_cb: Callable     # BattleScreen.banner(text, color)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for t in 2:
		base_announced[t] = sim.combat.base_vulnerable(t)


## Everything a Rematch / Retry / menu must not inherit is owned by this node and the map view,
## which are rebuilt per match; clear() also empties it in place (tests, debug).
func clear() -> void:
	queue.clear()
	current = {}
	_t = 0.0
	visible = false


func busy() -> bool:
	return not current.is_empty() or not queue.is_empty()


# ------------------------------------------------------------------ events

func on_event(e: Dictionary) -> void:
	match String(e["type"]):
		"chain_open":
			Sfx.play("chain_open")
			_played(e)
			_chain_total = 1
		"chain_link":
			Sfx.play("chain_link")
			_played(e)
			_chain_total = int(e["link"])
		"chain_resolved":
			_chain_index = 0
		"link_resolved":
			if queue.size() >= MAX_QUEUE:
				queue.pop_front()
			var q: Dictionary = e.duplicate()
			q["total"] = maxi(_chain_total, int(e["link"]))
			queue.append(q)
		"trap_set":
			Sfx.play("trap_set")
			var tp := view.pin_pos(int(e["team"]), int(e["bridge"]))
			view.add_fx(tp, "", UIKit.team_color(int(e["team"])), 0.6, 0, "ring", 34.0)
		"trap_triggered":
			Sfx.play("trap_trigger")
			var tr = sim.players[int(e["team"])].backrow[int(e["slot"])]
			if tr != null:
				var bp: Vector2 = sim.map.bridges[int(tr["bridge"])]["pos"]
				view.add_fx(bp, "", Color(1.0, 0.85, 0.3), 1.1, 0, "pillar")
				view.add_fx(bp, "", Color(1.0, 0.85, 0.3), 0.9, 0, "ring", 95.0)
				view.add_fx(bp, "TRAP: %s" % sim.data.card_name(e["card"]), Color(1.0, 0.9, 0.45), 2.2, 22)
		"tower_destroyed":
			var tw := sim.unit(int(e["uid"]))
			var tpos: Vector2 = tw.pos if tw else Vector2.ZERO
			Sfx.play("tower_break")
			view.shake(0.9)
			view.add_fx(tpos, "", Color(1.0, 0.55, 0.2), 1.2, 0, "ring", 120.0)
			view.add_fx(tpos, "%s %s TOWER DOWN" % [RDSim.team_name(int(e["team"])).to_upper(), String(e["lane"]).to_upper()], Color(1.0, 0.7, 0.35), 2.6, 24)
			_check_base_open(int(e["team"]))
		"hero_killed":
			Sfx.play("hit", 0.8)
		"match_over":
			var w := int(e["winner"])
			Sfx.play("victory" if w == me else ("defeat" if w != 2 else "chain_resolve"))


## Inner Base becomes attackable the moment the rules say so (first Outer Tower of that team falls).
func _check_base_open(team: int) -> void:
	if base_announced[team] or not sim.combat.base_vulnerable(team):
		return
	base_announced[team] = true
	var b := sim.combat.base(team)
	if b == null:
		return
	Sfx.play("base_open")
	view.add_fx(b.pos, "", UIKit.HP_RED, 1.6, 0, "ring", 140.0)
	view.add_fx(b.pos + Vector2(0, -30), "INNER BASE EXPOSED", UIKit.HP_RED.lightened(0.3), 3.0, 24)


## A card was played into the Chain: public, so both players see what and where.
func _played(e: Dictionary) -> void:
	Sfx.play("card_play")
	var n := sim.cards.chain.size()
	if n == 0:
		return
	var l: Dictionary = sim.cards.chain[n - 1]
	var p := link_pos(l)
	if p != Vector2.INF:
		var who := "YOU" if int(l["owner"]) == me else "ENEMY"
		view.add_fx(p + Vector2(0, -24), "%s: %s" % [who, sim.data.card_name(l["card_id"])], UIKit.team_color(int(l["owner"])).lightened(0.35), 1.6, 17)


## World position a chain link points at (public target info only).
func link_pos(l: Dictionary) -> Vector2:
	var tg: Dictionary = l.get("target", {})
	if tg.has("pos"):
		return tg["pos"]
	if tg.has("unit"):
		var s := sim.unit(int(tg["unit"]))
		if s:
			return s.pos
	if tg.has("hero") and int(tg["hero"]) >= 0:
		var h := sim.unit(int(tg["hero"]))
		if h and h.alive:
			return h.pos
	if tg.has("slot") and tg.has("team"):
		var tr = sim.players[int(tg["team"])].backrow[int(tg["slot"])]
		if tr != null:
			return view.pin_pos(int(tg["team"]), int(tr["bridge"]))
	if int(l.get("bridge", -1)) >= 0:
		return sim.map.bridges[int(l["bridge"])]["pos"]
	return Vector2.INF


# ------------------------------------------------------------------ resolve strip

func _process(delta: float) -> void:
	if current.is_empty():
		if queue.is_empty():
			visible = false
			return
		_show(queue.pop_front())
	_t += delta
	var step := STEP if queue.size() < 3 else STEP * 0.5   # catch up during 4x bursts
	if _t >= (step if not queue.is_empty() else HOLD):
		current = {}
		_t = 0.0
	queue_redraw()


func _show(q: Dictionary) -> void:
	current = q
	_t = 0.0
	visible = true
	shown.append("L%d %s" % [int(q["link"]), q["card"]])
	if shown.size() > 60:
		shown = shown.slice(30)
	var cid := String(q["card"])
	var owner := int(q["owner"])
	var neg: bool = q.get("negated", false)
	var col := UIKit.team_color(owner).lightened(0.3)
	var units: Array = q.get("units", [])
	if neg:
		Sfx.play("chain_resolve", 0.7)
		var p := _entry_pos(q)
		if p != Vector2.INF:
			view.add_fx(p, "NO EFFECT - " + String(q["text"]).to_upper(), UIKit.MUTED.lightened(0.2), 2.0, 17)
		return
	match cid:
		"brace":
			Sfx.play("brace")
			for uid in units:
				var u := sim.unit(int(uid))
				if u:
					view.add_fx(u.pos, "", UIKit.SHIELD, 0.8, 0, "ring", 40.0)
					view.add_fx(u.pos + Vector2(0, -20), "+%d SHIELD" % int(q.get("amount", 0.0)), UIKit.SHIELD, 1.8, 19)
		"backrow_breaker":
			Sfx.play("breaker")
			var d: Dictionary = q.get("destroyed", {})
			if not d.is_empty():
				var pp := view.pin_pos(int(d["team"]), int(d["bridge"]))
				view.add_fx(pp, "", UIKit.PURPLE, 0.9, 0, "shatter")
				var what := "SET CARD DESTROYED" if String(d["state"]) == "set" else "CARD DESTROYED - its effect still resolves"
				view.add_fx(pp + Vector2(0, -22), what, UIKit.PURPLE.lightened(0.35), 2.2, 18)
		"rift_burst":
			Sfx.play("chain_resolve")
			var tp: Dictionary = q.get("target", {})
			if tp.has("pos"):
				view.add_fx(tp["pos"], "", Color(0.6, 0.5, 1.0), 0.8, 0, "ring", float(sim.data.cards["rift_burst"]["radius"]))
			for uid in units:
				var u2 := sim.unit(int(uid))
				if u2:
					Sfx.play("hit")
					view.add_fx(u2.pos + Vector2(0, -16), "HIT", Color(0.8, 0.7, 1.0), 1.2, 15)
		"false_crossing", "anchor_sigil":
			Sfx.play("chain_resolve")
			for uid in units:
				var u3 := sim.unit(int(uid))
				if u3:
					view.add_fx(u3.pos, "", Color(0.35, 0.95, 0.45), 0.9, 0, "ring", 34.0)
					view.add_fx(u3.pos + Vector2(0, -20), "ROOTED" if cid == "false_crossing" else "ANCHORED", Color(0.55, 1.0, 0.6), 1.8, 19)
		"snare_decoy":
			Sfx.play("chain_resolve")
			for uid in units:
				var u4 := sim.unit(int(uid))
				if u4:
					view.add_fx(u4.pos + Vector2(0, -20), "SLOWED", Color(0.55, 1.0, 0.6), 1.6, 17)
		"phase_step":
			Sfx.play("chain_resolve", 1.2)
			for uid in units:
				var u5 := sim.unit(int(uid))
				if u5:
					view.add_fx(u5.pos + Vector2(0, -20), "PHASED BACK", Color(0.5, 0.9, 1.0), 1.6, 17)
		"mark_for_siege":
			Sfx.play("chain_resolve")
			for uid in units:
				var s := sim.unit(int(uid))
				if s:
					view.add_fx(s.pos, "", Color(1.0, 0.7, 0.3), 0.9, 0, "ring", 70.0)
					view.add_fx(s.pos + Vector2(0, -40), "MARKED", Color(1.0, 0.75, 0.35), 2.0, 20)
		"siege_strike":
			Sfx.play("hit", 0.7)
			for uid in units:
				var s2 := sim.unit(int(uid))
				if s2:
					view.shake(0.35)
					view.add_fx(s2.pos, "", Color(1.0, 0.55, 0.2), 0.9, 0, "ring", 80.0)
					view.add_fx(s2.pos + Vector2(0, -40), "-%d" % int(q.get("amount", 0.0)), Color(1.0, 0.6, 0.3), 2.0, 26)
		_:
			Sfx.play("chain_resolve")
	if not units.is_empty() or cid == "backrow_breaker":
		return
	var p2 := _entry_pos(q)
	if p2 != Vector2.INF:
		view.add_fx(p2, String(q["text"]), col, 1.6, 16)


func _entry_pos(q: Dictionary) -> Vector2:
	var tg: Dictionary = q.get("target", {})
	if tg.has("pos"):
		return tg["pos"]
	for k in ["unit", "hero"]:
		if tg.has(k) and int(tg[k]) >= 0:
			var u := sim.unit(int(tg[k]))
			if u:
				return u.pos
	var d: Dictionary = q.get("destroyed", {})
	if not d.is_empty():
		return view.pin_pos(int(d["team"]), int(d["bridge"]))
	if int(q.get("bridge", -1)) >= 0:
		return sim.map.bridges[int(q["bridge"])]["pos"]
	return Vector2.INF


func _draw() -> void:
	if current.is_empty():
		return
	var cid := String(current["card"])
	var def: Dictionary = sim.data.cards.get(cid, {})
	var owner := int(current["owner"])
	var neg: bool = current.get("negated", false)
	var tc := UIKit.team_color(owner)
	draw_style_box(UIKit.box(Color(0.05, 0.06, 0.08, 0.92), tc, 8, 2), Rect2(Vector2.ZERO, size))
	var art := Rect2(6, 6, 96, size.y - 12)
	var t := UIKit.tex(String(def.get("art", "")))
	if t:
		draw_texture_rect(t, art, false, Color(0.5, 0.5, 0.55) if neg else Color.WHITE)
	UIKit.draw_type_badge(self, art.position + Vector2(10, art.size.y - 10), String(def.get("type", "")), 8.0)
	var total := int(current.get("total", 1))
	var who := "YOU" if owner == me else "ENEMY"
	UIKit.text(self, Vector2(112, 20), "RESOLVING L%d of %d  -  %s" % [int(current["link"]), total, who], 13, UIKit.GOLD)
	UIKit.text(self, Vector2(112, 40), String(def.get("name", cid)), 17, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, size.x - 120)
	var res := String(current["text"])
	UIKit.text(self, Vector2(112, 60), ("NO EFFECT: " if neg else "") + res, 14, UIKit.HP_RED.lightened(0.2) if neg else Color(0.7, 1.0, 0.75), HORIZONTAL_ALIGNMENT_LEFT, size.x - 120)
