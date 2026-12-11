# Start guide: first tape, first verify, in ten minutes

You need Godot 4.7.2 and a game that steps on a fixed tick. Every step below is numbered `B-1`, `B-2` and so on, says what to
do, and ends with what you should see. If you don't see it, go to the "If it does not match" line of that step. Do the steps in
order the first time. The Pro guide continues from here with steps `P-1` onward. The same steps with screenshots, one task per page, are in [steps/](steps/README.md).

| Step | You will | Section |
| --- | --- | --- |
| B-1 | Install the addon folder | [Install](#b-1) |
| B-2 | Enable the plugin and find the dock | [Enable](#b-2) |
| B-3 | Write a host and an adapter | [Host](#b-3) |
| B-4 | Point the project at the host | [Point](#b-4) |
| B-5 | Write a scenario | [Scenario](#b-5) |
| B-6 | Import the project once | [Import](#b-6) |
| B-7 | Record a first take in the workbench | [Record](#b-7) |
| B-8 | Find the saved take | [Save](#b-8) |
| B-9 | Replay in the same process | [Same process](#b-9) |
| B-10 | Replay in a fresh process | [Fresh process](#b-10) |
| B-11 | Verify from the command line | [Verify](#b-11) |
| B-12 | Run and re-run from the Scenarios dock | [Dock](#b-12) |
| B-13 | Read a verdict and a divergence | [Divergence](#b-13) |
| B-14 | Know what happens at the free recording cap | [Cap](#b-14) |
| B-15 | Handle a game that is not fully repeatable | [Best effort](#b-15) |
| B-16 | Export without the editor code | [Export](#b-16) |
| B-17 | Uninstall | [Uninstall](#b-17) |

Every command is one line and runs the same in bash, PowerShell and cmd. `godot` is your engine binary: put it on `PATH` or write
its full path. On Windows use the console build, for example `& "C:\Tools\Godot\Godot_v4.7.2-stable_win64_console.exe" --headless ...`
in PowerShell. A relative path in an argument, such as `out/hold_right`, is taken from the project folder, whatever directory
you ran the command from. We haven't tested on Windows yet.

## Prerequisites

- Godot 4.7.x (tested on 4.7.2) and a project written in GDScript. The commands are the engine's, so there is nothing else to install.
- To record and replay exactly, the game needs a fixed tick (run every command with `--fixed-fps <your tick rate>`, 60 for most games)
  and its own logic must decide each tick from the recorded input and its own state: a seeded random number generator, no wall-clock
  reads, an explicit order wherever order matters. That depends on how your game is built, and the toolkit doesn't
  change it. [DETERMINISM_GUIDE.md](DETERMINISM_GUIDE.md) lists what usually decides it.
- Without that, the tape still records the inputs, and replaying it in best-effort mode tells you the first tick and how many
  fields stopped matching. That is where to start looking (step [B-15](#b-15)).
- A game that reads the engine's `InputMap` needs no input code at all (step [B-3](#b-3), part 2).
- Linux is tested. Windows commands are in the README and are not proven yet. `tools/check.sh` needs bash and `python3`.

<a id="b-1"></a>
## B-1. Install

1. Copy the folder `addons/gateri_replay/` from this repository into your project's `addons/` folder.
2. Optional: copy `addons/gateri_replay_gdunit/` as well if you use GdUnit4 and want tapes checked from your tests.

You should see `res://addons/gateri_replay/plugin.cfg` in the FileSystem dock.

If it does not match: the folder must be named exactly `gateri_replay` and sit directly under `addons/`, not one level deeper.

<a id="b-2"></a>
## B-2. Enable the plugin

1. Open Project Settings, then the Plugins tab.
2. Tick the box in the **Enabled** column (it is labelled "On") beside "Gateri Replay".

You should see a **Scenarios** tab in the editor's bottom panel, a **Record** button in that tab's toolbar, and a **Replay UI
target** row at the top of the inspector when you select a `Control`. Under Project Settings there is now a `gateri_replay/`
group. There is no autoload, and the dock is editor code that never ships (see step [B-16](#b-16)).

Without the editor (a CI box), enable the plugin by hand in `project.godot`. A minimal project that the guide's host works in:

```text
config_version=5

[application]

config/name="MyGame"

[editor_plugins]

enabled=PackedStringArray("res://addons/gateri_replay/plugin.cfg")

[gateri_replay]

host_scene="res://host/my_host.tscn"
```

If it does not match: the plugin is missing from the Plugins tab when the folder is in the wrong place (step B-1). If it is listed
but the tab does not appear, read the editor's Output panel for the first error and reopen the project once.

<a id="b-3"></a>
## B-3. Write a host

**Part 1: a host and an adapter.** The host is one scene whose root script extends `GateriScenarioHost`. A host with one player is about forty
lines. It gives the runner five things:

- `build_world(document)`: make your world for a scenario, and `teardown_world()` to free it.
- `actor_adapters()`: a dictionary of actor id to an adapter. An adapter extends `GateriScenarioActorAdapter` and
  applies recorded input, runs commands, and answers `checkpoint_state()`.
- `clock()`: a `GateriScenarioClock`. The default counts physics frames. If your game steps its own simulation, return
  a `HOST_STEPPED` clock and call the runner's `begin_tick()` and `end_tick()` around each step.
- `content_hash()`: a hash of the rules content your game computes under (empty if you have none, once
  `replay_rules_content_required()` says so).
- `checkpoint_schemas()`: a name and number for what your checkpoint packet holds, for example `player:1`. Change the
  packet, bump the number, and old tapes are refused by name instead of replaying wrong.

Checkpoint state is everything a later tick depends on. Positions alone are not enough. Round floats with
`checkpoint_vector` and `checkpoint_scalar` so two machines that agree to a thousandth agree on the hash.

The whole of a working host is below: one point that walks along the held `move` vector. Save the host as
`res://host/my_host.gd` and a scene `res://host/my_host.tscn` whose root node uses it, and the adapter as
`res://host/my_adapter.gd`. To make the scene: Scene > New Scene, then Other Node, pick `MyHost` (the `class_name` below puts it in the
list), and save it as `res://host/my_host.tscn`. (A working host and adapter of the same shape are in
[examples/inputmap_quickstart/host/](../examples/inputmap_quickstart/host/).)

```gdscript
# res://host/my_host.gd
class_name MyHost
extends GateriScenarioHost

var _adapters: Dictionary = {}


func build_world(document: GateriScenarioDocument) -> PackedStringArray:
	teardown_world()
	for actor: Dictionary in document.actors:
		var adapter := MyAdapter.new(StringName(String(actor.get("id", ""))))
		_adapters[adapter.actor_id()] = adapter
	return PackedStringArray()


func teardown_world() -> void:
	for adapter: MyAdapter in _adapters.values():
		adapter.dispose()
	_adapters.clear()


func actor_adapters() -> Dictionary:
	return _adapters.duplicate()


func clock() -> GateriScenarioClock:
	return GateriScenarioClock.new()


func content_hash() -> String:
	return "my-game-content-1".sha256_text()
```

```gdscript
# res://host/my_adapter.gd
class_name MyAdapter
extends GateriScenarioActorAdapter

const SPEED := 2.0

var _id: StringName
var _profile := GateriScenarioChannelProfile.new()
var _position := Vector3.ZERO


func _init(id: StringName) -> void:
	_id = id
	_profile.declare(&"move", GateriScenarioSchema.ChannelKind.VECTOR2)


func actor_id() -> StringName:
	return _id


func channel_profile() -> GateriScenarioChannelProfile:
	return _profile


# A tick of recorded input arrives here, as a channel state or as a snapshot of what an earlier run consumed.
func apply_channel_state(state: Dictionary) -> void:
	_consume((state.get(&"move", {}) as Dictionary).get(&"vector", Vector2.ZERO) as Vector2)


func apply_intent_snapshot(snapshot: Dictionary) -> void:
	_consume((snapshot.get(&"move", {}) as Dictionary).get(&"vector", Vector2.ZERO) as Vector2)


func encode_channel_state(state: Dictionary) -> Dictionary:
	return state.duplicate(true)


func decode_intent_snapshot(snapshot: Dictionary) -> Dictionary:
	return snapshot.duplicate(true)


# What the scenario's `wait_for` conditions read.
func observe() -> Dictionary:
	return {"position": _position}


# What a replay must reproduce at every checkpoint.
func checkpoint_state() -> Dictionary:
	return {"x": checkpoint_scalar(_position.x), "z": checkpoint_scalar(_position.z)}


func administrative_reset() -> void:
	pass


func _consume(vector: Vector2) -> void:
	_position += Vector3(vector.x, 0.0, vector.y) * SPEED / float(Engine.physics_ticks_per_second)
```


Your own game replaces the adapter's `_consume()` with a call into its real actor, and the two `Vector3` fields with
whatever decides its next tick.

If your own `_consume()` drives the engine's `Input` singleton (`Input.action_press()` or `Input.parse_input_event()`) and the game reads
`Input.is_action_just_pressed()` or `is_action_just_released()`, also override `applies_consumed_intent_between_ticks()` to return
`true`. The engine stamps a press edge with the next physics frame, so without it a take replays each edge one tick late and verify
reports a divergence at the first jump. An adapter that sets your own variables, like the one above, keeps the default `false`.
`GateriInputMapActorAdapter` already returns `true`.

**Part 2: a game that reads the `InputMap`.** This is the route that lets you record a take by playing (step B-7), because the adapter
above applies input and never reads it. If your game reads `Input.is_action_pressed()`, `Input.get_axis()` and friends, you do
not write channels. Which base class you extend decides the route: the adapter above extends `GateriScenarioActorAdapter`, which has
no `bind_input_map()`, so calling it there is a parse error. For this route the adapter extends `GateriInputMapActorAdapter` instead
and calls `bind_input_map()` after `super(id)`. The whole adapter, with the same two reporting methods as above:

```gdscript
class_name MyInputMapAdapter
extends GateriInputMapActorAdapter

var _player: Node3D


func _init(id: StringName, player: Node3D) -> void:
	super(id)
	_player = player
	bind_input_map()


func observe() -> Dictionary:
	return {"position": _player.position}


func checkpoint_state() -> Dictionary:
	return {"x": checkpoint_scalar(_player.position.x), "z": checkpoint_scalar(_player.position.z)}
```

When you have nothing to add, skip the subclass and build the adapter with
`GateriInputMapActorAdapter.from_input_map(&"player")`. Every project action becomes a channel
named after it, in name order. `move_left`/`move_right` and `move_up`/`move_down` (also `forward`/`back`) pair into one `move`
axis. `ui_*` actions are skipped unless `{"include_ui": true}`. `{"skip": [...]}` leaves actions out, and `{"axes": {...}}` or
`{"axes_file": "res://axes.json"}` names the pairs the detection cannot guess. A host is then about five lines. A working
project is in [examples/inputmap_quickstart](../examples/inputmap_quickstart) (`examples/run.sh inputmap_quickstart`).

An adapter built this way also records: open the workbench, press Record and play, and the take is what the game read from
`Input`, one sample a physics frame. Nothing else is written. You need your own adapter when the game reads input outside the
`InputMap`: raw `InputEvent`s in `_input`, `Input.get_vector` over actions the adapter is not bound to, the mouse position or a
joystick polled by device. To record such a game, give the adapter the two methods and the signal of the consumed-intent seam
(`records_consumed_intent()`, `start_`/`stop_consumed_intent_observation()`, `consumed_intent_snapshot`).

You should see, after saving the files, no errors in the Output panel and the host scene opening in the editor with your script on
its root.

The adapter above needs three more things from the project, which the snippets do not show: a `Node3D` named by `_player` that the
host builds in `build_world()` and hands to the adapter (`MyInputMapAdapter.new(&"player", player)` in `actor_adapters()`), and
two `InputMap` actions called `move_left` and `move_right` (Project Settings > Input Map) that something in your game reads, for
example `player.position.x += Input.get_axis("move_left", "move_right")` in a script on the player. The whole thing, with those
pieces written out, is [examples/inputmap_quickstart](../examples/inputmap_quickstart) (`host/host.gd` builds `walker.gd` and hands it
to the adapter).

If it does not match: a red parse error that names `GateriScenarioHost` means the plugin is not enabled yet (step B-2) or the
class cache is stale (step B-6).

The workbench's quick actions are a JSON file you edit by hand, `res://gateri_replay/quick_actions.json`. A file with one bad
entry offers none and says which line:

```text
{
  "actions": [
    {"label": "Jump", "hint": "Tap jump", "block": {"kind": "tap", "channel": "jump", "duration_s": 0.1}}
  ]
}
```

The workbench's **View** menu item "Save quick actions as JSON" writes the list you see to that path, so you start from it.

<a id="b-4"></a>
## B-4. Point the project at the host

In Project Settings (turn on Advanced Settings to see the `gateri_replay/` group), set `gateri_replay/host_scene` to your host
scene. Or write it in `project.godot`:

```
[gateri_replay]

host_scene="res://host/my_host.tscn"
```

Every setting lives under `gateri_replay/`. The plugin registers the full list. The environment switches the runner reads
start with `GATERI_REPLAY_` (the prefix is the `gateri_replay/proof/environment_prefix` setting).

You should see the setting hold your scene path. Until it does, the workbench says "Set the host scene first" and the command line
exits 2 with `gateri_replay/host_scene names no scene whose root is a GateriScenarioHost`.

<a id="b-5"></a>
## B-5. Write a scenario


A scenario is a JSON document, one file `res://scenarios/<name>.scenario.json` (the store's project root). It names the
actors and gives each a track of blocks, played in order. This one holds `move` to the right for half a second:

```json
{
	"schema_version": 1,
	"uuid": "0b8f3a5e-6d3c-4c8e-9a47-2f1d7c0e5b11",
	"name": "hold_right",
	"origin": "project",
	"runner_version": 1,
	"clock": {"base_physics_ticks": 60, "gameplay_scale": 1.0, "preserve_precision": true},
	"seed": 1,
	"limits": {"max_duration_s": 4.0, "pre_roll_s": 0.1, "post_roll_s": 0.1},
	"actors": [{"id": "walker", "role": "player", "actor_kind": "walker", "team": "player", "behavior": "scripted"}],
	"tracks": [{"actor": "walker", "blocks": [
		{"id": "a1", "kind": "wait", "duration_s": 0.2},
		{"id": "a2", "kind": "set_axis", "channel": "move", "vector": [1.0, 0.0], "duration_s": 0.5}
	]}]
}
```

The `uuid` is the scenario's identity: give each file its own (any version 4 UUID). `--scenario=` takes the file name
without its extension, the `name` or the `uuid`. Every field, and the block kinds, are in
[FORMATS.md](FORMATS.md#scenario-document).

Save it as `res://scenarios/hold_right.scenario.json`.

You should see it listed in the Scenarios dock after the dock refreshes (reopen the Scenarios tab if it does not).

If it does not match: an invalid scenario is refused with the reason, for example `Scenario hold_right.scenario.json is invalid: ...`.
Fix the field it names. Every field is in [FORMATS.md](FORMATS.md#scenario-document).

### A game driven by the mouse

A game whose menus or world answer the mouse gives its actor a pointer channel (`GateriPointerActorAdapter`, which pushes the
recorded mouse into the game viewport as real events) and names the controls a scenario may use, on the host's root:


```gdscript
func ui_target_rect(target_id: StringName) -> Rect2:
	var control := _targets.get(target_id) as Control        # your own table of names
	return control.get_global_rect() if is_instance_valid(control) and control.is_visible_in_tree() else Rect2()
```

A scenario (document schema 2, `runner_version` 2) then reads like a person's instructions, and holds no pixels:

```text
{"id": "c1", "kind": "click", "channel": "pointer", "target": "play_button"},
{"id": "c2", "kind": "drag", "channel": "pointer", "from_target": "slot_0", "to_target": "slot_1"},
{"id": "c3", "kind": "scroll", "channel": "pointer", "target": "card_list", "wheel": [0, -3]},
{"id": "c4", "kind": "point", "channel": "pointer", "position": [300, 170]}
```

Each block that names a target waits one tick first, so a control a block before it built on this tick has had its layout. The
recorded tape holds the pixels the names turned into. Answer from simulation state, not from a tween on the wall clock. The
blocks are in [FORMATS.md](FORMATS.md#pointer-blocks-and-ui-targets).

A complete minimal game that does all of this, with the scenario that clicks its button and the commands that record and verify
it, is [examples/ui_pointer](../examples/ui_pointer/README.md). Its game must live in the viewport the host's `bind()` is handed,
and the adapter must be given that viewport (`set_viewport`), or the run is refused with exit 2 instead of passing without a click.

**A pointer actor that also uses keys.** A strategy game clicks and also holds Shift or presses Ctrl+1. If its adapter declares those
key channels beside the pointer, the workbench has to write them to the tape too, and it can only do that if the adapter says how to
read them. Two methods do it:

```gdscript
func samples_door_channels() -> bool:
	return true

func sample_door_channels() -> Dictionary:
	# One value per declared channel except the pointer: what the game reads this tick.
	return {&"keys": _keys.sample_channel_state()}   # _keys is a GateriInputMapActorAdapter you hold
```

The keys already reach the game live (as `Input` state and as input events, so a game that reads `_input` sees them too), so the
workbench only reads this state and writes it to the tape. It never applies it a second time. Your adapter still decodes and applies those channels in `decode_intent_snapshot()` and `apply_intent_snapshot()`, as a replay
needs. If an actor declares channels and does not do this, pressing Record is refused and the message names the channels ("Actor
cursor takes a pointer and also declares keys, which a take cannot capture: return true from samples_door_channels() ..."). If a take
is already running and `sample_door_channels()` leaves a declared channel out, the take stops and says which one. Nothing is ever
recorded as the mouse alone.

The whole pattern, a pointer adapter that holds an `InputMap` adapter for its keys (the shape of a real-time-strategy cursor), is this.
`wrapped_adapters()` is the one line that passes the workbench's "a live take is running" fact on to the adapter you hold:

```gdscript
class_name MyCursorAdapter
extends GateriPointerActorAdapter

var _keys: GateriInputMapActorAdapter


func _init(id: StringName) -> void:
	super(id)
	_keys = GateriInputMapActorAdapter.new(id)
	_keys.bind_button(&"mark", &"my_mark_action", GateriScenarioSchema.ChannelKind.PRESS_HOLD)
	_keys.set_event_door(true)
	channel_profile().declare(&"mark", GateriScenarioSchema.ChannelKind.PRESS_HOLD)


func set_viewport(viewport: Viewport) -> GateriPointerActorAdapter:
	_keys.set_viewport(viewport)
	return super(viewport)


func wrapped_adapters() -> Array[GateriScenarioActorAdapter]:
	return [_keys]


func apply_channel_state(state: Dictionary) -> void:
	_keys.apply_channel_state(state)
	super(state)


func encode_channel_state(state: Dictionary) -> Dictionary:
	var packet := super(state)
	packet.merge(_keys.encode_channel_state(state))
	return packet


func apply_intent_snapshot(snapshot: Dictionary) -> void:
	_keys.apply_intent_snapshot(snapshot)
	super(snapshot)


func decode_intent_snapshot(snapshot: Dictionary) -> Dictionary:
	var state := super(snapshot)
	state.merge(_keys.decode_intent_snapshot(snapshot))
	return state


func samples_door_channels() -> bool:
	return true


func sample_door_channels() -> Dictionary:
	return _keys.sample_channel_state()


func administrative_reset() -> void:
	_keys.administrative_reset()
	super()


func dispose() -> void:
	_keys.dispose()
	super()
```

Add `observe()` and `checkpoint_state()` for your game's state as in step B-3. The toolkit's own tests run this shape against a small panel
that counts key presses, so a take that loses the key replays with fewer presses and diverges.

To name a control, select a `Control` and fill in **Replay UI target** at the top of the inspector: letters, digits, `_` and `-`,
at most 64. The name is saved in the scene as the node's `gateri_replay_ui_target` metadata. A name that is not valid is an
error under the field, and a name another control in the scene carries is a warning that names the other control. The toolkit
reads no scene, so your host still answers `ui_target_rect(id)`. It can find the control with
`root.find_children("*", "Control", true, false)` and `get_meta("gateri_replay_ui_target", "")`.

<a id="b-6"></a>
## B-6. Import the project once

Once per checkout, import the project so Godot builds its global class cache:

```
godot --headless --path . --import
```

The command line needs that cache. A fresh clone or a CI box has none, and every command then exits 1 behind parse errors.
Opening the project in the editor once does the same. In CI, run the import before every step that follows.

One import is what the commands in this guide need. `examples/run.sh` imports twice (`--editor --quit` two times) as a precaution: run
the import a second time if the first prints errors about a missing class, because the class cache is rebuilt as scripts are read.

You should see the command end with exit 0 and no `SCRIPT ERROR` lines.

If it does not match: the first error names the script. On a first import some engine builds print teardown noise at exit. The
exit code is what counts.

<a id="b-7"></a>
## B-7. Record a first take in the workbench

This needs a host with an adapter that records, from step B-3 part 2.

1. Open the workbench. Either press the **Record** button in the Scenarios tab, which opens it, or run:

   ```
   godot --path . --script res://addons/gateri_replay/cli/main.gd -- workbench --scenario=hold_right
   ```
2. In the library on the left, open `hold_right`. Press **Record** (F4).
3. Wait for the countdown. Gameplay is frozen for three seconds, then the layout switches to `record` (the game and one bar).
4. Play normally with the keys and pad your game reads.
5. Press F4 or Esc to stop.

You should see the window report "Recording after a 3 s countdown." (Basic adds "A live take stops at 60 s.". It is also in the Record button's
tooltip), then "Recording. Play normally; a key still held at Stop gets no release." A red banner over the game names the ways to stop:
the Stop button, F4 or Esc. When you stop, it reports "Take recorded:" with its length and ticks, then "Saved as a new take: Play
watches it, Save keeps it." Hover the bar to read a message cut at the window's edge. The take is written when it stops.

If it does not match:

- "Set the host scene first" means step B-4 is not done.
- "No actor of this host records consumed intent or takes a pointer, so there is nothing to record" means the adapter is the
  hand-written one from step B-3 part 1. Use the `InputMap` adapter of part 2.
- "Stop the run before recording" means a run is still playing. Press Stop first.
- A key your game uses is also a workbench key (F4, Esc, F11 or F12, the help key). The window prints a one-time warning that names the
  action. Move the workbench key with the project settings `gateri_replay/workbench/key_record`, `key_stop`, `key_layout` and
  `key_help`.

<a id="b-8"></a>
## B-8. Find the saved take

A take is saved when it stops, to `user://gateri_replay/scenarios/<scenario>_<time>.tape.json`. The window prints the full path when
the file has landed. Closing the window waits for the write. There is no Save recording button: to keep the take with its scenario, press **Save** or **Save as** in the Library, which writes the scenario and the take beside it.

To keep a take in version control, copy that file next to its scenario as `res://scenarios/hold_right.tape.json`, where the dock lists
it.

You should see the file at the printed path, and after you copy it, the tape listed in the Scenarios dock.

If it does not match: "The recording could not be saved: ..." names the reason. The journal in the scratch root stays, and the next
start of the workbench names it so nothing is lost.

<a id="b-9"></a>
## B-9. Replay in the same process

This is the quick check that your reset code works. It is a diagnostic, not the proof (step B-10 is).

Command line, which records a scenario and then replays the tape it wrote in the same process:

```
godot --headless --fixed-fps 60 --path . --script res://addons/gateri_replay/cli/main.gd -- run --scenario=hold_right --verify-exact --output=out/hold_right
```

`--fixed-fps` is required and must match your tick rate: without it a headless Godot paces physics to the wall clock.

In the workbench, press **Replay** after a take. It replays the recording in the window.

You should see one `SCENARIO_RUN completed ticks=<n> exact=true output=out/hold_right` line, and exit 0. The folder
`out/hold_right/` holds `result.json`, `tape.json` and `telemetry.json.zst`. In the workbench you should see the replay run to the
end and the window report that it completed.

If it does not match: "Replay done. The tape has no checkpoints, so there is nothing to compare" means the tape cannot prove
anything. Record it again from the workbench or with `run`. A line ending `exact=false` or a divergence line is a result,
not an error in the tool: go to step B-13.

<a id="b-10"></a>
## B-10. Replay in a fresh process

```
godot --headless --fixed-fps 60 --path . --script res://addons/gateri_replay/cli/main.gd -- replay --replay-tape=out/hold_right/tape.json --scenario=hold_right --expect-ticks=<ticks from result.json> --expect-hash=<final_state_hash from result.json>
```

`result.json` holds three hash fields. `--expect-hash` takes `final_state_hash` only. The others, such as `content_hash`, are the rules'
identity, and passing one prints "final state hash does not match" right after "Replay matches the tape 100%". That pair of lines
is the wrong field, not a failed replay.

A new process has run nothing else, so a bug that only hides behind process history shows here. Steps B-9 and B-10 together are
the proof that matters. Commit the tape and run this step in CI, after the import of step B-6.

You should see `SCENARIO_COLD_REPLAY completed ticks=<n> checkpoints=<n> exact=true tape=out/hold_right/tape.json`, and exit 0.

If it does not match: a `FOREIGN_DOMAIN` refusal means the tape was recorded on another machine class (another engine build,
operating system, CPU type or C library). Record it again on the machine that will replay it. It is not your bug.

<a id="b-11"></a>
## B-11. Verify from the command line

`verify` does steps B-9 and B-10 in one command. It replays a tape in a fresh child engine started at the tape's tick rate, so it
needs no `--fixed-fps` of its own:

```
godot --headless --path . --script res://addons/gateri_replay/cli/main.gd -- verify out/hold_right/tape.json
```

`verify --scenario=hold_right` records first and then replays the tape it wrote in a second process. In the workbench, the
**Verify** button does the same for the tape in hand.

You should see `SCENARIO_VERIFY verified out/hold_right/tape.json` and exit 0. In the workbench the window says the replay was exact.

If it does not match: exit 1 prints the child's divergence line (step B-13) and then `SCENARIO_VERIFY failed <tape> (replay exited 1)`.
Exit 2 means the arguments or the tape were refused before anything ran, for example a tape someone edited by hand. In the
workbench, "The scenario of this tape is not in the library, so a fresh process cannot open it" means you save the scenario
first. "The fresh process exited 0 but printed no verdict, so nothing was verified" means the child did not run the check, so read
the reason after it. The exit codes are in [EXIT_CODES.md](EXIT_CODES.md).

<a id="b-12"></a>
## B-12. Run and re-run from the Scenarios dock

With the plugin enabled, the editor's bottom panel has a **Scenarios** tab. It lists your scenarios (built-in, project, personal) and
the tapes earlier runs wrote, and runs them without leaving the editor:

- **Run all**, **Run selected**, **Re-run failed**, **Re-run last** and **Stop** are in the tab's toolbar. A scenario runs as two child
  engines, `run` (records it) then `replay` (replays the tape in a fresh process). A tape runs as one, `replay`. One child
  at a time, so a run at a fixed frame rate is never starved of a core.
- A row is green only when the child exited 0 and printed its passing verdict line. A divergence shows its first tick and
  field as a row under the failed step (`tick 812  walker.x  expected 1.000 got 1.002`). A tape the toolkit refuses to read is
  a warning row. An engine, timeout or missing-evidence problem is an error row with the reason. Select a row to read its log.
- Right-click a row for **Run**, **Verify**, **Show output folder** and **Copy command line**, which is the exact command, so a
  failure can be reproduced in a terminal. Right-click a scenario or a tape in the FileSystem dock for **Run scenario** or
  **Verify tape**.
- Alt+Shift+F5 re-runs the last session and Alt+Shift+F8 stops it. Open scripts and scenes are saved before a session starts,
  because the child reads the files on disk.
- Runs are written under `<artifact root>/editor/<session>/<n>-<scenario>/` (default `res://tmp/artifacts/gateri-replay/editor`), with
  `record.log` and `replay.log` beside the tape and `result.json`. The last session's results are kept in
  `last_session.json` there. The setting `gateri_replay/editor/job_timeout_s` (default 600) ends a child that runs too long.

You should see, after **Run selected** on `hold_right`, two steps under its row, `run` then `replay`, both green.

If it does not match: select the red or amber row and read its log. **Copy command line** gives you the same run in a terminal.

<a id="b-13"></a>
## B-13. Read a verdict and a divergence

Every route prints one verdict line and ends with an exit code (0 held, 1 did not hold, 2 refused, 5 best-effort difference).
[EXIT_CODES.md](EXIT_CODES.md) lists both. When a replay differs it prints the first divergence before the verdict:

```text
SCENARIO_COLD_REPLAY diverged at tick 30 (walker.x: expected 0.4333, got 0.4338).
```

Read it left to right: tick 30 is the first tick whose state differs from the tape, `walker.x` is the field, and the two numbers are
the tape's value and your game's value. Fix the first field, not the last, because later fields often differ only as a result.

To compare two runs, record both at the `full` profile (the default for `run`) and run:

```
godot --headless --fixed-fps 60 --path . --script res://addons/gateri_replay/cli/main.gd -- judge out/a out/b
```

You should see `REPLAY_DIVERGENCE none ticks=<n>` and exit 0 when they match, and `REPLAY_DIVERGENCE first_tick=<n> ...` with each
differing field and both values, exit 1, when they do not. Below the `full` profile `judge` answers `SAME_HASH` or `HASH_MOVED`.
Rerun at `full` to see the field.

To watch it, give `replay` the tape as its first argument, not as `--replay-tape=`:

```
godot --headless --fixed-fps 60 --path . --script res://addons/gateri_replay/cli/main.gd -- replay out/hold_right/tape.json --scenario=hold_right --video=out/replay.avi
```

It writes a movie with the tick stamped on every frame. It needs a display. On a server run it under `xvfb-run -a`. `--replay-tape=`
with `--video` is refused with exit 2.

A `run` without `--verify-exact` prints `exact=false`. That is not a failure: it says the tape was not replayed to check it. Add
`--verify-exact` (step B-9), or replay the tape in a fresh process (step B-10), to get `exact=true` or a divergence.

If it does not match: read [DETERMINISM_GUIDE.md](DETERMINISM_GUIDE.md) for what usually causes a divergence. If the error is
`FOREIGN_DOMAIN`, see step B-10.

<a id="b-14"></a>
## B-14. What happens at the free recording cap

In Basic a live take in the workbench stops by itself at 60 seconds of game time. That is 3,600 ticks at 60 Hz and 7,200 at 120 Hz.
The workbench tells you the limit when you arm ("A live take stops at 60 s.") and again while recording.

When the cap is reached the take stops and is saved with the first 60 seconds. The window says "Saved the first 60 s. Pro records any
length." followed by the saved path. Nothing is lost and nothing is cut off silently: the saved tape is a complete, exact tape of
those 60 seconds. A tape of any length, including one made by Pro, replays and verifies in Basic. The limit is only on how long
you can record by playing. A scenario run from the command line has no take cap. It has its own `max_duration_s`.

You should see the saved tape's tick count at about 3,600 (at 60 Hz) and the stop message above. If a button or a direction was still held
when the cap came, the message adds "A held channel is marked TRUNCATED HOLD (admin closed)." That means the tape holds no release for
it: the replay closes the hold itself at the last tick instead of pretending the player let go.

If it does not match: if a take stops earlier, check whether you pressed Esc or F4, or whether the window lost focus, which also
stops a take.

<a id="b-15"></a>
## B-15. A game that is not fully repeatable

Say so in the scenario (`"exactness": "best_effort"`) or on the command (`--best-effort`, on `replay`, `verify` and `run
--verify-exact`). A replay that differs from its tape then ends with `REPLAY_INEXACT first_tick=<n> fields=<k>` and exit code 5
instead of a failure. The tape replays its inputs, names the first tick that differs and how many fields differed there, and claims
nothing. A tape that matches still ends 0, and exact mode, the default, is unchanged. The examples in
[examples/nondeterministic](../examples/nondeterministic) show an unseeded `randf()` and a wall-clock read, each with its fix in
[DETERMINISM_GUIDE.md](DETERMINISM_GUIDE.md).

You should see exit 5 and the `REPLAY_INEXACT` line for a game that drifts, and exit 0 for one that does not.

If it does not match: exit 1 with a divergence means exact mode is still on. Add the flag or the scenario setting.

<a id="b-16"></a>
## B-16. Export without the editor code

The dock is editor code and never ships. In each export preset, exclude it with the other editor-only files, on the preset's
Resources tab under "Filters to exclude files/folders":

```
addons/gateri_replay/editor/**
addons/gateri_replay/plugin.gd*
addons/gateri_replay/cli/**
addons/gateri_replay/proof/**
addons/gateri_replay/workbench/**
addons/gdUnit4/*
addons/gateri_replay_gdunit/*
```

The filter is one field and takes a comma-separated list, so in the preset it reads
`addons/gateri_replay/editor/**, addons/gateri_replay/plugin.gd*, addons/gateri_replay/cli/**, addons/gateri_replay/proof/**, addons/gateri_replay/workbench/**, addons/gdUnit4/*, addons/gateri_replay_gdunit/*`
(the lines above are one entry each). `cli/`, `proof/` and `workbench/` are the folders besides the editor code that a shipped game never loads.
The last two lines are for a project that uses the GdUnit4 bridge: a shipped game never loads GdUnit4 or the bridge either. Leave
them out of the filter if the project has neither folder.

Do not work around a failed headless export by exporting again. A headless `--export-pack` aborts at its end on Godot 4.7.2 when
the project holds GdUnit4's folder (plugin on or off: GdUnit4 leaves a script object in `Engine` metadata that outlives the script
language. Fixed in 4.8-beta3). The exclude lines above stop it: with `addons/gdUnit4/*` and `addons/gateri_replay_gdunit/*` in the
exclude filter the export never loads GdUnit4's scenes, and the first export from an empty `.godot` exits 0 (measured on 4.7.2 with
GdUnit4 6.2.0. Without those two lines the same export exits 134, before and after an import pass). If your export still aborts,
check that both lines are in the preset you export, or export from a copy without `addons/gdUnit4/`, or use an engine from
4.8-beta3 on.

You should see an exported game that starts and plays without the Scenarios dock or the command line code. The project needs a main
scene for the exported game to start (Project Settings > Application > Run > Main Scene). A project without one exports, and its pack
then stops with "no main scene defined", which is the project's gap and not the toolkit's.

If it does not match: an export that fails on a missing class means the game itself references something in an excluded folder.
The host and adapter you wrote stay in. Only the editor, command line and proof folders go.

<a id="b-17"></a>
## B-17. Uninstall

1. In Project Settings, Plugins, untick "Gateri Replay" (and "Gateri Replay Pro" first if it is enabled).
2. Delete `addons/gateri_replay/` (and `addons/gateri_replay_pro/`, `addons/gateri_replay_gdunit/` if present).
3. Remove the `[gateri_replay]` section from `project.godot` if you want the settings gone.
4. Your scenarios and tapes are your own files under `res://scenarios/`. The toolkit does not remove them.

You should see the Scenarios tab gone from the bottom panel, and the project open with no plugin errors.

If it does not match: a script of yours that extends `GateriScenarioHost` or `GateriScenarioActorAdapter` fails to parse once the
addon is gone. Delete or detach your host and adapter too.

## Where to go next

[FORMATS.md](FORMATS.md), [EXIT_CODES.md](EXIT_CODES.md), [WORKBENCH.md](WORKBENCH.md), [CHANGELOG.md](../CHANGELOG.md) for what is
planned. With Gateri Replay Pro, continue with its `docs/PRO_GUIDE.md`, steps P-1 onward.
