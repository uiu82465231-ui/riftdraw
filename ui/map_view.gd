class_name MapView
extends Control
## Renders the RDSim battlefield with placeholder geometry and converts clicks to world picks.
## Pure presentation: reads sim state, never mutates it.

signal world_clicked(world_pos: Vector2, button: int)

var sim: RDSim
var my_team: int = 0
var preview_lineup: Dictionary = {}     # deploy screen: hero id -> assignment
var target_mode: String = ""            # "", area, ally_hero, enemy_hero, bridge, enemy_backrow, enemy_structure
var target_radius: float = 0.0
var selected_hero_uid: int = -1
var hover_world: Vector2 = Vector2.ZERO
var fx: Array = []                      # [{pos, text, color, t, ttl, size, kind, radius}]
var show_zones: bool = true
var _trees: Array = []
var _time: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	var rng := RDRng.new(4242)
	for i in 260:
		_trees.append([Vector2(rng.range_f(0, 1600), rng.range_f(0, 1000)), rng.range_f(7, 15), rng.range_f(0, 1)])


func world_scale() -> float:
	if sim == null:
		return 1.0
	return minf(size.x / sim.map.width, size.y / sim.map.height)


func w2s(p: Vector2) -> Vector2:
	return p * world_scale()


func s2w(p: Vector2) -> Vector2:
	return p / world_scale()


func _process(delta: float) -> void:
	_time += delta
	for i in range(fx.size() - 1, -1, -1):
		fx[i]["t"] = float(fx[i]["t"]) + delta
		if float(fx[i]["t"]) >= float(fx[i]["ttl"]):
			fx.remove_at(i)
	queue_redraw()


func add_fx(pos: Vector2, txt: String, col: Color, ttl: float = 1.4, sz: int = 18, kind: String = "text", radius: float = 0.0) -> void:
	fx.append({"pos": pos, "text": txt, "color": col, "t": 0.0, "ttl": ttl, "size": sz, "kind": kind, "radius": radius})


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		hover_world = s2w(event.position)
	elif event is InputEventMouseButton and event.pressed:
		world_clicked.emit(s2w(event.position), event.button_index)
		accept_event()


# ================================================================== picking

func pick_unit(world: Vector2, filter: Callable, max_dist: float = 34.0) -> RDUnit:
	var best: RDUnit = null
	var best_d := max_dist
	for u in sim.units:
		if not u.alive or u.mode == "bench":
			continue
		if not filter.call(u):
			continue
		var d: float = u.pos.distance_to(world) - u.radius
		if d < best_d:
			best_d = d
			best = u
	return best


func pick_bridge(world: Vector2) -> int:
	var best := -1
	var best_d := 90.0
	for i in sim.map.bridges.size():
		var d := (sim.map.bridges[i]["pos"] as Vector2).distance_to(world)
		if d < best_d:
			best_d = d
			best = i
	return best


## Unit normal of the river pointing toward `team`'s side.
func river_normal(team: int) -> Vector2:
	var d := (sim.map.river_b - sim.map.river_a).normalized()
	var n := Vector2(-d.y, d.x)
	var probe: Vector2 = sim.map.bridges[2]["pos"] + n * 40.0
	if sim.map.side_of(probe) != team:
		n = -n
	return n


## Each side's pin sits on its own bank, beside the crossing it is linked to.
func pin_pos(team: int, bridge: int) -> Vector2:
	var b: Vector2 = sim.map.bridges[bridge]["pos"]
	var d := (sim.map.river_b - sim.map.river_a).normalized()
	return b + river_normal(team) * 62.0 - d * 30.0


func pick_pin(world: Vector2, team: int) -> int:
	var pl: RDPlayer = sim.players[team]
	var best := -1
	var best_d := 40.0
	for slot in pl.backrow.size():
		var tr = pl.backrow[slot]
		if tr == null:
			continue
		var d := pin_pos(team, int(tr["bridge"])).distance_to(world)
		if d < best_d:
			best_d = d
			best = slot
	return best


# ================================================================== drawing

func _draw() -> void:
	if sim == null:
		return
	var sc := world_scale()
	var map := sim.map
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.10, 0.17, 0.12))
	# forest blobs
	for t in _trees:
		var p: Vector2 = t[0]
		draw_circle(w2s(p), float(t[1]) * sc, Color(0.08, 0.22 + 0.06 * float(t[2]), 0.12))
	# river (wavy band along river_a -> river_b, diagonal top-left -> bottom-right)
	var river := PackedVector2Array()
	var rdir := (map.river_b - map.river_a)
	var rlen := rdir.length()
	var rn := Vector2(-rdir.y, rdir.x) / rlen
	for i in 49:
		var t := i / 48.0
		var wave := sin(t * rlen * 0.012) * 22.0 * sin(t * PI)
		river.append(w2s(map.river_a + rdir * t + rn * wave))
	draw_polyline(river, Color(0.12, 0.42, 0.50), 74.0 * sc, true)
	draw_polyline(river, Color(0.20, 0.62, 0.68, 0.55), 40.0 * sc, true)
	# lanes
	for ln in map.lane_names:
		var pts := PackedVector2Array()
		for p in map.lane_pts[ln]:
			pts.append(w2s(p))
		draw_polyline(pts, Color(0.30, 0.30, 0.32), 54.0 * sc, true)
		draw_polyline(pts, Color(0.45, 0.44, 0.42), 44.0 * sc, true)
		var lp := map.point_s(ln, map.length(ln) * 0.18)
		UIKit.text_outlined(self, w2s(lp) + Vector2(0, -26 * sc), ln.to_upper(), int(15 * sc + 6), Color(0.85, 0.95, 1.0, 0.75))
	# camps
	for c in map.camps:
		draw_arc(w2s(c["pos"]), 34.0 * sc, 0, TAU, 32, Color(0.5, 0.8, 0.4, 0.35), 2.0)
	# bridges
	for i in map.bridges.size():
		var b: Dictionary = map.bridges[i]
		var bp := w2s(b["pos"])
		var is_lane: bool = b["lane"] != ""
		var bw := (104.0 if is_lane else 74.0) * sc   # span across the river
		var bh := (60.0 if is_lane else 40.0) * sc    # width along the river
		# bridges span the river: rotate the deck to the river normal
		draw_set_transform(bp, rn.angle(), Vector2.ONE)
		draw_rect(Rect2(-Vector2(bw, bh) * 0.5, Vector2(bw, bh)), Color(0.45, 0.33, 0.20) if is_lane else Color(0.42, 0.40, 0.36))
		draw_rect(Rect2(-Vector2(bw, bh) * 0.5, Vector2(bw, bh)), Color(0.25, 0.18, 0.10), false, 1.5)
		for k in 5:
			var x := -bw * 0.5 + bw * (k + 0.5) / 5.0
			draw_line(Vector2(x, -bh * 0.5), Vector2(x, bh * 0.5), Color(0.30, 0.22, 0.13), 1.0)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		if show_zones:
			draw_arc(bp, map.bridge_radius * sc, 0, TAU, 40, Color(1, 1, 1, 0.12), 1.0)
		UIKit.text_outlined(self, bp + Vector2(0, 40.0 * sc + 12), String(b["name"]), 12, Color(0.9, 0.85, 0.7, 0.85))
		if target_mode == "bridge":
			var free: bool = i in sim.cards.free_bridges(my_team)
			var pulse := 0.5 + 0.5 * sin(_time * 6.0)
			draw_arc(bp, (map.bridge_radius + 6.0) * sc, 0, TAU, 40, Color(0.3, 1.0, 0.5, 0.4 + 0.5 * pulse) if free else Color(1, 0.3, 0.3, 0.4), 3.0)
	# boss pit
	var boss := sim.combat.boss()
	if boss == null or not boss.alive:
		var bp2 := w2s(map.boss_pos)
		draw_arc(bp2, 30.0 * sc, 0, TAU, 32, Color(0.7, 0.45, 1.0, 0.5), 2.0)
		if sim.combat.spawn_boss:
			UIKit.text_outlined(self, bp2 + Vector2(0, -36 * sc), "Boss %s" % RDSim.fmt_time(maxf(0.0, sim.combat.boss_next_spawn - sim.game_time)), 12, UIKit.PURPLE)
	_draw_pins()
	_draw_units()
	_draw_chain_targets()
	_draw_targeting()
	_draw_preview()
	_draw_fx()


func _draw_pins() -> void:
	var sc := world_scale()
	for team in 2:
		var pl: RDPlayer = sim.players[team]
		for slot in pl.backrow.size():
			var tr = pl.backrow[slot]
			if tr == null:
				continue
			var p := w2s(pin_pos(team, int(tr["bridge"])))
			var col := UIKit.team_color(team)
			var r := 15.0 * sc + 4.0
			var diamond := PackedVector2Array([p + Vector2(0, -r), p + Vector2(r, 0), p + Vector2(0, r), p + Vector2(-r, 0)])
			var activated: bool = tr["state"] == "activated"
			var fill := col.darkened(0.45)
			if activated:
				fill = Color(1, 0.9, 0.3) if fmod(_time, 0.3) < 0.15 else col
			draw_colored_polygon(diamond, fill)
			diamond.append(diamond[0])
			draw_polyline(diamond, col.lightened(0.3), 2.0)
			var known: bool = team == my_team or tr["revealed"]
			var label := str(slot + 1)
			UIKit.text_outlined(self, p + Vector2(0, 5), label, 13, Color.WHITE)
			if known:
				UIKit.text_outlined(self, p + Vector2(0, -r - 4), UIKit.card_short(tr["id"]), 11, Color(1, 1, 0.7))
			else:
				UIKit.text_outlined(self, p + Vector2(0, -r - 4), "?", 12, Color(1, 1, 1, 0.8))
			if team == my_team and sim.cards.is_armed(tr):
				draw_arc(p, r + 4, 0, TAU, 24, Color(1, 0.85, 0.3, 0.8), 1.5)
			# link line pin -> bridge
			draw_line(p, w2s(sim.map.bridges[int(tr["bridge"])]["pos"]), Color(col, 0.5), 1.0)
			if target_mode == "enemy_backrow" and team != my_team:
				draw_arc(p, r + 8, 0, TAU, 24, Color(1, 0.4, 1.0, 0.6 + 0.4 * sin(_time * 7)), 3.0)


func _draw_units() -> void:
	var sc := world_scale()
	var t := sim.game_time
	for u in sim.units:
		if not u.alive or u.mode == "bench":
			continue
		var p := w2s(u.pos)
		var col := UIKit.team_color(u.team)
		# attack line
		if t - u.last_attack_time < 0.12 and (u.kind == "hero" or u.is_structure() or u.kind == "boss"):
			draw_line(p, w2s(u.last_attack_pos), Color(col.lightened(0.4), 0.8), 2.0 if u.kind != "hero" else 1.5)
		match u.kind:
			"creep":
				var r := 4.5 * sc + 1.5
				if u.def_id == "ranged":
					draw_rect(Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0), col.darkened(0.15))
				else:
					draw_circle(p, r, col.darkened(0.15))
				if u.hp < u.max_hp:
					UIKit.bar(self, Rect2(p + Vector2(-8, -r - 5), Vector2(16, 2.5)), u.hp_frac(), UIKit.HP_GREEN if u.team == my_team else UIKit.HP_RED)
			"tower":
				var r := 20.0 * sc + 3.0
				draw_rect(Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0), col.darkened(0.35))
				draw_rect(Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0), col, false, 3.0)
				draw_circle(p, r * 0.45, col.lightened(0.3))
				UIKit.bar(self, Rect2(p + Vector2(-26, -r - 10), Vector2(52, 5)), u.hp_frac(), UIKit.HP_GREEN if u.team == my_team else UIKit.HP_RED)
				if u.marked_until > t:
					draw_arc(p, r + 9, 0, TAU, 32, Color(1, 0.2, 0.2, 0.6 + 0.4 * sin(_time * 8)), 3.0)
					UIKit.text_outlined(self, p + Vector2(0, r + 20), "MARKED %ds" % int(u.marked_until - t), 11, Color(1, 0.5, 0.4))
			"base":
				var r := 34.0 * sc + 4.0
				var hexp := PackedVector2Array()
				for k in 6:
					hexp.append(p + Vector2.from_angle(TAU * k / 6.0 + PI / 6.0) * r)
				draw_colored_polygon(hexp, col.darkened(0.4))
				hexp.append(hexp[0])
				draw_polyline(hexp, col, 3.0)
				UIKit.text_outlined(self, p + Vector2(0, 5), "BASE", 12, Color.WHITE)
				UIKit.bar(self, Rect2(p + Vector2(-34, -r - 12), Vector2(68, 6)), u.hp_frac(), UIKit.HP_GREEN if u.team == my_team else UIKit.HP_RED)
				if not sim.combat.base_vulnerable(u.team):
					draw_arc(p, r + 8, 0, TAU, 40, Color(0.7, 0.9, 1.0, 0.5), 2.0)
					UIKit.text_outlined(self, p + Vector2(0, r + 18), "PROTECTED", 10, Color(0.75, 0.9, 1.0))
				if u.marked_until > t:
					draw_arc(p, r + 14, 0, TAU, 32, Color(1, 0.2, 0.2, 0.8), 3.0)
			"jungle":
				var r := 8.0 * sc + 2.0
				draw_colored_polygon(PackedVector2Array([p + Vector2(0, -r), p + Vector2(r, r), p + Vector2(-r, r)]), UIKit.NEUTRAL.darkened(0.2))
				UIKit.bar(self, Rect2(p + Vector2(-10, -r - 6), Vector2(20, 3)), u.hp_frac(), UIKit.NEUTRAL)
			"boss":
				var r := 24.0 * sc + 4.0
				draw_circle(p, r, UIKit.PURPLE.darkened(0.35))
				draw_arc(p, r, 0, TAU, 36, UIKit.PURPLE, 3.0)
				UIKit.text_outlined(self, p + Vector2(0, 5), "BOSS", 12, Color.WHITE)
				UIKit.bar(self, Rect2(p + Vector2(-34, -r - 10), Vector2(68, 6)), u.hp_frac(), UIKit.PURPLE)
			"hero":
				_draw_hero(u, p, sc)


func _draw_hero(u: RDUnit, p: Vector2, sc: float) -> void:
	var t := sim.game_time
	var d: Dictionary = sim.data.heroes[u.def_id]
	var hc := Color(String(d["color"]))
	var r := 12.0 * sc + 4.0
	var tc := UIKit.team_color(u.team)
	if u.uid == selected_hero_uid:
		draw_arc(p, r + 7, 0, TAU, 32, Color(1, 1, 1, 0.9), 2.0)
	if u.retreating:
		draw_arc(p, r + 4, 0, TAU, 24, Color(1, 1, 1, 0.35), 1.0)
	draw_circle(p, r + 3, tc)
	draw_circle(p, r, hc.darkened(0.15))
	UIKit.text_outlined(self, p + Vector2(0, 5), String(d["short"]), 12, Color.WHITE)
	# bars
	var bw := 40.0
	var top := p + Vector2(-bw * 0.5, -r - 14)
	UIKit.bar(self, Rect2(top, Vector2(bw, 5)), u.hp_frac(), UIKit.HP_GREEN if u.team == my_team else UIKit.HP_RED, Color(0, 0, 0, 0.7), u.shield_total() / maxf(1.0, u.max_hp))
	var need := sim.data.exp_needed(u.level)
	UIKit.bar(self, Rect2(top + Vector2(0, 6), Vector2(bw, 2.5)), 1.0 if u.level >= sim.data.max_level() else u.exp / need, UIKit.EXP)
	# level badge
	var lp := p + Vector2(-r - 6, -r - 2)
	var lv6 := u.level >= 6
	draw_circle(lp, 8.5, UIKit.GOLD if lv6 else Color(0.15, 0.15, 0.2))
	draw_arc(lp, 8.5, 0, TAU, 20, UIKit.GOLD, 1.5)
	UIKit.text(self, lp + Vector2(-8.5, 4.5), str(u.level), 11, Color.BLACK if lv6 else Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 17)
	# statuses
	var sx := p + Vector2(r + 4, -r + 2)
	if u.root_until > t:
		draw_arc(p, r + 6, 0, TAU, 24, Color(0.75, 0.5, 0.25), 3.0)
		UIKit.text_outlined(self, p + Vector2(0, r + 16), "ROOTED", 10, Color(1, 0.75, 0.45))
	if u.anchored_until > t:
		UIKit.text_outlined(self, sx, "⚓", 13, Color(0.8, 0.9, 1.0), HORIZONTAL_ALIGNMENT_LEFT)
	if u.stun_until > t:
		UIKit.text_outlined(self, p + Vector2(0, -r - 18), "STUN", 10, Color(1, 1, 0.4))
	if u.slow_until > t:
		draw_arc(p, r + 2, 0, TAU, 20, Color(0.4, 0.8, 1.0, 0.7), 2.0)
	if t - u.last_cast_time < 0.9:
		UIKit.text_outlined(self, p + Vector2(0, -r - 22 - (t - u.last_cast_time) * 14.0), u.last_cast, 11, hc.lightened(0.4))
	if t < u.hold_until and u.hold_until - t < 30.0:
		UIKit.text_outlined(self, p + Vector2(0, r + 28), "HOLD", 9, Color(0.9, 0.9, 0.9))


func _draw_chain_targets() -> void:
	var sc := world_scale()
	for l in sim.cards.chain:
		var col := UIKit.team_color(int(l["owner"]))
		var tgt: Dictionary = l["target"]
		if tgt.has("pos"):
			var c := w2s(tgt["pos"])
			var r := float(sim.data.cards[l["card_id"]].get("radius", 100)) * sc
			draw_circle(c, r, Color(col, 0.18))
			draw_arc(c, r, 0, TAU, 48, col, 2.5)
		elif tgt.has("hero"):
			var u := sim.unit(int(tgt["hero"]))
			if u:
				draw_arc(w2s(u.pos), 26.0, _time * 3.0, _time * 3.0 + PI * 1.4, 20, col, 3.0)
		elif tgt.has("unit"):
			var s := sim.unit(int(tgt["unit"]))
			if s:
				draw_arc(w2s(s.pos), 38.0, 0, TAU, 32, col, 3.0)
		if int(l["bridge"]) >= 0:
			draw_arc(w2s(sim.map.bridges[int(l["bridge"])]["pos"]), sim.map.bridge_radius * sc, 0, TAU, 40, Color(1, 0.9, 0.3, 0.9), 3.0)


func _draw_targeting() -> void:
	if target_mode == "":
		return
	var sc := world_scale()
	var hp := w2s(hover_world)
	match target_mode:
		"area":
			draw_circle(hp, target_radius * sc, Color(1, 0.6, 0.2, 0.2))
			draw_arc(hp, target_radius * sc, 0, TAU, 48, Color(1, 0.7, 0.3, 0.9), 2.0)
		"ally_hero", "enemy_hero":
			var want := my_team if target_mode == "ally_hero" else 1 - my_team
			for uid in sim.combat.heroes[want]:
				var u: RDUnit = sim.unit_by_id[uid]
				if u.alive:
					draw_arc(w2s(u.pos), 22.0, 0, TAU, 24, Color(0.4, 1.0, 0.6, 0.5 + 0.5 * sin(_time * 7)), 2.5)
		"enemy_structure":
			for u in sim.units:
				if u.alive and u.is_structure() and u.team != my_team and (u.kind == "tower" or sim.combat.base_vulnerable(u.team)):
					draw_arc(w2s(u.pos), 34.0, 0, TAU, 32, Color(1, 0.4, 0.3, 0.5 + 0.5 * sin(_time * 7)), 3.0)


func _draw_preview() -> void:
	if preview_lineup.is_empty():
		return
	var i := 0
	var counts := {}
	for hid in sim.data.hero_order:
		var a := String(preview_lineup.get(hid, ""))
		var k := int(counts.get(a, 0))
		counts[a] = k + 1
		var pos: Vector2
		if a in sim.LANES:
			pos = sim.map.lane_pos(a, my_team, sim.map.tower_p(a) - 40.0 - 34.0 * k)
		else:
			pos = (sim.map.camps[0]["pos"] as Vector2) + Vector2(0, 46.0 + 34.0 * k)
		var d: Dictionary = sim.data.heroes[hid]
		var p := w2s(pos)
		draw_circle(p, 17, UIKit.BLUE)
		draw_circle(p, 14, Color(String(d["color"])))
		UIKit.text_outlined(self, p + Vector2(0, 5), String(d["short"]), 12, Color.WHITE)
		i += 1


func _draw_fx() -> void:
	for f in fx:
		var k := float(f["t"]) / float(f["ttl"])
		var col: Color = f["color"]
		col.a = 1.0 - k * k
		var p := w2s(f["pos"])
		match String(f["kind"]):
			"ring":
				var r := float(f["radius"]) * world_scale() * (0.6 + 0.6 * k)
				draw_arc(p, r, 0, TAU, 40, col, 4.0 * (1.0 - k) + 1.0)
			_:
				UIKit.text_outlined(self, p + Vector2(0, -30.0 * k), String(f["text"]), int(f["size"]), col)
