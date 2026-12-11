# 6. Read a divergence

Guide step [B-13](../START_GUIDE.md#b-13). Every route prints one verdict line and ends with an exit code: 0 held, 1 did not hold, 2 refused, 5 best-effort difference ([EXIT_CODES.md](../EXIT_CODES.md)).

When a replay differs it prints the first divergence before the verdict:

```
SCENARIO_COLD_REPLAY diverged at tick 30 (walker.x: expected 0.4333, got 0.4338).
```

Read it left to right. Tick 30 is the first tick whose state differs from the tape. `walker.x` is the field. The two numbers are the tape's value and your game's value. Fix the first field, not the last: later fields often differ only because of it. [DETERMINISM_GUIDE.md](../DETERMINISM_GUIDE.md) lists what usually causes one.

## Compare two runs

Record both at the `full` profile (the default for `run`), then:

```
godot --headless --fixed-fps 60 --path . --script res://addons/gateri_replay/cli/main.gd -- judge out/a out/b
```

Two identical runs of Gemleap's `jump_full` print:

```
REPLAY_DIVERGENCE none ticks=102 epsilon=1e-06
```

and exit 0. When they differ you get `REPLAY_DIVERGENCE first_tick=<n> ...` with each differing field and both values, and exit 1. Below the `full` profile, `judge` only answers `SAME_HASH` or `HASH_MOVED`: rerun at `full` to see the field.

A game driven by the mouse diverges the same way. In this strategy game a recorded click lands on the TRAIN WORKER button. The game was changed so the button moved, and the replay's click at the first divergent tick (689) now misses it:

![The first divergent tick of a mouse-driven game: the recorded click misses the moved TRAIN WORKER button](img/b13-pointer-game-divergence.png)

## Watch it

Give `replay` the tape as its first argument (not as `--replay-tape=`) and add `--video`:

```
godot --headless --fixed-fps 60 --path . --script res://addons/gateri_replay/cli/main.gd -- replay out/jump_full/tape.json --scenario=jump_full --video=out/replay.avi
```

The movie has the tick stamped on every frame. It needs a display. On a server run it under `xvfb-run -a`.

If your game cannot be made repeatable, say so with `--best-effort` (or `"exactness": "best_effort"` in the scenario). A replay that differs then ends with `REPLAY_INEXACT first_tick=<n> fields=<k>` and exit 5, and claims nothing. See [guide step B-15](../START_GUIDE.md#b-15).

Next: [cap, export, uninstall](07-cap-export-uninstall.md).
