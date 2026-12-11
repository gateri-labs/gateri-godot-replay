![Gateri Replay: Gateri tools for Godot 4](docs/media/banner.png)

# Gateri Replay

[itch.io](https://ITCH_USER.itch.io/gateri-replay) · [Godot Asset Library](https://godotengine.org/asset-library/asset/ASSET_LIBRARY_ID_REPLAY) · [Docs](docs/START_GUIDE.md) · [Issues](https://github.com/gateri-labs/gateri-godot-replay/issues) · MIT licence

Gateri Replay records a run of your Godot 4 game and replays it in a fresh process. If the replay doesn't match, it tells you the tick, the field and both values. It's for games that step on a fixed tick. It's free, under the MIT [licence](LICENSE).

Gateri Replay Pro is a separate paid add-on with suites of tapes, baselines and divergence clips. You don't need it to use this one.

![The Gateri Replay workbench in the Godot editor. A Gemleap take has been recorded and played back, its inputs show on the timeline, and the status bar reads Verify passed: matches 100%.](docs/media/workbench.png)

*The workbench with a recorded take and a passing verify.*

Version 1.2.3. Tested on Linux with Godot 4.7.2. We haven't tested on Windows yet. If you try it, tell us how it went.

The Windows form of every command is in [Windows commands](#windows-commands).

## Prerequisites

You need Godot 4.7.x and a GDScript project. Run every command with `--fixed-fps <your tick rate>`.

Exact replay needs a game that decides each tick from the recorded input and its own state. If yours doesn't yet, two
things show you where: the first-divergence report, and best-effort mode (`--best-effort`), which prints
`REPLAY_INEXACT first_tick=<n> fields=<k>` and exits 5.

A game that reads the `InputMap` needs no adapter code. Use `GateriInputMapActorAdapter.from_input_map()`.

There is more detail in [docs/START_GUIDE.md](docs/START_GUIDE.md#prerequisites), and runnable examples in [examples/](examples/).

## The problem

Replay bugs are quiet. An unseeded random number, a node-tree order that changed or a float that came out different on another machine, and you find out weeks later. A run can also wander off in the middle and come back, so a matching final score proves very little.

The tape holds the inputs of a run, recorded on a fixed tick, and your game's state at checkpoints. Replay it in a new process and the state has to match at every checkpoint. If it doesn't, you get the tick, the field and both values.

It checks your game. It doesn't make it deterministic.

## Try it with Gemleap

Gemleap is our small sample game, and it has Gateri Replay already set up. You need
[Godot 4.7.2](https://godotengine.org/download) on your `PATH` (or `GODOT` set to its path).

```
git clone https://github.com/gateri-labs/gemleap
cd gemleap
tests/replay.sh
```

`tests/replay.sh` takes under a minute. It records eight short runs of the game and replays each one in a fresh
process. Then it edits the gravity in a copy of the game, and shows the tool catching the change and naming the first
tick and field that moved.

The workbench is a window where you pick a run, play it, replay it and verify it. To open it on the game:

```
godot --path . --script res://addons/gateri_replay/cli/main.gd -- workbench
```

![Gemleap running inside the workbench while a take is being recorded, with a red recording banner at the top and a Record button in the bar underneath.](docs/media/recording.png)

*Recording a take in the workbench.*

## Install

1. Get the add-on: search **Gateri Replay** in the editor's AssetLib tab, or download the zip from itch.io, or clone this repository. Copy `addons/gateri_replay/` into your project's `addons/` folder.
2. In Project Settings, Plugins, enable Gateri Replay. This registers its settings and adds the editor parts: a Scenarios panel, a Record toolbar button, a FileSystem context menu, an inspector row for UI targets and two shortcuts (Alt+Shift+F5 and Alt+Shift+F8). It adds no autoload.
3. Optional: copy `addons/gateri_replay_gdunit/` as well if you use GdUnit4 and want tapes checked from your tests.

## First record and replay in your game

[docs/START_GUIDE.md](docs/START_GUIDE.md) has a whole host and adapter to copy, as numbered steps B-1 to B-17. A new game takes about
ten minutes and one 40-line script. The short version:

1. **Write a host.** One scene whose root script extends `GateriScenarioHost`. It builds your world for a scenario and
   hands over your actors. Point the project at it with `gateri_replay/host_scene` in Project Settings.
2. **Import once, then run a scenario.** The command line needs Godot's class cache, which a project builds the first time it is imported. A fresh clone or a CI box has none. Run `godot --headless --path . --import` first, or every command exits 1 with parse errors. A scenario is a short JSON file in `res://scenarios/` that says which inputs are held when. The guide
   has one. `--fixed-fps` must match your tick rate. Without it, a headless Godot paces physics to the wall clock.

   ```
   godot --headless --fixed-fps 60 --path . --script res://addons/gateri_replay/cli/main.gd -- run --scenario=hold_right --verify-exact --output=out/hold_right
   ```

   It prints a `SCENARIO_RUN completed ... exact=true` line and writes a tape into `out/hold_right/`. Exit 0 means it held.
3. **Verify the tape in a fresh process.**

   ```
   godot --headless --fixed-fps 60 --path . --script res://addons/gateri_replay/cli/main.gd -- verify out/hold_right/tape.json
   ```

   Exit 0 and `SCENARIO_VERIFY verified out/hold_right/tape.json` means a process that ran nothing else got the same
   state at every checkpoint. Commit the tape and run this step in CI.

Or use the workbench. Run the `workbench` command above, press Record (F4), play, stop, then Verify.

Opening, playing, replaying and verifying work with any host. Recording needs an actor that reports what it consumed
(`records_consumed_intent()`), or a pointer actor. The guide's example host has neither. See [docs/WORKBENCH.md](docs/WORKBENCH.md).

### Windows commands

Every engine command in this repository is one line and runs in PowerShell with the console build of the engine, for example
`& "C:\Tools\Godot\Godot_v4.7.2-stable_win64_console.exe" --headless --fixed-fps 60 --path . --script res://addons/gateri_replay/cli/main.gd -- <command>`.
`tools/check.sh` needs bash (Git Bash or WSL), `python3` and `curl`. Set `GODOT` to the engine binary and `GDUNIT_DIR` to a GdUnit4 addon folder.

## How long checks take

We measured these on a 4-core Linux cloud machine with Godot 4.7.2, headless, with no GPU. Most of the time is your game's own cost
per tick. A replay runs as fast as the game can step. A verify takes one engine start-up, 2 to 3 seconds, plus the play time
divided by how much faster than real time your game steps.

| What | Time |
| --- | --- |
| Import a fresh clone of a small game (two `--import` passes) | 5 s for Gemleap |
| Start the engine and quit | 0.3 s with the cache, 2 to 3 s for a `verify` or a `run` |
| Record a 4.5 s scenario (272 ticks) and verify its tape in a fresh process | 1.5 s and 2.6 s |
| Verify a 36 s mouse-driven match (2,144 ticks, a real-time-strategy game) | 8 s, about 4 times faster than real time |
| Verify a 51 s match (3,071 ticks) | 12 s |
| All eight Gemleap scenarios: record each, verify each, replay them chained, and check that two planted changes are caught (`tests/replay.sh`) | 54 s |

You import once, then pay a few seconds per tape. A hundred short tapes take minutes. Recording a take by playing runs in real
time. Verifying and replaying from the command line run faster.

## Running in CI

Verify a few tapes on every push, and the whole set on a schedule or a tag. The workflow below does that. It is Linux only,
caches the engine download and the import, and sets a timeout. Save it as `.github/workflows/replay.yml` and change the three
values at the top.

```yaml
name: replay
on:
  push:
  pull_request:
  schedule:
    - cron: "0 3 * * 1"      # the full set, weekly
  workflow_dispatch:
env:
  GODOT_VERSION: "4.7.2"
  GODOT_SHA256: "cadd3204e728a35d3f13adb7fd0d7902636b79f6b95c40c265eb73b6c35329e4"   # the zip below, from tools/godot-versions.tsv
  SMOKE_TAPES: "tapes/smoke"                                                       # a folder of the tapes to run on every push
jobs:
  verify:
    runs-on: ubuntu-latest
    timeout-minutes: 15
    steps:
      - uses: actions/checkout@v4
      - uses: actions/cache@v4
        id: engine
        with:
          path: ~/godot
          key: godot-${{ env.GODOT_VERSION }}
      - name: Download the engine
        if: steps.engine.outputs.cache-hit != 'true'
        run: |
          mkdir -p ~/godot && cd ~/godot
          curl -fsSL -o godot.zip "https://github.com/godotengine/godot-builds/releases/download/${GODOT_VERSION}-stable/Godot_v${GODOT_VERSION}-stable_linux.x86_64.zip"
          echo "${GODOT_SHA256}  godot.zip" | sha256sum -c -
          unzip -q godot.zip && rm godot.zip
      - uses: actions/cache@v4
        with:
          path: .godot
          key: import-${{ env.GODOT_VERSION }}-${{ hashFiles('project.godot', 'addons/**', '**/*.gd') }}
      - name: Import (twice: the first pass can parse a script before its images exist)
        run: |
          GODOT=$(ls ~/godot/Godot_v*)
          echo "GODOT=$GODOT" >> "$GITHUB_ENV"
          "$GODOT" --headless --path . --import || true
          "$GODOT" --headless --path . --import
      - name: Verify the smoke tapes
        run: |
          for tape in ${SMOKE_TAPES}/*.tape.json; do
            "$GODOT" --headless --fixed-fps 60 --path . --script res://addons/gateri_replay/cli/main.gd -- verify "$tape"
          done
      - name: Verify every tape (weekly, or by hand)
        if: github.event_name == 'schedule' || github.event_name == 'workflow_dispatch'
        run: |
          for tape in $(find tapes -name '*.tape.json'); do
            "$GODOT" --headless --fixed-fps 60 --path . --script res://addons/gateri_replay/cli/main.gd -- verify "$tape"
          done
```

Use `--fixed-fps` equal to your tick rate. Add a tag trigger (`tags: ["v*"]` under `push`) if you want the full set on a release.

What to expect:

- **A tape replays exactly only in the runtime domain that recorded it.** A runtime domain is one engine build, operating system,
  CPU type and C library. A tape you recorded on your own machine can be refused on the runner as `FOREIGN_DOMAIN`. That isn't a
  bug in your game. There are two ways round it. Record the smoke tapes on the runner, with a `workflow_dispatch` job that runs
  `run --verify-exact` and uploads the `out/` folder as an artifact for you to commit. Or run `run --verify-exact` in CI in place
  of `verify`. It records and replays inside one job, and still catches nondeterminism.
- **Expect a job of one to two minutes.** Importing a small game and verifying eight short tapes is about 30 seconds of work, plus
  the runner's start-up and checkout. We haven't measured this on a hosted runner. A game with many large assets takes longer to
  import, which is why the workflow caches `.godot`.
- **Cost.** GitHub's hosted runners are free for public repositories. Private repositories get a monthly allowance. See
  [GitHub Actions billing](https://docs.github.com/en/billing/concepts/product-billing/github-actions) for today's numbers.
- Windows and macOS runners cost more per minute. This workflow doesn't use them.

## What it does

A tape holds the inputs each actor consumed on every tick, plus checkpoints of your game's state. The checkpoints matter because a run that diverges and then reconverges looks fine at the end.

`run` records a scenario and replays it once in the same process. That catches resets that leak state between runs. `replay` replays a saved tape in a fresh process, because process history, meaning what ran before, can hide a bug. `verify` replays a tape in a child process that has run nothing else. `judge` compares two runs and names the first tick and field that differ. `replay --video` renders the replay as a movie with the tick stamped on every frame.

Every telemetry channel is hashed on every tick, so you don't need a huge log to find the first tick that differs.

The workbench is a window where you open a scenario, play it, record a take, replay it and verify it. Mouse and pointer input is recorded and replayed as real events, so UI and strategy games can be tested.

There's an event door for the input map, off by default. Without it, focus navigation and `_input` handlers never see a replayed press. A bridge to GdUnit4 puts replay checks in your own test suite.

Every tape carries a runtime domain stamp, so a tape from a different machine doesn't look like a bug in your game.

## Real output

This is `verify` on a tape, replayed on a host whose walker moves 0.1 percent faster than the one that recorded it. The case comes from `tests/bare_project/`, and `tools/check.sh` runs it.

```
[scenario] Replay DIVERGED from the tape at tick 30, first on walker.x. This run is not exact evidence.
SCENARIO_COLD_REPLAY diverged at tick 30 (walker.x: expected 0.4333, got 0.4338).
SCENARIO_VERIFY failed run-a/tape.json (replay exited 1)
```

`judge` on two runs gives the same kind of answer from the telemetry streams. Below the `full` capture profile it answers
from the hash columns alone, `SAME_HASH` or `HASH_MOVED`, and you rerun at `full` to see the field. See
[docs/START_GUIDE.md](docs/START_GUIDE.md) for a whole run and [docs/EXIT_CODES.md](docs/EXIT_CODES.md).

## If something goes wrong

| You see | It means | What to do |
| --- | --- | --- |
| `FOREIGN_DOMAIN` | The tape was recorded in a different runtime domain: another engine build, operating system, CPU type or C library. | Record it again on the machine that will replay it. This is not a bug in your game. |
| `diverged at tick N (field: expected A, got B)` | Your game's state differs from the tape at that tick. | Read [docs/DETERMINISM_GUIDE.md](docs/DETERMINISM_GUIDE.md). The field names the system to check first. Fix the first field, not the last. |
| Exit 2, `Unrecognised argument: ...` | The command was refused before anything ran. | Check the flag spelling against [docs/EXIT_CODES.md](docs/EXIT_CODES.md). |
| Exit 2, `gateri_replay/host_scene names no scene whose root is a GateriScenarioHost` | The project does not point at a host. | Set `gateri_replay/host_scene` in Project Settings (step 1 above). |
| Exit 2, `No scenario matched '...'` | The scenario name is not in the scenario folders. | `--scenario=` takes the file name without `.scenario.json`, the `name` or the `uuid`. |
| `replay --video` says the child engine needs a display | A server has no screen. | Run it under a virtual display, for example `xvfb-run -a godot ...`. |
| A replayed mouse click misses | The game was shown at a different logical size. | Keep the host's fixed `viewport_size()`. See [docs/design/POINTER_AND_UI_INPUT.md](docs/design/POINTER_AND_UI_INPUT.md). |

## Why it is built this way

**No autoload, and no game classes in the core.** The runner is a node you add. You write a host scene that names your
world and your actors, so the addon never needs to know your game.

**A tape only counts in the runtime domain that recorded it.** The tape records the engine version, the platform, the
loaded native libraries and a fingerprint of the C library's maths. A replay in a different domain is refused as
`FOREIGN_DOMAIN` before any tick is compared. "Another machine" and "your game diverged" are different problems, and
we didn't want one reported as the other.

**Everything runs from the command line.** A tool that needs the editor can't run in CI. The workbench is there to
help you make your first tape. The editor dock starts the same commands as child processes and shows what they print.

## What it can't do

- It checks whether your game replays, and shows you where it doesn't. It doesn't make a game deterministic. Read
  [DETERMINISM_GUIDE.md](docs/DETERMINISM_GUIDE.md) first.
- A tape replays exactly inside one runtime domain only. It won't replay across CPU architectures, across Windows and
  Linux, or across engine or physics versions. Two Linux machines can be two domains.
- GDScript projects only. A C# class can't extend a GDScript base class.
- Not built yet: `compare` as its own command, and `--allow-foreign-domain`. See [CHANGELOG.md](CHANGELOG.md).

## Editions

| | Basic (this repository) | Pro |
| --- | --- | --- |
| Record, replay, verify, judge, replay video | Yes | Yes |
| Workbench: record, replay, verify | Yes, up to 60 seconds per live take | Yes |
| Mouse and pointer input | Yes | Yes |
| Suites of tapes: chain verify, baselines, state-leak check | No | Yes |
| Recipe editor, derive a recipe from a take, branch and batch panels | No | Yes |
| Divergence clips | No | Yes |
| Licence | MIT | Per-developer licence |
| Cost | Free | Paid, one licence per developer |

Gateri Replay Pro is sold on itch.io for $15 per developer. A live take is limited to 60 seconds in Basic and has no limit in Pro.

## Licence

MIT. See [LICENSE](LICENSE).

## Support

Open a GitHub issue with the tape, the command and its output.

Made by Gateri.
