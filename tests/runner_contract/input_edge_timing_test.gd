extends SceneTree
## The engine fact the replay of a recorded key press rests on, measured on plain engine nodes and one action, no toolkit runner:
## `Input.is_action_just_pressed()` and `is_action_just_released()` are true in the physics step whose number the engine stamped on the
## change (core/input/input.cpp, `action_press`, `action_release` and `_parse_input_event_impl`: `get_physics_frames() + 1`; `is_action_just_*`
## compares the stamp with `get_physics_frames()`; main/main.cpp `Main::iteration` raises the counter at the start of a step, 4.7.2).
## So a key that reaches `Input` between two steps shows its level and its edge on the same step, a press applied inside step N shows its
## level on N and its edge on N+1, and a press applied at the tail of step N-1 is the key's twin. The runner's replay of a recorded take
## (`GateriScenarioRunner._deliver_recorded_input_ahead()`) is the third. Each case runs at one and two physics steps a frame, with the
## engine's input accumulation on (a platform flushes the buffer before the frame) and off.

const KEY := KEY_F15
const ACTION := &"edge_timing_probe"

var _passed := 0
var _failed := 0


## The physics step's reads of the action: `[frame, just_pressed, pressed, just_released]`, one per step.
class Probe extends Node:
	var reads: Array = []

	func _physics_process(_delta: float) -> void:
		reads.append([Engine.get_physics_frames(), Input.is_action_just_pressed(ACTION), Input.is_action_pressed(ACTION), Input.is_action_just_released(ACTION)])


## A node that runs after every other of the physics step, as the runner's tick tail does (priority 500): the end of step N-1.
class Tail extends Node:
	var job := Callable()

	func _init() -> void:
		process_physics_priority = 500

	func _physics_process(_delta: float) -> void:
		if job.is_valid():
			var run := job
			job = Callable()
			run.call()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var defaults := GateriScenarioActorAdapter.new()
	_check(not defaults.applies_consumed_intent_between_ticks(), "an adapter applies a snapshot at the head of its tick unless it asks otherwise")
	_check(GateriInputMapActorAdapter.new(&"p").applies_consumed_intent_between_ticks(), "the InputMap adapter asks for the tail of the tick before")
	for rate in [60, 120]:
		for accumulate in [false, true]:
			await _case(rate, accumulate)
	Engine.physics_ticks_per_second = 60
	Input.use_accumulated_input = true
	print("INPUT_EDGE_TIMING %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _case(rate: int, accumulate: bool) -> void:
	Engine.physics_ticks_per_second = rate
	Input.use_accumulated_input = accumulate
	var label := "%d steps a second, input accumulation %s" % [rate, "on" if accumulate else "off"]
	var steps_a_frame := await _steps_in_a_frame()
	_check(steps_a_frame == rate / 60, "%s: %d step(s) a frame" % [label, steps_a_frame])
	var key_lags := await _lags("key", accumulate)
	var tail_lags := await _lags("tail", accumulate)
	var head_lags := await _lags("head", accumulate)
	_check(key_lags == [0, 0], "%s: a key between two steps shows the edge on the step that shows the level, press and release (%s)" % [label, key_lags])
	_check(tail_lags == [0, 0], "%s: a press and a release applied at the tail of the step before do the same (%s)" % [label, tail_lags])
	_check(head_lags == [1, 1], "%s: applied inside the step, the edge is one step after the level, press and release (%s)" % [label, head_lags])


func _steps_in_a_frame() -> int:
	# A frame or two after a change of rate the engine's step accumulator is still settling.
	for _frame in 4:
		await process_frame
	var steps := [0]
	var count := func() -> void: steps[0] += 1
	physics_frame.connect(count)
	await process_frame
	physics_frame.disconnect(count)
	return steps[0]


## How many steps after the level changed the edge showed, for the press and for the release, as `[press, release]`.
func _lags(delivery: String, accumulate: bool) -> Array:
	InputMap.add_action(ACTION)
	var bound := InputEventKey.new()
	bound.keycode = KEY
	bound.physical_keycode = KEY
	InputMap.action_add_event(ACTION, bound)
	var probe := Probe.new()
	var tail := Tail.new()
	root.add_child(probe)
	root.add_child(tail)
	for _frame in 3:
		await process_frame
	await _change(delivery, true, tail, accumulate)
	for _step in 8:
		await physics_frame
	await _change(delivery, false, tail, accumulate)
	for _step in 8:
		await physics_frame
	var reads := probe.reads.duplicate()
	probe.free()
	tail.free()
	InputMap.erase_action(ACTION)
	var level_up := -1
	var edge_up := -1
	var level_down := -1
	var edge_down := -1
	for read: Array in reads:
		if level_up < 0 and read[2]:
			level_up = int(read[0])
		if edge_up < 0 and read[1]:
			edge_up = int(read[0])
		if level_up >= 0 and level_down < 0 and not read[2]:
			level_down = int(read[0])
		if edge_down < 0 and read[3]:
			edge_down = int(read[0])
	return [edge_up - level_up, edge_down - level_down]


func _change(delivery: String, pressed: bool, tail: Tail, accumulate: bool) -> void:
	match delivery:
		"key":
			await process_frame
			var event := InputEventKey.new()
			event.keycode = KEY
			event.physical_keycode = KEY
			event.pressed = pressed
			Input.parse_input_event(event)
			if accumulate:
				# What the platform does before the next frame's steps: deliver what it buffered.
				Input.flush_buffered_events()
		"tail":
			tail.job = (func() -> void: Input.action_press(ACTION) if pressed else Input.action_release(ACTION))
			# Return once the job has run, which is the end of the next step.
			while tail.job.is_valid():
				await physics_frame
		"head":
			await physics_frame
			Input.action_press(ACTION) if pressed else Input.action_release(ACTION)


func _check(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
		print("ok   %s" % label)
	else:
		_failed += 1
		printerr("FAIL %s" % label)
