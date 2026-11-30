extends RDTestBase
## Web testability hooks: query parsing, settings mapping, JSON-safe read-only snapshot.


func test_parse_query() -> void:
	var q := WebHooks.parse_query("?autopilot=1&speed=4&ai=trapper&flag&name=a%20b")
	eq(q["autopilot"], "1", "autopilot param")
	eq(q["speed"], "4", "speed param")
	eq(q["ai"], "trapper", "ai param")
	eq(q["flag"], "1", "bare flag defaults to 1")
	eq(q["name"], "a b", "uri-decoded")
	check(WebHooks.parse_query("").is_empty(), "empty query")


func test_settings_from_params() -> void:
	check(WebHooks.settings_from_params({}).is_empty(), "no params -> Deploy screen")
	var s := WebHooks.settings_from_params({"autopilot": "1", "ai": "rusher", "cap": "3", "seed": "42", "pause": "1"})
	check(bool(s["autopilot"]), "autopilot on")
	eq(s["personality"], "rusher", "personality")
	eq(s["max_chain_responses"], 3, "cap 1+3")
	eq(s["seed"], 42, "seed")
	check(bool(s["pause_mode"]), "pause mode")
	eq(WebHooks.settings_from_params({"quickstart": "1", "ai": "bogus"})["personality"], "counter", "bad ai falls back")
	check(not bool(WebHooks.settings_from_params({"quickstart": "1"})["autopilot"]), "quickstart alone is human-played")
	near(WebHooks.speed_from_params({"speed": "4"}), 4.0, 0.001, "speed")
	near(WebHooks.speed_from_params({"speed": "999"}), 16.0, 0.001, "speed capped")
	near(WebHooks.speed_from_params({}), -1.0, 0.001, "no speed param")


func test_snapshot_is_json_safe_and_complete() -> void:
	var sim := make_sim()
	sim.debug_advance(3.0)
	var snap := WebHooks.snapshot(sim, 2.0, false)
	for key in ["phase", "time", "round", "towers", "bases", "heroes", "players", "chain", "boss", "telemetry", "winner"]:
		check(snap.has(key), "snapshot has " + key)
	var parsed = JSON.parse_string(JSON.stringify(snap))
	check(parsed is Dictionary, "snapshot round-trips through JSON")
	eq(parsed["heroes"][0].size(), 4, "4 heroes per team")
	eq(parsed["players"][0]["deck"], 20, "deck count exposed")
	check(parsed["towers"][1]["mid"]["alive"], "tower state exposed")
	eq(parsed["chain"]["cap"], 2, "chain cap exposed")
