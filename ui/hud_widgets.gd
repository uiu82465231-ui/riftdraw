class_name HudWidgets
extends RefCounted
## Custom-drawn HUD widgets used by BattleScreen (placeholder art, crisp bars).


class HeroPanel extends Control:
	signal hero_clicked(uid: int)
	signal order(uid: int, assignment: String)
	signal hold(uid: int)
	signal path_changed(uid: int, idx: int)

	var sim: RDSim
	var uid: int = -1
	var targetable: bool = false
	var path_btn: OptionButton
	var order_btns: Dictionary = {}

	func setup(p_sim: RDSim, p_uid: int) -> void:
		sim = p_sim
		uid = p_uid
		mouse_filter = Control.MOUSE_FILTER_STOP
		var u: RDUnit = sim.unit(uid)
		var x := 8.0
		for a in [["Top", "top"], ["Mid", "mid"], ["Bot", "bot"], ["Jgl", "jungle"], ["Boss", "boss"]]:
			var b := UIKit.button(a[0], func(): order.emit(uid, a[1]), Vector2(44, 26))
			b.position = Vector2(x, 160)
			b.add_theme_font_size_override("font_size", 12)
			b.tooltip_text = "Order hero to %s" % a[0]
			add_child(b)
			order_btns[a[1]] = b
			x += 47.0
		var hb := UIKit.button("Hold", func(): hold.emit(uid), Vector2(52, 26))
		hb.position = Vector2(x, 160)
		hb.add_theme_font_size_override("font_size", 12)
		hb.tooltip_text = "Hold position for 6s (still fights in range)"
		add_child(hb)
		path_btn = OptionButton.new()
		path_btn.focus_mode = Control.FOCUS_NONE
		path_btn.add_theme_font_size_override("font_size", 12)
		for i in sim.data.paths[u.def_id].size():
			var pth: Dictionary = sim.data.paths[u.def_id][i]
			path_btn.add_item(String(pth["name"]), i)
		path_btn.select(u.path_index)
		path_btn.position = Vector2(196, 6)
		path_btn.custom_minimum_size = Vector2(124, 24)
		path_btn.tooltip_text = "Auto-Buy Build Path (manual override)"
		path_btn.item_selected.connect(func(i): path_changed.emit(uid, i))
		add_child(path_btn)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			hero_clicked.emit(uid)
			accept_event()

	func _process(_d: float) -> void:
		queue_redraw()

	func _draw() -> void:
		var u: RDUnit = sim.unit(uid)
		var d: Dictionary = sim.data.heroes[u.def_id]
		var hc := Color(String(d["color"]))
		var t := sim.game_time
		var border := UIKit.BORDER
		if targetable and u.alive:
			border = Color(0.4, 1.0, 0.6)
		draw_style_box(UIKit.box(UIKit.PANEL, border, 10, 3 if targetable else 1), Rect2(Vector2.ZERO, size))
		# portrait
		var pc := Vector2(34, 40)
		draw_circle(pc, 27, UIKit.team_color(u.team))
		var por := UIKit.tex(String(d.get("portrait", "")))
		if por:
			draw_texture_rect(por, Rect2(pc - Vector2(24, 24), Vector2(48, 48)), false, Color.WHITE if u.alive else Color(0.35, 0.35, 0.38))
		else:
			draw_circle(pc, 23, hc.darkened(0.2) if u.alive else Color(0.25, 0.25, 0.28))
			UIKit.text_outlined(self, pc + Vector2(0, 6), String(d["short"]), 16, Color.WHITE)
		if not u.alive:
			UIKit.text_outlined(self, pc + Vector2(0, 6), String(d["short"]), 14, UIKit.HP_RED)
		UIKit.draw_role_icon(self, pc + Vector2(-20, -22), String(d["role"]), 8.0, UIKit.BLUE)
		var lv6 := u.level >= 6
		draw_circle(pc + Vector2(20, 20), 11, UIKit.GOLD if lv6 else Color(0.15, 0.15, 0.2))
		draw_arc(pc + Vector2(20, 20), 11, 0, TAU, 20, UIKit.GOLD, 1.5)
		UIKit.text(self, pc + Vector2(9, 25), str(u.level), 13, Color.BLACK if lv6 else Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 22)
		UIKit.text(self, Vector2(68, 22), String(d["name"]), 12, UIKit.TEXT, HORIZONTAL_ALIGNMENT_LEFT, 126)
		UIKit.text(self, Vector2(68, 40), "%s  -  %s" % [d["role"], u.assignment.to_upper()], 12, UIKit.MUTED)
		# HP / EXP
		UIKit.bar(self, Rect2(68, 48, 250, 10), u.hp_frac() if u.alive else 0.0, UIKit.HP_GREEN, Color(0, 0, 0, 0.6), u.shield_total() / maxf(1.0, u.max_hp))
		UIKit.text(self, Vector2(70, 57), "%d / %d" % [int(u.hp), int(u.max_hp)], 9, Color.WHITE)
		var need := sim.data.exp_needed(u.level)
		UIKit.bar(self, Rect2(68, 61, 250, 5), 1.0 if u.level >= sim.data.max_level() else u.exp / need, UIKit.EXP)
		# skills
		var skills: Array = d["skills"]
		for i in skills.size():
			var s: Dictionary = skills[i]
			var r := Rect2(8 + i * 158, 74, 152, 26)
			var unlocked := u.level >= int(s["unlock_level"])
			var cdmax := float(s["cooldown"]) * (1.0 - sim.combat.cdr_of(u))
			var cd := float(u.skill_cd[i])
			draw_rect(r, Color(0, 0, 0, 0.45))
			if unlocked:
				var ready := 1.0 - (cd / maxf(0.1, cdmax))
				draw_rect(Rect2(r.position, Vector2(r.size.x * clampf(ready, 0, 1), r.size.y)), hc.darkened(0.35) if cd > 0 else hc.darkened(0.05))
				UIKit.text(self, r.position + Vector2(6, 17), "S%d %s" % [i + 1, s["name"]], 11, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, 110)
				UIKit.text(self, r.position + Vector2(r.size.x - 38, 17), "%.0fs" % cd if cd > 0 else "READY", 10, Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT, 34)
			else:
				draw_rect(r, Color(0.3, 0.25, 0.1, 0.5), false, 1.0)
				UIKit.text(self, r.position + Vector2(6, 17), "S2 locked - unlocks at Lv.6", 11, UIKit.GOLD.darkened(0.2))
		# items
		for k in 3:
			var r := Rect2(8 + k * 104, 106, 100, 22)
			draw_rect(r, Color(0, 0, 0, 0.4))
			draw_rect(r, UIKit.BORDER, false, 1.0)
			if k < u.items.size():
				UIKit.text(self, r.position + Vector2(5, 15), String(sim.data.items[u.items[k]]["name"]), 11, UIKit.GOLD, HORIZONTAL_ALIGNMENT_LEFT, 92)
			elif k == u.items.size():
				var nx := sim.combat.next_item(u)
				if nx != "":
					UIKit.text(self, r.position + Vector2(5, 15), "next: %s %dg" % [sim.data.items[nx]["name"], int(sim.data.items[nx]["cost"])], 9, UIKit.MUTED, HORIZONTAL_ALIGNMENT_LEFT, 92)
		# status line
		var status := ""
		var scol := UIKit.MUTED
		if u.mode == "dead" or not u.alive:
			if u.awaiting_respawn:
				status = "READY TO RESPAWN - choose a lane"
				scol = UIKit.TEAL
			else:
				status = "Dead - respawn in %.0fs" % maxf(0.0, u.respawn_at - t)
				scol = UIKit.HP_RED
		else:
			var parts: Array = []
			if u.retreating:
				parts.append("retreating")
			if t < u.hold_until:
				parts.append("holding %.0fs" % (u.hold_until - t))
			if u.root_until > t:
				parts.append("ROOTED")
			if u.stun_until > t:
				parts.append("STUNNED")
			status = ", ".join(parts)
		var cmd_cd := sim.cards.hero_cmd_cooldown_left(u.team, u.def_id)
		if cmd_cd > 0.0:
			status += ("  |  " if status != "" else "") + "Cmd CD %.1fs" % cmd_cd
		UIKit.text(self, Vector2(8, 148), status, 11, scol, HORIZONTAL_ALIGNMENT_LEFT, 310)
		for a in order_btns:
			var b: Button = order_btns[a]
			b.disabled = not u.alive
			b.modulate = Color(0.6, 1.0, 0.9) if u.assignment == a else Color.WHITE


class DeckWidget extends Control:
	var sim: RDSim
	var team: int = 0

	func _process(_d: float) -> void:
		queue_redraw()

	func _draw() -> void:
		var pl: RDPlayer = sim.players[team]
		draw_style_box(UIKit.box(UIKit.PANEL, UIKit.BORDER, 10, 1), Rect2(Vector2.ZERO, size))
		# deck stack
		var dr := Rect2(16, 30, 64, 88)
		for k in 3:
			draw_style_box(UIKit.box(Color(0.18, 0.2, 0.3), UIKit.TEAL.darkened(0.4), 6, 1), Rect2(dr.position + Vector2(k * 3, -k * 3), dr.size))
		var warn := pl.deck.size() == 0
		UIKit.text_outlined(self, dr.get_center() + Vector2(4, 4), str(pl.deck.size()), 26, UIKit.HP_RED if warn else Color.WHITE)
		UIKit.text(self, Vector2(10, 20), "DECK  %s" % sim.data.deck_name(String(sim.deck_ids[team])), 12, UIKit.MUTED, HORIZONTAL_ALIGNMENT_LEFT, size.x - 16)
		# round ring
		var rc := Vector2(122, 66)
		var round_len := float(sim.bal["round_seconds"])
		var frac := sim.round_elapsed / round_len
		draw_arc(rc, 30, 0, TAU, 48, Color(0, 0, 0, 0.5), 7)
		draw_arc(rc, 30, -PI / 2, -PI / 2 + TAU * frac, 48, UIKit.TEAL, 7)
		UIKit.text(self, rc + Vector2(-30, -2), "R%d" % sim.round_num, 13, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 60)
		UIKit.text(self, rc + Vector2(-30, 14), "%ds" % int(ceil(sim.round_time_left())), 12, UIKit.MUTED, HORIZONTAL_ALIGNMENT_CENTER, 60)
		# draw progress
		UIKit.text(self, Vector2(10, 146), "DRAW PROGRESS", 11, UIKit.MUTED)
		var every := int(sim.bal["bonus_draw_every"])
		for k in every:
			var c := Vector2(30 + k * 34, 168)
			draw_circle(c, 12, UIKit.GOLD if k < pl.progress else Color(0, 0, 0, 0.5))
			draw_arc(c, 12, 0, TAU, 20, UIKit.GOLD, 1.5)
		UIKit.text(self, Vector2(100, 174), "%d / %d" % [pl.progress, every], 18, Color.WHITE)
		var en: RDPlayer = sim.players[1 - team]
		UIKit.text(self, Vector2(10, 198), "You %d  -  %s %d" % [pl.deck.size(), RDSim.team_name(1 - team), en.deck.size()], 12, UIKit.TEXT)
		var short: Array = UIKit.deck_pressure_short(sim, team)
		if short.is_empty():
			UIKit.text(self, Vector2(10, 220), "Play 2 cards -> Draw 1", 11, UIKit.MUTED)
		else:
			var r := Rect2(4, 205, size.x - 8, 24)
			draw_rect(r, Color(short[1], 0.18))
			draw_rect(r, short[1], false, 1.5)
			UIKit.text(self, Vector2(8, 222), String(short[0]), 12, short[1], HORIZONTAL_ALIGNMENT_LEFT, size.x - 14)


class BackrowView extends Control:
	## Own Backrow (5 slots). Slot numbers = real Backrow slot = the number on the map pin.
	var sim: RDSim
	var team: int = 0
	var hover_slot: int = -1
	var highlight_slot: int = -1

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_PASS
		mouse_exited.connect(func(): hover_slot = -1)

	func slot_rect(slot: int) -> Rect2:
		var w := (size.x - 4 * 6) / 5.0
		return Rect2(slot * (w + 6), 0, w, size.y)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseMotion:
			hover_slot = -1
			for slot in 5:
				if slot_rect(slot).has_point(event.position):
					hover_slot = slot

	func _process(_d: float) -> void:
		queue_redraw()

	func _draw() -> void:
		var entries: Array = RDView.public_backrow(sim, team, team)
		for e in entries:
			var slot := int(e["slot"])
			var r := slot_rect(slot)
			var w := r.size.x
			var hl: bool = slot == highlight_slot and e["occupied"]
			if not e["occupied"]:
				draw_style_box(UIKit.box(Color(0.1, 0.12, 0.14, 0.6), UIKit.TEAL.darkened(0.5), 8, 1), r)
				UIKit.text(self, r.position + Vector2(8, 20), "Backrow %d" % (slot + 1), 13, UIKit.MUTED)
				UIKit.text(self, r.position + Vector2(8, 39), "empty", 12, UIKit.MUTED.darkened(0.3))
				continue
			var act: bool = e["state"] == "activated"
			var border: Color = Color(1, 0.9, 0.3) if act else UIKit.card_color("trap")
			if hl:
				border = Color(0.6, 1.0, 1.0)
			draw_style_box(UIKit.box(Color(0.14, 0.27, 0.22) if hl else Color(0.12, 0.22, 0.16), border, 8, 3 if hl else 2), r)
			draw_circle(r.position + Vector2(16, 17), 11, UIKit.BLUE)
			UIKit.text(self, r.position + Vector2(5, 22), str(slot + 1), 14, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 22)
			UIKit.text(self, r.position + Vector2(32, 21), UIKit.backrow_card_label(sim, e), 13, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, w - 36)
			var st := UIKit.backrow_status(sim, e)
			UIKit.text(self, r.position + Vector2(8, 41), "%s - %s" % [e["bridge_name"], st], 12, UIKit.GOLD if e["armed"] else UIKit.MUTED.lightened(0.2), HORIZONTAL_ALIGNMENT_LEFT, w - 12)
			if e["revealed"]:
				UIKit.text(self, r.position + Vector2(w - 62, 21), "revealed", 10, UIKit.HP_RED)


class EnemyPanel extends Control:
	## Enemy public info. Face-down cards stay "Face-down card" until the rules reveal them.
	signal slot_clicked(slot: int)
	var sim: RDSim
	var team: int = 1
	var targeting: bool = false
	var debug_reveal: bool = false
	var hover_slot: int = -1
	var highlight_slot: int = -1

	func _ready() -> void:
		mouse_exited.connect(func(): hover_slot = -1)

	func _process(_d: float) -> void:
		queue_redraw()

	func slot_rect(slot: int) -> Rect2:
		return Rect2(10, 112 + slot * 34, size.x - 20, 31)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseMotion:
			hover_slot = -1
			for slot in 5:
				if slot_rect(slot).has_point(event.position):
					hover_slot = slot
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			for slot in 5:
				if slot_rect(slot).has_point(event.position):
					slot_clicked.emit(slot)
					accept_event()

	func _draw() -> void:
		var pl: RDPlayer = sim.players[team]
		draw_style_box(UIKit.box(UIKit.PANEL, UIKit.RED.darkened(0.3), 10, 1), Rect2(Vector2.ZERO, size))
		UIKit.text(self, Vector2(10, 22), "ENEMY (Red AI)", 15, UIKit.RED)
		UIKit.text(self, Vector2(130, 22), "Deck: %s" % sim.data.deck_name(String(sim.deck_ids[team])), 12, UIKit.MUTED, HORIZONTAL_ALIGNMENT_RIGHT, size.x - 140)
		UIKit.text(self, Vector2(10, 44), "Hand %d   Deck %d   Draw %d/2" % [pl.hand.size(), pl.deck.size(), pl.progress], 13, UIKit.TEXT)
		for k in pl.hand.size():
			draw_style_box(UIKit.box(Color(0.3, 0.12, 0.12), UIKit.RED.darkened(0.2), 4, 1), Rect2(10 + k * 22, 54, 20, 30))
		var g := "Gold %d" % int(pl.gold)
		if sim.combat.has_boss_buff(team):
			g += "   BOSS BUFF"
		UIKit.text(self, Vector2(10, 104), g, 12, UIKit.GOLD)
		var entries: Array = RDView.public_backrow(sim, 1 - team, team)
		for e in entries:
			var slot := int(e["slot"])
			var r := slot_rect(slot)
			var occ: bool = e["occupied"]
			var border := UIKit.BORDER
			if targeting and occ:
				border = Color(1, 0.4, 1.0)
			if slot == highlight_slot and occ:
				border = Color(0.6, 1.0, 1.0)
			draw_style_box(UIKit.box(Color(0.14, 0.1, 0.12), border, 5, 2 if (targeting or slot == highlight_slot) and occ else 1), r)
			draw_circle(r.position + Vector2(14, 15.5), 10, UIKit.RED if occ else Color(0.25, 0.2, 0.22))
			UIKit.text(self, r.position + Vector2(4, 20.5), str(slot + 1), 13, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 20)
			if not occ:
				UIKit.text(self, r.position + Vector2(30, 20), "empty", 11, UIKit.MUTED)
				continue
			var label := UIKit.backrow_card_label(sim, e)
			if debug_reveal and not e["known"]:
				label = "[DEBUG] " + sim.data.card_name(pl.backrow[slot]["id"])
			UIKit.text(self, r.position + Vector2(30, 13), label, 12, Color(1, 0.85, 0.8) if e["known"] else UIKit.TEXT, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 36)
			UIKit.text(self, r.position + Vector2(30, 27), "%s - %s" % [e["bridge_name"], UIKit.backrow_status(sim, e)], 10, UIKit.MUTED.lightened(0.2), HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 36)
		if debug_reveal:
			var names: Array = []
			for c in pl.hand:
				names.append(sim.data.card_name(c["id"]))
			draw_multiline_string(UIKit.font(), Vector2(10, 290), "[DEBUG] hand: " + ", ".join(names), HORIZONTAL_ALIGNMENT_LEFT, size.x - 20, 10, 2, UIKit.PURPLE)


class ChainView extends Control:
	var sim: RDSim
	var my_team: int = 0
	var last_log: Array = []
	var last_log_time: float = -99.0

	func _process(_d: float) -> void:
		queue_redraw()

	func _draw() -> void:
		var c: RDCards = sim.cards
		var active := c.chain_active()
		var border := Color(1, 0.85, 0.3) if active else UIKit.BORDER
		draw_style_box(UIKit.box(UIKit.PANEL, border, 10, 2 if active else 1), Rect2(Vector2.ZERO, size))
		UIKit.text(self, Vector2(10, 22), "CHAIN STACK  (cap 1+%d)" % sim.max_chain_responses, 14, UIKit.GOLD if active else UIKit.MUTED)
		if not active:
			UIKit.text(self, Vector2(10, 46), "No chain. Last resolution:", 11, UIKit.MUTED)
			var y := 66.0
			for line in last_log:
				draw_multiline_string(UIKit.font(), Vector2(10, y), String(line), HORIZONTAL_ALIGNMENT_LEFT, size.x - 20, 11, 2, UIKit.TEXT)
				y += 34.0
			return
		var mode := "FULL PAUSE" if sim.pause_mode else "TACTICAL SLOW x%.2f" % float(sim.bal["tactical_slow_scale"])
		UIKit.text(self, Vector2(10, 42), mode + "  -  resolves LAST -> FIRST", 11, UIKit.TEAL)
		var n := c.chain.size()
		for i in range(n - 1, -1, -1):
			var l: Dictionary = c.chain[i]
			var y := 52.0 + (n - 1 - i) * 52.0
			var r := Rect2(10, y, size.x - 20, 46)
			var col := UIKit.team_color(int(l["owner"]))
			draw_style_box(UIKit.box(col.darkened(0.7), col, 6, 2), r)
			var who := "YOU" if int(l["owner"]) == my_team else "ENEMY"
			UIKit.text(self, r.position + Vector2(8, 18), "L%d  %s  %s" % [i + 1, who, sim.data.card_name(l["card_id"])], 13, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 16)
			UIKit.text(self, r.position + Vector2(8, 36), _target_text(l), 10, UIKit.MUTED, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 16)
		var yb := 52.0 + n * 52.0 + 4.0
		var mine := c.priority == my_team
		var who2 := "YOUR RESPONSE" if mine else "Enemy deciding..."
		UIKit.text(self, Vector2(10, yb + 14), "%s   slots left: %d" % [who2, c.open_slots()], 13, Color(1, 1, 0.6) if mine else UIKit.MUTED)
		var foot := footer_text()
		if foot != "":
			UIKit.text(self, Vector2(10, yb + 32), foot, 11, UIKit.MUTED)
		elif mine:
			UIKit.bar(self, Rect2(10, yb + 22, size.x - 20, 8), c.window_left / c.window_seconds(), Color(1, 0.8, 0.3))

	## Anti-tell: the opponent's window never shows a timer or "no legal response" - those would
	## leak whether they hold a response. Timers / auto-pass notes exist for our own window only.
	func footer_text() -> String:
		var c: RDCards = sim.cards
		if not c.chain_active() or c.priority != my_team:
			return ""
		if c.auto_pass_left >= 0.0:
			return "no legal response - auto-pass %.1fs" % c.auto_pass_left
		return ""

	func _target_text(l: Dictionary) -> String:
		var t: Dictionary = l["target"]
		if t.has("pos"):
			return "area @ (%d, %d)" % [int(t["pos"].x), int(t["pos"].y)]
		if t.has("hero") and int(t["hero"]) >= 0:
			var u := sim.unit(int(t["hero"]))
			return "-> %s %s" % [RDSim.team_name(u.team), sim.data.hero_name(u.def_id)] if u else ""
		if t.has("slot"):
			return "-> enemy Backrow slot %d" % (int(t["slot"]) + 1)
		if t.has("unit"):
			var s := sim.unit(int(t["unit"]))
			return "-> %s %s" % [RDSim.team_name(s.team), s.kind if s.kind == "base" else s.lane + " tower"] if s else ""
		if int(l["bridge"]) >= 0:
			return "trap @ %s" % sim.map.bridges[int(l["bridge"])]["name"]
		return ""


class ResponseBar extends Control:
	## Sits right above the hand. During OUR response window it shows the latest Chain card, its
	## target, the time left and a Pass button. During the OPPONENT's window it only says we are
	## waiting (no timer, no "no legal response" note: anti-tell). Also shows the targeting prompt.
	signal pass_pressed
	var sim: RDSim
	var my_team: int = 0
	var playable_names: Array = []
	var targeting_text: String = ""
	var pass_btn: Button
	var state: String = "hidden"      # hidden | respond | auto | waiting | targeting

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_PASS
		pass_btn = UIKit.button("PASS  (Space)", func(): pass_pressed.emit(), Vector2(190, 48))
		pass_btn.add_theme_font_size_override("font_size", 18)
		pass_btn.position = Vector2(size.x - 200, (size.y - 48) * 0.5)
		add_child(pass_btn)

	func _process(_d: float) -> void:
		var c: RDCards = sim.cards
		if c.chain_active() and c.priority == my_team:
			state = "auto" if c.auto_pass_left >= 0.0 else "respond"
		elif c.chain_active():
			state = "waiting"
		elif targeting_text != "":
			state = "targeting"
		else:
			state = "hidden"
		visible = state != "hidden"
		pass_btn.visible = state == "respond"
		pass_btn.modulate = Color(1.0, 0.85, 0.3) if advice() != "" else Color.WHITE
		queue_redraw()

	## Only for cases the card effects settle for certain. If the opponent's Backrow Breaker targets
	## our Backrow and we hold priority, a counter-activation (if legal) has already happened, and no
	## Response in the game (Phase Step, Anchor Sigil, Brace) or Breaker stops a destroy - so say so.
	func advice() -> String:
		var c: RDCards = sim.cards
		if not c.chain_active() or c.priority != my_team:
			return ""
		var l: Dictionary = c.chain[c.chain.size() - 1]
		if int(l["owner"]) != my_team and l["card_id"] == "backrow_breaker" and int(l["target"].get("team", -1)) == my_team:
			return "None of your cards can stop Backrow Breaker destroying your Backrow %d - Phase Step, Anchor Sigil and Brace don't protect it. Pass to let it resolve." % (int(l["target"]["slot"]) + 1)
		return ""

	func latest_link_text() -> String:
		var c: RDCards = sim.cards
		if not c.chain_active():
			return ""
		var l: Dictionary = c.chain[c.chain.size() - 1]
		var who := "You" if int(l["owner"]) == my_team else "Enemy"
		return "L%d  %s played %s  %s" % [c.chain.size(), who, sim.data.card_name(l["card_id"]), target_text(l)]

	func target_text(l: Dictionary) -> String:
		var t: Dictionary = l["target"]
		if t.has("pos"):
			var names: Array = []
			var r := float(sim.data.cards[l["card_id"]].get("radius", 100))
			for uid in sim.combat.heroes[my_team]:
				var u: RDUnit = sim.unit_by_id[uid]
				if u.alive and u.pos.distance_to(t["pos"]) <= r + u.radius:
					names.append(u.def_id.capitalize())
			return "-> area hitting your %s" % ", ".join(names) if not names.is_empty() else "-> area (none of your heroes)"
		if t.has("hero") and int(t["hero"]) >= 0:
			var u := sim.unit(int(t["hero"]))
			if u:
				return "-> %s %s" % ["your" if u.team == my_team else "enemy", sim.data.hero_name(u.def_id)]
		if t.has("slot"):
			return "-> %s Backrow %d" % ["your" if int(t["team"]) == my_team else "enemy", int(t["slot"]) + 1]
		if t.has("unit"):
			var s := sim.unit(int(t["unit"]))
			if s:
				return "-> %s %s" % ["your" if s.team == my_team else "enemy", "Inner Base" if s.kind == "base" else s.lane.capitalize() + " tower"]
		if int(l.get("bridge", -1)) >= 0:
			return "(trap at %s)" % sim.map.bridges[int(l["bridge"])]["name"]
		return ""

	func _draw() -> void:
		if state == "hidden":
			return
		var c: RDCards = sim.cards
		var border := UIKit.BORDER
		var title := ""
		var title_col := UIKit.TEXT
		match state:
			"respond":
				border = Color(1, 0.85, 0.3)
				title = "YOUR RESPONSE  -  %.1fs" % c.window_left
				title_col = Color(1, 0.9, 0.45)
			"auto":
				border = UIKit.BORDER
				title = "No legal response - passing..."
				title_col = UIKit.MUTED
			"waiting":
				title = "Waiting for the enemy's response..."
				title_col = UIKit.MUTED
			"targeting":
				border = UIKit.TEAL
				title = "CHOOSE A TARGET"
				title_col = UIKit.TEAL
		draw_style_box(UIKit.box(Color(0.05, 0.06, 0.09, 0.93), border, 10, 2), Rect2(Vector2.ZERO, size))
		var text_w := size.x - (220.0 if state == "respond" else 24.0)
		UIKit.text(self, Vector2(14, 26), title, 19, title_col, HORIZONTAL_ALIGNMENT_LEFT, text_w)
		if state == "targeting":
			UIKit.text(self, Vector2(14, 54), targeting_text, 15, UIKit.TEXT, HORIZONTAL_ALIGNMENT_LEFT, text_w)
			return
		UIKit.text(self, Vector2(14, 52), latest_link_text(), 15, UIKit.TEXT, HORIZONTAL_ALIGNMENT_LEFT, text_w)
		if state == "respond":
			UIKit.bar(self, Rect2(14, 62, text_w - 14, 6), c.window_left / c.window_seconds(), Color(1, 0.8, 0.3))
			var hint := "Playable now: %s   -   last card resolves first" % ", ".join(playable_names) if not playable_names.is_empty() else "Nothing playable - Pass"
			var hint_col := UIKit.MUTED.lightened(0.25)
			var adv := advice()
			if adv != "":
				hint = adv
				hint_col = Color(1.0, 0.8, 0.35)
			if targeting_text != "":
				hint = targeting_text
				hint_col = UIKit.TEAL
			UIKit.text(self, Vector2(14, 84), hint, 13, hint_col, HORIZONTAL_ALIGNMENT_LEFT, text_w)
		elif state == "waiting":
			UIKit.text(self, Vector2(14, 78), "Chain slots left: %d   -   details in the Chain Stack panel" % c.open_slots(), 12, UIKit.MUTED, HORIZONTAL_ALIGNMENT_LEFT, text_w)
