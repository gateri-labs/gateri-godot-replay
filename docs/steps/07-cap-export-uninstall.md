# 7. Cap, export, uninstall

Guide steps [B-14](../START_GUIDE.md#b-14), [B-16](../START_GUIDE.md#b-16) and [B-17](../START_GUIDE.md#b-17). No screenshots: these are limits and settings.

## The free recording cap (B-14)

In Basic, a live take in the workbench stops by itself after 60 seconds of game time: 3,600 ticks at 60 Hz, 7,200 at 120 Hz. The workbench says so when you arm ("A live take stops at 60 s.") and again while you record. At the cap the take is saved with its first 60 seconds and the window says "Saved the first 60 s. Pro records any length." Nothing is cut off silently, and a tape of any length, including one made by Pro, replays and verifies in Basic. A scenario run from the command line has no take cap, only its own `max_duration_s`.

If a take stops earlier, check whether you pressed Esc or F4, or whether the window lost focus, which also stops a take.

## Export without the editor code (B-16)

The dock is editor code and never ships. In each export preset, open the Resources tab and put this in "Filters to exclude files/folders" (one field, comma separated):

```
addons/gateri_replay/editor/**, addons/gateri_replay/plugin.gd*, addons/gateri_replay/cli/**, addons/gateri_replay/proof/**, addons/gateri_replay/workbench/**, addons/gdUnit4/*, addons/gateri_replay_gdunit/*
```

Leave out the last two entries if your project has neither folder. Your host and adapter stay in the export. The result should start and play without the Scenarios dock or the command line code.

A headless `--export-pack` aborts at its end on Godot 4.7.2 when the project holds GdUnit4's folder and the export loads its scenes. The two GdUnit4 lines above stop that: with them the export exits 0. If yours still aborts, export from a copy that does not contain `addons/gdUnit4/`, or use an engine from 4.8-beta3 on. Exporting again does not help. The guide's [step B-16](../START_GUIDE.md#b-16) has the details.

## Uninstall (B-17)

1. Project Settings, Plugins: untick "Gateri Replay" (and "Gateri Replay Pro" first if it is on).
2. Delete `addons/gateri_replay/` (and `addons/gateri_replay_pro/`, `addons/gateri_replay_gdunit/` if present).
3. Remove the `[gateri_replay]` section from `project.godot` if you want the settings gone.
4. Your scenarios and tapes are your own files under `res://scenarios/`. The toolkit does not remove them.

The Scenarios tab is gone and the project opens with no plugin errors. A script of yours that extends `GateriScenarioHost` or `GateriScenarioActorAdapter` will fail to parse once the addon is gone, so delete or detach your host and adapter too.
