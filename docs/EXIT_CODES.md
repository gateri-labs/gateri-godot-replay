# Exit codes

Five routes are built: `run`, `replay` (with `--video` as an option), `verify`, `judge` and `workbench` (a window. With `--smoke` it exits 0 only when every check held). Every route's exit code is the process's.

| Code | `run` and `replay` | `judge` |
| --- | --- | --- |
| 0 | The pass held: the run completed, and with `--verify-exact` the same-process replay was exact. Or the replayed tape matched every checkpoint. | No divergence. The streams are the same, or the hash columns are the same. |
| 1 | The pass did not hold: the run failed, an exact replay diverged, the tape would not load, belonged to another scenario or carried no checkpoints, or the telemetry stream broke. | A divergence. The first tick and field are printed, or `HASH_MOVED`. |
| 2 | The arguments were refused before any world was built: an unknown flag, no route, contradicting options, a `--scenario` that names nothing the library holds. | Refused or unreadable evidence: a missing file, streams of different formats, a stream that does not verify. |

## One table for Basic and Pro

Basic and its Pro companion share one command line, so they share one table, and a code means one thing in both.

| Code | Meaning |
| --- | --- |
| 0 | It held. |
| 1 | It did not hold: a divergence, a failed run, or a child engine that failed. |
| 2 | The arguments or the evidence were refused before anything was judged. |
| 3 | `FOREIGN_DOMAIN`: the tape was recorded in another runtime domain. Reserved for Basic's dedicated code. Today the refusal exits 1 with the name in the message. |
| 4 | A state leak: Pro's process-state check found state that survived from one run into the next. Pro only. |
| 5 | `REPLAY_INEXACT`: the replay differed from its tape and was judged best effort (`--best-effort`, or `"exactness": "best_effort"` in the scenario). It names the first divergent tick and field count and claims nothing. `replay`, `verify` and `run --verify-exact`. |

A code is never reused for another meaning, so a script may branch on it. Codes are frozen as of 1.0.

A run or replay that would exit 0 exits 1 instead when the game's own scripts raised an engine script error while it ran (a hook that
called a method on null, a bad cast): the line is `SCENARIO_RUN failed: <n> script error(s) raised by the game's own scripts, the first: ...`
(`SCENARIO_PROOF failed: ...` on a replay). A hook that dies returns nothing, so a pass after it proves nothing.

An unknown route prints the list of routes and exits 2. The proof flags are checked before any world is built, and an
unrecognised flag is refused instead of ignored.

## Printed lines

- `SCENARIO_RUN <status> ticks=<n> exact=<bool> output=<dir>`: one line at the end of `run`. `<status>` is `completed` or `failed`.
- `SCENARIO_COLD_REPLAY <status> ticks=<n> checkpoints=<n> exact=<bool> tape=<path>`: the same for `replay`.
- `SCENARIO_COLD_REPLAY diverged at tick <n> (<field>: expected <a>, got <b>).`: the first divergence, printed before the line above.
- `SCENARIO_RUN refused: <reason>`, `SCENARIO_COLD_REPLAY refused: <reason>` and `SCENARIO_VERIFY refused: <reason>`: the arguments or the
  evidence were refused (exit 2).
- `SAME_HASH ticks=<n>` and `HASH_MOVED tick=<n> channel=<id> semantic=<moved|same>`: `judge` below the `full` profile.
- `REPLAY_DIVERGENCE none ticks=<n>`, `REPLAY_DIVERGENCE first_tick=<n> ...`: `judge` at `full`.
- `REPLAY_INEXACT first_tick=<n> fields=<k>`: a best-effort replay that differed, exit 5. `k` is how many fields differed at tick `n`.
  `verify` prints `SCENARIO_VERIFY inexact <tape>` after it.
- `REFUSED <reason>`, `REPLAY_DIVERGENCE unreadable: ...`: `judge`, exit 2.
- A tape file over 128 MB (`GateriScenarioStore.MAX_TAPE_BYTES`) is refused before it is read: `replay` exits 1 (the tape would not load), `verify` exits 2 (refused). `judge` reads telemetry, not tapes.

The four lines above are frozen with the exit codes: the editor's Scenarios dock reads them, and reads a row as passed only when
the exit code and the line agree (exit 0 with no `completed` line, or with `exact=false`, is an error row, never a pass).

## `FOREIGN_DOMAIN`

A tape from another runtime domain is refused as `FOREIGN_DOMAIN` before a tick is judged. Today that arrives through
`replay`'s load failure, so the exit code is 1 and the name is in the message. The dedicated exit code is 3 (see the table above) and comes with
`--allow-foreign-domain`, both planned for a later release.

## `verify`

`verify` prints one `SCENARIO_VERIFY` line. Exit 0: every checkpoint was equal. Exit 1: the replay differed or a child engine
failed (the child's own divergence line, naming the first tick and field, is printed before it). Exit 2: the arguments or
the tape were refused before any child started, for example a tape whose envelope version is not 3 or whose file was
edited (`SCENARIO_VERIFY refused: ...`). The same exit 2 when `verify --scenario=<id>` names a scenario the library does not hold.

## `replay --video`

The exit code is the replay judge's. A movie rate that is not the tape's tick rate is refused with exit 2, and no movie is written.

## Planned

`compare <a> <b>`, which gives `SAME_HASH` or `HASH_MOVED` with the rerun command, and the dedicated `FOREIGN_DOMAIN` code
are not built yet.
