#!/usr/bin/env bash
# The pointer custody proof under a real X server: the workbench opens on the bare project's pointer scenario in a window, `xdotool`
# arms a recording, clicks a button and drags an item between two cells with real X events, and stops it; the workbench replays
# the take, saves it and has a fresh process verify it. Then this script verifies the take once more from the command line and
# shows a host whose button moved refuses it.
#   tools/xvfb_pointer_proof.sh
# Needs: Xvfb and xdotool (the check skips nowhere: a missing tool is exit 2). Environment: GODOT, GDUNIT_DIR (optional here),
# KEEP_WORK=1, SCENARIO (default bare_pointer; bare_pointer_keys also presses the key its cursor actor declares and checks it is in the take), DISPLAY_NUMBER (default 97), UI_SCALE (the workbench's `gateri_replay/workbench/ui_scale` for the run, default auto),
# SCREEN (the X screen, default 1280x720x24), KEEP_TAPE (a path the saved take is copied to). Output ends with `XVFB_POINTER_PROOF tests_run=<n> failed=0` and exit 0 when it held.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT:-$("$ROOT/tools/fetch.sh" godot stable)}"
source "$ROOT/tools/godot_guard.sh"; godot_require_47 "$GODOT"
for tool in Xvfb xdotool python3; do command -v "$tool" > /dev/null || { printf 'xvfb proof: %s is not installed\n' "$tool" >&2; exit 2; }; done
[[ -x "$GODOT" ]] || { printf 'xvfb proof: no engine binary at %s\n' "$GODOT" >&2; exit 2; }
SCREEN="${SCREEN:-1280x720x24}"
work="$(mktemp -d "${TMPDIR:-/tmp}/gateri-replay-xvfb.XXXXXX")"
display=":${DISPLAY_NUMBER:-97}"
xvfb_pid=""
godot_pid=""
cleanup() {
  [[ -n "$godot_pid" ]] && kill "$godot_pid" 2> /dev/null
  [[ -n "$xvfb_pid" ]] && kill "$xvfb_pid" 2> /dev/null
  [[ -n "${KEEP_WORK:-}" ]] || rm -rf "$work"
}
trap cleanup EXIT
tests_run=0
cli=res://addons/gateri_replay/cli/main.gd
pass() { tests_run=$((tests_run + 1)); printf 'ok   %s\n' "$1"; }
fail() { printf 'FAIL %s\n' "$1" >&2; [[ -f "$work/workbench.log" ]] && tail -n 12 "$work/workbench.log" | cut -c1-200 >&2; printf 'XVFB_POINTER_PROOF tests_run=%d failed=1\n' "$tests_run"; exit 1; }

project="$work/project"
mkdir -p "$project/addons"
cp -R "$ROOT/tests/bare_project/." "$project/"
cp -R "$ROOT/addons/gateri_replay" "$project/addons/gateri_replay"
[[ -n "${GDUNIT_DIR:-}" && -f "${GDUNIT_DIR}/plugin.cfg" ]] && cp -R "$GDUNIT_DIR" "$project/addons/gdUnit4"
[[ -n "${UI_SCALE:-}" ]] && sed -i "s#^proof/artifact_root=.*#&\nworkbench/ui_scale=${UI_SCALE}#" "$project/project.godot"
[[ -z "${UI_SCALE:-}" ]] || grep -q "^workbench/ui_scale=" "$project/project.godot" || fail "the bare project has no gateri_replay section to hold ui_scale"
for pass_number in 1 2; do
  timeout 300 "$GODOT" --headless --path "$project" --editor --quit > "$work/import-$pass_number.log" 2>&1 || fail "editor import $pass_number"
done

Xvfb "$display" -screen 0 "$SCREEN" -nolisten tcp > "$work/xvfb.log" 2>&1 &
xvfb_pid=$!
for _ in $(seq 1 50); do DISPLAY="$display" xdotool getdisplaygeometry > /dev/null 2>&1 && break; sleep 0.1; done
DISPLAY="$display" xdotool getdisplaygeometry > /dev/null 2>&1 || fail "the X server did not start"
export DISPLAY="$display"

mkdir -p "$work/out"
"$GODOT" --rendering-driver opengl3 --fixed-fps 60 --resolution "${SCREEN%x24}" --position 0,0 --path "$project" --script "$cli" -- \
    workbench --smoke --operator --scenario="${SCENARIO:-bare_pointer}" --output="$work/out" > "$work/workbench.log" 2>&1 &
godot_pid=$!

# The window is up when the smoke has opened the scenario; F4 arms, and the recording starts after its countdown.
for _ in $(seq 1 100); do grep -q "ok   the scenario opens" "$work/workbench.log" 2> /dev/null && break; kill -0 "$godot_pid" 2> /dev/null || fail "the workbench exited before it opened the scenario"; sleep 0.2; done
grep -q "ok   the scenario opens" "$work/workbench.log" || fail "the workbench never opened the scenario"
# No window manager runs here, so the window takes the X focus once: do it before anything is recorded, because the engine tells
# every control the window lost its focus, which drops a button that is held at that moment.
window="$(xdotool search --pid "$godot_pid" 2> /dev/null | tail -n 1)"
[[ -n "$window" ]] || fail "no X window belongs to the workbench"
xdotool windowfocus "$window" 2> /dev/null
xdotool mousemove 5 5 click 2
sleep 0.5
xdotool key F4
for _ in $(seq 1 100); do [[ -s "$work/out/recording" ]] && break; kill -0 "$godot_pid" 2> /dev/null || fail "the workbench exited during the countdown"; sleep 0.2; done
[[ -s "$work/out/recording" ]] || fail "the recording never started"
pass "F4 armed a recording and it started after the countdown"

# The recording file is in the workbench's logical units; X sees them times the interface scale.
read -r vx vy vw vh vpw vph < <(python3 -c 'import json,sys; v=json.load(open(sys.argv[1])); s=v.get("scale",1.0); print(v["x"]*s, v["y"]*s, v["w"]*s, v["h"]*s, v["viewport_w"], v["viewport_h"])' "$work/out/recording")
at() { python3 -c 'import sys; lx,ly,vx,vy,vw,vh,pw,ph=map(float,sys.argv[1:]); print(round(vx+lx*vw/pw), round(vy+ly*vh/ph))' "$1" "$2" "$vx" "$vy" "$vw" "$vh" "$vpw" "$vph"; }
read -r bx by < <(at 45 22)       # the Count button's centre, in the game's logical pixels
read -r sx sy < <(at 135 35)      # the filled cell
read -r tx ty < <(at 225 35)      # the empty cell
xdotool mousemove "$bx" "$by"; sleep 0.3
xdotool mousedown 1; sleep 0.2; xdotool mouseup 1; sleep 0.3
xdotool mousemove "$sx" "$sy"; sleep 0.3
xdotool mousedown 1; sleep 0.2
for step in 1 2 3 4 5 6 7 8; do
  xdotool mousemove "$(( sx + (tx - sx) * step / 8 ))" "$(( sy + (ty - sy) * step / 8 ))"; sleep 0.08
done
sleep 0.2; xdotool mouseup 1; sleep 0.4
if [[ "${SCENARIO:-bare_pointer}" == "bare_pointer_keys" ]]; then
  # A key beside the mouse: held long enough to span several ticks, released before the stop.
  xdotool keydown m; sleep 0.3; xdotool keyup m; sleep 0.3
fi
xdotool key Escape

for _ in $(seq 1 300); do kill -0 "$godot_pid" 2> /dev/null || break; sleep 0.2; done
kill -0 "$godot_pid" 2> /dev/null && fail "the workbench did not finish after the recording stopped"
wait "$godot_pid"; code=$?
godot_pid=""
[[ "$code" == 0 ]] || fail "the workbench's operator flow exited $code"
if grep -E '^FAIL' "$work/workbench.log" > /dev/null; then fail "a check of the operator flow failed"; fi
checks="$(sed -n 's/^WORKBENCH_SMOKE \([0-9][0-9]*\) passed, 0 failed.*/\1/p' "$work/workbench.log" | tail -n 1)"
[[ -n "$checks" && "$checks" -gt 0 && -s "$work/out/tape.json" ]] || fail "the operator flow reported no clean check count or kept no take"
tests_run=$((tests_run + checks)); printf 'ok   xdotool clicked and dragged in the window; the workbench recorded, replayed, saved and verified the take: %s checks\n' "$checks"

[[ -z "${KEEP_TAPE:-}" ]] || cp "$work/out/tape.json" "$KEEP_TAPE"
timeout 180 "$GODOT" --headless --fixed-fps 60 --path "$project" --script "$cli" -- verify "$work/out/tape.json" > "$work/verify.log" 2>&1 || fail "verify of the take from the command line"
grep -q 'BARE_POINTER clicks=1 drops=1 item_slot=1' "$work/verify.log" || { grep BARE_POINTER "$work/verify.log" >&2; fail "the fresh replay of the take did not click once and drop the item in the second cell"; }
pass "the take verifies exactly in a fresh process and replays one click and one drop"
if [[ "${SCENARIO:-bare_pointer}" == "bare_pointer_keys" ]]; then
  grep -q '^BARE_KEYS marks=1 events=1$' "$work/verify.log" || { grep BARE_KEYS "$work/verify.log" >&2; fail "the fresh replay of the take did not press the key once"; }
  pass "the key beside the mouse is in the take: the fresh replay presses it once"
fi
if BARE_BUTTON_SHIFT=40 timeout 180 "$GODOT" --headless --fixed-fps 60 --path "$project" --script "$cli" -- verify "$work/out/tape.json" > "$work/moved.log" 2>&1; then fail "verify passed the take on a host whose button moved"; fi
grep -Eq 'diverged at tick [0-9]+ \(ui\.clicks: expected 1, got 0\)' "$work/moved.log" || fail "the moved button's divergence did not name its tick and counter"
pass "negative control: a host whose button moved refuses the take"
if [[ "${SCENARIO:-bare_pointer}" == "bare_pointer_keys" ]]; then
  # Negative control: the same cursor actor without the seam that samples its key channel. A take would record the mouse alone,
  # so F4 must say why it refuses and no recording may start.
  mkdir -p "$work/out-blind"
  BARE_KEYS=blind "$GODOT" --rendering-driver opengl3 --fixed-fps 60 --resolution "${SCREEN%x24}" --position 0,0 --path "$project" --script "$cli" -- \
      workbench --smoke --operator --scenario=bare_pointer_keys --output="$work/out-blind" > "$work/blind.log" 2>&1 &
  godot_pid=$!
  for _ in $(seq 1 100); do grep -q "ok   the scenario opens" "$work/blind.log" 2> /dev/null && break; sleep 0.2; done
  window="$(xdotool search --pid "$godot_pid" 2> /dev/null | tail -n 1)"
  [[ -n "$window" ]] && xdotool windowfocus "$window" 2> /dev/null
  xdotool mousemove 5 5 click 2; sleep 0.5; xdotool key F4
  for _ in $(seq 1 50); do grep -q "which a take cannot capture" "$work/blind.log" 2> /dev/null && break; sleep 0.2; done
  grep -q "which a take cannot capture" "$work/blind.log" || { tail -n 8 "$work/blind.log" >&2; fail "a pointer actor with an unsampled key channel was not refused"; }
  [[ ! -s "$work/out-blind/recording" ]] || fail "a recording started for an actor whose key channel a take cannot capture"
  kill "$godot_pid" 2> /dev/null; godot_pid=""
  pass "negative control: a declared key channel nothing samples is refused before the take, naming the channel"
fi
printf 'XVFB_POINTER_PROOF tests_run=%d failed=0\n' "$tests_run"
