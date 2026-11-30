class_name RDMap
extends RefCounted
## Lane geometry. Each lane is a polyline from the Blue base (s = 0) to the Red base (s = length).
## Units on a lane store "progress" p measured from THEIR OWN base, so logic is team-symmetric:
## blue s = p, red s = length - p.

var width := 1600.0
var height := 1000.0
var river_a := Vector2(800, 0)    # river is the segment river_a -> river_b (any orientation)
var river_b := Vector2(800, 1000)
var base_pos: Array = [Vector2.ZERO, Vector2.ZERO]
var lane_names: Array = ["top", "mid", "bot"]
var lane_pts: Dictionary = {}
var lane_cum: Dictionary = {}
var lane_len: Dictionary = {}
var tower_frac := 0.3
var bridges: Array = []      # [{id, name, pos: Vector2, lane}]
var bridge_radius := 75.0
var camps: Array = []        # [{id, side, pos: Vector2}]
var boss_pos := Vector2.ZERO


static func v2(a) -> Vector2:
	if a is Vector2:
		return a
	return Vector2(float(a[0]), float(a[1]))


func _init(m: Dictionary) -> void:
	width = float(m["world"]["width"])
	height = float(m["world"]["height"])
	if m.has("river"):
		river_a = v2(m["river"][0])
		river_b = v2(m["river"][1])
	else:
		var rx := float(m.get("river_x", width * 0.5))
		river_a = Vector2(rx, 0)
		river_b = Vector2(rx, height)
	base_pos = [v2(m["bases"]["blue"]), v2(m["bases"]["red"])]
	tower_frac = float(m.get("tower_progress_frac", 0.3))
	bridge_radius = float(m.get("bridge_radius", 75))
	for ln in lane_names:
		var pts: Array = []
		for a in m["lanes"][ln]:
			pts.append(v2(a))
		var cum: Array = [0.0]
		for i in range(1, pts.size()):
			cum.append(float(cum[i - 1]) + (pts[i - 1] as Vector2).distance_to(pts[i]))
		lane_pts[ln] = pts
		lane_cum[ln] = cum
		lane_len[ln] = float(cum[cum.size() - 1])
	for b in m["bridges"]:
		bridges.append({"id": b["id"], "name": b["name"], "pos": v2(b["pos"]), "lane": String(b.get("lane", ""))})
	for c in m["jungle_camps"]:
		camps.append({"id": c["id"], "side": int(c["side"]), "pos": v2(c["pos"])})
	boss_pos = v2(m["boss_pos"])


func length(lane: String) -> float:
	return float(lane_len[lane])


func tower_p(lane: String) -> float:
	return length(lane) * tower_frac


func _seg_index(lane: String, s: float) -> int:
	var cum: Array = lane_cum[lane]
	for i in range(1, cum.size()):
		if s <= float(cum[i]):
			return i
	return cum.size() - 1


func point_s(lane: String, s: float) -> Vector2:
	var pts: Array = lane_pts[lane]
	var cum: Array = lane_cum[lane]
	s = clampf(s, 0.0, length(lane))
	var i := _seg_index(lane, s)
	var seg := float(cum[i]) - float(cum[i - 1])
	var t := 0.0 if seg <= 0.0 else (s - float(cum[i - 1])) / seg
	return (pts[i - 1] as Vector2).lerp(pts[i], clampf(t, 0.0, 1.0))


func normal_s(lane: String, s: float) -> Vector2:
	var pts: Array = lane_pts[lane]
	var i := _seg_index(lane, clampf(s, 0.0, length(lane)))
	var d := ((pts[i] as Vector2) - (pts[i - 1] as Vector2)).normalized()
	return Vector2(-d.y, d.x)


func lane_pos(lane: String, team: int, p: float, lat: float = 0.0) -> Vector2:
	var s := p if team == 0 else length(lane) - p
	return point_s(lane, s) + normal_s(lane, s) * lat


## Nearest polyline distance s (blue frame) for an arbitrary point.
func project_s(lane: String, pos: Vector2) -> float:
	var pts: Array = lane_pts[lane]
	var cum: Array = lane_cum[lane]
	var best_s := 0.0
	var best_d := INF
	for i in range(1, pts.size()):
		var a: Vector2 = pts[i - 1]
		var b: Vector2 = pts[i]
		var ab := b - a
		var l2 := ab.length_squared()
		var t := 0.0 if l2 <= 0.0 else clampf((pos - a).dot(ab) / l2, 0.0, 1.0)
		var q := a + ab * t
		var d := q.distance_squared_to(pos)
		if d < best_d:
			best_d = d
			best_s = float(cum[i - 1]) + sqrt(l2) * t
	return best_s


func progress_of(lane: String, team: int, pos: Vector2) -> float:
	var s := project_s(lane, pos)
	return s if team == 0 else length(lane) - s


func _river_cross(pos: Vector2) -> float:
	var d := (river_b - river_a).normalized()
	var o := pos - river_a
	return d.x * o.y - d.y * o.x


## Signed distance helper: 0 = Blue's side of the river (the side holding the Blue base), 1 = Red's.
func side_of(pos: Vector2) -> int:
	return 0 if signf(_river_cross(pos)) == signf(_river_cross(base_pos[0])) else 1


func river_distance(pos: Vector2) -> float:
	return absf(_river_cross(pos))


## Next waypoint for free movement: units must cross the river at a bridge/ford.
func next_waypoint(from: Vector2, to: Vector2) -> Vector2:
	if river_distance(from) < 30.0 or river_distance(to) < 30.0 or side_of(from) == side_of(to):
		return to
	var best: Vector2 = to
	var best_d := INF
	for b in bridges:
		var c: Vector2 = b["pos"]
		var d := from.distance_to(c) + c.distance_to(to)
		if d < best_d:
			best_d = d
			best = c
	return best


func bridge_lane_index(lane: String) -> int:
	for i in bridges.size():
		if bridges[i]["lane"] == lane:
			return i
	return -1
