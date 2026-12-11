extends SceneTree
## The toolkit's adapters leave nothing alive at exit when a game holds them by type. A script that names its own class inside
## a static function keeps that class's script alive past the engine's shutdown once another script holds the class by type
## (`resources still in use at exit`); check.sh fails this run on any such line in its log, so the assertions here only prove
## the adapters were really built and used.

var _passed := 0
var _failed := 0


func _initialize() -> void:
	var viewport := SubViewport.new()
	root.add_child(viewport)
	var adapter := ComposedPointerAdapter.new(&"player")
	adapter.set_viewport(viewport)
	_check(adapter.validate_setup({}).is_empty(), "a pointer adapter composed with an InputMap adapter validates")
	_check(adapter.channel_profile().has_channel(&"pointer"), "the composed adapter declares its pointer channel")
	adapter.dispose()
	_check(adapter.pointer_position() == Vector2.ZERO, "dispose leaves the cursor where a fresh adapter has it")
	viewport.free()
	print("ADAPTER_EXIT %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _check(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL %s" % label)
