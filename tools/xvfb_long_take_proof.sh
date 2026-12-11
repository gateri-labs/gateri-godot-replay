#!/usr/bin/env bash
# A long take does not leave the window larger. The workbench takes a held walk in a window under Xvfb, stops it, replays it exactly
# and verifies it in a fresh process, then takes a second one; the process's resident memory (VmRSS, which Godot's own counter cannot
# see: the allocator keeps what a whole-tape job expanded and dropped) may grow at most 200 MB from the end of the take through the
# stop, the replay and the verify, and a second take at most 50 MB more. A copy whose write expands the whole take (the way the stop
# worked before windowed writes) must fail the same check; that control runs headless, where it takes seconds.
#   tools/xvfb_long_take_proof.sh            3 minutes of ticks (10800), a few minutes on a software renderer
#   TICKS=36000 tools/xvfb_long_take_proof.sh   the ten minute take
# Needs: Xvfb, Linux (/proc). Environment: GODOT, TICKS, KEEP_WORK=1. Output ends with `XVFB_LONG_TAKE tests_run=<n> failed=0`, exit 0.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT:-$("$ROOT/tools/fetch.sh" godot stable)}"
source "$ROOT/tools/godot_guard.sh"; godot_require_47 "$GODOT"
command -v xvfb-run > /dev/null || { printf 'long take: xvfb-run is not installed\n' >&2; exit 2; }
[[ -x "$GODOT" ]] || { printf 'long take: no engine binary at %s\n' "$GODOT" >&2; exit 2; }
[[ -r /proc/self/status ]] || { printf 'long take: no /proc, so no resident memory to read\n' >&2; exit 2; }
ticks="${TICKS:-10800}"
work="$(mktemp -d "${TMPDIR:-/tmp}/gateri-replay-long-take.XXXXXX")"
[[ -n "${KEEP_WORK:-}" ]] || trap 'rm -rf "$work"' EXIT
tests_run=0
pass() { tests_run=$((tests_run + 1)); printf 'ok   %s\n' "$1"; }
fail() { printf 'FAIL %s\n' "$1" >&2; printf 'XVFB_LONG_TAKE tests_run=%d failed=1\n' "$tests_run"; exit 1; }

make_project() {
  local dir="$1"
  mkdir -p "$dir/addons"
  cp -R "$ROOT/tests/bare_project/." "$dir/"
  cp -R "$ROOT/addons/gateri_replay" "$dir/addons/gateri_replay"
  timeout 300 "$GODOT" --headless --path "$dir" --editor --quit > "$work/import.log" 2>&1 || fail "editor import of $dir"
}

project="$work/project"
make_project "$project"
# A window of its own, a real X server and the engine's OpenGL renderer; fixed-fps runs the take as fast as the frames draw.
timeout 1700 xvfb-run -a -s "-screen 0 1280x720x24" "$GODOT" --display-driver x11 --rendering-driver opengl3 --audio-driver Dummy --fixed-fps 60 \
    --path "$project" --script res://long_take_test.gd -- "$ticks" > "$work/windowed.log" 2>&1
code=$?
grep -E '^(FAIL|LONG_TAKE)' "$work/windowed.log" | cut -c1-240
[[ $code -eq 0 ]] || { tail -n 8 "$work/windowed.log" | cut -c1-200 >&2; fail "the windowed long take (exit $code)"; }
checks="$(sed -n 's/^LONG_TAKE \([0-9][0-9]*\) passed, 0 failed.*/\1/p' "$work/windowed.log" | tail -n 1)"
[[ -n "$checks" && "$checks" -gt 0 ]] || fail "the windowed long take reported no clean assertion count"
rss_line="$(grep '^LONG_TAKE_RSS ' "$work/windowed.log" | tail -n 1)"
[[ "$rss_line" =~ held=([0-9.]+).*verified=([0-9.]+).*second_take=([0-9.]+) ]] || fail "the run printed no resident memory readings (a -1 means /proc was not read)"
held_mb="${BASH_REMATCH[1]}"; verified_mb="${BASH_REMATCH[2]}"
grep -q "^ok   resident memory grows" "$work/windowed.log" || fail "the RSS growth check did not run"
grep -q "^ok   a second take adds" "$work/windowed.log" || fail "the second-take check did not run"
tests_run=$((tests_run + checks)); printf 'ok   windowed %s ticks: %s checks (%s)\n' "$ticks" "$checks" "${rss_line#LONG_TAKE_RSS }"
awk -v h="$held_mb" -v v="$verified_mb" 'BEGIN { exit !(v - h <= 200) }' || fail "resident memory grew over 200 MB: $rss_line"
pass "the take, its stop, replay and verify grew resident memory by at most 200 MB"

# Negative control, in a copy: the write puts the whole take into one dictionary again.
control="$work/control"
make_project "$control"
python3 - "$control/addons/gateri_replay/core/GateriScenarioTape.gd" <<'PY' || fail "the negative control copy could not be edited"
import sys
path = sys.argv[1]
text = open(path).read()
old = "func write_json(file: FileAccess) -> int:\n\tif _compact == null:"
if text.count(old) != 1:
    sys.exit(1)
open(path, "w").write(text.replace(old, "func write_json(file: FileAccess) -> int:\n\tif true:"))
PY
timeout 600 "$GODOT" --headless --fixed-fps 60 --path "$control" --script res://long_take_test.gd -- 10800 > "$work/control.log" 2>&1 && fail "the whole-take write passed the resident memory check"
grep -Eq '^FAIL resident memory grows' "$work/control.log" || { grep -E '^(FAIL|LONG_TAKE)' "$work/control.log" | head -n 4 >&2; fail "the whole-take write failed, but not on resident memory"; }
pass "negative control: a write that expands the whole take fails the resident memory check"
printf 'XVFB_LONG_TAKE tests_run=%d failed=0\n' "$tests_run"
