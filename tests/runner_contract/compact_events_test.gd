extends SceneTree
## A take held as packed columns (`GateriScenarioTape.record_compactly`, `GateriScenarioCompactEvents`) is the take the dictionary
## route made: the same file, the same hashes, the same refusals, the same answers from every reader, and a fraction of the memory.
## Two tapes are fed the same ticks, one each way, and compared. Pure objects; no scene is built.

const TICKS := 600
const SEGMENT := {"id": 0, "start_tick": 0, "start_gameplay_us": 0, "physics_ticks_per_second": 60, "engine_time_scale": 1.0,
		"tick_gameplay_us": 16667, "gameplay_scale": 1.0}

var _passed := 0
var _failed := 0


func _initialize() -> void:
	var plain := _tape(false)
	var compact := _tape(true)
	_feed(plain, 0, TICKS)
	_feed(compact, 0, TICKS)
	_same_tape(plain, compact, "a take of %d ticks, two actors, a mid-take clock segment and an actor command" % TICKS)
	_streamed_readers_agree()
	_compact_take_streams_what_the_whole_take_says(plain, compact)
	_refusals()
	_snapshot_is_a_copy(compact)
	_extends_a_loaded_tape()
	_memory()
	print("COMPACT_EVENTS %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


## A compact take of more than one window (256 events) with inputs, a clock segment, an actor command and checkpoints: the hash the
## windowed reader streams is the hash of the dictionary take, the file `write_json` streams is the bytes of `to_dictionary()`, and the
## file loads and validates clean. The two paths frame dictionaries and arrays by hand, so one byte of drift would make every compact
## take fail its own hash on load.
func _compact_take_streams_what_the_whole_take_says(plain: GateriScenarioTape, compact: GateriScenarioTape) -> void:
	_check(compact.input_count() > 256 and compact.external_events().size() > 0, "the compact take is longer than one window and holds events that are not inputs (%d inputs)" % compact.input_count())
	var whole := plain.replay_tape
	var shell := whole.duplicate()
	shell.erase("events")
	var streamed := GateriScenarioReplayContract.streamed_tape_hash(shell, compact.feed_event_windows)
	_check(streamed == GateriScenarioReplayContract.tape_hash(whole) and not streamed.is_empty(), "the streamed hash of the compact take is the hash of the whole replay tape")
	_check(compact.tape_hash() == plain.tape_hash(), "and the take's own hash agrees")
	var written := "user://compact_stream_%d.tape.json" % OS.get_process_id()
	var file := FileAccess.open(written, FileAccess.WRITE)
	var bytes := compact.write_json(file)
	file.close()
	var text := FileAccess.get_file_as_string(written)
	var expected := JSON.stringify(compact.to_dictionary(), "\t", false, true)
	_check(text == expected and bytes == expected.to_utf8_buffer().size(), "write_json streams the bytes of stringify(to_dictionary()) and reports their count (%d of %d)" % [bytes, expected.to_utf8_buffer().size()])
	var loaded := GateriScenarioStore.new().load_tape(written)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(written))
	var back := loaded["tape"] as GateriScenarioTape
	_check((loaded["errors"] as PackedStringArray).is_empty() and back != null and back.tape_hash() == compact.tape_hash(), "the file loads, validates, and hashes as the take that wrote it")
	_check(JSON.stringify(back.to_dictionary(), "\t", false, true) == expected, "and writes the same bytes again")


func _tape(compactly: bool) -> GateriScenarioTape:
	var tape := GateriScenarioTape.create("", 7, {"walker": {"x": 0.0}, "other": {"x": 0.0}}, 60)
	tape.uuid = "00000000-0000-4000-8000-000000000001"
	tape.recorded_utc = "2000-01-01 00:00:00"
	if compactly:
		tape.record_compactly()
	return tape


## The intent of `tick` for `actor`: a held direction that changes now and then, a pulse on some ticks, a look vector that never
## repeats on one of the two actors (so one actor's intents are few and the other's are all different).
func _intent(tick: int, actor: String) -> Dictionary:
	if actor == "other":
		return {"look": {"vector": Vector2(float(tick) * 0.001, -float(tick) * 0.002)}, "fire": {"pulse": tick % 50 == 0}}
	return {"move": {"vector": Vector2(1.0, 0.0) if (tick / 100) % 2 == 0 else Vector2(-0.5, 0.5)}, "jump": {"held": tick % 200 > 150}}


func _feed(tape: GateriScenarioTape, from: int, to: int) -> void:
	for tick in range(from, to):
		if tick == 0:
			tape.record_clock_segment(0, SEGMENT)
		if tick == 300:
			var second := SEGMENT.duplicate()
			second["id"] = 1
			second["start_tick"] = 300
			second["start_gameplay_us"] = 300 * 16667
			second["engine_time_scale"] = 0.5
			tape.record_clock_segment(300, second)
		if tick == 450:
			tape.record_external(450, &"actor_command", {"actor_id": "other", "command": "reset", "arguments": {"x": 1}})
		for actor: String in ["walker", "other"]:
			tape.record_intent_snapshot(tick, StringName(actor), _intent(tick, actor), tick * 16667, 0 if tick < 300 else 1, &"physical" if tick % 3 != 0 else &"queued")
		if tick % 30 == 0:
			tape.record_checkpoint(tick, {"walker": {"x": float(tick) * 0.01}})


func _same_tape(plain: GateriScenarioTape, compact: GateriScenarioTape, label: String, externals := 3) -> void:
	var plain_file := JSON.stringify(plain.to_dictionary(), "\t", false, true)
	var compact_file := JSON.stringify(compact.to_dictionary(), "\t", false, true)
	_check(plain_file == compact_file, "%s: the written file is the same bytes" % label)
	_check(plain.tape_hash() == compact.tape_hash() and not plain.tape_hash().is_empty(), "%s: the tape hash is the same" % label)
	_check(plain.validate().is_empty() and compact.validate().is_empty(), "%s: both validate" % label)
	_check(plain.input_count() == compact.input_count(), "%s: the same input count (%d)" % [label, plain.input_count()])
	var same_inputs := true
	for index in plain.input_count():
		same_inputs = same_inputs and _equal(plain.input_at(index), compact.input_at(index))
	_check(same_inputs, "%s: every input reads back the same" % label)
	_check(compact.input_at(-1).is_empty() and compact.input_at(compact.input_count()).is_empty(), "%s: an input outside the take is empty" % label)
	_check(plain.last_tick() == compact.last_tick(), "%s: the same last tick" % label)
	_check(plain.gameplay_duration_us() == compact.gameplay_duration_us(), "%s: the same gameplay duration" % label)
	_check(_equal(plain.external_events(), compact.external_events()) and plain.external_events().size() == externals, "%s: the same %d external events" % [label, externals])
	for tick in [0, 299, 300, 450, 451, 99999]:
		_check(_equal(plain.externals_at_tick(tick), compact.externals_at_tick(tick)), "%s: the same externals at tick %d" % [label, tick])
	for tick in [0, 1, 150, 299, 300, 599, 600, 99999]:
		_check(plain.input_count_before_tick(tick) == compact.input_count_before_tick(tick), "%s: the same inputs before tick %d (%d)" % [label, tick, plain.input_count_before_tick(tick)])
	var plain_actors := Array(plain.input_actor_ids())
	var compact_actors := Array(compact.input_actor_ids())
	plain_actors.sort()
	compact_actors.sort()
	_check(plain_actors == compact_actors and plain_actors == ["other", "walker"], "%s: the same actors" % label)
	_check(plain.checkpoint_count() == compact.checkpoint_count(), "%s: the same checkpoints" % label)
	_check(plain.replay_header() == compact.replay_header() and plain.replay_initial_state() == compact.replay_initial_state(), "%s: the same header and initial state" % label)
	# The write goes out a window of events at a time and is the file the whole-dictionary route makes, byte for byte.
	var written := "user://compact_events_%d.tape.json" % OS.get_process_id()
	var store := GateriScenarioStore.new()
	_check((store.write_tape(compact, written) as PackedStringArray).is_empty() and FileAccess.get_file_as_string(written) == compact_file, "%s: the windowed write is the same bytes" % label)
	_check((store.write_tape(plain, written) as PackedStringArray).is_empty() and FileAccess.get_file_as_string(written) == plain_file, "%s: the dictionary tape's write is the same bytes" % label)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(written))
	var reloaded := GateriScenarioTape.from_dictionary(JSON.parse_string(compact_file) as Dictionary)
	_check(reloaded.input_count() == compact.input_count() and reloaded.tape_hash() == compact.tape_hash() and reloaded.validate().is_empty(), "%s: the file loads back as the same tape" % label)


## The readers that take a take's events a window at a time say what the whole-list readers say: the same hash, and the same
## refusal in the same words for a tape that is wrong in each way a tape can be, whatever the window.
func _streamed_readers_agree() -> void:
	var tape := _tape(false)
	_feed(tape, 0, 40)
	var whole := tape.replay_tape
	var shell := whole.duplicate()
	shell.erase("events")
	for size in [1, 2, 7, 1000]:
		var feed := func(sink: Callable) -> void:
			var events := whole["events"] as Array
			for at in range(0, events.size(), size):
				sink.call(events.slice(at, at + size))
		_check(GateriScenarioReplayContract.streamed_tape_hash(shell, feed) == GateriScenarioReplayContract.tape_hash(whole), "events fed %d at a time hash as the whole tape" % size)
		_check(GateriScenarioReplayContract.validate_streamed(shell, feed).is_empty(), "events fed %d at a time validate as the whole tape" % size)
	var flawed := whole.duplicate(true)
	var events := flawed["events"] as Array
	(events[3] as Dictionary)["tick"] = 0
	(events[9] as Dictionary)["sequence"] = 2
	(events[12] as Dictionary)["kind"] = "mystery"
	events[15] = "not an object"
	((events[20] as Dictionary)["payload"] as Dictionary)["actor_id"] = ""
	flawed["checkpoints"] = [{"tick": 5, "state_hash": "short"}, {"tick": 2, "state_hash": "short"}]
	var flawed_shell := flawed.duplicate()
	flawed_shell.erase("events")
	var expected := GateriScenarioReplayContract.validate_tape(flawed, "f".repeat(64))
	_check(expected.size() >= 7, "the flawed tape is refused for each of its flaws (%d refusals)" % expected.size())
	for size in [1, 4, 1000]:
		var flawed_feed := func(sink: Callable) -> void:
			for at in range(0, events.size(), size):
				sink.call(events.slice(at, at + size))
		_check(GateriScenarioReplayContract.validate_streamed(flawed_shell, flawed_feed, "f".repeat(64)) == expected, "the flawed tape is refused in the same words when its events are fed %d at a time" % size)
	var empty := _tape(true)
	var path := "user://compact_events_empty_%d.tape.json" % OS.get_process_id()
	var file := FileAccess.open(path, FileAccess.WRITE)
	empty.write_json(file)
	file.close()
	_check(FileAccess.get_file_as_string(path) == JSON.stringify(empty.to_dictionary(), "\t", false, true), "a take with no events writes the same bytes, its empty list included")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


## What each route refuses, it refuses in the same words, and nothing of a refused tick reaches the tape.
func _refusals() -> void:
	var plain := _tape(false)
	var compact := _tape(true)
	for tape: GateriScenarioTape in [plain, compact]:
		tape.record_intent_snapshot(10, &"walker", {"move": {"vector": Vector2.ONE}}, 1, 0, &"physical")
	var cases: Array[Dictionary] = [
		{"label": "an earlier tick", "tick": 9, "actor": &"walker", "intent": {"move": {"vector": Vector2.ONE}}},
		{"label": "no actor", "tick": 11, "actor": &"", "intent": {"move": {"vector": Vector2.ONE}}},
		{"label": "an empty snapshot", "tick": 11, "actor": &"walker", "intent": {}},
		{"label": "a NaN in the snapshot", "tick": 11, "actor": &"walker", "intent": {"move": {"vector": Vector2(NAN, 0.0)}}},
		{"label": "a value that is not semantic", "tick": 11, "actor": &"walker", "intent": {"move": Vector4.ONE}},
	]
	for case in cases:
		var plain_errors := plain.record_intent_snapshot(int(case["tick"]), case["actor"] as StringName, case["intent"] as Dictionary, 2, 0, &"physical")
		var compact_errors := compact.record_intent_snapshot(int(case["tick"]), case["actor"] as StringName, case["intent"] as Dictionary, 2, 0, &"physical")
		_check(not plain_errors.is_empty() and plain_errors == compact_errors, "refusing %s: the same message (%s)" % [case["label"], plain_errors[0] if not plain_errors.is_empty() else "none"])
	var plain_external := plain.record_external(11, &"", {})
	var compact_external := compact.record_external(11, &"", {})
	_check(not plain_external.is_empty() and plain_external == compact_external, "refusing an external event with no type: the same message")
	plain_external = plain.record_external(9, &"actor_command", {"actor_id": "walker"})
	compact_external = compact.record_external(9, &"actor_command", {"actor_id": "walker"})
	_check(not plain_external.is_empty() and plain_external == compact_external, "refusing an external event of an earlier tick: the same message")
	_check(plain.input_count() == 1 and compact.input_count() == 1 and plain.external_events().is_empty() and compact.external_events().is_empty(), "no refused tick reached either tape")
	for tape: GateriScenarioTape in [plain, compact]:
		tape.record_intent_snapshot(11, &"walker", {"move": {"vector": Vector2.ONE}}, 2, 0, &"physical")
	_check(plain.input_count() == 2 and compact.input_count() == 2 and plain.tape_hash() == compact.tape_hash(), "the take carries on after a refusal, with the sequence numbers unbroken")


## A whole-tape reader of a compact take gets a snapshot, and editing it changes nothing of the take.
func _snapshot_is_a_copy(compact: GateriScenarioTape) -> void:
	var before := compact.tape_hash()
	var view := compact.replay_tape
	_check((view["events"] as Array).size() == compact.input_count() + compact.external_events().size(), "the snapshot holds every event as a dictionary")
	(view["events"] as Array).clear()
	_check(compact.tape_hash() == before and compact.input_count() == 2 * TICKS, "emptying the snapshot's events leaves the take as it was")


## A branch extends a tape that was loaded from a file: its own events stay dictionaries, the new ones are compact, and the sequence
## numbers, the order check and the counts carry on across the join exactly as if every event had been a dictionary.
func _extends_a_loaded_tape() -> void:
	var source := _tape(false)
	_feed(source, 0, 300)
	var loaded_plain := GateriScenarioTape.from_dictionary(JSON.parse_string(JSON.stringify(source.to_dictionary(), "\t", false, true)) as Dictionary)
	var loaded_compact := GateriScenarioTape.from_dictionary(JSON.parse_string(JSON.stringify(source.to_dictionary(), "\t", false, true)) as Dictionary)
	loaded_compact.record_compactly()
	# The file's own hash no longer describes a tape that has grown (a branch clears it the same way).
	loaded_plain.persisted_tape_hash = ""
	loaded_compact.persisted_tape_hash = ""
	for tape: GateriScenarioTape in [loaded_plain, loaded_compact]:
		for tick in range(300, 360):
			for actor: String in ["walker", "other"]:
				tape.record_intent_snapshot(tick, StringName(actor), _intent(tick, actor), tick * 16667, 0, &"physical")
	_same_tape(loaded_plain, loaded_compact, "a loaded tape of 300 ticks extended by 60 compactly", 1)
	var early := loaded_compact.record_intent_snapshot(10, &"walker", _intent(10, "walker"), 1, 0, &"physical")
	_check(not early.is_empty(), "a tick before the loaded events' last is refused on the compact tail too")


## The point of it: a take costs bytes a tick, and what it costs is within twice what the tape weighs on disk.
func _memory() -> void:
	var ticks := 20000
	var before := OS.get_static_memory_usage()
	var plain := _tape(false)
	var plain_made := OS.get_static_memory_usage()
	for tick in ticks:
		plain.record_intent_snapshot(tick, &"walker", _intent(tick, "walker"), tick * 16667, 0, &"physical")
	var plain_bytes := OS.get_static_memory_usage() - plain_made
	var compact := _tape(true)
	var compact_made := OS.get_static_memory_usage()
	for tick in ticks:
		compact.record_intent_snapshot(tick, &"walker", _intent(tick, "walker"), tick * 16667, 0, &"physical")
	var compact_bytes := OS.get_static_memory_usage() - compact_made
	var disk_bytes := JSON.stringify(compact.to_dictionary(), "\t", false, true).length()
	print("COMPACT_EVENTS_MEMORY ticks=%d dictionary=%d B/tick compact=%d B/tick disk=%d B/tick" % [ticks, plain_bytes / ticks, compact_bytes / ticks, disk_bytes / ticks])
	_check(compact_bytes <= 2 * disk_bytes, "a take of %d ticks holds %d bytes, at most twice its %d on disk" % [ticks, compact_bytes, disk_bytes])
	_check(compact_bytes * 10 <= plain_bytes, "and at most a tenth of the %d the dictionary route held" % plain_bytes)
	_check(before >= 0, "memory was measured")


func _equal(left: Variant, right: Variant) -> bool:
	return var_to_bytes(left) == var_to_bytes(right)


func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL %s" % message)
