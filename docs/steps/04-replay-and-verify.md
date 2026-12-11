# 4. Replay and verify

Guide steps [B-9](../START_GUIDE.md#b-9), [B-10](../START_GUIDE.md#b-10) and [B-11](../START_GUIDE.md#b-11). Together they answer one question: does the same input give the same game?

The terminal output below is from a real run of the Gemleap `jump_full` scenario. `godot` is your engine binary (put it on `PATH` or write its full path).

## Replay in the same process (B-9)

In the workbench, press **Play** after a take: Play plays your new take until you edit the actions. The ⋯ menu beside the transport plays the original recording or reverts to it. The take plays back in the window, and the status line reports that it matched.

![The workbench after Replay: "Replay matches the tape 100% (12 checkpoints, 338 ticks)", with the take's jump and move inputs on the timeline](img/b09-replay.png)

This is a quick check that your reset code works. It is a diagnostic, not the proof.

From the command line, this records a scenario and replays the tape it wrote, in one process:

```
godot --headless --fixed-fps 60 --path . --script res://addons/gateri_replay/cli/main.gd -- run --scenario=jump_full --verify-exact --output=out/jump_full
```

```
SCENARIO_RUN completed ticks=102 exact=true output=out/jump_full
```

Exit 0. `--fixed-fps` is required and must match your tick rate. The folder `out/jump_full/` holds `result.json`, `tape.json` and `telemetry.json.zst`.

## Replay in a fresh process (B-10)

A new process has run nothing else, so a bug that hides behind process history shows up here. Take `ticks` and `final_state_hash` from the `result` block in `result.json`:

```
godot --headless --fixed-fps 60 --path . --script res://addons/gateri_replay/cli/main.gd -- replay --replay-tape=out/jump_full/tape.json --scenario=jump_full --expect-ticks=102 --expect-hash=<final_state_hash>
```

```
SCENARIO_COLD_REPLAY completed ticks=102 checkpoints=4 exact=true tape=out/jump_full/tape.json
```

Exit 0. Pass `final_state_hash` only. The other hash fields, such as `content_hash`, describe the rules and will print a mismatch if you pass them here. A `FOREIGN_DOMAIN` refusal means the tape was recorded on another kind of machine (engine build, operating system, CPU or C library): record it again on the machine that will replay it.

## Verify in one command (B-11)

`verify` does both of the checks above. It replays the tape in a fresh child engine at the tape's own tick rate, so it needs no `--fixed-fps`:

```
godot --headless --path . --script res://addons/gateri_replay/cli/main.gd -- verify out/jump_full/tape.json
```

```
SCENARIO_VERIFY verified out/jump_full/tape.json
```

Exit 0. In the workbench, press **Verify** (hover shows "Verify in fresh process"). The status line says the replay was exact.

![The workbench after Verify: "Verify passed: matches 100%."](img/b10-verify.png)

Commit the tape and run `verify` in CI, after the import from page 2. Exit 1 means the replay differed (page 6). Exit 2 means the arguments or the tape were refused before anything ran.

Next: [run from the dock](05-run-from-the-dock.md).
