#!/usr/bin/env bash
# The whole headless check of this repository: pinned tree hashes, asset audit, two imports, the runner contract, then record,
# replay, judge, verify and the negative controls on the bare project. Run it after any change; CI runs the same file.
#   tools/check.sh
# Environment: GODOT (the engine binary; default: tools/fetch.sh godot stable), GDUNIT_DIR (a GdUnit4 addon folder; default:
# tools/fetch.sh gdunit), KEEP_WORK=1 (keep the scratch folder), GODOT_VERSION_NOTE (a label for the log).
# Output ends with `CHECK tests_run=<n> failed=0` and exit 0 when every check held; any other exit is the first failure.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT:-$("$ROOT/tools/fetch.sh" godot stable)}"
source "$ROOT/tools/godot_guard.sh"; godot_require_47 "$GODOT"
GDUNIT_DIR="${GDUNIT_DIR:-$("$ROOT/tools/fetch.sh" gdunit)}"
[[ -x "$GODOT" ]] || { printf 'check: no engine binary at %s\n' "$GODOT" >&2; exit 2; }
[[ -f "$GDUNIT_DIR/plugin.cfg" ]] || { printf 'check: no GdUnit4 addon at %s\n' "$GDUNIT_DIR" >&2; exit 2; }

work="$(mktemp -d "${TMPDIR:-/tmp}/gateri-replay-check.XXXXXX")"
[[ -n "${KEEP_WORK:-}" ]] || trap 'rm -rf "$work"' EXIT
tests_run=0
cli=res://addons/gateri_replay/cli/main.gd
# No engine error is exempt: a script that did not parse prints one of these and may still exit 0.
error_pattern='(^|[^A-Za-z])(SCRIPT ERROR|PARSE ERROR|Parse Error|ERROR:|FATAL:|[Cc]rash|segmentation fault)|ObjectDB instances (were )?leaked|[Rr]esources still in use|RID allocations.*leaked'

# CHECK_SHARD splits the check into parts that run side by side in CI (each part builds the same bare project first):
#   plain  the plain-object tests and the runner contract (sections 1 and 2)
#   core   the bare project: imports, dock, export, record, replay, verify (sections 3 to 5b)
#   ui     the pointer channel, UI targets, long takes, hygiene and the release zips (5b2 to 5b3, 5x, 5y, 7, 8)
#   work   the workbench contract and the negative controls that need its take (4, 5, 5c, 5c2, 6)
#   wb     the workbench under other hosts, scales and themes (5c2b to 5c4)
# Unset runs everything, which is what a local run does. Each part ends with its own `CHECK tests_run=<n>` line.
want_section() {
  local id="$1" shard="${CHECK_SHARD:-all}"
  [[ "$shard" == all ]] && return 0
  [[ "$id" == 3 ]] && { [[ "$shard" != plain ]]; return; }
  case "$shard" in
    plain) [[ "$id" == 1 || "$id" == 2* ]] ;;
    core)  [[ "$id" == 3* || "$id" == 4 || "$id" == 5 || "$id" == 5b ]] ;;
    ui)    [[ "$id" == 5b2* || "$id" == 5b3 || "$id" == 5x || "$id" == 5y || "$id" == 7 || "$id" == 8 ]] ;;
    work)  [[ "$id" == 4 || "$id" == 5 || "$id" == 5c || "$id" == 5c2 || "$id" == 6* ]] ;;
    wb)    [[ "$id" == 4 || "$id" == 5 || "$id" == 5c || "$id" == 5c2b || "$id" == 5c2c || "$id" == 5c3 || "$id" == 5c4 ]] ;;
    *) printf 'check: unknown CHECK_SHARD %s\n' "$shard" >&2; exit 2 ;;
  esac
}

pass() { tests_run=$((tests_run + 1)); printf 'ok   %s\n' "$1"; }
fail() { printf 'FAIL %s\n' "$1" >&2; printf 'CHECK tests_run=%d failed=1\n' "$tests_run"; exit 1; }
clean() { ! grep -Eq "$error_pattern" "$1"; }
tail_of() { tail -n "${2:-12}" "$1" | cut -c1-200 >&2; }
engine() { timeout 180 "$GODOT" --headless --fixed-fps 60 --path "$project" "$@"; }

printf 'engine: %s\n' "$("$GODOT" --version)"
cd "$ROOT"

if want_section 1; then
# 1. The pinned export is the tree on disk, byte for byte.
python3 tools/tree_hash.py --check > "$work/tree.log" 2>&1 || { cat "$work/tree.log" >&2; fail "tree hash differs from tools/tree-hashes.tsv"; }
cat "$work/tree.log"; pass "tree hashes equal the pinned export"
python3 tools/asset_audit.py addons > "$work/audit.log" 2>&1 || { cat "$work/audit.log" >&2; fail "asset audit"; }
pass "asset audit: addons hold text only"

fi
if want_section 2; then
# 2. The runner contract, in a project that holds the addon and nothing else.
runner="$work/runner"
mkdir -p "$runner/addons"
cp -R tests/runner_contract/. "$runner/"
cp -R addons/gateri_replay "$runner/addons/gateri_replay"
timeout 300 "$GODOT" --headless --path "$runner" --import > "$work/runner-import.log" 2>&1 || { tail_of "$work/runner-import.log"; fail "runner project import"; }
clean "$work/runner-import.log" || { grep -E "$error_pattern" "$work/runner-import.log" | head -n 6 >&2; fail "runner project import printed an error"; }
pass "runner project imports clean"
timeout 180 "$GODOT" --headless --fixed-fps 60 --path "$runner" --script res://runner_contract_test.gd > "$work/runner.log" 2>&1 || { tail_of "$work/runner.log" 20; fail "runner contract"; }
clean "$work/runner.log" || { grep -E "$error_pattern" "$work/runner.log" | head -n 6 >&2; fail "runner contract printed an error or a leak"; }
assertions="$(sed -n 's/^DETERMINISTIC_SCENARIO_RUNNER \([0-9][0-9]*\) passed, 0 failed.*/\1/p' "$work/runner.log" | tail -n 1)"
[[ -n "$assertions" && "$assertions" -gt 0 ]] || { tail_of "$work/runner.log" 6; fail "runner contract reported no clean assertion count"; }
tests_run=$((tests_run + assertions)); printf 'ok   runner contract: %s assertions\n' "$assertions"

fi
if want_section 2b; then
# 2b. The engine facts the pointer and UI-input design rests on, measured on plain engine nodes in the same project.
timeout 180 "$GODOT" --headless --fixed-fps 60 --path "$runner" --script res://pointer_engine_facts_test.gd > "$work/pointer-facts.log" 2>&1 || { tail_of "$work/pointer-facts.log" 20; fail "pointer engine facts"; }
clean "$work/pointer-facts.log" || { grep -E "$error_pattern" "$work/pointer-facts.log" | head -n 6 >&2; fail "pointer engine facts printed an error or a leak"; }
facts="$(sed -n 's/^POINTER_ENGINE_FACTS \([0-9][0-9]*\) passed, 0 failed.*/\1/p' "$work/pointer-facts.log" | tail -n 1)"
[[ -n "$facts" && "$facts" -gt 0 ]] || { tail_of "$work/pointer-facts.log" 6; fail "pointer engine facts reported no clean assertion count"; }
tests_run=$((tests_run + facts)); printf 'ok   pointer engine facts: %s assertions\n' "$facts"

fi
if want_section 2b2; then
# 2b2. The engine fact the replay of a recorded key press rests on: where the engine stamps an input edge, measured on plain nodes at one
# and two physics steps a frame, with input accumulation on and off.
timeout 180 "$GODOT" --headless --fixed-fps 60 --path "$runner" --script res://input_edge_timing_test.gd > "$work/input-edge.log" 2>&1 || { grep -E '^FAIL' "$work/input-edge.log" >&2; tail_of "$work/input-edge.log" 20; fail "input edge timing"; }
clean "$work/input-edge.log" || { grep -E "$error_pattern" "$work/input-edge.log" | head -n 6 >&2; fail "input edge timing printed an error or a leak"; }
edges="$(sed -n 's/^INPUT_EDGE_TIMING \([0-9][0-9]*\) passed, 0 failed.*/\1/p' "$work/input-edge.log" | tail -n 1)"
[[ -n "$edges" && "$edges" -gt 0 ]] || { tail_of "$work/input-edge.log" 6; fail "input edge timing reported no clean assertion count"; }
tests_run=$((tests_run + edges)); printf 'ok   input edge timing: %s assertions\n' "$edges"

fi
if want_section 2b3; then
# 2b3. The pad case: a resting stick under the deadzone is not recorded, and a replayed take owns its actions against a pad resting or
# pushed past the deadzone, with the InputMap restored however the replay ends. Plain nodes and the InputMap adapter.
timeout 180 "$GODOT" --headless --fixed-fps 60 --path "$runner" --script res://pad_axis_custody_test.gd > "$work/pad-axis.log" 2>&1 || { grep -E '^FAIL' "$work/pad-axis.log" >&2; tail_of "$work/pad-axis.log" 20; fail "pad axis custody"; }
clean "$work/pad-axis.log" || { grep -E "$error_pattern" "$work/pad-axis.log" | head -n 6 >&2; fail "pad axis custody printed an error or a leak"; }
pad="$(sed -n 's/^PAD_AXIS_CUSTODY \([0-9][0-9]*\) passed, 0 failed.*/\1/p' "$work/pad-axis.log" | tail -n 1)"
[[ -n "$pad" && "$pad" -gt 0 ]] || { tail_of "$work/pad-axis.log" 6; fail "pad axis custody reported no clean assertion count"; }
tests_run=$((tests_run + pad)); printf 'ok   pad axis custody: %s assertions\n' "$pad"

fi
if want_section 2b4; then
# 2b4. A take that holds both ends of an axis at once (a key one way, a stick the other) replays both, not their net: a game that reads
# the two actions separately would otherwise run where the take stood still.
timeout 180 "$GODOT" --headless --fixed-fps 60 --path "$runner" --script res://opposed_ends_test.gd > "$work/opposed-ends.log" 2>&1 || { grep -E '^FAIL' "$work/opposed-ends.log" >&2; tail_of "$work/opposed-ends.log" 20; fail "opposed ends"; }
clean "$work/opposed-ends.log" || { grep -E "$error_pattern" "$work/opposed-ends.log" | head -n 6 >&2; fail "opposed ends printed an error or a leak"; }
opposed="$(sed -n 's/^OPPOSED_ENDS \([0-9][0-9]*\) passed, 0 failed.*/\1/p' "$work/opposed-ends.log" | tail -n 1)"
[[ -n "$opposed" && "$opposed" -gt 0 ]] || { tail_of "$work/opposed-ends.log" 6; fail "opposed ends reported no clean assertion count"; }
tests_run=$((tests_run + opposed)); printf 'ok   opposed ends: %s assertions\n' "$opposed"

fi
if want_section 2c; then
# 2c. The verify route's argument builders, the statics the editor dock shares with the command line.
timeout 180 "$GODOT" --headless --fixed-fps 60 --path "$runner" --script res://verify_arguments_test.gd > "$work/verify-args.log" 2>&1 || { tail_of "$work/verify-args.log" 20; fail "verify argument builders"; }
clean "$work/verify-args.log" || { grep -E "$error_pattern" "$work/verify-args.log" | head -n 6 >&2; fail "verify argument builders printed an error or a leak"; }
vargs="$(sed -n 's/^VERIFY_ARGUMENTS \([0-9][0-9]*\) passed, 0 failed.*/\1/p' "$work/verify-args.log" | tail -n 1)"
[[ -n "$vargs" && "$vargs" -gt 0 ]] || { tail_of "$work/verify-args.log" 6; fail "verify argument builders reported no clean assertion count"; }
tests_run=$((tests_run + vargs)); printf 'ok   verify argument builders: %s assertions\n' "$vargs"

fi
if want_section 2d; then
# 2d. The pointer channel on plain nodes and documents: the value, the document's refusals, the order of the events the adapter
# pushes into a viewport, and the replay schema that carries it.
timeout 180 "$GODOT" --headless --fixed-fps 60 --path "$runner" --script res://pointer_channel_test.gd > "$work/pointer-channel.log" 2>&1 || { grep -E '^FAIL' "$work/pointer-channel.log" >&2; tail_of "$work/pointer-channel.log" 20; fail "pointer channel"; }
clean "$work/pointer-channel.log" || { grep -E "$error_pattern" "$work/pointer-channel.log" | head -n 6 >&2; fail "pointer channel printed an error or a leak"; }
pchannel="$(sed -n 's/^POINTER_CHANNEL \([0-9][0-9]*\) passed, 0 failed.*/\1/p' "$work/pointer-channel.log" | tail -n 1)"
[[ -n "$pchannel" && "$pchannel" -gt 0 ]] || { tail_of "$work/pointer-channel.log" 6; fail "pointer channel reported no clean assertion count"; }
tests_run=$((tests_run + pchannel)); printf 'ok   pointer channel: %s assertions\n' "$pchannel"

fi
if want_section 2e; then
# 2e. The easy-setup pieces on plain objects: the adapter built from the InputMap, the quick actions JSON (a bad entry is refused by
# its line), the document's exactness and the best-effort verdict words.
timeout 180 "$GODOT" --headless --fixed-fps 60 --path "$runner" --script res://easy_setup_test.gd > "$work/easy-setup.log" 2>&1 || { grep -E '^FAIL' "$work/easy-setup.log" >&2; tail_of "$work/easy-setup.log" 20; fail "easy setup"; }
clean "$work/easy-setup.log" || { grep -E "$error_pattern" "$work/easy-setup.log" | head -n 6 >&2; fail "easy setup printed an error or a leak"; }
easy="$(sed -n 's/^EASY_SETUP \([0-9][0-9]*\) passed, 0 failed.*/\1/p' "$work/easy-setup.log" | tail -n 1)"
[[ -n "$easy" && "$easy" -gt 0 ]] || { tail_of "$work/easy-setup.log" 6; fail "easy setup reported no clean assertion count"; }
tests_run=$((tests_run + easy)); printf 'ok   easy setup: %s assertions\n' "$easy"

fi
if want_section 2e1; then
# 2e1. Hostile input on plain objects: the quiet JSON reader, the tape's typed fields, malformed value tags (3D ones too), the
# quick actions file with every schema error, and the flags a command line may be given wrong.
timeout 180 "$GODOT" --headless --fixed-fps 60 --path "$runner" --script res://hostile_input_test.gd > "$work/hostile-input.log" 2>&1 || { grep -E '^FAIL' "$work/hostile-input.log" >&2; tail_of "$work/hostile-input.log" 20; fail "hostile input on plain objects"; }
clean "$work/hostile-input.log" || { grep -E "$error_pattern" "$work/hostile-input.log" | head -n 6 >&2; fail "hostile input on plain objects printed an error or a leak"; }
hostile_plain="$(sed -n 's/^HOSTILE_INPUT \([0-9][0-9]*\) passed, 0 failed.*/\1/p' "$work/hostile-input.log" | tail -n 1)"
[[ -n "$hostile_plain" && "$hostile_plain" -gt 0 ]] || { tail_of "$work/hostile-input.log" 6; fail "hostile input on plain objects reported no clean assertion count"; }
tests_run=$((tests_run + hostile_plain)); printf 'ok   hostile input on plain objects: %s assertions\n' "$hostile_plain"

fi
if want_section 2e2; then
# 2e2. The state hash (one walk that validates and writes the canonical text) against the two-walk definition it replaced, on accepted
# and refused values alike, and the checkpoint hash a tape carries.
timeout 180 "$GODOT" --headless --fixed-fps 60 --path "$runner" --script res://state_hash_test.gd > "$work/state-hash.log" 2>&1 || { grep -E '^FAIL' "$work/state-hash.log" >&2; tail_of "$work/state-hash.log" 20; fail "state hash"; }
clean "$work/state-hash.log" || { grep -E "$error_pattern" "$work/state-hash.log" | head -n 6 >&2; fail "state hash printed an error or a leak"; }
shash="$(sed -n 's/^STATE_HASH \([0-9][0-9]*\) passed, 0 failed.*/\1/p' "$work/state-hash.log" | tail -n 1)"
[[ -n "$shash" && "$shash" -gt 0 ]] || { tail_of "$work/state-hash.log" 6; fail "state hash reported no clean assertion count"; }
tests_run=$((tests_run + shash)); printf 'ok   state hash: %s assertions\n' "$shash"

fi
if want_section 2e2a; then
# 2e2a. Every value a checkpoint may hold survives a save and a reload with its type and its hash: integers beyond 2^53 (an RNG state),
# the integer vectors, Rect2, Transform2D and Color; what the format cannot carry is refused naming the type. The reload is a fresh process.
timeout 180 "$GODOT" --headless --fixed-fps 60 --path "$runner" --script res://tape_value_types_test.gd > "$work/tape-value-types.log" 2>&1 || { grep -E '^FAIL' "$work/tape-value-types.log" >&2; tail_of "$work/tape-value-types.log" 20; fail "tape value types"; }
timeout 180 "$GODOT" --headless --fixed-fps 60 --path "$runner" --script res://tape_value_types_test.gd -- --write "$work/value-types.tape.json" > "$work/tape-value-types-write.log" 2>&1 || { grep -E '^FAIL' "$work/tape-value-types-write.log" >&2; tail_of "$work/tape-value-types-write.log" 20; fail "tape value types: save the hard values"; }
timeout 180 "$GODOT" --headless --fixed-fps 60 --path "$runner" --script res://tape_value_types_test.gd -- --read "$work/value-types.tape.json" > "$work/tape-value-types-read.log" 2>&1 || { grep -E '^FAIL' "$work/tape-value-types-read.log" >&2; tail_of "$work/tape-value-types-read.log" 20; fail "tape value types: reload in a fresh process"; }
tvt=0
for log in tape-value-types tape-value-types-write tape-value-types-read; do
  clean "$work/$log.log" || { grep -E "$error_pattern" "$work/$log.log" | head -n 6 >&2; fail "tape value types ($log) printed an error or a leak"; }
  n="$(sed -n 's/^TAPE_VALUE_TYPES \([0-9][0-9]*\) passed, 0 failed.*/\1/p' "$work/$log.log" | tail -n 1)"
  [[ -n "$n" && "$n" -gt 0 ]] || { tail_of "$work/$log.log" 6; fail "tape value types ($log) reported no clean assertion count"; }
  tvt=$((tvt + n))
done
grep -q '"__i": "2343518260280137770"' "$work/value-types.tape.json" || fail "tape value types: the saved file does not hold the RNG state as text"
tests_run=$((tests_run + tvt)); printf 'ok   tape value types: %s assertions\n' "$tvt"

fi
if want_section 2e2b; then
# 2e2b. A take held as packed columns (`GateriScenarioTape.record_compactly`) is the take the dictionary route made: the same file bytes,
# the same hashes and refusals, the same answers from every reader, on a take that extends a loaded tape too, and at a tenth of the memory.
timeout 180 "$GODOT" --headless --fixed-fps 60 --path "$runner" --script res://compact_events_test.gd > "$work/compact-events.log" 2>&1 || { grep -E '^FAIL' "$work/compact-events.log" >&2; tail_of "$work/compact-events.log" 20; fail "compact events"; }
clean "$work/compact-events.log" || { grep -E "$error_pattern" "$work/compact-events.log" | head -n 6 >&2; fail "compact events printed an error or a leak"; }
cevents="$(sed -n 's/^COMPACT_EVENTS \([0-9][0-9]*\) passed, 0 failed.*/\1/p' "$work/compact-events.log" | tail -n 1)"
[[ -n "$cevents" && "$cevents" -gt 0 ]] || { tail_of "$work/compact-events.log" 6; fail "compact events reported no clean assertion count"; }
tests_run=$((tests_run + cevents)); printf 'ok   compact events: %s assertions (%s)\n' "$cevents" "$(grep '^COMPACT_EVENTS_MEMORY' "$work/compact-events.log" | cut -d' ' -f2-)"

fi
if want_section 2e3; then
# 2e3. The adapters leave nothing alive at exit when a script holds them by type (a buyer's cursor adapter does): the leak line is in
# `clean`'s pattern, so a regression fails here and in any host that vendors the addon.
timeout 180 "$GODOT" --headless --fixed-fps 60 --path "$runner" --script res://adapter_exit_test.gd > "$work/adapter-exit.log" 2>&1 || { grep -E '^FAIL' "$work/adapter-exit.log" >&2; tail_of "$work/adapter-exit.log" 20; fail "adapter exit"; }
clean "$work/adapter-exit.log" || { grep -E "$error_pattern" "$work/adapter-exit.log" | head -n 6 >&2; fail "adapter exit printed an error or a leak"; }
aexit="$(sed -n 's/^ADAPTER_EXIT \([0-9][0-9]*\) passed, 0 failed.*/\1/p' "$work/adapter-exit.log" | tail -n 1)"
[[ -n "$aexit" && "$aexit" -gt 0 ]] || { tail_of "$work/adapter-exit.log" 6; fail "adapter exit reported no clean assertion count"; }
tests_run=$((tests_run + aexit)); printf 'ok   adapter exit: %s assertions\n' "$aexit"

fi
if want_section 2f; then
# 2f. The examples run headless from this clone with the commands they document, each exit code the documented one (the
# nondeterministic one documents exit 5, REPLAY_INEXACT; state_3d is the one with a CharacterBody3D, a RigidBody3D and
# transforms in the state, because a tape bug once hid behind samples whose state held no 3D value).
for example in inputmap_quickstart nondeterministic ui_pointer state_3d; do
  GODOT="$GODOT" examples/run.sh "$example" > "$work/example-$example.log" 2>&1 || { cat "$work/example-$example.log" >&2; fail "example $example"; }
  pass "example $example: every documented exit code held"
done

fi
if want_section 2g; then
# 2g. The pointer blocks on plain documents: what a document may say, what the compiler lowers each block to (the settle tick
# before a UI target, the segments), how a target resolves to pixels, and the schema 2 upgrade.
timeout 180 "$GODOT" --headless --fixed-fps 60 --path "$runner" --script res://pointer_blocks_test.gd > "$work/pointer-blocks.log" 2>&1 || { grep -E '^FAIL' "$work/pointer-blocks.log" >&2; tail_of "$work/pointer-blocks.log" 20; fail "pointer blocks"; }
clean "$work/pointer-blocks.log" || { grep -E "$error_pattern" "$work/pointer-blocks.log" | head -n 6 >&2; fail "pointer blocks printed an error or a leak"; }
pblocks="$(sed -n 's/^POINTER_BLOCKS \([0-9][0-9]*\) passed, 0 failed.*/\1/p' "$work/pointer-blocks.log" | tail -n 1)"
[[ -n "$pblocks" && "$pblocks" -gt 0 ]] || { tail_of "$work/pointer-blocks.log" 6; fail "pointer blocks reported no clean assertion count"; }
tests_run=$((tests_run + pblocks)); printf 'ok   pointer blocks: %s assertions\n' "$pblocks"

fi
if want_section 2g2; then
# 2g2. The live-take door asks its adapter back: an adapter that was told a take is live and still says no stops the take, naming the actor.
timeout 180 "$GODOT" --headless --fixed-fps 60 --path "$runner" --script res://live_take_door_test.gd > "$work/live-take-door.log" 2>&1 || { grep -E '^FAIL' "$work/live-take-door.log" >&2; tail_of "$work/live-take-door.log" 20; fail "live take door"; }
clean "$work/live-take-door.log" || { grep -E "$error_pattern" "$work/live-take-door.log" | head -n 6 >&2; fail "live take door printed an error or a leak"; }
ltdoor="$(sed -n 's/^LIVE_TAKE_DOOR \([0-9][0-9]*\) passed, 0 failed.*/\1/p' "$work/live-take-door.log" | tail -n 1)"
[[ -n "$ltdoor" && "$ltdoor" -gt 0 ]] || { tail_of "$work/live-take-door.log" 6; fail "live take door reported no clean assertion count"; }
tests_run=$((tests_run + ltdoor)); printf 'ok   live take door: %s assertions\n' "$ltdoor"

fi
if want_section 2g3; then
# 2g3. Custody belongs to the action: adapters bound to one action share one record, restored once in order, and the workbench's idle apply leaves the built-in ui_* actions alone.
timeout 180 "$GODOT" --headless --fixed-fps 60 --path "$runner" --script res://input_custody_ownership_test.gd > "$work/input-custody.log" 2>&1 || { grep -E '^FAIL' "$work/input-custody.log" >&2; tail_of "$work/input-custody.log" 20; fail "input custody ownership"; }
clean "$work/input-custody.log" || { grep -E "$error_pattern" "$work/input-custody.log" | head -n 6 >&2; fail "input custody ownership printed an error or a leak"; }
custody="$(sed -n 's/^INPUT_CUSTODY_OWNERSHIP \([0-9][0-9]*\) passed, 0 failed.*/\1/p' "$work/input-custody.log" | tail -n 1)"
[[ -n "$custody" && "$custody" -gt 0 ]] || { tail_of "$work/input-custody.log" 6; fail "input custody ownership reported no clean assertion count"; }
tests_run=$((tests_run + custody)); printf 'ok   input custody ownership: %s assertions\n' "$custody"

fi
if want_section 2g4; then
# 2g4. The journal an earlier session left is kept under a dated name, never overwritten by the next take.
timeout 180 "$GODOT" --headless --fixed-fps 60 --path "$runner" --script res://recovery_journal_test.gd > "$work/recovery-journal.log" 2>&1 || { grep -E '^FAIL' "$work/recovery-journal.log" >&2; tail_of "$work/recovery-journal.log" 20; fail "recovery journal"; }
clean "$work/recovery-journal.log" || { grep -E "$error_pattern" "$work/recovery-journal.log" | head -n 6 >&2; fail "recovery journal printed an error or a leak"; }
rjournal="$(sed -n 's/^RECOVERY_JOURNAL \([0-9][0-9]*\) passed, 0 failed.*/\1/p' "$work/recovery-journal.log" | tail -n 1)"
[[ -n "$rjournal" && "$rjournal" -gt 0 ]] || { tail_of "$work/recovery-journal.log" 6; fail "recovery journal reported no clean assertion count"; }
tests_run=$((tests_run + rjournal)); printf 'ok   recovery journal: %s assertions\n' "$rjournal"

fi
if want_section 2h; then
# 2h. The size a take was made at (`provenance.viewport`, the stage option `viewport`): written, read, refused when it cannot be honoured, resolved.
timeout 180 "$GODOT" --headless --fixed-fps 60 --path "$runner" --script res://viewport_size_test.gd > "$work/viewport-size.log" 2>&1 || { grep -E '^FAIL' "$work/viewport-size.log" >&2; tail_of "$work/viewport-size.log" 20; fail "viewport size"; }
clean "$work/viewport-size.log" || { grep -E "$error_pattern" "$work/viewport-size.log" | head -n 6 >&2; fail "viewport size printed an error or a leak"; }
vsize="$(sed -n 's/^VIEWPORT_SIZE \([0-9][0-9]*\) passed, 0 failed.*/\1/p' "$work/viewport-size.log" | tail -n 1)"
[[ -n "$vsize" && "$vsize" -gt 0 ]] || { tail_of "$work/viewport-size.log" 6; fail "viewport size reported no clean assertion count"; }
tests_run=$((tests_run + vsize)); printf 'ok   viewport size: %s assertions\n' "$vsize"

fi
if want_section 3; then
# 3. The bare project: the whole export (the toolkit and the GdUnit4 bridge) beside the smallest host.
project="$work/project"
mkdir -p "$project"
cp -R tests/bare_project/. "$project/"
cp -R addons "$project/addons"
cp -R "$GDUNIT_DIR" "$project/addons/gdUnit4"
for pass_number in 1 2; do
  timeout 300 "$GODOT" --headless --path "$project" --editor --quit > "$work/import-$pass_number.log" 2>&1 || { tail_of "$work/import-$pass_number.log"; fail "editor import $pass_number"; }
  clean "$work/import-$pass_number.log" || { grep -E "$error_pattern" "$work/import-$pass_number.log" | head -n 6 >&2; fail "editor import $pass_number printed an error"; }
  pass "editor import $pass_number clean"
done

fi
if want_section 3a; then
# 3a. The Scenarios dock loads: the bare project enables the plugin, so the two imports above built the dock, its context menu and
# its toolbar button. This pass keeps the editor open for 300 frames so the dock's first discovery and its first redraws run too.
timeout 300 "$GODOT" --headless --path "$project" --editor --quit-after 300 > "$work/editor-frames.log" 2>&1 || { tail_of "$work/editor-frames.log"; fail "editor run of 300 frames"; }
clean "$work/editor-frames.log" || { grep -E "$error_pattern" "$work/editor-frames.log" | head -n 6 >&2; fail "editor run of 300 frames printed an error or a leak"; }
if grep -q 'gateri_replay: the shortcut' "$work/editor-frames.log"; then grep 'gateri_replay: the shortcut' "$work/editor-frames.log" >&2; fail "a dock shortcut collides with an editor shortcut"; fi
pass "editor runs 300 frames with the dock loaded: no error, no leak, no shortcut collision"

fi
if want_section 3a2; then
# 3a2. A headless export with the plugin enabled exits 0 and the pack leaves the editor code out (B-16). The plugin's dock used to be
# queue_free()d at editor exit, which aborted `--export-pack` with exit 134 on 4.7.2.
export_project="$work/export"
cp -R "$project" "$export_project"
# The export is of a game that uses the toolkit, not of GdUnit4 or of the bridge that extends it (a project that merely holds
# GdUnit4's folder also aborts its first headless export on 4.7.2, whatever else is enabled).
rm -rf "$export_project/.godot" "$export_project/addons/gdUnit4" "$export_project/addons/gateri_replay_gdunit"
cat > "$export_project/export_presets.cfg" <<'PRESET'
[preset.0]

name="Linux"
platform="Linux"
runnable=true
export_filter="all_resources"
include_filter=""
exclude_filter="addons/gateri_replay/editor/**, addons/gateri_replay/plugin.gd*, addons/gateri_replay/cli/**, addons/gateri_replay/proof/**, addons/gateri_replay/workbench/**"
export_path=""

[preset.0.options]

custom_template/debug=""
PRESET
timeout 300 "$GODOT" --headless --path "$export_project" --editor --quit > "$work/export-import.log" 2>&1 || { tail_of "$work/export-import.log"; fail "export project import"; }
status=0
timeout 300 "$GODOT" --headless --path "$export_project" --export-pack Linux "$work/export.pck" > "$work/export-pack.log" 2>&1 || status=$?
[[ "$status" -eq 0 ]] || { tail_of "$work/export-pack.log"; fail "headless export-pack with the plugin enabled exited $status"; }
clean "$work/export-pack.log" || { grep -E "$error_pattern" "$work/export-pack.log" | head -n 6 >&2; fail "headless export-pack printed an error"; }
[[ -s "$work/export.pck" ]] || fail "headless export-pack wrote no pack"
grep -aq 'res://host/BareHost' "$work/export.pck" || fail "the pack lacks the game's own host"
if grep -aq 'addons/gateri_replay/editor/' "$work/export.pck"; then fail "the pack holds the dock's editor code"; fi
grep -aq 'addons/gateri_replay/core/' "$work/export.pck" || fail "the pack lacks the toolkit core"
pass "headless export-pack with the plugin enabled exits 0 and leaves the editor code out"
fi
if want_section 3a2b; then
# 3a2b. The two GdUnit4 exclude lines are what keep a project that holds GdUnit4's folder exporting with exit 0 on 4.7.2 (measured:
# without them the first headless export exits 134). The same project with GdUnit4 and the bridge present, first export from an empty .godot.
gd_export="$work/export-gdunit"
cp -R "$project" "$gd_export"
rm -rf "$gd_export/.godot"
sed 's#workbench/\*\*"#workbench/**, addons/gdUnit4/*, addons/gateri_replay_gdunit/*"#' "$export_project/export_presets.cfg" > "$gd_export/export_presets.cfg"
grep -q 'addons/gdUnit4/\*' "$gd_export/export_presets.cfg" || fail "the GdUnit4 export test could not write its exclude lines"
status=0
timeout 300 "$GODOT" --headless --path "$gd_export" --export-pack Linux "$work/export-gdunit.pck" > "$work/export-gdunit.log" 2>&1 || status=$?
[[ "$status" -eq 0 && -s "$work/export-gdunit.pck" ]] || { tail_of "$work/export-gdunit.log"; fail "headless export-pack with GdUnit4 present and excluded exited $status"; }
pass "headless export-pack of a project holding GdUnit4, with the two exclude lines, exits 0"

fi
if want_section 3a3; then
# 3a3. No Engine metadata the toolkit set outlives its plugins. A script object left in Engine metadata outlives the script language at
# exit and aborts the process (4.7.2; GdUnit4 does this headless), so the toolkit must not be able to do the same. The probe plugin turns
# the toolkit plugins off in a running editor, which runs their `_exit_tree`, and lists what `gateri_*` metadata is left.
exit_project="$work/exit-probe"
cp -R "$project" "$exit_project"
rm -rf "$exit_project/.godot" "$exit_project/addons/gdUnit4" "$exit_project/addons/gateri_replay_gdunit"
cp -R tests/exit_probe/addons/exit_probe "$exit_project/addons/exit_probe"
sed -i 's#^enabled=PackedStringArray(\(.*\))#enabled=PackedStringArray(\1, "res://addons/exit_probe/plugin.cfg")#' "$exit_project/project.godot"
grep -q 'exit_probe/plugin.cfg' "$exit_project/project.godot" || fail "exit probe: the probe plugin was not enabled in the scratch project"
timeout 300 "$GODOT" --headless --path "$exit_project" --editor --quit > "$work/exit-import.log" 2>&1 || { tail_of "$work/exit-import.log"; fail "exit probe project import"; }
status=0
GATERI_EXIT_PROBE_PLUGINS="gateri_replay" timeout 120 "$GODOT" --headless --path "$exit_project" --editor > "$work/exit-probe.log" 2>&1 || status=$?
grep -E '^EXIT_PROBE' "$work/exit-probe.log" >&2 || true
[[ "$status" -eq 0 ]] || { tail_of "$work/exit-probe.log"; fail "exit probe: the toolkit left Engine metadata behind, or the probe did not run (exit $status)"; }
grep -q '^EXIT_PROBE ok' "$work/exit-probe.log" || fail "exit probe printed no ok line"
clean "$work/exit-probe.log" || { grep -E "$error_pattern" "$work/exit-probe.log" | head -n 6 >&2; fail "exit probe printed an error or a leak"; }
pass "no toolkit Engine metadata is left after the plugin's _exit_tree"

fi
if want_section 3b; then
# 3b. The start guide is a project that works: its host, adapter and scenario are built from the guide's own code blocks, and its
# commands are run from a directory that is not the project, with relative paths.
guide="$work/guide"
python3 tools/guide_project.py "$guide" || fail "the start guide's code blocks do not make a project"
mkdir -p "$guide/addons"; cp -R addons/gateri_replay "$guide/addons/gateri_replay"
timeout 300 "$GODOT" --headless --path "$guide" --editor --quit > "$work/guide-import.log" 2>&1 || { tail_of "$work/guide-import.log"; fail "the guide project's editor import"; }
clean "$work/guide-import.log" || { grep -E "$error_pattern" "$work/guide-import.log" | head -n 6 >&2; fail "the guide project's import printed an error"; }
guide_engine() { ( cd "$work" && timeout 180 "$GODOT" --headless --fixed-fps 60 --path "$guide" --script "$cli" -- "$@" ); }
guide_engine run --scenario=hold_right --verify-exact --output=out/hold_right > "$work/guide-run.log" 2>&1 || { tail_of "$work/guide-run.log"; fail "the guide's run"; }
clean "$work/guide-run.log" || fail "the guide's run printed an error"
grep -q '^SCENARIO_RUN completed .*exact=true' "$work/guide-run.log" || fail "the guide's run did not end completed and exact"
read -r guide_ticks guide_hash < <(python3 -c 'import json,sys; r=json.load(open(sys.argv[1]))["result"]; print(r["ticks"], r["final_state_hash"])' "$guide/out/hold_right/result.json")
guide_engine replay --replay-tape=out/hold_right/tape.json --scenario=hold_right --expect-ticks="$guide_ticks" --expect-hash="$guide_hash" > "$work/guide-replay.log" 2>&1 || { tail_of "$work/guide-replay.log"; fail "the guide's fresh-process replay"; }
guide_engine verify out/hold_right/tape.json > "$work/guide-verify.log" 2>&1 || { tail_of "$work/guide-verify.log"; fail "the guide's verify"; }
# A run with no --output writes under the default artifact root (res://tmp/artifacts/gateri-replay), which hides itself from the editor's scan.
guide_engine run --scenario=hold_right > "$work/guide-default-root.log" 2>&1 || { tail_of "$work/guide-default-root.log"; fail "run into the default artifact root"; }
[[ -f "$guide/tmp/artifacts/gateri-replay/.gdignore" ]] || fail "the default artifact root has no .gdignore"
pass "the default artifact root holds a .gdignore"
pass "the start guide's project runs, replays and verifies from another directory"

fi
if want_section 4; then
# 4. Record, replay, judge. Two recordings in two fresh processes; each replays itself exactly in the recording process.
for run in a b; do
  engine --script "$cli" -- run --scenario=bare_walk --verify-exact --output="$work/run-$run" > "$work/run-$run.log" 2>&1 || { tail_of "$work/run-$run.log"; fail "run $run"; }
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
# One world build per recording by default: the load builds it, the exact replay builds it again. A host that opts into
# `rebuild_before_record()` pays one more.
[[ "$(grep -c '^BARE_BUILD_WORLD' "$work/run-a.log")" -eq 2 ]] || fail "a default run did not build the world twice in all (record, exact replay): $(grep -c '^BARE_BUILD_WORLD' "$work/run-a.log")"
pass "default run: one build for the recording, one for its exact replay"
BARE_REBUILD=1 engine --script "$cli" -- run --scenario=bare_walk --verify-exact --output="$work/run-rebuild" > "$work/run-rebuild.log" 2>&1 || { tail_of "$work/run-rebuild.log"; fail "run with rebuild_before_record()"; }
[[ "$(grep -c '^BARE_BUILD_WORLD' "$work/run-rebuild.log")" -eq 3 ]] || fail "rebuild_before_record() did not add exactly one build"
pass "rebuild_before_record(): the opt-in adds one build and the recording still replays exactly"
# A result that cannot be written is a failed run, not a completed one.
mkdir -p "$work/run-blocked/result.json"
code=0; engine --script "$cli" -- run --scenario=bare_walk --output="$work/run-blocked" > "$work/run-blocked.log" 2>&1 || code=$?
[[ $code -eq 1 ]] || { tail_of "$work/run-blocked.log"; fail "a run whose result.json cannot be written exited $code, not 1"; }
grep -q 'failed to write .*result.json' "$work/run-blocked.log" || fail "the unwritable result.json was not named"
if grep -q '^SCENARIO_RUN completed' "$work/run-blocked.log"; then fail "a run whose result.json cannot be written reported completed"; fi
pass "negative control: an unwritable result.json fails the run (exit 1)"
code=0; engine --script "$cli" -- verify --scenario=bare_walk --output="$work/run-blocked" > "$work/verify-blocked.log" 2>&1 || code=$?
[[ $code -ne 0 ]] || fail "verify accepted a recording that wrote no result.json"
clean "$work/verify-blocked.log" || { grep -E "$error_pattern" "$work/verify-blocked.log" | head -n 4 >&2; fail "verify of a recording with no result.json printed an engine error"; }
pass "negative control: verify refuses a recording with no result.json, with no engine error"
# chained == fresh: the replay chained after the recording (same process) and a replay in a process that ran nothing else end on one state.
engine --script "$cli" -- replay "$work/run-a/tape.json" --expect-ticks="$ticks_a" --expect-hash="$hash_a" > "$work/fresh.log" 2>&1 || { tail_of "$work/fresh.log"; fail "chained != fresh: the fresh-process replay did not end on the chained replay's state"; }
clean "$work/fresh.log" || fail "the fresh-process replay printed an error"
pass "chained == fresh: the fresh-process replay ends on the chained replay's state"
if engine --script "$cli" -- replay "$work/run-a/tape.json" --expect-hash=0000 > "$work/fresh-wrong.log" 2>&1; then fail "a fresh replay accepted a wrong expected state"; fi
grep -q 'final state hash does not match' "$work/fresh-wrong.log" || fail "a wrong expected state was refused without naming the hash"
pass "negative control: a wrong expected state hash is refused"
engine --script "$cli" -- judge "$work/run-a" "$work/run-b" > "$work/judge.log" 2>&1 || { tail_of "$work/judge.log"; fail "judge found two identical runs different"; }
pass "judge: two fresh recordings are the same"

fi
if want_section 5; then
# 5. verify: a tape in a fresh child, record then replay by name.
engine --script "$cli" -- verify "$work/run-a/tape.json" > "$work/verify-tape.log" 2>&1 || { tail_of "$work/verify-tape.log"; fail "verify of a recorded tape"; }
clean "$work/verify-tape.log" || fail "verify of a recorded tape printed an error"
pass "verify: a recorded tape"
engine --script "$cli" -- verify --scenario=bare_walk --output="$work/run-v" > "$work/verify-record.log" 2>&1 || { tail_of "$work/verify-record.log"; fail "verify, record then replay"; }
clean "$work/verify-record.log" || fail "verify, record then replay printed an error"
pass "verify: record, then replay in a second process"

fi
if want_section 5b; then
# 5b. The event door: a menu that only action events can drive. `ui_down` then `ui_accept` through the adapter's door press the
# second button; with the door left shut (its default) the same scenario runs, replays exactly and presses nothing.
engine --script "$cli" -- run --scenario=bare_menu --verify-exact --output="$work/menu-a" > "$work/menu-a.log" 2>&1 || { tail_of "$work/menu-a.log"; fail "menu run with the event door open"; }
clean "$work/menu-a.log" || { grep -E "$error_pattern" "$work/menu-a.log" | head -n 6 >&2; fail "menu run printed an error"; }
grep -q '^SCENARIO_RUN completed .*exact=true' "$work/menu-a.log" || fail "the menu run did not end completed and exact"
[[ "$(grep '^BARE_MENU' "$work/menu-a.log" | tail -n 1)" == "BARE_MENU activated=1 last=1" ]] || { grep '^BARE_MENU' "$work/menu-a.log" >&2; fail "the event door did not press the menu's second button exactly once"; }
pass "event door: ui_down and ui_accept reach the GUI, the replay presses the same button"
engine --script "$cli" -- verify "$work/menu-a/tape.json" > "$work/menu-verify.log" 2>&1 || { tail_of "$work/menu-verify.log"; fail "verify of the menu tape"; }
clean "$work/menu-verify.log" || fail "verify of the menu tape printed an error"
read -r menu_ticks menu_hash < <(python3 -c 'import json,sys; r=json.load(open(sys.argv[1]))["result"]; print(r["ticks"], r["final_state_hash"])' "$work/menu-a/result.json")
engine --script "$cli" -- replay "$work/menu-a/tape.json" --expect-ticks="$menu_ticks" --expect-hash="$menu_hash" > "$work/menu-fresh.log" 2>&1 || { tail_of "$work/menu-fresh.log"; fail "chained != fresh for the menu: the fresh-process replay ended elsewhere"; }
[[ "$(grep '^BARE_MENU' "$work/menu-fresh.log" | tail -n 1)" == "BARE_MENU activated=1 last=1" ]] || fail "the fresh-process menu replay did not press the second button"
pass "event door: verify, and the fresh-process replay equals the chained one"
BARE_DOOR=off engine --script "$cli" -- run --scenario=bare_menu --verify-exact --output="$work/menu-shut" > "$work/menu-shut.log" 2>&1 || { tail_of "$work/menu-shut.log"; fail "menu run with the door shut"; }
[[ "$(grep '^BARE_MENU' "$work/menu-shut.log" | tail -n 1)" == "BARE_MENU activated=0 last=-1" ]] || { grep '^BARE_MENU' "$work/menu-shut.log" >&2; fail "a shut door still pressed a button"; }
pass "negative control: the door shut (the default), the menu is never opened"
if BARE_DOOR=off engine --script "$cli" -- replay "$work/menu-a/tape.json" > "$work/menu-shut-replay.log" 2>&1; then fail "a tape recorded through the door replayed exactly with the door shut"; fi
pass "negative control: the open-door tape is refused by a host whose door is shut"

fi
if want_section 5b2; then
# 5b2. The pointer channel end to end: a recipe clicks a button and drags an item between two cells through real mouse events pushed
# into the game viewport, the tape is replay schema 3, verify and a fresh-process replay agree, and the same tape replayed on a host
# whose button sits 40 px to the right diverges at the click tick and names the counter.
engine --script "$cli" -- run --scenario=bare_pointer --verify-exact --output="$work/pointer-a" > "$work/pointer-a.log" 2>&1 || { tail_of "$work/pointer-a.log"; fail "pointer run"; }
clean "$work/pointer-a.log" || { grep -E "$error_pattern" "$work/pointer-a.log" | head -n 6 >&2; fail "pointer run printed an error"; }
grep -q '^SCENARIO_RUN completed .*exact=true' "$work/pointer-a.log" || fail "the pointer run did not end completed and exact"
[[ "$(grep '^BARE_POINTER' "$work/pointer-a.log" | tail -n 1)" == "BARE_POINTER clicks=1 drops=1 item_slot=1" ]] || { grep '^BARE_POINTER' "$work/pointer-a.log" >&2; fail "the pointer scenario did not click once and drop the item in the second cell"; }
pass "pointer channel: the click presses the button once and the drag moves the item, through the GUI's own handling"
python3 - "$work/pointer-a/tape.json" <<'PY' || fail "the pointer tape is not replay schema 3 with pointer packets"
import json, sys
tape = json.load(open(sys.argv[1]))["replay"]
version = tape["header"]["replay_schema_version"]
assert (version["__i"] if isinstance(version, dict) else version) == 3, version
packets = [e["payload"]["intent"]["pointer"] for e in tape["events"] if e["kind"] == "input"]
assert packets and all("buttons" in p and "wheel" in p and "edges" in p for p in packets), "an input event holds no pointer value"
assert any(p.get("buttons", {}).get("__i") == 1 for p in packets), "no tick holds a button"
PY
pass "pointer channel: the tape is replay schema 3 and every input event holds a pointer value"
engine --script "$cli" -- verify "$work/pointer-a/tape.json" > "$work/pointer-verify.log" 2>&1 || { tail_of "$work/pointer-verify.log"; fail "verify of the pointer tape"; }
clean "$work/pointer-verify.log" || fail "verify of the pointer tape printed an error"
read -r pointer_ticks pointer_hash < <(python3 -c 'import json,sys; r=json.load(open(sys.argv[1]))["result"]; print(r["ticks"], r["final_state_hash"])' "$work/pointer-a/result.json")
engine --script "$cli" -- replay "$work/pointer-a/tape.json" --expect-ticks="$pointer_ticks" --expect-hash="$pointer_hash" > "$work/pointer-fresh.log" 2>&1 || { tail_of "$work/pointer-fresh.log"; fail "chained != fresh for the pointer scenario: the fresh-process replay ended elsewhere"; }
[[ "$(grep '^BARE_POINTER' "$work/pointer-fresh.log" | tail -n 1)" == "BARE_POINTER clicks=1 drops=1 item_slot=1" ]] || fail "the fresh-process pointer replay did not click and drop"
pass "pointer channel: verify, and the fresh-process replay equals the chained one"
if BARE_BUTTON_SHIFT=40 engine --script "$cli" -- verify "$work/pointer-a/tape.json" > "$work/pointer-moved.log" 2>&1; then fail "verify passed a pointer tape replayed on a host whose button moved"; fi
grep -Eq 'diverged at tick [0-9]+ \(ui\.clicks: expected 1, got 0\)' "$work/pointer-moved.log" || { tail_of "$work/pointer-moved.log" 8; fail "the moved button's divergence did not name its tick and the click counter"; }
pass "negative control: the button moved 40 px is refused, naming $(grep -Eo 'tick [0-9]+ \(ui\.clicks' "$work/pointer-moved.log" | head -n 1)"

fi
if want_section 5b2b; then
# 5b2b. The capture size is part of the take. A recipe that names a viewport records and replays at it, whatever the window or the host's
# declared size is: the same pointer scenario at 400x225 on windows of two sizes ends on one state hash, the tape says 400x225, and the
# fresh-process replay of that tape is exact. A tape and a scenario that name different sizes are refused by name.
sized="$work/sized-project"
mkdir -p "$sized" && cp -R "$project/." "$sized/"
python3 - "$sized/scenarios/builtin/bare_pointer.scenario.json" <<'PY' || fail "could not give the pointer scenario a viewport option"
import json, sys
path = sys.argv[1]
doc = json.load(open(path))
doc.setdefault("stage", {"preset": doc.get("stage", {}).get("preset", "default"), "options": {}})
doc["stage"].setdefault("options", {})["viewport"] = [400, 225]
json.dump(doc, open(path, "w"), indent="\t")
PY
sized_engine() { local resolution="$1"; shift; timeout 180 "$GODOT" --headless --fixed-fps 60 --resolution "$resolution" --path "$sized" "$@"; }
for resolution in 1280x720 700x500; do
  sized_engine "$resolution" --script "$cli" -- run --scenario=bare_pointer --verify-exact --output="$work/sized-$resolution" > "$work/sized-$resolution.log" 2>&1 || { tail_of "$work/sized-$resolution.log"; fail "sized pointer run at window $resolution"; }
  clean "$work/sized-$resolution.log" || fail "sized pointer run at window $resolution printed an error"
  grep -q '^SCENARIO_RUN completed .*exact=true' "$work/sized-$resolution.log" || fail "sized pointer run at window $resolution did not end completed and exact"
  python3 - "$work/sized-$resolution/tape.json" <<'PY' || fail "the sized tape does not record the 400x225 viewport"
import json, sys
tape = json.load(open(sys.argv[1]))
size = [v["__i"] if isinstance(v, dict) else v for v in tape["provenance"]["viewport"]]  # the tape file writes whole numbers as {"__i": n}
assert size == [400, 225], tape["provenance"].get("viewport")
PY
done
[[ "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["result"]["final_state_hash"])' "$work/sized-1280x720/result.json")" == "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["result"]["final_state_hash"])' "$work/sized-700x500/result.json")" ]] || fail "the same recipe ended on different states at two window sizes"
sized_engine 700x500 --script "$cli" -- verify "$work/sized-1280x720/tape.json" > "$work/sized-verify.log" 2>&1 || { tail_of "$work/sized-verify.log"; fail "verify of the sized pointer tape"; }
clean "$work/sized-verify.log" || fail "verify of the sized pointer tape printed an error"
pass "capture size: a recipe naming 400x225 records and replays at it on two window sizes, ending on one state, and the tape's size verifies exact"
python3 - "$work/sized-1280x720/tape.json" "$work/sized-mismatch.json" <<'PY' || fail "could not write the mismatching tape"
import json, sys
tape = json.load(open(sys.argv[1]))
tape["provenance"]["viewport"] = [{"__i": 640}, {"__i": 360}]
tape.pop("tape_hash", None)
json.dump(tape, open(sys.argv[2], "w"))
PY
if sized_engine 700x500 --script "$cli" -- verify "$work/sized-mismatch.json" > "$work/sized-mismatch.log" 2>&1; then fail "verify passed a tape recorded at another size than its scenario names"; fi
grep -Eq '640x360|integrity|hash' "$work/sized-mismatch.log" || { tail_of "$work/sized-mismatch.log" 8; fail "the tape at another size was refused without saying why"; }
pass "negative control: a tape whose size is not its scenario's is refused"

fi
if want_section 5b3; then
# 5b3. UI targets: a recipe names the controls it clicks, drags to and scrolls (document schema 2), spawns a button on one tick and
# clicks it by name, the generated tape stores the pixels the names resolved to, and the recipe still passes on a host whose button
# moved while the old exact tape diverges there. A name the host does not know fails the run naming it.
ui_line="BARE_UI late_clicks=1 wheel=-3 doubles=1"
engine --script "$cli" -- run --scenario=bare_ui_targets --verify-exact --output="$work/ui-a" > "$work/ui-a.log" 2>&1 || { tail_of "$work/ui-a.log"; fail "UI targets run"; }
clean "$work/ui-a.log" || { grep -E "$error_pattern" "$work/ui-a.log" | head -n 6 >&2; fail "UI targets run printed an error"; }
grep -q '^SCENARIO_RUN completed .*exact=true' "$work/ui-a.log" || fail "the UI targets run did not end completed and exact"
[[ "$(grep '^BARE_POINTER' "$work/ui-a.log" | tail -n 1)" == "BARE_POINTER clicks=1 drops=1 item_slot=1" && "$(grep '^BARE_UI' "$work/ui-a.log" | tail -n 1)" == "$ui_line" ]] || { grep '^BARE_' "$work/ui-a.log" >&2; fail "the UI targets scenario did not click, drag, click the button it spawned that tick, double click and scroll"; }
pass "UI targets: click, drag, a button spawned on the same tick clicked by name, double click and scroll, through the GUI's own handling"
python3 - "$work/ui-a/tape.json" <<'PY' || fail "the UI targets tape does not hold the resolved pixels, the double click, the wheel and a stepped drag"
import json, sys
tape = json.load(open(sys.argv[1]))["replay"]
packets = [e["payload"]["intent"]["pointer"] for e in tape["events"] if e["kind"] == "input"]
def at(p):
    return p.get("position", {}).get("__v2")
held = [at(p) for p in packets if p["buttons"]["__i"] == 1 and at(p)]
assert held and 10 <= held[0][0] <= 80 and 10 <= held[0][1] <= 42, "the first press is not inside the count button: %s" % held[:1]
assert any(p["double"]["__i"] == 1 for p in packets), "no tick flags the double click"
assert any(p["wheel"]["__v2"] == [0.0, -3.0] for p in packets), "no tick turns the wheel"
xs = [pos[0] for pos in held if pos[1] < 60 and pos[0] > 100]
assert len(xs) >= 8 and xs == sorted(xs) and len(set(xs)) == len(xs), "the drag does not sweep in steps: %s" % xs
PY
pass "UI targets: the tape holds resolved pixels, a flagged double click, the wheel and a drag that sweeps in whole-tick steps"
engine --script "$cli" -- verify "$work/ui-a/tape.json" > "$work/ui-verify.log" 2>&1 || { tail_of "$work/ui-verify.log"; fail "verify of the UI targets tape"; }
clean "$work/ui-verify.log" || fail "verify of the UI targets tape printed an error"
read -r ui_ticks ui_hash < <(python3 -c 'import json,sys; r=json.load(open(sys.argv[1]))["result"]; print(r["ticks"], r["final_state_hash"])' "$work/ui-a/result.json")
engine --script "$cli" -- replay "$work/ui-a/tape.json" --expect-ticks="$ui_ticks" --expect-hash="$ui_hash" > "$work/ui-fresh.log" 2>&1 || { tail_of "$work/ui-fresh.log"; fail "chained != fresh for the UI targets scenario: the fresh-process replay ended elsewhere"; }
[[ "$(grep '^BARE_UI' "$work/ui-fresh.log" | tail -n 1)" == "$ui_line" ]] || fail "the fresh-process UI targets replay did not reach the same counters"
pass "UI targets: verify, and the fresh-process replay equals the chained one"
BARE_BUTTON_SHIFT=40 engine --script "$cli" -- run --scenario=bare_ui_targets --verify-exact --output="$work/ui-shift" > "$work/ui-shift.log" 2>&1 || { tail_of "$work/ui-shift.log"; fail "the UI targets recipe on a host whose button moved"; }
grep -q '^SCENARIO_RUN completed .*exact=true' "$work/ui-shift.log" && [[ "$(grep '^BARE_POINTER' "$work/ui-shift.log" | tail -n 1)" == "BARE_POINTER clicks=1 drops=1 item_slot=1" ]] || { grep '^BARE_' "$work/ui-shift.log" >&2; fail "the recipe missed the count button after it moved 40 px"; }
python3 - "$work/ui-a/tape.json" "$work/ui-shift/tape.json" <<'PY' || fail "the moved button's tape does not press 40 px to the right"
import json, sys
def first_press(path):
    tape = json.load(open(path))["replay"]
    for e in tape["events"]:
        p = e["kind"] == "input" and e["payload"]["intent"]["pointer"]
        if p and p["buttons"]["__i"] == 1:
            return p["position"]["__v2"]
a, b = first_press(sys.argv[1]), first_press(sys.argv[2])
assert b[0] - a[0] == 40.0 and b[1] == a[1], (a, b)
PY
pass "UI targets: the recipe follows the button 40 px right and still passes, as its new tape shows"
if BARE_BUTTON_SHIFT=40 engine --script "$cli" -- verify "$work/ui-a/tape.json" > "$work/ui-moved.log" 2>&1; then fail "verify passed a UI targets tape replayed on a host whose button moved"; fi
grep -Eq 'diverged at tick [0-9]+ \(ui\.clicks: expected 1, got 0\)' "$work/ui-moved.log" || { tail_of "$work/ui-moved.log" 8; fail "the old exact tape's divergence did not name its tick and the click counter"; }
pass "negative control: the old exact tape on the moved button is refused, naming $(grep -Eo 'tick [0-9]+ \(ui\.clicks' "$work/ui-moved.log" | head -n 1)"
unknown="$project/scenarios/builtin/bare_ui_unknown_target.scenario.json"
sed -e 's/"late_button"/"no_such_button"/' -e 's/c3e1b8d4-6a52-4f07-9b1d-2e84a5f60c93/c3e1b8d4-6a52-4f07-9b1d-2e84a5f60c94/' "$project/scenarios/builtin/bare_ui_targets.scenario.json" > "$unknown"
engine --script "$cli" -- run --scenario=bare_ui_unknown_target --output="$work/ui-unknown" > "$work/ui-unknown.log" 2>&1 && unknown_ran=1 || unknown_ran=0
rm -f "$unknown"
[[ "$unknown_ran" == 0 ]] || fail "a run clicked a UI target the host does not know"
python3 - "$work/ui-unknown/result.json" <<'PY' || fail "the unknown target's failure did not name the target"
import json, sys
errors = json.load(open(sys.argv[1]))["result"]["errors"]
assert errors and all("no_such_button" in e for e in errors), errors
PY
pass "negative control: a UI target the host does not know fails the run, naming it"

fi
if want_section 5c; then
# 5c. The workbench: its contract runs on the real workbench scene and the bare project's host (layout, library, a recipe run and
# its UI cost, then arm, record real key events, stop from a hotkey, replay the take exactly, save it, verify it in a fresh process).
engine --script "$cli" -- workbench --smoke --full --scenario=bare_walk --door-scenario=bare_menu --pointer-scenario=bare_pointer --edge-scenario=bare_jump --keys-scenario=bare_pointer_keys --output="$work/workbench" > "$work/workbench.log" 2>&1 || { grep -E '^FAIL' "$work/workbench.log" >&2; tail_of "$work/workbench.log" 8; fail "workbench contract"; }
clean "$work/workbench.log" || { grep -E "$error_pattern" "$work/workbench.log" | head -n 6 >&2; fail "workbench contract printed an error or a leak"; }
checks="$(sed -n 's/^WORKBENCH_SMOKE \([0-9][0-9]*\) passed, 0 failed.*/\1/p' "$work/workbench.log" | tail -n 1)"
[[ -n "$checks" && "$checks" -gt 0 && -s "$work/workbench/tape.json" && -s "$work/workbench/pointer_tape.json" ]] || { tail_of "$work/workbench.log" 6; fail "workbench contract reported no clean check count or kept no take"; }
tests_run=$((tests_run + checks)); printf 'ok   workbench contract: %s checks\n' "$checks"
fi
if want_section 5c2; then
# 5c2. The short smoke a buyer runs first (no --full): it must skip the 60 s take-limit flow and keep its take.
engine --script "$cli" -- workbench --smoke --scenario=bare_walk --door-scenario=bare_menu --pointer-scenario=bare_pointer --output="$work/workbench-short" > "$work/workbench-short.log" 2>&1 || { grep -E '^FAIL' "$work/workbench-short.log" >&2; tail_of "$work/workbench-short.log" 8; fail "short workbench smoke"; }
clean "$work/workbench-short.log" || fail "short workbench smoke printed an error or a leak"
short_checks="$(sed -n 's/^WORKBENCH_SMOKE \([0-9][0-9]*\) passed, 0 failed.*/\1/p' "$work/workbench-short.log" | tail -n 1)"
[[ -n "$short_checks" && "$short_checks" -gt 0 && "$short_checks" -lt "$checks" && -s "$work/workbench-short/tape.json" && ! -e "$work/workbench-short/capped_tape.json" ]] || { tail_of "$work/workbench-short.log" 6; fail "the short smoke ran the take-limit flow or reported no clean check count"; }
tests_run=$((tests_run + short_checks)); printf 'ok   workbench short smoke: %s checks (full: %s)\n' "$short_checks" "$checks"
fi
if want_section 5c2b; then
# 5c2b. The interface scale never reaches the game: the same smoke at a forced ui_scale of 1 and of 2 saves the same takes, equal
# apart from the time, uuid and hash fields that name the moment of recording.
scaled="$work/scaled"
for ui_scale in 1 2; do
  rm -rf "$scaled-$ui_scale"; mkdir -p "$scaled-$ui_scale/addons"
  cp -R tests/bare_project/. "$scaled-$ui_scale/"; cp -R addons/gateri_replay "$scaled-$ui_scale/addons/gateri_replay"
  sed -i "s#^proof/artifact_root=.*#&\nworkbench/ui_scale=$ui_scale#" "$scaled-$ui_scale/project.godot"
  for pass_number in 1 2; do timeout 300 "$GODOT" --headless --path "$scaled-$ui_scale" --editor --quit > "$work/scaled-import.log" 2>&1 || fail "editor import of the ui_scale project"; done
  timeout 180 "$GODOT" --headless --fixed-fps 60 --path "$scaled-$ui_scale" --script "$cli" -- workbench --smoke --scenario=bare_walk --door-scenario=bare_menu --pointer-scenario=bare_pointer --output="$scaled-$ui_scale/out" > "$work/scaled-$ui_scale.log" 2>&1 || { grep -E '^FAIL' "$work/scaled-$ui_scale.log" >&2; fail "workbench smoke at ui_scale $ui_scale"; }
done
python3 - "$scaled-1/out" "$scaled-2/out" <<'PY' || fail "a take recorded at ui_scale 2 differs from the one at ui_scale 1"
import json, sys
volatile = {"recorded_utc", "uuid", "tape_hash"}
def strip(x):
    if isinstance(x, dict):
        return {k: strip(v) for k, v in x.items() if k not in volatile}
    return [strip(v) for v in x] if isinstance(x, list) else x
for name in ("tape.json", "pointer_tape.json"):
    a, b = (json.load(open(f"{d}/{name}")) for d in sys.argv[1:3])
    if strip(a) != strip(b):
        sys.exit(1)
PY
tests_run=$((tests_run + 1)); printf 'ok   takes recorded at ui_scale 1 and 2 are equal\n'
# 5c2b2. The workbench UI automation (tools/ui_audit.sh): measured fit at 1280x720, scale 1 and 1.5, with and without stand-in Pro
# panels (nothing cropped, outside the window, overlapping or blank), the command registry, and the real flows driven through the buttons,
# with a planted defect for each kind of finding. The stills lane (`tools/ui_audit.sh --stills <dir>`, Xvfb) is run by hand.
GODOT="$GODOT" tools/ui_audit.sh > "$work/ui-audit.log" 2>&1 || { grep -E '^(FAIL|ok)' "$work/ui-audit.log" | tail -n 6 >&2; fail "workbench UI audit"; }
ui_checks="$(sed -n 's/^UI_AUDIT tests_run=\([0-9][0-9]*\) failed=0.*/\1/p' "$work/ui-audit.log" | tail -n 1)"
[[ -n "$ui_checks" && "$ui_checks" -gt 0 ]] || { tail_of "$work/ui-audit.log" 6; fail "workbench UI audit reported no clean check count"; }
tests_run=$((tests_run + ui_checks)); printf 'ok   workbench UI audit: %s checks\n' "$ui_checks"
fi
if want_section 5c2c; then
# 5c2c. Every shipped scene and resource is what the editor writes: loading each .tres and .tscn of the addon and saving it back
# changes nothing (the editor rewrites a non-canonical file the first time anyone saves a scene that uses it).
resave="$work/resave"
mkdir -p "$resave/addons"
cp -R tests/bare_project/. "$resave/"; cp -R addons/gateri_replay "$resave/addons/gateri_replay"; cp tools/resave_addon.gd "$resave/resave_addon.gd"
for pass_number in 1 2; do timeout 300 "$GODOT" --headless --path "$resave" --editor --quit > "$work/resave-import.log" 2>&1 || fail "editor import before the canonical resave"; done
timeout 180 "$GODOT" --headless --path "$resave" --script res://resave_addon.gd > "$work/resave.log" 2>&1 || { tail_of "$work/resave.log" 6; fail "canonical resave could not load or save a shipped file"; }
diff -r -x "*.import" addons/gateri_replay "$resave/addons/gateri_replay" > "$work/resave.diff" || { head -n 20 "$work/resave.diff" >&2; fail "a shipped .tres or .tscn is not canonical: the editor would rewrite it (resave it with tools/resave_addon.gd)"; }
tests_run=$((tests_run + 1)); printf 'ok   every shipped .tres and .tscn is canonical under a resave\n'
fi
if want_section 5c3; then
# 5c3. The smoke on a host that is not the bare one: it overrides the quick actions, binds a game action to a workbench key (a true
# conflict the workbench reports) and moves the record and stop keys. Every check asserts its own fixture, so none may fail on it.
other="$work/other-host"
mkdir -p "$other" && cp -R "$project/." "$other/"
cat > "$other/host/OtherHost.gd" <<'GD'
extends BareHost


func workbench_quick_actions(_actor: Dictionary) -> Array[Dictionary]:
	return []
GD
printf '[gd_scene format=3]\n\n[ext_resource type="Script" path="res://host/OtherHost.gd" id="1_host"]\n\n[node name="OtherHost" type="Node"]\nscript = ExtResource("1_host")\n' > "$other/host/OtherHost.tscn"
sed -i -e 's#^host_scene=.*#host_scene="res://host/OtherHost.tscn"#' -e 's#^proof/artifact_root=.*#&\nworkbench/key_record=4194336\nworkbench/key_stop=4194335#' "$other/project.godot"
printf '\n[input]\n\ngame_pause={\n"deadzone": 0.2,\n"events": [Object(InputEventKey,"resource_local_to_scene":false,"resource_name":"","device":-1,"window_id":0,"alt_pressed":false,"shift_pressed":false,"ctrl_pressed":false,"meta_pressed":false,"pressed":false,"keycode":0,"physical_keycode":4194336,"key_label":0,"unicode":0,"location":0,"echo":false,"script":null)]\n}\n' >> "$other/project.godot"
timeout 180 "$GODOT" --headless --fixed-fps 60 --path "$other" --script "$cli" -- workbench --smoke --scenario=bare_walk --door-scenario=bare_menu --pointer-scenario=bare_pointer --output="$work/workbench-other" > "$work/workbench-other.log" 2>&1 || { grep -E '^FAIL' "$work/workbench-other.log" >&2; tail_of "$work/workbench-other.log" 8; fail "workbench smoke on a host with its own quick actions and a key conflict"; }
grep -q 'also uses it' "$work/workbench-other.log" || fail "the smoke on the conflicting host did not report the host's own key conflict"
other_checks="$(sed -n 's/^WORKBENCH_SMOKE \([0-9][0-9]*\) passed, 0 failed.*/\1/p' "$work/workbench-other.log" | tail -n 1)"
[[ -n "$other_checks" && "$other_checks" -gt 0 ]] || { tail_of "$work/workbench-other.log" 6; fail "the smoke on the conflicting host reported no clean check count"; }
tests_run=$((tests_run + other_checks)); printf 'ok   workbench smoke on a host with its own quick actions and a bound workbench key: %s checks\n' "$other_checks"
fi
if want_section 5c4; then
# 5c4. A game with its own project theme (a large font, restyled buttons): the workbench is a tool window and must not inherit it.
# The smoke asserts the workbench's own font size and that its bars fit the window.
themed="$work/themed"
mkdir -p "$themed" && cp -R "$project/." "$themed/"
printf '[gd_resource type="Theme" format=3]\n\n[sub_resource type="StyleBoxFlat" id="Big"]\ncontent_margin_left = 40.0\ncontent_margin_right = 40.0\ncontent_margin_top = 30.0\ncontent_margin_bottom = 30.0\n\n[resource]\ndefault_font_size = 48\nButton/font_sizes/font_size = 48\nButton/styles/normal = SubResource("Big")\nLabel/font_sizes/font_size = 48\n' > "$themed/game_theme.tres"
printf '\n[gui]\n\ntheme/custom="res://game_theme.tres"\n' >> "$themed/project.godot"
timeout 180 "$GODOT" --headless --fixed-fps 60 --path "$themed" --script "$cli" -- workbench --smoke --scenario=bare_walk --door-scenario=bare_menu --pointer-scenario=bare_pointer --output="$work/workbench-themed" > "$work/workbench-themed.log" 2>&1 || { grep -E '^FAIL' "$work/workbench-themed.log" >&2; tail_of "$work/workbench-themed.log" 8; fail "workbench smoke in a project with a large custom theme"; }
clean "$work/workbench-themed.log" || fail "workbench smoke with a project theme printed an error or a leak"
themed_checks="$(sed -n 's/^WORKBENCH_SMOKE \([0-9][0-9]*\) passed, 0 failed.*/\1/p' "$work/workbench-themed.log" | tail -n 1)"
[[ -n "$themed_checks" && "$themed_checks" -gt 0 ]] || { tail_of "$work/workbench-themed.log" 6; fail "the themed workbench smoke reported no clean check count"; }
tests_run=$((tests_run + themed_checks)); printf 'ok   workbench smoke under a project theme with a 48 pt font: %s checks\n' "$themed_checks"
# 5c'. No host scene yet: the first hour of a new buyer. The workbench opens with its one message, Record refuses by naming the
# setting, and nothing prints a script error (a part that read the missing host used to).
nohost="$work/nohost"
mkdir -p "$nohost" && cp -R "$project/." "$nohost/" && sed -i '/^host_scene=/d' "$nohost/project.godot"
if grep -q '^host_scene=' "$nohost/project.godot"; then fail "the no-host project still names a host scene"; fi
timeout 180 "$GODOT" --headless --fixed-fps 60 --path "$nohost" --script "$cli" -- workbench --smoke > "$work/workbench-nohost.log" 2>&1 || { grep -E '^FAIL' "$work/workbench-nohost.log" >&2; tail_of "$work/workbench-nohost.log" 8; fail "workbench with no host scene"; }
grep -vE 'WORKBENCH ERROR .*host_scene' "$work/workbench-nohost.log" > "$work/workbench-nohost.filtered.log"
clean "$work/workbench-nohost.filtered.log" || { grep -E "$error_pattern" "$work/workbench-nohost.filtered.log" | head -n 6 >&2; fail "workbench with no host scene printed a script error"; }
nohost_checks="$(sed -n 's/^WORKBENCH_SMOKE \([0-9][0-9]*\) passed, 0 failed.*/\1/p' "$work/workbench-nohost.log" | tail -n 1)"
[[ -n "$nohost_checks" && "$nohost_checks" -gt 0 ]] || { tail_of "$work/workbench-nohost.log" 6; fail "the no-host workbench reported no clean check count"; }
tests_run=$((tests_run + nohost_checks)); printf 'ok   workbench with no host scene: %s checks\n' "$nohost_checks"
engine --script "$cli" -- verify "$work/workbench/tape.json" > "$work/workbench-verify.log" 2>&1 || { tail_of "$work/workbench-verify.log"; fail "verify of the workbench's take"; }
clean "$work/workbench-verify.log" || fail "verify of the workbench's take printed an error"
pass "workbench: the take verifies exactly from the command line"
fi
if want_section 5c4; then
# 5c4. The edge take: a recorded take of a CharacterBody3D that jumps on `is_action_just_pressed()` and cuts the jump on
# `is_action_just_released()` (the smoke recorded it from key events between two physics steps, replayed it in the process and had a fresh
# process verify it). Here it verifies again from the command line, replays at two physics steps a frame (the replay delivers each
# recorded press at the tail of the step before it, so every step of a frame gets its own), and is refused when the adapter applies a
# recorded press inside the step it describes: the one-step-late replay of the engine's edge stamp.
[[ -s "$work/workbench/edge_tape.json" ]] || fail "the workbench smoke kept no edge take"
engine --script "$cli" -- verify "$work/workbench/edge_tape.json" > "$work/edge-verify.log" 2>&1 || { tail_of "$work/edge-verify.log"; fail "verify of the workbench's edge take"; }
clean "$work/edge-verify.log" || fail "verify of the workbench's edge take printed an error"
timeout 180 "$GODOT" --headless --fixed-fps 30 --path "$project" --script "$cli" -- replay "$work/workbench/edge_tape.json" > "$work/edge-two-steps.log" 2>&1 || { tail_of "$work/edge-two-steps.log"; fail "the edge take did not replay exactly at two physics steps a frame"; }
clean "$work/edge-two-steps.log" || fail "the edge take's replay at two steps a frame printed an error"
pass "workbench: the edge take verifies exactly, and replays exactly at one and at two physics steps a frame"
adapter="$project/addons/gateri_replay/host/GateriInputMapActorAdapter.gd"
sed -i '/^func applies_consumed_intent_between_ticks/,+1 s/return true/return false/' "$adapter"
grep -A1 '^func applies_consumed_intent_between_ticks' "$adapter" | grep -q 'return false' || fail "the late-edge mutant was not planted"
if engine --script "$cli" -- verify "$work/workbench/edge_tape.json" > "$work/edge-late.log" 2>&1; then fail "verify passed an edge take replayed with its presses applied a step late"; fi
grep -Eq 'diverged at tick [0-9]+ \(jumper\.vy: expected' "$work/edge-late.log" || { tail_of "$work/edge-late.log" 8; fail "the late edge's divergence did not name its tick and field"; }
sed -i '/^func applies_consumed_intent_between_ticks/,+1 s/return false/return true/' "$adapter"
pass "negative control: an edge take replayed one step late is refused, naming $(grep -Eo 'tick [0-9]+ \(jumper\.vy' "$work/edge-late.log" | head -n 1)"
engine --script "$cli" -- verify "$work/workbench/pointer_tape.json" > "$work/workbench-pointer-verify.log" 2>&1 || { tail_of "$work/workbench-pointer-verify.log"; fail "verify of the workbench's pointer take"; }
clean "$work/workbench-pointer-verify.log" || fail "verify of the workbench's pointer take printed an error"
engine --script "$cli" -- verify "$work/workbench/capped_tape.json" > "$work/workbench-capped-verify.log" 2>&1 || { tail_of "$work/workbench-capped-verify.log"; fail "verify of the workbench's capped take"; }
clean "$work/workbench-capped-verify.log" || fail "verify of the workbench's capped take printed an error"
pass "workbench: the take capped at 60 s verifies exactly in a fresh process"
# The cap is the live recording's only: a run longer than 60 s records, replays exactly and verifies.
engine --script "$cli" -- run --scenario=bare_long_walk --verify-exact --output="$work/run-long" > "$work/run-long.log" 2>&1 || { tail_of "$work/run-long.log"; fail "run of a scenario longer than 60 s"; }
grep -q '^SCENARIO_RUN completed .*exact=true' "$work/run-long.log" || fail "the long run did not end completed and exact"
python3 -c 'import json,sys; sys.exit(0 if json.load(open(sys.argv[1]))["result"]["ticks"] > 3600 else 1)' "$work/run-long/result.json" || fail "the long run did not exceed 3600 ticks"
engine --script "$cli" -- verify "$work/run-long/tape.json" > "$work/run-long-verify.log" 2>&1 || { tail_of "$work/run-long-verify.log"; fail "verify of a tape longer than 60 s"; }
pass "a run longer than 60 s is not capped: it records, replays and verifies exactly"
if BARE_BUTTON_SHIFT=40 engine --script "$cli" -- verify "$work/workbench/pointer_tape.json" > "$work/workbench-pointer-moved.log" 2>&1; then fail "verify passed a recorded pointer take replayed on a host whose button moved"; fi
grep -Eq 'diverged at tick [0-9]+ \(ui\.clicks: expected 1, got 0\)' "$work/workbench-pointer-moved.log" || { tail_of "$work/workbench-pointer-moved.log" 8; fail "the moved button's divergence from the recorded pointer take did not name its tick and counter"; }
pass "workbench: the pointer take, recorded through the door, verifies exactly and refuses a moved button"

fi
if want_section 5x; then
# 5x. A seed is behaviour. The digest of a run is what it did (checkpoints, outcome, clock) and never the scenario that asked for it:
# the soak's digest held the scenario's content hash, which a seed changes whatever it does, so 25 distinct digests said only that the
# seed reached the document. A seeded walker (`bare_seeded_walk`) draws its sideways step from the seed: two seeds must give two
# behaviours and one seed twice the same. An unseeded scenario under two seeds must give one behaviour, which shows the digest
# does not carry the document's hash.
seeded_run() { # <scenario slug> <seed> <output name>
  python3 - "$project/scenarios/builtin/$1.scenario.json" "$2" "$3" "$project/scenarios/builtin" <<'PY'
import json, sys, uuid
source, seed, name, folder = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4]
document = json.load(open(source))
document["seed"] = seed
document["uuid"] = str(uuid.uuid5(uuid.NAMESPACE_URL, "seed-check/" + name))
document["name"] = name
json.dump(document, open("%s/%s.scenario.json" % (folder, name), "w"), indent="\t")
PY
  engine --script "$cli" -- run --scenario="$3" --verify-exact --output="$work/seed-$3" > "$work/seed-$3.log" 2>&1 || { tail_of "$work/seed-$3.log"; rm -f "$project/scenarios/builtin/$3.scenario.json"; fail "seed check run $3"; }
  rm -f "$project/scenarios/builtin/$3.scenario.json"
  grep -q '^SCENARIO_RUN completed .*exact=true' "$work/seed-$3.log" || fail "seed check run $3 did not end completed and exact"
  python3 - "$work/seed-$3/tape.json" <<'PY'
import hashlib, json, sys
tape = json.load(open(sys.argv[1]))
kept = {key: tape[key] for key in ("checkpoint_states", "outcome", "clock_segments")}
print(hashlib.sha256(json.dumps(kept, sort_keys=True).encode()).hexdigest())
PY
}
seed_a="$(seeded_run bare_seeded_walk 11 seeded_11)"; seed_b="$(seeded_run bare_seeded_walk 12 seeded_12)"; seed_a2="$(seeded_run bare_seeded_walk 11 seeded_11_again)"
plain_a="$(seeded_run bare_walk 11 plain_11)"; plain_b="$(seeded_run bare_walk 12 plain_12)"
for digest in "$seed_a" "$seed_b" "$seed_a2" "$plain_a" "$plain_b"; do [[ "${#digest}" -eq 64 ]] || fail "seed check produced no digest"; done
[[ "$seed_a" == "$seed_a2" ]] || fail "one seed twice gave two behaviours ($seed_a, $seed_a2)"
[[ "$seed_a" != "$seed_b" ]] || fail "two seeds gave one behaviour: the seed does not reach the game"
[[ "$plain_a" == "$plain_b" ]] || fail "a scenario that ignores its seed gave two digests: the digest carries the scenario, not what it did"
pass "seed: seeds 11 and 12 behave differently (${seed_a:0:12}, ${seed_b:0:12}), one seed twice the same, and an unseeded scenario the same under both"

fi
if want_section 5y; then
# 5y. A long live take (the 60 s limit lifted as Pro lifts it): memory grows by bytes a tick, at most twice the tape's own; the frame that
# closes it costs milliseconds; it replays exactly here and verifies in a fresh process; the replay and the verify leave nothing behind.
# Three minutes fits the box; `engine --script res://long_take_test.gd -- 36000` is the ten minute take.
engine --script res://long_take_test.gd -- 10800 > "$work/long-take.log" 2>&1 || { grep -E '^FAIL' "$work/long-take.log" >&2; tail_of "$work/long-take.log" 20; fail "long take"; }
clean "$work/long-take.log" || { grep -E "$error_pattern" "$work/long-take.log" | head -n 6 >&2; fail "long take printed an error or a leak"; }
long_take="$(sed -n 's/^LONG_TAKE \([0-9][0-9]*\) passed, 0 failed.*/\1/p' "$work/long-take.log" | tail -n 1)"
[[ -n "$long_take" && "$long_take" -gt 0 ]] || { tail_of "$work/long-take.log" 6; fail "long take reported no clean assertion count"; }
tests_run=$((tests_run + long_take)); printf 'ok   long take: %s assertions (%s)\n' "$long_take" "$(grep '^LONG_TAKE ticks=' "$work/long-take.log" | cut -d' ' -f2-)"

fi
if want_section 6; then
# 6. Negative controls. A host that moves 0.1 percent faster is the planted mutant: the tape must name the tick and the field.
sed -i 's/const SPEED := 2.0$/const SPEED := 2.002/' "$project/host/BareAdapter.gd"
grep -q 'SPEED := 2.002' "$project/host/BareAdapter.gd" || fail "the mutant was not planted"
if engine --script "$cli" -- verify "$work/run-a/tape.json" > "$work/verify-mutant.log" 2>&1; then fail "verify passed a tape replayed on a mutated host"; fi
grep -Eq 'diverged at tick [0-9]+ \(walker\.x: expected' "$work/verify-mutant.log" || { tail_of "$work/verify-mutant.log" 8; fail "the mutated host's divergence did not name its tick and field"; }
pass "negative control: the mutated host is refused, naming $(grep -Eo 'tick [0-9]+ \(walker\.x' "$work/verify-mutant.log" | head -n 1)"
if engine --script "$cli" -- verify "$work/workbench/tape.json" > "$work/verify-workbench-mutant.log" 2>&1; then fail "verify passed a workbench take replayed on a mutated host"; fi
grep -Eq 'diverged at tick [0-9]+ \(walker\.x: expected' "$work/verify-workbench-mutant.log" || { tail_of "$work/verify-workbench-mutant.log" 8; fail "the mutated host's divergence from the workbench take did not name its tick and field"; }
pass "negative control: the mutated host is refused on the workbench's take too"
sed -i 's/const SPEED := 2.002$/const SPEED := 2.0/' "$project/host/BareAdapter.gd"
# A tape whose envelope is version 2 or 5 is refused before any child starts (exit 2): the envelope is version 4 (3 still loads) and 5 is a future one.
for version in 2 5; do
  python3 - "$work/run-a/tape.json" "$work/envelope-$version.json" "$version" <<'PY'
import json, sys
tape = json.load(open(sys.argv[1]))
tape["envelope_version"] = int(sys.argv[3])
json.dump(tape, open(sys.argv[2], "w"))
PY
  code=0; engine --script "$cli" -- verify "$work/envelope-$version.json" > "$work/envelope-$version.log" 2>&1 || code=$?
  [[ $code -eq 2 ]] || fail "a tape with envelope $version was not refused (exit $code)"
  grep -q 'SCENARIO_VERIFY refused' "$work/envelope-$version.log" || fail "the refusal of envelope $version did not say so"
  pass "negative control: a tape with envelope $version is refused (exit 2)"
done
# A project that was never imported has no class cache: the command line says so in one line and exits 2, not a wall of parse errors.
fresh="$work/never-imported"
mkdir -p "$fresh"
cp -R "$project/." "$fresh/"
rm -rf "$fresh/.godot"
code=0; timeout 180 "$GODOT" --headless --fixed-fps 60 --path "$fresh" --script "$cli" -- judge > "$work/never-imported.log" 2>&1 || code=$?
[[ $code -eq 2 ]] || { tail_of "$work/never-imported.log" 8; fail "the command line on a never-imported project did not exit 2 (exit $code)"; }
grep -q -- '--import' "$work/never-imported.log" || fail "the never-imported refusal did not name the --import step"
! grep -Eq 'Parse Error|SCRIPT ERROR' "$work/never-imported.log" || fail "the never-imported refusal printed parse errors"
pass "negative control: the command line on a never-imported project exits 2 with the import step"
# A class cache left by an older addon holds the first class and not the newest one: the same one-line refusal, not parse errors.
stale="$work/stale-cache"
mkdir -p "$stale"
cp -R "$project/." "$stale/"
cache="$stale/.godot/global_script_class_cache.cfg"
[[ -f "$cache" ]] && grep -q 'GateriScenarioViewport' "$cache" || fail "the stale-cache control found no class cache to age"
sed -i 's/"class": &"GateriScenarioViewport"/"class": \&"GateriScenarioViewportOld"/' "$cache"
! grep -q '&"GateriScenarioViewport"' "$cache" || fail "the stale-cache control did not age the class cache"
code=0; timeout 180 "$GODOT" --headless --fixed-fps 60 --path "$stale" --script "$cli" -- judge > "$work/stale-cache.log" 2>&1 || code=$?
[[ $code -eq 2 ]] || { tail_of "$work/stale-cache.log" 8; fail "the command line on an older class cache did not exit 2 (exit $code)"; }
grep -q -- '--import' "$work/stale-cache.log" && ! grep -Eq 'Parse Error|SCRIPT ERROR' "$work/stale-cache.log" || fail "the older-cache refusal did not name the import step or printed parse errors"
pass "negative control: the command line on a class cache without the newest class exits 2 with the import step"

fi
if want_section 6a2; then
# 6a2. Hostile input (tools/hostile_input.sh): damaged tapes and scenario documents, odd paths and output folders, a full disk, two
# editors on one store, a host that fails in each hook. Each case must end in a one-line refusal and a non-zero exit.
source tools/hostile_input.sh

fi
if want_section 6b; then
# 6b. The Scenarios dock's model: the real `run` and `replay` routes as child engines, the verdict reader's fail-closed table, cancel,
# timeout, streaming and the session file. It runs in a project that holds the addon and the test's own folder.
dock="$work/dock"
mkdir -p "$dock/addons" "$dock/editor_model"
cp -R tests/bare_project/. "$dock/"
cp -R addons/gateri_replay "$dock/addons/gateri_replay"
cp -R tests/editor_model/. "$dock/editor_model/"
timeout 300 "$GODOT" --headless --path "$dock" --import > "$work/dock-import.log" 2>&1 || { tail_of "$work/dock-import.log"; fail "dock project import"; }
timeout 600 "$GODOT" --headless --fixed-fps 60 --path "$dock" --script res://editor_model/editor_model_test.gd > "$work/dock.log" 2>&1 || { grep -E '^FAIL' "$work/dock.log" | head -n 8 >&2; tail_of "$work/dock.log" 10; fail "the Scenarios dock model contract"; }
clean "$work/dock.log" || { grep -E "$error_pattern" "$work/dock.log" | head -n 6 >&2; fail "the dock model contract printed an error or a leak"; }
dock_assertions="$(sed -n 's/^GATERI_EDITOR_MODEL \([0-9][0-9]*\) passed, 0 failed.*/\1/p' "$work/dock.log" | tail -n 1)"
[[ -n "$dock_assertions" && "$dock_assertions" -gt 0 ]] || { tail_of "$work/dock.log" 6; fail "the dock model contract reported no clean assertion count"; }
tests_run=$((tests_run + dock_assertions)); printf 'ok   Scenarios dock model contract: %s assertions\n' "$dock_assertions"

fi
if want_section 7; then
# 7. Product hygiene: the plugin reports the release the changelog and the tag name, and no private-project term is in what ships.
changelog_version="$(sed -n 's/^## \([0-9][0-9.]*[-0-9A-Za-z.]*\).*/\1/p' CHANGELOG.md | head -n 1)"
plugin_version="$(sed -n 's/^version="\(.*\)"$/\1/p' addons/gateri_replay/plugin.cfg)"
[[ -n "$changelog_version" && "$changelog_version" == "$plugin_version" ]] || fail "plugin.cfg version '$plugin_version' is not the changelog's '$changelog_version'"
pass "plugin.cfg version equals the changelog's: $plugin_version"
# tools/private-terms.txt: terms of the studio's game (grep -E, case-insensitive, one a line); names alone miss domain wording.
# -I skips binary files: GNU grep 3.11 reads random bytes inside a PNG as text and reports a false match. Image metadata has its own scan.
# The public twin does not ship the term list (.release-exclude), so there the scan is skipped and the dev repo's check holds it.
if [[ -f tools/private-terms.txt ]]; then
if grep -rIniEf tools/private-terms.txt addons docs README.md CHANGELOG.md tests > "$work/leaks.log" 2>&1; then head -n 6 "$work/leaks.log" >&2; fail "a private-project term is in shipped text"; fi
python3 tools/png_text_scan.py tools/private-terms.txt addons docs README.md CHANGELOG.md tests > "$work/png-leaks.log" 2>&1 || { head -n 6 "$work/png-leaks.log" >&2; fail "a private-project term is in a PNG text chunk"; }
pass "no private-project term in the shipped text or PNG metadata"
else
pass "private-term scan skipped: no tools/private-terms.txt (public tree)"
fi
fi
if want_section 8; then
# 8. The release zips: the addon zip holds the addon, licence and docs and not the GdUnit bridge, the bridge is its own zip with its
# licence, and the addon zip unpacked into a project without GdUnit4 imports and starts the editor with no error.
# The builder refuses a PILOT: marker in anything it ships (the pilot's own placeholders in the changelog and docs are still in the
# tree), so the lane builds from a copy with those lines removed, and proves in further copies that a marker is refused.
zipsrc="$work/zipsrc"; mkdir -p "$zipsrc"
git ls-files -z addons docs examples LICENSE CHANGELOG.md | xargs -0 cp --parents -t "$zipsrc"
grep -rl 'PILOT:' "$zipsrc" 2>/dev/null | while read -r f; do sed -i '/PILOT:/d' "$f"; done
python3 tools/build-addon-zip --root "$zipsrc" --out "$work/release" > "$work/zip.log" 2>&1 || { tail_of "$work/zip.log"; fail "tools/build-addon-zip"; }
for planted in LICENSE CHANGELOG.md examples/ui_pointer/project.godot docs/START_GUIDE.md; do
  rm -rf "$work/zipbad"; mkdir -p "$work/zipbad"; cp -R "$zipsrc/." "$work/zipbad/"
  printf '\n<!-- PILOT: planted -->\n' >> "$work/zipbad/$planted"
  code=0; python3 tools/build-addon-zip --root "$work/zipbad" --out "$work/zipbad-out" > "$work/zipbad.log" 2>&1 || code=$?
  [[ $code -ne 0 ]] && grep -q "PILOT: marker is left in $planted" "$work/zipbad.log" || { tail_of "$work/zipbad.log"; fail "a PILOT marker in $planted was not refused by the builder"; }
done
pass "negative control: a PILOT marker in the licence, changelog, an example or a doc is refused by the zip builder"
addon_zip="$(ls "$work"/release/gateri-replay-[0-9]*.zip)"; bridge_zip="$(ls "$work"/release/gateri-replay-gdunit-*.zip)"
python3 - "$addon_zip" "$bridge_zip" <<'PY' || fail "release zip file list"
import sys, zipfile
addon = set(zipfile.ZipFile(sys.argv[1]).namelist()); bridge = set(zipfile.ZipFile(sys.argv[2]).namelist())
need = {"addons/gateri_replay/plugin.cfg", "addons/gateri_replay/LICENSE.md", "LICENSE", "docs/FORMATS.md", "docs/START_GUIDE.md",
        "examples/inputmap_quickstart/project.godot", "examples/nondeterministic/project.godot", "examples/ui_pointer/project.godot", "examples/run.sh"}
assert need <= addon, sorted(need - addon)
assert not [n for n in addon if "gateri_replay_gdunit" in n], "the GdUnit bridge is inside the addon zip"
assert "addons/gateri_replay_gdunit/LICENSE.md" in bridge and "addons/gateri_replay_gdunit/README.md" in bridge
assert all(n.startswith("addons/gateri_replay_gdunit/") for n in bridge), "the bridge zip holds something else"
PY
pass "release zips: file lists, GdUnit bridge kept out of the addon zip"
# The repository is private and a buyer holds only the zip, so every relative link and image in a shipped page must resolve to a file in it.
python3 tools/zip_link_check.py "$addon_zip" || fail "a relative link or image in a shipped page does not resolve inside the addon zip"
pass "shipped pages: every relative link and image resolves inside the addon zip"
# Negative control: the same zip with one page that links to a file and an image the zip does not hold must fail the link check.
python3 - "$addon_zip" "$work/zip-broken-link.zip" <<'PY' || fail "could not build the broken-link zip"
import sys, zipfile
source = zipfile.ZipFile(sys.argv[1]); out = zipfile.ZipFile(sys.argv[2], "w")
for item in source.infolist():
    data = source.read(item.filename)
    if item.filename.endswith("CHANGELOG.md"):
        data += b"\n![gone](docs/images/not-in-the-zip.png) [gone](docs/not-in-the-zip.md)\n"
    out.writestr(item, data)
out.close()
PY
code=0; python3 tools/zip_link_check.py "$work/zip-broken-link.zip" > "$work/zip-broken-link.log" 2>&1 || code=$?
[[ $code -ne 0 ]] && grep -q 'not-in-the-zip.png' "$work/zip-broken-link.log" || { tail_of "$work/zip-broken-link.log"; fail "a broken image link in the zip did not fail the link check"; }
pass "negative control: a broken image or page link in the zip fails the link check"
unzipped="$work/unzipped"; mkdir -p "$unzipped"; cp -R tests/bare_project/. "$unzipped/"
python3 -c 'import sys, zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])' "$addon_zip" "$unzipped"
timeout 300 "$GODOT" --headless --path "$unzipped" --import > "$work/zip-import.log" 2>&1 || { tail_of "$work/zip-import.log"; fail "addon zip project import"; }
timeout 300 "$GODOT" --headless --path "$unzipped" --editor --quit > "$work/zip-editor.log" 2>&1 || { tail_of "$work/zip-editor.log"; fail "addon zip project editor start"; }
clean "$work/zip-editor.log" || { grep -E "$error_pattern" "$work/zip-editor.log" | head -n 6 >&2; fail "the addon zip printed an error in a project without GdUnit4"; }
pass "addon zip unpacked into a project without GdUnit4: editor starts clean"

fi
printf 'tree-hash %s\n' "$(python3 tools/tree_hash.py --set addons/gateri_replay addons/gateri_replay_gdunit)"
[[ $tests_run -gt 0 ]] || { printf 'CHECK tests_run=0: nothing ran\n' >&2; exit 1; }
printf 'CHECK tests_run=%d failed=0\n' "$tests_run"
