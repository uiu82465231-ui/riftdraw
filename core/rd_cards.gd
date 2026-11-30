class_name RDCards
extends RefCounted
## Deck / hand / draw economy, 5-slot Backrow with hidden traps, and the LIFO Chain.
##
## Chain model
## - A chain opens when a card is played outside a chain (Hero Command, Response, Removal) or a
##   Set trap's trigger fires. Link 1 = opener.
## - Priority then alternates: after each new link the OTHER player gets a response window
##   (chain_window_seconds of REAL time; the battlefield runs in Tactical Slow meanwhile).
##   Passing (or timing out) closes the chain and it resolves Last -> First.
## - max_chain_responses caps responses (default 2 -> 3 links; 3 -> 4 links for A/B tests).
## - Destroy != Negate: destroying an activated trap's card never stops its link from resolving.

var sim
var data: RDData
var bal: Dictionary

var chain: Array = []           # [{owner, card_id, uid, kind:"card"|"trap", target, slot, bridge, negated}]
var chain_id: int = 0
var priority: int = -1
var window_left: float = 0.0
var auto_pass_left: float = -1.0
var next_uid: int = 1
var last_resolution_order: Array = []
var resolution_log: Array = []


func _init(p_sim) -> void:
	sim = p_sim
	data = sim.data
	bal = data.balance


func new_card_uid() -> int:
	next_uid += 1
	return next_uid


func setup_decks() -> void:
	for t in 2:
		var pl: RDPlayer = sim.players[t]
		var deck := data.deck_list(String(sim.deck_ids[t]))
		sim.rng.shuffle(deck)
		pl.deck = deck
		for i in int(bal["starting_hand"]):
			pl.hand.append({"uid": new_card_uid(), "id": pl.deck.pop_back()})


# ================================================================== state queries

func max_responses() -> int:
	return sim.max_chain_responses


func chain_active() -> bool:
	return not chain.is_empty()


func open_slots() -> int:
	if not chain_active():
		return max_responses()
	return max_responses() - (chain.size() - 1)


func window_seconds() -> float:
	return float(bal["pause_window_seconds"]) if sim.pause_mode else float(bal["chain_window_seconds"])


func card_def(cid: String) -> Dictionary:
	return data.cards[cid]


func _hero_of(cid: String) -> String:
	return String(card_def(cid).get("hero", ""))


func relief_available(team: int) -> bool:
	var pl: RDPlayer = sim.players[team]
	if pl.relief_round == sim.round_num:
		return false
	for c in pl.hand:
		var h := _hero_of(c["id"])
		if h != "" and not sim.combat.hero_alive(team, h):
			return true
	return false


func hero_cmd_cooldown_left(team: int, hero_id: String) -> float:
	return maxf(0.0, float(sim.players[team].hero_cmd_ready.get(hero_id, -999.0)) - sim.game_time)


## Can `team` legally add a link right now (used for anti-tell auto-pass)?
func has_legal_response(team: int) -> bool:
	if open_slots() <= 0:
		return false
	for c in sim.players[team].hand:
		if _has_any_target(team, card_def(c["id"])) and String(card_def(c["id"])["type"]) in ["response", "removal"]:
			return true
	return false


func _has_any_target(team: int, def: Dictionary) -> bool:
	match String(def["target"]):
		"area":
			return true
		"ally_hero":
			for uid in sim.combat.heroes[team]:
				if sim.unit_by_id[uid].alive:
					return true
			return false
		"enemy_hero":
			for uid in sim.combat.heroes[1 - team]:
				if sim.unit_by_id[uid].alive:
					return true
			return false
		"enemy_backrow":
			return sim.players[1 - team].backrow_count() > 0
		"enemy_structure":
			for ln in sim.LANES:
				var tw: RDUnit = sim.combat.tower(1 - team, ln)
				if tw and tw.alive:
					return true
			return sim.combat.base_vulnerable(1 - team)
		"bridge":
			return free_bridges(team).size() > 0 and sim.players[team].backrow.find(null) >= 0
	return false


## UI helper: why a hand card can or cannot be played right now (target not yet chosen).
func can_play(team: int, uid: int) -> Dictionary:
	var pl: RDPlayer = sim.players[team]
	var idx := pl.hand_index(uid)
	if idx < 0 or sim.phase != "battle":
		return sim.fail("Not playable now.")
	var def := card_def(pl.hand[idx]["id"])
	var type := String(def["type"])
	if chain_active():
		if priority != team:
			return sim.fail("Waiting for opponent.")
		if not type in ["response", "removal"]:
			return sim.fail("Only Response / Removal cards can be chained.")
		if open_slots() <= 0:
			return sim.fail("Chain is full.")
	if type == "hero_command":
		var h := String(def["hero"])
		if not sim.combat.hero_alive(team, h):
			return sim.fail("%s is dead." % data.hero_name(h))
		var cd := hero_cmd_cooldown_left(team, h)
		if cd > 0.0:
			return sim.fail("%s command cooldown %.1fs." % [data.hero_name(h), cd])
	if not _has_any_target(team, def):
		return sim.fail("No legal target.")
	return sim.ok()


func free_bridges(team: int) -> Array:
	var out: Array = []
	for b in sim.map.bridges.size():
		if not _team_has_trap_on_bridge(team, b):
			out.append(b)
	return out


func _team_has_trap_on_bridge(team: int, b: int) -> bool:
	for tr in sim.players[team].backrow:
		if tr != null and int(tr["bridge"]) == b:
			return true
	return false


# ================================================================== draws

func draw(team: int, reason: String) -> void:
	var pl: RDPlayer = sim.players[team]
	if pl.deck.is_empty():
		if not pl.decked_out:
			pl.decked_out = true
			sim.log_msg("%s must draw (%s) with an empty deck - DECK OUT!" % [sim.team_name(team), reason])
			sim.emit_ev("deck_out", {"team": team})
		return
	var cid: String = pl.deck.pop_back()
	if pl.hand.size() >= int(bal["max_hand"]):
		pl.discard.append(cid)
		sim.emit_ev("burn", {"team": team, "card": cid})
		sim.log_msg("%s hand full - drawn %s is discarded." % [sim.team_name(team), data.card_name(cid)])
	else:
		pl.hand.append({"uid": new_card_uid(), "id": cid})
	if reason == "bonus":
		pl.bonus_draws += 1
	# deck sizes captured at this exact draw, so UI text never re-reads a later deck size
	sim.emit_ev("draw", {"team": team, "reason": reason, "deck_before": pl.deck.size() + 1, "deck_after": pl.deck.size()})


func on_new_round() -> void:
	draw(0, "round")
	draw(1, "round")
	sim.check_deckout()


func _add_progress(team: int) -> void:
	var pl: RDPlayer = sim.players[team]
	pl.progress += 1
	if not chain_active():
		_flush_bonus(team)
		sim.check_deckout()


func _flush_bonus(team: int) -> void:
	var pl: RDPlayer = sim.players[team]
	var every := int(bal["bonus_draw_every"])
	while pl.progress >= every and sim.phase != "over":
		pl.progress -= every
		draw(team, "bonus")


# ================================================================== commands

static func _to_vec(x) -> Variant:
	if x is Vector2:
		return x
	if x is Array and x.size() >= 2:
		return Vector2(float(x[0]), float(x[1]))
	if x is Dictionary and x.has("x"):
		return Vector2(float(x["x"]), float(x["y"]))
	return null


func _validate_target(team: int, def: Dictionary, target: Dictionary) -> Dictionary:
	match String(def["target"]):
		"area":
			var pos = _to_vec(target.get("pos"))
			if pos == null:
				return sim.fail("Pick a target area.")
			return sim.ok({"target": {"pos": pos}})
		"ally_hero", "enemy_hero":
			var want_team := team if def["target"] == "ally_hero" else 1 - team
			var u: RDUnit = sim.unit_by_id.get(int(target.get("hero", -1)), null)
			if u == null or u.kind != "hero" or u.team != want_team or not u.alive:
				return sim.fail("Needs a living %s hero." % ("allied" if want_team == team else "enemy"))
			return sim.ok({"target": {"hero": u.uid}})
		"enemy_backrow":
			var slot := int(target.get("slot", -1))
			var ep: RDPlayer = sim.players[1 - team]
			if slot < 0 or slot >= ep.backrow.size() or ep.backrow[slot] == null:
				return sim.fail("Target an occupied enemy Backrow slot.")
			return sim.ok({"target": {"team": 1 - team, "slot": slot, "uid": ep.backrow[slot]["uid"]}})
		"enemy_structure":
			var s: RDUnit = sim.unit_by_id.get(int(target.get("unit", -1)), null)
			if s == null or not s.is_structure() or s.team != 1 - team or not s.alive:
				return sim.fail("Target an enemy Tower or Base.")
			if s.kind == "base" and not sim.combat.base_vulnerable(s.team):
				return sim.fail("Inner Base is protected while all Outer Towers stand.")
			return sim.ok({"target": {"unit": s.uid}})
	return sim.fail("Unknown target type.")


func cmd_play(cmd: Dictionary) -> Dictionary:
	var team := int(cmd["team"])
	var pl: RDPlayer = sim.players[team]
	var uid := int(cmd.get("uid", -1))
	var idx := pl.hand_index(uid)
	if idx < 0:
		return sim.fail("Card not in hand.")
	var card: Dictionary = pl.hand[idx]
	var def := card_def(card["id"])
	var type := String(def["type"])
	var target: Dictionary = cmd.get("target", {})
	var in_chain := chain_active()
	if type == "trap":
		if in_chain:
			return sim.fail("Traps can't be Set during a Chain.")
		return _set_trap(team, idx, target)
	if in_chain:
		if priority != team:
			return sim.fail("Not your response window.")
		if not type in ["response", "removal"]:
			return sim.fail("Only Response / Removal cards can be chained.")
		if open_slots() <= 0:
			return sim.fail("Chain is full.")
	var hero := String(def.get("hero", ""))
	if type == "hero_command":
		if not sim.combat.hero_alive(team, hero):
			return sim.fail("%s is dead." % data.hero_name(hero))
		if hero_cmd_cooldown_left(team, hero) > 0.0:
			return sim.fail("%s can receive a new Hero Command in %.1fs." % [data.hero_name(hero), hero_cmd_cooldown_left(team, hero)])
	var tv := _validate_target(team, def, target)
	if not tv["ok"]:
		return tv
	pl.hand.remove_at(idx)
	pl.cards_played += 1
	if type == "hero_command":
		pl.hero_cmd_ready[hero] = sim.game_time + float(bal["hero_command_cooldown"])
	var link := {"owner": team, "card_id": card["id"], "uid": card["uid"], "kind": "card",
		"target": tv["target"], "slot": -1, "bridge": -1, "negated": false}
	sim.log_msg("%s plays %s%s." % [sim.team_name(team), data.card_name(card["id"]), " (chain link %d)" % (chain.size() + 1) if in_chain else ""])
	if in_chain:
		_add_link(link)
	else:
		_open_chain(link)
	_add_progress(team)
	return sim.ok()


func _set_trap(team: int, idx: int, target: Dictionary) -> Dictionary:
	var pl: RDPlayer = sim.players[team]
	var b := int(target.get("bridge", -1))
	if b < 0 or b >= sim.map.bridges.size():
		return sim.fail("Pick a bridge / ford for the trap.")
	if _team_has_trap_on_bridge(team, b):
		return sim.fail("Max 1 Set Trap per bridge per side.")
	var slot := pl.backrow.find(null)
	if slot < 0:
		return sim.fail("Backrow is full (5 slots).")
	var card: Dictionary = pl.hand[idx]
	pl.hand.remove_at(idx)
	pl.cards_played += 1
	pl.backrow[slot] = {"uid": card["uid"], "id": card["id"], "bridge": b, "set_time": sim.game_time,
		"set_round": sim.round_num, "state": "set", "revealed": false}
	sim.telemetry.traps_set += 1
	sim.log_msg("%s Sets a card in Backrow slot %d -> %s." % [sim.team_name(team), slot + 1, sim.map.bridges[b]["name"]])
	sim.emit_ev("trap_set", {"team": team, "slot": slot, "bridge": b})
	sim.reveal("%s Set %s face-down in slot %d @ %s" % [sim.team_name(team), data.card_name(card["id"]), slot + 1, sim.map.bridges[b]["name"]])
	_add_progress(team)
	return sim.ok({"slot": slot})


func cmd_pass(team: int) -> Dictionary:
	if not chain_active():
		return sim.fail("No chain to pass on.")
	if priority != team:
		return sim.fail("Not your response window.")
	_do_pass(team, "pass")
	return sim.ok()


func cmd_relief(cmd: Dictionary) -> Dictionary:
	var team := int(cmd["team"])
	var pl: RDPlayer = sim.players[team]
	var idx := pl.hand_index(int(cmd.get("uid", -1)))
	if idx < 0:
		return sim.fail("Card not in hand.")
	if pl.relief_round == sim.round_num:
		return sim.fail("Dead Hero Card Relief already used this Round.")
	var cid: String = pl.hand[idx]["id"]
	var h := _hero_of(cid)
	if h == "" or sim.combat.hero_alive(team, h):
		return sim.fail("Only a card of a currently dead hero can be discarded.")
	pl.hand.remove_at(idx)
	pl.discard.append(cid)
	pl.relief_round = sim.round_num
	sim.log_msg("%s discards %s (Dead Hero Relief, +1 draw progress)." % [sim.team_name(team), data.card_name(cid)])
	sim.emit_ev("relief", {"team": team, "card": cid})
	_add_progress(team)
	return sim.ok()


# ================================================================== chain flow

func _open_chain(link: Dictionary) -> void:
	chain = [link]
	chain_id += 1
	sim.telemetry.chains_opened += 1
	sim.emit_ev("chain_open", {"chain_id": chain_id, "owner": int(link["owner"]), "card": link["card_id"]})
	_after_link_added(link)


func _add_link(link: Dictionary) -> void:
	chain.append(link)
	sim.emit_ev("chain_link", {"chain_id": chain_id, "link": chain.size(), "owner": int(link["owner"]), "card": link["card_id"]})
	_after_link_added(link)


func _after_link_added(link: Dictionary) -> void:
	if link["card_id"] == "backrow_breaker":
		var tt := int(link["target"]["team"])
		var slot := int(link["target"]["slot"])
		var tr = sim.players[tt].backrow[slot]
		if tr != null and tr["state"] == "set" and counter_activation_ok(tr, tt):
			sim.log_msg("%s's targeted trap counter-activates!" % sim.team_name(tt))
			_activate_trap(tt, slot, "removal", -1)
			return
	_give_priority(1 - int(link["owner"]))


func _give_priority(team: int) -> void:
	if open_slots() <= 0:
		_resolve_chain()
		return
	priority = team
	window_left = window_seconds()
	sim.telemetry.windows_opened += 1
	var pl: RDPlayer = sim.players[team]
	if pl.hand.is_empty() and _hidden_backrow_count(pl) == 0:
		_do_pass(team, "empty")
		return
	auto_pass_left = -1.0 if has_legal_response(team) else float(bal["anti_tell_delay"])


## Anti-tell only protects HIDDEN info: face-down Set cards count, face-up activated ones don't.
func _hidden_backrow_count(pl: RDPlayer) -> int:
	var n := 0
	for tr in pl.backrow:
		if tr != null and tr["state"] == "set":
			n += 1
	return n


## Called every real tick by RDSim.step().
func update_window(real_dt: float) -> void:
	if not chain_active():
		return
	if auto_pass_left >= 0.0:
		auto_pass_left -= real_dt
		if auto_pass_left <= 0.0:
			_do_pass(priority, "auto")
		return
	window_left -= real_dt
	if window_left <= 0.0:
		sim.telemetry.window_timeouts += 1
		_do_pass(priority, "timeout")


func _do_pass(team: int, why: String) -> void:
	sim.emit_ev("chain_pass", {"team": team, "why": why})
	_resolve_chain()


func _resolve_chain() -> void:
	var links := chain.duplicate()
	last_resolution_order = []
	resolution_log = []
	for i in range(links.size() - 1, -1, -1):
		last_resolution_order.append(i + 1)
		_resolve_link(links[i], i + 1)
		if sim.phase == "over":
			break
	chain.clear()
	priority = -1
	auto_pass_left = -1.0
	sim.emit_ev("chain_resolved", {"order": last_resolution_order.duplicate(), "log": resolution_log.duplicate()})
	for t in 2:
		_flush_bonus(t)
	sim.check_deckout()


# ================================================================== traps

func counter_activation_ok(tr: Dictionary, team: int) -> bool:
	var armed: bool = sim.round_num > int(tr["set_round"]) and sim.game_time - float(tr["set_time"]) >= float(bal["trap_arm_min_seconds"])
	if not armed:
		return false
	if open_slots() <= 0:
		return false
	if String(card_def(tr["id"])["trap_kind"]) == "reactive":
		return true
	return enemy_hero_in_zone(team, int(tr["bridge"]), 1.0, -1) != null


func is_armed(tr: Dictionary) -> bool:
	return sim.round_num > int(tr["set_round"]) and sim.game_time - float(tr["set_time"]) >= float(bal["trap_arm_min_seconds"])


## Two separate trap clocks (both derivable from public info: set time + set round):
##  live    - fires when an enemy hero steps on its crossing (trap_natural_trigger_delay after Set)
##  counter - may counter-activate when targeted by Backrow Breaker ("armed": next Round AND
##            trap_arm_min_seconds after Set); a position trap also needs an enemy hero on the crossing.
func trap_timing(tr: Dictionary) -> Dictionary:
	var age: float = sim.game_time - float(tr["set_time"])
	var live_delay := float(bal["trap_natural_trigger_delay"])
	var arm_delay := float(bal["trap_arm_min_seconds"])
	var counter_in := maxf(0.0, arm_delay - age)
	if sim.round_num <= int(tr["set_round"]):
		counter_in = maxf(counter_in, sim.round_time_left())
	return {"live": age >= live_delay, "live_in": maxf(0.0, live_delay - age),
		"counter_ready": is_armed(tr), "counter_in": 0.0 if is_armed(tr) else counter_in,
		"live_delay": live_delay, "arm_delay": arm_delay}


func enemy_hero_in_zone(owner: int, bridge: int, zone_mult: float, prefer_uid: int) -> RDUnit:
	var c: Vector2 = sim.map.bridges[bridge]["pos"]
	var r: float = sim.map.bridge_radius * zone_mult
	var pref: RDUnit = sim.unit_by_id.get(prefer_uid, null)
	if pref != null and pref.alive and pref.team != owner and pref.pos.distance_to(c) <= r:
		return pref
	var best: RDUnit = null
	var best_d := INF
	for uid in sim.combat.heroes[1 - owner]:
		var h: RDUnit = sim.unit_by_id[uid]
		if not h.alive:
			continue
		var d := h.pos.distance_to(c)
		if d <= r and d < best_d:
			best_d = d
			best = h
	return best


func heroes_in_zone(owner: int, bridge: int, zone_mult: float) -> Array:
	var c: Vector2 = sim.map.bridges[bridge]["pos"]
	var out: Array = []
	for uid in sim.combat.heroes[1 - owner]:
		var h: RDUnit = sim.unit_by_id[uid]
		if h.alive and h.pos.distance_to(c) <= sim.map.bridge_radius * zone_mult:
			out.append(h)
	return out


## Natural trap triggers (enemy hero on the crossing). Opens a new chain with the trap as Link 1.
func update_traps() -> void:
	if chain_active() or sim.phase != "battle":
		return
	var delay := float(bal["trap_natural_trigger_delay"])
	for t in 2:
		var pl: RDPlayer = sim.players[t]
		for slot in pl.backrow.size():
			var tr = pl.backrow[slot]
			if tr == null or tr["state"] != "set" or sim.game_time - float(tr["set_time"]) < delay:
				continue
			var h := enemy_hero_in_zone(t, int(tr["bridge"]), 1.0, -1)
			if h != null:
				_activate_trap(t, slot, "hero", h.uid)
				return


func _activate_trap(team: int, slot: int, cause: String, hero_uid: int) -> void:
	var tr: Dictionary = sim.players[team].backrow[slot]
	tr["state"] = "activated"
	tr["revealed"] = true
	sim.telemetry.traps_triggered += 1
	sim.log_msg("%s trap %s activates at %s!" % [sim.team_name(team), data.card_name(tr["id"]), sim.map.bridges[int(tr["bridge"])]["name"]])
	sim.emit_ev("trap_triggered", {"team": team, "slot": slot, "card": tr["id"], "cause": cause})
	sim.reveal("%s %s (slot %d) activated - %s" % [sim.team_name(team), data.card_name(tr["id"]), slot + 1,
		"counter-activated vs Backrow Breaker" if cause == "removal" else "enemy hero on the crossing"])
	var link := {"owner": team, "card_id": tr["id"], "uid": tr["uid"], "kind": "trap", "target": {"hero": hero_uid},
		"slot": slot, "bridge": int(tr["bridge"]), "negated": false, "cause": cause}
	if chain_active():
		_add_link(link)
	else:
		_open_chain(link)


func reveal_trap(owner: int, slot: int) -> void:
	var tr = sim.players[owner].backrow[slot]
	if tr != null and not tr["revealed"]:
		tr["revealed"] = true
		sim.log_msg("Guiding Light reveals %s's slot %d: %s." % [sim.team_name(owner), slot + 1, data.card_name(tr["id"])])
		sim.emit_ev("trap_revealed", {"team": owner, "slot": slot})


func enemy_traps_near(team: int, pos: Vector2, radius: float) -> Array:
	var out: Array = []
	var ep: RDPlayer = sim.players[1 - team]
	for slot in ep.backrow.size():
		var tr = ep.backrow[slot]
		if tr != null and not tr["revealed"] and (sim.map.bridges[int(tr["bridge"])]["pos"] as Vector2).distance_to(pos) <= radius:
			out.append(slot)
	return out


# ================================================================== resolution

func _resolve_link(l: Dictionary, idx: int) -> void:
	var def := card_def(l["card_id"])
	var owner := int(l["owner"])
	var t: float = sim.game_time
	var text := ""
	var fx_units: Array = []
	match String(l["card_id"]):
		"rift_burst":
			var ves: RDUnit = sim.combat.hero_unit(owner, "vesper")
			var lvl := ves.level if ves else 1
			var pw := ves.power if ves else 1.0
			var dmg := (float(def["damage"]) + float(def["damage_per_level"]) * lvl) * pw
			var hits: Array = sim.combat.damage_area(l["target"]["pos"], float(def["radius"]), dmg, owner, ves.uid if ves else -1)
			l["hits"] = hits
			text = "hits %d unit(s)" % hits.size()
		"phase_step":
			var u: RDUnit = sim.unit_by_id.get(int(l["target"]["hero"]), null)
			if u == null or not u.alive:
				text = "fizzles (no target)"
			elif u.anchored_until > t:
				l["negated"] = true
				text = "NEGATED - target is Anchored"
			else:
				sim.combat.teleport_back(u, float(def["distance"]))
				fx_units.append(u.uid)
				text = "teleports %s" % data.hero_name(u.def_id)
		"anchor_sigil":
			var u: RDUnit = sim.unit_by_id.get(int(l["target"]["hero"]), null)
			if u != null and u.alive:
				u.root_until = maxf(u.root_until, t + float(def["root"]))
				u.anchored_until = maxf(u.anchored_until, t + float(def["root"]))
				fx_units.append(u.uid)
				text = "roots + anchors %s" % data.hero_name(u.def_id)
			else:
				text = "fizzles"
		"brace":
			var u: RDUnit = sim.unit_by_id.get(int(l["target"]["hero"]), null)
			if u != null and u.alive:
				var amt := float(def["shield"]) + float(def["shield_per_level"]) * u.level
				sim.combat.add_shield(u, amt, float(def["duration"]))
				l["amount"] = amt
				fx_units.append(u.uid)
				text = "shields %s for %d" % [data.hero_name(u.def_id), int(amt)]
			else:
				text = "fizzles"
		"backrow_breaker":
			text = _resolve_breaker(l)
		"mark_for_siege":
			var s: RDUnit = sim.unit_by_id.get(int(l["target"]["unit"]), null)
			if s != null and s.alive:
				s.marked_until = t + float(def["duration"])
				fx_units.append(s.uid)
				text = "marks the %s" % s.kind
			else:
				text = "fizzles"
		"siege_strike":
			var s: RDUnit = sim.unit_by_id.get(int(l["target"]["unit"]), null)
			if s != null and s.alive:
				var marked := s.marked_until > t
				var ks: RDUnit = sim.combat.hero_unit(owner, "knight")
				var dealt: float = sim.combat.apply_damage(s, siege_strike_raw(s), owner, ks.uid if ks else -1, 0.0, true)
				fx_units.append(s.uid)
				l["amount"] = dealt
				text = "deals %d%s" % [int(dealt), " (MARKED)" if marked else ""]
			else:
				text = "fizzles"
		"false_crossing":
			var h := enemy_hero_in_zone(owner, int(l["bridge"]), 1.0, int(l["target"].get("hero", -1)))
			if h != null:
				h.root_until = maxf(h.root_until, t + float(def["root"]))
				fx_units.append(h.uid)
				text = "roots %s" % data.hero_name(h.def_id)
			else:
				text = "no enemy hero on the crossing"
		"snare_decoy":
			var hs := heroes_in_zone(owner, int(l["bridge"]), float(def["zone_mult"]))
			for h in hs:
				sim.combat.apply_damage(h, float(def["damage"]), owner, -1, 0.0, true)
				h.slow_until = t + float(def["slow_duration"])
				h.slow_amt = float(def["slow"])
				fx_units.append(h.uid)
			text = "chips + slows %d hero(es)" % hs.size()
	if l["kind"] == "trap":
		_finish_trap(owner, l)
	else:
		sim.players[owner].discard.append(l["card_id"])
	var line := "L%d %s: %s" % [idx, data.card_name(l["card_id"]), text]
	resolution_log.append(line)
	sim.log_msg("  resolve " + line)
	if String(l["card_id"]) == "rift_burst":
		fx_units = (l.get("hits", []) as Array).duplicate()
	sim.emit_ev("link_resolved", {"link": idx, "card": l["card_id"], "owner": owner, "text": text, "target": l["target"],
		"hits": (l.get("hits", []) as Array).duplicate(), "amount": float(l.get("amount", 0.0)),
		"units": fx_units, "negated": bool(l.get("negated", false)) or text.begins_with("fizzles") or text.begins_with("no enemy"),
		"bridge": int(l.get("bridge", -1)), "destroyed": l.get("destroyed", {})})


## Siege Strike raw damage against a structure as it stands right now (x marked_mult if Marked).
func siege_strike_raw(s: RDUnit) -> float:
	var def := card_def("siege_strike")
	return float(def["damage"]) * (float(def["marked_mult"]) if s.marked_until > sim.game_time else 1.0)


## What `team` would see before firing at an enemy structure. Uses the same functions the resolution
## uses (siege_strike_raw + RDCombat.damage_preview), so the preview matches the real damage.
## All inputs are public: HP, Protected/Exposed, Mark timer, boss buff.
func structure_preview(team: int, s: RDUnit) -> Dictionary:
	var t: float = sim.game_time
	var ks: RDUnit = sim.combat.hero_unit(team, "knight")
	var protected: bool = s.kind == "base" and not sim.combat.base_vulnerable(s.team)
	var mark_left := maxf(0.0, s.marked_until - t)
	var strike := 0.0
	if s.alive and not protected:
		strike = sim.combat.damage_preview(s, siege_strike_raw(s), team, ks.uid if ks else -1, 0.0, true)
	var marked_strike := 0.0
	if s.alive and not protected:
		marked_strike = sim.combat.damage_preview(s, float(card_def("siege_strike")["damage"]) * float(card_def("siege_strike")["marked_mult"]),
			team, ks.uid if ks else -1, 0.0, true)
	# Mark could run out while the Chain window is open (game time keeps moving in Tactical Slow).
	var window_game := 0.0 if sim.pause_mode else window_seconds() * float(bal["tactical_slow_scale"])
	return {"hp": s.hp, "max_hp": s.max_hp, "alive": s.alive, "protected": protected, "marked": mark_left > 0.0,
		"mark_left": mark_left, "strike_damage": strike, "strike_if_marked": marked_strike,
		"hp_after_strike": maxf(0.0, s.hp - strike), "kills": s.alive and not protected and strike >= s.hp,
		"mark_may_expire": mark_left > 0.0 and mark_left < window_game + 0.25,
		"knight_alive": ks != null and ks.alive}


## Deck Out risk for `team` from public info only (deck count + draw progress).
func draw_risk(team: int) -> Dictionary:
	var pl: RDPlayer = sim.players[team]
	var next_draws: bool = pl.progress + 1 >= int(bal["bonus_draw_every"])
	return {"deck": pl.deck.size(), "progress": pl.progress, "next_play_draws": next_draws,
		"next_play_loses": next_draws and pl.deck.is_empty(),
		"next_play_empties": next_draws and pl.deck.size() == 1,
		"loses_next_round": pl.deck.is_empty(), "round_left": sim.round_time_left()}


func _resolve_breaker(l: Dictionary) -> String:
	var tt := int(l["target"]["team"])
	var slot := int(l["target"]["slot"])
	var ep: RDPlayer = sim.players[tt]
	var tr = ep.backrow[slot]
	if tr == null or int(tr["uid"]) != int(l["target"]["uid"]):
		return "fizzles (slot already empty)"
	ep.backrow[slot] = null
	ep.discard.append(tr["id"])
	l["destroyed"] = {"team": tt, "slot": slot, "bridge": int(tr["bridge"]), "state": String(tr["state"])}
	if tr["state"] == "set":
		sim.telemetry.traps_destroyed_untriggered += 1
		sim.reveal("%s Breaker destroyed %s's face-down %s (slot %d) before it triggered" % [sim.team_name(int(l["owner"])), sim.team_name(tt), data.card_name(tr["id"]), slot + 1])
		return "destroys a Set %s before it triggered" % data.card_name(tr["id"])
	# Activated trap: card is destroyed but its link still resolves (Destroy != Negate).
	tr["state"] = "destroyed"
	return "destroys the activated %s card (its effect still resolves)" % data.card_name(tr["id"])


func _finish_trap(owner: int, l: Dictionary) -> void:
	var pl: RDPlayer = sim.players[owner]
	var slot := int(l["slot"])
	var tr = pl.backrow[slot]
	if tr != null and int(tr["uid"]) == int(l["uid"]):
		pl.backrow[slot] = null
		pl.discard.append(tr["id"])
