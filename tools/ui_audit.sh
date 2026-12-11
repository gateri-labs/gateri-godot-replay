#!/usr/bin/env bash
# The workbench UI automation (tests/ui_audit): measured fit at 1280x720, scale 1 and 1.5, with and without stand-in panels the size of
# Pro's; the command registry; and the real flows driven through the buttons and the Library tree (open, record with the countdown,
# Save, Save as, delete, the unsaved-changes guard, timeline segments and tooltips). A run ends with `UI_AUDIT tests_run=<n> failed=0`.
#   tools/ui_audit.sh                     the headless contract (runs inside tools/check.sh)
#   tools/ui_audit.sh --stills <dir>      also a PNG of every state at both scales, under Xvfb, audited the same way (a separate lane:
#                                          about two minutes; on the cloud box use /mnt/project-files/runs/gateri-toolkit/ui/<slice>/)
# Environment: GODOT (the engine binary), KEEP_WORK=1. Exit 0 only when every check held; 2 when a tool is missing.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT:-$("$ROOT/tools/fetch.sh" godot stable)}"
source "$ROOT/tools/godot_guard.sh"; godot_require_47 "$GODOT"
[[ -x "$GODOT" ]] || { printf 'ui audit: no engine binary at %s\n' "$GODOT" >&2; exit 2; }
stills=""
if [[ "${1:-}" == "--stills" ]]; then
  stills="${2:?ui audit: --stills needs a folder}"
  command -v xvfb-run > /dev/null || { printf 'ui audit: xvfb-run is not installed\n' >&2; exit 2; }
  mkdir -p "$stills"; stills="$(cd "$stills" && pwd)"
fi
work="$(mktemp -d "${TMPDIR:-/tmp}/gateri-replay-ui.XXXXXX")"
[[ -n "${KEEP_WORK:-}" ]] || trap 'rm -rf "$work"' EXIT
tests_run=0
fail() { printf 'FAIL %s\n' "$1" >&2; printf 'UI_AUDIT tests_run=%d failed=1\n' "$tests_run"; exit 1; }

make_project() {
  local dir="$1"
  mkdir -p "$dir/addons"
  cp -R "$ROOT/tests/bare_project/." "$dir/"
  cp -R "$ROOT/tests/ui_audit" "$dir/ui_audit"
  cp -R "$ROOT/addons/gateri_replay" "$dir/addons/gateri_replay"
  for pass_number in 1 2; do
    timeout 300 "$GODOT" --headless --path "$dir" --editor --quit > "$work/import.log" 2>&1 || fail "editor import of the audit project"
  done
}

# One run: $1 label, then the engine arguments before `--`, then the runner's own.
run_audit() {
  local label="$1" display="$2"; shift 2
  local log="$work/$label.log"
  if [[ "$display" == "xvfb" ]]; then
    timeout 280 xvfb-run -a -s "-screen 0 1920x1080x24" "$GODOT" --display-driver x11 --rendering-driver opengl3 --fixed-fps 60 --path "$project" \
        --script res://ui_audit/ui_runner.gd -- --scenario=bare_walk "$@" > "$log" 2>&1
  else
    timeout 200 "$GODOT" --headless --fixed-fps 60 --path "$project" --script res://ui_audit/ui_runner.gd -- --scenario=bare_walk "$@" > "$log" 2>&1
  fi
  local code=$?
  checks="$(sed -n 's/^UI_AUDIT \([0-9][0-9]*\) passed, 0 failed.*/\1/p' "$log" | tail -n 1)"
  if [[ $code -ne 0 || -z "$checks" || "$checks" -le 0 ]]; then
    grep -E '^FAIL' "$log" | cut -c1-400 | head -n 12 >&2; tail -n 4 "$log" | cut -c1-200 >&2
    fail "ui audit ($label)"
  fi
  tests_run=$((tests_run + checks)); printf 'ok   ui audit (%s): %s checks\n' "$label" "$checks"
}

project="$work/project"
make_project "$project"
run_audit "headless, bare" headless
run_audit "headless, stand-in Pro panels" headless --panels
# Negative controls: each planted defect must fail the measured audit with its own kind of message.
for kind in overlap clipped outside blank truncate; do
  case "$kind" in overlap) want='overlap: ';; clipped) want='clipped by its parent: ';; outside) want='outside the window: ';; blank) want='blank: ';; truncate) want='truncated without a tooltip: ';; esac
  if timeout 200 "$GODOT" --headless --fixed-fps 60 --path "$project" --script res://ui_audit/ui_runner.gd -- --scenario=bare_walk --plant="$kind" > "$work/plant-$kind.log" 2>&1; then
    fail "a planted $kind defect passed the UI audit"
  fi
  grep -q "^FAIL .*$want.*Planted" "$work/plant-$kind.log" || { grep -E '^FAIL' "$work/plant-$kind.log" | head -n 3 | cut -c1-300 >&2; fail "the planted $kind defect failed, but not on its own message"; }
  tests_run=$((tests_run + 1)); printf 'ok   negative control: a planted %s defect fails the audit\n' "$kind"
done
if [[ -n "$stills" ]]; then
  run_audit "stills, bare" xvfb --stills="$stills/bare"
  run_audit "stills, stand-in Pro panels" xvfb --panels --stills="$stills/panels"
  printf 'stills: %s\n' "$(find "$stills" -name '*.png' | wc -l) PNGs under $stills"
fi
printf 'UI_AUDIT tests_run=%d failed=0\n' "$tests_run"
