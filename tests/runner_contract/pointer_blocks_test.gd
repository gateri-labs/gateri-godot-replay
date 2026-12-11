extends SceneTree
## The `point`, `click`, `drag` and `scroll` blocks on plain documents, no host: what a document may say, what the compiler lowers
## each block to (the settle tick before a UI target, the segments, their ticks), how a target resolves to pixels, and the schema
## 2 upgrade. The whole round trip (a recipe that names targets, its tape, a fresh-process replay, a moved button) is the bare
## project's UI-targets scenario in check.sh.

const Schema := preload("res://addons/gateri_replay/core/GateriScenarioSchema.gd")
const Blocks := preload("res://addons/gateri_replay/core/GateriPointerBlocks.gd")

var _passed := 0
var _failed := 0
var _profile := GateriScenarioChannelProfile.new()
var _next_id := 0


func _initialize() -> void:
	_profile.declare(&"pointer", Schema.ChannelKind.POINTER)
	_profile.declare(&"move", Schema.ChannelKind.VECTOR2)
	_run.call_deferred()


func _run() -> void:
	_case_schema_two()
	_case_validation()
	_case_lowering()
	_case_resolve()
	print("POINTER_BLOCKS %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _case_schema_two() -> void:
	_check(Schema.DOCUMENT_SCHEMA_VERSION == 2 and Schema.POINTER_BLOCKS_SCHEMA_VERSION == 2, "this build writes document schema 2")
	_check(Schema.MIN_SUPPORTED_DOCUMENT_VERSION == 1, "a schema 1 document is still read")
	for kind: StringName in [&"point", &"click", &"drag", &"scroll"]:
		_check(Schema.ACTION_KINDS.has(kind) and Schema.POINTER_BLOCKS.has(kind), "%s is an action kind" % kind)
	var old := _document([_block(&"click", {"channel": "pointer", "position": [5, 6]})], 1, 2)
	var errors := old.validate({&"player": _profile})
	_check(_has("needs document schema 2", errors) and _has("migrate()", errors), "a pointer block in a schema 1 document is refused, and the message names migrate()")
	var raw := old.to_dictionary()
	var upgraded_raw := GateriScenarioDocument.migrate(raw)
	_check(int(upgraded_raw["schema_version"]) == 2 and int(raw["schema_version"]) == 1, "migrate() returns a schema 2 copy and leaves its argument alone")
	var upgraded := GateriScenarioDocument.from_dictionary(upgraded_raw)
	_check(upgraded.validate({&"player": _profile}).is_empty(), "the migrated document validates: %s" % ", ".join(upgraded.validate({&"player": _profile})))
	_check(upgraded.content_hash() != old.content_hash(), "an upgrade is a different scenario to a tape bound to the old hash: the content hash covers the schema")
	var plain_one := _document([_block(&"wait", {"duration_s": 0.5})], 1, 1)
	_check(GateriScenarioDocument.migrate(plain_one.to_dictionary())["schema_version"] == 2, "a schema 1 document with no pointer block upgrades too")
	_check(plain_one.validate({&"player": _profile}).is_empty(), "and it validates as schema 1 as it always did")
	_check(int(GateriScenarioDocument.migrate({"schema_version": 7})["schema_version"]) == 7 and int(GateriScenarioDocument.migrate({"schema_version": 0})["schema_version"]) == 0,
			"a version this build does not know is returned as it came, for validate() to refuse")
	var no_pointer_runner := _document([_block(&"click", {"channel": "pointer", "position": [5, 6]})], 2, 1)
	_check(_has("needs runner_version 2", no_pointer_runner.validate({&"player": _profile})), "a pointer block in a runner_version 1 document is refused")


func _case_validation() -> void:
	var cases: Array[Array] = [
		[{"kind": "click", "channel": "pointer", "position": [5, 6]}, "", "a click at a fixed position"],
		[{"kind": "click", "channel": "pointer", "target": "ok_button", "offset": [0, 4], "count": 2, "button": 2, "hold_s": 0.1}, "", "a double right click on a target with an offset"],
		[{"kind": "point", "channel": "pointer", "target": "a", "duration_s": 0.5}, "", "a point that stays"],
		[{"kind": "drag", "channel": "pointer", "from_target": "a", "to_position": [9, 9], "duration_s": 0.3, "hold_s": 0.1}, "", "a drag from a target to a position"],
		[{"kind": "scroll", "channel": "pointer", "target": "a", "wheel": [0, -3]}, "", "a scroll"],
		[{"kind": "click", "channel": "pointer"}, "say where", "a click that says nowhere"],
		[{"kind": "click", "channel": "pointer", "target": "a", "position": [1, 2]}, "say where", "a click that says both a target and a position"],
		[{"kind": "click", "channel": "pointer", "target": "a/b"}, "never a node path", "a node path as a target"],
		[{"kind": "click", "channel": "pointer", "target": "../root"}, "never a node path", "a parent path as a target"],
		[{"kind": "click", "channel": "pointer", "position": [1, 2], "offset": [1, 1]}, "fixed position needs none", "an offset on a fixed position"],
		[{"kind": "click", "channel": "pointer", "position": [1]}, "position must be two finite numbers", "a position of one number"],
		[{"kind": "click", "channel": "pointer", "position": [99999, 0]}, "within", "a position far from the origin"],
		[{"kind": "click", "channel": "pointer", "target": "a", "offset": ["x", 1]}, "offset must be two finite numbers", "a text offset"],
		[{"kind": "click", "channel": "pointer", "position": [1, 2], "count": 3}, "double click", "a triple click"],
		[{"kind": "click", "channel": "pointer", "position": [1, 2], "button": 4}, "button is 1", "the wheel as the button"],
		[{"kind": "click", "channel": "pointer", "position": [1, 2], "hold_s": 0}, "hold_s must be inside", "a click held for no time"],
		[{"kind": "click", "channel": "pointer", "position": [1, 2], "parallel": true}, "sequential", "a parallel click"],
		[{"kind": "click", "channel": "pointer", "position": [1, 2], "vector": [1, 0]}, "takes no vector", "a vector on a click"],
		[{"kind": "click", "channel": "pointer", "position": [1, 2], "wheel": [0, 1]}, "only a scroll block takes wheel", "a wheel on a click"],
		[{"kind": "click", "channel": "move", "position": [1, 2]}, "not a pointer channel", "a click on a vector channel"],
		[{"kind": "click", "channel": "nope", "position": [1, 2]}, "not offered", "a click on a channel the adapter lacks"],
		[{"kind": "click", "position": [1, 2]}, "requires a channel", "a click with no channel"],
		[{"kind": "drag", "channel": "pointer", "from_target": "a"}, "to_target", "a drag with no destination"],
		[{"kind": "drag", "channel": "pointer", "to_target": "a"}, "from_target", "a drag with no origin"],
		[{"kind": "drag", "channel": "pointer", "from_target": "a", "to_target": "b", "duration_s": -1}, "duration_s must be inside", "a drag that takes negative time"],
		[{"kind": "scroll", "channel": "pointer", "target": "a"}, "needs wheel", "a scroll with no wheel"],
		[{"kind": "scroll", "channel": "pointer", "target": "a", "wheel": [0, 0.5]}, "whole notches", "a fractional scroll"],
		[{"kind": "scroll", "channel": "pointer", "target": "a", "wheel": [0, 0]}, "no notches", "a scroll of nothing"],
	]
	for entry in cases:
		var block := _block(StringName(entry[0]["kind"]), entry[0])
		var errors := _document([block], 2, 2).validate({&"player": _profile})
		if String(entry[1]).is_empty():
			_check(errors.is_empty(), "%s validates: %s" % [entry[2], ", ".join(errors)])
		else:
			_check(_has(String(entry[1]), errors), "%s is refused naming %s" % [entry[2], entry[1]])
	# Offline lint with no profile: the channel kind cannot be judged, everything else can.
	_check(_document([_block(&"click", {"channel": "pointer", "target": "a"})], 2, 2).validate().is_empty(), "with no adapter profile a click is judged on its own fields only")
	# `set_axis` on a pointer channel is unchanged by schema 2.
	var plain := _document([_block(&"set_axis", {"channel": "pointer", "pointer": {"position": [5, 6], "buttons": 1}})], 1, 2)
	_check(plain.validate({&"player": _profile}).is_empty(), "a schema 1 set_axis pointer block still validates")


func _case_lowering() -> void:
	var click := _compile([_block(&"click", {"id": "go", "channel": "pointer", "target": "ok"})])
	var names := _suffixes(click)
	_check(names == ["settle", "press", "release"], "a click on a target is a settle tick, a press and a release (got %s)" % [names])
	_check(click[0].duration_us == Schema.ONE_TICK_US and click[0].pointer == GateriPointerValue.neutral(), "the settle tick presses nothing and holds one tick")
	_check(click[1].pointer[GateriPointerValue.KEY_BUTTONS] == 1 and click[1].duration_us == 50_000 and String(click[1].anchor["target"]) == "ok",
			"the press holds the left button for the default 50 ms and names its target; it carries no position yet")
	_check(not click[1].pointer.has(GateriPointerValue.KEY_POSITION), "a target's position is resolved by the runner, not baked in")
	_check(click[2].pointer[GateriPointerValue.KEY_BUTTONS] == 0 and click[2].duration_us == Schema.ONE_TICK_US, "the release lasts exactly one tick, so the next block cannot swallow the edge")
	_check(click[0].kind == Schema.ACTION_SET_AXIS and click[0].source_kind == Schema.ACTION_CLICK and click[0].source_id == "go" and click[0].id == "go.0.settle",
			"each segment is a set_axis that remembers the block it came from")
	_check(click[0].channel == &"pointer" and click[0].channel_kind == Schema.ChannelKind.POINTER and click[0].index == 0, "and its channel, kind and block position")
	var fixed := _compile([_block(&"click", {"channel": "pointer", "position": [30.4, 19.6], "button": 2, "hold_s": 0.2})])
	_check(_suffixes(fixed) == ["press", "release"], "a click at a fixed position needs no settle tick")
	_check(fixed[0].pointer[GateriPointerValue.KEY_POSITION] == Vector2(30, 20) and fixed[0].pointer[GateriPointerValue.KEY_BUTTONS] == 2 and fixed[0].duration_us == 200_000
			and fixed[0].anchor.is_empty(), "its position is snapped into the segment, and the button and the hold are the author's")
	var double := _compile([_block(&"click", {"channel": "pointer", "position": [1, 1], "count": 2})])
	_check(_suffixes(double) == ["press", "release", "press", "release"], "a double click is two presses")
	_check(double[0].pointer[GateriPointerValue.KEY_DOUBLE] == 0 and double[2].pointer[GateriPointerValue.KEY_DOUBLE] == 1, "and only the second press is flagged as a double click")
	var drag := _compile([_block(&"drag", {"channel": "pointer", "from_target": "a", "to_target": "b", "duration_s": 0.5, "hold_s": 0.1})])
	_check(_suffixes(drag) == ["settle", "press", "sweep", "dwell", "release"], "a drag between targets: settle, press, sweep, dwell, release (got %s)" % [_suffixes(drag)])
	_check(drag[2].sweep and drag[2].duration_us == 500_000 and String(drag[2].anchor["target"]) == "a" and String(drag[2].anchor_to["target"]) == "b"
			and drag[2].pointer[GateriPointerValue.KEY_BUTTONS] == 1, "the sweep holds the button over the whole travel, from one end to the other")
	_check(drag[3].pointer[GateriPointerValue.KEY_BUTTONS] == 1 and String(drag[3].anchor["target"]) == "b" and drag[4].pointer[GateriPointerValue.KEY_BUTTONS] == 0,
			"the dwell holds at the destination and the release lets go there")
	var fixed_drag := _compile([_block(&"drag", {"channel": "pointer", "from_position": [10, 10], "to_position": [50, 10]})])
	_check(_suffixes(fixed_drag) == ["press", "sweep", "release"] and fixed_drag[1].sweep and fixed_drag[1].duration_us == 250_000, "a drag between positions has no settle tick, and sweeps in 250 ms by default")
	_check(fixed_drag[0].pointer[GateriPointerValue.KEY_POSITION] == Vector2(10, 10), "and presses where it starts")
	var scroll := _compile([_block(&"scroll", {"channel": "pointer", "target": "list", "wheel": [0, -3]})])
	_check(_suffixes(scroll) == ["settle", "wheel"] and scroll[1].pointer[GateriPointerValue.KEY_WHEEL] == Vector2(0, -3) and scroll[1].duration_us == Schema.ONE_TICK_US,
			"a scroll turns the wheel on one tick")
	var point := _compile([_block(&"point", {"channel": "pointer", "position": [4, 5]})])
	_check(_suffixes(point) == ["move"] and point[0].duration_us == Schema.ONE_TICK_US, "a point lasts one tick unless it says how long")
	var stay := _compile([_block(&"point", {"channel": "pointer", "position": [4, 5], "duration_s": 0.4})])
	_check(stay[0].duration_us == 400_000, "and `duration_s` makes it stay")
	var disabled := _compile([_block(&"click", {"channel": "pointer", "target": "ok", "disabled": true})])
	_check(disabled.size() == 3 and disabled.all(func(block: GateriScenarioCompiledBlock) -> bool: return block.disabled), "a disabled block disables every segment")
	var labelled := _compile([_block(&"drag", {"channel": "pointer", "from_target": "a", "to_position": [3, 4]})])
	_check(labelled[0].label == "Drag a to (3, 4): settle", "a segment's label names the block and its part: %s" % labelled[0].label)
	var program := _program([_block(&"click", {"channel": "pointer", "target": "ok"}), _block(&"wait", {"duration_s": 0.1})])
	_check(program.errors.is_empty() and program.blocks_for(&"player").size() == 4, "a pointer block and an ordinary one share a track: %s" % ", ".join(program.errors))
	_check(program.blocks_for(&"player")[3].index == 1, "a block keeps the position it has in the document, for messages")
	var bad := _program([_block(&"click", {"channel": "pointer"})], 2, 2)
	_check(not bad.errors.is_empty() and bad.blocks_for(&"player").is_empty(), "an invalid pointer block lowers to nothing, and the program is refused")


func _case_resolve() -> void:
	var rects := {&"ok": Rect2(10, 20, 100, 40), &"empty": Rect2(5, 5, 0, 0)}
	var finder := func(target: StringName) -> Rect2: return rects.get(target, Rect2())
	var fixed := Blocks.resolve({"target": "", "offset": Vector2.ZERO, "position": Vector2(7.6, 8.2)}, Callable())
	_check(bool(fixed["ok"]) and fixed["position"] == Vector2(8, 8), "a fixed position resolves to whole pixels with no host at all")
	var centre := Blocks.resolve({"target": "ok", "offset": Vector2(0, 3), "position": Vector2.ZERO}, finder)
	_check(bool(centre["ok"]) and centre["position"] == Vector2(60, 43), "a target resolves to the centre of its rect moved by the offset")
	var fraction := Blocks.resolve({"target": "ok", "offset": Vector2.ZERO, "position": Vector2.ZERO}, func(_target: StringName) -> Rect2: return Rect2(0, 0, 25, 11))
	_check(fraction["position"] == Vector2(13, 6), "a centre between pixels snaps to a whole one: (12.5, 5.5) is (13, 6)")
	var unknown := Blocks.resolve({"target": "nope", "offset": Vector2.ZERO, "position": Vector2.ZERO}, finder)
	_check(not bool(unknown["ok"]) and String(unknown["error"]).contains("nope") and String(unknown["error"]).contains("no rect"), "a name the host does not know is an error that names it")
	var empty := Blocks.resolve({"target": "empty", "offset": Vector2.ZERO, "position": Vector2.ZERO}, finder)
	_check(not bool(empty["ok"]), "a rect with no area, a control with no layout yet, is not a place to click")
	var screen := Rect2(0, 0, 320, 180)
	var inside := Blocks.resolve({"target": "ok", "offset": Vector2.ZERO, "position": Vector2.ZERO}, finder, screen)
	_check(bool(inside["ok"]) and inside["position"] == Vector2(60, 40), "a target inside the game viewport resolves as before")
	var off := Blocks.resolve({"target": "ok", "offset": Vector2(400, 0), "position": Vector2.ZERO}, finder, screen)
	_check(not bool(off["ok"]) and String(off["error"]).contains("outside the 320x180"), "a target the offset moves off the viewport is an error that names the size")
	var off_fixed := Blocks.resolve({"target": "", "offset": Vector2.ZERO, "position": Vector2(-5, 10)}, Callable(), screen)
	_check(not bool(off_fixed["ok"]), "a fixed position off the viewport is an error too: a click there reaches nothing")
	var nobody := Blocks.resolve({"target": "ok", "offset": Vector2.ZERO, "position": Vector2.ZERO}, Callable())
	_check(not bool(nobody["ok"]) and String(nobody["error"]).contains("ui_target_rect"), "a host that answers no targets is told which method to implement")


func _suffixes(blocks: Array) -> Array:
	var names: Array = []
	for block: GateriScenarioCompiledBlock in blocks:
		names.append(String(block.id).get_slice(".", 2))
	return names


func _compile(blocks: Array[Dictionary]) -> Array:
	var program := _program(blocks)
	_check(program.errors.is_empty(), "compiles: %s" % ", ".join(program.errors))
	return program.blocks_for(&"player")


func _program(blocks: Array[Dictionary], schema := 2, runner := 2) -> GateriScenarioProgram:
	return GateriScenarioCompiler.compile(_document(blocks, schema, runner), {&"player": _profile})


func _document(blocks: Array[Dictionary], schema: int, runner: int) -> GateriScenarioDocument:
	var document := GateriScenarioDocument.create("pointer blocks")
	document.uuid = Schema.new_uuid()
	document.schema_version = schema
	document.runner_version = runner
	document.limits = {"max_duration_s": 10.0, "pre_roll_s": 0.0, "post_roll_s": 0.0}
	document.actors = [{
		"id": "player", "role": "player", "actor_kind": "player", "team": "player",
		"behavior": "scripted", "transform": {"position": [0.0, 1.0, 0.0], "yaw_deg": 0.0},
	}]
	document.tracks = [{"actor": "player", "blocks": blocks}]
	return document


func _block(kind: StringName, values: Dictionary = {}) -> Dictionary:
	_next_id += 1
	var block := {"id": String(values["id"]) if values.has("id") else "block_%d" % _next_id, "kind": String(kind)}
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
