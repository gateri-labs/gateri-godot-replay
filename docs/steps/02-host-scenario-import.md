# 2. Host, scenario and import

Guide steps [B-3](../START_GUIDE.md#b-3) to [B-6](../START_GUIDE.md#b-6). These steps are files and one command, so there is no editor screenshot. The expected result of each is written out.

If you are trying the toolkit on the Gemleap sample, all of this is already done for you: skip to [page 3](03-record-a-take.md).

## Write a host and an adapter (B-3)

The host is one scene whose root script extends `GateriScenarioHost`. It tells the toolkit how to build your world, which actors exist and what state to check. The adapter turns recorded input into your game's input.

The full working code is in [the guide, step B-3](../START_GUIDE.md#b-3). Pick the route first:

- Your game reads the engine's `InputMap` (`Input.is_action_pressed()` and friends): use `GateriInputMapActorAdapter.from_input_map(&"player")`. About five lines of host, and you can record by playing. See `examples/inputmap_quickstart`.
- Your game reads input some other way: write the adapter by hand (part 1 of the step).

When you save the files you should see no errors in the Output panel and the host scene open with your script on its root.

## Point the project at the host (B-4)

In Project Settings (turn on **Advanced Settings** to see the `gateri_replay/` group), set `gateri_replay/host_scene` to your host scene. Or put this in `project.godot`:

```
[gateri_replay]

host_scene="res://host/my_host.tscn"
```

Until this is set, the workbench says "Set the host scene first" and the command line exits 2.

## Write a scenario (B-5)

A scenario is one JSON file, `res://scenarios/<name>.scenario.json`. The guide has a complete `hold_right` example you can paste. Give each file its own version 4 UUID. After saving, reopen the Scenarios tab and the scenario is listed under **Project**.

## Import the project once (B-6)

```
godot --headless --path . --import
```

The command line needs the class cache this builds. A fresh clone or a CI box has none, and every other command then exits 1 behind parse errors. Opening the project in the editor once does the same.

You should see the command end with exit 0 and no `SCRIPT ERROR` lines. On a first import some engine builds print teardown noise at exit: the exit code is what counts. If the first run complains about a missing class, run it a second time.

Next: [record a take](03-record-a-take.md).
