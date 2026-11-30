class_name WorldMap3D
extends Node3D
## Builds the static 3D battlefield from RDMap: terrain split by a recessed glowing river channel,
## raised stone lanes, arched stone bridges, shallow stone fords, base plazas, camps, boss pit,
## ruins and instanced stylized trees. Pure presentation.

const S := 0.01            # 1 sim unit = 0.01 m
const LANE_Y := 0.035
const LANE_HALF := 0.23
const WATER_Y := -0.07
const BED_Y := -0.16
const RIVER_HALF := 0.38
const BRIDGE_HALF := 0.50  # perpendicular distance from river centre the arch covers
const ARCH_H := 0.13
const MARGIN := 420.0

var map: RDMap
var center := Vector2(800, 500)
var _rng := RDRng.new(9001)
var _ground_shader: Shader
var _river_shader: Shader


func build(p_map: RDMap) -> void:
	map = p_map
	center = Vector2(map.width, map.height) * 0.5
	_ground_shader = load("res://ui/3d/ground.gdshader")
	_river_shader = load("res://ui/3d/river.gdshader")
	_build_ground_and_river()
	_build_lanes()
	_build_bridges()
	_build_fords()
	_build_plazas_camps_pit()
	_build_trees()


# ------------------------------------------------------------------ coordinates

func to3(p: Vector2, y: float = 0.0) -> Vector3:
	return Vector3((p.x - center.x) * S, y, (p.y - center.y) * S)


func to2(v: Vector3) -> Vector2:
	return Vector2(v.x / S + center.x, v.z / S + center.y)


## Height of a unit standing at sim position p (arches over bridges, wading in fords).
func unit_height(p: Vector2, on_lane: bool) -> float:
	var d := map.river_distance(p) * S
	if on_lane:
		if d < BRIDGE_HALF:
			return LANE_Y + ARCH_H * cos(d / BRIDGE_HALF * PI * 0.5)
		return LANE_Y
	if d < RIVER_HALF:
		return WATER_Y + 0.015
	return 0.0


func near_lane_bridge(p: Vector2) -> bool:
	for b in map.bridges:
		if b["lane"] != "" and (b["pos"] as Vector2).distance_to(p) < 80.0:
			return true
	return false


func _shader_mat(sh: Shader, params: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = sh
	for k in params:
		m.set_shader_parameter(k, params[k])
	return m


func _mesh_node(st: SurfaceTool, m: Material, name: String) -> MeshInstance3D:
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	if m is BaseMaterial3D:
		(m as BaseMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	mi.name = name
	add_child(mi)
	return mi


# ------------------------------------------------------------------ ground + river

func _river_samples() -> Array:
	var d := (map.river_b - map.river_a).normalized()
	var a := map.river_a + d * ((-MARGIN - map.river_a.y) / d.y)
	var b := map.river_a + d * ((map.height + MARGIN - map.river_a.y) / d.y)
	var n := Vector2(-d.y, d.x)
	var out: Array = []
	var steps := 60
	for i in steps + 1:
		var t := float(i) / steps
		var c := a.lerp(b, t)
		var wave := sin(t * 19.0) * 6.0 + sin(t * 7.0) * 4.0
		out.append({"c": c, "n": n, "half": RIVER_HALF / S + wave})
	return out


func _build_ground_and_river() -> void:
	var rs := _river_samples()
	var bank_pos: Array = []
	var bank_neg: Array = []
	for r in rs:
		bank_pos.append((r["c"] as Vector2) + (r["n"] as Vector2) * float(r["half"]))
		bank_neg.append((r["c"] as Vector2) - (r["n"] as Vector2) * float(r["half"]))
	var x0 := -MARGIN
	var x1 := map.width + MARGIN
	var y0 := -MARGIN
	var y1 := map.height + MARGIN
	var corners := {"tl": Vector2(x0, y0), "tr": Vector2(x1, y0), "bl": Vector2(x0, y1), "br": Vector2(x1, y1)}
	# side of +n bank: does the TL corner lie on the +n side?
	var n0: Vector2 = rs[0]["n"]
	var tl_pos_side := ((corners["tl"] as Vector2) - (rs[0]["c"] as Vector2)).dot(n0) > 0.0
	var left_bank: Array = bank_pos if tl_pos_side else bank_neg     # bank facing the left corners
	var right_bank: Array = bank_neg if tl_pos_side else bank_pos
	var left_poly := PackedVector2Array(left_bank)
	left_poly.append(corners["bl"])
	left_poly.append(corners["tl"])
	var right_poly := PackedVector2Array()
	right_poly.append(corners["tr"])
	right_poly.append(corners["br"])
	for i in range(right_bank.size() - 1, -1, -1):
		right_poly.append(right_bank[i])
	var gm := _shader_mat(_ground_shader, {"map_half": Vector2(map.width, map.height) * 0.5 * S})
	for poly in [left_poly, right_poly]:
		var idx := Geometry2D.triangulate_polygon(poly)
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for k in range(0, idx.size(), 3):
			for j in [0, 2, 1]:
				st.add_vertex(to3(poly[idx[k + j]], 0.0))
		_mesh_node(st, gm, "Ground")
	# banks (walls), bed, water
	var wall_m := MeshKit.mat(Color(0.20, 0.17, 0.13), 0.95)
	var bed_m := MeshKit.mat(Color(0.04, 0.10, 0.12), 0.9)
	var st_w := SurfaceTool.new()
	st_w.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_b := SurfaceTool.new()
	st_b.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_r := SurfaceTool.new()
	st_r.begin(Mesh.PRIMITIVE_TRIANGLES)
	var total := 0.0
	for i in rs.size() - 1:
		var seg_len := ((rs[i + 1]["c"] as Vector2) - (rs[i]["c"] as Vector2)).length() * S
		for bank in [bank_pos, bank_neg]:
			_quad(st_w, to3(bank[i], 0.0), to3(bank[i + 1], 0.0), to3(bank[i + 1], BED_Y), to3(bank[i], BED_Y), bank == bank_pos)
		_quad(st_b, to3(bank_pos[i], BED_Y), to3(bank_pos[i + 1], BED_Y), to3(bank_neg[i + 1], BED_Y), to3(bank_neg[i], BED_Y), true)
		var a0 := to3(bank_pos[i], WATER_Y)
		var a1 := to3(bank_pos[i + 1], WATER_Y)
		var b1 := to3(bank_neg[i + 1], WATER_Y)
		var b0 := to3(bank_neg[i], WATER_Y)
		var v0 := total
		var v1 := total + seg_len
		st_r.set_uv(Vector2(0, v0)); st_r.add_vertex(a0)
		st_r.set_uv(Vector2(1, v1)); st_r.add_vertex(b1)
		st_r.set_uv(Vector2(0, v1)); st_r.add_vertex(a1)
		st_r.set_uv(Vector2(0, v0)); st_r.add_vertex(a0)
		st_r.set_uv(Vector2(1, v0)); st_r.add_vertex(b0)
		st_r.set_uv(Vector2(1, v1)); st_r.add_vertex(b1)
		total = v1
	_mesh_node(st_w, wall_m, "RiverBanks")
	_mesh_node(st_b, bed_m, "RiverBed")
	var water := _mesh_node(st_r, _shader_mat(_river_shader, {}), "RiverWater")
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# cyan light spill at each crossing
	for b in map.bridges:
		var l := OmniLight3D.new()
		l.light_color = Color(0.3, 0.9, 1.0)
		l.light_energy = 0.9
		l.omni_range = 1.6
		l.position = to3(b["pos"], 0.05)
		add_child(l)


func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, flip: bool) -> void:
	if flip:
		st.add_vertex(a); st.add_vertex(c); st.add_vertex(b)
		st.add_vertex(a); st.add_vertex(d); st.add_vertex(c)
	else:
		st.add_vertex(a); st.add_vertex(b); st.add_vertex(c)
		st.add_vertex(a); st.add_vertex(c); st.add_vertex(d)


# ------------------------------------------------------------------ lanes & bridges

func _lane_samples(ln: String, s0: float, s1: float, step: float) -> Array:
	var ss: Array = []
	var s := s0
	while s < s1:
		ss.append(s)
		s += step
	ss.append(s1)
	var cum: Array = map.lane_cum[ln]
	for c in cum:
		if float(c) > s0 and float(c) < s1:
			ss.append(float(c))
	ss.sort()
	return ss


func _strip(st: SurfaceTool, pts: Array, half: float, heights: Array, sides: bool, bottom: float) -> void:
	# pts: Array[Vector2] sim coords along a path; builds top surface (+ side walls) of a raised strip.
	var n: Array = []
	for i in pts.size():
		var a: Vector2 = pts[maxi(0, i - 1)]
		var b: Vector2 = pts[mini(pts.size() - 1, i + 1)]
		var t := (b - a).normalized()
		n.append(Vector2(-t.y, t.x))
	for i in pts.size() - 1:
		var l0: Vector2 = pts[i] + n[i] * half / S
		var r0: Vector2 = pts[i] - n[i] * half / S
		var l1: Vector2 = pts[i + 1] + n[i + 1] * half / S
		var r1: Vector2 = pts[i + 1] - n[i + 1] * half / S
		var h0: float = heights[i]
		var h1: float = heights[i + 1]
		_quad(st, to3(l0, h0), to3(l1, h1), to3(r1, h1), to3(r0, h0), false)
		if sides:
			_quad(st, to3(l0, bottom), to3(l1, bottom), to3(l1, h1), to3(l0, h0), false)
			_quad(st, to3(r0, h0), to3(r1, h1), to3(r1, bottom), to3(r0, bottom), false)


func _build_lanes() -> void:
	var lane_m := _shader_mat(_ground_shader, {"color_a": Color(0.36, 0.35, 0.34), "color_b": Color(0.50, 0.48, 0.45),
		"scale": 2.0, "map_half": Vector2(map.width, map.height) * 0.5 * S, "cobble": 0.35})
	var rim_m := MeshKit.mat(Color(0.22, 0.21, 0.20), 0.95)
	for ln in map.lane_names:
		var ss := _lane_samples(ln, 0.0, map.length(ln), 16.0)
		var run: Array = []
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var st_rim := SurfaceTool.new()
		st_rim.begin(Mesh.PRIMITIVE_TRIANGLES)
		for s in ss:
			var p := map.point_s(ln, s)
			var on_bridge := map.river_distance(p) * S < BRIDGE_HALF - 0.02
			if on_bridge:
				_flush_run(st, st_rim, run)
				run = []
			else:
				run.append(p)
		_flush_run(st, st_rim, run)
		var mi := _mesh_node(st, lane_m, "Lane_" + ln)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_mesh_node(st_rim, rim_m, "LaneRim_" + ln)


func _flush_run(st: SurfaceTool, st_rim: SurfaceTool, run: Array) -> void:
	if run.size() < 2:
		return
	var hs: Array = []
	var hr: Array = []
	for p in run:
		hs.append(LANE_Y)
		hr.append(0.012)
	_strip(st, run, LANE_HALF, hs, true, 0.0)
	_strip(st_rim, run, LANE_HALF + 0.05, hr, true, -0.01)


func _build_bridges() -> void:
	var deck_m := _shader_mat(_ground_shader, {"color_a": Color(0.40, 0.36, 0.31), "color_b": Color(0.55, 0.50, 0.42),
		"scale": 2.5, "map_half": Vector2(map.width, map.height) * 0.5 * S, "cobble": 0.4})
	var wall_m := MeshKit.mat(Color(0.42, 0.40, 0.38), 0.9)
	var dark_m := MeshKit.mat(Color(0.25, 0.23, 0.22), 0.95)
	for b in map.bridges:
		var ln: String = b["lane"]
		if ln == "":
			continue
		var mid := map.length(ln) * 0.5
		var span := 140.0
		var ss := _lane_samples(ln, mid - span, mid + span, 6.0)
		var pts: Array = []
		var hs: Array = []
		for s in ss:
			var p := map.point_s(ln, s)
			if map.river_distance(p) * S > BRIDGE_HALF + 0.03:
				continue
			pts.append(p)
			hs.append(unit_height(p, true))
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_strip(st, pts, LANE_HALF + 0.02, hs, true, WATER_Y - 0.02)
		_mesh_node(st, deck_m, "Bridge_" + ln)
		# parapets
		var st_p := SurfaceTool.new()
		st_p.begin(Mesh.PRIMITIVE_TRIANGLES)
		for side in [-1.0, 1.0]:
			var edge: Array = []
			var hp: Array = []
			for i in pts.size():
				var a: Vector2 = pts[maxi(0, i - 1)]
				var c: Vector2 = pts[mini(pts.size() - 1, i + 1)]
				var t := (c - a).normalized()
				edge.append((pts[i] as Vector2) + Vector2(-t.y, t.x) * side * (LANE_HALF + 0.005) / S)
				hp.append(float(hs[i]) + 0.07)
			_strip(st_p, edge, 0.025, hp, true, float(hs[0]) - 0.02)
		_mesh_node(st_p, wall_m, "Parapet_" + ln)
		# abutment pillars at both ends + central pier
		for p in [pts[0], pts[pts.size() - 1]]:
			for side in [-1.0, 1.0]:
				var tdir := ((pts[pts.size() - 1] as Vector2) - (pts[0] as Vector2)).normalized()
				var off: Vector2 = Vector2(-tdir.y, tdir.x) * side * (LANE_HALF + 0.02) / S
				MeshKit.add(self, MeshKit.box(Vector3(0.07, 0.24, 0.07)), dark_m, to3((p as Vector2) + off, 0.07))
				MeshKit.add(self, MeshKit.sphere(0.04), MeshKit.glow(Color(0.4, 0.95, 1.0), 2.5), to3((p as Vector2) + off, 0.22))
		var c2 := map.point_s(ln, mid)
		MeshKit.add(self, MeshKit.box(Vector3(0.16, 0.2, 0.16)), dark_m, to3(c2, BED_Y + 0.1))


func _build_fords() -> void:
	var stone_m := MeshKit.mat(Color(0.52, 0.50, 0.46), 0.85)
	var sand_m := MeshKit.mat(Color(0.30, 0.34, 0.30), 0.9)
	for b in map.bridges:
		if b["lane"] != "":
			continue
		var c: Vector2 = b["pos"]
		var d := (map.river_b - map.river_a).normalized()
		var n := Vector2(-d.y, d.x)
		var bar := MeshKit.add(self, MeshKit.box(Vector3(RIVER_HALF * 2.2, 0.02, 0.34)), sand_m, to3(c, WATER_Y + 0.005))
		bar.rotation.y = -n.angle()
		for k in range(-3, 4):
			var p := c + n * (k * 11.0) + d * (_rng.range_f(-6, 6))
			MeshKit.add(self, MeshKit.cyl(0.055, 0.07, 0.05, 7), stone_m, to3(p, WATER_Y + 0.02), Vector3(0, _rng.range_f(0, 90), 0))


func _build_plazas_camps_pit() -> void:
	var plaza := MeshKit.mat(Color(0.38, 0.37, 0.36), 0.9)
	for t in 2:
		MeshKit.add(self, MeshKit.cyl(1.25, 1.35, 0.05, 24), plaza, to3(map.base_pos[t], 0.02))
	var dirt := MeshKit.mat(Color(0.22, 0.18, 0.12), 0.95)
	var ruin := MeshKit.mat(Color(0.40, 0.42, 0.40), 0.95)
	for c in map.camps:
		var cp: Vector2 = c["pos"]
		MeshKit.add(self, MeshKit.cyl(0.42, 0.48, 0.02, 18), dirt, to3(cp, 0.01))
		for k in 3:
			var a := _rng.range_f(0, TAU)
			var p := cp + Vector2(cos(a), sin(a)) * _rng.range_f(48, 62)
			var h := _rng.range_f(0.12, 0.32)
			MeshKit.add(self, MeshKit.box(Vector3(0.07, h, 0.07)), ruin, to3(p, h * 0.5), Vector3(_rng.range_f(-8, 8), _rng.range_f(0, 90), _rng.range_f(-8, 8)))
		# a broken arch
		var a2 := _rng.range_f(0, TAU)
		var ap := cp + Vector2(cos(a2), sin(a2)) * 70.0
		var arch := Node3D.new()
		arch.position = to3(ap)
		arch.rotation.y = _rng.range_f(0, TAU)
		add_child(arch)
		MeshKit.add(arch, MeshKit.box(Vector3(0.06, 0.36, 0.06)), ruin, Vector3(-0.12, 0.18, 0))
		MeshKit.add(arch, MeshKit.box(Vector3(0.06, 0.30, 0.06)), ruin, Vector3(0.12, 0.15, 0))
		MeshKit.add(arch, MeshKit.box(Vector3(0.34, 0.06, 0.07)), ruin, Vector3(-0.02, 0.38, 0), Vector3(0, 0, 6))
	# boss pit: sunken stone ring + rune circle + pillars
	var bp := map.boss_pos
	MeshKit.add(self, MeshKit.cyl(0.55, 0.6, 0.03, 28), MeshKit.mat(Color(0.18, 0.16, 0.22), 0.95), to3(bp, 0.012))
	MeshKit.add(self, MeshKit.torus(0.46, 0.5, 40), MeshKit.glow(Color(0.65, 0.35, 1.0), 2.0), to3(bp, 0.03))
	for k in 6:
		var a := TAU * k / 6.0
		var p := bp + Vector2(cos(a), sin(a)) * 66.0
		MeshKit.add(self, MeshKit.box(Vector3(0.08, 0.34, 0.08)), ruin, to3(p, 0.17))
		MeshKit.add(self, MeshKit.sphere(0.03), MeshKit.glow(Color(0.7, 0.4, 1.0), 3.0), to3(p, 0.36))


func _dist_to_lanes(p: Vector2) -> float:
	var best := INF
	for ln in map.lane_names:
		best = minf(best, map.point_s(ln, map.project_s(ln, p)).distance_to(p))
	return best


func _build_trees() -> void:
	var spots: Array = []
	var step := 36.0
	var y := -MARGIN
	while y < map.height + MARGIN:
		var x := -MARGIN
		while x < map.width + MARGIN:
			var p := Vector2(x + _rng.range_f(-14, 14), y + _rng.range_f(-14, 14))
			x += step
			var inside := p.x > 0.0 and p.y > 0.0 and p.x < map.width and p.y < map.height
			# clumped forest inside the map (readable lanes), dense dark forest outside
			var clump := sin(p.x * 0.012 + 1.3) * sin(p.y * 0.017 + 0.4) + sin(p.x * 0.031 - p.y * 0.022) * 0.5
			if inside and (clump < -0.05 or _rng.next_float() > 0.55):
				continue
			if not inside and _rng.next_float() > 0.8:
				continue
			if map.river_distance(p) < RIVER_HALF / S + 24.0:
				continue
			if _dist_to_lanes(p) < 52.0:
				continue
			var ok := true
			for bpos in map.base_pos:
				if p.distance_to(bpos) < 160.0:
					ok = false
			for c in map.camps:
				if p.distance_to(c["pos"]) < 80.0:
					ok = false
			if p.distance_to(map.boss_pos) < 95.0:
				ok = false
			for b in map.bridges:
				if p.distance_to(b["pos"]) < 85.0:
					ok = false
			if ok:
				spots.append(p)
		y += step
	var trunk_mm := MultiMesh.new()
	trunk_mm.transform_format = MultiMesh.TRANSFORM_3D
	trunk_mm.mesh = MeshKit.cyl(0.018, 0.028, 0.16, 6)
	trunk_mm.instance_count = spots.size()
	var leaf_mm := MultiMesh.new()
	leaf_mm.transform_format = MultiMesh.TRANSFORM_3D
	leaf_mm.use_colors = true
	leaf_mm.mesh = MeshKit.cyl(0.0, 0.15, 0.34, 7)
	leaf_mm.instance_count = spots.size() * 2
	for i in spots.size():
		var p: Vector2 = spots[i]
		var sc := _rng.range_f(0.75, 1.35)
		var base := to3(p, 0.0)
		trunk_mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ONE * sc), base + Vector3(0, 0.08 * sc, 0)))
		var col := Color(0.11, 0.32 + _rng.range_f(0, 0.10), 0.18 + _rng.range_f(0, 0.07))
		var near_red := p.distance_to(map.base_pos[1]) < 520.0
		var near_blue := p.distance_to(map.base_pos[0]) < 520.0
		if near_red and _rng.next_float() < 0.55:
			col = Color(0.52 + _rng.range_f(0, 0.12), 0.11, 0.11)    # crimson grove around the Red base
		elif near_blue and _rng.next_float() < 0.45:
			col = Color(0.09, 0.36, 0.40)                            # teal grove around the Blue base
		var outside := maxf(maxf(-p.x, p.x - map.width), maxf(-p.y, p.y - map.height))
		if outside > 0.0:
			col = col.darkened(clampf(outside / 380.0, 0.0, 0.7))
		var rot := Basis(Vector3.UP, _rng.range_f(0, TAU))
		leaf_mm.set_instance_transform(i * 2, Transform3D(rot.scaled(Vector3.ONE * sc), base + Vector3(0, 0.27 * sc, 0)))
		leaf_mm.set_instance_transform(i * 2 + 1, Transform3D(rot.scaled(Vector3(0.75, 0.7, 0.75) * sc), base + Vector3(0, 0.44 * sc, 0)))
		leaf_mm.set_instance_color(i * 2, col)
		leaf_mm.set_instance_color(i * 2 + 1, col.lightened(0.12))
	var trunk := MultiMeshInstance3D.new()
	trunk.name = "TreeTrunks"
	trunk.multimesh = trunk_mm
	trunk.material_override = MeshKit.mat(Color(0.25, 0.17, 0.10), 0.95)
	add_child(trunk)
	var leaves := MultiMeshInstance3D.new()
	leaves.name = "TreeLeaves"
	leaves.multimesh = leaf_mm
	var lm := MeshKit.mat(Color.WHITE, 0.9)
	lm.vertex_color_use_as_albedo = true
	leaves.material_override = lm
	add_child(leaves)
