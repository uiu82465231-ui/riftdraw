class_name RDPlayer
extends RefCounted
## Per-team card + economy state. Hidden info (deck order, hand contents, face-down trap ids)
## lives here; only RDView decides what the opponent may see.

var team: int = 0
var deck: Array = []           # card ids, draw from the back
var hand: Array = []           # [{uid, id}]
var discard: Array = []        # card ids (public)
var backrow: Array = []        # size = slots; null or {uid, id, bridge, set_time, set_round, state, revealed}
var progress: int = 0          # Play 2 -> Draw 1 counter
var relief_round: int = -1     # round in which Dead Hero Card Relief was used
var hero_cmd_ready: Dictionary = {}   # hero id -> game time when it may receive a new Hero Command
var gold: float = 0.0
var gold_earned: float = 0.0
var boss_buff_until: float = -1.0
var decked_out: bool = false
var cards_played: int = 0
var bonus_draws: int = 0


func _init(p_team: int = 0, slots: int = 5) -> void:
	team = p_team
	backrow.resize(slots)
	for i in slots:
		backrow[i] = null


func hand_index(uid: int) -> int:
	for i in hand.size():
		if int(hand[i]["uid"]) == uid:
			return i
	return -1


func backrow_count() -> int:
	var n := 0
	for b in backrow:
		if b != null:
			n += 1
	return n
