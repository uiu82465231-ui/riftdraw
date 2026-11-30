extends SceneTree
## Generates the placeholder low-poly unit models as real scenes under res://scenes/models/.
##   godot --headless --path <project> -s res://tools/build_models.gd
## Each scene root carries res://ui/3d/unit_model.gd. Replace any scene's children with a .glb
## instance later (keep the root script) - see unit_model.gd for the optional node names.

const OUT := "res://scenes/models/"
const K = preload("res://ui/3d/mesh_kit.gd")

var steel := K.mat(Color(0.62, 0.66, 0.74), 0.35, 0.0, 0.7)
var steel_dark := K.mat(Color(0.32, 0.35, 0.42), 0.4, 0.0, 0.6)
var leather := K.mat(Color(0.33, 0.22, 0.14), 0.9)
var leather_dark := K.mat(Color(0.18, 0.13, 0.10), 0.9)
var skin := K.mat(Color(0.93, 0.76, 0.64), 0.7)
var cloth_navy := K.mat(Color(0.12, 0.17, 0.35), 0.9)
var teal := K.mat(Color(0.12, 0.45, 0.45), 0.8)
var white := K.mat(Color(0.92, 0.94, 0.96), 0.6)
var red := K.mat(Color(0.78, 0.12, 0.10), 0.8)
var wood := K.mat(Color(0.36, 0.24, 0.13), 0.9)
var gold := K.mat(Color(0.86, 0.66, 0.25), 0.3, 0.0, 0.8)
var stone := K.mat(Color(0.47, 0.47, 0.50), 0.95)
var stone_dark := K.mat(Color(0.30, 0.30, 0.33), 0.95)
var moss := K.mat(Color(0.24, 0.36, 0.18), 0.95)
var dark := K.mat(Color(0.06, 0.06, 0.08), 0.8)
var tint := K.mat(Color(0.3, 0.6, 1.0), 0.5, 0.4)   # replaced at runtime by team color
var cyan_glow := K.glow(Color(0.35, 0.95, 1.0), 4.0)
var warm_glow := K.glow(Color(1.0, 0.72, 0.30), 4.0)
var fire := K.glow(Color(1.0, 0.45, 0.12), 5.0)
var purple_glow := K.glow(Color(0.72, 0.38, 1.0), 4.0)
var yellow_eye := K.glow(Color(1.0, 0.85, 0.2), 4.0)


func _initialize() -> void:
	var made := 0
	for entry in [
		["hero_knight", _knight], ["hero_vesper", _vesper], ["hero_archer", _archer], ["hero_lantern", _lantern],
		["creep_melee", _creep_melee], ["creep_ranged", _creep_ranged], ["tower", _tower], ["base", _base],
		["jungle_beast", _beast], ["boss_golem", _boss],
	]:
		var root := Node3D.new()
		root.name = String(entry[0]).to_pascal_case()
		(entry[1] as Callable).call(root)
		root.set_script(load("res://ui/3d/unit_model.gd"))
		_own(root, root)
		var ps := PackedScene.new()
		var err := ps.pack(root)
		if err == OK:
			err = ResourceSaver.save(ps, OUT + String(entry[0]) + ".tscn")
		print("%-14s %s" % [entry[0], "saved" if err == OK else "ERROR %d" % err])
		if err == OK:
			made += 1
		root.free()
	print("%d models written to %s" % [made, OUT])
	quit(0)


func _own(n: Node, owner_node: Node) -> void:
	for c in n.get_children():
		c.owner = owner_node
		_own(c, owner_node)


func _legs(root: Node3D, hip_y: float, spread: float, r: float, mat_leg: Material, mat_boot: Material) -> void:
	for side in [-1, 1]:
		var leg := K.pivot(root, "LegL" if side < 0 else "LegR", Vector3(spread * side, hip_y, 0))
		K.add(leg, K.capsule(r, hip_y * 0.95), mat_leg, Vector3(0, -hip_y * 0.47, 0))
		K.add(leg, K.box(Vector3(r * 2.2, r * 1.3, r * 3.0)), mat_boot, Vector3(0, -hip_y + r * 0.6, -r * 0.5))


# ------------------------------------------------------------------ heroes (face -Z)

func _knight(root: Node3D) -> void:
	_legs(root, 0.85, 0.16, 0.11, steel_dark, steel)
	var body := K.pivot(root, "Body", Vector3(0, 0.85, 0))
	K.add(body, K.box(Vector3(0.64, 0.74, 0.40)), steel, Vector3(0, 0.38, 0))
	K.add(body, K.box(Vector3(0.50, 0.42, 0.06)), tint, Vector3(0, 0.46, -0.21), Vector3.ZERO, Vector3.ONE, "TintChest")
	K.add(body, K.box(Vector3(0.66, 0.10, 0.42)), leather, Vector3(0, 0.04, 0))
	K.add(body, K.box(Vector3(0.56, 0.26, 0.38)), steel_dark, Vector3(0, -0.10, 0))
	for side in [-1, 1]:
		K.add(body, K.sphere(0.18, 0.24), steel, Vector3(0.40 * side, 0.72, 0))
	var cape := K.pivot(body, "Cape", Vector3(0, 0.74, 0.21))
	K.add(cape, K.box(Vector3(0.58, 0.95, 0.04)), cloth_navy, Vector3(0, -0.47, 0))
	var head := K.pivot(body, "Head", Vector3(0, 0.80, 0))
	K.add(head, K.sphere(0.21), steel, Vector3(0, 0.13, 0))
	K.add(head, K.box(Vector3(0.28, 0.06, 0.06)), dark, Vector3(0, 0.12, -0.19))
	K.add(head, K.box(Vector3(0.07, 0.26, 0.42)), tint, Vector3(0, 0.38, 0.05), Vector3(-12, 0, 0), Vector3.ONE, "TintPlume")
	var arm_l := K.pivot(body, "ArmL", Vector3(-0.44, 0.64, 0))
	K.add(arm_l, K.capsule(0.09, 0.66), steel_dark, Vector3(0, -0.30, 0))
	var shield := K.pivot(arm_l, "Shield", Vector3(-0.06, -0.42, -0.20))
	K.add(shield, K.box(Vector3(0.07, 0.86, 0.58)), K.mat(Color(0.20, 0.32, 0.60), 0.4, 0.0, 0.5), Vector3.ZERO, Vector3(0, 90, 0))
	K.add(shield, K.prism(Vector3(0.58, 0.32, 0.07)), K.mat(Color(0.20, 0.32, 0.60), 0.4, 0.0, 0.5), Vector3(0, -0.58, 0), Vector3(180, 90, 0))
	K.add(shield, K.box(Vector3(0.08, 0.34, 0.20)), tint, Vector3(0, 0.05, -0.02), Vector3(0, 90, 0), Vector3.ONE, "TintEmblem")
	K.add(shield, K.box(Vector3(0.09, 0.90, 0.06)), gold, Vector3(0, 0, 0), Vector3(0, 90, 0))
	var arm_r := K.pivot(body, "ArmR", Vector3(0.44, 0.64, 0))
	K.add(arm_r, K.capsule(0.09, 0.66), steel_dark, Vector3(0, -0.30, 0))
	K.add(arm_r, K.box(Vector3(0.05, 0.03, 0.95)), steel, Vector3(0, -0.62, -0.50))
	K.add(arm_r, K.box(Vector3(0.28, 0.05, 0.06)), gold, Vector3(0, -0.62, -0.04))


func _vesper(root: Node3D) -> void:
	var body := K.pivot(root, "Body", Vector3(0, 0.0, 0))
	K.add(body, K.cyl(0.17, 0.50, 1.25, 10), teal, Vector3(0, 0.63, 0))
	K.add(body, K.cyl(0.12, 0.36, 1.0, 10), white, Vector3(0, 0.55, -0.06))
	K.add(body, K.torus(0.12, 0.22, 16), gold, Vector3(0, 1.22, 0))
	var cape := K.pivot(body, "Cape", Vector3(0, 1.2, 0.14))
	K.add(cape, K.box(Vector3(0.55, 1.1, 0.04)), teal, Vector3(0, -0.55, 0.02))
	var head := K.pivot(body, "Head", Vector3(0, 1.36, 0))
	K.add(head, K.sphere(0.20), white, Vector3(0, 0.06, 0.03))
	K.add(head, K.sphere(0.15), skin, Vector3(0, 0.02, -0.07))
	K.add(head, K.capsule(0.08, 0.55), white, Vector3(0, -0.22, 0.17), Vector3(18, 0, 0))
	K.add(head, K.box(Vector3(0.05, 0.12, 0.02)), cyan_glow, Vector3(-0.06, 0.04, -0.21))
	var arm_l := K.pivot(body, "ArmL", Vector3(-0.27, 1.12, 0))
	K.add(arm_l, K.capsule(0.07, 0.6), teal, Vector3(0, -0.28, 0))
	var arm_r := K.pivot(body, "ArmR", Vector3(0.27, 1.12, 0))
	K.add(arm_r, K.capsule(0.07, 0.6), teal, Vector3(0, -0.28, 0))
	K.add(arm_r, K.cyl(0.025, 0.03, 1.7, 6), wood, Vector3(0, -0.15, -0.12))
	var glow := K.pivot(arm_r, "Glow", Vector3(0, 0.78, -0.12))
	K.add(glow, K.torus(0.12, 0.17, 20), cyan_glow, Vector3.ZERO, Vector3(90, 0, 0))
	K.crystal(glow, "Core", 0.05, 0.16, cyan_glow)
	var light := OmniLight3D.new()
	light.name = "StaffLight"
	light.light_color = Color(0.35, 0.95, 1.0)
	light.light_energy = 0.8
	light.omni_range = 0.9
	glow.add_child(light)


func _archer(root: Node3D) -> void:
	_legs(root, 0.84, 0.12, 0.08, leather_dark, leather)
	var body := K.pivot(root, "Body", Vector3(0, 0.84, 0))
	K.add(body, K.box(Vector3(0.44, 0.62, 0.28)), leather, Vector3(0, 0.33, 0))
	K.add(body, K.box(Vector3(0.46, 0.08, 0.30)), leather_dark, Vector3(0, 0.05, 0))
	K.add(body, K.torus(0.11, 0.21, 16), red, Vector3(0, 0.64, 0))
	var cape := K.pivot(body, "Cape", Vector3(0.06, 0.62, 0.16))
	K.add(cape, K.box(Vector3(0.14, 0.62, 0.04)), red, Vector3(0, -0.30, 0.03), Vector3(0, 0, 8))
	K.add(body, K.cyl(0.08, 0.07, 0.62, 8), leather_dark, Vector3(0.14, 0.42, 0.20), Vector3(0, 0, -18))
	for i in 3:
		K.add(body, K.box(Vector3(0.02, 0.22, 0.02)), white, Vector3(0.18 + i * 0.03, 0.80, 0.20 + i * 0.01), Vector3(0, 0, -18))
	var head := K.pivot(body, "Head", Vector3(0, 0.72, 0))
	K.add(head, K.sphere(0.16), skin, Vector3(0, 0.10, 0))
	K.add(head, K.sphere(0.17), leather_dark, Vector3(0, 0.15, 0.04))
	K.add(head, K.capsule(0.06, 0.38), leather_dark, Vector3(0, 0.02, 0.24), Vector3(40, 0, 0))
	K.add(head, K.cyl(0.0, 0.2, 0.22, 8), red, Vector3(0, 0.27, 0.04))
	var arm_l := K.pivot(body, "ArmL", Vector3(-0.30, 0.56, 0))
	K.add(arm_l, K.capsule(0.065, 0.58), leather, Vector3(0, -0.27, 0))
	var bow := K.pivot(arm_l, "Bow", Vector3(0, -0.56, -0.14))
	K.add(bow, K.box(Vector3(0.05, 0.20, 0.05)), wood, Vector3.ZERO)
	K.add(bow, K.box(Vector3(0.035, 0.55, 0.035)), wood, Vector3(0, 0.34, -0.08), Vector3(-22, 0, 0))
	K.add(bow, K.box(Vector3(0.035, 0.55, 0.035)), wood, Vector3(0, -0.34, -0.08), Vector3(22, 0, 0))
	K.add(bow, K.box(Vector3(0.008, 1.12, 0.008)), white, Vector3(0, 0, -0.17))
	var arm_r := K.pivot(body, "ArmR", Vector3(0.30, 0.56, 0))
	K.add(arm_r, K.capsule(0.065, 0.58), leather, Vector3(0, -0.27, 0))


func _lantern(root: Node3D) -> void:
	var body := K.pivot(root, "Body", Vector3(0, 0.0, 0))
	var robe := K.mat(Color(0.36, 0.31, 0.20), 0.9)
	K.add(body, K.cyl(0.19, 0.52, 1.25, 10), robe, Vector3(0, 0.63, 0))
	K.add(body, K.box(Vector3(0.56, 0.08, 0.40)), leather_dark, Vector3(0, 0.78, 0))
	var head := K.pivot(body, "Head", Vector3(0, 1.36, 0))
	K.add(head, K.sphere(0.21), K.mat(Color(0.24, 0.20, 0.14), 0.9), Vector3(0, 0.04, 0.03))
	K.add(head, K.cyl(0.0, 0.22, 0.34, 10), K.mat(Color(0.24, 0.20, 0.14), 0.9), Vector3(0, 0.30, 0.06), Vector3(-18, 0, 0))
	K.add(head, K.sphere(0.13), gold, Vector3(0, 0.0, -0.12), Vector3.ZERO, Vector3(1, 1.15, 0.5))
	for side in [-1, 1]:
		K.add(head, K.box(Vector3(0.06, 0.02, 0.02)), dark, Vector3(0.05 * side, 0.03, -0.19))
	var arm_l := K.pivot(body, "ArmL", Vector3(-0.28, 1.10, 0))
	K.add(arm_l, K.capsule(0.07, 0.6), robe, Vector3(0, -0.28, 0))
	var lantern := K.pivot(arm_l, "Lantern", Vector3(0, -0.56, -0.14))
	K.add(lantern, K.cyl(0.008, 0.008, 0.2, 4), steel_dark, Vector3(0, -0.10, 0))
	K.add(lantern, K.box(Vector3(0.18, 0.04, 0.18)), steel_dark, Vector3(0, -0.20, 0))
	K.add(lantern, K.box(Vector3(0.18, 0.04, 0.18)), steel_dark, Vector3(0, -0.44, 0))
	var glow := K.pivot(lantern, "Glow", Vector3(0, -0.32, 0))
	K.add(glow, K.sphere(0.085), warm_glow)
	var light := OmniLight3D.new()
	light.name = "LanternLight"
	light.light_color = Color(1.0, 0.75, 0.35)
	light.light_energy = 1.2
	light.omni_range = 1.1
	glow.add_child(light)
	var arm_r := K.pivot(body, "ArmR", Vector3(0.28, 1.10, 0))
	K.add(arm_r, K.capsule(0.07, 0.6), robe, Vector3(0, -0.28, 0))
	K.add(arm_r, K.cyl(0.02, 0.025, 1.3, 6), wood, Vector3(0, -0.2, -0.08))


# ------------------------------------------------------------------ creeps

func _creep_melee(root: Node3D) -> void:
	_legs(root, 0.5, 0.14, 0.09, steel_dark, steel_dark)
	var body := K.pivot(root, "Body", Vector3(0, 0.5, 0))
	K.add(body, K.box(Vector3(0.56, 0.50, 0.42)), steel_dark, Vector3(0, 0.25, 0))
	K.add(body, K.box(Vector3(0.40, 0.46, 0.05)), tint, Vector3(0, 0.22, -0.22), Vector3.ZERO, Vector3.ONE, "TintTabard")
	var head := K.pivot(body, "Head", Vector3(0, 0.55, 0))
	K.add(head, K.sphere(0.18), steel, Vector3(0, 0.06, 0))
	for side in [-1, 1]:
		K.add(head, K.cyl(0.0, 0.05, 0.22, 6), white, Vector3(0.15 * side, 0.18, 0), Vector3(0, 0, -35 * side))
	var arm_l := K.pivot(body, "ArmL", Vector3(-0.34, 0.42, 0))
	K.add(arm_l, K.capsule(0.07, 0.42), steel_dark, Vector3(0, -0.18, 0))
	K.add(arm_l, K.cyl(0.22, 0.22, 0.05, 12), tint, Vector3(-0.04, -0.30, -0.12), Vector3(0, 0, 90), Vector3.ONE, "TintShield")
	var arm_r := K.pivot(body, "ArmR", Vector3(0.34, 0.42, 0))
	K.add(arm_r, K.capsule(0.07, 0.42), steel_dark, Vector3(0, -0.18, 0))
	K.add(arm_r, K.box(Vector3(0.05, 0.03, 0.55)), steel, Vector3(0, -0.38, -0.28))


func _creep_ranged(root: Node3D) -> void:
	var body := K.pivot(root, "Body", Vector3(0, 0.0, 0))
	K.add(body, K.cyl(0.14, 0.36, 0.85, 8), tint, Vector3(0, 0.43, 0), Vector3.ZERO, Vector3.ONE, "TintRobe")
	K.add(body, K.cyl(0.10, 0.30, 0.6, 8), dark, Vector3(0, 0.36, 0.03))
	var head := K.pivot(body, "Head", Vector3(0, 0.95, 0))
	K.add(head, K.sphere(0.15), dark, Vector3(0, 0.02, 0.02))
	K.add(head, K.cyl(0.0, 0.16, 0.28, 8), tint, Vector3(0, 0.2, 0.03), Vector3(-15, 0, 0), Vector3.ONE, "TintHood")
	var arm_l := K.pivot(body, "ArmL", Vector3(-0.2, 0.78, 0))
	K.add(arm_l, K.capsule(0.05, 0.38), dark, Vector3(0, -0.16, 0))
	var arm_r := K.pivot(body, "ArmR", Vector3(0.2, 0.78, 0))
	K.add(arm_r, K.capsule(0.05, 0.38), dark, Vector3(0, -0.16, 0))
	K.add(arm_r, K.cyl(0.018, 0.018, 0.95, 6), wood, Vector3(0, -0.1, -0.08))
	K.add(arm_r, K.sphere(0.07), tint, Vector3(0, 0.40, -0.08), Vector3.ZERO, Vector3.ONE, "TintGlowOrb")


# ------------------------------------------------------------------ structures

func _tower(root: Node3D) -> void:
	K.add(root, K.cyl(0.95, 1.05, 0.40, 8), stone_dark, Vector3(0, 0.20, 0))
	K.add(root, K.cyl(0.62, 0.72, 1.9, 8), stone, Vector3(0, 1.35, 0))
	K.add(root, K.cyl(0.80, 0.80, 0.22, 8), stone_dark, Vector3(0, 2.38, 0))
	for i in 4:
		var a := TAU * i / 4.0 + PI / 4.0
		K.add(root, K.box(Vector3(0.16, 0.7, 0.16)), stone, Vector3(cos(a) * 0.62, 2.8, sin(a) * 0.62))
	K.add(root, K.torus(0.5, 0.62, 24), gold, Vector3(0, 3.18, 0))
	var glow := K.pivot(root, "Glow", Vector3(0, 3.35, 0))
	var c := K.crystal(glow, "Crystal", 0.34, 1.05, tint)
	for ch in c.get_children():
		ch.name = "Tint" + ch.name
	var light := OmniLight3D.new()
	light.name = "CrystalLight"
	light.light_energy = 2.0
	light.omni_range = 3.2
	glow.add_child(light)
	for side in [-1, 1]:
		var br := K.pivot(root, "Brazier" + ("L" if side < 0 else "R"), Vector3(0.95 * side, 0.4, -0.55))
		K.add(br, K.cyl(0.05, 0.05, 0.7, 6), steel_dark, Vector3(0, 0.35, 0))
		K.add(br, K.cyl(0.16, 0.08, 0.14, 8), steel_dark, Vector3(0, 0.74, 0))
		K.add(br, K.cyl(0.0, 0.12, 0.26, 6), fire, Vector3(0, 0.92, 0))
	var torch := OmniLight3D.new()
	torch.name = "TorchLight"
	torch.light_color = Color(1.0, 0.6, 0.25)
	torch.light_energy = 1.4
	torch.omni_range = 2.6
	torch.position = Vector3(0, 1.4, -0.6)
	root.add_child(torch)


func _base(root: Node3D) -> void:
	K.add(root, K.cyl(2.0, 2.25, 0.5, 6), stone_dark, Vector3(0, 0.25, 0))
	K.add(root, K.cyl(1.45, 1.65, 0.5, 6), stone, Vector3(0, 0.75, 0))
	K.add(root, K.cyl(0.55, 0.75, 1.9, 6), stone, Vector3(0, 1.95, 0))
	for i in 6:
		var a := TAU * i / 6.0
		var p := Vector3(cos(a) * 1.75, 0, sin(a) * 1.75)
		K.add(root, K.cyl(0.05, 0.05, 1.9, 6), wood, p + Vector3(0, 1.45, 0))
		K.add(root, K.box(Vector3(0.04, 0.7, 0.42)), tint, p + Vector3(0, 2.0, 0.2), Vector3(0, -rad_to_deg(a), 0), Vector3.ONE, "TintBanner%d" % i)
		K.add(root, K.cyl(0.0, 0.1, 0.22, 6), fire, p + Vector3(0, 2.5, 0))
	K.add(root, K.torus(0.65, 0.82, 24), gold, Vector3(0, 3.0, 0))
	var glow := K.pivot(root, "Glow", Vector3(0, 3.7, 0))
	var c := K.crystal(glow, "Crystal", 0.6, 1.7, tint)
	for ch in c.get_children():
		ch.name = "Tint" + ch.name
	var light := OmniLight3D.new()
	light.name = "CrystalLight"
	light.light_energy = 3.0
	light.omni_range = 4.5
	glow.add_child(light)


# ------------------------------------------------------------------ neutrals

func _beast(root: Node3D) -> void:
	var fur := K.mat(Color(0.30, 0.25, 0.16), 0.95)
	_legs4(root, fur)
	var body := K.pivot(root, "Body", Vector3(0, 0.62, 0))
	K.add(body, K.capsule(0.32, 1.25), fur, Vector3.ZERO, Vector3(90, 0, 0))
	K.add(body, K.box(Vector3(0.5, 0.18, 0.8)), moss, Vector3(0, 0.26, 0.05))
	var head := K.pivot(body, "Head", Vector3(0, 0.12, -0.66))
	K.add(head, K.box(Vector3(0.40, 0.34, 0.46)), fur, Vector3(0, 0, -0.1))
	for side in [-1, 1]:
		K.add(head, K.cyl(0.0, 0.06, 0.32, 6), white, Vector3(0.16 * side, 0.22, -0.05), Vector3(-30, 0, -25 * side))
		K.add(head, K.sphere(0.04), yellow_eye, Vector3(0.11 * side, 0.05, -0.34))


func _legs4(root: Node3D, m: Material) -> void:
	var names := ["LegL", "LegR", "ArmL", "ArmR"]
	var pos := [Vector3(-0.2, 0.52, -0.38), Vector3(0.2, 0.52, -0.38), Vector3(-0.2, 0.52, 0.38), Vector3(0.2, 0.52, 0.38)]
	for i in 4:
		var leg := K.pivot(root, names[i], pos[i])
		K.add(leg, K.capsule(0.08, 0.55), m, Vector3(0, -0.26, 0))


func _boss(root: Node3D) -> void:
	var rock := K.mat(Color(0.26, 0.24, 0.30), 0.95)
	var plate := K.mat(Color(0.40, 0.36, 0.48), 0.5, 0.0, 0.4)
	for side in [-1, 1]:
		var leg := K.pivot(root, "LegL" if side < 0 else "LegR", Vector3(0.42 * side, 1.25, 0))
		K.add(leg, K.box(Vector3(0.48, 1.25, 0.55)), rock, Vector3(0, -0.62, 0))
	var body := K.pivot(root, "Body", Vector3(0, 1.3, 0))
	K.add(body, K.box(Vector3(1.55, 1.25, 1.0)), rock, Vector3(0, 0.62, 0))
	K.add(body, K.box(Vector3(1.2, 0.7, 0.12)), plate, Vector3(0, 0.75, -0.52))
	var glow := K.pivot(body, "Glow", Vector3(0, 0.78, -0.62))
	K.crystal(glow, "Rune", 0.18, 0.5, purple_glow)
	for side in [-1, 1]:
		K.add(body, K.box(Vector3(0.62, 0.32, 0.9)), plate, Vector3(0.88 * side, 1.25, 0), Vector3(0, 0, -14 * side))
		K.crystal(body, "BackCrystal%d" % side, 0.12, 0.6, purple_glow, Vector3(0.35 * side, 1.5, 0.45))
	var head := K.pivot(body, "Head", Vector3(0, 1.3, -0.1))
	K.add(head, K.box(Vector3(0.55, 0.45, 0.5)), plate, Vector3(0, 0.2, 0))
	for side in [-1, 1]:
		K.add(head, K.box(Vector3(0.12, 0.06, 0.04)), purple_glow, Vector3(0.12 * side, 0.24, -0.26))
	for side in [-1, 1]:
		var arm := K.pivot(body, "ArmL" if side < 0 else "ArmR", Vector3(1.0 * side, 1.05, 0))
		K.add(arm, K.box(Vector3(0.42, 1.0, 0.45)), rock, Vector3(0.05 * side, -0.48, 0))
		K.add(arm, K.box(Vector3(0.58, 0.5, 0.6)), plate, Vector3(0.05 * side, -1.15, -0.05))
	var light := OmniLight3D.new()
	light.name = "BossLight"
	light.light_color = Color(0.72, 0.38, 1.0)
	light.light_energy = 1.6
	light.omni_range = 3.0
	light.position = Vector3(0, 2.0, -0.8)
	root.add_child(light)
