# 1. Install and enable

Guide steps [B-1](../START_GUIDE.md#b-1) and [B-2](../START_GUIDE.md#b-2). About two minutes.

## Install the folder (B-1)

1. Copy `addons/gateri_replay/` from this repository into your project's `addons/` folder.
2. If you use GdUnit4 and want tapes checked from your tests, copy `addons/gateri_replay_gdunit/` too.

The folder must be named exactly `gateri_replay` and sit directly under `addons/`, not one level deeper. In the FileSystem dock you should now see `res://addons/gateri_replay/plugin.cfg`.

## Turn it on (B-2)

1. In the menu bar, open **Project**, then **Project Settings...**.

   ![The Project menu with Project Settings at the top](img/b02-project-menu.png)

2. Open the **Plugins** tab. "Gateri Replay" is listed and not ticked yet.

   ![The Plugins tab with Gateri Replay unticked](img/b02-plugins-off.png)

3. Tick **Enable** beside "Gateri Replay".

   ![The Plugins tab with Gateri Replay ticked](img/b02-plugins-on.png)

4. Close the settings window.

A **Scenarios** tab now sits in the editor's bottom bar, and a **Re-run scenarios** button is in the top right.

![The editor's bottom bar with the new Scenarios tab](img/b02-scenarios-tab.png)

Click **Scenarios** and drag the bar above the panel upward to give it room. The list on the left holds the scenarios the toolkit finds, grouped as Built-in, Project, Personal and Runs. The toolbar has **Run all**, **Run selected**, **Re-run failed**, **Re-run last**, **Stop** and **Record**.

![The Scenarios dock, nothing run yet](img/b02-scenarios-dock.png)

If the tab does not appear, read the first error in the editor's Output panel and reopen the project once. There is no autoload: the dock is editor code and never ships with your game ([page 7](07-cap-export-uninstall.md)).

Next: [host, scenario and import](02-host-scenario-import.md).
