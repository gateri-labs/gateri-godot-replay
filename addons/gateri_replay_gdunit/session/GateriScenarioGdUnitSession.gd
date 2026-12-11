class_name GateriScenarioGdUnitSession
extends RefCounted
## What a GdUnit4 session must state before a scenario test may run in it.
##
## A scenario tape replays exactly only at the rate it was recorded at, and the engine paces a headless run by the wall
## clock unless `--fixed-fps <n>` is given; no script can read that flag back (it never reaches the command line a script
## sees). So the wrapper that starts the session declares the rate it passed, in the environment switch below, and the
## bridge hands the same rate to every child process it starts. A session with no declared rate is refused, never run
## at an assumed one.

## The switch's name under the toolkit's environment prefix (`GateriScenarioProofArguments.environment()`).
const FIXED_FPS_SWITCH := "GDUNIT_FIXED_FPS"


## The environment variable's full name: the switch under the project's prefix.
static func variable_name() -> String:
	var prefix := String(ProjectSettings.get_setting(GateriScenarioProofArguments.ENVIRONMENT_PREFIX_SETTING, GateriScenarioProofArguments.ENVIRONMENT_PREFIX_DEFAULT))
	return prefix + FIXED_FPS_SWITCH


## The rate the session declared, or 0 when it declared none or an unusable one.
static func fixed_rate() -> int:
	var declared := GateriScenarioProofArguments.environment(FIXED_FPS_SWITCH)
	return int(declared) if declared.is_valid_int() and int(declared) > 0 else 0


## "" when the session may run scenario tests, else why it may not.
static func refusal() -> String:
	if fixed_rate() > 0:
		return ""
	return "Scenario tests need a session started with a fixed tick rate: pass `--fixed-fps <n>` to the engine and set %s=<n> to the same value (got %s)." % [
		variable_name(), "nothing" if GateriScenarioProofArguments.environment(FIXED_FPS_SWITCH).is_empty() else "'%s'" % GateriScenarioProofArguments.environment(FIXED_FPS_SWITCH)]
