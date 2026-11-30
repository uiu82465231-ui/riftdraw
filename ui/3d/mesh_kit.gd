class_name MeshKit
extends RefCounted
## Tiny helpers for procedural low-poly meshes/materials (map props + model builder).


static func mat(c: Color, rough: float = 0.85, emission: float = 0.0, metal: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = emission
	return m


static func glow(c: Color, energy: float = 2.5, alpha: float = 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(c, alpha)
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


static func cyl(top_r: float, bot_r: float, h: float, segs: int = 12) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top_r
	c.bottom_radius = bot_r
	c.height = h
	c.radial_segments = segs
	c.rings = 1
	return c


static func sphere(r: float, h: float = -1.0, segs: int = 12) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0 if h < 0.0 else h
	s.radial_segments = segs
	s.rings = maxi(4, segs / 2)
	return s


static func capsule(r: float, h: float) -> CapsuleMesh:
	var c := CapsuleMesh.new()
	c.radius = r
	c.height = h
	c.radial_segments = 10
	c.rings = 4
	return c


static func torus(inner: float, outer: float, segs: int = 24) -> TorusMesh:
	var t := TorusMesh.new()
	t.inner_radius = inner
	t.outer_radius = outer
	t.rings = segs
	t.ring_segments = 8
	return t


static func prism(size: Vector3) -> PrismMesh:
	var p := PrismMesh.new()
	p.size = size
	return p


## Two 4-sided cones = octahedron "crystal".
static func crystal(parent: Node3D, name: String, r: float, h: float, m: Material, pos: Vector3 = Vector3.ZERO) -> Node3D:
	var root := Node3D.new()
	root.name = name
	root.position = pos
	parent.add_child(root)
	var top := mi(cyl(0.0, r, h * 0.62, 4), m, Vector3(0, h * 0.31, 0), Vector3.ZERO, Vector3.ONE, name + "Top")
	var bot := mi(cyl(r, 0.0, h * 0.38, 4), m, Vector3(0, -h * 0.19, 0), Vector3.ZERO, Vector3.ONE, name + "Bot")
	root.add_child(top)
	root.add_child(bot)
	return root


static func mi(mesh: Mesh, m: Material, pos: Vector3 = Vector3.ZERO, rot_deg: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE, name: String = "") -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = m
	n.position = pos
	n.rotation_degrees = rot_deg
	n.scale = scl
	if name != "":
		n.name = name
	return n


static func add(parent: Node3D, mesh: Mesh, m: Material, pos: Vector3 = Vector3.ZERO, rot_deg: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE, name: String = "") -> MeshInstance3D:
	var n := mi(mesh, m, pos, rot_deg, scl, name)
	parent.add_child(n)
	return n


static func pivot(parent: Node3D, name: String, pos: Vector3) -> Node3D:
	var p := Node3D.new()
	p.name = name
	p.position = pos
	parent.add_child(p)
	return p
