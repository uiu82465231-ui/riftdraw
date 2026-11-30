class_name WebHooks
extends RefCounted
## Web-only, non-intrusive testability hooks (no effect on desktop builds).
##
## URL query parameters (parsed via JavaScriptBridge):
##   ?autopilot=1   start an AI-vs-AI match immediately (skips the Deploy screen)
##   ?quickstart=1  skip the Deploy screen with the default lineup (you play Blue)
##   ?speed=4       battle speed multiplier (1, 2, 4, 8 ... capped at 16)
##   ?seed=123      match seed          ?ai=rusher|trapper|counter   Red AI personality
##   ?cap=3         chain cap 1+3 (default 1+2)         ?pause=1  full-pause chains
##   ?tutorial=1    open the tutorial directly        ?challenge=1   open the Challenge directly
##   ?deck=siege|crossing   Blue deck preset   ?aideck=siege|crossing   Red deck preset
##                  (with ?quickstart / ?autopilot; without them old links keep the legacy deck)
##
## Read-only state hook, refreshed every ~0.5s while a match is on screen:
##   window.riftdrawDebug      -> object snapshot (see snapshot())
##   window.riftdrawDebugJSON  -> the same snapshot as a JSON string

const PUBLISH_INTERVAL := 0.5

static var _accum := 0.0


static func is_web() -> bool:
	return OS.has_feature("web")


static func parse_query(raw: String) -> Dictionary:
	var out := {}
	var q := raw.trim_prefix("?")
	if q == "":
		return out
	for part in q.split("&", false):
		var kv := part.split("=", true, 1)
		var key := kv[0].uri_decode()
		out[key] = kv[1].uri_decode() if kv.size() > 1 else "1"
	return out


static func query_params() -> Dictionary:
	if not is_web():
		return {}
	return parse_query(str(JavaScriptBridge.eval("window.location.search", true)))


## Translate query params into the settings dict used by main.gd (empty = show the Deploy screen).
static func settings_from_params(p: Dictionary) -> Dictionary:
	var auto := str(p.get("autopilot", "0")) in ["1", "true"]
	if not auto and not str(p.get("quickstart", "0")) in ["1", "true"]:
		return {}
	var pers := str(p.get("ai", "counter"))
	if not RDAI.PERSONALITIES.has(pers):
		pers = "counter"
	var s := {
		"lineup": RDSim.default_lineup(), "paths": {}, "personality": pers,
		"max_chain_responses": 3 if str(p.get("cap", "2")) == "3" else 2,
		"pause_mode": str(p.get("pause", "0")) in ["1", "true"],
		"seed": int(p.get("seed", "12345")), "seed_fixed": true, "autopilot": auto,
	}
	if p.has("deck"):
		s["deck"] = str(p["deck"])
	if p.has("aideck"):
		s["ai_deck"] = str(p["aideck"])
	return s


static func speed_from_params(p: Dictionary) -> float:
	return clampf(float(p.get("speed", "1")), 0.0, 16.0) if p.has("speed") else -1.0


## JSON-safe snapshot of the live match for browser agents (numbers, strings, arrays, dictionaries only).
static func snapshot(sim: RDSim, speed: float = 1.0, paused: bool = false) -> Dictionary:
	var towers := []
	var bases := []
	var heroes := []
	for team in 2:
		var tw := {}
		for ln in sim.map.lane_names:
			var t := sim.combat.tower(team, ln)
			tw[ln] = {"hp": int(t.hp), "max": int(t.max_hp), "alive": t.alive}
		towers.append(tw)
		var b := sim.combat.base(team)
		bases.append({"hp": int(b.hp), "max": int(b.max_hp), "alive": b.alive, "vulnerable": sim.combat.base_vulnerable(team)})
		var hs := []
		for uid in sim.combat.heroes[team]:
			var u: RDUnit = sim.unit_by_id[uid]
			hs.append({"hero": u.def_id, "level": u.level, "alive": u.alive, "hp": int(u.hp), "max_hp": int(u.max_hp),
				"assignment": u.assignment, "skills": sim.combat.available_skills(u).size(), "items": u.items.size()})
		heroes.append(hs)
	var players := []
	for team in 2:
		var pl: RDPlayer = sim.players[team]
		players.append({"deck": pl.deck.size(), "hand": pl.hand.size(), "backrow": pl.backrow_count(),
			"draw_progress": pl.progress, "gold": int(pl.gold), "discard": pl.discard.size(), "decked_out": pl.decked_out})
	var c := sim.cards
	var tel := sim.telemetry.summary(sim)
	return {
		"phase": sim.phase, "time": snappedf(sim.game_time, 0.1), "round": sim.round_num, "decks": sim.deck_ids.duplicate(),
		"sfx": {"muted": Sfx.muted, "count": Sfx.played.size(), "recent": Sfx.played.slice(maxi(0, Sfx.played.size() - 8))},
		"round_left": snappedf(sim.round_time_left(), 0.1), "tick": sim.tick, "seed": sim.seed_value,
		"speed": speed, "paused": paused, "winner": sim.winner, "end_reason": sim.end_reason,
		"towers": towers, "bases": bases, "heroes": heroes, "players": players,
		"chain": {"active": c.chain_active(), "links": c.chain.size(), "priority": c.priority,
			"open_slots": c.open_slots() if c.chain_active() else sim.max_chain_responses,
			"cap": sim.max_chain_responses, "window_left": snappedf(c.window_left, 0.1)},
		"boss": {"alive": sim.combat.boss() != null and sim.combat.boss().alive, "kills": tel["boss_kills"],
			"first_team": tel["first_boss_team"], "buff": [sim.combat.has_boss_buff(0), sim.combat.has_boss_buff(1)]},
		"telemetry": {"slow_pct": tel["slow_pct"], "chains": tel["chains_opened"], "windows": tel["windows_opened"],
			"window_timeouts": tel["window_timeouts"], "traps_set": tel["traps_set"], "traps_triggered": tel["traps_triggered"],
			"traps_destroyed": tel["traps_destroyed_untriggered"], "trap_destroyed_pct": tel["trap_destroyed_pct"],
			"hero_kills": tel["hero_kills"], "towers_destroyed": tel["towers_destroyed"]},
	}


## Call every frame; publishes window.riftdrawDebug on web every PUBLISH_INTERVAL seconds.
static func tick(sim: RDSim, delta: float, speed: float, paused: bool, extra: Dictionary = {}) -> void:
	if not is_web():
		return
	_accum += delta
	if _accum < PUBLISH_INTERVAL:
		return
	_accum = 0.0
	var snap := snapshot(sim, speed, paused)
	snap.merge(extra, true)
	var json := JSON.stringify(snap)
	JavaScriptBridge.eval("window.riftdrawDebug = Object.freeze(JSON.parse(%s)); window.riftdrawDebugJSON = %s;" % [
		JSON.stringify(json), JSON.stringify(json)], true)
