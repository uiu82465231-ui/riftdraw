extends RDTestBase
## Lv5 vs Lv6 skills, Jungle 2x Gold / 1.5x EXP, respawn fallback to Inner Base, base protection, boss buff, auto-buy.


func test_diagonal_map_is_point_symmetric_and_fair() -> void:
	var sim := make_sim()
	var m := sim.map
	var c := Vector2(m.width, m.height)
	check(m.base_pos[0].x < m.width * 0.25 and m.base_pos[0].y > m.height * 0.75, "Blue base bottom-left")
	check(m.base_pos[1].x > m.width * 0.75 and m.base_pos[1].y < m.height * 0.25, "Red base top-right")
	near(m.length("top"), m.length("bot"), 0.5, "top and bot lanes equal length")
	for ln in ["top", "mid", "bot"]:
		var mirror := "bot" if ln == "top" else ("top" if ln == "bot" else "mid")
		var bt := sim.combat.tower(0, ln).pos
		var rt := sim.combat.tower(1, mirror).pos
		check((c - bt).distance_to(rt) < 1.5, "%s Blue tower rotates onto Red %s tower" % [ln, mirror])
		var bi := m.bridge_lane_index(ln)
		check(m.lane_pos(ln, 0, m.length(ln) * 0.5).distance_to(m.bridges[bi]["pos"]) < 2.0, "%s bridge at lane midpoint (equal travel)" % ln)
		check(m.river_distance(m.bridges[bi]["pos"]) < 2.0, "%s bridge sits on the river" % ln)
	check((c - m.bridges[1]["pos"]).distance_to(m.bridges[3]["pos"]) < 1.5, "North/South fords symmetric")
	near(m.boss_pos.distance_to(m.base_pos[0]), m.boss_pos.distance_to(m.base_pos[1]), 2.0, "boss pit equidistant from both bases")
	check(m.boss_pos.distance_to(m.bridges[1]["pos"]) <= m.bridge_radius, "boss pit inside the North Ford zone")
	check(m.river_a.y <= 0.5 and m.river_a.x < m.width * 0.5 and m.river_b.x > m.width * 0.5, "river runs top-left -> bottom-right")
	for camp in m.camps:
		eq(m.side_of(camp["pos"]), int(camp["side"]), "camp %s on its own side of the river" % camp["id"])
	eq(m.side_of(m.base_pos[0]), 0, "Blue base on side 0")
	eq(m.side_of(m.base_pos[1]), 1, "Red base on side 1")


func test_level5_one_skill_level6_two() -> void:
	var sim := make_sim()
	for hid in sim.data.hero_order:
		var u := sim.combat.hero_unit(0, hid)
		sim.combat.set_level(u, 5)
		eq(sim.combat.available_skills(u).size(), 1, "%s Lv.5 -> Skill 1 only" % hid)
		sim.combat.set_level(u, 6)
		eq(sim.combat.available_skills(u).size(), 2, "%s Lv.6 -> Skill 1 + 2" % hid)


func test_level_up_scales_stats() -> void:
	var sim := make_sim()
	var u := sim.combat.hero_unit(0, "knight")
	var hp1 := u.max_hp
	var atk1 := u.atk
	var arm1 := u.armor
	sim.combat.gain_exp(u, 99999.0)
	eq(u.level, 10, "caps at Lv.10")
	check(u.max_hp > hp1 and u.atk > atk1 and u.armor > arm1 and u.base_cdr > 0.0, "HP/ATK/Armor/CDR scale")


func test_jungle_rewards_ratio() -> void:
	var sim := make_sim()
	var lane := sim.combat.lane_reward("melee")
	var jg := sim.combat.jungle_reward()
	near(jg["gold"] / lane["gold"], 2.0, 0.001, "jungle gold = 2x lane creep")
	near(jg["exp"] / lane["exp"], 1.5, 0.001, "jungle exp = 1.5x lane creep")


func test_jungle_kill_pays_out() -> void:
	var sim := make_sim()
	sim.combat.spawn_camp_now(0)   # blue_north
	var mon: RDUnit = null
	for u in sim.units:
		if u.kind == "jungle":
			mon = u
			break
	var kn := sim.combat.hero_unit(0, "knight")
	kn.pos = mon.pos
	var gold0: float = sim.players[0].gold
	var exp0 := 0.0
	for uid in sim.combat.heroes[0]:
		exp0 += sim.unit_by_id[uid].exp
	sim.combat.apply_damage(mon, 99999.0, 0, kn.uid, 0.0, true)
	near(sim.players[0].gold - gold0, 40.0, 0.01, "monster pays 2 x 20 gold")
	var exp1 := 0.0
	for uid in sim.combat.heroes[0]:
		exp1 += sim.unit_by_id[uid].exp
	near(exp1 - exp0, 60.0, 0.01, "monster pays 1.5 x 40 exp (shared)")


func test_respawn_behind_tower_or_base_fallback() -> void:
	var sim := make_sim()
	var kn := sim.debug_kill_hero(0, "knight")
	kn.awaiting_respawn = true
	var r := sim.submit({"type": "respawn", "team": 0, "hero": kn.uid, "lane": "top"})
	check(r["ok"], "respawn top: " + r["reason"])
	check(not kn.spawned_at_base, "tower alive -> behind Outer Tower")
	near(kn.p, sim.map.tower_p("top") - 40.0, 0.01, "spawned just behind the tower")
	sim.debug_kill_hero(0, "knight")
	var tw := sim.combat.tower(0, "top")
	sim.combat.apply_damage(tw, 99999.0, 1, -1, 0.0, true)
	check(not tw.alive, "top tower destroyed")
	kn.awaiting_respawn = true
	r = sim.submit({"type": "respawn", "team": 0, "hero": kn.uid, "lane": "top"})
	check(r["ok"], "respawn again")
	check(kn.spawned_at_base, "Outer Tower destroyed -> spawn at Inner Base")
	check(kn.pos.distance_to(sim.map.base_pos[0]) < 20.0, "position at base")
	eq(kn.assignment, "top", "marches down the chosen lane")


func test_respawn_not_before_timer() -> void:
	var sim := make_sim()
	var kn := sim.debug_kill_hero(0, "knight")
	var r := sim.submit({"type": "respawn", "team": 0, "hero": kn.uid, "lane": "mid"})
	check(not r["ok"], "cannot choose before the timer finishes")
	sim.debug_advance(float(sim.bal["respawn_base"]) + float(sim.bal["respawn_per_level"]) + 0.2)
	check(kn.awaiting_respawn, "Choose Respawn Lane prompt after timer")


func test_base_protected_until_a_tower_falls() -> void:
	var sim := make_sim()
	var b := sim.combat.base(1)
	var dealt := sim.combat.apply_damage(b, 1000.0, 0, -1, 0.0, true)
	near(dealt, 0.0, 0.001, "Inner Base immune while all Outer Towers stand")
	sim.combat.apply_damage(sim.combat.tower(1, "bot"), 99999.0, 0, -1, 0.0, true)
	dealt = sim.combat.apply_damage(b, 1000.0, 0, -1, 0.0, true)
	near(dealt, 1000.0, 0.001, "vulnerable after one tower dies")
	sim.combat.apply_damage(b, 99999.0, 0, -1, 0.0, true)
	eq(sim.phase, "over", "base destroyed ends the match")
	eq(sim.winner, 0, "Blue wins by Base Destruction")


func test_boss_buff_and_first_boss_telemetry() -> void:
	var sim := make_sim()
	var boss := sim.combat.spawn_boss_unit()
	var ar := sim.combat.hero_unit(1, "archer")
	sim.combat.apply_damage(boss, 99999.0, 1, ar.uid, 0.0, true)
	check(sim.combat.has_boss_buff(1), "Red has the Boss Buff")
	eq(sim.telemetry.first_boss_team, 1, "first boss team recorded")
	near(sim.combat.cdr_of(ar), ar.base_cdr + 0.15, 0.001, "+15% CDR")
	var tw := sim.combat.tower(0, "mid")
	var hp0 := tw.hp
	sim.combat.apply_damage(tw, 100.0, 1, ar.uid, 0.0, true)
	var bf: Dictionary = sim.data.waves["boss"]["buff"]
	near(hp0 - tw.hp, 100.0 * float(bf["attack_damage_mult"]), 0.01, "hero damage bonus from data")
	near(float(bf["attack_damage_mult"]), 1.15, 0.0001, "tuned: +15% attack damage")
	near(float(bf["duration"]), 40.0, 0.0001, "tuned: 40s duration")
	sim.debug_advance(float(bf["duration"]) - 1.0)
	check(sim.combat.has_boss_buff(1), "buff still active just before it expires")
	sim.debug_advance(1.5)
	check(not sim.combat.has_boss_buff(1), "buff expires after its duration")


func test_comeback_bounty() -> void:
	var sim := make_sim()
	sim.players[0].gold_earned += 1000.0
	var victim := sim.combat.hero_unit(0, "archer")
	var g0: float = sim.players[1].gold
	sim.combat.kill_unit(victim, 1, sim.combat.hero_unit(1, "knight").uid)
	check(sim.players[1].gold - g0 > 150.0, "trailing team gets a comeback bounty on an ahead hero")


func test_auto_buy_follows_path() -> void:
	var sim := make_sim()
	var kn := sim.combat.hero_unit(0, "knight")
	sim.submit({"type": "set_path", "team": 0, "hero": kn.uid, "path": 0})
	for uid in sim.combat.heroes[0]:
		var h: RDUnit = sim.unit_by_id[uid]
		if h != kn:
			h.items = ["iron_plate", "giants_belt", "long_blade"]
	sim.players[0].gold = 400.0
	var hp0 := kn.max_hp
	sim.debug_advance(0.1)
	eq(kn.items, ["iron_plate"], "auto-bought first item of Bulwark path")
	check(kn.max_hp > hp0, "item stats applied")


func test_hero_command_needs_living_hero() -> void:
	var sim := make_sim()
	sim.debug_clear_hand(0)
	var c := sim.debug_give_card(0, "rift_burst")
	sim.debug_kill_hero(0, "vesper")
	var r := play(sim, 0, c, {"pos": Vector2(800, 500)})
	check(not r["ok"], "dead Vesper cannot receive Rift Burst")
