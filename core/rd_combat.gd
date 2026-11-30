class_name RDCombat
extends RefCounted
## Auto-combat: lane creeps, towers/bases, heroes (movement, auto-attacks, auto-cast skills,
## leveling, respawn), jungle camps, map boss, team gold + auto-buy items.

const NEUTRAL := 2

var sim
var map: RDMap
var data: RDData
var waves: Dictionary
var bal: Dictionary

var next_wave_time: float = 0.0
var wave_count: int = 0
var camps: Array = []          # [{id, side, pos, uids: [], respawn_at}]
var jungle_open: bool = false
var boss_uid: int = -1
var boss_next_spawn: float = 0.0
var towers: Dictionary = {}    # "team_lane" -> uid
var bases: Array = [-1, -1]
var heroes: Array = [[], []]   # hero uids per team in data.hero_order
var lane_buckets: Dictionary = {}
var free_units: Array = []
var frontline: Dictionary = {}  # "team_lane" -> max own creep progress (-1 = none)
var spawn_waves: bool = true
var spawn_jungle: bool = true
var spawn_boss: bool = true


func _init(p_sim) -> void:
	sim = p_sim
	map = sim.map
	data = sim.data
	waves = data.waves
	bal = data.balance
	next_wave_time = float(waves["first_wave_time"])
	boss_next_spawn = float(waves["boss"]["spawn_time"])
	spawn_waves = bool(sim.opts.get("spawn_waves", true))
	spawn_jungle = bool(sim.opts.get("spawn_jungle", true))
	spawn_boss = bool(sim.opts.get("spawn_boss", true))
	for c in map.camps:
		camps.append({"id": c["id"], "side": c["side"], "pos": c["pos"], "uids": [], "respawn_at": float(waves["jungle"]["open_time"])})
	for ln in map.lane_names:
		lane_buckets[ln] = []


func now() -> float:
	return sim.game_time


# ================================================================== setup

func new_unit(kind: String, team: int, def_id: String) -> RDUnit:
	var u := RDUnit.new()
	u.uid = sim.next_uid
	sim.next_uid += 1
	u.kind = kind
	u.team = team
	u.def_id = def_id
	sim.units.append(u)
	sim.unit_by_id[u.uid] = u
	return u


func _apply_stats(u: RDUnit, d: Dictionary, mult: float = 1.0) -> void:
	u.max_hp = float(d.get("hp", 100)) * mult
	u.hp = u.max_hp
	u.atk = float(d.get("atk", 10)) * mult
	u.armor = float(d.get("armor", 0))
	u.attack_range = float(d.get("range", 40))
	u.attack_interval = float(d.get("attack_interval", 1.0))
	u.speed = float(d.get("speed", 0))
	u.aggro = maxf(float(d.get("aggro", 0)), u.attack_range)
	u.leash = float(d.get("leash", 0))


func setup_structures() -> void:
	var tw: Dictionary = waves["structures"]["tower"]
	for team in 2:
		for ln in map.lane_names:
			var u := new_unit("tower", team, "tower")
			u.mode = "static"
			u.lane = ln
			u.p = map.tower_p(ln)
			u.pos = map.lane_pos(ln, team, u.p)
			_apply_stats(u, tw)
			u.radius = 22.0
			u.gold = float(tw["gold"])
			u.exp_reward = float(tw["exp"])
			towers["%d_%s" % [team, ln]] = u.uid
		var b := new_unit("base", team, "base")
		b.mode = "static"
		b.pos = map.base_pos[team]
		_apply_stats(b, waves["structures"]["base"])
		b.radius = 30.0
		bases[team] = b.uid


func setup_heroes() -> void:
	var lats := [-9.0, -3.0, 3.0, 9.0]
	for team in 2:
		var i := 0
		for hid in data.hero_order:
			var u := new_unit("hero", team, hid)
			u.mode = "bench"
			u.alive = false
			u.level = 1
			u.radius = 8.0
			u.lat = lats[i % 4]
			recalc_hero(u)
			u.hp = u.max_hp
			u.pos = map.base_pos[team]
			heroes[team].append(u.uid)
			i += 1


func deploy_hero(u: RDUnit, assignment: String, path_index: int) -> void:
	u.path_index = path_index
	u.alive = true
	u.hp = u.max_hp
	u.assignment = assignment
	if assignment in sim.LANES:
		_place_in_lane(u, assignment, map.tower_p(assignment) - 40.0)
	else:
		u.mode = "free"
		u.pos = map.base_pos[u.team]


func _place_in_lane(u: RDUnit, lane: String, p: float) -> void:
	u.mode = "lane"
	u.lane = lane
	u.p = p
	u.pos = map.lane_pos(lane, u.team, p, u.lat)


# ================================================================== queries

func hero_unit(team: int, hero_id: String) -> RDUnit:
	for uid in heroes[team]:
		var u: RDUnit = sim.unit_by_id[uid]
		if u.def_id == hero_id:
			return u
	return null


func hero_alive(team: int, hero_id: String) -> bool:
	var u := hero_unit(team, hero_id)
	return u != null and u.alive


func tower(team: int, lane: String) -> RDUnit:
	return sim.unit_by_id.get(towers.get("%d_%s" % [team, lane], -1), null)


func base(team: int) -> RDUnit:
	return sim.unit_by_id.get(bases[team], null)


func boss() -> RDUnit:
	return sim.unit_by_id.get(boss_uid, null)


func base_vulnerable(team: int) -> bool:
	for ln in map.lane_names:
		var t := tower(team, ln)
		if t != null and not t.alive:
			return true
	return false


func structure_hp_total(team: int) -> float:
	var s := 0.0
	for ln in map.lane_names:
		var t := tower(team, ln)
		if t and t.alive:
			s += t.hp
	var b := base(team)
	if b and b.alive:
		s += b.hp
	return s


func has_boss_buff(team: int) -> bool:
	return team < 2 and sim.players[team].boss_buff_until > now()


func available_skills(u: RDUnit) -> Array:
	var out: Array = []
	var skills: Array = data.heroes[u.def_id]["skills"]
	for i in skills.size():
		if u.level >= int(skills[i]["unlock_level"]):
			out.append(i)
	return out


func cdr_of(u: RDUnit) -> float:
	var c := u.base_cdr
	if has_boss_buff(u.team):
		c += float(waves["boss"]["buff"]["cdr"])
	return minf(c, float(bal.get("cdr_cap", 0.45)))


func lane_reward(creep_type: String) -> Dictionary:
	var c: Dictionary = waves["creeps"][creep_type]
	return {"gold": float(c["gold"]), "exp": float(c["exp"])}


func jungle_reward() -> Dictionary:
	var j: Dictionary = waves["jungle"]
	var b := lane_reward(String(j["reward_base"]))
	return {"gold": b["gold"] * float(j["gold_mult"]), "exp": b["exp"] * float(j["exp_mult"])}


# ================================================================== hero stats / progression

func recalc_hero(u: RDUnit) -> void:
	var d: Dictionary = data.heroes[u.def_id]
	var b: Dictionary = d["base"]
	var g: Dictionary = d["growth"]
	var lv := float(u.level - 1)
	var add := {"hp": 0.0, "atk": 0.0, "armor": 0.0, "aspd": 0.0, "cdr": 0.0, "power": 0.0, "pen": 0.0}
	for it in u.items:
		var st: Dictionary = data.items[it]["stats"]
		for k in st:
			add[k] = float(add.get(k, 0.0)) + float(st[k])
	var old_max := u.max_hp
	u.max_hp = float(b["hp"]) + float(g["hp"]) * lv + add["hp"]
	if u.alive and old_max > 1.0 and u.max_hp > old_max:
		u.hp += u.max_hp - old_max
	u.hp = minf(u.hp, u.max_hp)
	u.atk = float(b["atk"]) + float(g["atk"]) * lv + add["atk"]
	u.armor = float(b["armor"]) + float(g["armor"]) * lv + add["armor"]
	u.base_cdr = float(g.get("cdr", 0.0)) * lv + add["cdr"]
	u.aspd_mult = 1.0 + add["aspd"]
	u.power = 1.0 + add["power"]
	u.pen = add["pen"]
	u.attack_range = float(b["range"])
	u.attack_interval = float(b["attack_interval"])
	u.speed = float(b["speed"])
	u.aggro = float(b.get("aggro", 170))


func set_level(u: RDUnit, lv: int) -> void:
	u.level = clampi(lv, 1, data.max_level())
	u.exp = 0.0
	recalc_hero(u)


func gain_exp(u: RDUnit, amount: float) -> void:
	var mx := data.max_level()
	if u.level >= mx:
		return
	u.exp += amount
	while u.level < mx and u.exp >= data.exp_needed(u.level):
		u.exp -= data.exp_needed(u.level)
		u.level += 1
		recalc_hero(u)
		sim.emit_ev("level_up", {"uid": u.uid, "level": u.level})
		if u.level == 6:
			sim.log_msg("%s %s reached Lv.6 - Skill 2 unlocked!" % [sim.team_name(u.team), data.hero_name(u.def_id)])
	if u.level >= mx:
		u.exp = 0.0


# ================================================================== main update

func update(dt: float) -> void:
	_spawn_logic()
	_passive_gold(dt)
	_heroes_meta(dt)
	_rebuild_buckets()
	for u in sim.units:
		if u.alive and u.mode != "bench":
			_update_status(u, dt)
	# Alternate iteration order every tick so neither team systematically acts first.
	var n: int = sim.units.size()
	var forward: bool = sim.tick % 2 == 0
	for k in n:
		if sim.phase != "battle":
			return
		var u: RDUnit = sim.units[k if forward else n - 1 - k]
		if not u.alive or u.mode == "bench":
			continue
		match u.kind:
			"tower", "base":
				_act_structure(u)
			"jungle", "boss":
				_act_neutral(u, dt)
			"creep":
				_act_creep(u, dt)
			"hero":
				_act_hero(u, dt)
	_cleanup_dead()
	_auto_buy()


func _spawn_logic() -> void:
	var t := now()
	if spawn_waves and t >= next_wave_time:
		next_wave_time += float(waves["wave_interval"])
		_spawn_wave()
		wave_count += 1
	if spawn_jungle:
		if not jungle_open and t >= float(waves["jungle"]["open_time"]):
			jungle_open = true
			sim.log_msg("Jungle camps are open (2x Gold / 1.5x EXP).")
		if jungle_open:
			for c in camps:
				if c["uids"].is_empty() and t >= float(c["respawn_at"]):
					_spawn_camp(c)
	if spawn_boss and boss_uid == -1 and t >= boss_next_spawn:
		spawn_boss_unit()


func _spawn_wave() -> void:
	var mult := 1.0 + float(waves["scaling_per_wave"]) * wave_count
	for team in 2:
		for ln in map.lane_names:
			var i := 0
			for entry in waves["wave"]:
				for k in int(entry["count"]):
					var ct := String(entry["type"])
					var cd: Dictionary = waves["creeps"][ct]
					var u := new_unit("creep", team, ct)
					_apply_stats(u, cd, mult)
					u.armor = float(cd.get("armor", 0))
					u.gold = float(cd["gold"])
					u.exp_reward = float(cd["exp"])
					u.radius = 4.0
					u.lat = -16.0 + 8.0 * float(i % 5)
					_place_in_lane(u, ln, -26.0 * float(i / 3))
					u.attack_cd = 0.3
					i += 1


func _spawn_camp(c: Dictionary) -> void:
	var md: Dictionary = waves["jungle"]["monster"]
	var rw := jungle_reward()
	var n := int(waves["jungle"]["monsters_per_camp"])
	for i in n:
		var u := new_unit("jungle", NEUTRAL, "monster")
		_apply_stats(u, md)
		u.mode = "free"
		u.radius = 8.0
		u.home = (c["pos"] as Vector2) + Vector2(-14.0 + 28.0 * i, 0.0)
		u.pos = u.home
		u.gold = rw["gold"]
		u.exp_reward = rw["exp"]
		u.camp_id = c["id"]
		c["uids"].append(u.uid)


func spawn_camp_now(camp_index: int) -> void:
	jungle_open = true
	_spawn_camp(camps[camp_index])


func spawn_boss_unit() -> RDUnit:
	var bd: Dictionary = waves["boss"]
	var u := new_unit("boss", NEUTRAL, "boss")
	_apply_stats(u, bd)
	u.mode = "free"
	u.radius = 24.0
	u.home = map.boss_pos
	u.pos = u.home
	u.gold = float(bd["gold"])
	u.exp_reward = float(bd["exp"])
	boss_uid = u.uid
	sim.log_msg("The Rift Warden (Map Boss) has spawned at the North Ford!")
	sim.emit_ev("boss_spawn", {"uid": u.uid})
	return u


func _passive_gold(dt: float) -> void:
	var g := float(waves["passive_gold_per_sec"]) * dt
	for t in 2:
		give_gold(t, g)


func give_gold(team: int, amount: float) -> void:
	if team < 0 or team > 1:
		return
	var pl: RDPlayer = sim.players[team]
	pl.gold += amount
	pl.gold_earned += amount


func _share_exp(team: int, pos: Vector2, amount: float) -> void:
	if team < 0 or team > 1:
		return
	var r := float(waves["exp_share_radius"])
	var got: Array = []
	for uid in heroes[team]:
		var h: RDUnit = sim.unit_by_id[uid]
		if h.alive and h.pos.distance_to(pos) <= r:
			got.append(h)
	for h in got:
		gain_exp(h, amount / float(got.size()))


func _rebuild_buckets() -> void:
	free_units.clear()
	for ln in map.lane_names:
		lane_buckets[ln].clear()
		frontline["0_" + ln] = -1.0
		frontline["1_" + ln] = -1.0
	for u in sim.units:
		if not u.alive or u.mode == "bench":
			continue
		if u.kind == "base":
			for ln in map.lane_names:
				lane_buckets[ln].append(u)
		elif u.mode == "lane" or u.kind == "tower":
			lane_buckets[u.lane].append(u)
			if u.kind == "creep":
				var key := "%d_%s" % [u.team, u.lane]
				frontline[key] = maxf(float(frontline[key]), u.p)
		else:
			free_units.append(u)


# ================================================================== statuses / damage

func _update_status(u: RDUnit, dt: float) -> void:
	var t := now()
	u.attack_cd = maxf(0.0, u.attack_cd - dt)
	if not u.dots.is_empty():
		for i in range(u.dots.size() - 1, -1, -1):
			var d: Dictionary = u.dots[i]
			if t > float(d["until"]):
				u.dots.remove_at(i)
			else:
				apply_damage(u, float(d["dps"]) * dt, int(d["team"]), int(d["uid"]), 0.0, false)
				if not u.alive:
					return
	if not u.shields.is_empty():
		for i in range(u.shields.size() - 1, -1, -1):
			if t > float(u.shields[i]["until"]) or float(u.shields[i]["amt"]) <= 0.0:
				u.shields.remove_at(i)
	if u.kind == "hero" and u.pos.distance_to(map.base_pos[u.team]) <= float(bal["base_regen_radius"]):
		u.hp = minf(u.max_hp, u.hp + u.max_hp * float(bal["base_regen_pct"]) * dt)


func add_shield(u: RDUnit, amount: float, duration: float) -> void:
	u.shields.append({"amt": amount, "until": now() + duration})


func _outgoing_mult(src: RDUnit, src_team: int, target: RDUnit) -> float:
	if src_team > 1 or not has_boss_buff(src_team):
		return 1.0
	var bf: Dictionary = waves["boss"]["buff"]
	if src != null and src.kind == "hero":
		return float(bf["attack_damage_mult"])
	if target.is_structure():
		return float(bf["tower_damage_mult"])
	return 1.0


## The damage apply_damage() would deal right now (before shields), without changing anything.
## UI previews call this so the number shown is the number the sim will apply.
func damage_preview(target: RDUnit, raw: float, src_team: int, src_uid: int, pen: float, true_damage: bool) -> float:
	if not target.alive or raw <= 0.0:
		return 0.0
	if target.kind == "base" and not base_vulnerable(target.team):
		return 0.0
	var src: RDUnit = sim.unit_by_id.get(src_uid, null)
	var dmg := raw * _outgoing_mult(src, src_team, target)
	if not true_damage:
		var arm := maxf(0.0, target.armor - pen)
		dmg *= float(bal["armor_k"]) / (float(bal["armor_k"]) + arm)
	return dmg


## Generic damage entry point. Returns damage dealt to HP + shields.
func apply_damage(target: RDUnit, raw: float, src_team: int, src_uid: int, pen: float, true_damage: bool) -> float:
	var dmg := damage_preview(target, raw, src_team, src_uid, pen, true_damage)
	if dmg <= 0.0:
		return 0.0
	var total := dmg
	for sh in target.shields:
		if dmg <= 0.0:
			break
		var a := minf(float(sh["amt"]), dmg)
		sh["amt"] = float(sh["amt"]) - a
		dmg -= a
	target.hp -= dmg
	if target.team == NEUTRAL and src_uid >= 0:
		target.aggro_table[src_uid] = now()
	if target.hp <= 0.0:
		kill_unit(target, src_team, src_uid)
	return total


func damage_area(center: Vector2, radius: float, amount: float, team: int, src_uid: int) -> Array:
	var hits: Array = []
	for u in sim.units:
		if not u.alive or u.mode == "bench" or u.team == team or u.team == NEUTRAL or u.is_structure():
			continue
		if u.pos.distance_to(center) <= radius + u.radius:
			hits.append(u.uid)
	for uid in hits:
		var u: RDUnit = sim.unit_by_id.get(uid, null)
		if u:
			apply_damage(u, amount, team, src_uid, 0.0, false)
	return hits


func teleport_back(u: RDUnit, dist: float) -> void:
	if u.mode == "lane":
		u.p = maxf(0.0, u.p - dist)
		u.pos = map.lane_pos(u.lane, u.team, u.p, u.lat)
	else:
		var b: Vector2 = map.base_pos[u.team]
		u.pos = u.pos.move_toward(b, dist)
	u.slow_until = -1.0
	u.target_uid = -1


func kill_unit(v: RDUnit, src_team: int, src_uid: int) -> void:
	if not v.alive:
		return
	v.alive = false
	v.hp = 0.0
	var t := now()
	match v.kind:
		"creep":
			give_gold(src_team, v.gold)
			_share_exp(src_team, v.pos, v.exp_reward)
		"jungle":
			give_gold(src_team, v.gold)
			_share_exp(src_team, v.pos, v.exp_reward)
		"boss":
			var bf: Dictionary = waves["boss"]["buff"]
			if src_team < 2:
				sim.players[src_team].boss_buff_until = t + float(bf["duration"])
				sim.telemetry.boss_kills[src_team] += 1
				if sim.telemetry.first_boss_team == -1:
					sim.telemetry.first_boss_team = src_team
			give_gold(src_team, v.gold)
			_share_exp(src_team, v.pos, v.exp_reward)
			boss_next_spawn = t + float(waves["boss"]["respawn"])
			for team in 2:
				for uid in heroes[team]:
					var h: RDUnit = sim.unit_by_id[uid]
					if h.assignment == "boss":
						h.assignment = h.prev_assignment if h.prev_assignment != "" else "mid"
			sim.log_msg("%s slew the Rift Warden! %ds Boss Buff (+%d%% dmg, +%d%% CDR)." % [sim.team_name(src_team),
				int(bf["duration"]), int(round((float(bf["attack_damage_mult"]) - 1.0) * 100.0)), int(round(float(bf["cdr"]) * 100.0))])
			sim.emit_ev("boss_killed", {"team": src_team})
		"hero":
			_on_hero_killed(v, src_team, src_uid)
		"tower":
			give_gold(src_team, v.gold)
			_share_exp(src_team, v.pos, v.exp_reward)
			if src_team < 2:
				sim.telemetry.towers_destroyed[src_team] += 1
			sim.log_msg("%s %s Outer Tower destroyed - Inner Base is now vulnerable!" % [sim.team_name(v.team), v.lane.capitalize()])
			sim.emit_ev("tower_destroyed", {"uid": v.uid, "team": v.team, "lane": v.lane})
		"base":
			sim.emit_ev("base_destroyed", {"team": v.team})
			sim.end_match(1 - v.team, "base_destroyed")


func _on_hero_killed(v: RDUnit, src_team: int, src_uid: int) -> void:
	var t := now()
	v.mode = "dead"
	v.deaths += 1
	v.respawn_at = t + float(bal["respawn_base"]) + float(bal["respawn_per_level"]) * v.level
	v.awaiting_respawn = false
	v.retreating = false
	v.shields.clear()
	v.dots.clear()
	v.target_uid = -1
	v.hold_until = -1.0
	v.stun_until = -1.0
	v.root_until = -1.0
	v.anchored_until = -1.0
	v.slow_until = -1.0
	if v.assignment == "boss":
		v.assignment = v.prev_assignment if v.prev_assignment != "" else "mid"
	var hk: Dictionary = waves["hero_kill"]
	var bounty := 0.0
	if src_team < 2:
		var killer: RDPlayer = sim.players[src_team]
		var victim: RDPlayer = sim.players[v.team]
		var gap := victim.gold_earned - killer.gold_earned
		if gap >= float(hk["comeback_min_gap"]):
			bounty = minf(float(hk["comeback_cap"]), gap * float(hk["comeback_ratio"]))
		give_gold(src_team, float(hk["gold"]) + bounty)
		_share_exp(src_team, v.pos, float(hk["exp_base"]) + float(hk["exp_per_level"]) * v.level)
		sim.telemetry.hero_kills[src_team] += 1
		var src: RDUnit = sim.unit_by_id.get(src_uid, null)
		if src and src.kind == "hero":
			src.kills += 1
	var msg := "%s %s was slain." % [sim.team_name(v.team), data.hero_name(v.def_id)]
	if bounty > 0.0:
		msg += " Comeback bounty +%d gold!" % int(bounty)
	sim.log_msg(msg)
	sim.emit_ev("hero_killed", {"uid": v.uid, "team": v.team, "bounty": bounty})


func _cleanup_dead() -> void:
	var keep: Array = []
	var removed := false
	for u in sim.units:
		if not u.alive and (u.kind == "creep" or u.kind == "jungle" or u.kind == "boss"):
			sim.unit_by_id.erase(u.uid)
			removed = true
			if u.kind == "boss":
				boss_uid = -1
			elif u.kind == "jungle":
				for c in camps:
					if c["id"] == u.camp_id:
						c["uids"].erase(u.uid)
						if c["uids"].is_empty():
							c["respawn_at"] = now() + float(waves["jungle"]["respawn"])
		else:
			keep.append(u)
	if removed:
		sim.units = keep


# ================================================================== targeting

func _hostile(u: RDUnit, v: RDUnit) -> bool:
	if not v.alive or v.uid == u.uid or v.mode == "bench" or v.mode == "dead":
		return false
	if u.team == NEUTRAL:
		return u.aggro_table.has(v.uid)
	if v.team == NEUTRAL:
		if u.kind != "hero":
			return false
		return u.assignment == "jungle" or u.assignment == "boss" or v.aggro_table.has(u.uid)
	if v.team == u.team:
		return false
	if v.kind == "base" and not base_vulnerable(v.team):
		return false
	return true


func _in_range(u: RDUnit, v: RDUnit) -> bool:
	return u.pos.distance_to(v.pos) <= u.attack_range + v.radius + 2.0


func _hero_may_hit_structure(u: RDUnit, s: RDUnit) -> bool:
	if s.hp < s.max_hp * 0.12:
		return true
	for c in lane_buckets.get(s.lane, []) if s.kind == "tower" else free_units:
		if c.kind == "creep" and c.team == u.team and c.alive and c.pos.distance_to(s.pos) <= s.attack_range + 10.0:
			return true
	if s.kind == "base":
		for ln in map.lane_names:
			for c in lane_buckets[ln]:
				if c.kind == "creep" and c.team == u.team and c.pos.distance_to(s.pos) <= s.attack_range + 10.0:
					return true
	return false


func _scan(u: RDUnit, arr: Array, reach: float, best: Array) -> void:
	for v in arr:
		if not _hostile(u, v):
			continue
		var d := u.pos.distance_to(v.pos)
		if d > reach + v.radius:
			continue
		var score := d
		match u.kind:
			"tower", "base":
				score += 0.0 if v.kind == "creep" else 1000.0
			"creep":
				if v.kind == "hero":
					score += 60.0
				elif v.is_structure():
					score += 30.0
			"hero":
				if v.kind == "hero" and d <= u.attack_range + 20.0:
					score -= 400.0
				if v.is_structure():
					if not _hero_may_hit_structure(u, v):
						continue
					score += 40.0
				if v.team == NEUTRAL:
					if u.assignment == "boss" and v.kind == "boss":
						score -= 300.0
					elif u.assignment == "jungle" and v.kind == "jungle":
						score -= 100.0
		if score < float(best[1]):
			best[0] = v
			best[1] = score


func _select_target(u: RDUnit) -> RDUnit:
	var best: Array = [null, INF]
	var reach := u.attack_range if u.is_structure() else maxf(u.aggro, u.attack_range)
	if u.kind == "base" or u.mode == "free" or u.team == NEUTRAL:
		_scan(u, sim.units, reach, best)
	else:
		_scan(u, lane_buckets[u.lane], reach, best)
		_scan(u, free_units, reach, best)
	return best[0]


func _get_target(u: RDUnit) -> RDUnit:
	var cur: RDUnit = sim.unit_by_id.get(u.target_uid, null)
	var reach := u.attack_range if u.is_structure() else maxf(u.aggro, u.attack_range)
	var valid := cur != null and _hostile(u, cur) and u.pos.distance_to(cur.pos) <= reach * 1.25 + cur.radius
	if valid and (sim.tick + u.uid) % 4 != 0:
		return cur
	var nt := _select_target(u)
	u.target_uid = nt.uid if nt != null else -1
	return nt


func _can_act(u: RDUnit) -> bool:
	return u.stun_until <= now()


func _can_move(u: RDUnit) -> bool:
	var t := now()
	return u.stun_until <= t and u.root_until <= t


func _eff_speed(u: RDUnit) -> float:
	var s := u.speed
	if u.slow_until > now():
		s *= (1.0 - u.slow_amt)
	return s


func _try_attack(u: RDUnit, v: RDUnit) -> void:
	if not _can_act(u) or u.attack_cd > 0.0:
		return
	var aspd := u.aspd_mult
	var pen := u.pen
	if u.aspd_buff_until > now():
		aspd += u.aspd_buff_amt
		pen += u.pen_buff_amt
	u.attack_cd = u.attack_interval / maxf(0.2, aspd)
	u.last_attack_time = now()
	u.last_attack_pos = v.pos
	apply_damage(v, u.atk, u.team, u.uid, pen, false)


# ================================================================== movement

func _move_lane(u: RDUnit, goal_p: float, dt: float) -> void:
	var step := _eff_speed(u) * dt
	var L := map.length(u.lane)
	goal_p = clampf(goal_p, -60.0, L)
	if absf(goal_p - u.p) <= step:
		u.p = goal_p
	else:
		u.p += step * signf(goal_p - u.p)
	u.pos = map.lane_pos(u.lane, u.team, u.p, u.lat)


func _move_free(u: RDUnit, dest: Vector2, dt: float) -> void:
	var wp := map.next_waypoint(u.pos, dest)
	u.pos = u.pos.move_toward(wp, _eff_speed(u) * dt)


func _is_behind(u: RDUnit, v: RDUnit) -> bool:
	var ahead := map.lane_pos(u.lane, u.team, u.p + 8.0, u.lat)
	return ahead.distance_to(v.pos) > u.pos.distance_to(v.pos)


# ================================================================== actors

func _act_structure(u: RDUnit) -> void:
	var v := _get_target(u)
	if v != null and _in_range(u, v):
		_try_attack(u, v)


func _act_creep(u: RDUnit, dt: float) -> void:
	var v := _get_target(u)
	if v != null and _in_range(u, v):
		_try_attack(u, v)
		return
	if not _can_move(u):
		return
	var goal := map.length(u.lane)
	if v != null and _is_behind(u, v):
		goal = u.p - 20.0
	_move_lane(u, goal, dt)


func _act_neutral(u: RDUnit, dt: float) -> void:
	var t := now()
	var best: RDUnit = null
	var best_d := INF
	for uid in u.aggro_table.keys():
		var a: RDUnit = sim.unit_by_id.get(uid, null)
		if a == null or not a.alive or a.mode == "dead" or t - float(u.aggro_table[uid]) > 6.0 or a.pos.distance_to(u.home) > u.leash:
			u.aggro_table.erase(uid)
			continue
		var d := a.pos.distance_to(u.pos)
		if d < best_d:
			best_d = d
			best = a
	if best != null:
		if _in_range(u, best):
			_try_attack(u, best)
		elif _can_move(u):
			u.pos = u.pos.move_toward(best.pos, _eff_speed(u) * dt)
		return
	if u.pos.distance_to(u.home) > 2.0:
		u.pos = u.pos.move_toward(u.home, maxf(60.0, u.speed) * dt)
	else:
		u.hp = minf(u.max_hp, u.hp + u.max_hp * 0.2 * dt)


func _hero_limit(u: RDUnit) -> float:
	var f := float(frontline.get("%d_%s" % [u.team, u.lane], -1.0))
	if f >= 0.0:
		return f + 25.0
	var tw := tower(u.team, u.lane)
	if tw != null and tw.alive:
		return map.tower_p(u.lane) - 20.0
	return 120.0


func _act_hero(u: RDUnit, dt: float) -> void:
	var t := now()
	var v := _get_target(u)
	var can_move := _can_move(u)
	if u.retreating:
		if can_move:
			_hero_go_base(u, dt)
		elif v != null and _in_range(u, v):
			_try_attack(u, v)
		return
	if v != null and _in_range(u, v):
		_try_attack(u, v)
		return
	if not can_move or t < u.hold_until:
		return
	match u.assignment:
		"top", "mid", "bot":
			_hero_lane(u, v, dt)
		"jungle":
			_hero_jungle(u, v, dt)
		"boss":
			_hero_boss(u, v, dt)


func _hero_go_base(u: RDUnit, dt: float) -> void:
	if u.mode == "lane":
		_move_lane(u, 0.0, dt)
	else:
		_move_free(u, map.base_pos[u.team], dt)


func _hero_lane(u: RDUnit, v: RDUnit, dt: float) -> void:
	var asg := u.assignment
	if u.mode != "lane" or u.lane != asg:
		u.mode = "free"
		var entry_p := clampf(map.progress_of(asg, u.team, u.pos), 0.0, map.length(asg) * 0.5)
		var entry := map.lane_pos(asg, u.team, entry_p, u.lat)
		if u.pos.distance_to(entry) <= 14.0:
			_place_in_lane(u, asg, entry_p)
		else:
			_move_free(u, entry, dt)
		return
	var goal := _hero_limit(u)
	if v != null and _is_behind(u, v):
		goal = maxf(0.0, u.p - 40.0)
	_move_lane(u, goal, dt)


func _pick_camp(u: RDUnit) -> Dictionary:
	var own: Array = []
	var other: Array = []
	for c in camps:
		if int(c["side"]) == u.team:
			own.append(c)
		else:
			other.append(c)
	if not jungle_open:
		return own[0]
	for group in [own, other]:
		var best := {}
		var best_d := INF
		for c in group:
			if c["uids"].is_empty():
				continue
			var d := u.pos.distance_to(c["pos"])
			if d < best_d:
				best_d = d
				best = c
		if not best.is_empty():
			return best
	return {}


func _hero_jungle(u: RDUnit, v: RDUnit, dt: float) -> void:
	u.mode = "free"
	if v != null:
		_move_free(u, v.pos, dt)
		return
	var c := _pick_camp(u)
	if c.is_empty():
		var own_pos: Vector2 = camps[0]["pos"] if u.team == 0 else camps[2]["pos"]
		_move_free(u, own_pos, dt)
		return
	var dest: Vector2 = c["pos"]
	for uid in c["uids"]:
		var m: RDUnit = sim.unit_by_id.get(uid, null)
		if m and m.alive:
			dest = m.pos
			break
	_move_free(u, dest, dt)


func _hero_boss(u: RDUnit, v: RDUnit, dt: float) -> void:
	var b := boss()
	if b == null or not b.alive:
		u.assignment = u.prev_assignment if u.prev_assignment != "" else "mid"
		return
	u.mode = "free"
	if v != null and v.kind == "hero":
		_move_free(u, v.pos, dt)
	else:
		_move_free(u, b.pos, dt)


# ================================================================== hero meta (respawn, retreat, skills)

func _heroes_meta(dt: float) -> void:
	var t := now()
	for team in 2:
		for uid in heroes[team]:
			var u: RDUnit = sim.unit_by_id[uid]
			if u.mode == "bench":
				continue
			if not u.alive:
				if not u.awaiting_respawn and t >= u.respawn_at:
					u.awaiting_respawn = true
					u.awaiting_since = t
					sim.emit_ev("respawn_ready", {"uid": u.uid, "team": team})
				if u.awaiting_respawn and t - u.awaiting_since >= float(bal["respawn_auto_pick_seconds"]):
					var lane := u.assignment if u.assignment in sim.LANES else "mid"
					respawn_hero(u, lane)
				continue
			var frac := u.hp_frac()
			var at_base := u.pos.distance_to(map.base_pos[team]) <= float(bal["base_regen_radius"]) * 0.6
			if not u.retreating and frac < float(bal["hero_retreat_hp"]) and not at_base:
				u.retreating = true
			if u.retreating and frac >= float(bal["hero_return_hp"]):
				u.retreating = false
			for i in u.skill_cd.size():
				u.skill_cd[i] = maxf(0.0, float(u.skill_cd[i]) - dt)
			if _can_act(u):
				_hero_skills(u)


func respawn_hero(u: RDUnit, lane: String) -> void:
	var tw := tower(u.team, lane)
	u.alive = true
	u.hp = u.max_hp
	u.awaiting_respawn = false
	u.retreating = false
	u.assignment = lane
	u.attack_cd = 0.0
	if tw != null and tw.alive:
		u.spawned_at_base = false
		_place_in_lane(u, lane, map.tower_p(lane) - 40.0)
	else:
		u.spawned_at_base = true
		_place_in_lane(u, lane, 0.0)
	sim.emit_ev("respawned", {"uid": u.uid, "lane": lane, "at_base": u.spawned_at_base})


func _enemies_near(u: RDUnit, pos: Vector2, radius: float, include_neutral: bool) -> Array:
	var out: Array = []
	for v in sim.units:
		if not v.alive or v.mode == "bench" or v.mode == "dead" or v.team == u.team or v.is_structure():
			continue
		if v.team == NEUTRAL and not (include_neutral and _hostile(u, v)):
			continue
		if v.pos.distance_to(pos) <= radius + v.radius:
			out.append(v)
	return out


func _allies_near(u: RDUnit, radius: float) -> Array:
	var out: Array = []
	for uid in heroes[u.team]:
		var h: RDUnit = sim.unit_by_id[uid]
		if h.alive and h.pos.distance_to(u.pos) <= radius:
			out.append(h)
	return out


func _hero_skills(u: RDUnit) -> void:
	var skills: Array = data.heroes[u.def_id]["skills"]
	var neutral_ok := u.assignment == "jungle" or u.assignment == "boss"
	for i in available_skills(u):
		if float(u.skill_cd[i]) > 0.0:
			continue
		var s: Dictionary = skills[i]
		var amount := (float(s.get("base", 0)) + float(s.get("per_level", 0)) * u.level) * u.power
		var cast := false
		match String(s["kind"]):
			"shield_allies":
				var foes := _enemies_near(u, u.pos, 220.0, neutral_ok)
				var has_hero := false
				for f in foes:
					if f.kind == "hero":
						has_hero = true
				if has_hero or foes.size() >= 3:
					for a in _allies_near(u, float(s["radius"])):
						add_shield(a, amount, float(s["duration"]))
					cast = true
			"aoe_stun":
				var foes := _enemies_near(u, u.pos, float(s["radius"]), neutral_ok)
				var has_hero := false
				for f in foes:
					if f.kind == "hero":
						has_hero = true
				if has_hero or foes.size() >= 3:
					for f in foes:
						apply_damage(f, amount, u.team, u.uid, 0.0, false)
						f.stun_until = maxf(f.stun_until, now() + float(s["stun"]))
						f.slow_until = now() + float(s["slow_duration"])
						f.slow_amt = float(s["slow"])
					cast = true
			"aoe_damage", "aoe_dot":
				var tgt := _skill_target(u, float(s["cast_range"]), neutral_ok)
				if tgt != null:
					var center := tgt.pos
					var foes := _enemies_near(u, center, float(s["radius"]), neutral_ok)
					for f in foes:
						if s["kind"] == "aoe_damage":
							apply_damage(f, amount, u.team, u.uid, 0.0, false)
						else:
							f.dots.append({"dps": amount, "until": now() + float(s["duration"]), "team": u.team, "uid": u.uid})
					cast = true
			"nuke_lowest":
				var foes := _enemies_near(u, u.pos, u.attack_range * float(s["range_mult"]), neutral_ok)
				var low: RDUnit = null
				for f in foes:
					if low == null or (f.kind == "hero" and low.kind != "hero") or (f.kind == low.kind and f.hp < low.hp):
						low = f
				if low != null:
					apply_damage(low, amount, u.team, u.uid, u.pen, false)
					cast = true
			"self_buff":
				var v: RDUnit = sim.unit_by_id.get(u.target_uid, null)
				if v != null and v.alive and _in_range(u, v):
					u.aspd_buff_until = now() + float(s["duration"])
					u.aspd_buff_amt = float(s["aspd"])
					u.pen_buff_amt = float(s["pen"])
					cast = true
			"heal_lowest":
				var low: RDUnit = null
				for a in _allies_near(u, float(s["radius"])):
					if a.hp_frac() < float(s["threshold"]) and (low == null or a.hp_frac() < low.hp_frac()):
						low = a
				if low != null:
					low.hp = minf(low.max_hp, low.hp + amount)
					cast = true
			"team_shield_reveal":
				var r := float(s["radius"])
				var hurt := false
				for a in _allies_near(u, r):
					if a.hp_frac() < 0.7:
						hurt = true
				var foe_hero := false
				for f in _enemies_near(u, u.pos, 400.0, false):
					if f.kind == "hero":
						foe_hero = true
				var traps: Array = sim.cards.enemy_traps_near(u.team, u.pos, r)
				if (hurt and foe_hero) or not traps.is_empty():
					for a in _allies_near(u, r):
						add_shield(a, amount, float(s["duration"]))
					for slot in traps:
						sim.cards.reveal_trap(1 - u.team, slot)
					cast = true
		if cast:
			u.skill_cd[i] = float(s["cooldown"]) * (1.0 - cdr_of(u))
			u.last_cast = String(s["name"])
			u.last_cast_time = now()
			sim.emit_ev("skill", {"uid": u.uid, "skill": s["id"]})
			return


func _skill_target(u: RDUnit, cast_range: float, neutral_ok: bool) -> RDUnit:
	var best: RDUnit = null
	var best_score := INF
	for v in _enemies_near(u, u.pos, cast_range, neutral_ok):
		var score := u.pos.distance_to(v.pos) - (500.0 if v.kind == "hero" else 0.0)
		if score < best_score:
			best_score = score
			best = v
	return best


# ================================================================== items

func next_item(u: RDUnit) -> String:
	if u.items.size() >= 3:
		return ""
	var path: Array = data.paths[u.def_id][u.path_index]["items"]
	for it in path:
		if not it in u.items:
			return it
	return ""


func _auto_buy() -> void:
	for team in 2:
		var pl: RDPlayer = sim.players[team]
		var best: RDUnit = null
		for uid in heroes[team]:
			var h: RDUnit = sim.unit_by_id[uid]
			if h.mode == "bench" or next_item(h) == "":
				continue
			if best == null or h.items.size() < best.items.size():
				best = h
		if best == null:
			continue
		var it := next_item(best)
		var cost := float(data.items[it]["cost"])
		if pl.gold >= cost:
			pl.gold -= cost
			best.items.append(it)
			recalc_hero(best)
			sim.emit_ev("item", {"uid": best.uid, "item": it})
			sim.log_msg("%s %s auto-bought %s." % [sim.team_name(team), data.hero_name(best.def_id), data.items[it]["name"]])


# ================================================================== commands

func _own_hero(cmd: Dictionary) -> RDUnit:
	var u: RDUnit = sim.unit_by_id.get(int(cmd.get("hero", -1)), null)
	if u == null or u.kind != "hero" or u.team != int(cmd["team"]):
		return null
	return u


func cmd_order(cmd: Dictionary) -> Dictionary:
	var u := _own_hero(cmd)
	if u == null:
		return sim.fail("Not your hero.")
	var a := String(cmd.get("assignment", ""))
	if not a in ["top", "mid", "bot", "jungle", "boss"]:
		return sim.fail("Unknown order.")
	if not u.alive:
		return sim.fail("Hero is dead - choose a lane on respawn.")
	if a == "boss":
		var b := boss()
		if b == null or not b.alive:
			return sim.fail("The Map Boss is not up.")
		if u.assignment != "boss":
			u.prev_assignment = u.assignment
	u.assignment = a
	u.hold_until = -1.0
	u.target_uid = -1
	return sim.ok()


func cmd_hold(cmd: Dictionary) -> Dictionary:
	var u := _own_hero(cmd)
	if u == null or not u.alive:
		return sim.fail("Hero unavailable.")
	u.hold_until = now() + clampf(float(cmd.get("seconds", 6.0)), 0.0, 10.0)
	return sim.ok()


func cmd_respawn(cmd: Dictionary) -> Dictionary:
	var u := _own_hero(cmd)
	if u == null:
		return sim.fail("Not your hero.")
	if not u.awaiting_respawn:
		return sim.fail("Hero is not ready to respawn.")
	var lane := String(cmd.get("lane", ""))
	if not lane in sim.LANES:
		return sim.fail("Choose Top / Mid / Bot.")
	respawn_hero(u, lane)
	return sim.ok({"at_base": u.spawned_at_base})


func cmd_set_path(cmd: Dictionary) -> Dictionary:
	var u := _own_hero(cmd)
	if u == null:
		return sim.fail("Not your hero.")
	var idx := int(cmd.get("path", -1))
	if idx < 0 or idx >= data.paths[u.def_id].size():
		return sim.fail("Unknown build path.")
	u.path_index = idx
	return sim.ok()
