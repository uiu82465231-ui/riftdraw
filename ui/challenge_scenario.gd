class_name ChallengeScenario
extends RefCounted
## Challenge "Break the Line" (after the Tutorial). Deterministic, no Nodes, testable headless.
##
## Red's heroes are away (recalling) and a face-down Red card guards the Mid Bridge, where your squad
## waits for orders. Destroy one Red Outer Tower before time runs out. Two intended plans:
##   A) Backrow Breaker the pin, then order the squad through Mid and push the Mid tower.
##   B) Go around: order the squad Top, Mark for Siege + Siege Strike the Top tower, finish it.
## Uses the normal map, starter cards and rules; only the starting state is arranged (same debug
## fixtures as the tests). The Red controller is the passive scripted bot (acts via submit only).

const SEED := 3030
const TIME_LIMIT := 55.0
const TOWER_HP := 1500.0
const TOP_HP := 1800.0
const HERO_LEVEL := 1
const PLAYER_HAND := ["backrow_breaker", "mark_for_siege", "siege_strike", "brace"]
const TRAP_CARD := "false_crossing"


static func squad_lineup() -> Dictionary:
	return {"knight": "mid", "vesper": "mid", "archer": "mid", "lantern": "mid"}


## Returns {sim, bot, uids, start_time, trap_slot, mid_bridge, targets: {mid, top}}.
static func build(params: Dictionary = {}) -> Dictionary:
	var tower_hp := float(params.get("tower_hp", TOWER_HP))
	var data := RDData.load_default()
	var sim := RDSim.new(data, {"seed": SEED, "spawn_waves": true, "spawn_jungle": false, "spawn_boss": false,
		"pause_mode": false, "max_chain_responses": 2})
	var bot := TutorialScenario.Bot.new()
	sim.controllers[1] = bot
	sim.submit({"type": "deploy", "team": 0, "lineup": squad_lineup(), "paths": {}})
	var guard := 0
	while sim.phase == "deploy" and guard < 20:
		sim.step()
		guard += 1
	var mid_len := sim.map.length("mid")
	var mid_bridge := sim.map.bridge_lane_index("mid")
	# squad waits west of the Mid Bridge, holding until the player gives an order
	var i := 0
	for hid in sim.data.hero_order:
		var u := sim.combat.hero_unit(0, hid)
		sim.combat.set_level(u, int(params.get("hero_level", HERO_LEVEL)))
		u.hp = u.max_hp
		sim.debug_place_hero(0, hid, "mid", mid_len * 0.5 - 150.0 - 18.0 * i, 9999.0)
		u.lat = -9.0 + 6.0 * i
		i += 1
	# Red's heroes are recalling for the whole challenge
	for hid in sim.data.hero_order:
		var r := sim.debug_kill_hero(1, hid)
		r.respawn_at = sim.game_time + 9999.0
	var targets := {}
	for ln in ["mid", "top"]:
		var tw := sim.combat.tower(1, ln)
		tw.hp = minf(tw.max_hp, float(params.get(ln + "_hp", TOP_HP if ln == "top" else tower_hp)))
		targets[ln] = tw.uid
	var slot := sim.debug_set_trap(1, String(params.get("trap", TRAP_CARD)), mid_bridge, sim.game_time - 30.0, sim.round_num - 1)
	sim.debug_clear_hand(0)
	sim.debug_clear_hand(1)
	var uids := {}
	for cid in PLAYER_HAND:
		uids[cid] = sim.debug_give_card(0, cid)
	return {"sim": sim, "bot": bot, "uids": uids, "start_time": sim.game_time, "trap_slot": slot,
		"mid_bridge": mid_bridge, "targets": targets, "time_limit": float(params.get("time_limit", TIME_LIMIT))}


## The battlefield is frozen (planning phase) until the player's first command; the clock starts then.
static func start_clock(sc: Dictionary) -> void:
	if not bool(sc.get("clock_started", false)):
		sc["clock_started"] = true
		sc["start_time"] = (sc["sim"] as RDSim).game_time


static func time_left(sc: Dictionary) -> float:
	if not bool(sc.get("clock_started", false)):
		return float(sc["time_limit"])
	return maxf(0.0, float(sc["time_limit"]) - ((sc["sim"] as RDSim).game_time - float(sc["start_time"])))


## "" while running, otherwise "win" / "timeout" (pure function of the sim state).
static func status(sc: Dictionary) -> String:
	var sim: RDSim = sc["sim"]
	for ln in sim.map.lane_names:
		var tw := sim.combat.tower(1, ln)
		if not tw.alive:
			return "win"
	if bool(sc.get("clock_started", false)) and sim.game_time - float(sc["start_time"]) >= float(sc["time_limit"]):
		return "timeout"
	return ""


## Which plan the player actually used (for the debrief), from public events / state.
static func plan_used(sc: Dictionary, trap_fired_on_us: bool, breaker_hit_pin: bool, strike_hit_target: bool) -> String:
	if strike_hit_target:
		return "B"
	if breaker_hit_pin and not trap_fired_on_us:
		return "A"
	if trap_fired_on_us:
		return "brute"
	return "other"
