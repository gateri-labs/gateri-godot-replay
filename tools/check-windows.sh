#!/usr/bin/env bash
# The headless lanes of tools/check.sh through a Windows Godot binary, for the by-hand Windows proof per release.
# Run it from a WSL (or Linux) checkout; the binary is the Windows build, passed by path:
#   tools/check-windows.sh --godot /path/to/Godot_v4.7.2-stable_win64_console.exe [--log <file>]
# Options:
#   --godot <exe>         the engine under test (required). A .exe gets Windows paths through wslpath -w.
#   --linux-godot <bin>   a Linux engine that records the cross-OS tape (default: tools/fetch.sh godot stable).
#   --linux-tape <json>   a Linux-recorded tape to use instead of recording one.
#   --log <file>          also write the output there (under the checkout; default tmp/check-windows.log).
# Environment: GDUNIT_DIR (a GdUnit4 folder; default tools/fetch.sh gdunit. When none can be had the GdUnit4 bridge is
# left out of the project copy and the output says so; a release run must have it), KEEP_WORK=1.
# Everything is written under <checkout>/tmp/. The engine itself keeps its user data where Godot does; nothing here
# writes to the Windows disk. Output ends with `CHECK_WINDOWS tests_run=<n> failed=0 ...` and exit 0 when every lane held.
# The cross-OS cell is one line: `CROSS_OS linux-tape-on-<platform> FOREIGN_DOMAIN refused ...`.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="" LINUX_GODOT="" LINUX_TAPE="" LOG="$ROOT/tmp/check-windows.log"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --godot) GODOT="${2:-}"; shift 2 ;;
    --linux-godot) LINUX_GODOT="${2:-}"; shift 2 ;;
    --linux-tape) LINUX_TAPE="${2:-}"; shift 2 ;;
    --log) LOG="${2:-}"; shift 2 ;;
    *) printf 'check-windows: unknown argument %s\n' "$1" >&2; exit 2 ;;
  esac
done
[[ -n "$GODOT" && -x "$GODOT" ]] || { printf 'check-windows: --godot <engine binary> is required and must be executable (got "%s")\n' "$GODOT" >&2; exit 2; }
mkdir -p "$ROOT/tmp" "$(dirname "$LOG")"
exec > >(tee "$LOG") 2>&1

# Paths handed to a Windows engine must be Windows paths; a Linux engine gets them unchanged.
if [[ "$GODOT" == *.exe ]]; then
  command -v wslpath > /dev/null || { printf 'check-windows: a .exe engine needs wslpath (run from WSL)\n' >&2; exit 2; }
  W() { wslpath -w "$1"; }
else
  W() { printf '%s\n' "$1"; }
fi

GDUNIT_DIR="${GDUNIT_DIR:-$("$ROOT/tools/fetch.sh" gdunit 2> /dev/null || true)}"
have_gdunit=1
[[ -f "$GDUNIT_DIR/plugin.cfg" ]] || have_gdunit=0

work="$(mktemp -d "$ROOT/tmp/check-windows.XXXXXX")"
[[ -n "${KEEP_WORK:-}" ]] || trap 'rm -rf "$work"' EXIT
tests_run=0
cli=res://addons/gateri_replay/cli/main.gd
error_pattern='(^|[^A-Za-z])(SCRIPT ERROR|PARSE ERROR|Parse Error|ERROR:|FATAL:|[Cc]rash|segmentation fault)|ObjectDB instances (were )?leaked|[Rr]esources still in use|RID allocations.*leaked'

pass() { tests_run=$((tests_run + 1)); printf 'ok   %s\n' "$1"; }
fail() { printf 'FAIL %s\n' "$1" >&2; printf 'CHECK_WINDOWS tests_run=%d failed=1\n' "$tests_run"; exit 1; }
clean() { ! grep -Eq "$error_pattern" "$1"; }
tail_of() { tail -n "${2:-12}" "$1" | tr -d '\r' | cut -c1-200 >&2; }
# Windows consoles end lines in CR; strip it so the patterns below match on either OS.
engine() { timeout 180 "$GODOT" --headless --fixed-fps 60 --path "$(W "$project")" "$@" 2>&1 | tr -d '\r'; return "${PIPESTATUS[0]}"; }
run_engine() { local out="$1"; shift; engine "$@" > "$out"; }

version="$("$GODOT" --version | tr -d '\r')"
printf 'engine: %s (%s)\n' "$version" "$GODOT"
cd "$ROOT"

# 1. Runner contract, in a project that holds the addon and nothing else.
runner="$work/runner"
mkdir -p "$runner/addons"
cp -R tests/runner_contract/. "$runner/"
cp -R addons/gateri_replay "$runner/addons/gateri_replay"
timeout 300 "$GODOT" --headless --path "$(W "$runner")" --import 2>&1 | tr -d '\r' > "$work/runner-import.log"
clean "$work/runner-import.log" || { grep -E "$error_pattern" "$work/runner-import.log" | head -n 6 >&2; fail "runner project import printed an error"; }
pass "runner project imports clean"
timeout 180 "$GODOT" --headless --fixed-fps 60 --path "$(W "$runner")" --script res://runner_contract_test.gd 2>&1 | tr -d '\r' > "$work/runner.log"
clean "$work/runner.log" || { grep -E "$error_pattern" "$work/runner.log" | head -n 6 >&2; fail "runner contract printed an error or a leak"; }
assertions="$(sed -n 's/^DETERMINISTIC_SCENARIO_RUNNER \([0-9][0-9]*\) passed, 0 failed.*/\1/p' "$work/runner.log" | tail -n 1)"
[[ -n "$assertions" && "$assertions" -gt 0 ]] || { tail_of "$work/runner.log" 20; fail "runner contract reported no clean assertion count"; }
tests_run=$((tests_run + assertions)); printf 'ok   runner contract: %s assertions\n' "$assertions"

# 2. The bare project, imported twice.
project="$work/project"
mkdir -p "$project"
cp -R tests/bare_project/. "$project/"
cp -R addons "$project/addons"
if [[ $have_gdunit -eq 1 ]]; then
  cp -R "$GDUNIT_DIR" "$project/addons/gdUnit4"
else
  rm -rf "$project/addons/gateri_replay_gdunit"
  printf 'WARN no GdUnit4 addon: the bridge is left out of this run (not a release run)\n'
fi
for pass_number in 1 2; do
  timeout 300 "$GODOT" --headless --path "$(W "$project")" --editor --quit 2>&1 | tr -d '\r' > "$work/import-$pass_number.log"
  clean "$work/import-$pass_number.log" || { grep -E "$error_pattern" "$work/import-$pass_number.log" | head -n 6 >&2; fail "editor import $pass_number printed an error"; }
  pass "editor import $pass_number clean"
done

# 3. Record twice in fresh processes, replay exactly, chained == fresh, judge, verify.
for run in a b; do
  run_engine "$work/run-$run.log" --script "$cli" -- run --scenario=bare_walk --verify-exact --output="$(W "$work/run-$run")" || { tail_of "$work/run-$run.log"; fail "run $run"; }
  clean "$work/run-$run.log" || fail "run $run printed an error"
  [[ -s "$work/run-$run/tape.json" && -s "$work/run-$run/result.json" ]] || fail "run $run wrote no tape or result"
  pass "run $run: recorded, and replayed exactly in the recording process"
done
fields() { python3 - "$1" <<'PY'
import json, sys
result = json.load(open(sys.argv[1]))
replay = result["exact_replay_result"]
ok = result.get("exact_replay_verified") is True and result.get("telemetry_sample_count", 0) > 0
print(("ok" if ok else "bad"), replay["ticks"], replay["final_state_hash"])
PY
}
read -r state ticks_a hash_a < <(fields "$work/run-a/result.json"); [[ "$state" == ok ]] || fail "run a does not report a verified exact replay"
read -r state ticks_b hash_b < <(fields "$work/run-b/result.json"); [[ "$state" == ok ]] || fail "run b does not report a verified exact replay"
[[ "$ticks_a" == "$ticks_b" && "$hash_a" == "$hash_b" ]] || fail "two fresh recordings ended on different states ($hash_a, $hash_b)"
pass "two fresh recordings end on the same state"
run_engine "$work/fresh.log" --script "$cli" -- replay "$(W "$work/run-a/tape.json")" --expect-ticks="$ticks_a" --expect-hash="$hash_a" || { tail_of "$work/fresh.log"; fail "chained != fresh: the fresh-process replay did not end on the chained replay's state"; }
clean "$work/fresh.log" || fail "the fresh-process replay printed an error"
pass "chained == fresh: the fresh-process replay ends on the chained replay's state"
if run_engine "$work/fresh-wrong.log" --script "$cli" -- replay "$(W "$work/run-a/tape.json")" --expect-hash=0000; then fail "a fresh replay accepted a wrong expected state"; fi
grep -q 'final state hash does not match' "$work/fresh-wrong.log" || fail "a wrong expected state was refused without naming the hash"
pass "negative control: a wrong expected state hash is refused"
run_engine "$work/judge.log" --script "$cli" -- judge "$(W "$work/run-a")" "$(W "$work/run-b")" || { tail_of "$work/judge.log"; fail "judge found two identical runs different"; }
pass "judge: two fresh recordings are the same"
run_engine "$work/verify-tape.log" --script "$cli" -- verify "$(W "$work/run-a/tape.json")" || { tail_of "$work/verify-tape.log"; fail "verify of a recorded tape"; }
clean "$work/verify-tape.log" || fail "verify of a recorded tape printed an error"
pass "verify: a recorded tape"
run_engine "$work/verify-record.log" --script "$cli" -- verify --scenario=bare_walk --output="$(W "$work/run-v")" || { tail_of "$work/verify-record.log"; fail "verify, record then replay"; }
clean "$work/verify-record.log" || fail "verify, record then replay printed an error"
pass "verify: record, then replay in a second process"

# 4. Negative controls: the gravity-class mutant (a host 0.1 percent faster) and the envelope versions.
sed -i 's/const SPEED := 2.0$/const SPEED := 2.002/' "$project/host/BareAdapter.gd"
grep -q 'SPEED := 2.002' "$project/host/BareAdapter.gd" || fail "the mutant was not planted"
if run_engine "$work/verify-mutant.log" --script "$cli" -- verify "$(W "$work/run-a/tape.json")"; then fail "verify passed a tape replayed on a mutated host"; fi
grep -Eq 'diverged at tick [0-9]+ \(walker\.x: expected' "$work/verify-mutant.log" || { tail_of "$work/verify-mutant.log" 8; fail "the mutated host's divergence did not name its tick and field"; }
pass "negative control: the mutated host is refused, naming $(grep -Eo 'tick [0-9]+ \(walker\.x' "$work/verify-mutant.log" | head -n 1)"
sed -i 's/const SPEED := 2.002$/const SPEED := 2.0/' "$project/host/BareAdapter.gd"
for envelope in 2 4; do
  python3 - "$work/run-a/tape.json" "$work/envelope-$envelope.json" "$envelope" <<'PY'
import json, sys
tape = json.load(open(sys.argv[1]))
tape["envelope_version"] = int(sys.argv[3])
json.dump(tape, open(sys.argv[2], "w"))
PY
  code=0; run_engine "$work/envelope-$envelope.log" --script "$cli" -- verify "$(W "$work/envelope-$envelope.json")" || code=$?
  [[ $code -eq 2 ]] || fail "a tape with envelope $envelope was not refused (exit $code)"
  grep -q 'SCENARIO_VERIFY refused' "$work/envelope-$envelope.log" || fail "the refusal of envelope $envelope did not say so"
  pass "negative control: a tape with envelope $envelope is refused (exit 2)"
done

# 5. The cross-OS cell. A tape recorded by the Linux engine must be refused by name here, before any tick is judged.
cross="skipped"
if [[ "$GODOT" == *.exe ]]; then
  if [[ -z "$LINUX_TAPE" ]]; then
    LINUX_GODOT="${LINUX_GODOT:-$("$ROOT/tools/fetch.sh" godot stable 2> /dev/null || true)}"
    [[ -x "$LINUX_GODOT" ]] || fail "cross-OS cell: no Linux engine to record the tape (pass --linux-godot or --linux-tape)"
    ltape="$work/linux-tape"
    lproject="$work/linux-project"
    mkdir -p "$lproject"; cp -R tests/bare_project/. "$lproject/"; cp -R addons "$lproject/addons"
    [[ $have_gdunit -eq 1 ]] && cp -R "$GDUNIT_DIR" "$lproject/addons/gdUnit4" || rm -rf "$lproject/addons/gateri_replay_gdunit"
    timeout 300 "$LINUX_GODOT" --headless --path "$lproject" --editor --quit > "$work/linux-import.log" 2>&1 || fail "cross-OS cell: the Linux engine's import failed"
    timeout 180 "$LINUX_GODOT" --headless --fixed-fps 60 --path "$lproject" --script "$cli" -- run --scenario=bare_walk --output="$ltape" > "$work/linux-run.log" 2>&1 || { tail_of "$work/linux-run.log"; fail "cross-OS cell: the Linux recording failed"; }
    LINUX_TAPE="$ltape/tape.json"
  fi
  [[ -s "$LINUX_TAPE" ]] || fail "cross-OS cell: no Linux tape at $LINUX_TAPE"
  cp "$LINUX_TAPE" "$work/linux-tape.json"
  code=0; run_engine "$work/cross.log" --script "$cli" -- replay "$(W "$work/linux-tape.json")" || code=$?
  [[ $code -ne 0 ]] || fail "cross-OS cell: a Linux tape replayed on Windows without refusal"
  grep -q 'FOREIGN_DOMAIN' "$work/cross.log" || { tail_of "$work/cross.log" 8; fail "cross-OS cell: the Linux tape was not refused as FOREIGN_DOMAIN"; }
  tests_run=$((tests_run + 1)); cross="refused"
  printf 'CROSS_OS linux-tape-on-windows FOREIGN_DOMAIN %s exit=%d engine=%s\n' "$cross" "$code" "$version"
else
  printf 'CROSS_OS skipped (the engine is not a .exe: a dry run, not a Windows proof)\n'
fi

[[ $tests_run -gt 0 ]] || { printf 'CHECK_WINDOWS tests_run=0: nothing ran\n' >&2; exit 1; }
printf 'CHECK_WINDOWS tests_run=%d failed=0 cross_os=%s gdunit=%s engine=%s\n' "$tests_run" "$cross" "$have_gdunit" "$version"
