extends SceneTree
## The engine facts the pointer and UI-input design stands on (docs: POINTER_AND_UI_INPUT, E1 to E9), pinned as contract cases
## against the engine this repository is built for. Each case is a measurement of a plain engine node, no toolkit code: when a
## new engine moves one of these, this file names which design rule moved with it.
##
## E8, settled from the pinned source (viewport.cpp, 4.7.2-stable): `Viewport::_process_picking` returns at line 790 unless
## `gui.mouse_in_viewport`, and that flag is set only by `NOTIFICATION_VP_MOUSE_ENTER` (line 749), which a running window or a
## SubViewportContainer sends and a bare `push_input()` never does. A host that wants engine physics picking calls
## `SubViewport.notify_mouse_entered()` once; the pick is then delivered on the next physics frame, not synchronously.

var _passed := 0
var _failed := 0


class Sink extends Control:
	var got: Array[String] = []

	func _gui_input(event: InputEvent) -> void:
		got.append("gui:" + event.get_class())

	func _get_drag_data(_position: Vector2) -> Variant:
		got.append("get_drag_data")
		return "payload"


class Target extends Control:
	var dropped := ""

	func _can_drop_data(_position: Vector2, data: Variant) -> bool:
		return data is String

	func _drop_data(_position: Vector2, data: Variant) -> void:
		dropped = String(data)


class Listener extends Node:
	var unhandled: Array[String] = []
	var inputs: Array[String] = []

	func _unhandled_input(event: InputEvent) -> void:
		unhandled.append(event.get_class() + ":" + str(event.is_action_pressed(&"ui_accept")))

	func _input(event: InputEvent) -> void:
		inputs.append(event.get_class())


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await _case_e1_actions_do_not_reach_the_gui()
	await _case_e2_e3_clicks_and_position()
	await _case_e4_drag_and_drop()
	await _case_e5_action_events()
	await _case_e6_root_parse_input_event()
	await _case_e7_layout_settle()
	await _case_e8_picking()
	_case_e9_global_input_mouse_state()
	print("POINTER_ENGINE_FACTS %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _make_viewport(picking: bool = false) -> SubViewport:
	var sub := SubViewport.new()
	sub.size = Vector2i(320, 180)
	sub.physics_object_picking = picking
	root.add_child(sub)
	return sub


func _free_viewport(sub: SubViewport) -> void:
	sub.get_parent().remove_child(sub)
	sub.free()


func _button_event(position: Vector2, pressed: bool) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	event.position = position
	event.global_position = position
	return event


func _motion_event(position: Vector2, relative: Vector2, held: bool) -> InputEventMouseMotion:
	var event := InputEventMouseMotion.new()
	event.position = position
	event.global_position = position
	event.relative = relative
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	return event


func _action_event(action: StringName, pressed: bool) -> InputEventAction:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	event.strength = 1.0 if pressed else 0.0
	return event


## E1: polling state is not event delivery.
func _case_e1_actions_do_not_reach_the_gui() -> void:
	var sub := _make_viewport()
	var listener := Listener.new()
	sub.add_child(listener)
	var button := Button.new()
	button.size = Vector2(100, 40)
	sub.add_child(button)
	var presses := [0]
	button.pressed.connect(func() -> void: presses[0] += 1)
	await process_frame
	button.grab_focus()
	Input.action_press(&"ui_accept")
	await process_frame
	await physics_frame
	var polled := Input.is_action_pressed(&"ui_accept")
	Input.action_release(&"ui_accept")
	_check(polled, "E1 Input.action_press sets the polled action state")
	_check(presses[0] == 0, "E1 a focused Button is not pressed by Input.action_press")
	_check(listener.unhandled.is_empty() and listener.inputs.is_empty(), "E1 no _input or _unhandled_input call follows Input.action_press")
	_free_viewport(sub)


## E2 and E3: a click pushed into the game viewport is synchronous, and only that viewport learns the position.
func _case_e2_e3_clicks_and_position() -> void:
	var sub := _make_viewport()
	var button := Button.new()
	button.position = Vector2(10, 10)
	button.size = Vector2(100, 40)
	sub.add_child(button)
	var presses := [0]
	button.pressed.connect(func() -> void: presses[0] += 1)
	await process_frame
	sub.push_input(_button_event(Vector2(50, 25), true), true)
	var during: int = presses[0]
	sub.push_input(_button_event(Vector2(50, 25), false), true)
	_check(during == 0 and presses[0] == 1, "E2 push_input press then release presses a Button synchronously inside the release call")
	sub.push_input(_motion_event(Vector2(200, 100), Vector2(150, 75), false), true)
	_check(sub.get_mouse_position() == Vector2(200, 100), "E3 the game viewport reports the pushed mouse position")
	_check(root.get_mouse_position() == Vector2.ZERO, "E3 the root viewport still reports (0, 0)")
	_free_viewport(sub)


## E4: engine drag and drop replays through the real path, threshold included.
func _case_e4_drag_and_drop() -> void:
	var sub := _make_viewport()
	var source := Sink.new()
	source.position = Vector2(10, 100)
	source.size = Vector2(40, 40)
	sub.add_child(source)
	var target := Target.new()
	target.position = Vector2(200, 100)
	target.size = Vector2(60, 60)
	sub.add_child(target)
	await process_frame
	sub.push_input(_button_event(Vector2(20, 110), true), true)
	sub.push_input(_motion_event(Vector2(25, 112), Vector2(5, 2), true), true)
	_check(not sub.gui_is_dragging() and not source.got.has("get_drag_data"), "E4 a 5 px move does not start a drag")
	sub.push_input(_motion_event(Vector2(120, 120), Vector2(95, 8), true), true)
	sub.push_input(_motion_event(Vector2(220, 120), Vector2(100, 0), true), true)
	_check(sub.gui_is_dragging() and source.got.has("get_drag_data"), "E4 a move past the threshold calls _get_drag_data and starts a drag")
	sub.push_input(_button_event(Vector2(220, 120), false), true)
	_check(target.dropped == "payload", "E4 _drop_data runs synchronously inside the release push_input")
	_free_viewport(sub)


## E5: an InputEventAction is event delivery, and leaves the polled state alone.
func _case_e5_action_events() -> void:
	var sub := _make_viewport()
	var listener := Listener.new()
	sub.add_child(listener)
	var first := Button.new()
	first.size = Vector2(80, 30)
	sub.add_child(first)
	var second := Button.new()
	second.position = Vector2(0, 40)
	second.size = Vector2(80, 30)
	sub.add_child(second)
	first.focus_neighbor_bottom = first.get_path_to(second)
	var presses := [0, 0]
	first.pressed.connect(func() -> void: presses[0] += 1)
	second.pressed.connect(func() -> void: presses[1] += 1)
	await process_frame
	first.grab_focus()
	sub.push_input(_action_event(&"ui_down", true), true)
	sub.push_input(_action_event(&"ui_down", false), true)
	_check(second.has_focus(), "E5 an InputEventAction ui_down moves focus to the neighbour")
	sub.push_input(_action_event(&"ui_accept", true), true)
	sub.push_input(_action_event(&"ui_accept", false), true)
	_check(presses[1] == 1 and presses[0] == 0, "E5 ui_accept presses the focused neighbour only")
	_check(listener.unhandled.has("InputEventAction:true"), "E5 the same action event reaches _unhandled_input")
	_check(not Input.is_action_pressed(&"ui_accept"), "E5 pushing the event leaves Input.is_action_pressed false: two doors, both must open")
	_free_viewport(sub)


## E6: parse_input_event is buffered to the next frame and reaches the root only. (The 2026-12-01 probe read this as "nothing arrives":
## it arrives at the root a frame late, which is no route into the game viewport either.)
func _case_e6_root_parse_input_event() -> void:
	var sub := _make_viewport()
	var listener := Listener.new()
	sub.add_child(listener)
	var root_listener := Listener.new()
	root.add_child(root_listener)
	var button := Button.new()
	button.position = Vector2(10, 10)
	button.size = Vector2(100, 40)
	sub.add_child(button)
	var presses := [0]
	button.pressed.connect(func() -> void: presses[0] += 1)
	await process_frame
	Input.parse_input_event(_button_event(Vector2(50, 25), true))
	Input.parse_input_event(_button_event(Vector2(50, 25), false))
	_check(root_listener.inputs.is_empty(), "E6 Input.parse_input_event delivers nothing in the same tick (events are buffered)")
	await process_frame
	_check(root_listener.inputs.size() == 2, "E6 after a process frame the root's _input has seen both events")
	_check(listener.inputs.is_empty() and presses[0] == 0, "E6 a SubViewport that is not under a container never sees them, so no Button is pressed: push_input on the game viewport is the route")
	root.remove_child(root_listener)
	root_listener.free()
	_free_viewport(sub)


## E7: a container lays its children out at the next frame, not in the tick that added them.
func _case_e7_layout_settle() -> void:
	var sub := _make_viewport()
	var box := VBoxContainer.new()
	sub.add_child(box)
	var first := Button.new()
	first.text = "First"
	var second := Button.new()
	second.text = "Second"
	box.add_child(first)
	box.add_child(second)
	_check(second.get_global_rect().position == Vector2.ZERO, "E7 in the tick that built it, the second button's rect is still at (0, 0)")
	await physics_frame
	_check(second.get_global_rect().position.y > 0.0, "E7 after the next physics frame the second button has been laid out below the first")
	_free_viewport(sub)


## E8: engine physics picking is gated on `mouse_in_viewport`, which `notify_mouse_entered()` sets; delivery is on the physics frame.
func _case_e8_picking() -> void:
	var without_counts: Array = await _picking_run(false)
	_check(without_counts == [0, 0], "E8 without notify_mouse_entered an Area2D sees no click and no mouse_entered, after three physics frames")
	var counts: Array = await _picking_run(true)
	_check(counts[0] == 0, "E8 with notify_mouse_entered the click is not delivered inside push_input")
	_check(counts[1] == 1 and counts[2] == 1, "E8 with notify_mouse_entered the click and mouse_entered arrive on the next physics frame, once")
	_check(counts[3] == 1 and counts[4] == 1, "E8 a further physics frame adds no second click and no second mouse_entered")


## Returns [clicks, entered] for the gate-closed run, and [clicks_sync, clicks, entered, clicks_later, entered_later] for the open one.
func _picking_run(notify: bool) -> Array:
	var sub := _make_viewport(true)
	var area := Area2D.new()
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(40, 40)
	shape.shape = rect
	area.add_child(shape)
	area.position = Vector2(100, 100)
	area.input_pickable = true
	sub.add_child(area)
	var counts := [0, 0]
	area.input_event.connect(func(_viewport: Node, event: InputEvent, _index: int) -> void:
		if event is InputEventMouseButton:
			counts[0] += 1)
	area.mouse_entered.connect(func() -> void: counts[1] += 1)
	for _i in 3:
		await physics_frame
	if notify:
		sub.notify_mouse_entered()
	sub.push_input(_motion_event(Vector2(100, 100), Vector2.ZERO, false), true)
	sub.push_input(_button_event(Vector2(100, 100), true), true)
	var sync_clicks: int = counts[0]
	await physics_frame
	var clicks: int = counts[0]
	var entered: int = counts[1]
	for _i in 2:
		await physics_frame
	var result: Array = [counts[0], counts[1]]
	if notify:
		result = [sync_clicks, clicks, entered, counts[0], counts[1]]
	_free_viewport(sub)
	return result


## E9: pushed events leave the global Input mouse state alone, so simulation must read the event or the game viewport.
func _case_e9_global_input_mouse_state() -> void:
	var sub := _make_viewport()
	sub.push_input(_motion_event(Vector2(60, 60), Vector2(30, 30), true), true)
	sub.push_input(_button_event(Vector2(60, 60), true), true)
	_check(Input.get_last_mouse_velocity() == Vector2.ZERO, "E9 Input.get_last_mouse_velocity stays (0, 0) after pushed motion")
	_check(Input.get_mouse_button_mask() == 0, "E9 Input.get_mouse_button_mask stays 0 after a pushed press")
	sub.push_input(_button_event(Vector2(60, 60), false), true)
	_free_viewport(sub)


func _check(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
		print("PASS: %s" % label)
	else:
		_failed += 1
		printerr("FAIL: %s" % label)
