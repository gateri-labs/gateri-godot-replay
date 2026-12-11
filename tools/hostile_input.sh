#!/usr/bin/env bash
# Hostile input: what the command line does with a tape, a scenario, a path, a disk, a second editor and a host that are not what
# they should be. Sourced by tools/check.sh, which owns `work`, `project`, `GODOT`, `cli`, `engine`, `pass`, `fail`, `clean` and
# `error_pattern`; run on its own it does nothing. The rule for every case: a clear one-line refusal and a non-zero exit, never an
# engine error, a crash, a hang (each engine call has a timeout), a silent pass or a file left half written.
# shellcheck shell=bash

hostile="$work/hostile"
mkdir -p "$hostile"
good_tape="$work/run-a/tape.json"

# 1. The good tape's variants (tools/hostile_tapes.py): each is verified in its own engine, four at a time.
python3 tools/hostile_tapes.py "$good_tape" "$hostile/tapes" > "$hostile/generate.log" || { cat "$hostile/generate.log" >&2; fail "hostile tapes were not generated"; }
verify_variant() { # name expect: writes <name>.verdict (one line: ok, or why not)
  local name="$1" expect="$2" code=0 log="$hostile/tapes/$1.log" started=$SECONDS
  ( cd "$work" && timeout 120 "$GODOT" --headless --fixed-fps 60 --path "$project" --script "$cli" -- verify "$hostile/tapes/$name.json" ) > "$log" 2>&1 || code=$?
  local verdict=ok
  if [[ $code -eq 124 ]]; then verdict="timed out (a hang)"
  elif [[ $code -ge 128 ]]; then verdict="the engine died (exit $code)"
  elif grep -Eq "$error_pattern" "$log"; then verdict="printed an engine error: $(grep -Em1 "$error_pattern" "$log" | cut -c1-140)"
  elif [[ "$expect" == refuse && $code -ne 2 ]]; then verdict="exit $code, not the refusal's 2"
  elif [[ "$expect" == refuse ]] && ! grep -q '^SCENARIO_VERIFY refused: ' "$log"; then verdict="no 'SCENARIO_VERIFY refused' line"
  elif [[ "$expect" == accept && $code -ne 0 ]]; then verdict="exit $code, not the 0 a tolerated variant earns"
  fi
  printf '%s\n' "$verdict" > "$hostile/tapes/$name.verdict"
}
running=0
while IFS=$'\t' read -r name expect; do
  verify_variant "$name" "$expect" &
  running=$((running + 1))
  if [[ $running -ge 4 ]]; then wait -n; running=$((running - 1)); fi
done < "$hostile/tapes/manifest.tsv"
wait
variants=0; broken=0
while IFS=$'\t' read -r name expect; do
  variants=$((variants + 1))
  verdict="$(cat "$hostile/tapes/$name.verdict" 2>/dev/null || echo 'no verdict')"
  if [[ "$verdict" != ok ]]; then printf 'FAIL hostile tape %s (%s): %s\n' "$name" "$expect" "$verdict" >&2; broken=$((broken + 1)); fi
done < "$hostile/tapes/manifest.tsv"
[[ $broken -eq 0 ]] || fail "$broken of $variants hostile tapes were not refused (or tolerated) the way the format says"
tests_run=$((tests_run + variants)); printf 'ok   hostile tapes: %d variants, each refused with exit 2 and one line, or tolerated as documented\n' "$variants"

# 2. A tape past the size the toolkit loads is refused before it is read (a 190 MB tape needed 7 GB of memory to refuse), and a
# 100 MB tape that is valid JSON but is not the recorded one is refused by its hash.
truncate -s 130M "$hostile/over-limit.json"
code=0; engine --script "$cli" -- verify "$hostile/over-limit.json" > "$hostile/over-limit.log" 2>&1 || code=$?
[[ $code -eq 2 ]] && grep -q 'over the 128 MB' "$hostile/over-limit.log" || { tail_of "$hostile/over-limit.log"; fail "a 130 MB tape was not refused by its size (exit $code)"; }
pass "a tape over the size limit is refused before it is read"
python3 - "$good_tape" "$hostile/big.json" <<'PY'
import json, sys
tape = json.load(open(sys.argv[1]))
tape["provenance"]["pad"] = "x" * 100_000_000
json.dump(tape, open(sys.argv[2], "w"))
PY
code=0; engine --script "$cli" -- verify "$hostile/big.json" > "$hostile/big.log" 2>&1 || code=$?
[[ $code -eq 2 ]] && grep -q '^SCENARIO_VERIFY refused: ' "$hostile/big.log" && clean "$hostile/big.log" || { tail_of "$hostile/big.log"; fail "a 100 MB tape was not refused cleanly (exit $code)"; }
rm -f "$hostile/big.json" "$hostile/over-limit.json"
pass "a 100 MB tape is refused by its hash, in one line"

# 3. Scenario documents: the same damage, through `run --scenario=<path>`.
mkdir -p "$project/scenarios/hostile"
python3 - "$project/scenarios/builtin/bare_walk.scenario.json" "$project/scenarios/hostile" <<'PY'
import json, sys
from pathlib import Path
raw = Path(sys.argv[1]).read_text()
out = Path(sys.argv[2])
base = json.loads(raw)
def write(name, text, uuid_tail):
    (out / f"{name}.scenario.json").write_text(text)
write("empty", "", "00")
write("half", raw[: len(raw) // 2], "01")
write("array", "[]", "02")
write("nan", raw.replace('"gameplay_scale": 1.0', '"gameplay_scale": NaN'), "03")
for index, (name, change) in enumerate({
    "actors_text": lambda d: d.__setitem__("actors", "x"),
    "tracks_garbage": lambda d: d.__setitem__("tracks", [1, None, "x", {"blocks": 5}]),
    "seed_text": lambda d: d.__setitem__("seed", "x"),
    "limits_negative": lambda d: d.__setitem__("limits", {"max_duration_s": -5, "pre_roll_s": 1e9, "post_roll_s": -1}),
    "clock_zero": lambda d: d.__setitem__("clock", {"base_physics_ticks": 0, "gameplay_scale": 0}),
    "duration_huge": lambda d: d.__setitem__("limits", {"max_duration_s": 1e12, "pre_roll_s": 0.1, "post_roll_s": 0.1}),
    "block_duration_negative": lambda d: d["tracks"][0]["blocks"][0].__setitem__("duration_s", -1),
    "block_kind_unknown": lambda d: d["tracks"][0]["blocks"][0].__setitem__("kind", "teleport"),
    "block_channel_unknown": lambda d: d["tracks"][0]["blocks"][1].__setitem__("channel", "no_such_channel"),
    "schema_future": lambda d: d.__setitem__("schema_version", 99),
}.items()):
    document = json.loads(raw)
    document["uuid"] = "5d1f6a52-3c1b-4a8e-9b6e-0f7a2c4d8e%02d" % (10 + index)
    document["name"] = name
    change(document)
    write(name, json.dumps(document), "")
PY
scenario_broken=0
for file in "$project"/scenarios/hostile/*.scenario.json; do
  name="$(basename "$file" .scenario.json)"; code=0
  engine --script "$cli" -- run --scenario="res://scenarios/hostile/$name.scenario.json" --output="$hostile/scenario-$name" > "$hostile/scenario-$name.log" 2>&1 || code=$?
  if [[ $code -eq 0 || $code -ge 124 ]] || grep -Eq "$error_pattern" "$hostile/scenario-$name.log" || ! grep -q '^SCENARIO_RUN failed' "$hostile/scenario-$name.log"; then
    printf 'FAIL hostile scenario %s: exit %s\n' "$name" "$code" >&2; tail_of "$hostile/scenario-$name.log" 4; scenario_broken=$((scenario_broken + 1))
  fi
  tests_run=$((tests_run + 1))
done
[[ $scenario_broken -eq 0 ]] || fail "$scenario_broken hostile scenario documents were run or crashed the command line"
rm -rf "$project/scenarios/hostile"
printf 'ok   hostile scenario documents: each refused with exit 1 and a SCENARIO_RUN failed line\n'

# 4. Paths: spaces and non-ASCII letters in the output folder, the tape and the judged runs.
odd="$hostile/dir with space/ünï cödé 日本/out"
engine --script "$cli" -- run --scenario=bare_walk --verify-exact --output="$odd" > "$hostile/odd-run.log" 2>&1 || { tail_of "$hostile/odd-run.log"; fail "run into a path with spaces and non-ASCII letters"; }
clean "$hostile/odd-run.log" || fail "the odd path run printed an error"
engine --script "$cli" -- verify "$odd/tape.json" > "$hostile/odd-verify.log" 2>&1 || { tail_of "$hostile/odd-verify.log"; fail "verify of a tape under a path with spaces and non-ASCII letters"; }
engine --script "$cli" -- judge "$odd" "$odd" > "$hostile/odd-judge.log" 2>&1 || { tail_of "$hostile/odd-judge.log"; fail "judge of a run under a path with spaces and non-ASCII letters"; }
pass "paths with spaces and non-ASCII letters: run, verify and judge"

# 5. Output folders: empty (once the root of the file system), under a file, missing (made), read-only (when not root).
code=0; engine --script "$cli" -- run --scenario=bare_walk --output= > "$hostile/out-empty.log" 2>&1 || code=$?
[[ $code -eq 2 ]] && grep -q 'needs a value' "$hostile/out-empty.log" || { tail_of "$hostile/out-empty.log"; fail "--output= with no value exited $code, not the refusal's 2"; }
pass "--output= with no value is refused (it once wrote to the root of the file system)"
code=0; engine --script "$cli" -- run --scenario=bare_walk --expect-ticks=many > "$hostile/num.log" 2>&1 || code=$?
[[ $code -eq 2 ]] && grep -q 'is not a number' "$hostile/num.log" || { tail_of "$hostile/num.log"; fail "--expect-ticks=many exited $code, not the refusal's 2"; }
pass "a flag that wants a number refuses text"
: > "$hostile/a-file"
code=0; engine --script "$cli" -- run --scenario=bare_walk --output="$hostile/a-file/out" > "$hostile/out-file.log" 2>&1 || code=$?
[[ $code -eq 1 ]] && grep -q '^SCENARIO_RUN failed' "$hostile/out-file.log" && ! grep -q '^SCENARIO_RUN completed' "$hostile/out-file.log" || { tail_of "$hostile/out-file.log"; fail "an output folder under a file did not fail the run (exit $code)"; }
pass "an output folder under a file fails the run (exit 1)"
engine --script "$cli" -- run --scenario=bare_walk --output="$hostile/never/made/before/out" > "$hostile/out-missing.log" 2>&1 || { tail_of "$hostile/out-missing.log"; fail "a run into folders that do not exist"; }
[[ -s "$hostile/never/made/before/out/tape.json" ]] || fail "the missing output folders were not made"
pass "missing output folders are made"
if [[ "$(id -u)" -ne 0 ]]; then
  mkdir -p "$hostile/readonly" && chmod 555 "$hostile/readonly"
  code=0; engine --script "$cli" -- run --scenario=bare_walk --output="$hostile/readonly/out" > "$hostile/out-readonly.log" 2>&1 || code=$?
  chmod 755 "$hostile/readonly"
  [[ $code -eq 1 ]] && grep -q '^SCENARIO_RUN failed' "$hostile/out-readonly.log" || { tail_of "$hostile/out-readonly.log"; fail "a read-only output folder did not fail the run (exit $code)"; }
  pass "a read-only output folder fails the run (exit 1)"
else
  printf 'note read-only output folder: skipped, root writes anywhere\n'
fi

# 6. A full disk: the process may write 8 KB of one file (SIGXFSZ ignored, so the write fails instead of killing it). The run
# must fail with its message and leave no tape that is not whole.
for limit in 1 8 20 40; do
  rm -rf "$hostile/full-$limit"; code=0
  ( trap '' XFSZ; ulimit -f "$limit"; engine --script "$cli" -- run --scenario=bare_walk --output="$hostile/full-$limit" > "$hostile/full-$limit.log" 2>&1 ) || code=$?
  [[ $code -eq 1 ]] && grep -q '^SCENARIO_RUN failed' "$hostile/full-$limit.log" && ! grep -q '^SCENARIO_RUN completed' "$hostile/full-$limit.log" || { tail_of "$hostile/full-$limit.log"; fail "a full disk (limit $limit KB) did not fail the run (exit $code)"; }
  if [[ -e "$hostile/full-$limit/tape.json" ]]; then python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$hostile/full-$limit/tape.json" 2> /dev/null || fail "a full disk (limit $limit KB) left a tape that is not whole"; fi
done
pass "a full disk fails the run (exit 1) and leaves no half-written tape"

# 7. Two editors saving one scenario: each save is whole or refused by name, the file left is a valid scenario, no temporary stays.
cp tests/runner_contract/store_writer.gd "$project/store_writer.gd"
mkdir -p "$hostile/store"
for who in A B; do
  ( timeout 180 "$GODOT" --headless --path "$project" --script res://store_writer.gd -- "$hostile/store/shared.scenario.json" "$who" 200 > "$hostile/writer-$who.log" 2>&1 ) &
done
wait
rm -f "$project/store_writer.gd"
grep -q '^STORE_WRITER A' "$hostile/writer-A.log" && grep -q '^STORE_WRITER B' "$hostile/writer-B.log" || { tail_of "$hostile/writer-A.log"; fail "a scenario writer did not finish"; }
python3 - "$hostile/store/shared.scenario.json" <<'PY' || fail "two editors saving one scenario left a file that is not a scenario"
import json, sys
document = json.load(open(sys.argv[1]))
assert document["actors"] and document["name"]
PY
[[ -z "$(find "$hostile/store" -name '*.tmp' -print -quit)" ]] || fail "a temporary file was left beside the shared scenario"
for who in A B; do grep -E '^first refusal' "$hostile/writer-$who.log" | grep -vq 'Cannot preserve previous scenario' && fail "a save was refused for an unexpected reason"; done
pass "two editors saving one scenario: a whole file, no temporary left, every refusal named"

# 8. A host whose own script fails in one seam (BARE_FAIL=<hook> makes it call a method on null there): the engine reports a
# script error, the hook returns nothing and the run used to go on and call itself completed and exact. A teardown hook runs after
# the result line, so there the process exit (1) and the SCENARIO_PROOF failed line are the refusal.
for hook in bind teardown viewport_size before_tick_physics before_tick tape_provenance source_revision run_report_lines begin_run_observation end_run_observation release_after_free rebuild_before_record build_world teardown_world actor_adapters clock content_hash; do
  code=0
  BARE_FAIL="$hook" engine --script "$cli" -- run --scenario=bare_walk --verify-exact --output="$hostile/hook-$hook" > "$hostile/hook-$hook.log" 2>&1 || code=$?
  if [[ $code -ne 1 ]] || ! grep -Eq '^SCENARIO_(RUN|PROOF) failed: .*script error' "$hostile/hook-$hook.log" || { [[ "$hook" != teardown* && "$hook" != release_after_free ]] && grep -q '^SCENARIO_RUN completed' "$hostile/hook-$hook.log"; }; then
    tail_of "$hostile/hook-$hook.log" 6; fail "a host that fails in $hook was not refused (exit $code)"
  fi
  tests_run=$((tests_run + 1))
done
pass "a host script that fails in any of 17 hooks fails the run (exit 1) naming the script error"
code=0; BARE_FAIL=none engine --script "$cli" -- run --scenario=bare_walk --verify-exact --output="$hostile/hook-none" > "$hostile/hook-none.log" 2>&1 || code=$?
[[ $code -eq 0 ]] || fail "the hook-failure switch changed a run that should be untouched (BARE_FAIL=none)"
pass "negative control: the same host with no hook failing still runs completed and exact"
