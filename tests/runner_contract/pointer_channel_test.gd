extends SceneTree
## The `POINTER` channel on plain nodes and plain documents, no host: the value's shape and snapping, the document's refusals,
## the order of the events the adapter pushes into a viewport, and the replay schema that carries the value. The whole round
## trip (a recipe, a tape, a fresh-process replay and a moved button) is the bare project's pointer scenario in check.sh.

const Schema := preload("res://addons/gateri_replay/core/GateriScenarioSchema.gd")

var _passed := 0
var _failed := 0


## Logs every event the viewport's GUI delivers to it, as one line each, in arrival order.
class Recorder extends Control:
	var lines: Array[String] = []

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseMotion:
			var motion := event as InputEventMouseMotion
			lines.append("motion %s rel=%s mask=%d vel=%s" % [motion.position, motion.relative, motion.button_mask, motion.velocity])
		elif event is InputEventMouseButton:
			var button := event as InputEventMouseButton
			lines.append("button %d %s at %s mask=%d dbl=%s" % [
				button.button_index, "down" if button.pressed else "up", button.position, button.button_mask, button.double_click,
			])


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_case_value_shape()
	_case_authored_errors()
	_case_document()
	_case_replay_schema()
	await _case_adapter_order()
	await _case_adapter_edges_wheel_and_reset()
	print("POINTER_CHANNEL %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _case_value_shape() -> void:
	var neutral := GateriPointerValue.neutral()
	_check(not neutral.has(GateriPointerValue.KEY_POSITION), "neutral has no position: the cursor stays where it is")
	_check(neutral == Schema.neutral_channel_value(Schema.ChannelKind.POINTER), "the schema's neutral value for a pointer channel is the value's")
	_check(Schema.channel_kind_name(Schema.ChannelKind.POINTER) == &"pointer", "the pointer kind has a name")
	var authored := GateriPointerValue.from_authored({"position": [30.4, 19.6], "buttons": 1.0, "wheel": [0, -2], "double": 1})
	_check(authored[GateriPointerValue.KEY_POSITION] == Vector2(30, 20), "an authored position snaps to whole logical pixels")
	_check(typeof(authored[GateriPointerValue.KEY_BUTTONS]) == TYPE_INT and authored[GateriPointerValue.KEY_BUTTONS] == 1, "an authored mask read from JSON is an integer")
	var first := GateriPointerValue.for_tick(authored, true, true)
	_check(first[GateriPointerValue.KEY_WHEEL] == Vector2(0, -2) and first[GateriPointerValue.KEY_DOUBLE] == 1, "a block's first tick carries its wheel and double click")
	var later := GateriPointerValue.for_tick(authored, false, true)
	_check(later[GateriPointerValue.KEY_WHEEL] == Vector2.ZERO and later[GateriPointerValue.KEY_DOUBLE] == 0 and later[GateriPointerValue.KEY_BUTTONS] == 1
			and later[GateriPointerValue.KEY_POSITION] == Vector2(30, 20), "later ticks hold the position and the mask, and drop the one-tick fields")
	_check(GateriPointerValue.for_tick(authored, false, false) == GateriPointerValue.neutral(), "a block that has ended is neutral")
	var without_position := GateriPointerValue.from_authored({"buttons": 1})
	_check(not GateriPointerValue.for_tick(without_position, true, true).has(GateriPointerValue.KEY_POSITION), "a block with no position leaves the cursor alone")
	var restored := GateriPointerValue.read({"position": [3.0, 4.0], "buttons": 1.0, "wheel": [0.0, 1.0]})
	_check(restored[GateriPointerValue.KEY_POSITION] == Vector2(3, 4) and typeof(restored[GateriPointerValue.KEY_BUTTONS]) == TYPE_INT, "a value read back as numbers becomes vectors and integers")
	_check(GateriPointerValue.mask_of(MOUSE_BUTTON_LEFT) == MOUSE_BUTTON_MASK_LEFT and GateriPointerValue.mask_of(MOUSE_BUTTON_MIDDLE) == MOUSE_BUTTON_MASK_MIDDLE
			and GateriPointerValue.mask_of(MOUSE_BUTTON_XBUTTON2) == MOUSE_BUTTON_MASK_MB_XBUTTON2, "a button index maps to the engine's mask bit")


func _case_authored_errors() -> void:
	_check(GateriPointerValue.authored_errors({"position": [10, 20], "buttons": 5, "edges": [{"button": 1, "pressed": true}]}, "b").is_empty(), "a well-formed pointer object has no errors")
	_check(_has("pointer must be an object", GateriPointerValue.authored_errors([1, 2], "b")), "a pointer that is not an object is refused")
	_check(_has("no field", GateriPointerValue.authored_errors({"pos": [1, 2]}, "b")), "an unknown pointer field is refused by name")
	_check(_has("position must be two finite numbers", GateriPointerValue.authored_errors({"position": [1]}, "b")), "a position of one number is refused")
	_check(_has("position must lie within", GateriPointerValue.authored_errors({"position": [99999, 0]}, "b")), "a position far outside the viewport is refused")
	_check(_has("whole notches", GateriPointerValue.authored_errors({"wheel": [0, 0.5]}, "b")), "a fractional wheel is refused")
	_check(_has("buttons is a mask", GateriPointerValue.authored_errors({"buttons": 8}, "b")), "a mask with a wheel bit is refused")
	_check(_has("double is a mask", GateriPointerValue.authored_errors({"double": -1}, "b")), "a negative double mask is refused")
	_check(_has("each pointer edge", GateriPointerValue.authored_errors({"edges": [{"button": 4, "pressed": true}]}, "b")), "an edge on a wheel button is refused")


func _case_document() -> void:
	var profile := GateriScenarioChannelProfile.new()
	profile.declare(&"pointer", Schema.ChannelKind.POINTER)
	profile.declare(&"move", Schema.ChannelKind.VECTOR2)
	profile.declare(&"jump", Schema.ChannelKind.PRESS_HOLD)
	var good := _document([_block(Schema.ACTION_SET_AXIS, {"channel": "pointer", "pointer": {"position": [5, 6], "buttons": 1}})], 2)
	_check(good.validate({&"player": profile}).is_empty(), "a pointer set_axis validates at runner_version 2: %s" % ", ".join(good.validate({&"player": profile})))
	var old := _document([_block(Schema.ACTION_SET_AXIS, {"channel": "pointer", "pointer": {"position": [5, 6]}})], 1)
	_check(_has("needs runner_version 2", old.validate({&"player": profile})), "a pointer block in a runner_version 1 document is refused, so an older runner never meets it")
	var vector_on_pointer := _document([_block(Schema.ACTION_SET_AXIS, {"channel": "pointer", "vector": [1, 0]})], 2)
	var errors := vector_on_pointer.validate({&"player": profile})
	_check(_has("takes a pointer object, not a vector", errors) and _has("requires a pointer object", errors), "a vector on a pointer channel is refused and a pointer object asked for")
	var pointer_on_vector := _document([_block(Schema.ACTION_SET_AXIS, {"channel": "move", "pointer": {"position": [1, 2]}, "vector": [0, 0]})], 2)
	_check(_has("only a pointer channel takes a pointer object", pointer_on_vector.validate({&"player": profile})), "a pointer object on a vector channel is refused")
	var tap := _document([_block(Schema.ACTION_TAP, {"channel": "pointer"})], 2)
	_check(_has("set with set_axis", tap.validate({&"player": profile})), "tap on a pointer channel is refused: a pointer is set, not pressed")
	var button_axis := _document([_block(Schema.ACTION_SET_AXIS, {"channel": "jump", "vector": [0, 0]})], 2)
	_check(_has("analog vector and pointer channels", button_axis.validate({&"player": profile})), "set_axis on a button channel is still refused")
	_check(_has("must be two finite numbers", _document([_block(Schema.ACTION_SET_AXIS, {"channel": "pointer", "pointer": {"position": ["a", 2]}})], 2).validate({&"player": profile})),
			"a pointer object's own errors are named")
	var omitted := GateriScenarioDocument.from_dictionary({"schema_version": 1})
	_check(omitted.runner_version == Schema.BASE_RUNNER_VERSION, "a document that omits runner_version still reads as 1, so its content hash is the one it had")
	_check(Schema.RUNNER_VERSION == 2 and Schema.POINTER_RUNNER_VERSION == 2, "this build provides runner version 2")
	var compiled := GateriScenarioCompiler.compile(good, {&"player": profile})
	_check(compiled.errors.is_empty(), "a pointer document compiles")
	var block := compiled.blocks_for(&"player")[0] as GateriScenarioCompiledBlock
	_check(block.channel_kind == Schema.ChannelKind.POINTER and block.pointer[GateriPointerValue.KEY_POSITION] == Vector2(5, 6) and block.label == "Point pointer (5, 6)",
			"the compiled block holds the runtime value and a readable label")


func _case_replay_schema() -> void:
	_check(GateriScenarioReplayContract.REPLAY_SCHEMA_VERSION == 3, "new tapes are replay schema 3")
	var tape := GateriScenarioReplayContract.create_tape("c".sha256_text(), 1, {})
	_check(int((tape["header"] as Dictionary)["replay_schema_version"]) == 3, "a created tape's header says replay schema 3")
	_check(GateriScenarioReplayContract.validate_tape(tape).is_empty(), "a schema 3 tape validates")
	for version in [1, 2]:
		var older := tape.duplicate(true)
		(older["header"] as Dictionary)["replay_schema_version"] = version
		_check(GateriScenarioReplayContract.validate_tape(older).is_empty(), "a schema %d tape is still read" % version)
	var newer := tape.duplicate(true)
	(newer["header"] as Dictionary)["replay_schema_version"] = 4
	_check(_has("schema version is incompatible", GateriScenarioReplayContract.validate_tape(newer)), "a schema 4 tape is refused: a reader refuses a generation it does not know")
	var packet := {"pointer": GateriPointerValue.read({"position": Vector2(3, 4), "buttons": 1, "edges": [{"button": 1, "pressed": true}]})}
	_check(GateriScenarioReplayContract.validate_semantic_value(packet).is_empty(), "a pointer value is a legal replay packet: only Vector2, integers and lists")


func _case_adapter_order() -> void:
	var rig := _rig()
	var sub := rig["viewport"] as SubViewport
	var recorder := rig["recorder"] as Recorder
	var adapter := GateriPointerActorAdapter.new(&"ui").set_viewport(sub)
	_check(adapter.validate_setup({}).is_empty() and GateriPointerActorAdapter.new(&"ui").validate_setup({}).size() == 1, "a pointer adapter without a viewport says so in validate_setup")
	adapter.apply_channel_state(adapter.channel_profile().neutral_state())
	_check(recorder.lines.is_empty(), "a neutral value before any position pushes nothing")
	adapter.apply_channel_state({&"pointer": {"position": Vector2(30, 20)}})
	_check(recorder.lines == ["motion (30.0, 20.0) rel=(0.0, 0.0) mask=0 vel=(0.0, 0.0)"], "the first position is one motion event, no relative motion, velocity zero")
	recorder.lines.clear()
	adapter.apply_channel_state({&"pointer": {"position": Vector2(30, 20), "buttons": 0}})
	_check(recorder.lines.is_empty(), "a position that did not move pushes nothing")
	adapter.apply_channel_state({&"pointer": {"buttons": 1}})
	_check(recorder.lines == ["button 1 down at (30.0, 20.0) mask=1 dbl=false"], "a value with no position presses where the cursor is")
	recorder.lines.clear()
	adapter.apply_channel_state({&"pointer": {"position": Vector2(45, 20), "buttons": 1}})
	_check(recorder.lines == ["motion (45.0, 20.0) rel=(15.0, 0.0) mask=1 vel=(0.0, 0.0)"], "a move carries the distance travelled as relative motion and the held mask (the engine starts a drag from relative)")
	recorder.lines.clear()
	adapter.apply_channel_state({&"pointer": {"position": Vector2(50, 22), "relative": Vector2(2, 1), "buttons": 3 | 4, "double": 4}})
	_check(recorder.lines == [
			"motion (50.0, 22.0) rel=(2.0, 1.0) mask=1 vel=(0.0, 0.0)",
			"button 2 down at (50.0, 22.0) mask=3 dbl=false",
			"button 3 down at (50.0, 22.0) mask=7 dbl=true",
		], "motion first with the mask held before the tick, then presses in ascending button index, a double click only where the mask names it, and an authored relative wins over the travel")
	recorder.lines.clear()
	adapter.apply_channel_state({&"pointer": {"buttons": 0}})
	_check(recorder.lines == [
			"button 1 up at (50.0, 22.0) mask=6 dbl=false",
			"button 2 up at (50.0, 22.0) mask=4 dbl=false",
			"button 3 up at (50.0, 22.0) mask=0 dbl=false",
		], "releases go in ascending button index too, and the cursor did not move home")
	_check(adapter.held_buttons() == 0 and adapter.pointer_position() == Vector2(50, 22), "the adapter reports what it last did")
	_free_rig(rig)


func _case_adapter_edges_wheel_and_reset() -> void:
	var rig := _rig()
	var sub := rig["viewport"] as SubViewport
	var recorder := rig["recorder"] as Recorder
	var adapter := GateriPointerActorAdapter.new(&"ui").set_viewport(sub)
	adapter.apply_channel_state({&"pointer": {"position": Vector2(10, 10)}})
	recorder.lines.clear()
	adapter.apply_channel_state({&"pointer": {"buttons": 0, "double": 1, "edges": [
			{"button": 1, "pressed": true}, {"button": 1, "pressed": false}, {"button": 1, "pressed": true}, {"button": 1, "pressed": false}]}})
	_check(recorder.lines == [
			"button 1 down at (10.0, 10.0) mask=1 dbl=true",
			"button 1 up at (10.0, 10.0) mask=0 dbl=false",
			"button 1 down at (10.0, 10.0) mask=1 dbl=true",
			"button 1 up at (10.0, 10.0) mask=0 dbl=false",
		], "edges replay in their order, so a double click inside one tick keeps both its presses")
	recorder.lines.clear()
	adapter.apply_channel_state({&"pointer": {"wheel": Vector2(1, -2)}})
	_check(recorder.lines == [
			"button 5 down at (10.0, 10.0) mask=0 dbl=false", "button 5 up at (10.0, 10.0) mask=0 dbl=false",
			"button 5 down at (10.0, 10.0) mask=0 dbl=false", "button 5 up at (10.0, 10.0) mask=0 dbl=false",
			"button 7 down at (10.0, 10.0) mask=0 dbl=false", "button 7 up at (10.0, 10.0) mask=0 dbl=false",
		], "the wheel is a press and a release a notch, vertical before horizontal, down is button 5 and right is button 7")
	recorder.lines.clear()
	adapter.apply_channel_state({&"pointer": {"buttons": 2}})
	adapter.administrative_reset()
	_check(recorder.lines == ["button 2 down at (10.0, 10.0) mask=2 dbl=false", "button 2 up at (10.0, 10.0) mask=0 dbl=false"], "a reset releases what the adapter pressed")
	var encoded := adapter.encode_channel_state({&"pointer": {"position": [3.6, 4.2], "buttons": 1.0}})
	_check((encoded[&"pointer"] as Dictionary)[GateriPointerValue.KEY_POSITION] == Vector2(4, 4) and typeof((encoded[&"pointer"] as Dictionary)[GateriPointerValue.KEY_BUTTONS]) == TYPE_INT,
			"the tape's packet is the value in its one shape: whole pixels, integer masks")
	var survivor := GateriPointerActorAdapter.new(&"ui").set_viewport(sub)
	survivor.apply_channel_state({&"pointer": {"position": Vector2(1, 1), "buttons": 1}})
	recorder.lines.clear()
	survivor.dispose()
	_check(recorder.lines == ["button 1 up at (1.0, 1.0) mask=0 dbl=false"], "disposal releases a held button into the viewport")
	_free_rig(rig)


func _rig() -> Dictionary:
	var sub := SubViewport.new()
	sub.size = Vector2i(320, 180)
	root.add_child(sub)
	var recorder := Recorder.new()
	recorder.size = Vector2(320, 180)
	sub.add_child(recorder)
	return {"viewport": sub, "recorder": recorder}


func _free_rig(rig: Dictionary) -> void:
	var sub := rig["viewport"] as SubViewport
	sub.get_parent().remove_child(sub)
	sub.free()


func _document(blocks: Array[Dictionary], runner_version: int) -> GateriScenarioDocument:
	var document := GateriScenarioDocument.create("Pointer lifecycle")
	document.runner_version = runner_version
	document.limits = {"max_duration_s": 3.0, "pre_roll_s": 0.0, "post_roll_s": 0.0}
	document.actors = [{
		"id": "player", "role": "player", "actor_kind": "player", "team": "player",
		"behavior": "scripted", "transform": {"position": [0.0, 1.0, 0.0], "yaw_deg": 0.0},
	}]
	document.tracks = [{"actor": "player", "blocks": blocks}]
	return document


func _block(kind: StringName, values: Dictionary = {}) -> Dictionary:
	var block := {"id": Schema.new_uuid(), "kind": String(kind)}
	for key: Variant in values.keys():
		block[key] = values[key]
	return block


func _has(text: String, errors: PackedStringArray) -> bool:
	for error: String in errors:
		if error.contains(text):
			return true
	return false


func _check(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
		print("PASS: %s" % label)
	else:
		_failed += 1
		printerr("FAIL: %s" % label)
