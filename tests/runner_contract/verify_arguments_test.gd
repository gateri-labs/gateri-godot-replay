extends SceneTree
## The argument builders of the `verify` route, public statics the editor dock calls too: a dock run and `verify` start the
## same child engine with the same words, so they cannot drift. Pure functions of their inputs; no child is started.

var _passed := 0
var _failed := 0


func _initialize() -> void:
	var entry := "res://addons/gateri_replay/cli/main.gd"
	_check(GateriScenarioVerify.child_arguments(entry, 60, ["run", "--scenario=a"], "/p") == PackedStringArray(
			["--headless", "--fixed-fps", "60", "--path", "/p", "--script", entry, "--", "run", "--scenario=a"]),
			"child_arguments: headless, tick rate, the named project, the entry script, then the route words after --")
	var own := OS.get_cmdline_args()
	var own_path_at := own.find("--path")
	var inherited := GateriScenarioVerify.child_arguments(entry, 30, ["replay"])
	_check(inherited.has("--path") == (own_path_at >= 0 and own_path_at + 1 < own.size()),
			"child_arguments: an empty project path inherits this process's --path, or names none")
	_check(inherited.slice(inherited.size() - 4) == PackedStringArray(["--script", entry, "--", "replay"]),
			"child_arguments: the route always ends the list")
	_check(GateriScenarioVerify.record_route("s", "/o") == ["run", "--scenario=s", "--output=/o"],
			"record_route: run, the scenario, the output")
	_check(GateriScenarioVerify.replay_route("t.json", "s", -1, "") == ["replay", "--replay-tape=t.json", "--scenario=s"],
			"replay_route: no expectation words without expectations")
	_check(GateriScenarioVerify.replay_route("t.json", "s", 0, "h") == [
			"replay", "--replay-tape=t.json", "--scenario=s", "--expect-ticks=0", "--expect-hash=h"],
			"replay_route: zero ticks and a hash are both expectations")

	var directory := ProjectSettings.globalize_path("res://").path_join("recording_expectation_fixture")
	DirAccess.make_dir_recursive_absolute(directory)
	var missing := GateriScenarioVerify.recording_expectation(directory)
	_check(String(missing["error"]).contains("wrote no result.json under") and int(missing["ticks"]) == -1,
			"recording_expectation: no result.json is an error, not an expectation")
	_write(directory.path_join("result.json"), "[1, 2]")
	_check(not String(GateriScenarioVerify.recording_expectation(directory)["error"]).is_empty(),
			"recording_expectation: a result.json that is not an object is an error")
	_write(directory.path_join("result.json"), '{"status": "completed"}')
	_check(not String(GateriScenarioVerify.recording_expectation(directory)["error"]).is_empty(),
			"recording_expectation: an object with no result is an error")
	_write(directory.path_join("result.json"), '{"result": {"ticks": 12, "final_state_hash": "abc"}}')
	var read := GateriScenarioVerify.recording_expectation(directory)
	_check(String(read["error"]).is_empty() and int(read["ticks"]) == 12 and String(read["hash"]) == "abc",
			"recording_expectation: ticks and final state hash read from result.json")
	DirAccess.remove_absolute(directory.path_join("result.json"))
	DirAccess.remove_absolute(directory)
	print("VERIFY_ARGUMENTS %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)


func _check(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL ", label)
