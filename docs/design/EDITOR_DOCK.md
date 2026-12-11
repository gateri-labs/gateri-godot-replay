# Editor integration: the Scenarios dock (design)

Status: built (the Basic dock). The differences from this spec are in section 3a. The record button and UI target inspector (the record button) and the Pro panels build on its seams. Modelled on GdUnit4 6.2's editor plugin (inspector dock, `GdUnitCommandTestSession`, context menu handlers,
shortcuts), read in the first host game's vendored `addons/gdUnit4/`.

## 1. What GdUnit does, and what we keep

| GdUnit4 | Kept as | Changed because |
| --- | --- | --- |
| `GdUnitCommandTestSession.execute()` starts the runner with `OS.create_process(OS.get_executable_path(), ["--no-window", "--path", <project>, <runner scene>])` and kills it with `OS.kill(pid)` | Every job is a child engine on `OS.get_executable_path()` with `--path <project>`. Cancel is `OS.kill(pid)` | We start leaf CLI routes with `OS.execute_with_pipe` instead, so the verdict lines are read from the child's own stdout and stderr. No TCP server |
| Events stream back over a TCP server (`GdUnitServer`, `GdUnitTcpClient`) | Dropped | Our CLI already prints one documented verdict line per route and writes `result.json`. A second channel would be a second truth |
| `GdUnitInspector` (left dock): a `Tree` of suites and cases, status icons, time, a progress bar, a status bar with counts, a filter for failures, run, debug, stop, re-run | The results tree, counts, progress, filter, run, stop, re-run last, re-run failed | No debug run in the dock (the record button is the "play" path) |
| `GdUnitConsole` (bottom panel): the run's output | The output pane, inside the same dock | One dock, bottom slot: a run's tree and its output side by side, like Godot's own Debugger panel |
| `GdUnitEditorFileSystemContextMenuHandler` (`EditorContextMenuPlugin`, `CONTEXT_SLOT_FILESYSTEM`) shows "Run Testsuites" when a selected path is a suite or a directory | "Run scenario" and "Verify tape", same filter shape | |
| `GdUnitShortcut` + `GdUnitCommandHandler`: shortcuts held in settings, commands by id | Re-run last and Stop as editor shortcuts, commands by id in the model | Different default keys (section 6) |
| `GdUnitScriptEditorControls.save_all_open_script()` before a run | Same: save open scripts and scenes before a job starts | A child reads the files on disk. An unsaved host edit would be invisible to it |
| `check_running_in_test_env()`: the plugin installs nothing headless | Not kept: the dock installs headless too, and starts nothing until asked | The headless editor load must exercise the dock (check.sh step 3) |

Engine facts this design rests on, recorded in the first host game's `docs/workflow/GODOT_ENGINE_FACTS.md` (row on
`EditorPlugin`, source-read 2026-11-15): `add_dock()` with an `EditorDock` is the current API and `add_control_to_dock` /
`add_control_to_bottom_panel` are deprecated. `OS` has `create_process`, `is_process_running`, `get_process_exit_code`.
The build confirms two more against the pinned 4.7.2 class reference and records them in this file's section 9 before
writing code: `OS.execute_with_pipe(path, args, blocking := true)` returns `{stdio, stderr, pid}` and with
`blocking = false` a read of the pipe returns only the bytes available. And `EditorContextMenuPlugin.CONTEXT_SLOT_FILESYSTEM`
passes selected paths to `_popup_menu`.

## 2. Rules (from the lead's brief, made concrete)

1. **No proof runs in the editor process.** The dock starts leaf CLI routes (`run`, `replay`) as child engines, one
   at a time. It never instantiates a runner, a host or a proof scene.
2. **The dock reads verdicts, it does not compute them.** The row state is a pure function of the child's exit code,
   its verdict line and, for a recording, its `result.json` (section 5). Missing, unreadable or contradicting evidence
   is a red row. Only `PASSED` is green.
3. **Model and view are split.** Everything under `editor/model/` is `RefCounted` or static, names no `Editor*` class,
   and runs in a plain `SceneTree` script. The view only draws the model and forwards clicks.
4. **Editor code is editor-only.** All of it lives under `addons/gateri_replay/editor/`, is loaded only by `plugin.gd`,
   and declares **no `class_name`** (files preload each other by path). Nothing outside `editor/` and `plugin.gd`
   references it. Export: section 8.
5. **No edition check.** Pro registers panels, row actions and job kinds into `GateriReplayDockSlots`. Basic never
   names Pro.
6. **The dock's verdict equals the command line's.** The child arguments come from the same static functions the
   `verify` route uses (section 4), so a dock run and `verify` cannot drift. The model test asserts the parity.

## 3. Files

All new unless marked. Paths under `addons/gateri_replay/`.

| File | What it holds | Lines (est.) |
| --- | --- | --- |
| `plugin.gd` (edit) | Adds the dock with `add_dock()`, the context menu with `add_context_menu_plugin(CONTEXT_SLOT_FILESYSTEM, ...)`, the toolbar button with `add_control_to_container(CONTAINER_TOOLBAR, ...)`. Removes all three and cancels any child in `_exit_tree`. Settings registration unchanged | +40 |
| `cli/GateriScenarioVerify.gd` (edit, no behaviour change) | Extracts the argument builders as public statics: `child_arguments(entry_script, tick_rate, route_arguments, project_path)`, `record_route(scenario, output)`, `replay_route(tape_path, scenario, expect_ticks, expect_hash)`, `recording_expectation(output) -> {ticks, hash, error}` (the KA fail-closed read of `result.json`). `_child`, `_record_then_verify`, `_verify_tape` call them. The only non-editor code edit | +-30 |
| `editor/model/GateriReplayDockModel.gd` | The model: rows, the job queue, the session, commands by id, persistence of the last session (section 4) | 330 |
| `editor/model/GateriReplayJob.gd` | One job: its kind, its ordered steps, the step that is running, its rows | 120 |
| `editor/model/GateriReplayChildProcess.gd` | One child engine: start with `execute_with_pipe`, `pump()` both pipes into lines, exit code, `kill()`, wall-clock timeout | 110 |
| `editor/model/GateriReplayVerdictReader.gd` | Static: the line grammar and the fail-closed state table (section 5) | 140 |
| `editor/model/GateriReplayDiscovery.gd` | Static: scenarios through `GateriScenarioStore.list_scenarios()`, tapes beside them (`<slug>.tape.json`) and under the dock's runs root | 90 |
| `editor/GateriReplayDockSlots.gd` | The Pro registry (section 7). Static instance, a `changed` signal | 60 |
| `editor/GateriReplayDock.tscn` + `.gd` | The `EditorDock` view: toolbar, results `Tree`, status bar with counts and progress, output `RichTextLabel`, slot containers | 300 |
| `editor/GateriReplayContextMenu.gd` | `EditorContextMenuPlugin`: "Run scenario" / "Verify tape" for the selected paths and directories | 50 |
| `editor/icons/*.svg` | Status icons only if the editor theme's (`StatusSuccess`, `StatusError`, `StatusWarning`, `Stop`) do not cover a state. Prefer the theme's | 0-4 files |
| `tests/editor_model/editor_model_test.gd` + `fixtures/` | The headless model contract (section 10) | 350 |
| `tests/bare_project/project.godot` (edit) | `[editor_plugins] enabled=PackedStringArray("res://addons/gateri_replay/plugin.cfg")` so the existing editor-import passes load the dock | +2 |
| `tools/check.sh` (edit) | Step 7: the model contract. Its assertion count joins `tests_run` | +12 |
| `docs/START_GUIDE.md`, `docs/EXIT_CODES.md`, `README.md`, `CHANGELOG.md` (edit) | The dock in the guide. The export line (section 8). EXIT_CODES "Printed lines" gains the three line grammars of section 5 as frozen | +40 |

### 3a. What was built differently

- **No `GateriReplayDock.tscn`.** The dock is a script (`GateriReplayDock.gd`, an `EditorDock`) that builds its containers in code: the layout is a toolbar, a split
  and a status bar, and a scene file would only restate it.
- **`GateriReplayDiscovery` does not call the store's listing** (section 9, the static roots). It reads the same settings and lists the same files.
- **`GateriReplayDockSlots.instance()` lives in the engine metadata**, not in a static variable (a script that holds a static of itself is held by it past the
  editor's exit). The Basic plugin removes it in `_exit_tree`.
- **The verdict reader owns the `State` enum**, and a job takes its step rows' worst state from `WORST_FIRST`.
- Test hooks in `configure()`: `stamp` fixes the session directory name, so a case can prepare a directory the model will use. `last_pid` keeps the id of the
  last child so a case can ask the operating system whether it is gone.
- `tools/check.sh`: the model contract is step 6b and the 300-frame editor run is step 3a. The bare project enables the plugin.
- A tape row made by a run is labelled `<session>/<job>` (every one of them is named `tape.json`) and listed under Runs.

## 4. The model

### 4.1 Configuration

```gdscript
# GateriReplayDockModel.gd (RefCounted, no class_name)
func configure(config: Dictionary) -> void
#   executable:    OS.get_executable_path()            (the editor binary is the project's engine)
#   project_path:  ProjectSettings.globalize_path("res://")
#   entry_script:  "res://addons/gateri_replay/cli/main.gd"   (Pro passes its pro_cli.gd for Pro job kinds only)
#   runs_root:     globalize(<gateri_replay/proof/artifact_root>)/editor
#   timeout_ms:    600000  (setting gateri_replay/editor/job_timeout_s, default 600)
```

The view calls `configure` once in `_ready` and again on `ProjectSettings.settings_changed`. Tests call it with the
bare project's paths and a short timeout.

### 4.2 Rows

A row is a `Dictionary` held by id in `rows`, so the view can draw it and the session can be saved as JSON:

```
{ id: int, parent: int (-1 at the top), kind: "scenario" | "tape" | "step" | "divergence",
  label: String, path: String (res:// or absolute), origin: "builtin" | "project" | "personal" | "run",
  state: State, reason: String, elapsed_ms: int, exit_code: int,
  output_dir: String, log_path: String,
  divergence: { tick: int, field: String, expected: String, actual: String } (or {}) }
```

`enum State { IDLE, QUEUED, RUNNING, PASSED, DIVERGED, FAILED, REFUSED, FOREIGN_DOMAIN, STATE_LEAK, ERROR, CANCELLED }`.
A discovered scenario that does not parse (the store lists it with its `error`) is an `ERROR` row from discovery on,
never hidden, as the store's own comment requires.

### 4.3 Commands and signals

```gdscript
signal rows_changed(ids: PackedInt32Array)          # the view redraws these rows only
signal output_line(job_id: int, line: String, is_stderr: bool)
signal session_finished(summary: Dictionary)

func discover() -> void                              # rebuilds IDLE rows; keeps rows of the running session
func run_scenarios(paths: PackedStringArray) -> int  # job kind RUN_SCENARIO per scenario (a directory expands); returns the session id
func verify_tapes(paths: PackedStringArray) -> int   # job kind VERIFY_TAPE per tape
func run_job_kind(kind: StringName, request: Dictionary) -> int   # Pro job kinds from GateriReplayDockSlots (section 7)
func rerun_last() -> int                             # the last session's request, again
func rerun_failed() -> int                           # the last session's rows not PASSED, again
func cancel() -> void                                # kill the running child, drop the queue; running and queued rows -> CANCELLED
func poll(now_msec: int) -> void                     # pump the child's pipes, finish steps, start the next; called every frame
func is_busy() -> bool
func summary() -> Dictionary                         # counts per state, elapsed_ms, session id
func save_session(path: String) -> Error             # <runs_root>/last_session.json
func load_session(path: String) -> Error             # shows the last results after an editor restart; rows load as they were
func execute(command_id: StringName) -> void         # &"run_selected", &"rerun_last", &"rerun_failed", &"stop" (shortcuts and buttons)
```

`poll` takes the clock as an argument so the timeout is testable. The view passes `Time.get_ticks_msec()`. The model
never awaits and never touches the scene tree.

### 4.4 Jobs and steps (the process protocol)

One child at a time. The queue is FIFO in request order, and a directory expands to its scenarios sorted by path text.
Every step's directory is `<runs_root>/<session stamp>/<n>-<scenario slug>/`, where the stamp is
`Time.get_datetime_string_from_system(true)` with `:` replaced and `n` the job's index, so two sessions never share a
directory. On the first write the model creates `<runs_root>/.gdignore`, so a project whose artifact root is under
`res://` does not import its runs.

Before a session starts the view saves open scripts and scenes (`EditorInterface.save_all_scenes()` and the script
editor's save-all, the way `GdUnitScriptEditorControls.save_all_open_script()` reaches it), so the child sees what the
author sees.

| Job kind | Steps (each a child: `executable` + `GateriScenarioVerify.child_arguments(...)`) | Same as |
| --- | --- | --- |
| `RUN_SCENARIO` | 1. `record_route(scenario, <dir>)` at `--fixed-fps` = `physics/common/physics_ticks_per_second`. 2. If step 1 passed: `recording_expectation(<dir>)` gives ticks and hash (a failed read ends the job `FAILED`), then `replay_route(<dir>/tape.json, scenario, ticks, hash)` at the tape header's `tick_rate` | `verify --scenario=<id> --output=<dir>` |
| `VERIFY_TAPE` | 1. The tape is loaded with `GateriScenarioStore.load_tape()` (data only) for its tick rate and scenario. A load error is `REFUSED` with the store's message and no child starts. Then `replay_route(tape, <tape's scenario>, -1, "")` at the tape's `tick_rate` | `verify <tape.json>` |

The scenario argument is the scenario's file path (the store's `resolve()` accepts a path), so a name shared by two
files cannot pick the wrong one.

Each child: `--headless --fixed-fps <rate> --path <project_path> --script <entry_script> -- <route...>`. Stdout and
stderr are read every `poll` until empty, split on `\n` with the partial tail kept, emitted as `output_line`, and
appended to `<dir>/<step>.log` (the log is the full evidence. The view keeps only the last 5,000 lines). A step ends
when `OS.is_process_running(pid)` is false and both pipes are drained. Its exit code is
`OS.get_process_exit_code(pid)`. A step still running at `timeout_ms` is killed and is `ERROR` ("timed out after N s").

**Cancel and the process tree.** Basic's dock starts only `run` and `replay`, which start no engine of their own, so
`OS.kill(pid)` ends the whole tree. That is why the dock composes `verify` from its two leaves instead of starting
`verify` (whose children an `OS.kill` of the parent would orphan). A Pro job kind whose verb starts its own children
(`chain-verify`, `divergence-clip`, `replay --video`) must either be composed from leaves the same way or declare a
pid file its children write, which the model kills too. Pro states which for each verb. The plugin's `_exit_tree`
calls `cancel()`, so closing the editor leaves no child behind.

## 5. Reading a verdict (fail closed)

`GateriReplayVerdictReader` is static and pure: `(route, exit_code, lines, output_dir) -> {state, reason, divergence,
ticks, hash}`. Exit codes are the shared table KA writes (0 pass, 1 difference or failure, 2 refused, 3 foreign domain,
4 state leak; 3 and 4 as KA fixes them). The line grammar, which the dock adds to `docs/EXIT_CODES.md` as frozen:

```
RUN      ^SCENARIO_RUN (completed|failed) ticks=(\d+) exact=(true|false) output=(.+)$
REPLAY   ^SCENARIO_COLD_REPLAY (completed|failed) ticks=(\d+) checkpoints=(\d+) exact=(true|false) tape=(.+)$
DIVERGE  ^SCENARIO_COLD_REPLAY diverged at tick (\d+) \((.+?): expected (.*), got (.*)\)\.$
REFUSED  ^SCENARIO_(COLD_REPLAY|RUN|VERIFY) refused: (.*)$
```

| Exit | Evidence | State |
| --- | --- | --- |
| 0 | `record`: a `RUN completed` line, and `result.json` parses as a Dictionary with `result.status == "completed"`. `replay`: a `REPLAY completed ... exact=true` line, and no `DIVERGE` line | `PASSED` |
| 0 | anything else (no verdict line, a `failed` line, `exact=false`, `result.json` missing or not a Dictionary) | `ERROR` "exit 0 without a passing verdict: <what was missing>" |
| 1 | a `DIVERGE` line | `DIVERGED`, its tick, field, expected and actual. A `divergence` child row |
| 1 | no `DIVERGE` line | `FAILED`, reason = the last stderr line |
| 2 | a `REFUSED` line, or none | `REFUSED`, reason = its text, or "refused (no reason printed)" |
| 3 | any | `FOREIGN_DOMAIN`, reason = the line naming `FOREIGN_DOMAIN` |
| 4 | any | `STATE_LEAK` (Pro verbs) |
| killed by cancel | any | `CANCELLED` |
| other, or -1 after the process ended | any | `ERROR` "exit <n>" |

A `RUN_SCENARIO` job's top row takes its worst step's state in this order: `ERROR`, `STATE_LEAK`, `FOREIGN_DOMAIN`,
`REFUSED`, `FAILED`, `DIVERGED`, `CANCELLED`, `PASSED`. A job only passes if every step ran and passed.

## 6. The view

`GateriReplayDock.tscn`, an `EditorDock` added with `add_dock()`, default slot bottom (where Output and Debugger live),
title "Scenarios", the layout key `gateri_replay_scenarios` so the editor remembers where the user moved it.

- **Toolbar:** Run all, Run selected, Re-run failed, Re-run last, Stop. A filter (All, Failed, Passed). A search box.
  Refresh. Buttons enable from `is_busy()`.
- **Results tree** (left, `Tree`, columns name and time): groups Built-in, Project, Personal, Runs. Scenario and tape
  rows. Under a run, its steps (record, replay). Under a diverged step, the divergence row
  `tick 812  walker.x  expected 1.000 got 1.002`. Icons and colours from the editor theme. Activating a scenario or tape
  row selects it in the FileSystem dock (`EditorInterface.select_file`) and opens it (`EditorInterface.edit_resource` on
  the loaded `JSON`, or select only when that does not open a text editor: checked at build). Activating a
  divergence row opens the tape and, when the step has one, the replay's log at the divergence line. A row's context
  menu: Run, Verify, Show output folder (`OS.shell_show_in_file_manager`), Copy command line (the exact child command,
  so a user can rerun it in a terminal), then the Pro row actions (section 7).
- **Status bar:** counts per state, a `ProgressBar` (done steps of all steps), elapsed time.
- **Output** (right, `RichTextLabel`, appended per line, stderr tinted with the theme's error colour): the selected
  job's lines. The full log is the file.
- **Slots:** a `TabContainer` beside Output for Pro side panels, the toolbar's end for Pro buttons.
- **Persisting:** on `session_finished` the view saves `<runs_root>/last_session.json`. `_ready` loads it, so the
  last results survive a restart (and the Xvfb still in section 10 shows a populated tree without any test hook).
- **Discovery:** on `_ready`, on Refresh and on `EditorInterface.get_resource_filesystem().filesystem_changed`
  (debounced 500 ms with a `Timer`), never while a session runs.
- **Toolbar button and shortcuts:** a "Re-run scenarios" button in the editor toolbar (`CONTAINER_TOOLBAR`). Editor
  shortcuts `gateri_replay/rerun_last` (default Alt+Shift+F5) and `gateri_replay/stop` (Alt+Shift+F8), registered as
  editor settings `Shortcut`s the way `GdUnitShortcut` holds its own. The dock checks they collide with no 4.7.2 default
  and none of GdUnit's (Alt+F5..F8 without Shift).
- **Context menu:** `GateriReplayContextMenu._popup_menu(paths)` adds "Run scenario" when any path ends in
  `.scenario.json` or is a directory holding one, and "Verify tape" when any ends in `tape.json`. Both call the model
  and show the dock (`make_visible`).

The view holds no state the model does not. Redrawing from `rows` after any signal gives the same tree.

## 7. Slots for Pro and the record button

`editor/GateriReplayDockSlots.gd`, no `class_name`, reached by
`load("res://addons/gateri_replay/editor/GateriReplayDockSlots.gd").instance()`:

```gdscript
signal changed
static func instance() -> RefCounted
func register(slot: StringName, id: StringName, entry: Dictionary) -> void
func unregister(slot: StringName, id: StringName) -> void
func entries(slot: StringName) -> Array[Dictionary]    # sorted by id text, never by insertion or StringName address
# slots:
#   &"toolbar"      {text, icon, command: Callable(model)}
#   &"row_action"   {text, accepts: Callable(row) -> bool, run: Callable(model, row)}
#   &"side_panel"   {title, scene: PackedScene}       instanced into the Output tab container, given the model
#   &"job_kind"     {entry_script, build: Callable(request, dir) -> Array[step]}  run through the model's supervisor and reader
```

Pro's `plugin.gd` registers in `_enter_tree` and unregisters in `_exit_tree`. The dock redraws its slots on `changed`,
so plugin load order does not matter. Pro's batch, sweep and chain are `job_kind`s (their steps leaf routes of
`pro_cli.gd`), the baseline compare and divergence-clip player are `side_panel`s, "Clip this divergence" and "Branch
from this checkpoint" are `row_action`s. The Record button is a Basic `toolbar` entry that calls
`EditorInterface.play_custom_scene(<workbench scene>)` like GdUnit's debug run. Its UI-target inspector is an
`EditorInspectorPlugin` in `editor/`, separate from the dock.

## 8. Export

The editor folder never ships. the first host game's release presets (`export_presets.cfg`, both `[preset.0]` Linux and
`[preset.1]` Windows) gain, after `addons/gateri_replay/plugin.gd*`:

```
addons/gateri_replay/editor/**
```

`scripts/qa/release-closure-audit.py` needs no code change: it already fails a closed-dir file under
`addons/gateri_replay/` that ships while nothing reaches it ("ships but nothing the shipped game loads reaches it;
exclude it"), so a re-vendor that adds `editor/` without the line is red. The line goes in with the toolkit 1.1
re-vendor into the first host game (a prerequisite of the first host game), not in the dock, which touches this repository only. The toolkit's
`docs/START_GUIDE.md` export section lists the same line for buyers, beside `cli/**` and `plugin.gd*`. No
`EditorExportPlugin` in the dock: an exclude line is visible to the audit, a `skip()` is not.

## 9. Engine facts (confirmed at build, Godot 4.7.2 stable)

Measured by a class probe and by the model contract (`tests/editor_model/editor_model_test.gd`). Linux only, Windows is still to be run by hand.

- `OS.execute_with_pipe(path, arguments, blocking := true)` returns `{stdio, stderr, pid}`. With `blocking = false`, `FileAccess.get_buffer(n)` on a pipe returns the
  bytes available now (an empty buffer when there are none), so the model reads both pipes every frame without awaiting. Case 11 streams five lines from a
  child that never ends before it cancels.
- `OS.kill(pid)` waits for the process it ends. Afterwards `OS.is_process_running(pid)` and `OS.get_process_exit_code(pid)` on that id are engine errors ("does not
  exist or is not a child of the calling process"), so a killed child is never asked: its exit code is -1 and its row is `CANCELLED` or `ERROR` from the model's
  own flag. A child that ends by itself is asked once, `is_process_running` false and then `get_process_exit_code`.
- `EditorDock` exists (`title`, `layout_key`, `default_slot`, `make_visible()`). `EditorPlugin.add_dock(dock)`/`remove_dock(dock)`. `EditorDock.DOCK_SLOT_BOTTOM`.
  `EditorPlugin.add_context_menu_plugin(EditorContextMenuPlugin.CONTEXT_SLOT_FILESYSTEM, plugin)`, whose `_popup_menu(paths)` adds items with
  `add_context_menu_item(name, callback)`, the callback taking the selected paths. A headless editor builds all three clean, and an Xvfb editor shows the
  "Scenarios" tab in the bottom panel and the "Re-run scenarios" toolbar button.
- Not used: `EditorInterface.edit_resource()` on a `JSON` resource. Activating a row selects its file in the FileSystem dock and shows its log in the dock's
  own output pane, which needs no resource editor.
- **A script without `@tool` does not run its static variable initialisers in the editor.** `GateriScenarioStore.BUILTIN_ROOT` and the other roots read as
  empty strings inside the editor, so `list_scenarios()` finds nothing there. `GateriReplayDiscovery` therefore reads the three root settings itself and
  lists `*.scenario.json` the way the store does. Follow-up for the core (not the dock's fence): make the store's roots functions, so the editor and the command
  line cannot disagree.

## 10. Tests and proof

### 10.1 The model contract (`tests/editor_model/editor_model_test.gd`, `extends SceneTree`)

Run in a copy of the bare project, like check.sh's step 4, with `--headless --fixed-fps 60`. It preloads the model
files by path, configures the model on the copy, and pumps `poll(Time.get_ticks_msec())` on `process_frame` until the
session ends or a 120 s wall bound. Prints `GATERI_EDITOR_MODEL <n> passed, 0 failed`. Check.sh step 7 parses it.

| # | Case | Expect |
| --- | --- | --- |
| 1 | Discovery of the bare project, plus a broken `bad.scenario.json` written into the copy | `bare_walk` IDLE. `bad` an `ERROR` row with the store's message |
| 2 | `run_scenarios([bare_walk])` | job `PASSED`. Two step rows. `result.json` and both logs exist. Elapsed > 0 |
| 3 | Parity: the CLI `verify --scenario=bare_walk` in the same copy | exit 0, and the dock row is `PASSED` |
| 4 | `verify_tapes([<case 2 tape>])` | `PASSED` |
| 5 | Mutant host (`SPEED := 2.002`, as check.sh step 6), verify the case 2 tape | `DIVERGED`, divergence row field `walker.x`, tick equal to the tick the CLI `verify` prints for the same tape |
| 6 | Envelope 4 tape | `REFUSED`, no child started |
| 7 | KA's K-2 case: `<dir>/result.json` made a directory before the record step | not `PASSED` (`FAILED` or `ERROR`) |
| 8 | Fixture entry script that prints nothing and quits 0 | `ERROR` "exit 0 without a passing verdict" |
| 9 | Fixture entry script that quits 7 | `ERROR` "exit 7" |
| 10 | Fixtures quitting 3 and 4 with a line | `FOREIGN_DOMAIN`, `STATE_LEAK` |
| 11 | Fixture that prints a line every frame forever. Read 5 lines, then `cancel()` | at least 5 `output_line`s before the cancel (streaming), row `CANCELLED`, `OS.is_process_running(pid)` false within 2 s |
| 12 | Same fixture, timeout 1 s | `ERROR` "timed out", process gone |
| 13 | `rerun_failed()` after cases 2 and 5 | only the case 5 job runs |
| 14 | `save_session` then `load_session` in a new model | the same rows and states |
| 15 | `GateriReplayVerdictReader` table, pure | every row of section 5's table, one assertion each |

Fixtures live in `tests/editor_model/fixtures/` (entry scripts `extends SceneTree`), passed as the model's
`entry_script` for cases 8 to 12 only.

### 10.2 The editor load

check.sh step 3 already opens the bare project in the editor twice (`--headless --editor --quit`) and fails on any
error line. With the plugin enabled in `tests/bare_project/project.godot` that load builds the dock, the context menu
and the toolbar button. Add one `--headless --editor --quit-after 300` pass so the debounced first discovery runs.
Zero error lines, zero leak lines at exit.

### 10.3 The still (runner, one per slice, at most 4 image views)

After the model contract, an [H-Lo] runner copies `last_session.json` from case 14 into the copy's runs root, opens
the editor under Xvfb (`tools/check.sh`'s display wrapper or `xvfb-run`), waits for the dock, and captures one still at
1600x900 showing the tree with a passed run, the diverged run with its divergence row, and the refused tape. The Lead
views it once.
