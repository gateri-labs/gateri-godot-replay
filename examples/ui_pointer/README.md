# ui_pointer: a game driven by the mouse

One button in the game viewport. The scenario clicks it by name, so the click changes state (`clicks`) that every checkpoint holds.

- `host/host.gd`: the three things a UI game must do. (1) keep the viewport `bind()` is handed and put the controls in it,
  (2) give the adapter that viewport with `set_viewport`, (3) answer `ui_target_rect(name)` in that viewport's pixels.
- `host/adapter.gd`: a `GateriPointerActorAdapter` that reports `clicks`.
- `scenarios/click_the_button.scenario.json`: three clicks on `count_button`.

Run it from a clone: `GODOT=/path/to/godot examples/run.sh ui_pointer`. It records with `--verify-exact`, verifies the tape in a
fresh process, checks the last checkpoint holds `clicks > 0`, and shows the refusal (exit 2) of a copy with `set_viewport` removed.
A click on a rect outside the viewport fails the run, naming the target.
