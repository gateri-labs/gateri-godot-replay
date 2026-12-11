# itch.io page copy: Gateri Replay (free)

Draft for the itch page. Price: free. Licence: MIT.

**Title:** Gateri Replay

**Short description (under 100 characters):** Record a Godot run, replay it in a fresh process, and see which field diverged first.

**Tags:** godot, tools, testing, replay, determinism, addon

## Page text

Your replay plays back wrong, and you find out three weeks later. Gateri Replay catches it the day it breaks.

It records the inputs of a run of your Godot 4 game on a fixed tick, and saves your game's state at checkpoints. Replay the tape in a fresh process and the state has to match at every checkpoint. If it doesn't, you get the tick, the field and both values.

**What you get**

- A command line that records, replays and verifies runs without a window.
- An editor dock and a workbench window where you pick a run, play it, replay it and verify it.
- An InputMap adapter. A game that reads the InputMap needs no adapter code.
- Best-effort mode, which reports where your game stops repeating.
- An optional GdUnit4 bridge for checking tapes from your tests.

**What it doesn't do**

It checks your game. It doesn't make it deterministic. Exact replay needs a game that decides each tick from the recorded input and its own state.

**Try it in five minutes**

Download the free Gemleap sample and run `tests/replay.sh`. It records eight short runs, verifies each in a fresh process, and shows the tool catching a copy of the game whose gravity was changed.

**Install**

Copy `addons/gateri_replay/` into your project's `addons/` folder, then enable Gateri Replay in Project Settings, Plugins.

Tested on Linux with Godot 4.7.2. We haven't tested on Windows yet.

**Gateri Replay Pro**

Pro is a separate paid add-on. It adds suites of tapes, baselines and divergence clips. This free version works without it.

## Support

Open an issue on GitHub: https://github.com/gateri-labs/gateri-godot-replay/issues
