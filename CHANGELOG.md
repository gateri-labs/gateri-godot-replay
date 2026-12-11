# Changelog

## 1.2.3

The README, store text and changelog were rewritten in plainer language. No code change.

## 1.2.2

### Fixed

- Delete, then Save as: the name box no longer shows the Delete question above the name.
- Discard now puts the scenario back as it is on disk. Before, the edits stayed in memory without the star, and opening a
  take of the same scenario kept them.
- Keep take refuses a take that was recorded before the last edit of its scenario, and says so. A kept take whose scenario
  was edited and saved after it shows "recorded before the last edit" in the Library.
- Restart and the timeline ruler now do what Play does: they run your take if you have one, and the actions if not. The
  time readout shows the length of what is playing.
- The unsaved star clears the Library and the transport at once when a scenario is opened. The window title is only written
  when it changes.
- The recording banner says "Press Stop" only when the Stop button is on screen.
- The editor's Record button opens the workbench in its own window and will not open a second one while the first is open.
  Its tooltip and the file notes now say that this window has no editor Output or Stop button. Godot reads its game
  window setting once when the editor starts, so a plugin cannot switch it for one run.
- The release zip is built from the files git tracks, so editor scratch files cannot ride along. The internal design notes
  in docs/design are no longer in the zip.

## 1.2.1

### Fixed

- Stopping a take in the workbench no longer hashes the open scenario once for every panel. It is worked out once a frame
  and again after each edit, so closing a take is quick again with the Pro panels open.

## 1.2.0

First public release. Tested on Linux with Godot 4.7.2.

### What's in it

- A headless command line with `run`, `replay`, `verify` and `judge`. `verify` replays a tape in a fresh process. If
  the replay differs, it names the first tick and field, with both values.
- A runtime domain stamp on every tape. A tape recorded on a different engine build, operating system, CPU type or C
  library is refused as `FOREIGN_DOMAIN` and never reported as a bug in your game.
- Best-effort mode. Set `"exactness": "best_effort"` in a scenario, or pass `--best-effort` to `run`, `replay` or
  `verify`. A divergence prints `REPLAY_INEXACT first_tick=<n> fields=<k>` and exits 5.
- `replay --video` renders a replay to a video, with the tick stamped on the picture and the pointer's cursor drawn.
- The workbench window. Pick a scenario, play it, record a live take, replay it and verify it. A live take stops at
  3,600 ticks, which is 60 seconds at 60 Hz. Runs, tapes, `replay`, `verify` and `judge` have no limit.
- Workbench controls that work like a video editor. Play plays what you have now, which is your new take after a
  recording. The ⋯ menu plays the original recording or reverts to it. Space plays or pauses, the period steps, and
  Stop, F4 or Esc ends a take. The timeline zooms and scrolls, so a long run keeps readable times. Cinema view shows
  only the game. Esc or its Exit button brings the panels back. The timeline shows a take's own inputs, a row per actor
  and channel.
- A Scenarios dock in the editor, with a Record toolbar button, a FileSystem context menu and an inspector row for UI
  targets.
- `GateriInputMapActorAdapter`. `from_input_map()` turns every `InputMap` action into a channel, and the adapter
  records live takes. A game that reads the `InputMap` needs no adapter code.
- Mouse and UI input. A `POINTER` channel is replayed as real mouse events by `GateriPointerActorAdapter`. The
  `point`, `click`, `drag` and `scroll` blocks can target a control by name.
- Quick actions for the workbench, read from `res://gateri_replay/quick_actions.json` or generated from the actor's
  channels.
- An optional GdUnit4 bridge in `addons/gateri_replay_gdunit/`, built for GdUnit4 6.2.0.
- Four examples in `examples/`: `inputmap_quickstart`, `nondeterministic`, `state_3d` and `ui_pointer`.
- Formats: replay schema 3, scenario document schema 2 and telemetry stream format 3. Tapes in replay schema 1 and 2
  still load. See [docs/FORMATS.md](docs/FORMATS.md).

### Not yet

- Windows is untested. The commands are one line each and run in PowerShell. See "Windows commands" in the README.
- `compare` as its own command.
- A dedicated exit code for `FOREIGN_DOMAIN`, and `--allow-foreign-domain`. Today the refusal exits 1 and names
  `FOREIGN_DOMAIN` in its message.
- GDScript projects only.
