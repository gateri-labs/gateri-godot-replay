class_name GateriScenarioGdUnitReplay
extends RefCounted
## One toolkit command run in a fresh engine process, and how it ended.
##
## A replay is only proof in a process that has run nothing else, and the toolkit's command line is that process's
## front door (`cli/main.gd`), so the bridge starts it as a child instead of reaching into the running
## session's tree. The child gets the session's declared fixed rate.

## The process's exit code: 0 passed, 1 diverged or failed, 2 refused (`GateriScenarioProof`).
var exit_code := -1
## Everything the child printed, standard output and error together.
var output := ""
## The line that says how it ended: the divergence or failure line, else the verdict line, else the last line.
var verdict_line := ""


func passed() -> bool:
	return exit_code == 0


## Records `scenario` (a slug, uuid, name or path the project's store resolves), replays the tape in the same child and
## judges it per tick (`--verify-exact`). The tape lands at `<output_dir>/tape.json`.
static func record(scenario: String, output_dir: String) -> GateriScenarioGdUnitReplay:
	return _execute(["run", "--scenario=%s" % scenario, "--verify-exact", "--output=%s" % output_dir])


## Replays a persisted tape in a fresh process and judges it by its checkpoints.
static func replay(tape_path: String, scenario: String) -> GateriScenarioGdUnitReplay:
	return _execute(["replay", "--replay-tape=%s" % tape_path, "--scenario=%s" % scenario])


static func _execute(route_arguments: PackedStringArray) -> GateriScenarioGdUnitReplay:
	var result := GateriScenarioGdUnitReplay.new()
	var refusal := GateriScenarioGdUnitSession.refusal()
	if refusal != "":
		result.exit_code = 2
		result.output = refusal
		result.verdict_line = refusal
		return result
	var arguments := PackedStringArray([
		"--headless", "--fixed-fps", str(GateriScenarioGdUnitSession.fixed_rate()),
		"--path", ProjectSettings.globalize_path("res://"),
		"--script", "res://addons/gateri_replay/cli/main.gd", "--"])
	arguments.append_array(route_arguments)
	var lines: Array = []
	result.exit_code = OS.execute(OS.get_executable_path(), arguments, lines, true)
	result.output = "\n".join(PackedStringArray(lines))
	result.verdict_line = _verdict_line(result.output, result.exit_code)
	return result


static func _verdict_line(text: String, code: int) -> String:
	var verdicts: Array[String] = []
	var last := ""
	for raw: String in text.split("\n"):
		var line := raw.strip_edges()
		if line.is_empty():
			continue
		last = line
		if line.begins_with("SCENARIO_"):
			if code != 0 and (line.contains(" diverged") or line.contains(" failed") or line.contains(" does not match")):
				return line
			verdicts.append(line)
	return verdicts.back() if not verdicts.is_empty() else last
