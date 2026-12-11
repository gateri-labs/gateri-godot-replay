extends SceneTree
## `GateriScenarioReplayContract.state_hash` and `is_semantic_value` are one walk that validates and writes the canonical text.
## They must agree with the two-walk definition they replaced (`validate_semantic_value`, then `_canonical`, then sha256) on every
## value: a hash is an identity that tapes and checkpoints already carry. Pure functions; no scene is built.

var _passed := 0
var _failed := 0


func _initialize() -> void:
	var accepted: Array[Dictionary] = [
		{},
		{"a": 1, "b": 2.5, "c": true, "d": null, "e": "text", "f": &"name"},
		{"zeta": 1, "alpha": 2, "Mid": 3, "ä": 4, "b2": 5, "B": 6, "": 7},
		{&"sn": 1, "plain": 2},
		{"zero": 0.0, "neg_zero": -0.0, "tiny": 0.000000001, "grid": 0.123456789, "big": 123456.789, "neg": -1.000004},
		{"v2": Vector2(1.5, -0.0000001), "v3": Vector3(0.1, 0.2, 0.3), "q": Quaternion(0.0, 0.0, 0.0, 1.0)},
		{"basis": Basis.from_euler(Vector3(0.3, 0.4, 0.5)), "t3": Transform3D(Basis.IDENTITY, Vector3(1, 2, 3))},
		{"list": [1, [2.5, "x"], {"k": [Vector3.ZERO, {}]}], "empty": [], "nested": {"b": {"a": {"c": 1}}}},
		{"v2i": Vector2i(-3, 4), "v3i": Vector3i(1, 2, -3), "rect": Rect2(1.5, 2.5, 3.0, 4.0), "recti": Rect2i(1, 2, 3, 4)},
		{"t2": Transform2D(0.3, Vector2(1.0, -2.0)), "colour": Color(0.1, 0.2, 0.3, 0.4), "big": 9223372036854775807, "small": -9223372036854775808},
		{"quote": "a\"b\\c\nline", "key\"q": 1, "unicode": "é✓"},
	]
	for index in accepted.size():
		var state := accepted[index]
		_check(GateriScenarioReplayContract.state_hash(state) == _reference_hash(state), "accepted state %d hashes as the two-walk definition" % index)
		_check(GateriScenarioReplayContract.is_semantic_value(state), "accepted state %d is a semantic value" % index)
		_check(GateriScenarioReplayContract.validate_semantic_value(state).is_empty(), "accepted state %d validates with no message" % index)
	var rejected: Array[Dictionary] = [
		{"nan": NAN},
		{"inf": INF},
		{"deep": {"list": [1, {"x": -INF}]}},
		{"v2": Vector2(NAN, 0.0)},
		{"v3": Vector3(0.0, INF, 0.0)},
		{"q": Quaternion(0, 0, 0, 1) * 0.0 + Quaternion(NAN, 0, 0, 1)},
		{"basis": Basis(Vector3(INF, 0, 0), Vector3.UP, Vector3.BACK)},
		{"t3": Transform3D(Basis.IDENTITY, Vector3(0, NAN, 0))},
		{"rect": Rect2(0, 0, INF, 1)},
		{"t2": Transform2D(NAN, Vector2.ZERO)},
		{"colour": Color(NAN, 0, 0, 1)},
		{1: "an integer key"},
		{"node": Node.new()},
		{"callable": Callable()},
		{"color": PackedFloat32Array([1.0])},
		{"list": [Vector4.ONE]},
	]
	for index in rejected.size():
		var state := rejected[index]
		_check(GateriScenarioReplayContract.state_hash(state) == "", "rejected state %d has no hash" % index)
		_check(not GateriScenarioReplayContract.is_semantic_value(state), "rejected state %d is not a semantic value" % index)
		_check(not GateriScenarioReplayContract.validate_semantic_value(state).is_empty(), "rejected state %d still reports a message" % index)
		for value: Variant in state.values():
			if value is Node:
				(value as Node).free()
	# A tape's checkpoint hash is the same identity: a checkpoint recorded now equals the reference's.
	var tape := {"initial_tick": 0, "checkpoints": []}
	var checkpoint_state: Dictionary = accepted[7]
	var errors := GateriScenarioReplayContract.record_checkpoint(tape, 5, checkpoint_state)
	_check(errors.is_empty(), "a valid checkpoint records")
	_check(String((tape["checkpoints"] as Array)[0]["state_hash"]) == _reference_hash(checkpoint_state), "a recorded checkpoint carries the reference hash")
	var refused := GateriScenarioReplayContract.record_checkpoint(tape, 6, {"nan": NAN})
	_check(refused.size() == 1 and String(refused[0]).begins_with("Checkpoint state: "), "an invalid checkpoint is refused with the validator's message")
	# The tape's input index grows by one event per recorded input once it exists, and equals the index a rebuild makes.
	var recorded := GateriScenarioTape.create("rules", 7, {}, 60)
	var intent := {"move": Vector2(0, -1), "light_pressed": false}
	for tick in 3:
		recorded.record_intent_snapshot(tick, &"player", intent, tick * 16667, 0, &"physical")
	_check(recorded.input_count() == 3, "the index is built on first use")
	for tick in range(3, 8):
		var tick_errors := recorded.record_intent_snapshot(tick, &"player", intent, tick * 16667, 0, &"physical")
		_check(tick_errors.is_empty(), "input %d records" % tick)
	_check(recorded.record_intent_snapshot(2, &"player", intent, 0, 0, &"physical").size() > 0, "an out-of-order tick is refused")
	_check(recorded.record_intent_snapshot(9, &"player", {"bad": NAN}, 0, 0, &"physical").size() > 0, "a non-finite intent is refused")
	var grown: Array[Dictionary] = []
	for index in recorded.input_count():
		grown.append(recorded.input_at(index))
	recorded.record_external(9, &"marker", {})  # Dropping the index makes the next read rebuild it from the events.
	var rebuilt: Array[Dictionary] = []
	for index in recorded.input_count():
		rebuilt.append(recorded.input_at(index))
	_check(grown.size() == 8 and grown == rebuilt, "the grown index equals the rebuilt one")
	# Every 3D value type the contract accepts survives save and load: the tape's own JSON text, parsed again, hashes the same and validates.
	var spatial: Dictionary = {
		"q": Quaternion(Vector3(0.3, 0.4, 0.5).normalized(), 0.7),
		"basis": Basis.from_euler(Vector3(0.31, 0.42, 0.53)),
		"t3": Transform3D(Basis.from_euler(Vector3(0.1, 0.2, 0.3)), Vector3(1.25, -2.5, 3.125)),
		"v2": Vector2(0.1, 0.2), "v3": Vector3(0.1, 0.2, 0.3), "n": 7,
	}
	var spatial_tape := GateriScenarioTape.create("rules", 7, spatial, 60)
	var reloaded := GateriScenarioTape.from_dictionary(JSON.parse_string(JSON.stringify(spatial_tape.to_dictionary())) as Dictionary)
	var reloaded_state := reloaded.replay_tape["initial_state"] as Dictionary
	for key: String in spatial:
		_check(typeof(reloaded_state.get(key)) == typeof(spatial[key]) and reloaded_state.get(key) == spatial[key], "%s survives a save and load unchanged" % key)
	_check(GateriScenarioReplayContract.state_hash(reloaded_state) == GateriScenarioReplayContract.state_hash(spatial), "the reloaded 3D state hashes as recorded")
	_check(String(reloaded.replay_tape["initial_state_hash"]) == GateriScenarioReplayContract.state_hash(reloaded_state), "the reloaded tape's recorded initial hash equals its reloaded state")
	var v3_raw := spatial_tape.to_dictionary()
	v3_raw["envelope_version"] = 3
	_check(GateriScenarioTape.from_dictionary(v3_raw).envelope_version == 3, "an envelope 3 tape still parses")
	print("STATE_HASH %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


## The definition before the single walk: validate, then the canonical text, then sha256.
func _reference_hash(state: Dictionary) -> String:
	if not GateriScenarioReplayContract.validate_semantic_value(state).is_empty():
		return ""
	return GateriScenarioReplayContract._canonical(state).sha256_text()


func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL %s" % message)
