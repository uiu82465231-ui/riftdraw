class_name RDAI
extends RefCounted
## Fair Utility AI. It only ever sees RDView.build() output (no hand peeking, no hidden trap ids).
## Trap identities are estimated from the public deck list minus publicly seen cards.
## Decisions are scored by utility and picked with seeded weighted randomness.

const PERSONALITIES := {
	"rusher": {"label": "Rusher", "aggro": 1.4, "trap": 0.5, "hold": 0.0, "push": 2.0, "test": 0.7, "rotate": 0.6,
		"breaker": 0.9, "boss": 1.25, "threshold": 0.42, "response": 0.9},
	"trapper": {"label": "Trapper", "aggro": 1.0, "trap": 1.8, "hold": 0.2, "push": 1.0, "test": 1.0, "rotate": 0.8,
		"breaker": 1.3, "boss": 1.0, "threshold": 0.45, "response": 1.0},
	"counter": {"label": "Counter", "aggro": 0.9, "trap": 0.9, "hold": 0.6, "push": 0.8, "test": 1.3, "rotate": 1.0,
		"breaker": 1.5, "boss": 0.9, "threshold": 0.47, "response": 1.35},
}

var team: int
var personality: String
var w: Dictionary
var data: RDData
var rng: RDRng
var real_clock: float = 0.0
var next_decision: float = 0.0
var next_order_eval: float = 5.0
var pending: Dictionary = {}
var pin_memory: Dictionary = {}
var deployed: bool = false
var last_decision_note: String = ""
## Post-match reveal: key trap / chain decisions + the PUBLIC facts the AI used (never hidden info).
var decision_log: Array = []   # [{time, kind, knew, chose}]

# per-think index
var my_heroes: Array = []
var en_heroes: Array = []
var structures: Array = []
var creeps: Array = []
var by_uid: Dictionary = {}


func _init(p_team: int, p_personality: String, p_data: RDData, seed_value: int) -> void:
	team = p_team
	personality = p_personality if PERSONALITIES.has(p_personality) else "counter"
	w = PERSONALITIES[personality]
	data = p_data
	rng = RDRng.new(seed_value * 31 + 7 + p_team)


func think(v: Dictionary, real_dt: float) -> Array:
	real_clock += real_dt
	var out: Array = []
	if v["phase"] == "deploy":
		if not deployed:
			deployed = true
			out.append(_deploy_cmd())
		return out
	if v["phase"] != "battle":
		return out
	_index(v)
	for h in my_heroes:
		if not h["alive"] and h["awaiting_respawn"]:
			out.append({"type": "respawn", "hero": h["uid"], "lane": _respawn_lane(v)})
	if v["chain"]["active"]:
		_think_chain(v, out)
		return out
	pending = {}
	var t: float = v["time"]
	if t >= next_decision:
		next_decision = t + rng.range_f(1.4, 2.6)
		if not _think_bridges(v, out):
			_think_cards(v, out)
	if t >= next_order_eval:
		next_order_eval = t + rng.range_f(4.0, 7.0)
		_think_orders(v, out)
	return out


# ================================================================== indexing / helpers

func _index(v: Dictionary) -> void:
	my_heroes.clear()
	en_heroes.clear()
	structures.clear()
	creeps.clear()
	by_uid.clear()
	for u in v["units"]:
		by_uid[u["uid"]] = u
		match u["kind"]:
			"hero":
				if u["team"] == team:
					my_heroes.append(u)
				else:
					en_heroes.append(u)
			"tower", "base":
				structures.append(u)
			"creep":
				creeps.append(u)


func _hero(def_id: String) -> Dictionary:
	for h in my_heroes:
		if h["def_id"] == def_id:
			return h
	return {}


func _hand_has(v: Dictionary, cid: String) -> int:
	for c in v["hand"]:
		if c["id"] == cid:
			return int(c["uid"])
	return -1


func _frac(u: Dictionary) -> float:
	return float(u["hp"]) / maxf(1.0, float(u["max_hp"]))


## Would playing one more card force a draw from an empty deck? (never suicide by deck out)
func _play_is_safe(v: Dictionary) -> bool:
	return not (int(v["progress"]) + 1 >= 2 and int(v["deck_count"]) == 0)


## Public-info estimate of what a face-down enemy trap is.
func trap_odds(v: Dictionary) -> Dictionary:
	var counts: Dictionary = v["deck_list"].duplicate()
	for cid in v["enemy"]["discard"]:
		counts[cid] = int(counts.get(cid, 0)) - 1
	for b in v["enemy"]["backrow"]:
		if b["occupied"] and b["card_id"] != "":
			counts[b["card_id"]] = int(counts.get(b["card_id"], 0)) - 1
	var fc := maxf(0.0, float(counts.get("false_crossing", 0)))
	var sd := maxf(0.0, float(counts.get("snare_decoy", 0)))
	if fc + sd <= 0.0:
		return {"false_crossing": 0.5, "snare_decoy": 0.5}
	return {"false_crossing": fc / (fc + sd), "snare_decoy": sd / (fc + sd)}


func _pin_armed(v: Dictionary, b: Dictionary) -> bool:
	return int(v["round"]) > int(b["set_round"]) and float(v["time"]) - float(b["set_time"]) >= float(data.balance["trap_arm_min_seconds"])


func _pick(cands: Array, threshold: float) -> Dictionary:
	var ok: Array = []
	var weights: Array = []
	for c in cands:
		if float(c["u"]) >= threshold:
			ok.append(c)
			weights.append(pow(float(c["u"]), 3.0))
	if ok.is_empty():
		return {}
	var i := rng.weighted_pick(weights)
	return ok[i] if i >= 0 else {}


func _note(v: Dictionary, kind: String, knew: String, chose: String) -> void:
	decision_log.append({"time": float(v["time"]), "kind": kind, "knew": knew, "chose": chose})
	if decision_log.size() > 80:
		decision_log = decision_log.slice(decision_log.size() - 60)


func _public_ctx(v: Dictionary) -> String:
	var pins := 0
	for b in v["enemy"]["backrow"]:
		if b["occupied"]:
			pins += 1
	return "enemy hand %d, deck %d, %d pin(s); my deck %d, progress %d/2" % [
		int(v["enemy"]["hand_count"]), int(v["enemy"]["deck_count"]), pins, int(v["deck_count"]), int(v["progress"])]


func _card_of(v: Dictionary, uid: int) -> String:
	for c in v["hand"]:
		if int(c["uid"]) == uid:
			return data.card_name(c["id"])
	return "?"


# ================================================================== deploy / respawn

func _deploy_cmd() -> Dictionary:
	var lineups := {
		"rusher": {"knight": "top", "vesper": "mid", "archer": "bot", "lantern": "bot"},
		"trapper": {"knight": "jungle", "vesper": "mid", "archer": "bot", "lantern": "top"},
		"counter": {"knight": "top", "vesper": "mid", "archer": "bot", "lantern": "jungle"},
	}
	var paths := {}
	for hid in data.hero_order:
		paths[hid] = rng.range_i(0, 2)
	return {"type": "deploy", "lineup": lineups[personality], "paths": paths}


func _respawn_lane(v: Dictionary) -> String:
	var lanes := ["top", "mid", "bot"]
	var weights: Array = []
	for ln in lanes:
		var wgt := 1.0
		for s in structures:
			if s["kind"] == "tower" and s["team"] == team and s["lane"] == ln and s["alive"]:
				wgt += (1.0 - _frac(s)) * 2.0
		var mine := 0
		var theirs := 0
		for h in my_heroes:
			if h["alive"] and h["assignment"] == ln:
				mine += 1
		for h in en_heroes:
			if h["alive"] and h["assignment"] == ln:
				theirs += 1
		wgt += maxf(0.0, theirs - mine) * 1.5
		weights.append(wgt)
	return lanes[maxi(0, rng.weighted_pick(weights))]


# ================================================================== chain responses

func _think_chain(v: Dictionary, out: Array) -> void:
	var ch: Dictionary = v["chain"]
	if int(ch["priority"]) != team:
		pending = {}
		return
	var key := "%d_%d" % [ch["chain_id"], ch["links"].size()]
	if pending.get("key", "") != key:
		var choice := _choose_response(v)
		var nearby := 0
		for h in en_heroes + my_heroes:
			if h["alive"]:
				nearby += 1
		var complexity := float(ch["links"].size()) + nearby * 0.1
		var delay := clampf(0.55 + 0.3 * complexity + rng.range_f(0.0, 0.8), 0.5, 3.2)
		var cmd = choice
		if choice.is_empty():
			if not v["legal_response"]:
				cmd = null   # the core's 1.5s anti-tell auto-pass handles it
			else:
				delay = clampf(maxf(delay, float(data.balance["anti_tell_delay"]) + rng.range_f(-0.1, 0.5)), 1.4, 3.3)
				cmd = {"type": "pass"}
		pending = {"key": key, "at": real_clock + delay, "cmd": cmd}
		var top: Dictionary = ch["links"][ch["links"].size() - 1]
		var knew := "enemy L%d %s %s; %d open slot(s); %s" % [ch["links"].size(), data.card_name(top["card_id"]),
			_link_target_text(top), int(ch["open_slots"]), _public_ctx(v)]
		var chose := ""
		if not choice.is_empty():
			chose = "respond with %s" % _card_of(v, int(choice["uid"]))
		elif v["legal_response"]:
			chose = "pass while holding a legal response (delay %.1fs)" % delay
		else:
			chose = "no legal response -> core anti-tell auto-pass (1.5s)"
		_note(v, "Chain", knew, chose)
	if pending.get("cmd") != null and real_clock >= float(pending["at"]):
		out.append(pending["cmd"])
		pending["cmd"] = null


func _link_target_text(l: Dictionary) -> String:
	var t: Dictionary = l["target"]
	if t.has("pos"):
		var n := 0
		for h in my_heroes:
			if h["alive"] and (h["pos"] as Vector2).distance_to(t["pos"]) <= float(data.cards["rift_burst"]["radius"]) + 8.0:
				n += 1
		return "on an area holding %d of my heroes" % n
	if t.has("hero") and int(t["hero"]) >= 0 and by_uid.has(int(t["hero"])):
		var u: Dictionary = by_uid[int(t["hero"])]
		return "on %s %s" % ["my" if int(u["team"]) == team else "their", data.hero_name(u["def_id"])]
	if t.has("slot"):
		return "on my Backrow slot %d" % (int(t["slot"]) + 1)
	if t.has("unit"):
		return "on a structure"
	if int(l.get("bridge", -1)) >= 0:
		return "at %s" % bridge_name(int(l["bridge"]))
	return ""


func bridge_name(i: int) -> String:
	return String(data.map["bridges"][i]["name"])


func _choose_response(v: Dictionary) -> Dictionary:
	var links: Array = v["chain"]["links"]
	var top: Dictionary = links[links.size() - 1]
	if int(top["owner"]) == team:
		return {}
	var cands: Array = []
	var ps := _hand_has(v, "phase_step")
	var br := _hand_has(v, "brace")
	var an := _hand_has(v, "anchor_sigil")
	var rb_def: Dictionary = data.cards["rift_burst"]
	match String(top["card_id"]):
		"rift_burst":
			var pos: Vector2 = top["target"]["pos"]
			for h in my_heroes:
				if not h["alive"] or (h["pos"] as Vector2).distance_to(pos) > float(rb_def["radius"]) + 8.0:
					continue
				var lethal := float(h["hp"]) < float(rb_def["damage"]) + float(rb_def["damage_per_level"]) * 6.0
				if ps >= 0 and not h["anchored"]:
					cands.append({"u": 0.62 + (0.3 if lethal else 0.0), "cmd": {"type": "play_card", "uid": ps, "target": {"hero": h["uid"]}}})
				if br >= 0:
					cands.append({"u": 0.52 + (0.2 if lethal else 0.0), "cmd": {"type": "play_card", "uid": br, "target": {"hero": h["uid"]}}})
		"phase_step":
			var hid := int(top["target"]["hero"])
			for l in links:
				if int(l["owner"]) == team and l["card_id"] in ["rift_burst", "false_crossing", "snare_decoy"] and an >= 0:
					cands.append({"u": 0.88, "cmd": {"type": "play_card", "uid": an, "target": {"hero": hid}}})
					break
		"false_crossing", "snare_decoy":
			var bpos: Vector2 = v["bridges"][int(top["bridge"])]["pos"]
			for h in my_heroes:
				if h["alive"] and (h["pos"] as Vector2).distance_to(bpos) <= float(v["bridge_radius"]) * 1.4 and ps >= 0 and not h["anchored"]:
					cands.append({"u": 0.6 if top["card_id"] == "false_crossing" else 0.38, "cmd": {"type": "play_card", "uid": ps, "target": {"hero": h["uid"]}}})
		"siege_strike":
			pass
	for c in cands:
		c["u"] = float(c["u"]) * float(w["response"])
	var pick := _pick(cands, 0.5)
	return pick.get("cmd", {})


# ================================================================== proactive cards

func _think_cards(v: Dictionary, out: Array) -> void:
	if not _play_is_safe(v):
		return
	var t: float = v["time"]
	var cands: Array = []
	var cds: Dictionary = v["hero_cmd_cooldown"]
	var hold_mult := 1.0 - float(w["hold"])
	# Dead Hero Card Relief: free progress, but only while the deck is healthy.
	if v["relief_available"] and int(v["deck_count"]) > 4:
		for c in v["hand"]:
			var hid := String(data.cards[c["id"]].get("hero", ""))
			if hid != "":
				var h := _hero(hid)
				if not h.is_empty() and not h["alive"]:
					cands.append({"u": 0.55, "cmd": {"type": "relief_discard", "uid": c["uid"]}})
					break
	for c in v["hand"]:
		var cid: String = c["id"]
		var uid := int(c["uid"])
		var def: Dictionary = data.cards[cid]
		match cid:
			"rift_burst":
				var ves := _hero("vesper")
				if ves.is_empty() or not ves["alive"] or float(cds["vesper"]) > 0.0:
					continue
				for e in en_heroes:
					if not e["alive"]:
						continue
					var pos: Vector2 = e["pos"]
					var score := 0.0
					for e2 in en_heroes:
						if e2["alive"] and (e2["pos"] as Vector2).distance_to(pos) <= float(def["radius"]):
							score += 1.0 + (0.6 if _frac(e2) < 0.45 else 0.0)
					for cr in creeps:
						if cr["team"] != team and (cr["pos"] as Vector2).distance_to(pos) <= float(def["radius"]):
							score += 0.1
					cands.append({"u": minf(1.0, 0.25 + 0.25 * score) * float(w["aggro"]), "cmd": {"type": "play_card", "uid": uid, "target": {"pos": pos}},
						"kind": "Rift Burst", "why": "visible enemy heroes clustered (score %.1f) around %s" % [score, data.hero_name(e["def_id"])]})
			"mark_for_siege":
				var arc := _hero("archer")
				if arc.is_empty() or not arc["alive"] or float(cds["archer"]) > 0.0:
					continue
				for s in structures:
					if s["team"] == team or not s["alive"] or s["marked"] or (s["kind"] == "base" and not v["base_vulnerable"][1 - team]):
						continue
					var n := _own_units_near(s["pos"], 260.0)
					if n >= 4:
						var u := 0.3 + 0.05 * n + (0.25 if _hand_has(v, "siege_strike") >= 0 else 0.0)
						cands.append({"u": minf(0.92, u) * float(w["aggro"]), "cmd": {"type": "play_card", "uid": uid, "target": {"unit": s["uid"]}}})
			"siege_strike":
				var kn := _hero("knight")
				if kn.is_empty() or not kn["alive"] or float(cds["knight"]) > 0.0:
					continue
				for s in structures:
					if s["team"] == team or not s["alive"] or (s["kind"] == "base" and not v["base_vulnerable"][1 - team]):
						continue
					var u := 0.0
					if s["marked"]:
						u = 0.95
					elif float(s["hp"]) <= float(def["damage"]):
						u = 0.9
					elif _own_units_near(s["pos"], 260.0) >= 5:
						u = 0.3 * float(w["aggro"])
					if u > 0.0:
						cands.append({"u": u, "cmd": {"type": "play_card", "uid": uid, "target": {"unit": s["uid"]}}})
			"false_crossing", "snare_decoy":
				for b in v["free_bridges"]:
					if v["my_backrow"].find(null) < 0:
						break
					var u := _bridge_value(v, int(b), t)
					if cid == "snare_decoy":
						u *= 0.85
					cands.append({"u": u * float(w["trap"]), "cmd": {"type": "play_card", "uid": uid, "target": {"bridge": int(b)}},
						"kind": "Set " + data.card_name(cid), "why": "%s value %.2f (from public hero assignments / boss timer)" % [bridge_name(int(b)), u]})
			"backrow_breaker":
				var odds := trap_odds(v)
				for b in v["enemy"]["backrow"]:
					if not b["occupied"] or b["state"] != "set":
						continue
					var kind: String = b["card_id"]
					var threat := 1.0 if kind == "false_crossing" else (0.25 if kind == "snare_decoy" else float(odds["false_crossing"]) + 0.5 * float(odds["snare_decoy"]))
					var bait := 0.0
					if kind != "false_crossing" and _pin_armed(v, b):
						bait = 1.0 if kind == "snare_decoy" else float(odds["snare_decoy"])
					var rel := _bridge_relevance(v, int(b["bridge"]))
					var traffic := _bridge_traffic(v, int(b["bridge"]))
					var armed := _pin_armed(v, b)
					var approaching := _ally_approaching(v, int(b["bridge"]))
					var base := 0.28 + 0.30 * rel + 0.18 * traffic + (0.15 if armed else 0.0) + (0.22 if approaching else 0.0)
					var u := (base * clampf(threat / 0.75, 0.0, 1.3) - 0.12 * bait) * float(w["breaker"])
					var ident: String = ("revealed " + data.card_name(kind)) if kind != "" else "face-down, deck-list odds FC %d%% / Snare %d%%" % [int(float(odds["false_crossing"]) * 100.0), int(float(odds["snare_decoy"]) * 100.0)]
					cands.append({"u": u, "cmd": {"type": "play_card", "uid": uid, "target": {"slot": int(b["slot"])}},
						"kind": "Backrow Breaker", "cost_mult": 0.5, "why": "slot %d @ %s, %s, %s, relevance %.1f, traffic %.2f, ally approaching %s, bait risk %.2f" % [int(b["slot"]) + 1, bridge_name(int(b["bridge"])), ident, "armed" if armed else "not armed yet", rel, traffic, "yes" if approaching else "no", bait]})
			"phase_step":
				for h in my_heroes:
					if h["alive"] and _frac(h) < 0.25 and _danger_near(h["pos"], 220.0):
						cands.append({"u": 0.7 * hold_mult, "cmd": {"type": "play_card", "uid": uid, "target": {"hero": h["uid"]}}})
			"brace":
				for h in my_heroes:
					if h["alive"] and _frac(h) < 0.4 and _enemy_hero_near(h["pos"], 200.0):
						cands.append({"u": 0.52 * hold_mult, "cmd": {"type": "play_card", "uid": uid, "target": {"hero": h["uid"]}}})
			"anchor_sigil":
				for e in en_heroes:
					if e["alive"] and _frac(e) < 0.35 and _own_hero_near(e["pos"], 220.0):
						cands.append({"u": 0.62 * (1.0 - float(w["hold"]) * 0.5), "cmd": {"type": "play_card", "uid": uid, "target": {"hero": e["uid"]}}})
	var cost := draw_cost(v)
	if cost > 0.0:
		for c in cands:
			c["u"] = float(c["u"]) - cost * float(c.get("cost_mult", 1.0))
	var pick := _pick(cands, float(w["threshold"]))
	if not pick.is_empty():
		out.append(pick["cmd"])
		if pick.has("why"):
			_note(v, pick["kind"], "%s; %s" % [pick["why"], _public_ctx(v)], "play (utility %.2f after draw cost %.2f)" % [float(pick["u"]), cost])


## Deck Out awareness: a play that completes 2/2 forces a bonus draw = one card closer to losing.
## The cost grows when our deck is the shorter one, so the AI stops racing itself to Deck Out.
func draw_cost(v: Dictionary) -> float:
	if int(v["progress"]) + 1 < int(data.balance["bonus_draw_every"]):
		return 0.0
	var mine := int(v["deck_count"])
	var theirs := int(v["enemy"]["deck_count"])
	var scarcity := clampf((18.0 - mine) / 18.0, 0.0, 1.0)
	var behind := clampf(float(theirs - mine + 1) / 4.0, 0.0, 1.0)
	return 0.12 + 0.25 * scarcity + 0.25 * behind * scarcity


func _own_units_near(pos: Vector2, r: float) -> int:
	var n := 0
	for c in creeps:
		if c["team"] == team and (c["pos"] as Vector2).distance_to(pos) <= r:
			n += 1
	for h in my_heroes:
		if h["alive"] and (h["pos"] as Vector2).distance_to(pos) <= r:
			n += 2
	return n


func _danger_near(pos: Vector2, r: float) -> bool:
	if _enemy_hero_near(pos, r):
		return true
	for s in structures:
		if s["team"] != team and s["alive"] and (s["pos"] as Vector2).distance_to(pos) <= 190.0:
			return true
	return false


func _enemy_hero_near(pos: Vector2, r: float) -> bool:
	for e in en_heroes:
		if e["alive"] and (e["pos"] as Vector2).distance_to(pos) <= r:
			return true
	return false


func _own_hero_near(pos: Vector2, r: float) -> bool:
	for h in my_heroes:
		if h["alive"] and (h["pos"] as Vector2).distance_to(pos) <= r:
			return true
	return false


func _bridge_value(v: Dictionary, b: int, t: float) -> float:
	var br: Dictionary = v["bridges"][b]
	var lane: String = br["lane"]
	if lane != "":
		var n := 0
		for e in en_heroes:
			if e["alive"] and e["assignment"] == lane:
				n += 1
		return 0.3 + 0.15 * n
	var u := 0.22
	var boss: Dictionary = v["boss"]
	if (br["pos"] as Vector2).distance_to(boss["pos"]) < float(v["bridge_radius"]) + 20.0 and (boss["alive"] or float(boss["next_spawn"]) - t < 40.0):
		u = 0.6
	for e in en_heroes:
		if e["alive"] and e["assignment"] == "jungle":
			u += 0.1
	return u


## Public "traffic" at a crossing: heroes (both sides) assigned through it or standing near it, 0..1.
func _bridge_traffic(v: Dictionary, b: int) -> float:
	var br: Dictionary = v["bridges"][b]
	var bpos: Vector2 = br["pos"]
	var is_boss_ford: bool = bpos.distance_to(v["boss"]["pos"]) < float(v["bridge_radius"]) + 20.0
	var n := 0.0
	for h in my_heroes + en_heroes:
		if not h["alive"]:
			continue
		if (br["lane"] != "" and h["assignment"] == br["lane"]) or (is_boss_ford and h["assignment"] == "boss") 				or (br["lane"] == "" and h["assignment"] == "jungle") or (h["pos"] as Vector2).distance_to(bpos) < 300.0:
			n += 1.0
	return clampf(n / 4.0, 0.0, 1.0)


## Is one of my heroes closing in on this crossing (public positions only)?
func _ally_approaching(v: Dictionary, b: int) -> bool:
	var bpos: Vector2 = v["bridges"][b]["pos"]
	for h in my_heroes:
		if h["alive"] and (h["pos"] as Vector2).distance_to(bpos) < 350.0:
			return true
	return false


func _bridge_relevance(v: Dictionary, b: int) -> float:
	var br: Dictionary = v["bridges"][b]
	var bpos: Vector2 = br["pos"]
	var rel := 0.0
	for h in my_heroes:
		if not h["alive"]:
			continue
		if (br["lane"] != "" and h["assignment"] == br["lane"]) or (h["assignment"] == "boss" and bpos.distance_to(v["boss"]["pos"]) < float(v["bridge_radius"]) + 20.0):
			rel = maxf(rel, 0.5)
			if (h["pos"] as Vector2).distance_to(bpos) < 350.0:
				rel = 1.0
	return rel


# ================================================================== bridge approach (fog-fair)

func _think_bridges(v: Dictionary, out: Array) -> bool:
	var t: float = v["time"]
	for h in my_heroes:
		if not h["alive"] or h["mode"] != "lane":
			continue
		var bi := -1
		for i in v["bridges"].size():
			if v["bridges"][i]["lane"] == h["lane"]:
				bi = i
		if bi < 0:
			continue
		var bpos: Vector2 = v["bridges"][bi]["pos"]
		var d := (h["pos"] as Vector2).distance_to(bpos)
		if d > 230.0 or d < float(v["bridge_radius"]):
			continue
		for b in v["enemy"]["backrow"]:
			if not b["occupied"] or int(b["bridge"]) != bi or b["state"] != "set":
				continue
			var key := "%d_%d" % [h["uid"], b["slot"]]
			if t - float(pin_memory.get(key, -999.0)) < 12.0:
				continue
			pin_memory[key] = t
			var odds := trap_odds(v)
			var kind: String = b["card_id"]
			var threat := 1.0 if kind == "false_crossing" else (0.45 if kind == "snare_decoy" else float(odds["false_crossing"]) + 0.5 * float(odds["snare_decoy"]))
			var kn := _hero("knight")
			var can_test: bool = not kn.is_empty() and kn["alive"] and kn["uid"] != h["uid"]
			var brk := _hand_has(v, "backrow_breaker")
			var opts := ["push", "test", "rotate", "breaker"]
			var weights := [
				float(w["push"]) * (1.2 - threat * 0.6),
				float(w["test"]) * (0.4 + threat) if can_test else 0.0,
				float(w["rotate"]) * (0.3 + threat * 0.5),
				float(w["breaker"]) * (0.7 + threat) * (1.35 if _pin_armed(v, b) else 1.0) if brk >= 0 and _play_is_safe(v) else 0.0,
			]
			var choice: String = opts[maxi(0, rng.weighted_pick(weights))]
			last_decision_note = "%s near %s pin: %s (threat %.2f)" % [h["def_id"], v["bridges"][bi]["name"], choice, threat]
			var ident: String = ("revealed " + data.card_name(kind)) if kind != "" else "face-down, odds FC %d%% / Snare %d%% (deck list minus seen cards)" % [int(float(odds["false_crossing"]) * 100.0), int(float(odds["snare_decoy"]) * 100.0)]
			var chose_txt: String = {"push": "push through", "test": "send Tank to test + hold 6s", "rotate": "rotate lanes", "breaker": "use Backrow Breaker"}[choice]
			_note(v, "Bridge call", "%s approaching enemy pin %d @ %s (%s, %s); threat %.2f; %s" % [data.hero_name(h["def_id"]), int(b["slot"]) + 1,
				v["bridges"][bi]["name"], ident, "armed" if _pin_armed(v, b) else "not armed", threat, _public_ctx(v)], chose_txt)
			match choice:
				"test":
					out.append({"type": "order_hero", "hero": kn["uid"], "assignment": h["lane"]})
					out.append({"type": "hold", "hero": h["uid"], "seconds": 6.0})
				"rotate":
					var other: String = "mid" if h["lane"] != "mid" else ["top", "bot"][rng.range_i(0, 1)]
					out.append({"type": "order_hero", "hero": h["uid"], "assignment": other})
				"breaker":
					out.append({"type": "play_card", "uid": brk, "target": {"slot": int(b["slot"])}})
			return choice != "push"
	return false


# ================================================================== hero orders

func _think_orders(v: Dictionary, out: Array) -> void:
	var boss: Dictionary = v["boss"]
	var my_alive := 0
	var en_alive := 0
	for h in my_heroes:
		if h["alive"]:
			my_alive += 1
	for e in en_heroes:
		if e["alive"]:
			en_alive += 1
	var on_boss: Array = []
	for h in my_heroes:
		if h["alive"] and h["assignment"] == "boss":
			on_boss.append(h)
	if boss["alive"]:
		var en_at_boss := 0
		for e in en_heroes:
			if e["alive"] and (e["pos"] as Vector2).distance_to(boss["pos"]) < 320.0:
				en_at_boss += 1
		if on_boss.size() < 2 and my_alive >= en_alive and en_at_boss <= on_boss.size() + 1 and rng.next_float() < 0.45 * float(w["boss"]):
			var pool: Array = []
			for h in my_heroes:
				if h["alive"] and h["assignment"] != "boss":
					pool.append(h)
			pool.sort_custom(func(a, b): return (a["pos"] as Vector2).distance_to(boss["pos"]) < (b["pos"] as Vector2).distance_to(boss["pos"]))
			for i in mini(2 - on_boss.size(), pool.size()):
				out.append({"type": "order_hero", "hero": pool[i]["uid"], "assignment": "boss"})
			return
		if on_boss.size() > 0 and en_at_boss > on_boss.size() + 1:
			for h in on_boss:
				out.append({"type": "order_hero", "hero": h["uid"], "assignment": "mid"})
			return
	# lane defense: a lane with a hurt tower, enemy heroes, and nobody home
	for ln in ["top", "mid", "bot"]:
		var tw: Dictionary = {}
		for s in structures:
			if s["kind"] == "tower" and s["team"] == team and s["lane"] == ln:
				tw = s
		if tw.is_empty() or not tw["alive"] or _frac(tw) > 0.55:
			continue
		var mine := 0
		var theirs := 0
		for h in my_heroes:
			if h["alive"] and h["assignment"] == ln:
				mine += 1
		for e in en_heroes:
			if e["alive"] and e["assignment"] == ln:
				theirs += 1
		if mine == 0 and theirs > 0:
			var donor: Dictionary = {}
			for h in my_heroes:
				if h["alive"] and h["assignment"] == "jungle":
					donor = h
			if donor.is_empty():
				var counts := {}
				for h in my_heroes:
					if h["alive"]:
						counts[h["assignment"]] = int(counts.get(h["assignment"], 0)) + 1
				for h in my_heroes:
					if h["alive"] and int(counts.get(h["assignment"], 0)) >= 2:
						donor = h
			if not donor.is_empty():
				out.append({"type": "order_hero", "hero": donor["uid"], "assignment": ln})
				return
	# Rusher: pile onto the weakest enemy tower
	if personality == "rusher":
		var weakest: Dictionary = {}
		for s in structures:
			if s["kind"] == "tower" and s["team"] != team and s["alive"] and _frac(s) < 0.45:
				if weakest.is_empty() or float(s["hp"]) < float(weakest["hp"]):
					weakest = s
		if not weakest.is_empty():
			for h in my_heroes:
				if h["alive"] and h["assignment"] == "jungle":
					out.append({"type": "order_hero", "hero": h["uid"], "assignment": weakest["lane"]})
					return
