# Gateri Replay: GdUnit4 bridge

Replays a recorded tape from a GdUnit4 test. A failing test's message is the first-divergence line, so the JUnit report
names the tick and field. Built for GdUnit4 6.2.0. Session hooks need 5.1 or later. It uses only the public classes of
`addons/gateri_replay/`.

| Folder | Holds |
| --- | --- |
| `session/` | `GateriScenarioGdUnitSession` reads the fixed rate a test session declares. `GateriScenarioGdUnitSessionHook` is a GdUnit4 session hook that stops a session with no declared rate before any test runs |
| `replay/` | `GateriScenarioGdUnitReplay`. Its `record()` and `replay()` run the command line in a fresh engine process and return the exit code, the output and the verdict line |
| `suite/` | `GateriScenarioGdUnitSuite`, a `GdUnitTestSuite` base class with `assert_tape_replays(tape, scenario)` and `record_exact_tape(scenario, output_dir)` |

## Use

```gdscript
extends GateriScenarioGdUnitSuite

func test_the_dodge_replays() -> void:
    assert_tape_replays("res://scenarios/dodge.tape.json", "dodge")
```

A replay only counts at the tick rate it was recorded at. A script can't read the engine's `--fixed-fps <n>` flag, so you
declare the rate twice. Pass `--fixed-fps <n>` in the command that starts GdUnit, and set the same value in the environment
variable `<prefix>GDUNIT_FIXED_FPS`. The prefix is the `gateri_replay/proof/environment_prefix` setting, `GATERI_REPLAY_` by
default. Every child process the bridge starts gets that rate.

With no declared rate, a test fails and its message says why. To stop the session before the first test instead, add the path
of `GateriScenarioGdUnitSessionHook` to GdUnit4's session hooks.

## Export

This bridge and GdUnit4 are test code. Exclude `addons/gdUnit4/*` and `addons/gateri_replay_gdunit/*` in every export preset.
Step B-16 of the start guide shows how.

The exclude also avoids a crash. On Godot 4.7.2, a headless `--export-pack` aborts at exit when the project contains GdUnit4's
folder. We measured exit 0 with the exclude and exit 134 without it. If it still aborts, export from a project without that
folder, or use Godot 4.8-beta3 or later. Don't work around it by exporting a second time.
