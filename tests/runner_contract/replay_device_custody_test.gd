extends SceneTree
## A replayed take owns the actions its adapter is bound to against every device of the operator, not only a pad: a key or a mouse button
## bound to the action reaches `Input` in the same window (the engine updates the action state from the event before any node sees it,
## core/input/input.cpp `_parse_input_event_impl`, 4.7.2), so without custody a live press is a press the take never recorded.
## Plain engine nodes and the InputMap adapter.

const LEFT := &"device_probe_left"
const RIGHT := &"device_probe_right"

var _passed := 0
var _failed := 0


class Probe extends Node:
	var reads: Array = []

	func _physics_process(_delta: float) -> void:
		reads.append([Input.is_action_just_pressed(LEFT), Input.is_action_pressed(LEFT), Input.is_action_just_released(LEFT)])


class Tail extends Node:
	var adapter: GateriInputMapActorAdapter
	var tick := 0
	var neutral_only := false

	func _init() -> void:
		process_physics_priority = 500

	func _physics_process(_delta: float) -> void:
		tick += 1
		var held := not neutral_only and tick + 1 >= 6 and tick + 1 < 14
		adapter.apply_intent_snapshot({&"move": {"vector": Vector2(-1.0 if held else 0.0, 0.0)}})


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for action: StringName in [LEFT, RIGHT]:
		InputMap.add_action(action, 0.3)
	var key := InputEventKey.new()
	key.physical_keycode = KEY_F13
	InputMap.action_add_event(LEFT, key)
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_RIGHT
	InputMap.action_add_event(LEFT, mouse)
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_X
	InputMap.action_add_event(LEFT, pad)
	var right := InputEventKey.new()
	right.physical_keycode = KEY_F14
	InputMap.action_add_event(RIGHT, right)
	_facts()
	var quiet := await _replay(false, false)
	var noisy := await _replay(true, false)
	_check(quiet.any(func(read: Array) -> bool: return read[1]) and noisy == quiet, "replay: the game reads the same edges and levels with the operator's keys and mouse pressed beside the take")
	var pushed := await _replay(true, true)
	var leaked := pushed.filter(func(read: Array) -> bool: return read[0] or read[1] or read[2])
	_check(pushed.size() == 16 and leaked.is_empty(), "replay: a recorded neutral is a neutral while the operator presses a bound key and button (%d of %d steps leaked)" % [leaked.size(), pushed.size()])
	_restored(key, mouse, pad)
	for action: StringName in [LEFT, RIGHT]:
		InputMap.erase_action(action)
	print("REPLAY_DEVICE_CUSTODY %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _press_key(pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_F13
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _press_mouse(pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


## The fact the custody rests on: a key and a mouse button bound to an action change its state in `Input` with nothing else in the way.
func _facts() -> void:
	_press_key(true)
	_check(Input.is_action_pressed(LEFT), "engine: a key bound to an action presses it in Input")
	_press_key(false)
	_press_mouse(true)
	_check(Input.is_action_pressed(LEFT), "engine: a mouse button bound to an action presses it in Input")
	_press_mouse(false)
	_check(not Input.is_action_pressed(LEFT), "engine: releasing it lets go")


func _replay(noise: bool, neutral_only: bool) -> Array:
	var adapter := GateriInputMapActorAdapter.new(&"player").bind_axis(&"move", LEFT, RIGHT)
	var probe := Probe.new()
	var tail := Tail.new()
	tail.adapter = adapter
	tail.neutral_only = neutral_only
	root.add_child(probe)
	root.add_child(tail)
	for frame in 20:
		await process_frame
		if noise:
			var down := frame % 4 == 1
			_press_key(down)
			_press_mouse(down)
	var reads := probe.reads.slice(3, 19)
	adapter.dispose()
	probe.free()
	tail.free()
	_press_key(false)
	_press_mouse(false)
	return reads


## The InputMap comes back identical, the same event objects in the same order, and the devices reach the game again after the run.
func _restored(key: InputEvent, mouse: InputEvent, pad: InputEvent) -> void:
	var before := InputMap.action_get_events(LEFT)
	var adapter := GateriInputMapActorAdapter.new(&"player").bind_axis(&"move", LEFT, RIGHT)
	adapter.apply_intent_snapshot({&"move": {"vector": Vector2.ZERO}})
	_check(InputMap.action_get_events(LEFT).is_empty(), "custody: while replaying, the action holds no device event")
	adapter.dispose()
	var after := InputMap.action_get_events(LEFT)
	_check(after.size() == 3 and after == before and after[0] == key and after[1] == mouse and after[2] == pad, "custody: dispose puts every device event back, in order")
	_press_key(true)
	_check(Input.is_action_pressed(LEFT), "custody: after the run a key reaches the game again")
	_press_key(false)


func _check(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
		print("ok   %s" % label)
	else:
		_failed += 1
		printerr("FAIL ", label)
