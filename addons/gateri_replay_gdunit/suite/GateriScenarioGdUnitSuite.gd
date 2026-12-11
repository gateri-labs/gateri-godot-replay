class_name GateriScenarioGdUnitSuite
extends GdUnitTestSuite
## A GdUnit4 suite base for scenario tests. A test that replays a tape fails with the toolkit's own first-divergence
## line as its message, so the JUnit report names the tick and field without a second tool.


## Fails the test unless the tape replays exactly in a fresh process.
func assert_tape_replays(tape_path: String, scenario: String) -> void:
	var replay := GateriScenarioGdUnitReplay.replay(tape_path, scenario)
	assert_bool(replay.passed()).override_failure_message(replay.verdict_line).is_true()


## Records `scenario` into `output_dir` and fails the test unless its exact replay held; returns the tape's path.
func record_exact_tape(scenario: String, output_dir: String) -> String:
	var recording := GateriScenarioGdUnitReplay.record(scenario, output_dir)
	assert_bool(recording.passed()).override_failure_message(recording.verdict_line).is_true()
	return output_dir.path_join("tape.json")
