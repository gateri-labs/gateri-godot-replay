# 5. Run from the dock

Guide step [B-12](../START_GUIDE.md#b-12). The Scenarios tab runs everything without leaving the editor.

1. Open the **Scenarios** tab.
2. Press **Run all**, or select a scenario and press **Run selected**.

Each scenario runs as two child engines: `run` records it, then `replay` plays the tape in a fresh process. They run one at a time. Wait for the status line to read "Passed 8" (or your count).

![The dock after Run all: every scenario green with its record and replay steps, and the child's log on the right](img/b12-run-all.png)

In the editor, with a mouse-driven game open, the same dock lists that game's scenarios:

![The editor with a strategy game's map open and the Scenarios dock listing its built-in scenarios](img/b12-pointer-game-dock.png)

A row is green only when the child exited 0 and printed its passing verdict. A divergence shows its first tick and field under the failed step, for example `tick 812  walker.x  expected 1.000 got 1.002`. A tape the toolkit cannot read is a warning row. An engine, timeout or missing-evidence problem is an error row with the reason. Select a row to read its log.

Useful details:

- Right-click a row for **Run**, **Verify**, **Show output folder** and **Copy command line**. The copied command reproduces the run in a terminal.
- Right-click a scenario or a tape in the FileSystem dock for **Run scenario** or **Verify tape**.
- Alt+Shift+F5 re-runs the last session, Alt+Shift+F8 stops it. Open scripts and scenes are saved first, because the children read files from disk.
- Results are under `res://tmp/artifacts/gateri-replay/editor/` by default. A child that runs longer than `gateri_replay/editor/job_timeout_s` (600 s) is ended.

Next: [read a divergence](06-read-a-divergence.md).
