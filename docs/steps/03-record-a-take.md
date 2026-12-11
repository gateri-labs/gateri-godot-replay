# 3. Record a take

Guide steps [B-7](../START_GUIDE.md#b-7) and [B-8](../START_GUIDE.md#b-8). This needs a host with an adapter that records (the `InputMap` adapter from page 2).

## Open the workbench and pick a scenario

1. In the Scenarios tab, press **Record**. The workbench opens in its own window. You can also run `godot --path . --script res://addons/gateri_replay/cli/main.gd -- workbench --scenario=<name>`.
2. In the library on the left, click a scenario (here **Full jump**) and press **Open**.

![The workbench with Full jump open, its blocks listed and the timeline below](img/b07-open-scenario.png)

A game driven by the mouse records the same way. Record (F4) is the first button of the row under the game.

The status line at the bottom warns when a key your game uses is also a workbench key (F4, Esc, F11 or F12). If your own game shows it, move a workbench key with the `gateri_replay/workbench/key_*` project settings. This page stops the take with F4.

## Record

1. Press **Record** (F4). Gameplay freezes for three seconds while a countdown shows over the game.

   ![The countdown over the game, "Recording starts in 2 s"](img/b07-arm.png)

2. When the countdown ends, the layout switches to the game and one bar. Play normally with the keys or pad your game reads. Here: hold right, press space to jump.

   ![Recording in progress, the character part way across the level](img/b07-recording.png)

3. Press Stop, F4 or Esc to stop.

The status line reports "Take recorded:" with its length and ticks, then "Saved as a new take: Play watches it, Save keeps it."

![The workbench after stopping: the take is listed under Full jump as a new take, its inputs are on the timeline, and the status line names the file](img/b07-saved.png)

## Find the saved take (B-8)

The take is written when you stop, to `user://gateri_replay/scenarios/<scenario>_<time>.tape.json`. The window prints the full path. Closing the window waits for the write. To keep the take in the Library, press **Save** or **Save as** in the Library: it saves the scenario and puts the take beside it, and the Library marks the scenario "(recording)".

To keep a take in version control, copy that file next to its scenario as `res://scenarios/<name>.tape.json`, where the dock lists it.

If the window says "The recording could not be saved", it names the reason, and the journal in the scratch root stays so nothing is lost.

Next: [replay and verify](04-replay-and-verify.md).
