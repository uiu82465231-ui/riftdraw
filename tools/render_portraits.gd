extends SceneTree
## Renders hero portraits from the SAME model scenes used on the battlefield, so the team panel and
## the unit on the map read as one character. Needs a rendering driver (not --headless):
##   godot --path <project> -s res://tools/render_portraits.gd [-- <gallery_out_dir>]
## Writes res://assets/portraits/<hero>.png (256x256, transparent, circular crop). Replace any file
## with hand-painted art of the same name; heroes.json "portrait" points at these paths.
## With a gallery dir it also writes hero_gallery_top.png: the four models from the battle camera angle.

const HEROES := ["knight", "vesper", "archer", "lantern"]
const SIZE := 256


func _initialize() -> void:
	_run.call_deferred()


func _stage(top: bool) -> Array:
	var vp := SubViewport.new()
	vp.size = Vector2i(SIZE, SIZE) if not top else Vector2i(1200, 420)
	vp.transparent_bg = not top
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var w := Node3D.new()
	vp.add_child(w)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR if top else Environment.BG_CLEAR_COLOR
	e.background_color = Color(0.20, 0.30, 0.18)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.60, 0.70)
	e.ambient_light_energy = 0.9
	env.environment = e
	w.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 35, 0)
	sun.light_energy = 1.3
	w.add_child(sun)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-20, 200, 0)
	rim.light_color = Color(0.35, 0.95, 0.9)
	rim.light_energy = 0.7
	w.add_child(rim)
	var cam := Camera3D.new()
	w.add_child(cam)
	return [vp, w, cam]


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	for hid in HEROES:
		var st := _stage(false)
		var vp: SubViewport = st[0]
		var w: Node3D = st[1]
		var cam: Camera3D = st[2]
		var m: Node3D = load("res://scenes/models/hero_%s.tscn" % hid).instantiate()
		m.set_process(false)
		w.add_child(m)
		if m.has_method("set_team_color"):
			m.set_team_color(UIKit.BLUE)
		m.rotation_degrees.y = 25.0   # 3/4 view, facing the camera (models face -Z)
		var focus := Vector3(0, 1.30, 0)
		cam.fov = 30.0
		cam.position = focus + Vector3(-0.5, 0.45, -3.9)
		cam.look_at(focus, Vector3.UP)
		for i in 6:
			await process_frame
		await RenderingServer.frame_post_draw
		var img := vp.get_texture().get_image()
		img.convert(Image.FORMAT_RGBA8)
		var c := Vector2(SIZE / 2.0, SIZE / 2.0)
		for y in SIZE:
			for x in SIZE:
				var d := Vector2(x + 0.5, y + 0.5).distance_to(c)
				if d > SIZE / 2.0 - 2.0:
					img.set_pixel(x, y, Color(0, 0, 0, 0))
				else:
					var px := img.get_pixel(x, y)
					# dark copper backdrop behind the model
					var bg := Color(0.10, 0.11, 0.14).lerp(Color(0.16, 0.12, 0.09), y / float(SIZE))
					img.set_pixel(x, y, bg.lerp(Color(px.r, px.g, px.b), px.a))
		var path := "res://assets/portraits/%s.png" % hid
		img.save_png(ProjectSettings.globalize_path(path))
		print("saved ", path)
		vp.queue_free()
		await process_frame
	if args.size() > 0:
		var st2 := _stage(true)
		var vp2: SubViewport = st2[0]
		var w2: Node3D = st2[1]
		var cam2: Camera3D = st2[2]
		for i in HEROES.size():
			var m2: Node3D = load("res://scenes/models/hero_%s.tscn" % HEROES[i]).instantiate()
			w2.add_child(m2)
			m2.set_team_color(UIKit.BLUE if i % 2 == 0 else UIKit.RED)
			m2.position = Vector3(-3.3 + i * 2.2, 0, 0)
			m2.rotation_degrees.y = 160.0
		cam2.fov = 38.0
		cam2.position = Vector3(0, 6.6, 5.6)
		cam2.look_at(Vector3(0, 0.6, 0), Vector3.UP)
		for i in 6:
			await process_frame
		await RenderingServer.frame_post_draw
		var out := String(args[0]).path_join("hero_gallery_top.png")
		vp2.get_texture().get_image().save_png(out)
		print("saved ", out)
	quit()
