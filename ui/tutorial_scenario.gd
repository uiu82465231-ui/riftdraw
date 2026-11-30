class_name TutorialScenario
extends RefCounted
## Deterministic tutorial scenario (no Nodes, testable headless).
##
## Builds a normal RDSim on the normal map with the starter deck, then fixes the hands so the
## lesson is repeatable. The scripted opponent is a regular controller: it only reads RDView and
## acts through sim.submit(), exactly like the real AI. Setup uses the same debug fixtures the unit
## tests use; tutorial options live only in this sim and never leak into normal matches.

const SEED := 2026
const STAGE_TRAP := 2      # lesson 2: Set False Crossing on the highlighted crossing
const STAGE_CHAIN := 3     # lesson 3: answer the enemy's Rift Burst with Brace (Retry restarts here)
const PLAYER_HAND := ["false_crossing", "brace", "siege_strike", "mark_for_siege"]


class Bot extends RefCounted:
	## Scripted opponent: deploys, then casts one Rift Burst on the Blue Knight when cued.
	var cue_cast := false
	var cast_done := false
	var deployed := false
	var personality := "tutorial"
	var last_decision_note := "scripted tutorial opponent"
	var decision_log: Array = []

	func think(v: Dictionary, _dt: float) -> Array:
		if v["phase"] == "deploy":
			if deployed:
				return []
			deployed = true
			return [{"type": "deploy", "lineup": RDSim.default_lineup(), "paths": {}}]
		if v["phase"] != "battle" or not cue_cast or cast_done or v["chain"]["active"]:
			return []
		var uid := -1
		for c in v["hand"]:
			if c["id"] == "rift_burst":
				uid = int(c["uid"])
		var target := Vector2.ZERO
		var found := false
		for u in v["units"]:
			if u["kind"] == "hero" and int(u["team"]) != int(v["team"]) and u["def_id"] == "knight" and u["alive"]:
				target = u["pos"]
				found = true
		if uid < 0 or not found:
			return []
		cast_done = true
		decision_log.append({"time": float(v["time"]), "kind": "Tutorial", "knew": "Blue Knight position (public)", "chose": "Rift Burst on the Knight"})
		return [{"type": "play_card", "uid": uid, "target": {"pos": target}}]


static func trap_bridge(map: RDMap, knight_lane: String) -> int:
	var idx := map.bridge_lane_index(knight_lane)
	return idx if idx >= 0 else map.bridge_lane_index("mid")


static func recommended_lineup(knight_lane: String) -> Dictionary:
	var l := RDSim.default_lineup()
	l["knight"] = knight_lane
	return l


## Returns {sim, bot, bridge, uids}. stage >= STAGE_CHAIN starts with the trap already Set
## (submitted as a normal player command) so Retry jumps straight to the Chain lesson.
static func build(lineup: Dictionary, stage: int) -> Dictionary:
	var data := RDData.load_default()
	var sim := RDSim.new(data, {"seed": SEED, "spawn_waves": false, "spawn_jungle": false, "spawn_boss": false,
		"pause_mode": true, "max_chain_responses": 2})
	var bot := Bot.new()
	sim.controllers[1] = bot
	sim.submit({"type": "deploy", "team": 0, "lineup": lineup, "paths": {}})
	var guard := 0
	while sim.phase == "deploy" and guard < 20:
		sim.step()
		guard += 1
	sim.debug_clear_hand(0)
	var uids := {}
	for cid in PLAYER_HAND:
		uids[cid] = sim.debug_give_card(0, cid)
	sim.debug_clear_hand(1)
	sim.debug_give_card(1, "rift_burst")
	var bridge := trap_bridge(sim.map, String(lineup.get("knight", "top")))
	if stage >= STAGE_CHAIN:
		sim.submit({"type": "play_card", "team": 0, "uid": uids["false_crossing"], "target": {"bridge": bridge}})
	return {"sim": sim, "bot": bot, "bridge": bridge, "uids": uids}
