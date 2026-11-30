extends Node3D
## Animation + team tint driver attached to every unit model scene (res://scenes/models/*.tscn).
##
## Swapping in a .glb later:
## - If the scene contains an AnimationPlayer with "idle" / "walk" / "attack" / "cast" animations,
##   those are used instead of the procedural motion below.
## - Otherwise it animates any of these optional child nodes by name:
##   Body, Head, ArmL, ArmR, LegL, LegR, Cape, Lantern, Glow
## - Any MeshInstance3D whose name starts with "Tint" is recolored to the unit's team color.

var moving := false
var _t := 0.0
var _attack_t := 9.0
var _cast_t := 9.0
var _anim: AnimationPlayer
var _p := {}
var _rest := {}
var _base_y := 0.0


func _ready() -> void:
	_t = randf() * 10.0
	_base_y = position.y
	for n in ["Body", "Head", "ArmL", "ArmR", "LegL", "LegR", "Cape", "Lantern", "Glow"]:
		var node := find_child(n, true, false) as Node3D
		if node:
			_p[n] = node
			_rest[n] = node.rotation
	_anim = find_child("AnimationPlayer", true, false) as AnimationPlayer


func set_team_color(c: Color) -> void:
	_tint(self, c)


func _tint(n: Node, c: Color) -> void:
	for ch in n.get_children():
		if ch is MeshInstance3D and String(ch.name).begins_with("Tint"):
			var m := StandardMaterial3D.new()
			m.albedo_color = c
			m.emission_enabled = true
			m.emission = c
			m.emission_energy_multiplier = 1.6 if String(ch.name).contains("Crystal") or String(ch.name).contains("Glow") else 0.35
			m.roughness = 0.4
			ch.material_override = m
		_tint(ch, c)


func play_attack() -> void:
	_attack_t = 0.0
	if _anim and _anim.has_animation("attack"):
		_anim.play("attack")


func play_cast() -> void:
	_cast_t = 0.0
	if _anim and _anim.has_animation("cast"):
		_anim.play("cast")


func _process(delta: float) -> void:
	_t += delta
	_attack_t += delta
	_cast_t += delta
	if _anim:
		if _attack_t > 0.35 and _cast_t > 0.5:
			var want := "walk" if moving else "idle"
			if _anim.has_animation(want) and _anim.current_animation != want:
				_anim.play(want)
		return
	var walk := 1.0 if moving else 0.0
	var sw := sin(_t * 9.0) * 0.55 * walk
	_rot("LegL", Vector3(sw, 0, 0))
	_rot("LegR", Vector3(-sw, 0, 0))
	var arm_l := Vector3(-sw * 0.6, 0, 0)
	var arm_r := Vector3(sw * 0.6, 0, 0)
	# breathing / bob
	var bob := (absf(sin(_t * 9.0)) * 0.05 * walk) + sin(_t * 2.2) * 0.012
	if _p.has("Body"):
		(_p["Body"] as Node3D).position.y = _body_rest_y() + bob
	# attack: right arm slash
	if _attack_t < 0.35:
		var k := _attack_t / 0.35
		arm_r = Vector3(-2.2 * sin(k * PI), 0, 0)
	# cast: both arms up, glow pulses
	if _cast_t < 0.5:
		var k2 := sin(_cast_t / 0.5 * PI)
		arm_l = Vector3(-2.4 * k2, 0, -0.3 * k2)
		arm_r = Vector3(-2.4 * k2, 0, 0.3 * k2)
	_rot("ArmL", arm_l)
	_rot("ArmR", arm_r)
	_rot("Head", Vector3(0, sin(_t * 0.7) * 0.15, 0))
	_rot("Cape", Vector3(0.12 + 0.18 * walk + sin(_t * 3.0) * 0.05, 0, 0))
	_rot("Lantern", Vector3(sin(_t * 3.2) * 0.35, 0, sin(_t * 2.1) * 0.2))
	if _p.has("Glow"):
		var g: Node3D = _p["Glow"]
		var s := 1.0 + 0.12 * sin(_t * 4.0) + (0.6 * sin(_cast_t / 0.5 * PI) if _cast_t < 0.5 else 0.0)
		g.scale = Vector3.ONE * s


var _body_y := -999.0
func _body_rest_y() -> float:
	if _body_y < -900.0 and _p.has("Body"):
		_body_y = (_p["Body"] as Node3D).position.y
	return _body_y


func _rot(n: String, add: Vector3) -> void:
	if _p.has(n):
		(_p[n] as Node3D).rotation = (_rest[n] as Vector3) + add
