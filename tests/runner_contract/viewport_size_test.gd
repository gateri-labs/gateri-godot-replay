extends SceneTree
## The size a take was made at is part of it: how it is written, read, refused and resolved (`GateriScenarioViewport`). Plain
## documents and tapes; no scene is built.

var _passed := 0
var _failed := 0


func _initialize() -> void:
	_check(GateriScenarioViewport.parse([790, 503]) == Vector2i(790, 503), "a whole [w, h] is a size")
	_check(GateriScenarioViewport.parse([790.0, 503.0]) == Vector2i(790, 503), "whole floats from JSON are a size")
	for bad: Variant in [null, [], [1], [1, 2, 3], [0, 5], [5, -1], [790.5, 503], ["790", "503"], "790x503", {}, [GateriScenarioViewport.MAX_SIDE + 1, 5]]:
		_check(GateriScenarioViewport.parse(bad) == Vector2i.ZERO, "%s is no size" % JSON.stringify(bad))

	var document := GateriScenarioDocument.create("sized")
	_check(GateriScenarioViewport.of_document(document) == Vector2i.ZERO, "a document names no size until told one")
	GateriScenarioViewport.set_document_size(document, Vector2i(790, 503))
	_check(GateriScenarioViewport.of_document(document) == Vector2i(790, 503), "a document keeps the size set on it")
	var reloaded := GateriScenarioDocument.from_dictionary(JSON.parse_string(JSON.stringify(document.to_dictionary())) as Dictionary)
	_check(GateriScenarioViewport.of_document(reloaded) == Vector2i(790, 503), "the size survives a save and load")
	_check(reloaded.validate() == GateriScenarioDocument.create("sized").validate(), "the size option adds no validation error")

	var tape := GateriScenarioTape.create("rules", 7, {}, 60)
	_check(GateriScenarioViewport.of_tape(tape) == Vector2i.ZERO, "a tape that never said keeps no size")
	GateriScenarioViewport.stamp(tape.provenance, Vector2i(790, 503))
	_check(GateriScenarioViewport.of_tape(tape) == Vector2i(790, 503), "a stamped tape reads back its size")
	var tape_again := GateriScenarioTape.from_dictionary(JSON.parse_string(JSON.stringify(tape.to_dictionary())) as Dictionary)
	_check(GateriScenarioViewport.of_tape(tape_again) == Vector2i(790, 503), "the size survives the tape's save and load")

	var host_size := Vector2i(960, 540)
	_check(GateriScenarioViewport.resolve(null, null, host_size) == host_size, "no tape and no document: the host's declared size")
	_check(GateriScenarioViewport.resolve(document, null, host_size) == Vector2i(790, 503), "a document's size beats the host's")
	_check(GateriScenarioViewport.resolve(document, tape, host_size) == Vector2i(790, 503), "tape and document that agree resolve to that size")
	_check(GateriScenarioViewport.resolve(GateriScenarioDocument.create("plain"), tape, host_size) == Vector2i(790, 503), "a tape's size beats the host's")
	_check(GateriScenarioViewport.refusal(document, tape) == "", "tape and document that agree are not refused")
	_check(GateriScenarioViewport.refusal(GateriScenarioDocument.create("plain"), tape) == "", "a document with no size and a tape with one are not refused")

	var other := GateriScenarioDocument.create("other")
	GateriScenarioViewport.set_document_size(other, Vector2i(640, 360))
	var mismatch := GateriScenarioViewport.refusal(other, tape)
	_check(mismatch.contains("790x503") and mismatch.contains("640x360"), "a tape and a scenario that disagree are refused, naming both sizes (%s)" % mismatch)

	var broken_tape := GateriScenarioTape.create("rules", 7, {}, 60)
	broken_tape.provenance["viewport"] = [0, 0]
	_check(GateriScenarioViewport.refusal(null, broken_tape).contains("not a size"), "a tape holding a non-size is refused")
	var broken_document := GateriScenarioDocument.create("broken")
	broken_document.stage["options"] = {"viewport": "wide"}
	_check(GateriScenarioViewport.refusal(broken_document, null).contains("not a size"), "a document holding a non-size is refused")
	print("VIEWPORT_SIZE %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL %s" % message)
