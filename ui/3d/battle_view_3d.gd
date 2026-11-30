class_name BattleView3D
extends Control
## 3D isometric battlefield renderer (Node3D + Camera3D inside a SubViewport).
## Drop-in replacement for the 2D MapView API used by BattleScreen:
##   sim, my_team, target_mode, target_radius, selected_hero_uid, show_zones, hover_world,
##   world_clicked(world_pos, button), add_fx(), pick_unit(), pick_bridge(), pick_pin().
## Reads the headless RDSim only; never mutates it.
##
## Camera: angled perspective looking across the diagonal from Blue (bottom-left) to Red (top-right).
## Controls: mouse wheel = zoom, middle-drag or W/A/S/D/arrows = pan, Q/E = rotate, R = reset view.

signal world_clicked(world_pos: Vector2, button: int)

const MODEL_SCALE := {"hero": 0.40, "creep": 0.22, "tower": 0.30, "base": 0.36, "jungle": 0.32, "boss": 0.38}
const TOP_H := {"hero": 0.80, "creep": 0.32, "tower": 1.30, "base": 1.85, "jungle": 0.48, "boss": 1.42}

var sim: RDSim
var my_team: int = 0
var preview_lineup: Dictionary = {}
var target_mode: String = ""
var target_radius: float = 0.0
var selected_hero_uid: int = -1
var hover_world: Vector2 = Vector2.ZERO
var show_zones: bool = true
var fx: Array = []                  # overlay text fx [{pos3, text, color, t, ttl, size}]

var container: SubViewportContainer
var vp: SubViewport
var world: Node3D
var cam: Camera3D
var map3d: WorldMap3D
var overlay: Control
var units := {}                     # uid -> {holder, model, ring, last_attack, last_cast, pos2, kind}
var pins := [[], []]
var marks := {}
var anchors := {}
var chain_fx: Array = []
var target_fx: Array = []
var hover_ring: MeshInstance3D
var sel_ring: MeshInstance3D
var scenes := {}
var cam_yaw := 0.0
var cam_pitch := deg_to_rad(50.0)
var cam_dist := 16.0
var cam_target := Vector3.ZERO
var default_dist := 16.0
var _fitted := false
var _drag := false
var _time := 0.0
var last_click_screen := Vector2(-1, -1)
## Pin <-> Backrow linking: hover_pin is what the mouse is over on the map; highlight_pin is the
## (team, slot) the HUD wants emphasised (set by BattleScreen from map OR Backrow hover).
var hover_pin := Vector2i(-1, -1)
var highlight_pin := Vector2i(-1, -1)
## Tutorial hints (no effect when -1).
var tutorial_bridge: int = -1
var tutorial_hero_uid: int = -1
## Structure preview: the tower/base under the mouse, and which siege card is being aimed (if any).
var hover_structure_uid: int = -1
var structure_card: String = ""
## Title-screen backdrop: slow orbit, no camera keys, no overlay text.
var showcase: bool = false
## FX budget: many events at 4x must not pile up (text over the hand, too many lights on web).
const MAX_TEXT_FX := 32
const MAX_BURSTS := 16
const MAX_LIT_BURSTS := 5
var active_bursts: int = 0
var _shake: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	container = SubViewportContainer.new()
	container.stretch = true
	container.set_anchors_preset(Control.PRESET_FULL_RECT)
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(container)
	vp = SubViewport.new()
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	# FXAA / SSAO exist only in Forward+ / Mobile; the web build runs the Compatibility renderer.
	if RenderingServer.get_current_rendering_method() != "gl_compatibility":
		vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	vp.handle_input_locally = false
	container.add_child(vp)
	world = Node3D.new()
	vp.add_child(world)
	_build_environment()
	map3d = WorldMap3D.new()
	world.add_child(map3d)
	map3d.build(sim.map)
	cam = Camera3D.new()
	cam.fov = 38.0
	cam.near = 0.05
	cam.far = 120.0
	world.add_child(cam)
	var d: Vector2 = (sim.map.base_pos[1] - sim.map.base_pos[0]).normalized()
	cam_yaw = atan2(-d.x, -d.y)   # look from Blue base toward Red base
	_apply_camera()
	_build_pins()
	hover_ring = _ring_node(1.0, Color(1, 0.7, 0.3), 0.75)
	hover_ring.visible = false
	sel_ring = _ring_node(0.22, Color(1, 1, 1), 0.9)
	sel_ring.visible = false
	var vignette := ColorRect.new()
	vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = "shader_type canvas_item;\nvoid fragment(){ vec2 uv = UV - 0.5; float v = smoothstep(0.32, 0.78, length(uv * vec2(1.0, 1.15))); COLOR = vec4(0.0, 0.0, 0.02, v * 0.6); }"
	sm.shader = sh
	vignette.material = sm
	add_child(vignette)
	overlay = Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.draw.connect(_draw_overlay)
	add_child(overlay)


func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.02, 0.035, 0.05)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.42, 0.48, 0.62)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.05
	env.glow_enabled = true
	env.glow_intensity = 0.85
	env.glow_bloom = 0.06
	env.glow_hdr_threshold = 0.85
	env.ssao_enabled = true
	env.ssao_radius = 0.6
	env.ssao_intensity = 1.6
	env.fog_enabled = true
	env.fog_light_color = Color(0.05, 0.09, 0.12)
	env.fog_density = 0.008
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.1
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.92, 0.82)
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 30.0
	sun.rotation = Vector3(deg_to_rad(-55.0), deg_to_rad(-35.0), 0.0)
	world.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.light_color = Color(0.45, 0.6, 1.0)
	fill.light_energy = 0.25
	fill.rotation = Vector3(deg_to_rad(-30.0), deg_to_rad(150.0), 0.0)
	world.add_child(fill)


# ================================================================== camera

func _apply_camera() -> void:
	var fwd := Vector3(-sin(cam_yaw), 0.0, -cos(cam_yaw))
	cam.position = cam_target - fwd * cos(cam_pitch) * cam_dist + Vector3.UP * sin(cam_pitch) * cam_dist
	cam.look_at(cam_target, Vector3.UP)


func _fit_camera() -> void:
	# Analytic frustum fit (independent of when the SubViewport finishes resizing).
	# frame the playable content (lanes + bases), not the empty map corners
	var corners: Array = []
	for ln in sim.map.lane_names:
		for p in sim.map.lane_pts[ln]:
			corners.append(map3d.to3(p, 0.0))
	var aspect := size.x / maxf(1.0, size.y)
	var tv := tan(deg_to_rad(cam.fov) * 0.5)
	var lo := 3.0
	var hi := 80.0
	for i in 30:
		cam_dist = (lo + hi) * 0.5
		_apply_camera()
		var inv := cam.transform.affine_inverse()
		var ok := true
		for c in corners:
			var l: Vector3 = inv * c
			if l.z > -0.1 or absf(l.x) / -l.z > tv * aspect * 0.97 or absf(l.y) / -l.z > tv * 0.95:
				ok = false
				break
		if ok:
			hi = cam_dist
		else:
			lo = cam_dist
	cam_dist = hi
	default_dist = hi
	_apply_camera()


func _camera_input(delta: float) -> void:
	var pan := Vector2.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		pan.y -= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		pan.y += 1
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		pan.x -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		pan.x += 1
	if Input.is_key_pressed(KEY_Q):
		cam_yaw += 1.2 * delta
	if Input.is_key_pressed(KEY_E):
		cam_yaw -= 1.2 * delta
	if Input.is_key_pressed(KEY_R):
		reset_camera()
	if pan != Vector2.ZERO:
		_pan(pan * delta * cam_dist * 0.6)
	_apply_camera()


func _pan(v: Vector2) -> void:
	var fwd := Vector3(-sin(cam_yaw), 0.0, -cos(cam_yaw))
	var right := Vector3(cos(cam_yaw), 0.0, -sin(cam_yaw))
	cam_target += right * v.x - fwd * v.y
	cam_target.x = clampf(cam_target.x, -8.0, 8.0)
	cam_target.z = clampf(cam_target.z, -5.0, 5.0)


func reset_camera() -> void:
	var d: Vector2 = (sim.map.base_pos[1] - sim.map.base_pos[0]).normalized()
	cam_yaw = atan2(-d.x, -d.y)
	cam_target = Vector3.ZERO
	cam_dist = default_dist


# ================================================================== input / picking

func screen_to_world(sp: Vector2) -> Vector2:
	var o := cam.project_ray_origin(sp)
	var dir := cam.project_ray_normal(sp)
	if absf(dir.y) < 0.0001:
		return hover_world
	var t := (WorldMap3D.LANE_Y - o.y) / dir.y
	return map3d.to2(o + dir * t)


func world_to_screen(p: Vector2, y: float = 0.0) -> Vector2:
	return cam.unproject_position(map3d.to3(p, y))


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		hover_world = screen_to_world(event.position)
		hover_pin = pin_at_screen(event.position)
		hover_structure_uid = structure_at_screen(event.position)
		if _drag:
			_pan(Vector2(-event.relative.x, -event.relative.y) * cam_dist * 0.0012)
			_apply_camera()
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			cam_dist = clampf(cam_dist * 0.9, 3.0, default_dist * 1.25)
			_apply_camera()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			cam_dist = clampf(cam_dist * 1.1, 3.0, default_dist * 1.25)
			_apply_camera()
		elif event.button_index == MOUSE_BUTTON_MIDDLE:
			_drag = event.pressed
		elif event.pressed:
			last_click_screen = event.position
			world_clicked.emit(screen_to_world(event.position), event.button_index)
			last_click_screen = Vector2(-1, -1)
		accept_event()


func _unit_screen(u: RDUnit) -> Vector2:
	var rec = units.get(u.uid)
	var h: float = TOP_H.get(u.kind, 0.4) * 0.55
	var base3: Vector3 = rec["holder"].position if rec else map3d.to3(u.pos)
	return cam.unproject_position(base3 + Vector3(0, h, 0))


## Screen-space pick when the click came from the mouse, world-space fallback otherwise.
func pick_unit(world_pos: Vector2, filter: Callable, max_dist: float = 34.0) -> RDUnit:
	var best: RDUnit = null
	var screen := last_click_screen.x >= 0.0
	var best_d := 30.0 if screen else max_dist
	for u in sim.units:
		if not u.alive or u.mode == "bench" or not filter.call(u):
			continue
		var d: float
		if screen:
			var reach := 44.0 if u.is_structure() or u.kind == "boss" else 30.0
			d = _unit_screen(u).distance_to(last_click_screen) - (reach - 30.0)
		else:
			d = u.pos.distance_to(world_pos) - u.radius
		if d < best_d:
			best_d = d
			best = u
	return best


func pick_bridge(world_pos: Vector2) -> int:
	var best := -1
	var best_d := 90.0
	for i in sim.map.bridges.size():
		var d := (sim.map.bridges[i]["pos"] as Vector2).distance_to(world_pos)
		if d < best_d:
			best_d = d
			best = i
	return best


func river_normal(team: int) -> Vector2:
	var d := (sim.map.river_b - sim.map.river_a).normalized()
	var n := Vector2(-d.y, d.x)
	if sim.map.side_of(sim.map.bridges[2]["pos"] + n * 40.0) != team:
		n = -n
	return n


func pin_pos(team: int, bridge: int) -> Vector2:
	var b: Vector2 = sim.map.bridges[bridge]["pos"]
	var d := (sim.map.river_b - sim.map.river_a).normalized()
	return b + river_normal(team) * 62.0 - d * 30.0


func structure_at_screen(sp: Vector2) -> int:
	var best := -1
	var best_d := 46.0
	for u in sim.units:
		if not u.alive or not u.is_structure():
			continue
		var d := _unit_screen(u).distance_to(sp)
		if d < best_d:
			best_d = d
			best = u.uid
	return best


func pin_screen(team: int, slot: int) -> Vector2:
	var tr = sim.players[team].backrow[slot]
	if tr == null:
		return Vector2(-9999, -9999)
	return world_to_screen(pin_pos(team, int(tr["bridge"])), 0.42)


## (team, slot) of the pin under a screen point, or (-1, -1).
func pin_at_screen(sp: Vector2) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d := 30.0
	for team in 2:
		for slot in sim.players[team].backrow.size():
			if sim.players[team].backrow[slot] == null:
				continue
			var d := pin_screen(team, slot).distance_to(sp)
			if d < best_d:
				best_d = d
				best = Vector2i(team, slot)
	return best


func pick_pin(world_pos: Vector2, team: int) -> int:
	var pl: RDPlayer = sim.players[team]
	var best := -1
	var screen := last_click_screen.x >= 0.0
	var best_d := 36.0 if screen else 40.0
	for slot in pl.backrow.size():
		var tr = pl.backrow[slot]
		if tr == null:
			continue
		var pp := pin_pos(team, int(tr["bridge"]))
		var d := world_to_screen(pp, 0.42).distance_to(last_click_screen) if screen else pp.distance_to(world_pos)
		if d < best_d:
			best_d = d
			best = slot
	return best


# ================================================================== fx API (shared with MapView)

func add_fx(pos: Vector2, txt: String, col: Color, ttl: float = 1.4, sz: int = 18, kind: String = "text", radius: float = 0.0) -> void:
	if kind == "ring":
		_burst_ring(map3d.to3(pos, 0.06), maxf(radius, 30.0) * WorldMap3D.S, col, ttl)
		return
	if kind == "shatter":
		_shatter(map3d.to3(pos, 0.25), col)
		return
	if kind == "pillar":
		_pillar(map3d.to3(pos, 0.0), col, ttl)
		return
	while fx.size() >= MAX_TEXT_FX:
		fx.remove_at(0)
	fx.append({"pos3": map3d.to3(pos, 0.7), "text": txt, "color": col, "t": 0.0, "ttl": ttl, "size": sz})


func shake(amount: float) -> void:
	_shake = maxf(_shake, amount)


## Breaker: the face-down card breaks into shards (different from a trap's gold ring).
func _shatter(p: Vector3, col: Color) -> void:
	if active_bursts >= MAX_BURSTS:
		return
	active_bursts += 1
	var tw := create_tween().set_parallel(true)
	var nodes: Array = []
	for k in 8:
		var a := k * TAU / 8.0 + 0.3
		var shard := MeshKit.mi(MeshKit.box(Vector3(0.10, 0.02, 0.16)), MeshKit.glow(col, 2.5, 0.95))
		shard.position = p
		shard.rotation = Vector3(randf() * 3.0, a, randf() * 3.0)
		world.add_child(shard)
		nodes.append(shard)
		var to := p + Vector3(cos(a) * 0.55, 0.35 + 0.25 * (k % 3), sin(a) * 0.55)
		tw.tween_property(shard, "position", to, 0.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(shard, "rotation", shard.rotation + Vector3(4, 2, 3), 0.7)
		tw.tween_property(shard.material_override, "albedo_color:a", 0.0, 0.8)
	var flash := _ring_node(0.32, col, 0.9)
	flash.position = p
	nodes.append(flash)
	tw.tween_property(flash, "scale", Vector3.ONE * 2.2, 0.35)
	tw.tween_property(flash.material_override, "albedo_color:a", 0.0, 0.4)
	tw.chain().tween_callback(func():
		active_bursts -= 1
		for n in nodes:
			(n as Node).queue_free())


## Trap springs: a short column of light on the crossing.
func _pillar(p: Vector3, col: Color, ttl: float) -> void:
	if active_bursts >= MAX_BURSTS:
		return
	active_bursts += 1
	var beam := MeshKit.mi(MeshKit.cyl(0.22, 0.30, 2.2, 20), MeshKit.glow(col, 3.0, 0.55))
	beam.position = p + Vector3(0, 1.1, 0)
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(beam)
	beam.scale = Vector3(0.3, 0.2, 0.3)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(beam, "scale", Vector3(1.0, 1.0, 1.0), ttl * 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(beam.material_override, "albedo_color:a", 0.0, ttl).set_delay(ttl * 0.2)
	tw.chain().tween_callback(func(): active_bursts -= 1; beam.queue_free())


func _ring_node(radius: float, col: Color, alpha: float) -> MeshInstance3D:
	var r := MeshKit.mi(MeshKit.torus(radius * 0.92, radius, 48), MeshKit.glow(col, 3.0, alpha))
	r.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(r)
	return r


func _burst_ring(p: Vector3, radius: float, col: Color, ttl: float) -> void:
	if active_bursts >= MAX_BURSTS:
		return
	active_bursts += 1
	var r := _ring_node(radius, col, 0.9)
	r.position = p
	r.scale = Vector3.ONE * 0.4
	var disc := MeshKit.mi(MeshKit.cyl(radius, radius, 0.01, 40), MeshKit.glow(col, 1.5, 0.35))
	disc.position = p
	world.add_child(disc)
	var light: OmniLight3D = null
	if active_bursts <= MAX_LIT_BURSTS:
		light = OmniLight3D.new()
		light.light_color = col
		light.light_energy = 3.0
		light.omni_range = radius * 2.5
		light.position = p + Vector3(0, 0.3, 0)
		world.add_child(light)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(r, "scale", Vector3.ONE * 1.15, ttl * 0.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(r.material_override, "albedo_color:a", 0.0, ttl)
	tw.tween_property(disc.material_override, "albedo_color:a", 0.0, ttl * 0.5)
	if light:
		tw.tween_property(light, "light_energy", 0.0, ttl * 0.7)
	tw.chain().tween_callback(func():
		active_bursts -= 1
		r.queue_free()
		disc.queue_free()
		if light:
			light.queue_free())


func _phase_flash(p: Vector3) -> void:
	var col := Color(0.4, 0.95, 1.0)
	var beam := MeshKit.mi(MeshKit.cyl(0.10, 0.16, 1.4, 16), MeshKit.glow(col, 3.5, 0.6))
	beam.position = p + Vector3(0, 0.7, 0)
	world.add_child(beam)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(beam, "scale", Vector3(0.2, 1.4, 0.2), 0.6)
	tw.tween_property(beam.material_override, "albedo_color:a", 0.0, 0.6)
	tw.chain().tween_callback(beam.queue_free)
	_burst_ring(p + Vector3(0, 0.04, 0), 0.28, col, 0.6)


# ================================================================== per-frame sync

func _process(delta: float) -> void:
	if sim == null or vp == null:
		return
	_time += delta
	if not _fitted and size.x > 100.0:
		_fitted = true
		_fit_camera()
	if _shake > 0.0:
		_shake = maxf(0.0, _shake - delta * 2.2)
		_apply_camera()
		cam.position += Vector3(randf_range(-1, 1), randf_range(-0.5, 0.5), randf_range(-1, 1)) * _shake * 0.12
	if showcase:
		cam_yaw += 0.035 * delta
		cam_dist = default_dist * 0.66
		cam_target = Vector3(0.0, 0.0, 0.6)
		_apply_camera()
	elif has_focus() or get_viewport().gui_get_focus_owner() == null:
		_camera_input(delta)
	_sync_units(delta)
	_sync_pins()
	_sync_marks_anchors()
	_sync_chain_and_targeting()
	for i in range(fx.size() - 1, -1, -1):
		fx[i]["t"] = float(fx[i]["t"]) + delta
		if float(fx[i]["t"]) >= float(fx[i]["ttl"]):
			fx.remove_at(i)
	overlay.queue_redraw()


## Drop every unit model (used when the backdrop swaps to a fresh sim).
func reset_units() -> void:
	for uid in units.keys():
		(units[uid]["holder"] as Node3D).queue_free()
	units.clear()
	fx.clear()


func _scene_for(u: RDUnit) -> PackedScene:
	var path := ""
	match u.kind:
		"hero":
			path = "res://scenes/models/hero_%s.tscn" % u.def_id
		"creep":
			path = "res://scenes/models/creep_%s.tscn" % u.def_id
		"tower":
			path = "res://scenes/models/tower.tscn"
		"base":
			path = "res://scenes/models/base.tscn"
		"jungle":
			path = "res://scenes/models/jungle_beast.tscn"
		"boss":
			path = "res://scenes/models/boss_golem.tscn"
	if not scenes.has(path):
		scenes[path] = load(path)
	return scenes[path]


func _make_unit(u: RDUnit) -> Dictionary:
	var holder := Node3D.new()
	world.add_child(holder)
	var model: Node3D = _scene_for(u).instantiate()
	model.scale = Vector3.ONE * float(MODEL_SCALE.get(u.kind, 0.25))
	holder.add_child(model)
	if u.team < 2 and model.has_method("set_team_color"):
		model.set_team_color(UIKit.team_color(u.team))
	for ln in ["CrystalLight"]:
		var l := model.find_child(ln, true, false) as OmniLight3D
		if l:
			l.light_color = UIKit.team_color(u.team)
	var ring: MeshInstance3D = null
	if u.kind == "hero":
		ring = MeshKit.mi(MeshKit.torus(0.17, 0.22, 32), MeshKit.glow(UIKit.team_color(u.team), 2.2, 0.85))
		ring.position.y = 0.012
		holder.add_child(ring)
	var bubble: MeshInstance3D = null
	var root_ring: MeshInstance3D = null
	if u.kind == "hero":
		bubble = MeshKit.mi(MeshKit.sphere(0.34, 0.62, 20), MeshKit.glow(Color(0.75, 0.92, 1.0), 1.2, 0.22))
		bubble.position.y = 0.30
		bubble.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bubble.visible = false
		holder.add_child(bubble)
		root_ring = MeshKit.mi(MeshKit.torus(0.20, 0.27, 24), MeshKit.glow(Color(0.35, 0.95, 0.45), 2.5, 0.9))
		root_ring.position.y = 0.03
		root_ring.visible = false
		holder.add_child(root_ring)
	holder.position = _unit_pos3(u)
	return {"holder": holder, "model": model, "ring": ring, "last_attack": u.last_attack_time, "last_cast": u.last_cast_time,
		"pos2": u.pos, "kind": u.kind, "yaw": 0.0, "rubble": null, "bubble": bubble, "root": root_ring}


func _unit_pos3(u: RDUnit) -> Vector3:
	var on_lane := u.mode == "lane" or u.is_structure() or (u.kind == "hero" and map3d.near_lane_bridge(u.pos) and map3d.unit_height(u.pos, true) > WorldMap3D.LANE_Y)
	var y := map3d.unit_height(u.pos, on_lane)
	if u.is_structure():
		y = 0.0
	return map3d.to3(u.pos, y)


func _sync_units(delta: float) -> void:
	var seen := {}
	var t := sim.game_time
	for u in sim.units:
		if u.mode == "bench":
			continue
		seen[u.uid] = true
		var rec = units.get(u.uid)
		if rec == null:
			if not u.alive:
				continue
			rec = _make_unit(u)
			units[u.uid] = rec
		var holder: Node3D = rec["holder"]
		var model: Node3D = rec["model"]
		if u.is_structure():
			holder.visible = true
			if not u.alive and rec["rubble"] == null:
				model.visible = false
				rec["rubble"] = _rubble(holder, u.kind == "base")
			continue
		holder.visible = u.alive
		if not u.alive:
			rec["pos2"] = u.pos
			continue
		if rec.get("bubble") != null:
			(rec["bubble"] as Node3D).visible = u.shield_total() > 0.5
			var rr: Node3D = rec["root"]
			rr.visible = u.root_until > t
			if rr.visible:
				rr.rotation.y += delta * 2.0
		var target := _unit_pos3(u)
		var jumped: bool = u.kind == "hero" and (rec["pos2"] as Vector2).distance_to(u.pos) > 110.0
		var prev := holder.position
		if jumped:
			_phase_flash(prev)
			_phase_flash(target)
			holder.position = target
		else:
			holder.position = holder.position.lerp(target, 1.0 - exp(-14.0 * delta))
		var mv := holder.position - prev
		var moving := Vector2(mv.x, mv.z).length() > 0.0015 * maxf(0.2, delta * 60.0) * 0.5
		if model.get("moving") != null:
			model.set("moving", moving)
		var face := Vector2.ZERO
		if t - u.last_attack_time < 0.45:
			var tp := map3d.to3(u.last_attack_pos)
			face = Vector2(tp.x - holder.position.x, tp.z - holder.position.z)
		elif moving:
			face = Vector2(mv.x, mv.z)
		if face.length() > 0.0001:
			var want := atan2(-face.x, -face.y)
			rec["yaw"] = lerp_angle(float(rec["yaw"]), want, 1.0 - exp(-12.0 * delta))
			model.rotation.y = float(rec["yaw"])
		if u.last_attack_time != float(rec["last_attack"]):
			rec["last_attack"] = u.last_attack_time
			if model.has_method("play_attack"):
				model.play_attack()
		if u.last_cast_time != float(rec["last_cast"]):
			rec["last_cast"] = u.last_cast_time
			if model.has_method("play_cast"):
				model.play_cast()
			var hc := Color(String(sim.data.heroes[u.def_id]["color"])) if u.kind == "hero" else UIKit.PURPLE
			_burst_ring(holder.position + Vector3(0, 0.03, 0), 0.35, hc, 0.5)
		rec["pos2"] = u.pos
	for uid in units.keys():
		if not seen.has(uid):
			(units[uid]["holder"] as Node3D).queue_free()
			units.erase(uid)
	# selection ring
	var su := sim.unit(selected_hero_uid)
	sel_ring.visible = su != null and su.alive and units.has(selected_hero_uid)
	if sel_ring.visible:
		sel_ring.position = (units[selected_hero_uid]["holder"] as Node3D).position + Vector3(0, 0.02, 0)


func _rubble(parent: Node3D, big: bool) -> Node3D:
	var r := Node3D.new()
	parent.add_child(r)
	var m := MeshKit.mat(Color(0.25, 0.24, 0.26), 0.95)
	var rng := RDRng.new(parent.get_instance_id() % 997 + 1)
	for i in (9 if big else 6):
		var s := rng.range_f(0.06, 0.14) * (1.6 if big else 1.0)
		MeshKit.add(r, MeshKit.box(Vector3(s, s * 0.7, s)), m, Vector3(rng.range_f(-0.25, 0.25), s * 0.3, rng.range_f(-0.25, 0.25)) * (1.6 if big else 1.0),
			Vector3(rng.range_f(0, 40), rng.range_f(0, 90), rng.range_f(0, 40)))
	var smoke := OmniLight3D.new()
	smoke.light_color = Color(1.0, 0.4, 0.15)
	smoke.light_energy = 0.6
	smoke.omni_range = 0.8
	smoke.position.y = 0.15
	r.add_child(smoke)
	return r


# ------------------------------------------------------------------ trap pins

func _build_pins() -> void:
	for team in 2:
		for slot in sim.players[team].backrow.size():
			var root := Node3D.new()
			world.add_child(root)
			var col := UIKit.team_color(team)
			var m := MeshKit.glow(col, 2.6, 0.95)
			var gem := MeshKit.crystal(root, "Gem", 0.075, 0.24, m)
			gem.position.y = 0.42
			var stem := MeshKit.mi(MeshKit.cyl(0.006, 0.006, 0.36, 4), MeshKit.glow(col, 1.5, 0.6))
			stem.position.y = 0.18
			root.add_child(stem)
			var tether := MeshKit.mi(MeshKit.cyl(0.004, 0.004, 1.0, 4), MeshKit.glow(col, 1.2, 0.45))
			root.add_child(tether)
			var base := MeshKit.mi(MeshKit.torus(0.05, 0.07, 20), MeshKit.glow(col, 2.0, 0.8))
			base.position.y = 0.02
			root.add_child(base)
			root.visible = false
			pins[team].append({"root": root, "gem": gem, "mat": m, "tether": tether, "col": col})


func _sync_pins() -> void:
	for team in 2:
		var pl: RDPlayer = sim.players[team]
		for slot in pl.backrow.size():
			var p: Dictionary = pins[team][slot]
			var tr = pl.backrow[slot]
			var root: Node3D = p["root"]
			root.visible = tr != null
			if tr == null:
				continue
			var b := int(tr["bridge"])
			var pp := pin_pos(team, b)
			root.position = map3d.to3(pp, 0.0)
			var gem: Node3D = p["gem"]
			gem.position.y = 0.42 + sin(_time * 2.4 + slot) * 0.03
			gem.rotation.y = _time * 1.4
			var col: Color = p["col"]
			if tr["state"] == "activated":
				col = Color(1, 0.9, 0.3) if fmod(_time, 0.3) < 0.15 else p["col"]
			var m: StandardMaterial3D = p["mat"]
			m.albedo_color = Color(col, 0.95)
			m.emission = col
			var hl := highlight_pin == Vector2i(team, slot)
			m.emission_energy_multiplier = 3.5 if (target_mode == "enemy_backrow" and team != my_team) else 2.6
			if hl:
				m.emission_energy_multiplier = 5.0
			gem.scale = Vector3.ONE * (1.6 if hl else 1.0)
			# tether from pin base to the bridge deck
			var bridge3 := map3d.to3(sim.map.bridges[b]["pos"], 0.1) - root.position
			var tether: MeshInstance3D = p["tether"]
			var len := bridge3.length()
			tether.position = bridge3 * 0.5 + Vector3(0, 0.05, 0)
			tether.scale = Vector3(1, len, 1)
			if len > 0.001:
				var up := bridge3.normalized()
				var side := up.cross(Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
				tether.basis = Basis(side, up, side.cross(up)).scaled(Vector3(1, len, 1))


# ------------------------------------------------------------------ marks, anchors, chain + targeting visuals

func _sync_marks_anchors() -> void:
	var t := sim.game_time
	for u in sim.units:
		if u.is_structure():
			var on: bool = u.alive and u.marked_until > t
			if on and not marks.has(u.uid):
				marks[u.uid] = _sigil()
			if marks.has(u.uid):
				var s: Node3D = marks[u.uid]
				s.visible = on
				if on and units.has(u.uid):
					s.position = (units[u.uid]["holder"] as Node3D).position + Vector3(0, float(TOP_H[u.kind]) + 0.32, 0)
					s.rotation.y = _time * 1.8
		elif u.kind == "hero":
			var on2: bool = u.alive and u.anchored_until > t
			if on2 and not anchors.has(u.uid):
				anchors[u.uid] = _chains()
			if anchors.has(u.uid):
				var c: Node3D = anchors[u.uid]
				c.visible = on2
				if on2 and units.has(u.uid):
					c.position = (units[u.uid]["holder"] as Node3D).position
					c.get_child(0).rotation.y = _time * 2.5


func _sigil() -> Node3D:
	var s := Node3D.new()
	world.add_child(s)
	var m := MeshKit.glow(Color(1.0, 0.25, 0.2), 3.0, 0.9)
	var ring := MeshKit.mi(MeshKit.torus(0.13, 0.16, 32), m, Vector3.ZERO, Vector3(90, 0, 0))
	s.add_child(ring)
	s.add_child(MeshKit.mi(MeshKit.box(Vector3(0.24, 0.03, 0.02)), m, Vector3.ZERO, Vector3(0, 0, 45)))
	s.add_child(MeshKit.mi(MeshKit.box(Vector3(0.24, 0.03, 0.02)), m, Vector3.ZERO, Vector3(0, 0, -45)))
	var l := OmniLight3D.new()
	l.light_color = Color(1, 0.3, 0.2)
	l.light_energy = 1.5
	l.omni_range = 0.9
	s.add_child(l)
	return s


func _chains() -> Node3D:
	var c := Node3D.new()
	world.add_child(c)
	var m := MeshKit.glow(Color(0.65, 0.8, 1.0), 2.2, 0.95)
	var spin := Node3D.new()
	c.add_child(spin)
	for i in 8:
		var a := TAU * i / 8.0
		var link := MeshKit.mi(MeshKit.torus(0.018, 0.03, 10), m, Vector3(cos(a) * 0.17, 0.26, sin(a) * 0.17), Vector3(90, rad_to_deg(-a), 0))
		spin.add_child(link)
	for i in 3:
		var a := TAU * i / 3.0 + 0.4
		var foot := Vector3(cos(a) * 0.32, 0.0, sin(a) * 0.32)
		var top := Vector3(cos(a) * 0.17, 0.26, sin(a) * 0.17)
		var d := top - foot
		var bar := MeshKit.mi(MeshKit.cyl(0.008, 0.008, d.length(), 4), m)
		bar.position = (top + foot) * 0.5
		var up := d.normalized()
		var side := up.cross(Vector3.RIGHT).normalized()
		bar.basis = Basis(side, up, side.cross(up))
		c.add_child(bar)
		c.add_child(MeshKit.mi(MeshKit.cyl(0.03, 0.04, 0.03, 6), m, foot))
	return c


func _sync_chain_and_targeting() -> void:
	# chain link targets
	var want: Array = []
	for l in sim.cards.chain:
		var col := UIKit.team_color(int(l["owner"]))
		var tgt: Dictionary = l["target"]
		if tgt.has("pos"):
			want.append([map3d.to3(tgt["pos"], 0.06), float(sim.data.cards[l["card_id"]].get("radius", 100)) * WorldMap3D.S, col])
		elif tgt.has("hero") and int(tgt["hero"]) >= 0 and units.has(int(tgt["hero"])):
			want.append([(units[int(tgt["hero"])]["holder"] as Node3D).position + Vector3(0, 0.03, 0), 0.24, col])
		elif tgt.has("unit") and units.has(int(tgt["unit"])):
			want.append([(units[int(tgt["unit"])]["holder"] as Node3D).position + Vector3(0, 0.03, 0), 0.5, col])
		if int(l["bridge"]) >= 0:
			want.append([map3d.to3(sim.map.bridges[int(l["bridge"])]["pos"], 0.12), sim.map.bridge_radius * WorldMap3D.S, Color(1, 0.9, 0.3)])
	_pool(chain_fx, want, true)
	# targeting helpers
	var tw: Array = []
	match target_mode:
		"bridge":
			var free: Array = sim.cards.free_bridges(my_team)
			for i in sim.map.bridges.size():
				tw.append([map3d.to3(sim.map.bridges[i]["pos"], 0.12), (sim.map.bridge_radius + 6.0) * WorldMap3D.S, Color(0.3, 1.0, 0.5) if i in free else Color(1, 0.3, 0.3)])
		"ally_hero", "enemy_hero":
			var team := my_team if target_mode == "ally_hero" else 1 - my_team
			for uid in sim.combat.heroes[team]:
				if sim.unit_by_id[uid].alive and units.has(uid):
					tw.append([(units[uid]["holder"] as Node3D).position + Vector3(0, 0.02, 0), 0.24, Color(0.4, 1.0, 0.6)])
		"enemy_structure":
			for u in sim.units:
				if u.alive and u.is_structure() and u.team != my_team and (u.kind == "tower" or sim.combat.base_vulnerable(u.team)) and units.has(u.uid):
					tw.append([(units[u.uid]["holder"] as Node3D).position + Vector3(0, 0.02, 0), 0.5, Color(1, 0.4, 0.3)])
	if tutorial_bridge >= 0:
		tw.append([map3d.to3(sim.map.bridges[tutorial_bridge]["pos"], 0.14), (sim.map.bridge_radius + 14.0 + sin(_time * 5.0) * 6.0) * WorldMap3D.S, Color(1.0, 0.85, 0.25)])
	if tutorial_hero_uid >= 0 and units.has(tutorial_hero_uid) and sim.unit(tutorial_hero_uid).alive:
		tw.append([(units[tutorial_hero_uid]["holder"] as Node3D).position + Vector3(0, 0.02, 0), 0.30 + sin(_time * 5.0) * 0.03, Color(1.0, 0.85, 0.25)])
	_pool(target_fx, tw, false)
	hover_ring.visible = target_mode == "area"
	if hover_ring.visible:
		hover_ring.position = map3d.to3(hover_world, 0.07)
		hover_ring.scale = Vector3.ONE * maxf(0.1, target_radius * WorldMap3D.S)


func _pool(pool: Array, want: Array, fill: bool) -> void:
	while pool.size() < want.size():
		var r := _ring_node(1.0, Color.WHITE, 0.9)
		var disc: MeshInstance3D = null
		if fill:
			disc = MeshKit.mi(MeshKit.cyl(1.0, 1.0, 0.008, 40), MeshKit.glow(Color.WHITE, 1.2, 0.18))
			world.add_child(disc)
		pool.append({"ring": r, "disc": disc})
	for i in pool.size():
		var e: Dictionary = pool[i]
		var r: MeshInstance3D = e["ring"]
		var disc: MeshInstance3D = e["disc"]
		var on := i < want.size()
		r.visible = on
		if disc:
			disc.visible = on
		if not on:
			continue
		var w: Array = want[i]
		var pulse := 1.0 + 0.05 * sin(_time * 6.0)
		r.position = w[0]
		r.scale = Vector3.ONE * float(w[1]) * pulse
		var m: StandardMaterial3D = r.material_override
		m.albedo_color = Color(w[2], 0.9)
		m.emission = w[2]
		if disc:
			disc.position = w[0]
			disc.scale = Vector3(float(w[1]), 1, float(w[1]))
			var dm: StandardMaterial3D = disc.material_override
			dm.albedo_color = Color(w[2], 0.16 + 0.06 * sin(_time * 5.0))
			dm.emission = w[2]


# ================================================================== 2D overlay (projected bars / labels)

func _draw_overlay() -> void:
	if sim == null or cam == null or showcase:
		return
	var o := overlay
	var t := sim.game_time
	for u in sim.units:
		if not u.alive or u.mode == "bench" or not units.has(u.uid):
			continue
		var holder: Node3D = units[u.uid]["holder"]
		var top3 := holder.position + Vector3(0, float(TOP_H.get(u.kind, 0.4)), 0)
		if cam.is_position_behind(top3):
			continue
		var p := cam.unproject_position(top3)
		if p.x < -40 or p.y < -40 or p.x > size.x + 40 or p.y > size.y + 40:
			continue
		var own: bool = u.team == my_team
		var hpc := UIKit.HP_GREEN if own else (UIKit.NEUTRAL if u.team == 2 else UIKit.HP_RED)
		if u.kind == "boss":
			hpc = UIKit.PURPLE
		# attack line
		if t - u.last_attack_time < 0.12 and u.kind != "creep":
			var a3 := holder.position + Vector3(0, float(TOP_H.get(u.kind, 0.4)) * 0.6, 0)
			var tp := map3d.to3(u.last_attack_pos, 0.15)
			if not cam.is_position_behind(a3) and not cam.is_position_behind(tp):
				o.draw_line(cam.unproject_position(a3), cam.unproject_position(tp), Color(UIKit.team_color(u.team).lightened(0.5), 0.85), 2.0)
		match u.kind:
			"creep":
				if u.hp < u.max_hp:
					UIKit.bar(o, Rect2(p + Vector2(-9, -4), Vector2(18, 3)), u.hp_frac(), hpc)
			"tower", "base":
				var w := 56.0 if u.kind == "tower" else 74.0
				UIKit.bar(o, Rect2(p + Vector2(-w * 0.5, -8), Vector2(w, 6)), u.hp_frac(), hpc, Color(0, 0, 0, 0.7))
				o.draw_rect(Rect2(p + Vector2(-w * 0.5, -8), Vector2(w, 6)), Color(0, 0, 0, 0.9), false, 1.0)
				if u.kind == "base" and not sim.combat.base_vulnerable(u.team):
					UIKit.text_outlined(o, p + Vector2(0, -12), "PROTECTED", 10, Color(0.75, 0.9, 1.0))
				if u.marked_until > t:
					_draw_mark_timer(o, p + Vector2(0, -30), u.marked_until - t)
				if structure_card != "" and u.team != my_team:
					_draw_target_chip(o, p + Vector2(0, -54 if u.marked_until > t else -24), u)
			"jungle":
				if u.hp < u.max_hp:
					UIKit.bar(o, Rect2(p + Vector2(-12, -4), Vector2(24, 3)), u.hp_frac(), hpc)
			"boss":
				UIKit.bar(o, Rect2(p + Vector2(-40, -8), Vector2(80, 6)), u.hp_frac(), hpc, Color(0, 0, 0, 0.7))
				UIKit.text_outlined(o, p + Vector2(0, -12), "RIFT WARDEN", 10, UIKit.PURPLE.lightened(0.3))
			"hero":
				_draw_hero_overlay(o, u, p)
	# pins: chip with the REAL Backrow slot number + what this player may know (public view)
	for team in 2:
		var entries: Array = RDView.public_backrow(sim, my_team, team)
		for e in entries:
			if not e["occupied"]:
				continue
			var slot := int(e["slot"])
			var p3 := map3d.to3(pin_pos(team, int(e["bridge"])), 0.66)
			if cam.is_position_behind(p3):
				continue
			var sp := cam.unproject_position(p3)
			var hl := highlight_pin == Vector2i(team, slot)
			var col := UIKit.team_color(team)
			var r := 12.0 if hl else 10.0
			o.draw_circle(sp, r + 2, Color(0, 0, 0, 0.85))
			o.draw_circle(sp, r, col.darkened(0.15))
			o.draw_arc(sp, r + 2, 0, TAU, 24, Color(0.6, 1, 1) if hl else Color(1, 1, 1, 0.8), 2.0)
			UIKit.text(o, sp + Vector2(-r, 5), str(slot + 1), 14 if hl else 13, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, r * 2)
			var tag := UIKit.card_short(e["card_id"]) if e["known"] else "?"
			UIKit.text_outlined(o, sp + Vector2(r + 10, 5), tag, 12, Color(1, 1, 0.75) if e["known"] else Color.WHITE)
			if hl:
				_draw_pin_card(o, sp, team, e)
	# bridge names + boss timer
	if show_zones:
		for b in sim.map.bridges:
			var b3 := map3d.to3(b["pos"], 0.0)
			if not cam.is_position_behind(b3):
				UIKit.text_outlined(o, cam.unproject_position(b3) + Vector2(0, 22), String(b["name"]), 11, Color(0.9, 0.85, 0.7, 0.8))
	var boss := sim.combat.boss()
	if (boss == null or not boss.alive) and sim.combat.spawn_boss:
		var bp := cam.unproject_position(map3d.to3(sim.map.boss_pos, 0.3))
		UIKit.text_outlined(o, bp, "Boss %s" % RDSim.fmt_time(maxf(0.0, sim.combat.boss_next_spawn - t)), 12, UIKit.PURPLE.lightened(0.2))
	# floating text fx
	for f in fx:
		var k := float(f["t"]) / float(f["ttl"])
		var p3: Vector3 = f["pos3"]
		if cam.is_position_behind(p3):
			continue
		var c: Color = f["color"]
		c.a = 1.0 - k * k
		UIKit.text_outlined(o, cam.unproject_position(p3) + Vector2(0, -30.0 * k), String(f["text"]), int(f["size"]), c)
	# hovered structure (drawn last so pins / floating text never cover it): HP, Protected/Exposed, Mark timer, Siege Strike estimate (same formula as the sim)
	var hs := sim.unit(hover_structure_uid)
	if hs != null and hs.alive and units.has(hs.uid):
		var h3 := (units[hs.uid]["holder"] as Node3D).position + Vector3(0, float(TOP_H.get(hs.kind, 1.0)), 0)
		if not cam.is_position_behind(h3):
			_draw_structure_card(o, cam.unproject_position(h3), hs)


func _draw_mark_timer(o: Control, c: Vector2, left: float) -> void:
	var dur := float(sim.data.cards["mark_for_siege"]["duration"])
	o.draw_circle(c, 15, Color(0.1, 0.02, 0.02, 0.85))
	o.draw_arc(c, 15, -PI / 2, -PI / 2 + TAU * clampf(left / dur, 0, 1), 32, Color(1, 0.35, 0.3), 3.5)
	UIKit.text(o, c + Vector2(-15, 5), "%d" % int(ceil(left)), 14, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 30)
	UIKit.text_outlined(o, c + Vector2(0, -20), "MARK", 11, Color(1, 0.55, 0.45))


func _draw_target_chip(o: Control, c: Vector2, s: RDUnit) -> void:
	var pv: Dictionary = sim.cards.structure_preview(my_team, s)
	var txt := ""
	var col := Color(1, 0.75, 0.4)
	if pv["protected"]:
		txt = "PROTECTED"
		col = Color(0.7, 0.85, 1.0)
	elif structure_card == "siege_strike":
		txt = "-%d%s" % [int(pv["strike_damage"]), "  KILL" if pv["kills"] else ""]
		col = Color(1, 0.4, 0.3) if pv["kills"] else Color(1, 0.75, 0.4)
	else:
		txt = "MARK" if not pv["marked"] else "re-MARK"
	var w := UIKit.font().get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 14
	o.draw_style_box(UIKit.box(Color(0.05, 0.05, 0.07, 0.9), col, 5, 2), Rect2(c + Vector2(-w * 0.5, -16), Vector2(w, 20)))
	UIKit.text(o, c + Vector2(-w * 0.5, -1), txt, 13, col, HORIZONTAL_ALIGNMENT_CENTER, w)


## Preview card for a tower / base: what the player can see before committing a siege card.
func _draw_structure_card(o: Control, sp: Vector2, s: RDUnit) -> void:
	var pv: Dictionary = sim.cards.structure_preview(my_team, s)
	var own := s.team == my_team
	var name := "%s %s" % [RDSim.team_name(s.team).to_upper(), "INNER BASE" if s.kind == "base" else s.lane.to_upper() + " TOWER"]
	var lines: Array = [[name, UIKit.team_color(s.team).lightened(0.35), 14]]
	lines.append(["HP %d / %d" % [int(pv["hp"]), int(pv["max_hp"])], UIKit.TEXT, 13])
	if s.kind == "base":
		lines.append(["PROTECTED - destroy an Outer Tower first" if pv["protected"] else "EXPOSED - can be damaged", Color(0.7, 0.85, 1.0) if pv["protected"] else Color(1, 0.6, 0.4), 13])
	lines.append(["MARKED - %.1fs left (Siege Strike x%.2f)" % [pv["mark_left"], float(sim.data.cards["siege_strike"]["marked_mult"])] if pv["marked"] else "Not marked", Color(1, 0.5, 0.4) if pv["marked"] else UIKit.MUTED, 13])
	if not own and not pv["protected"]:
		if structure_card == "siege_strike" or structure_card == "":
			var dmg := int(pv["strike_damage"])
			var after := "DESTROYED" if pv["kills"] else "%d HP left" % int(pv["hp_after_strike"])
			lines.append(["Siege Strike now: %d true damage -> %s" % [dmg, after], Color(1, 0.75, 0.4), 13])
			if not pv["marked"]:
				lines.append(["(%d if Marked first)" % int(pv["strike_if_marked"]), UIKit.MUTED, 12])
			if pv["mark_may_expire"]:
				lines.append(["Mark may expire before the Strike resolves!", UIKit.HP_RED, 12])
		if structure_card == "mark_for_siege":
			lines.append(["Mark lasts %ds - then Siege Strike deals %d" % [int(sim.data.cards["mark_for_siege"]["duration"]), int(pv["strike_if_marked"])], Color(1, 0.75, 0.4), 13])
		if not pv["knight_alive"]:
			lines.append(["Knight is dead - Siege Strike unavailable", UIKit.HP_RED, 12])
	var w := 300.0
	var h := 19.0 * lines.size() + 12.0
	var pos := sp + Vector2(30, -h - 10)
	if pos.y < 230.0:
		pos.y = sp.y + 26.0   # top band is often covered by tutorial / challenge panels
	pos.x = clampf(pos.x, 4.0, size.x - w - 4.0)
	pos.y = clampf(pos.y, 4.0, size.y - h - 4.0)
	o.draw_style_box(UIKit.box(Color(0.05, 0.06, 0.09, 0.95), UIKit.team_color(s.team), 6, 2), Rect2(pos, Vector2(w, h)))
	for i in lines.size():
		UIKit.text(o, pos + Vector2(10, 20 + i * 19), String(lines[i][0]), int(lines[i][2]), lines[i][1], HORIZONTAL_ALIGNMENT_LEFT, w - 16)


## Info card for a highlighted pin: slot, owner, crossing, and only the card info the rules expose.
func _draw_pin_card(o: Control, sp: Vector2, team: int, e: Dictionary) -> void:
	var lines: Array = [
		"BACKROW %d  -  %s" % [int(e["slot"]) + 1, "YOURS" if team == my_team else "ENEMY"],
		UIKit.backrow_card_label(sim, e),
		e["bridge_name"],
	]
	lines.append_array(UIKit.backrow_detail_lines(sim, e))
	if team != my_team and not e["known"]:
		lines.append("Hidden until it triggers or is revealed")
	var w := 360.0
	var h := 18.0 * lines.size() + 12.0
	var pos := sp + Vector2(18, -h - 8)
	pos.x = clampf(pos.x, 4.0, size.x - w - 4.0)
	pos.y = clampf(pos.y, 4.0, size.y - h - 4.0)
	o.draw_style_box(UIKit.box(Color(0.05, 0.06, 0.09, 0.94), UIKit.team_color(team), 6, 2), Rect2(pos, Vector2(w, h)))
	for i in lines.size():
		UIKit.text(o, pos + Vector2(10, 20 + i * 18), String(lines[i]), 13 if i == 0 else 12, UIKit.TEXT if i > 0 else UIKit.team_color(team).lightened(0.4), HORIZONTAL_ALIGNMENT_LEFT, w - 16)


func _draw_hero_overlay(o: Control, u: RDUnit, p: Vector2) -> void:
	var t := sim.game_time
	var bw := 46.0
	var top := p + Vector2(-bw * 0.5, -12)
	UIKit.bar(o, Rect2(top, Vector2(bw, 6)), u.hp_frac(), UIKit.HP_GREEN if u.team == my_team else UIKit.HP_RED, Color(0, 0, 0, 0.75), u.shield_total() / maxf(1.0, u.max_hp))
	o.draw_rect(Rect2(top, Vector2(bw, 6)), Color(0, 0, 0, 0.9), false, 1.0)
	var need := sim.data.exp_needed(u.level)
	UIKit.bar(o, Rect2(top + Vector2(0, 7), Vector2(bw, 2.5)), 1.0 if u.level >= sim.data.max_level() else u.exp / need, UIKit.EXP)
	var lp := top + Vector2(-9, 4)
	var lv6 := u.level >= 6
	o.draw_circle(lp, 8.5, UIKit.GOLD if lv6 else Color(0.12, 0.12, 0.18))
	o.draw_arc(lp, 8.5, 0, TAU, 20, UIKit.team_color(u.team), 1.8)
	UIKit.text(o, lp + Vector2(-8.5, 4.5), str(u.level), 11, Color.BLACK if lv6 else Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 17)
	UIKit.draw_role_icon(o, top + Vector2(bw + 11, 4), String(sim.data.heroes[u.def_id]["role"]), 7.5, UIKit.team_color(u.team))
	var y := -16.0
	if u.stun_until > t:
		UIKit.text_outlined(o, p + Vector2(0, y), "STUN", 10, Color(1, 1, 0.4))
		y -= 11
	if u.root_until > t:
		UIKit.text_outlined(o, p + Vector2(0, y), "ROOTED", 10, Color(1, 0.75, 0.45))
		y -= 11
	if u.anchored_until > t:
		UIKit.text_outlined(o, p + Vector2(0, y), "ANCHORED", 10, Color(0.75, 0.88, 1.0))
		y -= 11
	if t - u.last_cast_time < 0.9:
		UIKit.text_outlined(o, p + Vector2(0, y - (t - u.last_cast_time) * 14.0), u.last_cast, 11, Color(String(sim.data.heroes[u.def_id]["color"])).lightened(0.4))
	if t < u.hold_until and u.hold_until - t < 30.0:
		UIKit.text_outlined(o, p + Vector2(0, 30), "HOLD", 9, Color(0.9, 0.9, 0.9))
