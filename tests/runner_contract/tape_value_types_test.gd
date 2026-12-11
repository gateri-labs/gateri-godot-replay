extends SceneTree
## Every value a game may keep in a checkpoint or an initial state survives a save and a reload with its type and its hash intact:
## integers beyond +/-2^53 (`RandomNumberGenerator.state`, `hash()`), the integer vectors and rectangles, the 2D transform and a
## colour. What the format cannot carry is refused with a message that names the type and says how to convert it.
##
## Three modes, so the reload is a fresh process (nothing of the writer's memory is left to hide a lossy file):
##   (no arguments)        in-process round trips and the refusals
##   --write <tape file>   save a tape whose state holds the hard values and print its checkpoint hash
##   --read <tape file>    load that file, require it valid and its checkpoint to hash as recorded

const INT64_MAX := 9223372036854775807
const INT64_MIN := -9223372036854775808

var _passed := 0
var _failed := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() == 2 and args[0] == "--write":
		_write(args[1])
	elif args.size() == 2 and args[0] == "--read":
		_read(args[1])
	else:
		_in_process()
	print("TAPE_VALUE_TYPES %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


## The values a deterministic game keeps. The RNG state is the one the engine produces, not a literal.
static func hard_state() -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	rng.randi()
	return {
		"rng_state": rng.state,
		"literal_rng_state": 2343518260280137770,
		"past_safe": 9007199254740993,
		"neg_past_safe": -9007199254740993,
		"safe_edge": 9007199254740992,
		"neg_safe_edge": -9007199254740992,
		"int64_max": INT64_MAX,
		"int64_min": INT64_MIN,
		"seed_hash": hash("level_3"),
		"small": 42,
		"list": [INT64_MAX, {"nested": INT64_MIN}],
		"v2i": Vector2i(-3, 4),
		"v3i": Vector3i(1, -2, 3),
		"rect": Rect2(1.5, -2.25, 30.0, 40.5),
		"recti": Rect2i(-1, 2, 30, 40),
		"t2": Transform2D(0.5, Vector2(1.5, 2.5)),
		"colour": Color(0.25, 0.5, 0.75, 0.5),
	}


func _tape_of(state: Dictionary) -> GateriScenarioTape:
	var tape := GateriScenarioTape.create("", 1, state)
	tape.record_clock_segment(0, {"id": 0, "start_tick": 0, "start_gameplay_us": 0, "physics_ticks_per_second": 60, "engine_time_scale": 1.0, "tick_gameplay_us": 16667, "gameplay_scale": 1.0})
	tape.record_checkpoint(10, state)
	return tape


func _write(path: String) -> void:
	var state := hard_state()
	var tape := _tape_of(state)
	_check(tape.validate().is_empty(), "write: the tape validates in the process that recorded it (%s)" % ", ".join(tape.validate()))
	var errors := GateriScenarioStore.new().write_tape(tape, path)
	_check(errors.is_empty(), "write: the tape file is written (%s)" % ", ".join(errors))


func _read(path: String) -> void:
	var loaded := GateriScenarioStore.new().load_tape(path)
	_check((loaded["errors"] as PackedStringArray).is_empty(), "read: the saved tape passes its own hashes in a fresh process (%s)" % ", ".join(loaded["errors"]))
	var tape := loaded["tape"] as GateriScenarioTape
	var expected := hard_state()
	_check(tape != null and tape.checkpoint_hash_at(10) == GateriScenarioTape.hash_state(expected), "read: the checkpoint hash equals the hash of the state the writer held")
	_check(tape != null and _same_values(tape.checkpoint_state_at(10), expected), "read: every value of the checkpoint state is the value that was saved, type and all")
	_check(tape != null and _same_values(tape.replay_tape["initial_state"] as Dictionary, expected), "read: every value of the initial state is the value that was saved, type and all")


func _in_process() -> void:
	var state := hard_state()
	var tape := _tape_of(state)
	var raw := JSON.parse_string(JSON.stringify(tape.to_dictionary(), "\t", false, true)) as Dictionary
	var back := GateriScenarioTape.from_dictionary(raw)
	_check(back.validate().is_empty(), "round trip: the reloaded tape validates (%s)" % ", ".join(back.validate()))
	_check(_same_values(back.checkpoint_state_at(10), state), "round trip: the checkpoint state reads back as it was written")
	for key: String in ["rng_state", "literal_rng_state", "past_safe", "neg_past_safe", "safe_edge", "neg_safe_edge", "int64_max", "int64_min", "seed_hash", "small"]:
		var one := {key: state[key]}
		var read := GateriScenarioTape.from_dictionary(JSON.parse_string(JSON.stringify(_tape_of(one).to_dictionary())) as Dictionary)
		_check(read.checkpoint_hash_at(10) == GateriScenarioTape.hash_state(one) and read.validate().is_empty(), "round trip: %s keeps its hash" % key)
		_check(read.checkpoint_state_at(10).get(key) == state[key] and typeof(read.checkpoint_state_at(10).get(key)) == TYPE_INT, "round trip: %s reads back the same integer" % key)
	# The file: a whole number inside the safe range stays a JSON number (every tape already on disk reads unchanged); one outside is text.
	var text := JSON.stringify(GateriScenarioTape._json_semantics({"a": 42, "b": 9007199254740992, "c": 9007199254740993, "d": INT64_MIN, "e": -9007199254740992}))
	_check('"a":{"__i":42}' in text.replace(" ", ""), "file: a small integer is still a JSON number")
	_check('"b":{"__i":9007199254740992}' in text.replace(" ", ""), "file: 2^53 is still a JSON number")
	_check('"c":{"__i":"9007199254740993"}' in text.replace(" ", ""), "file: 2^53 + 1 is written as text")
	_check('"d":{"__i":"-9223372036854775808"}' in text.replace(" ", ""), "file: the smallest 64-bit integer is written as text")
	_check('"e":{"__i":-9007199254740992}' in text.replace(" ", ""), "file: -2^53 is still a JSON number")
	# A tape from before this release that already lost the low bits: refused, naming the field, never re-hashed.
	var lost_errors := _errors_with_initial_state({"rng": {"__i": 2.343518260280138e18}})
	_check(_any_contains(lost_errors, "malformed tape value tag (__i)") and _any_contains(lost_errors, "rng"), "old tape: an integer already rounded to a float past 2^53 is refused, naming its field (%s)" % " | ".join(lost_errors))
	_check(not _any_contains(_errors_with_initial_state({"rng": {"__i": 42.0}}), "malformed"), "old tape: a whole number inside the safe range still reads, as every tape on disk has it")
	# One encoding for one value, and nothing else read as an integer.
	for payload: Variant in ["abc", "", "1.5", "+5", " 5", "05", "5", "-0", "9223372036854775808", "-9223372036854775809", "1e20", [1], null, true, {}]:
		_check(_any_contains(_errors_with_initial_state({"rng": {"__i": payload}}), "malformed tape value tag (__i)"), "hostile: __i %s is refused as a malformed tag" % JSON.stringify(payload))
	# The tags of the 2D types are malformed when their payload is the wrong shape, and never read past the end of a list.
	for tag: Dictionary in [{"__v2i": [1]}, {"__v2i": [1.5, 2]}, {"__v2i": ["a", "b"]}, {"__v3i": [1, 2]}, {"__v3i": [1, 2, 0.5]}, {"__r2": [1, 2, 3]}, {"__r2i": [1, 2, 3, 4.5]},
			{"__t2": [1, 2, 3, 4, 5]}, {"__c": [1, 2, 3]}, {"__c": null}, {"__c": "red"}]:
		_check(_any_contains(_errors_with_initial_state({"x": tag}), "malformed tape value tag (%s)" % String(tag.keys()[0])), "hostile: %s is refused as a malformed tag" % JSON.stringify(tag))
	# What the format does not carry is named, with the way to convert it.
	for case: Array in [[PackedFloat32Array([1.0]), "PackedFloat32Array", "Array"], [PackedInt32Array([1]), "PackedInt32Array", "Array"],
			[PackedVector2Array([Vector2.ONE]), "PackedVector2Array", "Array"], [PackedByteArray([1]), "PackedByteArray", "Array"],
			[Vector4(1, 2, 3, 4), "Vector4", "numbers"], [AABB(), "AABB", "numbers"], [Plane(), "Plane", "numbers"], [Projection.IDENTITY, "Projection", "numbers"],
			[NodePath("a"), "NodePath", "text"], [RID(), "RID", "integer"], [Callable(), "Callable", "Nodes"], [Signal(), "Signal", "Nodes"]]:
		var errors := GateriScenarioReplayContract.validate_semantic_value({"x": case[0]})
		_check(errors.size() == 1 and String(errors[0]).contains(String(case[1])) and String(errors[0]).contains(String(case[2])), "refusal: %s is named, with how to convert it (%s)" % [case[1], " | ".join(errors)])
		_check(GateriScenarioReplayContract.state_hash({"x": case[0]}) == "" and not GateriScenarioReplayContract.is_semantic_value({"x": case[0]}), "refusal: %s has no hash" % case[1])
	# The refusal is also what the checkpoint recorder reports (the take stops with the message rather than a silent unhashed state).
	var refused := _tape_of({}).record_checkpoint(11, {"packed": PackedFloat32Array([1.0])})
	_check(refused.size() == 1 and refused[0].contains("PackedFloat32Array"), "refusal: a checkpoint holding a packed array reports the type")
	# 2D values hash the way their engine value says: equal values hash equal, a changed component changes the hash.
	var base_hash := GateriScenarioReplayContract.state_hash({"v": Vector2i(1, 2), "r": Rect2(0, 0, 1, 1), "t": Transform2D(0.0, Vector2(1, 2)), "c": Color(1, 0, 0, 1)})
	_check(not base_hash.is_empty(), "hash: a state of 2D values has a hash")
	_check(base_hash != GateriScenarioReplayContract.state_hash({"v": Vector2i(1, 3), "r": Rect2(0, 0, 1, 1), "t": Transform2D(0.0, Vector2(1, 2)), "c": Color(1, 0, 0, 1)}), "hash: an integer vector component is part of the identity")
	_check(base_hash != GateriScenarioReplayContract.state_hash({"v": Vector2i(1, 2), "r": Rect2(0, 0, 1, 1), "t": Transform2D(0.0, Vector2(1, 2)), "c": Color(1, 0, 0, 0.5)}), "hash: a colour component is part of the identity")
	_check(GateriScenarioReplayContract.state_hash({"v": Vector2i(1, 2)}) != GateriScenarioReplayContract.state_hash({"v": Vector2(1, 2)}), "hash: Vector2i and Vector2 are different values")
	_check(GateriScenarioReplayContract.state_hash({"v": Rect2i(1, 2, 3, 4)}) != GateriScenarioReplayContract.state_hash({"v": Rect2(1, 2, 3, 4)}), "hash: Rect2i and Rect2 are different values")


## The messages a tape file holding `state` as its initial state is refused with (the file's persisted hash is the control tape's, so a
## hash message is always among them; the one under test is the tag message).
func _errors_with_initial_state(state: Dictionary) -> PackedStringArray:
	var raw := JSON.parse_string(JSON.stringify(_tape_of({}).to_dictionary())) as Dictionary
	(raw["replay"] as Dictionary)["initial_state"] = state
	return GateriScenarioTape.from_dictionary(raw).validate()


func _same_values(a: Variant, b: Variant) -> bool:
	if typeof(a) != typeof(b):
		return false
	if a is Dictionary:
		if (a as Dictionary).size() != (b as Dictionary).size():
			return false
		for key: Variant in (a as Dictionary).keys():
			if not (b as Dictionary).has(key) or not _same_values((a as Dictionary)[key], (b as Dictionary)[key]):
				return false
		return true
	if a is Array:
		if (a as Array).size() != (b as Array).size():
			return false
		for index in (a as Array).size():
			if not _same_values((a as Array)[index], (b as Array)[index]):
				return false
		return true
	if typeof(a) in [TYPE_FLOAT, TYPE_VECTOR2, TYPE_RECT2, TYPE_TRANSFORM2D, TYPE_COLOR]:
		return GateriScenarioTape.hash_state({"v": a}) == GateriScenarioTape.hash_state({"v": b})
	return a == b


func _any_contains(lines: PackedStringArray, needle: String) -> bool:
	for line: String in lines:
		if line.contains(needle):
			return true
	return false


func _check(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		print("FAIL ", label)
