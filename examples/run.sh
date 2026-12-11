#!/usr/bin/env bash
# Run one example headless from this clone: copies the example and the addon into a scratch project, imports it, and runs the
# example's commands, printing each command and its exit code.
#   GODOT=/path/to/godot examples/run.sh inputmap_quickstart
#   GODOT=/path/to/godot examples/run.sh nondeterministic
#   GODOT=/path/to/godot examples/run.sh ui_pointer
#   GODOT=/path/to/godot examples/run.sh state_3d
# Exit 0 only when every printed exit code is the one the example documents.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT:-$("$ROOT/tools/fetch.sh" godot stable)}"
source "$ROOT/tools/godot_guard.sh"; godot_require_47 "$GODOT"
example="${1:?name an example folder under examples/}"
[[ -d "$ROOT/examples/$example" ]] || { printf 'no example %s\n' "$example" >&2; exit 2; }
work="$(mktemp -d "${TMPDIR:-/tmp}/gateri-example.XXXXXX")"
[[ -n "${KEEP_WORK:-}" ]] || trap 'rm -rf "$work"' EXIT
cp -R "$ROOT/examples/$example/." "$work/"
mkdir -p "$work/addons" && cp -R "$ROOT/addons/gateri_replay" "$work/addons/gateri_replay"
cli=res://addons/gateri_replay/cli/main.gd
for _ in 1 2; do timeout 300 "$GODOT" --headless --path "$work" --editor --quit > "$work/import.log" 2>&1 || { tail -n 8 "$work/import.log" >&2; exit 1; }; done
failures=0
# step <expected exit> <label> <args...>: one engine command, its exit code printed against the documented one.
step() {
  local expected="$1" label="$2"; shift 2
  local code=0
  ( cd "${proj:-$work}" && timeout 180 "$GODOT" --headless --fixed-fps 60 --path "${proj:-$work}" --script "$cli" -- "$@" ) > "$work/step.log" 2>&1 || code=$?
  grep -E '^(SCENARIO_|REPLAY_)' "$work/step.log" | tail -n 3 | sed 's/^/    /'
  if grep -Eq '(SCRIPT ERROR|PARSE ERROR|ERROR:)' "$work/step.log"; then printf 'FAIL %s printed an engine error\n' "$label"; grep -E 'ERROR' "$work/step.log" | head -n 4; failures=$((failures + 1)); return; fi
  if [[ "$code" == "$expected" ]]; then printf 'ok   %s -> exit %s\n' "$label" "$code"; else printf 'FAIL %s -> exit %s, documented %s\n' "$label" "$code" "$expected"; tail -n 6 "$work/step.log"; failures=$((failures + 1)); fi
}
case "$example" in
  inputmap_quickstart)
    step 0 "run walk_and_jump (record, then replay in the same process)" run --scenario=walk_and_jump --verify-exact --output=out/walk
    step 0 "verify the tape in a fresh process" verify out/walk/tape.json
    step 0 "workbench --smoke records a take by playing A and D (an InputMap game records with no adapter code)" workbench --smoke --full --scenario=walk_and_jump --move-keys=A,D,W,S --output=out/take
    step 0 "verify the recorded take in a fresh process" verify out/take/tape.json
    step 0 "verify a take longer than the scenario's own 30 s limit (60 s)" verify out/take/capped_tape.json
    step 2 "an unknown scenario name is an argument refused before any world is built" run --scenario=no_such_scenario
    step 2 "verify --scenario with an unknown name is refused" verify --scenario=no_such_scenario
    ;;
  state_3d)
    step 0 "run shove_the_crate (a CharacterBody3D pushes a RigidBody3D; record, then replay in the same process)" run --scenario=shove_the_crate --verify-exact --output=out/shove
    step 0 "verify the tape in a fresh process" verify out/shove/tape.json
    step 0 "replay the tape on its own, expecting the recorded ticks" replay out/shove/tape.json --scenario=shove_the_crate
    # The point of the example: the tape carries 3D values (a Transform3D, a Basis, a Quaternion, a Vector3), and the crate moved.
    if python3 - "$work/out/shove/tape.json" <<'PY'
import json, sys
tape = json.load(open(sys.argv[1]))
text = json.dumps(tape)
states = [tape["checkpoint_states"][key]["player"] for key in sorted(tape["checkpoint_states"], key=int)]
moved = states[-1]["crate"]["__t"][9] - states[0]["crate"]["__t"][9]
ok = all(text.count('"%s"' % tag) > 0 for tag in ("__t", "__b", "__q", "__v3")) and moved > 2.0
print("    crate moved %.1f m; 3D tags in the tape: %s" % (moved, ", ".join(t for t in ("__t", "__b", "__q", "__v3") if '"%s"' % t in text)))
sys.exit(0 if ok else 1)
PY
    then printf 'ok   the tape holds 3D values and the crate moved\n'; else printf 'FAIL the tape holds no 3D values, or the crate did not move\n'; failures=$((failures + 1)); fi
    ;;
  nondeterministic)
    step 0 "record jitter_best_effort (a run never claims exactness)" run --scenario=jitter_best_effort --output=out/jitter
    step 5 "verify the jitter tape: the scenario says best_effort, so it reports where it drifted" verify out/jitter/tape.json
    step 0 "record wall_clock" run --scenario=wall_clock --output=out/clock
    step 1 "verify the wall_clock tape: exact mode, so the drift is a failure" verify out/clock/tape.json
    step 5 "verify the same tape with --best-effort" verify out/clock/tape.json --best-effort
    ;;
  ui_pointer)
    step 0 "run click_the_button (a click on a named control, recorded and replayed exact)" run --scenario=click_the_button --verify-exact --output=out/click
    step 0 "verify the tape in a fresh process" verify out/click/tape.json
    # The click must have changed the state the checkpoints capture; a run that clicked nothing also verifies exact.
    if python3 -c 'import json, sys; t = json.load(open(sys.argv[1])); last = t["checkpoint_states"][max(t["checkpoint_states"], key=int)]; sys.exit(0 if last["ui"]["clicks"]["__i"] > 0 else 1)' "$work/out/click/tape.json"; then
      printf 'ok   the end checkpoint holds clicks > 0\n'
    else
      printf 'FAIL the end checkpoint holds no click: the tape is exact and proves nothing\n'; failures=$((failures + 1))
    fi
    # Negative control, in a copy: the same game with `set_viewport` removed must be refused (exit 2), at record and at replay.
    proj="$work-no-viewport"; rm -rf "$proj"; cp -R "$work" "$proj"; rm -rf "$proj/out"; trap 'rm -rf "$work" "$work-no-viewport"' EXIT
    sed -i 's/\.set_viewport(_game_viewport) as UiPointerAdapter/ as UiPointerAdapter/' "$proj/host/host.gd"
    grep -v '^\s*#' "$proj/host/host.gd" | grep -q '\.set_viewport(' && { printf 'FAIL the negative control copy still sets the viewport\n'; failures=$((failures + 1)); }
    step 2 "negative control: a pointer adapter with no viewport is refused at record" run --scenario=click_the_button --output=out/refused
    mkdir -p "$proj/out/click" && cp "$work/out/click/tape.json" "$proj/out/click/tape.json"
    step 2 "negative control: and at replay" replay out/click/tape.json --scenario=click_the_button
    proj=""
    ;;
  *) printf 'no commands for %s\n' "$example" >&2; exit 2 ;;
esac
exit $(( failures > 0 ))
