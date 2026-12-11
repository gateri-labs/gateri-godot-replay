#!/usr/bin/env bash
# The workbench window fits the screen it opens on. Under a real X server (Xvfb) the smoke opens the workbench at a requested interface
# scale of 2 on screens of 1280x720, 1152x900 and 1920x1080, then walks scales 1, 1.5 and 2 and checks, after the window has settled, that
# the content scale is the largest one whose smallest layout fits the usable screen, that the window is no bigger than the screen, and that
# the panels sit inside the window's real size. A copy of the addon without the fit (the scale is taken as asked) must fail at 1280x720.
#   tools/xvfb_window_fit_proof.sh
# Needs: Xvfb (a missing tool is exit 2). Environment: GODOT, KEEP_WORK=1. Output ends with `XVFB_WINDOW_FIT tests_run=<n> failed=0`, exit 0.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT:-$("$ROOT/tools/fetch.sh" godot stable)}"
source "$ROOT/tools/godot_guard.sh"; godot_require_47 "$GODOT"
command -v xvfb-run > /dev/null || { printf 'window fit: xvfb-run is not installed\n' >&2; exit 2; }
[[ -x "$GODOT" ]] || { printf 'window fit: no engine binary at %s\n' "$GODOT" >&2; exit 2; }
work="$(mktemp -d "${TMPDIR:-/tmp}/gateri-replay-fit.XXXXXX")"
[[ -n "${KEEP_WORK:-}" ]] || trap 'rm -rf "$work"' EXIT
tests_run=0
cli=res://addons/gateri_replay/cli/main.gd
pass() { tests_run=$((tests_run + 1)); printf 'ok   %s\n' "$1"; }
fail() { printf 'FAIL %s\n' "$1" >&2; printf 'XVFB_WINDOW_FIT tests_run=%d failed=1\n' "$tests_run"; exit 1; }

make_project() {
  local dir="$1"
  mkdir -p "$dir/addons"
  cp -R "$ROOT/tests/bare_project/." "$dir/"
  cp -R "$ROOT/addons/gateri_replay" "$dir/addons/gateri_replay"
  sed -i "s#^proof/artifact_root=.*#&\nworkbench/ui_scale=2#" "$dir/project.godot"
  grep -q "^workbench/ui_scale=2" "$dir/project.godot" || fail "the bare project has no gateri_replay section to hold ui_scale"
  for pass_number in 1 2; do
    timeout 300 "$GODOT" --headless --path "$dir" --editor --quit > "$work/import.log" 2>&1 || fail "editor import of $dir"
  done
}
# One smoke on one screen. No window manager runs, so the window takes the size it asks for at once.
run_smoke() {
  local dir="$1" screen="$2" log="$3"
  timeout 170 xvfb-run -a -s "-screen 0 ${screen}x24" "$GODOT" --display-driver x11 --rendering-driver opengl3 --fixed-fps 60 --path "$dir" \
      --script "$cli" -- workbench --smoke --scenario=bare_walk --door-scenario=bare_menu --pointer-scenario=bare_pointer --output="$dir/out" > "$log" 2>&1
}

project="$work/project"
make_project "$project"
for screen in 1280x720 1152x900 1920x1080; do
  run_smoke "$project" "$screen" "$work/fit-$screen.log" || { grep -E '^FAIL' "$work/fit-$screen.log" | head -n 6 >&2; fail "the workbench smoke on a $screen screen"; }
  checks="$(sed -n 's/^WORKBENCH_SMOKE \([0-9][0-9]*\) passed, 0 failed.*/\1/p' "$work/fit-$screen.log" | tail -n 1)"
  [[ -n "$checks" && "$checks" -gt 0 ]] || fail "the smoke on $screen reported no clean check count"
  grep -q "ok   scale 2.0 on a $screen screen: the window (" "$work/fit-$screen.log" || fail "the smoke on $screen did not measure the window at scale 2"
  tests_run=$((tests_run + checks)); printf 'ok   %s screen: %s smoke checks\n' "$screen" "$checks"
done
grep -q "ok   scale 2.0 on a 1280x720 screen: the status line says the scale was lowered" "$work/fit-1280x720.log" || fail "the 1280x720 run never said the scale was lowered"
pass "a 1280x720 screen lowers scale 2 to 1.2 and says so"

# Negative control, in a copy: take the scale as asked, the way the workbench did before.
control="$work/control"
make_project "$control"
python3 - "$control/addons/gateri_replay/workbench/GateriWorkbench.gd" <<'PY' || fail "the negative control copy could not be edited"
import re, sys
path = sys.argv[1]
text = open(path).read()
new, count = re.subn(r"(static func fit_ui_scale\(requested: float, usable: Vector2i\) -> float:\n)", r"\1\treturn requested\n", text, count=1)
if count != 1:
    sys.exit(1)
open(path, "w").write(new)
PY
if run_smoke "$control" 1280x720 "$work/control.log"; then fail "the old path (no fit) passed on a 1280x720 screen at scale 2"; fi
grep -Eq "^FAIL .*(sits inside the window|no bigger than the screen)" "$work/control.log" || { tail -n 6 "$work/control.log" | cut -c1-200 >&2; fail "the old path failed, but not on the window fit"; }
pass "negative control: without the fit, scale 2 on a 1280x720 screen fails the window check"
printf 'XVFB_WINDOW_FIT tests_run=%d failed=0\n' "$tests_run"
