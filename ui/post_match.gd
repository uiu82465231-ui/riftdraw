class_name PostMatch
extends RefCounted
## Post-Match Reveal report (BBCode): win reason, match stats, what the Fair AI knew at key
## trap / chain decisions, and the now-revealed hidden cards.

const MAX_AI_LINES := 10
const MAX_TRUTH_LINES := 10


static func reason_text(sim: RDSim) -> String:
	var loser := 1 - sim.winner if sim.winner < 2 else -1
	var hb := int(round(sim.combat.structure_hp_total(0)))
	var hr := int(round(sim.combat.structure_hp_total(1)))
	match sim.end_reason:
		"base_destroyed":
			return "%s's Inner Base was destroyed" % RDSim.team_name(loser)
		"deck_out":
			return "%s had to draw from an empty deck (Deck Out)" % RDSim.team_name(loser)
		"deck_out_both":
			return "Both decks ran out on the same draw and Tower + Base HP was equal (%d each) - no winner" % hb
		"deck_out_both_tiebreak":
			return "Both decks ran out on the same draw - %s wins on Tower + Base HP (Blue %d vs Red %d)" % [RDSim.team_name(sim.winner), hb, hr]
		"time_cap":
			return "Time cap reached"
	return sim.end_reason


static func headline(sim: RDSim, me: int) -> String:
	return "DRAW" if sim.winner == 2 else ("VICTORY" if sim.winner == me else "DEFEAT")


static func headline_color(sim: RDSim, me: int) -> Color:
	return Color("#cfd3dc") if sim.winner == 2 else (Color("#ffcc4d") if sim.winner == me else Color("#ff7a6e"))


## One short line under the result: time, towers, structure HP and both decks.
static func summary_line(sim: RDSim) -> String:
	var s := sim.telemetry.summary(sim)
	return "%s   -   Towers destroyed  Blue %d / Red %d   -   Tower + Base HP  Blue %d / Red %d\nDecks  Blue %s (%d left)   /   Red %s (%d left)" % [
		RDSim.fmt_time(float(s["duration"])), int(s["towers_destroyed"][0]), int(s["towers_destroyed"][1]),
		int(round(sim.combat.structure_hp_total(0))), int(round(sim.combat.structure_hp_total(1))),
		sim.data.deck_name(String(sim.deck_ids[0])), sim.players[0].deck.size(),
		sim.data.deck_name(String(sim.deck_ids[1])), sim.players[1].deck.size()]


static func build(sim: RDSim, me: int) -> String:
	var s := sim.telemetry.summary(sim)
	var head := headline(sim, me)
	var col := "#" + headline_color(sim, me).to_html(false)
	var t: Array = []
	t.append("[font_size=30][color=%s]%s[/color][/font_size]   [font_size=18]%s[/font_size]" % [col, head, reason_text(sim)])
	t.append("")
	t.append("[color=#8fe3dc][b]MATCH STATS[/b][/color]")
	t.append("Duration %s   Rounds %d   Decks left  Blue %d / Red %d   Bonus draws %d / %d" % [
		RDSim.fmt_time(float(s["duration"])), int(s["rounds"]), sim.players[0].deck.size(), sim.players[1].deck.size(),
		sim.players[0].bonus_draws, sim.players[1].bonus_draws])
	t.append("Hero kills %d - %d   Towers destroyed %d - %d   First boss: %s   Boss kills %d - %d" % [
		s["hero_kills"][0], s["hero_kills"][1], s["towers_destroyed"][0], s["towers_destroyed"][1],
		"none" if int(s["first_boss_team"]) < 0 else RDSim.team_name(int(s["first_boss_team"])),
		s["boss_kills"][0], s["boss_kills"][1]])
	t.append("Tactical Slow %.1f%% of match   Chains %d   Response windows %d (timeouts %d)   Chain cap 1+%d" % [
		float(s["slow_pct"]), int(s["chains_opened"]), int(s["windows_opened"]), int(s["window_timeouts"]), sim.max_chain_responses])
	t.append("Traps set %d   triggered %d   destroyed before triggering %d (%.0f%%)" % [
		int(s["traps_set"]), int(s["traps_triggered"]), int(s["traps_destroyed_untriggered"]), float(s["trap_destroyed_pct"])])
	t.append("")
	var ai = sim.controllers[1 - me]
	t.append("[color=#ff9b8f][b]WHAT THE FAIR AI KNEW[/b][/color]  [color=#9aa0ab](public info only - hand counts, pins, revealed/discarded cards, deck-list odds)[/color]")
	if ai == null or ai.decision_log.is_empty():
		t.append("[color=#9aa0ab]No key trap / chain decisions recorded.[/color]")
	else:
		var key: Array = []
		for e in ai.decision_log:
			if e["kind"] != "Chain" or String(e["chose"]).begins_with("respond"):
				key.append(e)
		if key.size() < MAX_AI_LINES:
			key = ai.decision_log.duplicate()
		for e in key.slice(maxi(0, key.size() - MAX_AI_LINES)):
			t.append("[color=#9aa0ab][%s][/color] [b]%s[/b] - knew: %s\n      [color=#ffcc4d]-> %s[/color]" % [
				RDSim.fmt_time(float(e["time"])), e["kind"], e["knew"], e["chose"]])
	t.append("")
	t.append("[color=#8fe3dc][b]REVEALED AT MATCH END[/b][/color]")
	for team in 2:
		var pl: RDPlayer = sim.players[team]
		var hand: Array = []
		for c in pl.hand:
			hand.append(sim.data.card_name(c["id"]))
		var row: Array = []
		for slot in pl.backrow.size():
			var tr = pl.backrow[slot]
			if tr != null:
				row.append("%d:%s@%s" % [slot + 1, sim.data.card_name(tr["id"]), sim.map.bridges[int(tr["bridge"])]["name"]])
		t.append("%s hand: %s   |   Backrow: %s" % [RDSim.team_name(team), ", ".join(hand) if not hand.is_empty() else "-", ", ".join(row) if not row.is_empty() else "empty"])
	if not sim.reveal_log.is_empty():
		t.append("[color=#9aa0ab]Hidden-card history (last %d):[/color]" % MAX_TRUTH_LINES)
		for line in sim.reveal_log.slice(maxi(0, sim.reveal_log.size() - MAX_TRUTH_LINES)):
			t.append("  " + String(line))
	return "\n".join(t)
