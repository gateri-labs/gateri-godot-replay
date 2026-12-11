#!/usr/bin/env bash
# The replay-to-video lane: a recorded tape rendered to a movie on a software renderer under a virtual display, then proved
# against the headless replay of the same tape:
#   - `replay <tape> --video=out.avi` exits 0; the movie's frame count is the index's marked frames plus its ticks;
#   - every ticked frame shows the world, the last one included;
#   - each tick's frame, decoded from the movie's pixels (the stamp's tick strip), is the frame the index names;
#   - every hash the index holds is the headless replay's, tick for tick, and the judge calls the two streams the same;
#   - a movie rate that is not the tape's tick rate is refused (exit 2) by the verb and by the child engine;
#   - a planted mutant (a host that steps once too far at one tick) exits 1 as the headless replay does, and the index marks
#     the tick the headless replay names first.
#   tools/check_video.sh
# Needs xvfb-run, ffmpeg and a Vulkan software driver (mesa lavapipe). Environment as tools/check.sh. Exit 0 green; 2 a tool is missing.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT:-$("$ROOT/tools/fetch.sh" godot stable)}"
source "$ROOT/tools/godot_guard.sh"; godot_require_47 "$GODOT"
GDUNIT_DIR="${GDUNIT_DIR:-$("$ROOT/tools/fetch.sh" gdunit)}"
for tool in xvfb-run ffmpeg ffprobe; do command -v "$tool" > /dev/null || { printf 'check_video: %s is missing\n' "$tool" >&2; exit 2; }; done
[[ -x "$GODOT" ]] || { printf 'check_video: no engine binary at %s\n' "$GODOT" >&2; exit 2; }

work="$(mktemp -d "${TMPDIR:-/tmp}/gateri-replay-video.XXXXXX")"
[[ -n "${KEEP_WORK:-}" ]] || trap 'rm -rf "$work"' EXIT
project="$work/project"
mkdir -p "$project"
cp -R "$ROOT/tests/bare_project/." "$project/"
cp -R "$ROOT/addons" "$project/addons"
cp -R "$GDUNIT_DIR" "$project/addons/gdUnit4"
tests_run=0
error_pattern='(^|[^A-Za-z])(SCRIPT ERROR|PARSE ERROR|Parse Error|ERROR:|FATAL:|[Cc]rash|segmentation fault)'
pass() { tests_run=$((tests_run + 1)); printf 'ok   %s\n' "$1"; }
fail() { printf 'FAIL %s\n' "$1" >&2; printf 'CHECK_VIDEO tests_run=%d failed=1\n' "$tests_run"; exit 1; }
clean() { ! grep -Eq "$error_pattern" "$1"; }
cli=res://addons/gateri_replay/cli/main.gd
godot() { timeout 120 "$GODOT" --headless --fixed-fps 60 --path "$project" "$@"; }
# The verb runs headless itself; its child engine needs a display and a renderer, so the verb runs under xvfb.
video_verb() { timeout 300 xvfb-run -a -s "-screen 0 1280x720x24" "$GODOT" --headless --fixed-fps 60 --path "$project" --script "$cli" -- replay "$@" \
  --engine-arg=--display-driver --engine-arg=x11 --engine-arg=--audio-driver --engine-arg=Dummy; }

timeout 300 "$GODOT" --headless --path "$project" --editor --quit > "$work/import.log" 2>&1 || { tail -n 12 "$work/import.log" >&2; fail "editor import"; }
clean "$work/import.log" || fail "editor import printed an error"
pass "editor import clean"

# A tape with a checkpoint on every tick, so a replay is judged on every tick and the first divergent tick is exact.
GATERI_REPLAY_CHECKPOINT_INTERVAL=1 godot --script "$cli" -- run --scenario=bare_walk --verify-exact --output="$work/run" > "$work/run.log" 2>&1 || { tail -n 12 "$work/run.log" >&2; fail "recording"; }
tape="$work/run/tape.json"
godot --script "$cli" -- replay --replay-tape="$tape" --scenario=bare_walk --telemetry="$work/headless.json.zst" > "$work/headless.log" 2>&1 || { tail -n 12 "$work/headless.log" >&2; fail "headless replay"; }
pass "recorded, and replayed headless"

mkdir -p "$work/video"
video_verb "$tape" --video="$work/video/out.avi" > "$work/video.log" 2>&1 || { tail -n 25 "$work/video.log" | cut -c1-220 >&2; fail "replay --video exited non-zero"; }
clean "$work/video.log" || { grep -Ei 'ERROR|crash' "$work/video.log" | head -n 8 | cut -c1-200 >&2; fail "the video replay printed an error"; }
grep -q '^SCENARIO_VIDEO completed' "$work/video.log" || fail "no completed verdict line from the verb"
pass "replay --video completed"

# A relative tape and movie path means the project folder to the parent and to the child, whatever directory the shell is in.
mkdir -p "$project/rel" "$work/elsewhere"
cp "$tape" "$project/rel/tape.json"
( cd "$work/elsewhere" && video_verb rel/tape.json --video=rel/out.avi > "$work/video-relative.log" 2>&1 ) || { tail -n 12 "$work/video-relative.log" | cut -c1-220 >&2; fail "replay --video with relative paths, run from another directory"; }
grep -q '^SCENARIO_VIDEO completed' "$work/video-relative.log" || { tail -n 6 "$work/video-relative.log" | cut -c1-220 >&2; fail "the relative-path video did not complete"; }
[[ -s "$project/rel/out.avi" ]] || fail "the relative-path movie is not in the project folder"
pass "replay --video: relative paths resolve from the project folder, from any directory"

python3 "$ROOT/tools/decode_video.py" "$work/video/out.avi" "$work/video/out.index.json" --world-color=242,191,51 || fail "the movie does not match its index"
pass "movie, index and pixels agree"
godot --script res://host/IndexColumnCheck.gd -- "$work/video/out.index.json" "$work/headless.json.zst" > "$work/column.log" 2>&1 || { tail -n 5 "$work/column.log" >&2; fail "the index disagrees with the headless replay's column"; }
godot --script "$cli" -- judge "$work/headless.json.zst" "$work/video/out.telemetry.json.zst" > "$work/judge.log" 2>&1 || { tail -n 8 "$work/judge.log" >&2; fail "the judge finds the rendered stream different from the headless one"; }
pass "the index hashes equal the headless replay's column, and the judge calls the streams the same"

video_verb "$tape" --video="$work/video/off.avi" --movie-fps=30 > "$work/refuse-verb.log" 2>&1; verb_code=$?
video_verb "$tape" --video="$work/video/off2.avi" --engine-arg=--fixed-fps --engine-arg=30 > "$work/refuse-engine-arg.log" 2>&1; engine_arg_code=$?
timeout 120 xvfb-run -a -s "-screen 0 1280x720x24" "$GODOT" --display-driver x11 --audio-driver Dummy --fixed-fps 30 --write-movie "$work/video/off3.avi" --path "$project" \
  --script "$cli" -- replay --replay-tape="$tape" --scenario=bare_walk --telemetry="$work/off3.json.zst" --frame-index="$work/off3.index.json" > "$work/refuse-child.log" 2>&1; child_code=$?
[[ $verb_code -eq 2 ]] || fail "a movie rate off the tape's was not refused by the verb (exit $verb_code)"
[[ $engine_arg_code -eq 2 ]] || fail "a second --fixed-fps through --engine-arg was not refused (exit $engine_arg_code)"
[[ $child_code -eq 2 ]] || { tail -n 5 "$work/refuse-child.log" >&2; fail "a movie rate off the tape's was not refused by the child (exit $child_code)"; }
[[ ! -e "$work/video/off.avi" ]] || fail "the refused verb still wrote a movie"
pass "negative control: a movie rate off the tape's is refused three ways"

# A set display is not consent to open a window: with a host display set and no engine arguments, the child must render on its
# own virtual display and never connect to the host's, and `--visible` is the only way onto it.
host_x="$work/host-x"; : > "$host_x"
Xvfb -displayfd 3 -screen 0 640x480x24 3> "$host_x" > /dev/null 2>&1 & host_pid=$!
for _ in $(seq 50); do [[ -s "$host_x" ]] && break; sleep 0.1; done
[[ -s "$host_x" ]] || fail "the host test display did not start"
host_display=":$(tr -d '[:space:]' < "$host_x")"
# Counts connected X clients on the host display: the server side of a connected unix socket carries the display's socket path (state 03, no listen flag).
host_clients() { awk -v p="/tmp/.X11-unix/X${host_display#:}" '$NF ~ p && $6 == "03" && $4 == "00000000" { n++ } END { print n + 0 }' /proc/net/unix; }
peak_clients() { local peak=0 n; while kill -0 "$1" 2> /dev/null; do n="$(host_clients)"; (( n > peak )) && peak=$n; sleep 0.05; done; echo "$peak" > "$2"; }
hosted_verb() { DISPLAY="$host_display" WAYLAND_DISPLAY=wayland-host timeout 300 "$GODOT" --headless --fixed-fps 60 --path "$project" --script "$cli" -- replay "$tape" "$@" ; }
hosted_verb --video="$work/video/hidden.avi" > "$work/hidden.log" 2>&1 & verb_pid=$!
peak_clients "$verb_pid" "$work/hidden.peak" ; wait "$verb_pid"; hidden_code=$?
[[ $hidden_code -eq 0 ]] || { tail -n 8 "$work/hidden.log" | cut -c1-220 >&2; kill "$host_pid"; fail "replay --video with a host display set did not complete (exit $hidden_code)"; }
[[ "$(cat "$work/hidden.peak")" -eq 0 ]] || { kill "$host_pid"; fail "the child opened a client on the host display"; }
hosted_verb --video="$work/video/shown.avi" --visible > "$work/shown.log" 2>&1 & verb_pid=$!
peak_clients "$verb_pid" "$work/shown.peak" ; wait "$verb_pid"; shown_code=$?
kill "$host_pid" 2> /dev/null
[[ $shown_code -eq 0 ]] || { tail -n 8 "$work/shown.log" | cut -c1-220 >&2; fail "replay --video --visible did not complete (exit $shown_code)"; }
[[ "$(cat "$work/shown.peak")" -gt 0 ]] || fail "--visible did not open the child on the host display"
pass "a set display is not consent: the child renders hidden by default and opens on the host display only with --visible"

BARE_MUTANT_CALL=30 godot --script "$cli" -- replay --replay-tape="$tape" --scenario=bare_walk > "$work/mutant-headless.log" 2>&1; headless_code=$?
BARE_MUTANT_CALL=30 video_verb "$tape" --video="$work/video/mutant.avi" > "$work/mutant-video.log" 2>&1; video_code=$?
[[ $headless_code -eq 1 ]] || fail "the mutant did not diverge headless (exit $headless_code)"
[[ $video_code -eq $headless_code ]] || { tail -n 12 "$work/mutant-video.log" | cut -c1-220 >&2; fail "the mutant's video exit code ($video_code) is not the judge's ($headless_code)"; }
first="$(sed -n 's/.*diverged at tick \([0-9]*\) .*/\1/p' "$work/mutant-headless.log" | head -n 1)"
[[ -n "$first" ]] || fail "the headless replay named no divergent tick"
python3 "$ROOT/tools/decode_video.py" "$work/video/mutant.avi" "$work/video/mutant.index.json" --first-divergent-tick="$first" || fail "the mutant's index does not mark tick $first"
pass "negative control: the mutant is marked at tick $first, as the headless replay names it"
printf 'CHECK_VIDEO tests_run=%d failed=0\n' "$tests_run"
