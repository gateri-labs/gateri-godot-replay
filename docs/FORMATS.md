# Formats

What is written to disk, and which numbers change when it does. A reader can check each of these against the
`addons/gateri_replay/core/` classes. Formats freeze at the 1.0 repository cut. Until then a version number bump is
the only allowed change.

| Thing | Version | Owner |
| --- | --- | --- |
| Tape envelope | 3 | `GateriScenarioTape` |
| Replay schema (inside the tape) | 3 (1, 2 and 3 are read) | `GateriScenarioReplayContract` |
| Telemetry stream | 3 | `GateriScenarioTelemetryStream` |
| Packet schema | the adapter's own | each actor adapter |
| Checkpoint schema | bound by name, for example `player:3` | the host |
| Runtime domain | schema 2 | `GateriScenarioRuntimeDomain` |

## Scenario document

The file a game writes first: one JSON object, `<name>.scenario.json`, under the store's project root (`res://scenarios` by
default). [START_GUIDE.md](START_GUIDE.md) shows a working one. `examples/inputmap_quickstart/scenarios/walk_and_jump.scenario.json`
is a fuller one. `GateriScenarioDocument` reads it and refuses a file it cannot validate, naming the field.

| Field | Meaning |
| --- | --- |
| `schema_version` | Integer, 2 today. 2 adds the `point`, `click`, `drag` and `scroll` blocks (a file that holds one and says 1 is refused). A schema 1 file is still read and runs as it always did. A newer file is refused. `GateriScenarioDocument.migrate()` upgrades a document dictionary, and nothing does it for you, because the content hash covers the schema: an upgraded scenario is a new one to every tape bound to the old hash. |
| `uuid` | The scenario's identity, a UUID (8-4-4-4-12 hexadecimal digits). It survives a rename or a copy of the file. Give every file its own. |
| `name`, `description`, `tags` | A name (required, 120 characters at most), free text, and identifiers. `--scenario=` finds a file by its file name, `name` or `uuid`. |
| `origin` | `builtin`, `project`, `personal`, `recorded` or `generated`. Which store root the file lives in. |
| `source_uuid`, `created_utc`, `modified_utc` | Provenance. Leave `source_uuid` empty unless the file is a copy. |
| `runner_version` | 1 when the file uses nothing newer, 2 when a block sets a pointer channel (a file that omits it says 1). A file that names a version this build does not provide is refused, so an older runner never meets a pointer block. |
| `stage` | `{"preset": <identifier>, "options": {}}`: what a host's world builder is asked for. A host may ignore it. |
| `clock` | `base_physics_ticks` (1 to 1000, your physics rate), `gameplay_scale` (0.05 to 4.0) and `preserve_precision`. |
| `seed` | An integer the host seeds its own generators from. |
| `limits` | `max_duration_s` (30 by default, 300 at most), `pre_roll_s` (0.35) and `post_roll_s` (0.6), both up to 5. Every scenario ends: a gate that never opens runs into `max_duration_s`. |
| `loadout`, `input_policy`, `cameras` | Objects a host reads. `{}` for a host that needs none. |
| `actors` | One object each: `id` (identifier, unique), `role`, `actor_kind`, `team`, `behavior` (`inert`, `reactive`, `scripted`, or `autonomous` with `accept_inexact_autonomy: true`, which cannot be claimed exact), and `transform` (`position` as three numbers, `yaw_deg`). |
| `tracks` | One object an actor, at most: `{"actor": <id>, "blocks": [...]}`. The blocks run in order. |
| `expectations` | A list of `{"id", "condition"}` objects. Validated today. The runner does not evaluate them yet. Leave `[]`. |

A block is `{"id", "kind", ...}`. These kinds exist. A block may also carry `label`, `disabled` (skipped), and `parallel`
(starts without making the next block wait for it):

| Kind | Fields | What it does |
| --- | --- | --- |
| `wait` | `duration_s` | Nothing, for that long. |
| `set_axis` | `channel`, `vector` (two numbers) or, on a pointer channel, `pointer` (an object, below). Optional `duration_s` | Sets a vector channel (a stick) or a pointer channel to the value, for `duration_s` if given and until the next `set_axis` or the end if not. |
| `tap` | `channel`, optional `duration_s` | A press and a release. A pulse channel is one tick. A held-capable channel defaults to its profile's tap length. |
| `hold` | `channel`, `duration_s` | A press, held for that long, then released. |
| `hold_until` | `channel`, `condition`, `timeout_s`, `on_timeout` | Held until the condition is true. |
| `down`, `up` | `channel` | A press that stays down, and its release. Every `up` needs an earlier `down`. A `down` with no `up` is released at the end of the scenario. |
| `wait_for` | `condition`, `timeout_s`, `on_timeout` | Waits until the condition is true. |
| `command` | `command`, `params` | Runs a command the actor's adapter supports (`command_ids()`). |
| `point`, `click`, `drag`, `scroll` | `channel` (a pointer channel) and where, see [Pointer blocks and UI targets](#pointer-blocks-and-ui-targets) | Schema 2. Move the cursor, press and release a button, drag, or turn the wheel. Where is a UI target's name or a position. |
| `bookmark` | `bookmark` | Records a named mark with its tick and emits the runner's `bookmark_reached` signal. |
| `end` | none | Ends the track's program here. |

`channel` names a channel the actor's adapter declares in its channel profile (`move` above is a `VECTOR2` channel. A pointer channel is `POINTER`, set only with `set_axis`). A
`condition` is `{"type": ...}` with `state` (`path` into the adapter's `observe()` result, `op` of `eq`, `ne`, `lt`, `lte`,
`gt`, `gte`, `truthy` or `falsy`, and `value`), `event` (`event`), `displacement` (`min_m`, metres from where the block
started) or `elapsed` (`seconds`). `timeout_s` is 3 by default and 60 at most. `on_timeout` is `fail` (the default) or
`continue`. A document that cannot finish inside `max_duration_s` even when every gate times out is refused when it is loaded.

## Pointer blocks and UI targets

Schema 2. A recipe says *where* in a name the host answers for, never in a node path, and the runner turns the name into
pixels when the block runs, so a scenario survives a layout change. Every block needs a `channel` that is a pointer channel, is
sequential (no `parallel`), and says where with `target` or `position`:

| Field | Meaning |
| --- | --- |
| `target` | An identifier (letters, digits, `_` and `-`, 64 at most): the name the host's `ui_target_rect()` answers for. The block acts on the centre of that rect. |
| `offset` | Optional, with a `target`: `[dx, dy]` pixels added to the centre. |
| `position` | `[x, y]` in the gameplay viewport's logical pixels, instead of a target. Snapped to whole pixels. |

| Kind | More fields | The ticks it takes |
| --- | --- | --- |
| `point` | optional `duration_s` | The cursor goes there and stays: one tick, or `duration_s` rounded up to whole ticks. |
| `click` | optional `button` (1 left, 2 right, 3 middle, 8 and 9 side), `count` (1, or 2 for a double click), `hold_s` (0.05) | Press for `hold_s` rounded up to whole ticks, then one release tick. A double click is that twice, the second press flagged as a double click. |
| `drag` | `from_target` or `from_position`, `to_target` or `to_position` (each with its own `_offset`), optional `button`, `duration_s` (0.25, the sweep), `hold_s` (wait at the end before the release) | One press tick, a sweep in a whole tick's steps along the straight line from one end to the other (`duration_s` rounded up), the dwell, one release tick. |
| `scroll` | `wheel` `[h, v]`, whole notches (positive `v` is up) | The notches arrive on one tick. |

A block that names a target (or two) waits **one tick before it acts**: a control built on the tick before has no layout until
the engine's next frame, so the rect is asked for at the head of the tick after the block starts, and the click lands where the
control is. A block that gives only positions has no wait. The runner asks the host for each target when the part that uses it
begins, so a drag's far end is where its target is at the end of the sweep. A name the host does not know, or a rect with no
area, fails the run naming the block and the target.

The generated tape stores the resolved pixels, so replaying it never asks the host: a layout change moves the recipe's click and
leaves the old exact tape clicking the old pixel, which diverges at that tick. That is the intended answer, not a flake.

The compiler lowers each block to bounded `set_axis` segments on the channel (the span and timeline names carry the block's id, a
number and the part: `go.0.settle`, `go.1.press`). The host seam, on the root of the host scene:

```gdscript
func ui_target_rect(target_id: StringName) -> Rect2:   # viewport logical pixels; Rect2() when unknown, hidden or not laid out
```

## Tape (envelope 3)

One JSON file. Top-level keys, in order: `envelope_version`, `uuid`, `kind` (`recorded` or `generated`),
`scenario_uuid`, `scenario_content_hash`, `content_hashes`, `source_tape_uuid`, `recorded_utc`, `provenance`,
`clock_segments`, `terminal_closures`, `checkpoint_states`, `observer_digest`, `outcome`, `replay`, `tape_hash`.

- `replay` holds the replay schema 3 tape: a header (`replay_schema_version`, tick rate, content hash) and events.
  Each event is an input or an external event at a tick, with optional metadata (integer gameplay microseconds, a
  clock segment id, an input source kind). Schema 2 and 3 are additive over 1: every v1 and v2 tape stays valid. A tape
  is written as schema 3, so a reader that knows only schema 2 refuses it instead of replaying a pointer tape with
  neutral pointer input.
- `content_hashes` maps a domain name to a hash: the gameplay content the recording consumed, and
  `runtime_domain`, the machine class (see DETERMINISM_GUIDE.md). Envelope 3 binds this map both ways: a tape must name
  every domain the runtime supplies, so a tape recorded under other rules or another machine is refused instead of
  replayed. An older tape is not exact evidence, though it converts to a recipe for playback.
- `clock_segments` record the tick rate and time scale. An exact tape is never resampled to another rate.
- `checkpoint_states` are the retained states that make a divergence readable.
- `scenario_content_hash` is the scenario document's hash. The header's `content_hash` is your game's rules content.
  They are different things.

### Values a checkpoint or an initial state may hold

A state is a dictionary of these, nested in dictionaries (string keys) and lists as deep as you like. Anything else is refused when it
is recorded, with a message that names the type and says how to convert it.

| You keep | On the tape | Notes |
| --- | --- | --- |
| `null`, `bool`, `String`, `StringName`, `float` | as JSON | A float must be finite. Hashes see it to six decimals. |
| `int` | `{"__i": n}` | Any 64-bit integer. Beyond +/-2^53 the file holds it as text, `{"__i": "2343518260280137770"}`, because a JSON number is read back as a float and would lose the low bits. A `RandomNumberGenerator.state` or a `hash()` is such a number. |
| `Vector2`, `Vector3`, `Quaternion`, `Basis`, `Transform3D` | `__v2`, `__v3`, `__q`, `__b`, `__t` | Lists of floats. |
| `Vector2i`, `Vector3i`, `Rect2i` | `__v2i`, `__v3i`, `__r2i` | Lists of whole numbers (32-bit). |
| `Rect2`, `Transform2D`, `Color` | `__r2`, `__t2`, `__c` | Lists of floats: x, y, width, height. X column, y column, origin. R, g, b, a. |

The integer and vector types are different values: a `Vector2i(1, 2)` never hashes as a `Vector2(1, 2)`, and the tape gives you back
the type you stored. The text form of an integer is read only for a value outside +/-2^53 and only as `str(n)` writes it, so one
value has one spelling. A tape file that holds a rounded float there (one written before this form existed, which already lost the
low bits) is refused with the field named, never hashed as the number it became. A tape that holds no such integer is unchanged.

Not carried: the packed arrays (they would come back as plain arrays. Store an `Array`), `Vector4`, `AABB`, `Plane`, `Projection`
(store the numbers), `NodePath` (store text), `RID` (store an id of your own), and every `Node`, `Object`, resource, `Callable` and
`Signal`. A one-key dictionary named like a tag (`{"__i": ...}`) is the tag, so do not use those keys for your own data. A game dictionary whose only key is a tag name reads back as the tagged type, not as your dictionary.

## Pointer channel

A `POINTER` channel carries a mouse or touch cursor in the gameplay viewport's logical pixels (the host's
`viewport_size()`), so a tape replays at any window size. `GateriPointerActorAdapter` replays it as real mouse events
pushed into the game viewport. The value is one dictionary a tick, in a recipe's `pointer` object, in the runner's channel
state and in a tape's input event (`intent.<channel>`):

| Field | Type | Meaning |
| --- | --- | --- |
| `position` | `Vector2` (two numbers in a recipe) | Whole logical pixels, snapped on authoring. Absent means the cursor stays where it is: a cursor never teleports home. |
| `buttons` | integer | The held mask: 1 left, 2 right, 4 middle, 128 and 256 the side buttons. A press or a release is a change of the mask between ticks. |
| `wheel` | `Vector2` | Whole notches this tick: x horizontal, y vertical, positive y up. |
| `relative` | `Vector2` | The motion delta this tick, for a captured mouse. Zero: the adapter sends the distance the cursor travelled, which is what starts an engine drag. |
| `double` | integer | The buttons whose press this tick is a double click, a mask. Taken from the recording, never recomputed from time. |
| `edges` | list | `{"button": 1, 2, 3, 8 or 9, "pressed": bool}` in order, only when more than one transition fell inside one tick (a fast double click). |

In a recipe a `set_axis` block sets the value. Its `wheel`, `relative`, `double` and `edges` apply on the block's first tick
only, while `position` and `buttons` hold until the next `set_axis` or the end, when the value returns to neutral (buttons
released, cursor left in place). Only `Vector2` and integers appear, which the replay contract accepts.

Each tick the adapter pushes, in this order: one motion event to `position` (when it moved, or `relative` is set), then the
button transitions in `edges` order or, with none, the mask's changes in ascending button index, then the wheel notches,
vertical before horizontal. Every push is synchronous, so each GUI handler a click causes has run before the physics step.

## Telemetry stream (format 3)

File name `telemetry.json.zst`. Written as the run goes, so memory does not grow with the length.

- A header: one JSON line, in a zstd skippable frame. It holds the formats, schemas, the channel table (id, kind,
  hashed, volatile paths), the capture profile and its hash, the tick rate, the scenario and tape identities and the
  runtime fingerprint.
- Blocks of 64 ticks. Each block has a header line (`block`, `first`, `ticks`, `first_tick`, `raw`, `zstd`,
  `hash_raw`, `hash_zstd`), then zstd frames holding the block's hash rows and its ticks (compact JSON, one element a
  line).
- A hash column: each tick's semantic hash and the SHA-256 of every hashed channel, at every capture profile.
- A trailer: `end`, `samples`, `blocks`, `error`. A stream without its trailer is incomplete.

Plain decompression of the whole file gives the ticks as text. Table channels write on change and carry a serial on
every tick. A channel's hash is over its `"key":value` pieces as written, in packet order, so a reader can recompute it
from the text alone, and the reader verifies each block it opens against its hash rows.

Capture profiles say which channels' text is written: `full`, `standard`, `quick`, plus a per-channel override
(`--channel=<id>:<detail>`). Details are `every_tick`, `every_nth:<N>`, `on_change`, `events_only`, `hash_only` and
`off`. A channel set to `off` is neither built nor hashed. The run then makes no identity claim and a hash compare
refuses it.

## Size cap

A tape file over 128 MB is refused before it is read (`GateriScenarioStore.MAX_TAPE_BYTES`. `replay` exits 1 and `verify` exits 2, as EXIT_CODES.md says). A tape that large would need several GB of memory to parse.

## Run output

`result.json` holds the scenario name, uuid and content hash, the source revision, the run result, the telemetry sample
count and format, and the capture profile record.

## Compatibility rule

A change to how a stream is laid out bumps the stream format, and two streams of different formats refuse to compare.
A change to a checkpoint packet bumps its schema number. Neither changes the tape envelope.
