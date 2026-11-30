class_name RDUnit
extends RefCounted
## Plain simulation state for every unit (hero, creep, tower, base, jungle monster, boss).

var uid: int = 0
var kind: String = ""          # hero, creep, tower, base, jungle, boss
var team: int = 0              # 0 blue, 1 red, 2 neutral
var def_id: String = ""
var alive: bool = true
var pos: Vector2 = Vector2.ZERO
var home: Vector2 = Vector2.ZERO

# combat stats
var hp: float = 1.0
var max_hp: float = 1.0
var atk: float = 0.0
var armor: float = 0.0
var pen: float = 0.0
var attack_range: float = 40.0
var attack_interval: float = 1.0
var attack_cd: float = 0.0
var speed: float = 60.0
var aggro: float = 150.0
var leash: float = 0.0
var radius: float = 0.0

# movement
var mode: String = "lane"      # lane, free, static, bench, dead
var lane: String = ""
var p: float = 0.0             # progress from own base along lane
var lat: float = 0.0           # lateral offset (visual spread)
var target_uid: int = -1
var last_attack_time: float = -10.0
var last_attack_pos: Vector2 = Vector2.ZERO

# rewards
var gold: float = 0.0
var exp_reward: float = 0.0

# statuses
var shields: Array = []        # [{amt, until}]
var dots: Array = []           # [{dps, until, team, uid}]
var stun_until: float = -1.0
var root_until: float = -1.0
var slow_until: float = -1.0
var slow_amt: float = 0.0
var anchored_until: float = -1.0
var marked_until: float = -1.0
var aspd_buff_until: float = -1.0
var aspd_buff_amt: float = 0.0
var pen_buff_amt: float = 0.0
var aggro_table: Dictionary = {}   # neutrals: attacker uid -> last hit time
var camp_id: String = ""

# hero-only
var level: int = 1
var exp: float = 0.0
var items: Array = []
var path_index: int = 0
var assignment: String = ""    # top, mid, bot, jungle, boss
var prev_assignment: String = ""
var skill_cd: Array = [0.0, 0.0]
var base_cdr: float = 0.0
var aspd_mult: float = 1.0
var power: float = 1.0
var retreating: bool = false
var hold_until: float = -1.0
var respawn_at: float = -1.0
var awaiting_respawn: bool = false
var awaiting_since: float = 0.0
var spawned_at_base: bool = false
var deaths: int = 0
var kills: int = 0
var last_cast: String = ""
var last_cast_time: float = -10.0


func is_structure() -> bool:
	return kind == "tower" or kind == "base"


func is_hero() -> bool:
	return kind == "hero"


func is_neutral() -> bool:
	return team == 2


func shield_total() -> float:
	var s := 0.0
	for sh in shields:
		s += float(sh["amt"])
	return s


func hp_frac() -> float:
	return hp / maxf(1.0, max_hp)
