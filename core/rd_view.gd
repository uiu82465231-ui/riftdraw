class_name RDView
extends RefCounted
## Builds the PUBLIC observation for one team. This is the ONLY thing the AI ever receives:
## it contains the team's own private cards, but for the opponent only public information
## (hand/deck counts, discard pile, Backrow pin -> bridge mapping, revealed traps, chain links).
## Face-down trap identities and the enemy hand are never included.


## Backrow of `owner` as `viewer` is allowed to see it. Slot numbers are the real Backrow slot
## indices (the same numbers the map pins and the HUD show), independent of which crossing a card
## guards. Card identity is included only for the owner or once the rules revealed it; arming state
## is derivable from public info (set round + set time) so it is shared with both players.
static func public_backrow(sim, viewer: int, owner: int) -> Array:
	var out: Array = []
	var pl: RDPlayer = sim.players[owner]
	for i in pl.backrow.size():
		var tr = pl.backrow[i]
		if tr == null:
			out.append({"slot": i, "occupied": false})
			continue
		var known: bool = viewer == owner or bool(tr["revealed"])
		var b := int(tr["bridge"])
		var tm: Dictionary = sim.cards.trap_timing(tr)
		out.append({"slot": i, "occupied": true, "bridge": b, "bridge_name": String(sim.map.bridges[b]["name"]),
			"set_time": float(tr["set_time"]), "set_round": int(tr["set_round"]), "state": tr["state"],
			"armed": sim.cards.is_armed(tr), "live": tm["live"], "live_in": tm["live_in"], "counter_in": tm["counter_in"],
			"known": known, "revealed": bool(tr["revealed"]),
			"card_id": String(tr["id"]) if known else ""})
	return out


static func build(sim, team: int) -> Dictionary:
	var me: RDPlayer = sim.players[team]
	var en: RDPlayer = sim.players[1 - team]
	var cards: RDCards = sim.cards
	var v := {}
	v["team"] = team
	v["phase"] = sim.phase
	v["time"] = sim.game_time
	v["round"] = sim.round_num
	v["round_left"] = sim.round_time_left()
	v["max_chain_responses"] = sim.max_chain_responses
	# --- own private state
	v["hand"] = me.hand.duplicate(true)
	var mb: Array = []
	for i in me.backrow.size():
		var tr = me.backrow[i]
		mb.append(null if tr == null else tr.duplicate(true))
	v["my_backrow"] = mb
	v["progress"] = me.progress
	v["deck_count"] = me.deck.size()
	v["gold"] = me.gold
	v["relief_available"] = cards.relief_available(team)
	var cds := {}
	for hid in sim.data.hero_order:
		cds[hid] = cards.hero_cmd_cooldown_left(team, hid)
	v["hero_cmd_cooldown"] = cds
	v["legal_response"] = cards.chain_active() and cards.priority == team and cards.has_legal_response(team)
	v["free_bridges"] = cards.free_bridges(team)
	# --- opponent public state
	var eb: Array = public_backrow(sim, team, 1 - team)
	v["enemy"] = {
		"hand_count": en.hand.size(),
		"deck_count": en.deck.size(),
		"progress": en.progress,
		"backrow": eb,
		"discard": en.discard.duplicate(),
	}
	# Deck presets are public match setup: the opponent's list (counts only - never order, hand or
	# face-down ids) is what the AI uses to estimate face-down cards. Own list for reference.
	v["deck_list"] = sim.data.deck_counts(String(sim.deck_ids[1 - team]))
	v["enemy"]["deck_id"] = String(sim.deck_ids[1 - team])
	v["my_deck_id"] = String(sim.deck_ids[team])
	v["my_deck_list"] = sim.data.deck_counts(String(sim.deck_ids[team]))
	# --- battlefield (full unit vision in Phase 1; fog applies to cards)
	var us: Array = []
	for u in sim.units:
		if u.mode == "bench":
			continue
		us.append({"uid": u.uid, "kind": u.kind, "team": u.team, "def_id": u.def_id, "alive": u.alive,
			"pos": u.pos, "hp": u.hp, "max_hp": u.max_hp, "level": u.level, "lane": u.lane, "p": u.p,
			"mode": u.mode, "assignment": u.assignment, "awaiting_respawn": u.awaiting_respawn,
			"marked": u.marked_until > sim.game_time, "anchored": u.anchored_until > sim.game_time})
	v["units"] = us
	var links: Array = []
	for l in cards.chain:
		links.append({"owner": l["owner"], "card_id": l["card_id"], "target": l["target"].duplicate(true),
			"kind": l["kind"], "bridge": l["bridge"]})
	v["chain"] = {"active": cards.chain_active(), "chain_id": cards.chain_id, "links": links,
		"priority": cards.priority, "open_slots": cards.open_slots()}
	var b: RDUnit = sim.combat.boss()
	v["boss"] = {"alive": b != null and b.alive, "uid": b.uid if b else -1, "pos": sim.map.boss_pos,
		"hp_frac": b.hp_frac() if b else 0.0, "next_spawn": sim.combat.boss_next_spawn}
	var bridges: Array = []
	for br in sim.map.bridges:
		bridges.append({"pos": br["pos"], "lane": br["lane"], "name": br["name"]})
	v["bridges"] = bridges
	v["bridge_radius"] = sim.map.bridge_radius
	v["base_vulnerable"] = [sim.combat.base_vulnerable(0), sim.combat.base_vulnerable(1)]
	v["boss_buff"] = [sim.combat.has_boss_buff(0), sim.combat.has_boss_buff(1)]
	return v
