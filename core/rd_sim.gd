class_name RDSim
extends RefCounted
## Deterministic headless simulation core for Riftdraw.
##
## - Advances in fixed REAL ticks (tick_seconds). While a Chain window is open the battlefield
##   runs in Tactical Slow (game time x tactical_slow_scale) or full pause (pause_mode).
## - Every input (human UI, AI, replay) goes through submit(cmd) and is recorded in command_log
##   with the tick it was applied on -> replays/lockstep PvP can re-feed the same log.
## - No Node / rendering dependencies. The UI only reads state and calls submit().

const BLUE := 0
const RED := 1
const NEUTRAL := 2
const LANES := ["top", "mid", "bot"]
const ASSIGNMENTS := ["top", "mid", "bot", "jungle"]

var data: RDData
var bal: Dictionary
var opts: Dictionary
var map: RDMap
var rng: RDRng
var seed_value: int = 1
var tick_seconds: float = 0.05
var tick: int = 0
var game_time: float = 0.0
var phase: String = "deploy"        # deploy, battle, over
var pause_mode: bool = false
var max_chain_responses: int = 2
var deck_ids: Array = ["legacy", "legacy"]   # deck preset per team (public match setup)

var units: Array = []
var unit_by_id: Dictionary = {}
var next_uid: int = 1
var players: Array = []
var combat: RDCombat
var cards: RDCards
var telemetry: RDTelemetry

var controllers: Array = [null, null]   # objects with think(view: Dictionary, real_dt: float) -> Array
var controller_interval: int = 2
var command_log: Array = []
var events: Array = []
var log_lines: Array = []
var reveal_log: Array = []           # ground truth of hidden cards, shown only in the post-match reveal

var round_num: int = 1
var round_elapsed: float = 0.0
var deployed: Array = [false, false]
var winner: int = -1                # 0 blue, 1 red, 2 draw
var end_reason: String = ""


func _init(p_data: RDData = null, p_opts: Dictionary = {}) -> void:
	data = p_data if p_data != null else RDData.load_default()
	opts = p_opts
	bal = data.balance
	tick_seconds = float(bal.get("tick_seconds", 0.05))
	seed_value = int(opts.get("seed", 1))
	rng = RDRng.new(seed_value)
	pause_mode = bool(opts.get("pause_mode", false))
	max_chain_responses = int(opts.get("max_chain_responses", bal.get("max_chain_responses", 2)))
	# Old setups / links / replays have no "decks" -> the legacy deck for both sides.
	var dk: Array = opts.get("decks", [])
	for t in 2:
		deck_ids[t] = data.resolve_deck_id(String(dk[t]) if t < dk.size() else data.default_deck)
	map = RDMap.new(data.map)
	telemetry = RDTelemetry.new()
	for t in 2:
		players.append(RDPlayer.new(t, int(bal.get("backrow_slots", 5))))
	combat = RDCombat.new(self)
	cards = RDCards.new(self)
	combat.setup_structures()
	combat.setup_heroes()
	cards.setup_decks()


# ------------------------------------------------------------------ main loop

func step() -> void:
	if phase == "over":
		return
	tick += 1
	if phase == "deploy":
		_run_controllers(tick_seconds)
		return
	telemetry.total_ticks += 1
	cards.update_window(tick_seconds)
	var scale := 1.0
	if cards.chain_active():
		telemetry.slow_ticks += 1
		scale = 0.0 if pause_mode else float(bal.get("tactical_slow_scale", 0.25))
	if scale > 0.0 and phase == "battle":
		_advance(tick_seconds * scale)
	if phase == "battle":
		_run_controllers(tick_seconds)


func _advance(dt: float) -> void:
	game_time += dt
	telemetry.duration = game_time
	round_elapsed += dt
	var round_len := float(bal.get("round_seconds", 45.0))
	if round_elapsed >= round_len:
		round_elapsed -= round_len
		round_num += 1
		log_msg("Round %d begins - both players draw 1." % round_num)
		emit_ev("round", {"round": round_num})
		cards.on_new_round()
		if phase != "battle":
			return
	combat.update(dt)
	if phase != "battle":
		return
	cards.update_traps()


func _run_controllers(real_dt: float) -> void:
	for t in 2:
		var c = controllers[t]
		if c == null:
			continue
		if (tick + t) % controller_interval != 0:
			continue
		var view := RDView.build(self, t)
		var cmds: Array = c.think(view, real_dt * controller_interval)
		for cmd in cmds:
			cmd["team"] = t
			submit(cmd)
			if phase == "over":
				return


## Everything needed (with the command log) to replay this match: seed, decks and rule options.
func match_setup() -> Dictionary:
	return {"seed": seed_value, "decks": deck_ids.duplicate(), "max_chain_responses": max_chain_responses,
		"pause_mode": pause_mode, "spawn_waves": combat.spawn_waves, "spawn_jungle": combat.spawn_jungle,
		"spawn_boss": combat.spawn_boss}


## Rebuild a match from match_setup() + command_log and run it to `ticks` (no controllers).
static func replay(setup: Dictionary, log: Array, ticks: int, p_data: RDData = null) -> RDSim:
	var r := RDSim.new(p_data if p_data != null else RDData.load_default(), setup.duplicate(true))
	var li := 0
	while li < log.size() and int(log[li]["tick"]) == 0:
		r.submit(log[li]["cmd"])
		li += 1
	for i in ticks:
		r.step()
		while li < log.size() and int(log[li]["tick"]) == r.tick:
			r.submit(log[li]["cmd"])
			li += 1
	return r


func round_time_left() -> float:
	return float(bal.get("round_seconds", 45.0)) - round_elapsed


# ------------------------------------------------------------------ commands

func submit(cmd: Dictionary) -> Dictionary:
	if phase == "over":
		return fail("Match is over.")
	var team := int(cmd.get("team", -1))
	if team != 0 and team != 1:
		return fail("Bad team.")
	var res: Dictionary
	var t := String(cmd.get("type", ""))
	if phase == "deploy" and t != "deploy":
		return fail("Lineup not confirmed yet.")
	match t:
		"deploy":
			res = _cmd_deploy(cmd)
		"play_card":
			res = cards.cmd_play(cmd)
		"pass":
			res = cards.cmd_pass(team)
		"relief_discard":
			res = cards.cmd_relief(cmd)
		"order_hero":
			res = combat.cmd_order(cmd)
		"hold":
			res = combat.cmd_hold(cmd)
		"respawn":
			res = combat.cmd_respawn(cmd)
		"set_path":
			res = combat.cmd_set_path(cmd)
		_:
			res = fail("Unknown command '%s'." % t)
	if res.get("ok", false):
		command_log.append({"tick": tick, "cmd": cmd.duplicate(true)})
	return res


static func ok(extra: Dictionary = {}) -> Dictionary:
	var d := {"ok": true, "reason": ""}
	d.merge(extra, true)
	return d


static func fail(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}


func _cmd_deploy(cmd: Dictionary) -> Dictionary:
	var team := int(cmd["team"])
	if phase != "deploy":
		return fail("Not in deploy phase.")
	if deployed[team]:
		return fail("Lineup already confirmed.")
	var lineup: Dictionary = cmd.get("lineup", {})
	var paths: Dictionary = cmd.get("paths", {})
	for hid in data.hero_order:
		if not String(lineup.get(hid, "")) in ASSIGNMENTS:
			return fail("%s needs Top / Mid / Bot / Jungle." % data.hero_name(hid))
	for hid in data.hero_order:
		var pidx := clampi(int(paths.get(hid, 0)), 0, 2)
		combat.deploy_hero(combat.hero_unit(team, hid), String(lineup[hid]), pidx)
	deployed[team] = true
	log_msg("%s confirmed lineup." % team_name(team))
	if deployed[0] and deployed[1]:
		phase = "battle"
		emit_ev("battle_start")
		log_msg("Battle start! Round 1.")
	return ok()


static func default_lineup() -> Dictionary:
	return {"knight": "top", "vesper": "mid", "archer": "bot", "lantern": "jungle"}


## Test / debug helper: deploy both teams with the default lineup.
func quick_deploy(lineup: Dictionary = {}) -> void:
	var l := lineup if not lineup.is_empty() else default_lineup()
	for t in 2:
		if not deployed[t]:
			submit({"type": "deploy", "team": t, "lineup": l, "paths": {}})


# ------------------------------------------------------------------ end of match

func end_match(w: int, reason: String) -> void:
	if phase == "over":
		return
	phase = "over"
	winner = w
	end_reason = reason
	telemetry.duration = game_time
	var who := "Draw" if w == 2 else "%s wins" % team_name(w)
	log_msg("MATCH OVER - %s (%s)." % [who, reason])
	emit_ev("match_over", {"winner": w, "reason": reason})


func check_deckout() -> void:
	if phase == "over":
		return
	var b: bool = players[0].decked_out
	var r: bool = players[1].decked_out
	if not b and not r:
		return
	if b and r:
		var hb := combat.structure_hp_total(0)
		var hr := combat.structure_hp_total(1)
		if absf(hb - hr) < 0.5:
			end_match(2, "deck_out_both")
		else:
			end_match(0 if hb > hr else 1, "deck_out_both_tiebreak")
	elif b:
		end_match(1, "deck_out")
	else:
		end_match(0, "deck_out")


# ------------------------------------------------------------------ utils

func emit_ev(type: String, d: Dictionary = {}) -> void:
	d["type"] = type
	d["time"] = game_time
	events.append(d)
	if events.size() > 400:
		events = events.slice(events.size() - 300)


func log_msg(text: String) -> void:
	log_lines.append("[%s] %s" % [fmt_time(game_time), text])
	if log_lines.size() > 80:
		log_lines = log_lines.slice(log_lines.size() - 60)


## Ground-truth note about hidden information (never part of RDView; UI shows it only after the match).
func reveal(text: String) -> void:
	reveal_log.append("[%s] %s" % [fmt_time(game_time), text])
	if reveal_log.size() > 120:
		reveal_log = reveal_log.slice(reveal_log.size() - 100)


static func fmt_time(t: float) -> String:
	var s := int(t)
	return "%02d:%02d" % [s / 60, s % 60]


static func team_name(t: int) -> String:
	return ["Blue", "Red", "Neutral"][clampi(t, 0, 2)]


func unit(uid: int) -> RDUnit:
	return unit_by_id.get(uid, null)


func state_hash() -> int:
	var parts: Array = [tick, snappedf(game_time, 0.001), round_num, phase]
	for u in units:
		parts.append([u.uid, u.alive, snappedf(u.hp, 0.01), snappedf(u.pos.x, 0.01), snappedf(u.pos.y, 0.01), u.level])
	for pl in players:
		var hand_ids: Array = []
		for c in pl.hand:
			hand_ids.append(c["id"])
		parts.append([hand_ids, pl.deck.size(), pl.progress, snappedf(pl.gold, 0.01), pl.backrow_count()])
	return str(parts).hash()


# ------------------------------------------------------------------ debug helpers (tests / debug panel)

func debug_give_card(team: int, card_id: String) -> int:
	var uid := cards.new_card_uid()
	players[team].hand.append({"uid": uid, "id": card_id})
	return uid


func debug_clear_hand(team: int) -> void:
	players[team].hand.clear()


func debug_set_trap(team: int, card_id: String, bridge: int, set_time: float, set_round: int) -> int:
	var pl: RDPlayer = players[team]
	var slot := pl.backrow.find(null)
	pl.backrow[slot] = {"uid": cards.new_card_uid(), "id": card_id, "bridge": bridge, "set_time": set_time,
		"set_round": set_round, "state": "set", "revealed": false}
	return slot


func debug_place_hero(team: int, hero_id: String, lane: String, p: float, hold: float = 9999.0) -> RDUnit:
	var u := combat.hero_unit(team, hero_id)
	u.alive = true
	u.mode = "lane"
	u.lane = lane
	u.assignment = lane
	u.p = p
	u.lat = 0.0
	u.pos = map.lane_pos(lane, team, p)
	u.hold_until = game_time + hold
	return u


func debug_kill_hero(team: int, hero_id: String) -> RDUnit:
	var u := combat.hero_unit(team, hero_id)
	combat.kill_unit(u, NEUTRAL, -1)
	return u


## Advance game time by `seconds` (steps real ticks; stops early if the match ends).
func debug_advance(seconds: float) -> void:
	var target := game_time + seconds
	var guard := 0
	while game_time < target - 0.0001 and phase == "battle" and guard < 200000:
		step()
		guard += 1
