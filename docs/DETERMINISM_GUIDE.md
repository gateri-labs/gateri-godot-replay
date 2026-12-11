# Determinism guide: what a game must do to be replayable

Gateri Replay can only prove a game replays if the game can. This page is what we have learned the hard way. It is
written for someone who has never lost a week to a divergence.

## The rule

The state at tick N must be a function of the inputs, the content and the seed, and of nothing else. "Nothing else"
includes how many frames have been drawn, what ran in the process before, and what order the engine happened to visit
nodes in.

## What to do

- **Step the simulation on a fixed tick** and keep wall-clock time, render time and simulation time apart. A tick
  advances the game by the same amount of time on every machine. Tell the clock how: physics frames, or your own step
  (`HOST_STEPPED`).
- **Own your random numbers.** Derive each gameplay choice from a seed you record, plus a stable id, plus a channel
  name for what the choice is for. Never let particles, camera shake or audio draw from the generator that gameplay
  uses: particle count would change the replay.
- **Use stable ids, never object addresses.** Instance ids, allocation order and `get_instance_id()` differ between
  processes.
- **Make order explicit wherever it changes a result.** Do not rely on node-tree order, dictionary or set iteration,
  signal connection order, or async completion order. Say how ties break.
- **Sort `StringName`s by text.** `Array.sort()` on `StringName`s orders them by interned address, which depends on what
  the process loaded first. The same list sorts differently in a fresh process. Convert to `String` before sorting.
- **Keep presentation out of simulation.** Camera, particles, audio and the pose of a skeleton are reconstructed
  locally. Nothing in them may feed back into state.
- **Do not read the engine's frame counter** (`Engine.get_physics_frames()`, `Engine.get_process_frames()`) in
  simulation. A replay starts its count somewhere else.
- **Wait for state, not for time.** Asynchronous work (navigation map sync, resource loading) must finish at a tick you
  can name. Its completion order must not reach gameplay.
- **Round what you hash.** Positions, velocities and scalars in a checkpoint are rounded to a step (a thousandth for
  positions and velocities, a ten-thousandth for scalars, with the helpers on the actor adapter), so floating point
  noise below your tolerance does not look like a divergence. A tolerance is a statement about your game, not a way to
  make a red run green.
- **Reset everything an actor owns when it resets.** Counters that survive a reset make the first tick of a replay
  differ from the recording.

## Interface and pointer input

A game driven by a mouse, a menu or a touch screen replays only if its interface follows the same rules. A pointer scenario
pushes real mouse events into the game viewport at the head of each tick (`docs/design/POINTER_AND_UI_INPUT.md`), so every
handler and signal a click causes has run before the simulation steps. Five rules keep that exact:

1. **UI that gates gameplay runs on the simulation tick.** A disabled button during an animation or a shop timer is
   counted in ticks, never on idle frames or a `Timer` in idle mode.
2. **Tooltips, hover delays and cursor shapes are presentation.** Nothing the simulation reads may depend on them.
3. **Never read `Input.get_last_mouse_velocity()`, `DisplayServer.mouse_get_position()` or the window's mouse position in
   simulation.** Read the event, or the game viewport's own mouse position. The first two are the machine's cursor, which a
   replay does not move.
4. **World picking is simulation.** The ray from the camera through the cursor is cast in simulation code at a named tick,
   the camera it reads is simulation state in the checkpoint (an edge-scrolling camera moves on ticks from the recorded
   pointer), and the picked id goes in the checkpoint, so a divergence says "picked 12, replayed 13" and not a position
   three seconds later.
5. **Selection sets, the open panel and the dragged item are gameplay state when they change outcomes.** Put them in
   `checkpoint_state()`.

Replay footage and divergence clips draw the cursor for a game that has a pointer adapter: an arrow at the pointer's
position for the tick, filled red while a button is held. It is drawn under the stamp from the adapter's state after the
tick, so the frame index and every hash are unchanged, and `--stamp=off` leaves the picture as the viewport alone.

## What binds you to a machine class

Exactness holds inside one runtime domain. A tape records it: the engine version and commit, the platform and CPU
architecture, whether the build is debug or release, the physics engine, the SHA-256 of every loaded native library,
and a fingerprint of the C library's maths (a fixed table of inputs run through `sin`, `atan2`, `pow` and friends,
hashed as raw bytes).

Things that bind your game to the domain: `sin`, `cos`, `atan2`, `pow` and other transcendentals, float-to-text, the
physics engine, and native extensions. Things that do not: integer and fixed-point state, and plain arithmetic with
`sqrt`.

If you want a tape to replay on both Windows and Linux, keep simulation state integer or fixed-point.

## `FOREIGN_DOMAIN`

A tape from another domain, or one that records none, is refused as `FOREIGN_DOMAIN` before any tick is judged. It
means "this is another machine class", not "your game diverged". The remedy is to record on the machine that replays.
A debug and a release build of the same version are different domains, so a tape recorded in a shipped release is
refused in the editor. <!-- planned: --allow-foreign-domain, which runs anyway and reports equal or differing hashes as information, never as a pass. -->

## The first-divergence line

When two runs differ, `judge` finds the first tick whose hash differs, opens that tick on both sides and walks the
fields in order. It prints:

```
REPLAY_DIVERGENCE first_tick=<n> fields=<count> epsilon=<e>
  <dotted.path.of.the.field>
    recorded=<value>
    replayed=<value>
```

Read it like this: the first tick is where the two histories split, and the first field listed is the earliest thing
that went wrong. Fix that field's cause. Later fields are usually its consequences. A count above the listing limit
(12 by default) ends with `... N more fields`. An exact replay inside `run` ends with status `diverged` and one line
naming the tick, the first differing semantic field and both values.

Do not widen a tolerance until the runs agree. A terminal hash is not enough either: a run can diverge at tick 300 and
reconverge by the end, which is why the tape carries intermediate checkpoints.

## When your game is not repeatable yet

Most games can be, depending on how they are built, and that is the game's job: the toolkit records and judges, it does not
change what your game computes. While you are getting there, replay in best-effort mode (`--best-effort`, or `"exactness":
"best_effort"` in the scenario) so a drift is a report (`REPLAY_INEXACT first_tick=<n> fields=<k>`, exit 5) and not a failed
build. The usual causes and fixes:

| Cause | Fix |
| --- | --- |
| An unseeded `randf()` or `randi()` | Draw from a `RandomNumberGenerator` seeded from the scenario's seed, and put its state in the checkpoint. |
| A wall-clock read (`Time.get_ticks_msec()`, `OS.get_unix_time()`) deciding gameplay | Use the tick's fixed `delta` or a tick counter. |
| A physics pile (many bodies in contact) differing between runs | Same engine and physics version, a fixed tick, bodies created in the same order every time, and nothing in the checkpoint finer than the engine keeps (`checkpoint_vector` and `checkpoint_scalar` round). |
| Iterating a `Dictionary` or the node tree where order changes the result | Sort by a stable id first. |
| Input read in a different order from the recorded tick | Apply input in one place at the head of the tick. |

[examples/nondeterministic](../examples/nondeterministic) runs the first two and shows the report each gives.

## What the tool cannot tell you

It cannot tell you why your state moved, only where. For that, the usual fix is one of the items in the first list.
