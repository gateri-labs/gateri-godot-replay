# Pointer and UI input: design

How the toolkit records, replays and verifies a game driven by the mouse and by UI controls. Engine facts were measured on the pinned
Godot 4.7.2 (headless, Linux). The probes are pinned as contract cases in `tests/runner_contract/pointer_engine_facts_test.gd`.

## Engine facts (measured, Godot 4.7.2 headless)

| # | Probe | Result | Consequence |
| --- | --- | --- | --- |
| E1 | `Input.action_press(&"ui_accept")` with a focused `Button` in the game `SubViewport` | Button not pressed. No `_unhandled_input` call in the subviewport or the root, after a physics and a process frame. `Input.is_action_pressed()` is true. | The shipped adapter cannot drive any UI or any event-driven gameplay. |
| E2 | `SubViewport.push_input(InputEventMouseButton, true)` press then release over a `Button` | `pressed` fires synchronously inside the release `push_input()` call | Clicks can be injected deterministically at a known point in the tick. |
| E3 | `push_input(InputEventMouseMotion)` then `get_mouse_position()` | The subviewport reports the pushed position. The root still reports (0, 0) | Code that reads the game viewport's mouse position works. Code that reads the window's or `DisplayServer`'s does not. |
| E4 | Drag and drop through `push_input`: press, 5 px move, 100 px moves, release | No drag at 5 px. `_get_drag_data` after crossing the threshold. `_drop_data` synchronously on release | Engine drag-and-drop replays through the real path, threshold included. |
| E5 | `push_input(InputEventAction)` for `ui_down` then `ui_accept` | Focus moved to the neighbour, which pressed. The event also reached `_unhandled_input`. `Input.is_action_pressed()` stayed false | Event delivery and polling state are separate doors: an adapter must open both. |
| E6 | `Input.parse_input_event()` of mouse button events at the root | Buffered to the next frame: nothing arrives in the same tick, then the root's `_input` sees the events one frame late. A SubViewport not under a container never sees them (contract `pointer_engine_facts_test.gd`) | Not a usable injection route into the game viewport. Use `push_input` on the game viewport. |
| E7 | Buttons added to a `VBoxContainer` on one tick | Same tick: second button's rect is (0, 0). After the next physics frame it is (0, 35) | A click resolved against a control built this tick hits the wrong place: resolve targets at the next tick head. |
| E8 | `physics_object_picking` on the subviewport, `Area2D` `input_event` and `mouse_entered` after pushed motion and clicks | Settled from the pinned source (`viewport.cpp`, 4.7.2): `_process_picking` returns unless `mouse_in_viewport`, which only a window or a `SubViewportContainer` sets. After one `SubViewport.notify_mouse_entered()` the pick and `mouse_entered` arrive on the next physics frame, once, never inside `push_input()` (contract `pointer_engine_facts_test.gd`, E8 cases). | Engine picking is usable only by a host that calls `notify_mouse_entered()` and accepts one physics frame of latency. The toolkit does not promise it. Picking that decides gameplay belongs in simulation code (design, rule 4). |
| E9 | `Input.get_last_mouse_velocity()` and `get_mouse_button_mask()` after pushed events | (0, 0) and 0 | Global `Input` mouse state is untouched by `push_input`. Games must read the event or the viewport. The engine's velocity is wall-clock derived anyway and is banned in simulation. |

## Recommended design

### Two lanes, the game picks per action

1. **Semantic lane (preferred for gameplay).** The adapter turns the pointer into the game's own intent before the
   simulation reads it: "select units 3, 7, 9", "move order to cell (12, 7)", "play card 4 to slot 2". That intent is what
   the tape stores, exactly as today. It survives resolution, layout and theme changes, and a divergence names a game
   field, not a pixel. RTS orders and card plays should use this lane. The workbench records it and a `command`
   block authors it.
2. **Pointer lane (for UI, and for games whose code reads events).** A new `POINTER` channel kind carries the pointer
   itself, and the adapter replays it as real `InputEvent`s pushed into the game viewport (E2, E4). Menus, shops, drag and
   drop and anything written against `gui_input` or `_unhandled_input` then run through the engine's own path.

A game may use both: UI buttons through the pointer lane, world orders through the semantic lane.

### The `POINTER` channel value

Per tick, in the gameplay viewport's logical coordinates (the host's `viewport_size()`):

```
{"position": Vector2(x, y), "buttons": int, "wheel": Vector2(h, v), "relative": Vector2(dx, dy),
 "double": int, "edges": [ {"button": int, "pressed": bool}, ... ]}
```

- `position` is snapped to whole logical pixels on record, so a tape is readable and exact.
- `buttons` is the held mask (`MOUSE_BUTTON_MASK_*`). Press and release are mask changes between ticks.
- `wheel` counts notches this tick. `relative` is the captured-mouse delta for mouse-look games (the job a first-person host
  does by hand today).
- `double` is a mask of buttons whose press this tick is a double click. The recorder takes it from the OS event. The
  replay sets it. Nothing recomputes it from time.
- `edges` exists only when more than one transition happened inside one tick (a fast double click at 60 Hz), and keeps
  their order. A recipe never needs it.
- Neutral: position unchanged (not zero: a cursor does not teleport home), buttons 0, wheel and relative zero.
- All values are `Vector2` and int, which the contract already accepts (G5).

### Replay order inside a tick

The pointer adapter's `apply_channel_state()` runs in the runner's tick head, before gameplay consumers, and pushes, in
this fixed order: one motion event to `position` (with `relative` and the held mask. Velocity zero), then each button
transition in `edges` order or ascending button index, then wheel steps. Every push is synchronous (E2), so every GUI
handler and signal the click causes has run before the simulation's physics step. Keys and actions do the same:
`Input.action_press()` for polling and `push_input(InputEventAction)` for event consumers (E5), releases before
presses as the adapter already orders them.

### Record through the replay door

In record mode a custody node at the proof's input-custody priority (`proof/GateriScenarioProof.gd:27`, -70) intercepts
real events at the window, converts them to the gameplay viewport's logical coordinates, accumulates the tick's pointer
value and swallows the originals. The adapter then applies that value through the same `apply_channel_state()` path a
replay uses, and the recorder stores it. The game never sees a raw OS event in a recording, so record and replay cannot
differ in what reached the game. This is the existing recorder principle (`core/GateriScenarioRecorder.gd:5-9`) carried
to the event level.

### Naming UI targets

A document never holds a node path (identifiers only, `core/GateriScenarioSchema.gd:188-189`, `:217`). A host answers the
seam `ui_target_rect(target_id: StringName) -> Rect2` in viewport logical coordinates, for the targets it names (unique
names, a menu id, a card slot). A `click` or `drag` block resolves its target at the **head of the tick after** the
block opens (E7), clicks the rect centre (or an authored offset), and the generated tape stores the resolved pixels.
So a recipe survives a layout change, while an exact tape replayed after a layout change diverges at the click tick,
which is the correct answer.

### Rules the determinism guide holds for UI

1. UI that gates gameplay (a disabled button during an animation, a shop timer) runs on the simulation tick, never on
   idle frames or `Timer`s in idle mode.
2. Tooltips, hover delays and cursor shapes are presentation. Nothing the simulation reads may depend on them.
3. Never read `Input.get_last_mouse_velocity()`, `DisplayServer.mouse_get_position()` or the window's mouse position in
   simulation. Read the event or the game viewport (E3, E9).
4. World picking (a ray from the camera through the cursor) is simulation: the camera it reads is simulation state in the
   checkpoint (an RTS edge-scroll camera moves on ticks from the recorded pointer), the ray is cast in simulation code
   at a named tick, and the picked id goes in the checkpoint so a divergence says "picked 12, replayed 13" instead of a
   position three seconds later.
5. Selection sets, the open panel and the dragged item are gameplay state when they change outcomes. Put them in
   `checkpoint_state()`.

### Format impact

| Thing | Change | Why |
| --- | --- | --- |
| Tape envelope 3 | none | Events live inside `replay`. The compatibility rule in FORMATS.md keeps the envelope |
| Replay schema 2 | bump to 3, additive | An older reader must refuse a tape with pointer values rather than replay it with neutral input |
| Document schema 1 | bump to 2, additive (`DOCUMENT_SCHEMA_VERSION`, `core/GateriScenarioSchema.gd:11`) | New block kinds. `migrate()` upgrades 1 |
| Runner version 1 | bump to 2 (`:15`) | New channel kind |
| Telemetry stream 3 | none | A pointer channel is a new channel, not a new layout |
| Runtime domain | none | Pointer values are integers and whole-pixel floats |

Both bumps are additive and shipped in 1.1. `docs/FORMATS.md` holds the frozen formats.
