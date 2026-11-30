class_name RDTestBase
extends RefCounted
## Minimal built-in test framework (no addon needed). Each suite extends this and defines test_* methods.

var failures: Array = []


func reset() -> void:
	failures = []


func check(cond: bool, msg: String) -> void:
	if not cond:
		failures.append(msg)


func eq(a, b, msg: String) -> void:
	if a != b:
		failures.append("%s (expected %s, got %s)" % [msg, str(b), str(a)])


func near(a: float, b: float, eps: float, msg: String) -> void:
	if absf(a - b) > eps:
		failures.append("%s (expected %.3f +- %.3f, got %.3f)" % [msg, b, eps, a])


## Fresh sim with both lineups deployed. Waves/jungle/boss off by default so tests are surgical.
func make_sim(extra_opts: Dictionary = {}, balance_overrides: Dictionary = {}) -> RDSim:
	var data := RDData.load_default(balance_overrides)
	var o := {"seed": 7, "spawn_waves": false, "spawn_jungle": false, "spawn_boss": false}
	o.merge(extra_opts, true)
	var sim := RDSim.new(data, o)
	sim.quick_deploy()
	return sim


func play(sim: RDSim, team: int, uid: int, target: Dictionary = {}) -> Dictionary:
	return sim.submit({"type": "play_card", "team": team, "uid": uid, "target": target})


func steps(sim: RDSim, n: int) -> void:
	for i in n:
		sim.step()
