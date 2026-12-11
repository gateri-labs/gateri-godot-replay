extends SceneTree
## Hostile input on plain engine objects: the JSON reader, the tape's typed fields, malformed value tags (the 3D ones included),
## the quick actions file with every schema error, and the flags a command line may be given wrong. No game, no child engine.

var _passed := 0
var _failed := 0


func _initialize() -> void:
	_json_text()
	_tape_fields()
	_tags()
	_quick_actions()
	_flags()
	print("HOSTILE_INPUT %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _json_text() -> void:
	_check(String(GateriJsonText.parse('{"a": [1, 2]}')["error"]).is_empty() and GateriJsonText.parse('{"a": 1}')["value"] is Dictionary, "json: a valid object reads")
	for text: String in ["", "{", '{"a":', "NaN", '{"a": Infinity}', "[" .repeat(20000), "\t\t\u0001", '{"a" 1}']:
		var read := GateriJsonText.parse(text)
		_check(read["value"] == null and not String(read["error"]).is_empty(), "json: %s is refused with a reason" % JSON.stringify(text.left(12)))


func _good_raw() -> Dictionary:
	var tape := GateriScenarioTape.create("", 1, {"walker": {"x": 0.0}})
	tape.record_clock_segment(0, {"id": 0, "start_tick": 0, "start_gameplay_us": 0, "physics_ticks_per_second": 60, "engine_time_scale": 1.0, "tick_gameplay_us": 16667, "gameplay_scale": 1.0})
	return JSON.parse_string(JSON.stringify(tape.to_dictionary()))


func _tape_fields() -> void:
	var good := GateriScenarioTape.from_dictionary(_good_raw()).validate()
	_check(good.is_empty(), "tape fields: the control tape validates (%s)" % ", ".join(good))
	for key: String in ["uuid", "kind", "scenario_uuid", "scenario_content_hash", "source_tape_uuid", "recorded_utc", "observer_digest", "tape_hash"]:
		for wrong: Variant in [7, [1], {"a": 1}, null, true]:
			var raw := _good_raw()
			raw[key] = wrong
			var errors := GateriScenarioTape.from_dictionary(raw).validate()
			_check(not errors.is_empty(), "tape fields: %s as %s is refused" % [key, type_string(typeof(wrong))])
	for key: String in ["content_hashes", "provenance", "terminal_closures", "checkpoint_states", "outcome"]:
		for wrong: Variant in ["x", 7, [1], null]:
			var raw := _good_raw()
			raw[key] = wrong
			_check(not GateriScenarioTape.from_dictionary(raw).validate().is_empty(), "tape fields: %s as %s is refused" % [key, type_string(typeof(wrong))])
	for wrong: Variant in ["4", 4.5, null, [4], true, {"a": 1}]:
		var raw := _good_raw()
		raw["envelope_version"] = wrong
		_check(not GateriScenarioTape.from_dictionary(raw).validate().is_empty(), "tape fields: envelope_version %s is refused" % JSON.stringify(wrong))
	var raw_events := _good_raw()
	((raw_events["replay"] as Dictionary)["events"] as Array).append_array(["x", 1, null, [], {}, {"tick": "a", "sequence": null, "kind": 3, "payload": 5}])
	_check(not GateriScenarioTape.from_dictionary(raw_events).validate().is_empty(), "tape fields: events that are not objects, or hold the wrong types, are refused")
	var raw_replay := _good_raw()
	raw_replay["replay"] = "x"
	_check(not GateriScenarioTape.from_dictionary(raw_replay).validate().is_empty(), "tape fields: a replay that is not an object is refused")


func _tags() -> void:
	# The file writes an int, vector, quaternion, basis and transform as a one-key object. A tag with the wrong payload stays an object
	# and the state that holds it is refused; none may read past the end of a list.
	for tag: Dictionary in [{"__v2": [1]}, {"__v2": ["a", "b"]}, {"__v3": [1, 2]}, {"__v3": null}, {"__q": [1, 2, 3]}, {"__b": "x"}, {"__b": [1, 2]},
			{"__t": [1, 2, 3]}, {"__i": "x"}, {"__i": 1.5}, {"__i": [1]}, {"__i": null}]:
		var raw := _good_raw()
		((raw["replay"] as Dictionary)["initial_state"] as Dictionary)["walker"] = {"x": tag}
		_check(not GateriScenarioTape.from_dictionary(raw).validate().is_empty(), "tags: %s is refused" % JSON.stringify(tag))
	var value := {"t": {"__t": [1, 0, 0, 0, 1, 0, 0, 0, 1, 4, 5, 6]}, "b": {"__b": [1, 0, 0, 0, 1, 0, 0, 0, 1]}, "q": {"__q": [0, 0, 0, 1]},
			"v3": {"__v3": [1, 2, 3]}, "v2": {"__v2": [1, 2]}, "i": {"__i": 7}}
	var restored := GateriScenarioTape.from_dictionary({"replay": {"initial_state": {"walker": value}}}).replay_tape["initial_state"]["walker"] as Dictionary
	_check(restored["t"] is Transform3D and restored["b"] is Basis and restored["q"] is Quaternion and restored["v3"] is Vector3
			and restored["v2"] is Vector2 and restored["i"] is int and restored["i"] == 7, "tags: the six tags read back as their engine types")
	_check((restored["t"] as Transform3D).origin == Vector3(4, 5, 6), "tags: a transform keeps its origin")


func _quick_actions() -> void:
	var good := '{"actions": [{"label": "Jump", "hint": "h", "block": {"kind": "tap", "channel": "jump"}}]}'
	_check((GateriQuickActions.parse(good)["errors"] as PackedStringArray).is_empty() and (GateriQuickActions.parse(good)["actions"] as Array).size() == 1, "quick actions: the control file loads")
	var cases := {
		"empty file": "", "not JSON": "{", "NaN": '{"actions": NaN}', "deep nesting": "[".repeat(20000), "a list": "[]", "null": "null",
		"no actions key": "{}", "actions is text": '{"actions": "x"}', "actions is an object": '{"actions": {}}',
		"entry is a number": '{"actions": [7]}', "entry is null": '{"actions": [null]}', "entry is a list": '{"actions": [[]]}',
		"no label": '{"actions": [{"block": {"kind": "tap"}}]}', "label is a number": '{"actions": [{"label": 5, "block": {"kind": "tap"}}]}',
		"label is blank": '{"actions": [{"label": "   ", "block": {"kind": "tap"}}]}', "label is null": '{"actions": [{"label": null, "block": {"kind": "tap"}}]}',
		"hint is a number": '{"actions": [{"label": "a", "hint": 5, "block": {"kind": "tap"}}]}', "no block": '{"actions": [{"label": "a"}]}',
		"block is text": '{"actions": [{"label": "a", "block": "tap"}]}', "block is empty": '{"actions": [{"label": "a", "block": {}}]}',
		"block is a list": '{"actions": [{"label": "a", "block": []}]}', "unknown key": '{"actions": [{"label": "a", "block": {"kind": "tap"}, "icon": 1}]}',
		"key in another case": '{"actions": [{"Label": "a", "block": {"kind": "tap"}}]}',
	}
	for name: String in cases:
		var loaded := GateriQuickActions.parse(cases[name], "quick_actions.json")
		_check(not (loaded["errors"] as PackedStringArray).is_empty() and (loaded["actions"] as Array).is_empty(), "quick actions: %s is refused and loads nothing" % name)
	var two_bad := GateriQuickActions.parse('{"actions": [\n{"label": "a", "block": {"kind": "tap"}},\n{"label": 5, "block": {"kind": "tap"}},\n{"label": "c"}\n]}', "q.json")
	var lines := "\n".join(two_bad["errors"] as PackedStringArray)
	_check((two_bad["errors"] as PackedStringArray).size() == 2 and lines.contains("q.json line 3") and lines.contains("q.json line 4") and (two_bad["actions"] as Array).is_empty(),
			"quick actions: two bad entries are both named by their lines and the good one before them loads nothing (%s)" % lines.replace("\n", " | "))
	_check((GateriQuickActions.load_file("res://no/such/quick_actions.json")["errors"] as PackedStringArray).is_empty(), "quick actions: a missing file is no error")
	var dir := "user://hostile_quick_actions"
	DirAccess.make_dir_recursive_absolute(dir)
	var path := "%s/%s" % [dir, "bad.json"]
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string('{"actions": [{"label": 5}]}')
	file.close()
	_check(not (GateriQuickActions.load_file(path)["errors"] as PackedStringArray).is_empty(), "quick actions: a bad file on disk is refused")
	DirAccess.remove_absolute(path)
	# The target is a folder: the folder can be made, the file cannot be opened.
	var blocked := "%s/blocked.json" % dir
	DirAccess.make_dir_recursive_absolute(blocked)
	_check(not GateriQuickActions.save([{"label": "a", "block": {"kind": "tap"}}] as Array[Dictionary], blocked).is_empty(), "quick actions: a save that cannot be written says so")
	DirAccess.remove_absolute(blocked)
	DirAccess.remove_absolute(dir)


func _flags() -> void:
	for flag: String in ["--output=", "--scenario=", "--replay-tape=", "--expect-hash=", "--telemetry="]:
		_check(not GateriScenarioProofArguments.refusal(GateriScenarioProofArguments.parse(PackedStringArray(["--run", flag]))).is_empty(), "flags: %s with no value is refused" % flag)
	for flag: String in ["--expect-ticks=many", "--expect-ticks=1.5", "--speed=fast"]:
		_check(not GateriScenarioProofArguments.refusal(GateriScenarioProofArguments.parse(PackedStringArray(["--replay-tape=t.json", flag]))).is_empty(), "flags: %s is refused" % flag)
	_check(GateriScenarioProofArguments.refusal(GateriScenarioProofArguments.parse(PackedStringArray(["--run", "--scenario=x", "--output=out"]))).is_empty(), "flags: the control run is not refused")


func _check(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL ", label)
