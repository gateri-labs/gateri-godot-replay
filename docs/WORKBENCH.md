# The workbench

A window for the loop the command line runs: open a scenario, play it, record a take by playing the game, replay the take
exactly, and have a fresh process verify it. It is in the Basic edition and has no edition check. It opens, plays, records,
saves and verifies. A live recording stops at 60 s of simulated time in Basic (a take of any length replays and verifies). Authoring blocks in a GUI, deriving a recipe from a take, branching and batch re-record are
panels another edition adds (see Panels).

```
godot --path <project> --script res://addons/gateri_replay/cli/main.gd -- workbench [--scenario=<id>]
```

or run `res://addons/gateri_replay/workbench/GateriWorkbench.tscn` as a scene. It reads the project's `gateri_replay/host_scene`
like every other route, so the game needs nothing the proof does not already ask for.

## What it does

| Part | Does |
| --- | --- |
| Header (top) | the open scenario's name (with `*` for unsaved edits, "(new take)" for a take not kept yet), the camera picker, the render scale, Cinema view (F11) and the View menu (the host's overlays and tools, "Save quick actions as JSON" when the host keeps the default list) |
| Library (left, full height) | lists the three roots as a tree. Icon buttons in a fixed order: New, Open, Save, Duplicate, Delete. The More menu holds Save as, Rename, Import and Export. A built-in is read-only, so Save on one asks for a name for a copy. A save never overwrites a file that changed on disk. A disabled button says why in its tooltip |
| Actions (left, under the library) | one actor's blocks with planned time and flags, read-only. An edition's editable list can replace it (the `action_list` slot) |
| Transport (under the game) | Play (Space) plays what you have now: the new take after a recording, else the actions. Pause (Space again), Step (the period key), Restart (runs what Play would run), Stop (Esc), Loop. The ⋯ menu holds Play original recording and Revert to original. Load tape opens a tape's scenario when the library has it. Click the timeline ruler to seek |
| Record (F4) | arm, three seconds frozen, record, stop (the Stop button, F4 or Esc. Focus loss also stops). A red banner over the game says how. Stopping is administrative: no release is invented. Arming while a run is playing or paused is refused. Stop the run first |
| Verify | replays the tape in hand in a fresh child engine and says whether it was exact, or the first divergent tick and field |
| Timeline, telemetry, diagnostics | along the bottom. The timeline zooms (-, +, Fit, Ctrl and the wheel) and scrolls (Shift and the wheel, or its scrollbar). With a take in hand (a recording, a loaded tape) it shows the take's own inputs, a row per actor and channel (`player move`, `player jump`). Otherwise it shows the actions, and after a run each lane has two bars: the actions above, what the run did below. The diagnostics tab also says how the take was paced |

The right column is a vertical split: the game and the transport bar above, the bottom tabs below, and the split is yours to
drag. Every bottom tab is a scroll container, so a panel taller or wider than its tab scrolls and never crops. The smallest
supported window is 1280x720 logical, at scale 1 and at scale 1.5 on a 1920x1080 screen.

Layouts: `edit` (everything), `record` (the game, the transport bar and the status bar) and `cinema` (the game alone), switched
with F11. A recording always uses `record` and puts the layout back when it stops. The Cinema view button, Esc and the Exit button over the game leave `cinema`. Layouts only show and hide nodes.

Every toolbar button and menu item is built from one command registry (`GateriWorkbenchCommands`): an id, label, icon, key,
tooltip, enabled state and the callable it runs. A label, an icon, a key name or a "why this is disabled" is said once and every
control that shows the command follows it. The 24 icons are the brand's, drawn in house (`icons/`), tinted by the theme.

## What a recording is

The workbench records what the game's actors consumed, not raw events: an adapter that reads physical input itself answers
`records_consumed_intent()` with true and emits `consumed_intent_snapshot(snapshot, source_kind)` for each tick it consumed.
`GateriInputMapActorAdapter` does this for a game that reads the engine's `InputMap`: once per physics frame, before any node
reads input, it samples the actions it is bound to and emits the channel state the game is about to read, which is the exact
inverse of what a replay presses, with one addition: an axis channel records the net value of its two actions (right minus left) in `vector`, and when both ends of a pair are held at once (a key one way and a stick the other, two keys rolled over) it also records the four end strengths in `ends` (`[negative x, positive x, negative y, positive y]`), and a replay presses each end at its own strength. A game that reads the two actions separately, as Gemleap's `PlayerIntent` does (both held means no move), therefore replays what it read. A snapshot with no `ends` is what it always was, so no existing tape changes. An axis also records one strength, because a replay presses with one number: the stick's travel (`GateriInputMapActorAdapter.Strength.RAW`, the default, what `Input.get_vector()` reads), or its travel after the action's deadzone (`SCALED`, what `Input.get_axis()` and `Input.get_action_strength()` read), chosen per binding with `bind_axis(..., Strength.SCALED)` or `options["strength"]: "scaled"`. A game that reads both kinds for one action cannot be replayed exactly through this adapter. Write your own adapter that records the input it consumed. A game that reads input some other way (raw `InputEvent`s,
`Input.get_vector` over actions the adapter is not bound to, the mouse position) writes its own adapter with the same two
methods and the signal.
A take starts on the engine's `physics_frame` signal, which `SceneTree::physics_process` emits before it processes any node's
physics (`scene/main/scene_tree.cpp:649`, 4.7.2. Node physics follows at `_process(true)`, line 655), so the runner is running before
every game node steps, whatever physics priority the game uses, and tick 0 holds the game's first step as a replay's does.
The tape is the toolkit's own (envelope 3), so everything that replays or verifies a tape treats a take like any other.
A take also carries `provenance.pacing`: frames, frames that ran more than one tick, the longest frame, the render scale and the
renderer, so a take made on a struggling machine can be told from a clean one. While recording, the engine's
`max_physics_steps_per_frame` is 1 (restored after), and mouse motion reaches the game merged to one event a tick. A journal
of the recorded ticks is appended to the scratch root every few seconds (the new ticks only: a flush cost about 50 ms at 60 s of take
when it rewrote the whole tape, and costs about 0.5 ms at any length now) and removed once the take is saved.

**A take is saved when it stops**, by Stop, Esc, the take limit or closing the window, to `user://gateri_replay/scenarios/<scenario>_<time>.tape.json`
under the personal root. The write runs on a worker thread, so the stop frame costs the closing of the tape and not its serialisation
(765 ms before, 19 ms after, for a 60 s take on the bare project, headless). The window prints the absolute path when the file has landed,
and closing the window waits for it. There is no separate save button for a take. To keep a take with its scenario, press **Save** or **Save as** in the Library. The scenario is written and the take you just
recorded is copied beside it as `<scenario>.tape.json`, and the Library marks that scenario "(recording)". If the save fails the window says so and the journal
stays. The next start names it. The four keys move with the project settings `gateri_replay/workbench/key_record`, `key_stop`,
`key_layout` and `key_help` (keycode integers) when a game's own action needs one. The engine's `ui_*` actions never conflict, and a
game action on a workbench key is a one-time warning naming the action.

**Display scale.** The workbench window's content scale follows the screen it opens on, with the editor's own rule
(`EditorSettings::get_auto_display_scale`, 4.7.2): macOS, Android and Wayland ask the screen's scale, Windows takes dpi / 96, other
platforms take 2.0 for a 192 dpi screen at least 1400 high, 1.5 from 1700, 0.75 up to 800. The window opens at the game's window size
times that scale, at least the smallest layout and at most 90% of the screen's usable area, and rescales when it moves to another screen. Set the project setting
`gateri_replay/workbench/ui_scale` to a number (0.5 to 3) to force a scale. 0 or unset is auto. The game never sees it: the game
viewport keeps its logical size and a recording is the same at every scale. A scale the screen cannot hold (the smallest layout is
1280x720 logical, and a window never grows past the usable screen) is lowered to the largest that fits, and the status line says so.

The defaults are Record F4, Stop Esc, Layout F11 and Help F12. They avoid every plain function key the Godot 4.7 editor binds, so a
workbench opened from the editor does not also trigger an editor action: F9 is Suspend/Resume and F10 is Next Frame in the Game view
(`editor/run/game_view_plugin.cpp`), F5 to F8 run, run the scene, pause and stop (`editor/run/editor_run_bar.cpp`), and F1 is Search
Help. The editor's Game view reads these keys in the running game's own window input, before the game sees them
(`scene/debugger/scene_debugger.cpp`, `setup_embedded_shortcuts`), so a game cannot swallow them. A key the editor does not own is the
only fix.

**The pointer and the other devices in a take.** A host may define `workbench_captures_mouse() -> bool` (optional. Absent or false
means no capture). Answering true has the workbench hold the mouse captured while a take is live and give it back, visible, on
stop, on pause and when the window loses focus. Outside a take the workbench's own pointer is always visible, whatever the game
asked for. A game recorded through the pointer door is never captured. While the workbench is idle, the game ignores a connected pad and keys on the actions an InputMap adapter is bound to, except the engine's own `ui_*` actions, which keep driving the workbench's tree and buttons. Press Record or close the workbench and the pad is back. A take, a replay and a recipe run each keep the pad out of what they play, and a live take never does: it opens for every adapter in the process, however the adapter that owns the keys is wrapped (a pointer adapter that holds an InputMap adapter needs no extra code, though returning it from `wrapped_adapters()` lets the door check it too). Custody is per action: two adapters bound to one action share one record of its events and the events go back once, in their original order, when the last of them lets go. While a replay runs, `InputMap.action_get_events()` on a bound action is empty, so a button prompt or a rebind screen should read the events when the game starts, and a rebind made during a replay is overwritten when the replay ends. If an adapter takes the keys or pad off the game by some route of its own, pressing Record stops with a message that names the actor and the action. During a take the workbench also pushes every event that
is not a workbench hotkey (keys, joypad buttons and axes, touch) into the game viewport, as it does mouse events, so the game's
`_unhandled_input` sees them and a take plays like the game does. Game actions bound to a workbench hotkey are reported for
every action in the `InputMap`, including actions the game installs at run time, when the window opens and again when a take arms.

**Process state of the InputMap adapter.** Four statics on `GateriInputMapActorAdapter` live as long as the process: `_custody_table`
(the events custody holds), `_door_live` and `_idle_apply` (set by the workbench door through `set_door_live()` and `set_idle_apply()`),
and `_custody_epoch` (a generation counter). A host that runs scenarios one after another in one process (a warm worker, a chained run) calls
`GateriInputMapActorAdapter.reset_process_state() -> PackedStringArray` once the previous run's adapters are disposed and its tree is
gone. It hands any held events back to the `InputMap` and restores the table, the door and the idle flag to their post-boot values, so
the next run equals a fresh process. The epoch only moves forward (an emptied table bumps it, so an adapter that survived the reset
takes its actions again). It returns the names it found changed, in the fixed order `_custody_table`, `_door_live`, `_idle_apply`.
Empty when nothing was. A host that audits its statics lists the adapter as the owner of these four, with this function as the reset.

A live take is bounded by the take limit (Basic: 60 s of simulated time, which is 60 x the project's physics tick rate in ticks, so 3600 at 60 Hz, 7200 at 120 Hz. A panel sets `take_limit_ticks` to 0 for none) and not by the scenario's own
`max_duration_s`: the workbench lifts that limit on the compiled program for the take and puts it back, and an exact replay has
no program, so the tape replays and verifies at any length the take reached. Authored runs keep their own limit.

**A long take** (a panel that lifts the limit, as Pro does) costs bytes a tick in memory and almost nothing to close. The tape holds
the events of a live take as packed columns (`GateriScenarioCompactEvents`: eight numbers a tick, and each distinct intent once as
the bytes `var_to_bytes` makes of it), where a nested dictionary a tick had held 4.2 KB a tick on the bare project (a ten minute take:
+206 MB of static memory, measured by the H3 soak), 8 times the 511 bytes a tick the tape weighs on disk. Now it holds about 50, and
the slope of a take past the runner's first 7,200 telemetry samples (a separate, bounded 20 MB, kept for an in-process reader) is
about 120 bytes a tick, checked at at most twice the tape's own bytes by `tests/bare_project/long_take_test.gd` (3 minutes in the
check, `-- 36000` for ten). The format, the hashes and the file are unchanged: a take written from the columns is byte for byte the
file the dictionaries made, and `tests/runner_contract/compact_events_test.gd` proves it on a two-actor take with a clock segment
and an actor command, on refusals, and on a take that extends a loaded tape. A whole-tape job (a write, a validation, a hash) reads the take a window of 256 events at a time
(`GateriScenarioTape.feed_event_windows`) and the file it writes is the same bytes as ever. Expanding the whole take, even for the
length of one call, is what it must not do: Godot's static counter went back down afterwards, but the process stayed 630 MB larger
after the stop of a ten minute take and 1.5 GB after a replay and a verify, because the allocator keeps what it handed out.
`tools/xvfb_long_take_proof.sh` (and the long take in `tools/check.sh`) read the process's resident memory, not that counter, and fail
when the stop, the replay and the verify together add more than 200 MB, or a second take more than 50 MB. Every per-tick or per-field reader has an accessor that does not (`input_at`,
`input_count`, `input_count_before_tick`, `input_actor_ids`, `external_events`, `replay_header`, `replay_initial_state`), and
`replay_tape` of such a take is a snapshot, not the live dictionary. The frame that closes a ten minute take costs 2.5 ms headless
(28 to 35 ms before): the runner's result shares its checkpoints instead of deep copying them, and the panels that read the tape in
hand (Pro's channel list and branch picker) start a couple of frames later and work a slice of a frame at a time.

A pointer actor (an adapter with a `POINTER` channel that does not report consumed intent, such as `GateriPointerActorAdapter`)
is recorded through the replay door instead. While a recording runs, the workbench swallows the window's mouse events over the
game's picture (and the rest of a drag that began there), converts them to the game viewport's logical pixels, merges each tick's
motion, buttons, wheel notches and double clicks into one pointer value, hands it to the adapter's `apply_channel_state()`, the
call a replay makes, and records `encode_channel_state()` of it. Two or more button transitions inside one tick are stored as
`edges`, so a click pressed and released between two ticks is not lost. The game never sees a raw event in a take, so a take and
its replay cannot differ in what reached the game. One door per actor, the first by id. An actor that records what it consumed
is observed as before. If the game's window loses the X or OS focus while a button is held, the engine cancels the press, the take
holds a click the game never saw, and the exact replay then diverges. The replay check after stopping says so.

A pointer actor can declare more channels than the pointer: Shift that adds to a selection, a hotkey for a control group. The keys
reach the game live, so the take only needs to read them. Return true from `samples_door_channels()` and give
`sample_door_channels()` the key state of the tick (an adapter that holds a `GateriInputMapActorAdapter` returns its
`sample_channel_state()`). The workbench encodes that state beside the pointer, once per tick, and never applies it a second time.
Your adapter then also decodes and applies those channels in `decode_intent_snapshot()` and `apply_intent_snapshot()`, as a replay
needs. An actor that declares such channels and does not sample them is refused when you press Record, with the channel names in
the message, instead of recording the mouse alone. The whole adapter is listed in [START_GUIDE.md](START_GUIDE.md#b-5) (step B-5, "A pointer actor that also uses keys").

`tools/xvfb_pointer_proof.sh` is the proof with real events: Xvfb, the workbench in a window, `xdotool` arming the recording,
clicking and dragging, stopping it, then a fresh-process verify.

The game viewport has the host's fixed `viewport_size()`. The layout only decides how large it is shown, so no layout choice can
change a recording.

## The host seam

Every method is optional, with a neutral default on `GateriScenarioHost`, and none is called by a run, a replay or a verify:

| Method | Answers |
| --- | --- |
| `workbench_cameras()`, `workbench_select_camera(id)` | the camera picker. A camera marked `gameplay` is the one a recording switches to and restores |
| `workbench_inspect(op, amount)`, `workbench_overlays()`, `workbench_set_overlay(id, on)` | drag, wheel and double click on the game view move an inspection camera (a camera marked `inspect`, outside a take). One check box per overlay in the tools row, kept across rebuilds |
| `workbench_new_document()`, `workbench_stage_presets()`, `workbench_actor_templates()`, `workbench_quick_actions(actor)` | what New starts from. The stage picker and the Add actor picker (`{id, label, actor}` templates) in the left column, both editing the open document. Quick actions for an editing panel |
| `workbench_telemetry_lines(sample)` | the telemetry strip's lines |
| `workbench_timeline_lanes()` | host lanes: `{field, label, color}` over a per-tick string in the telemetry sample. `field` is a key or a `/` path (`actors/player/animation`) |
| `workbench_help_lines()`, `workbench_tools()` | help text and extra buttons |

`GateriScenarioActorAdapter` gains `consumed_intent_snapshot`, `records_consumed_intent()` (default false) and
`start_consumed_intent_observation()` / `stop_consumed_intent_observation()`.

## Panels

`GateriWorkbench.add_panel(slot, control)` puts a control in a slot and returns false for a slot it does not have, or a control the
slot cannot hold. The workbench keeps no list of panels and never asks which edition is installed.

| Slot | Takes | Rule |
| --- | --- | --- |
| `action_list` | a control | the body of the Actions section; the last one added replaces the read-only outline, which comes back if it is freed |
| `bottom_tabs` | a control | a tab named for the control; the workbench wraps it in a `ScrollContainer`, so it cannot be cropped |
| `view_menu` | `{id, label, callable}`, optionally `checkable` and `checked` | an item in the View menu |
| `left`, `right` | a control | beside the library, or beside the game view (`right` shows only while it holds something) |
| `tools` | a control | kept for editions that predate `view_menu`: a `Button` becomes a View menu item that presses it, any other control sits in the header |

The window must fit with every panel installed: `workbench --smoke` runs the fit contract (below) with whatever panels are there.

## The contract

**The fit contract** runs in every `workbench --smoke`, so an edition's own check holds its panels to it: at 1280x720 logical at
scale 1 and at scale 1.5, in the `edit` layout, every visible control lies inside the window, the header, library, transport and
status bars are fully shown, and each bottom tab, made current in turn, fits its slot without the window growing.

`workbench --smoke [--full] --scenario=<id> [--door-scenario=<id>] [--pointer-scenario=<id>] [--keys-scenario=<id>] [--output=<dir>]` runs the workbench's headless contract on the real
scene and the project's host: layout, library, outline, a recipe run and what it costs the UI (no timeline redraw while it ticks,
a telemetry strip far slower than the tick), arm, record real key events and a burst of mouse motion, stop from a hotkey, and with `--pointer-scenario` the click and drag of a pointer actor recorded through the door,
exact replay, save, fresh-process verify, and the refusals (a tape bound to other content, a scenario with no recordable actor).
`--smoke` is the short contract a buyer runs first (seconds, not minutes). `--smoke --full` adds the take-limit flow: a take left
running to the 60 s cap in real time (the workbench paces recording by physics frames, so the cap cannot be stepped faster),
checked, replayed exactly and kept as `capped_tape.json`. `tools/check.sh` runs both on the bare project and then verifies the take it kept, and refuses it on a mutated host.
