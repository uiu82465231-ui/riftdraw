class_name TutorialDirector
extends BattleDirector
## Optional 5-step tutorial running on top of the real BattleScreen (target: under 3 minutes).
##   1 Deploy (PrematchScreen tutorial mode)   2 Set False Crossing on the highlighted crossing
##   3 Answer the enemy's Rift Burst with Brace  4 Play 2 -> Draw 1 (shown after the real draw)
##   5 How to win (two lines)
## It never changes rules: it only highlights, explains, and filters which UI commands it forwards.

signal retry_requested(stage: int)
signal skip_requested
signal play_match_requested
signal menu_requested
signal challenge_requested

var bs: BattleScreen
var sim: RDSim
var bot: TutorialScenario.Bot
var bridge: int = -1
var uids: Dictionary = {}
var knight_uid: int = -1
var step: String = ""
var fail_reason: String = ""

var _panel: PanelContainer
var _title: Label
var _body: Label
var _next_btn: Button
var _retry_btn: Button
var _skip_btn: Button
var _play_btn: Button
var _menu_btn: Button
var _challenge_btn: Button
var _chain_hp := 0.0
var _chain_shield := 0.0
var _braced_knight := false
var _brace_target := ""
var _passed_why := ""
var _deck_before := 0
var _bonus_before := -1
var _bonus_after := -1
var _hero_before := {}        # uid -> [hp, shield] at the moment the Chain opened (battlefield paused)
var _burst_hits: Array = []
var _brace_amount := 0.0
var _bonus_seen := false
var _result_text := ""


func setup(p_bs: BattleScreen, scenario: Dictionary, stage: int) -> void:
	bs = p_bs
	sim = scenario["sim"]
	bot = scenario["bot"]
	bridge = int(scenario["bridge"])
	uids = scenario["uids"]
	knight_uid = sim.combat.hero_unit(0, "knight").uid
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_panel()
	if stage >= TutorialScenario.STAGE_CHAIN:
		_go("chain_wait")
	else:
		_go("trap")


func _build_panel() -> void:
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", UIKit.box(Color(0.05, 0.06, 0.09, 0.95), Color(1.0, 0.85, 0.25), 12, 2))
	_panel.position = Vector2(560, 56)
	_panel.custom_minimum_size = Vector2(800, 0)
	add_child(_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	_panel.add_child(v)
	_title = UIKit.label("", 20, Color(1.0, 0.85, 0.3))
	v.add_child(_title)
	_body = UIKit.label("", 16, UIKit.TEXT)
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.custom_minimum_size = Vector2(780, 0)
	v.add_child(_body)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)
	_next_btn = UIKit.button("Next", _on_next, Vector2(150, 40))
	_retry_btn = UIKit.button("Retry", func(): retry_requested.emit(TutorialScenario.STAGE_CHAIN), Vector2(150, 40))
	_play_btn = UIKit.button("Play a real match", func(): play_match_requested.emit(), Vector2(220, 40))
	_menu_btn = UIKit.button("Back to menu", func(): menu_requested.emit(), Vector2(170, 40))
	_skip_btn = UIKit.button("Skip tutorial", func(): skip_requested.emit(), Vector2(150, 40))
	_challenge_btn = UIKit.button("Try the Challenge", func(): challenge_requested.emit(), Vector2(200, 40))
	for b in [_next_btn, _retry_btn, _play_btn, _challenge_btn, _menu_btn, _skip_btn]:
		b.add_theme_font_size_override("font_size", 16)
		row.add_child(b)


func _show(title: String, body: String, buttons: Array) -> void:
	_title.text = title
	_body.text = body
	_next_btn.visible = "next" in buttons
	_retry_btn.visible = "retry" in buttons
	_play_btn.visible = "play" in buttons
	_menu_btn.visible = "menu" in buttons
	_challenge_btn.visible = "challenge" in buttons
	_skip_btn.visible = "skip" in buttons


func _go(s: String) -> void:
	step = s
	glow_card_id = ""
	force_highlight = Vector2i(-1, -1)
	bs.map_view.tutorial_bridge = -1
	bs.map_view.tutorial_hero_uid = -1
	var bname: String = sim.map.bridges[bridge]["name"]
	match s:
		"trap":
			glow_card_id = "false_crossing"
			bs.map_view.tutorial_bridge = bridge
			_show("TUTORIAL 2/5 - SET A TRAP",
				"Click the glowing False Crossing card, then click the highlighted %s on the map. A Set trap goes face-down into a Backrow slot; the enemy only sees a numbered pin." % bname,
				["skip"])
		"trap_done":
			var slot := _my_trap_slot()
			force_highlight = Vector2i(0, slot)
			_show("TRAP SET - BACKROW %d = PIN %d" % [slot + 1, slot + 1],
				"Your False Crossing is in Backrow slot %d, and pin %d marks the %s - the number is the slot, not the bridge. LIVE (%.0fs after Set): it fires when an enemy hero steps on the crossing. COUNTER READY (next Round + %.0fs): it can also answer a Backrow Breaker. The slot and the pin show both clocks; hover either to see its partner." % [slot + 1, slot + 1, bname, float(sim.bal["trap_natural_trigger_delay"]), float(sim.bal["trap_arm_min_seconds"])],
				["next", "skip"])
		"chain_wait":
			bot.cue_cast = true
			_show("TUTORIAL 3/5 - THE CHAIN", "The enemy Vesper is about to cast something on your Knight...", ["skip"])
		"chain":
			glow_card_id = "brace"
			bs.map_view.tutorial_hero_uid = knight_uid
			_show("TUTORIAL 3/5 - RESPOND WITH BRACE",
				"Enemy Rift Burst targets your Knight. Click Brace, then click the Knight (on the map or his panel on the left). The LAST card added resolves FIRST, so your shield goes up before the blast. The battlefield is paused while you decide.",
				["skip"])
		"brace_ok":
			_show("BRACE WORKED", _result_text + "\n\nNext: what playing those cards did to your deck.", ["next", "skip"])
		"draw_wait":
			_show("TUTORIAL 4/5 - PLAY 2, DRAW 1", "Watching for your bonus draw...", ["skip"])
		"draw":
			var me: RDPlayer = sim.players[0]
			_show("TUTORIAL 4/5 - PLAY 2, DRAW 1",
				"You played 2 cards (False Crossing + Brace), so you drew 1 bonus card: Deck %d -> %d. Every 2 cards played = 1 extra draw, plus 1 draw for everyone every %ds. Your deck is also your clock (now %d)." % [_bonus_before, _bonus_after, int(sim.bal["round_seconds"]), me.deck.size()],
				["next", "skip"])
		"win":
			_show("TUTORIAL 5/5 - HOW TO WIN",
				"1) Destroy one enemy Outer Tower to expose their Inner Base, then break the Base.\n2) Or win when the enemy has to draw from an empty deck (Deck Out).",
				["play", "challenge", "menu"])
		"fail":
			_show("MISSED THE BRACE", fail_reason + "\nRetry the Chain lesson, or skip the tutorial.", ["retry", "skip"])


func _my_trap_slot() -> int:
	var pl: RDPlayer = sim.players[0]
	for i in pl.backrow.size():
		if pl.backrow[i] != null:
			return i
	return 0


func _on_next() -> void:
	match step:
		"trap_done":
			_go("chain_wait")
		"brace_ok":
			_go("draw" if _bonus_seen else "draw_wait")
		"draw":
			_go("win")


# ------------------------------------------------------------------ hooks called by BattleScreen

## "" = forward the command to the sim; otherwise the toast shown instead.
func filter_command(cmd: Dictionary) -> String:
	var t := String(cmd.get("type", ""))
	match step:
		"trap":
			if t == "play_card":
				if int(cmd.get("uid", -1)) != int(uids["false_crossing"]):
					return "Tutorial: play the glowing False Crossing first."
				if int(cmd.get("target", {}).get("bridge", -1)) != bridge:
					return "Tutorial: click the highlighted %s." % sim.map.bridges[bridge]["name"]
		"trap_done", "chain_wait", "draw_wait", "brace_ok", "draw", "win", "fail":
			if t == "play_card" or t == "relief_discard":
				return "Tutorial: use the panel at the top to continue."
		"chain":
			if t == "play_card" and int(cmd.get("uid", -1)) != int(uids["brace"]):
				return "Tutorial: answer with Brace."
	return ""


func filter_select(card_id: String) -> String:
	if step == "trap" and card_id != "false_crossing":
		return "Tutorial: select the glowing False Crossing."
	if step == "chain" and card_id != "brace":
		return "Tutorial: select the glowing Brace."
	if step in ["trap_done", "chain_wait", "brace_ok", "draw_wait", "draw", "win", "fail"]:
		return "Tutorial: use the panel at the top to continue."
	return ""


func on_event(e: Dictionary) -> void:
	match String(e["type"]):
		"trap_set":
			if step == "trap" and int(e["team"]) == 0:
				_go("trap_done")
		"chain_open":
			if step == "chain_wait" and sim.cards.chain_active() and int(sim.cards.chain[0]["owner"]) == 1:
				var k := sim.unit(knight_uid)
				_chain_hp = k.hp
				_chain_shield = k.shield_total()
				_hero_before = {}
				for uid in sim.combat.heroes[0]:
					var h: RDUnit = sim.unit_by_id[uid]
					_hero_before[uid] = [h.hp, h.shield_total()]
				_burst_hits = []
				_brace_amount = 0.0
				_bonus_before = -1
				_bonus_after = -1
				_braced_knight = false
				_brace_target = ""
				_passed_why = ""
				_deck_before = sim.players[0].deck.size()
				_bonus_seen = false
				_go("chain")
		"chain_pass":
			if step == "chain" and int(e["team"]) == 0:
				_passed_why = String(e["why"])
		"link_resolved":
			if step == "chain" and e["card"] == "brace" and int(e["owner"]) == 0:
				var hid := int(e["target"].get("hero", -1))
				_braced_knight = hid == knight_uid
				_brace_amount = float(e.get("amount", 0.0))
				var u := sim.unit(hid)
				_brace_target = sim.data.hero_name(u.def_id) if u else "?"
			if step == "chain" and e["card"] == "rift_burst" and int(e["owner"]) == 1:
				_burst_hits = (e.get("hits", []) as Array).duplicate()
		"chain_resolved":
			if step == "chain":
				_evaluate_chain()
		"draw":
			if int(e["team"]) == 0 and e["reason"] == "bonus" and not _bonus_seen:
				_bonus_seen = true
				_bonus_before = int(e.get("deck_before", -1))
				_bonus_after = int(e.get("deck_after", -1))
				if step == "draw_wait":
					_go("draw")


## Other heroes the same Rift Burst hit (from the resolved link), with their real HP loss.
func _others_hit_text() -> String:
	var parts: Array = []
	for uid in _burst_hits:
		if int(uid) == knight_uid or not _hero_before.has(int(uid)):
			continue
		var h := sim.unit(int(uid))
		var before: Array = _hero_before[int(uid)]
		var loss := maxf(0.0, float(before[0]) - h.hp)
		parts.append("%s (-%d HP)" % [sim.data.hero_name(h.def_id), int(loss)])
	if parts.is_empty():
		return ""
	return " The blast also hit %s - Brace shields only the one hero it targets." % ", ".join(parts)


func _evaluate_chain() -> void:
	var k := sim.unit(knight_uid)
	var hp_loss := maxf(0.0, _chain_hp - k.hp)
	var brace_amt := _brace_amount if _braced_knight else 0.0
	var absorbed := maxf(0.0, _chain_shield + brace_amt - k.shield_total())
	var dmg := absorbed + hp_loss
	var others := _others_hit_text()
	if _braced_knight:
		_result_text = "Brace gave your Knight a %d shield first; Rift Burst then hit him for %d. The shield absorbed %d, so the Knight lost %d HP (%d left).%s" % [int(brace_amt), int(dmg), int(absorbed), int(hp_loss), int(k.hp), others]
		_go("brace_ok")
		return
	match _passed_why:
		"pass":
			fail_reason = "You passed, so Rift Burst hit your unprotected Knight for %d HP.%s" % [int(hp_loss), others]
		"timeout":
			fail_reason = "Time ran out, so Rift Burst hit your unprotected Knight for %d HP.%s" % [int(hp_loss), others]
		_:
			fail_reason = "Brace went to %s instead of the Knight, so Rift Burst hit him for %d HP.%s" % [_brace_target, int(hp_loss), others]
	_go("fail")


func telemetry_extra() -> Dictionary:
	return {"mode": "tutorial", "tutorial_step": step}
