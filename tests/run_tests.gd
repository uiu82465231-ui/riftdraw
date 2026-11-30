extends SceneTree
## Headless test runner:
##   godot --headless --path <project> -s res://tests/run_tests.gd
## A test fails if any check fails OR if a script error is raised while it runs.

const SUITES := [
	"res://tests/test_chain.gd",
	"res://tests/test_draw_economy.gd",
	"res://tests/test_backrow.gd",
	"res://tests/test_progression_map.gd",
	"res://tests/test_ai_fairness.gd",
	"res://tests/test_web_hooks.gd",
	"res://tests/test_playtest_ux.gd",
	"res://tests/test_phase3.gd",
	"res://tests/test_phase4.gd",
]


class ErrorCounter extends Logger:
	var count := 0
	var last := ""
	func _log_error(function: String, file: String, line: int, code: String, rationale: String, editor_notify: bool, error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
		count += 1
		last = "%s (%s:%d) %s" % [code, file.get_file(), line, rationale]
	func _log_message(message: String, error: bool) -> void:
		pass


func _initialize() -> void:
	var errs := ErrorCounter.new()
	OS.add_logger(errs)
	var total := 0
	var failed := 0
	var t0 := Time.get_ticks_msec()
	for path in SUITES:
		var e0 := errs.count
		var script: GDScript = load(path)
		if script == null or errs.count > e0:
			print("  FAIL  could not load %s: %s" % [path, errs.last])
			failed += 1
			continue
		print("\n== %s" % path.get_file())
		var suite = script.new()
		for m in script.get_script_method_list():
			var name: String = m["name"]
			if not name.begins_with("test_"):
				continue
			suite.reset()
			var before := errs.count
			suite.call(name)
			if errs.count > before:
				suite.failures.append("script error: " + errs.last)
			total += 1
			if suite.failures.is_empty():
				print("  PASS  %s" % name)
			else:
				failed += 1
				print("  FAIL  %s" % name)
				for f in suite.failures:
					print("        - %s" % f)
	print("\n%d tests, %d passed, %d failed  (%.1fs)" % [total, total - failed, failed, (Time.get_ticks_msec() - t0) / 1000.0])
	OS.remove_logger(errs)
	quit(1 if failed > 0 else 0)
