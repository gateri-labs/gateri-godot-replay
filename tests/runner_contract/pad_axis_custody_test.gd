extends SceneTree
## A connected pad's resting stick must neither be recorded nor undo a replay, on plain engine nodes and the InputMap adapter.
##
## Engine facts the adapter rests on (core/input/input.cpp, 4.7.2, measured below): a joypad event that matches an action stores its
## `raw_strength` whether or not it is past the action's deadzone, and `pressed` only past it (`_parse_input_event_impl`);
## `action_press()` marks the action pressed at any strength above 0 (`action_press`); and a matching device event that is not pressed
## clears the `action_press()` state of that action (`api_pressed = false` in `_parse_input_event_impl`). So recording the raw strength
## replays a press the game never saw, and a resting stick delivered between steps releases a replayed press.

const LEFT := &"pad_probe_left"
const RIGHT := &"pad_probe_right"
const DEADZONE := 0.3

var _passed := 0
var _failed := 0


## The reads of one physics step, after every `physics_frame` listener: `[pressed, strength, raw]` for the left action.
class Probe extends Node:
	var reads: Array = []

	func _physics_process(_delta: float) -> void:
		reads.append([Input.is_action_just_pressed(LEFT), Input.is_action_pressed(LEFT), Input.is_action_just_released(LEFT), snappedf(Input.get_action_strength(LEFT), 0.001)])


## Delivers the recorded snapshot of the next tick at the tail of the step, as the runner does for a recording.
class Tail extends Node:
	var adapter: GateriInputMapActorAdapter
	var held_from := 0
	var held_to := 0
	var tick := 0
	var neutral_only := false
	## A generated run (a recipe) drives the adapter through `apply_channel_state`, a recorded take through `apply_intent_snapshot`.
	var generated := false

	func _init() -> void:
		process_physics_priority = 500

	func _physics_process(_delta: float) -> void:
		tick += 1
		var held := not neutral_only and tick + 1 >= held_from and tick + 1 < held_to
		var state := {&"move": {"vector": Vector2(-1.0 if held else 0.0, 0.0)}}
		if generated:
			adapter.apply_channel_state(state)
		else:
			adapter.apply_intent_snapshot(state)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for action: StringName in [LEFT, RIGHT]:
		InputMap.add_action(action, DEADZONE)
	_bind(LEFT, -1.0)
	_bind(RIGHT, 1.0)
	_engine_facts()
	_recording()
	await _replay_edges_under_pad_noise()
	await _generated_run_under_pad_noise()
	await _custody_is_restored()
	_half_pushed_stick()
	for action: StringName in [LEFT, RIGHT]:
		InputMap.erase_action(action)
	print("PAD_AXIS_CUSTODY %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _bind(action: StringName, direction: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.axis = JOY_AXIS_LEFT_X
	event.axis_value = direction
	InputMap.action_add_event(action, event)


func _axis(value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.device = 0
	event.axis = JOY_AXIS_LEFT_X
	event.axis_value = value
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _adapter() -> GateriInputMapActorAdapter:
	return GateriInputMapActorAdapter.new(&"player").bind_axis(&"move", LEFT, RIGHT)


func _engine_facts() -> void:
	_axis(-0.035)
	_check(not Input.is_action_pressed(LEFT) and Input.get_action_strength(LEFT) == 0.0 and absf(Input.get_action_raw_strength(LEFT) - 0.035) < 0.001,
			"engine: a stick under the deadzone is not pressed and has no strength, but keeps its raw strength (%f)" % Input.get_action_raw_strength(LEFT))
	_axis(-0.8)
	_check(Input.is_action_pressed(LEFT), "engine: a stick past the deadzone is pressed")
	_axis(0.0)
	Input.action_press(LEFT, 0.035)
	_check(Input.is_action_pressed(LEFT), "engine: action_press marks an action pressed at a strength under the deadzone")
	_axis(-0.035)
	_check(not Input.is_action_pressed(LEFT), "engine: a resting stick event for the action clears its action_press state")
	Input.action_release(LEFT)
	_axis(0.0)


func _recording() -> void:
	var adapter := _adapter()
	_axis(-0.035)
	_check(adapter.sample_channel_state()[&"move"]["vector"] == Vector2.ZERO, "recording: a resting stick under the deadzone samples as no input")
	_axis(-0.8)
	var vector: Vector2 = adapter.sample_channel_state()[&"move"]["vector"]
	_check(is_equal_approx(vector.x, -0.8) and vector.y == 0.0, "recording: a stick past the deadzone samples as its raw strength (%s)" % vector)
	_axis(0.0)
	adapter.dispose()


## One replay of a hold from tick 6 to tick 14, with `noise` meaning a pad that rests under the deadzone, and a pad that is
## also pushed past it on a few frames. Returns the game's reads, step by step.
func _replay(noise: bool, neutral_only: bool, generated := false) -> Array:
	var adapter := _adapter()
	var probe := Probe.new()
	var tail := Tail.new()
	tail.adapter = adapter
	tail.held_from = 6
	tail.held_to = 14
	tail.neutral_only = neutral_only
	tail.generated = generated
	root.add_child(probe)
	root.add_child(tail)
	for frame in 20:
		await process_frame
		if noise:
			_axis(-0.9 if frame % 5 == 1 else (-0.035 if frame % 2 == 0 else -0.034))
	# The first steps still carry the edge stamps of earlier cases in this process; the hold starts at tick 6.
	var reads := probe.reads.slice(3, 19)
	adapter.dispose()
	probe.free()
	tail.free()
	_axis(0.0)
	return reads


func _replay_edges_under_pad_noise() -> void:
	var quiet := await _replay(false, false)
	var noisy := await _replay(true, false)
	var edge := -1
	for index in quiet.size():
		if (quiet[index] as Array)[0]:
			edge = index
			break
	var level := quiet.find_custom(func(read: Array) -> bool: return read[1])
	_check(edge >= 0 and edge == level, "replay: the press edge lands on the step that shows the level, without a pad (step %d)" % edge)
	_check(noisy == quiet, "replay: the game reads the same edges, levels and strengths with a pad resting and pushed past the deadzone beside it")
	var pushed := await _replay(true, true)
	var leaked := pushed.filter(func(read: Array) -> bool: return read[0] or read[1] or read[2])
	_check(pushed.size() == 16 and leaked.is_empty(), "replay: a recorded neutral is a neutral while a pad is pushed past the deadzone (%d of %d steps leaked)" % [leaked.size(), pushed.size()])


## A generated run is the same contract: the adapter owns its actions from the first state it is handed.
func _generated_run_under_pad_noise() -> void:
	var quiet := await _replay(false, false, true)
	var noisy := await _replay(true, false, true)
	_check(quiet.any(func(read: Array) -> bool: return read[1]) and noisy == quiet,
			"generated run: the game reads the same edges, levels and strengths with a pad resting and pushed past the deadzone beside it")
	var pushed := await _replay(true, true, true)
	var leaked := pushed.filter(func(read: Array) -> bool: return read[0] or read[1] or read[2])
	_check(pushed.size() == 16 and leaked.is_empty(), "generated run: a neutral stays a neutral while a pad is pushed past the deadzone (%d of %d steps leaked)" % [leaked.size(), pushed.size()])
	var adapter := _adapter()
	var before := _events(LEFT)
	adapter.apply_channel_state({&"move": {"vector": Vector2.ZERO}})
	_check(_events(LEFT).size() < before.size(), "generated run: apply_channel_state takes the pad's events off the action")
	adapter.dispose()
	_check(_events(LEFT) == before, "generated run: dispose puts them back")


func _events(action: StringName) -> Array:
	var out: Array = []
	for event: InputEvent in InputMap.action_get_events(action):
		out.append(event)
	return out


## The InputMap comes back identical, the same event objects in the same order, however the replay ends.
func _custody_is_restored() -> void:
	var key := InputEventKey.new()
	key.physical_keycode = KEY_F14
	InputMap.action_add_event(LEFT, key)
	var before := _events(LEFT)
	var before_right := _events(RIGHT)
	var adapter := _adapter()
	adapter.apply_intent_snapshot({&"move": {"vector": Vector2.ZERO}})
	var taken := _events(LEFT)
	_check(taken.is_empty(), "custody: while replaying, the action loses its pad and key events (%d left; the other devices are in replay_device_custody_test.gd)" % taken.size())
	adapter.administrative_reset()
	_check(_events(LEFT) == before and _events(RIGHT) == before_right, "custody: a stop (reset) puts every event back, in order")
	adapter.apply_intent_snapshot({&"move": {"vector": Vector2.ZERO}})
	adapter.dispose()
	_check(_events(LEFT) == before and _events(RIGHT) == before_right, "custody: dispose puts every event back, in order")
	adapter.apply_intent_snapshot({&"move": {"vector": Vector2.ZERO}})
	_check(_events(LEFT) != before, "custody: the adapter took the pad again")
	adapter = null
	_check(_events(LEFT) == before and _events(RIGHT) == before_right, "custody: an adapter freed mid-replay (an error) puts every event back, in order")
	var closing := _adapter()
	closing.apply_intent_snapshot({&"move": {"vector": Vector2.ZERO}})
	root.tree_exiting.emit()
	_check(_events(LEFT) == before and _events(RIGHT) == before_right, "custody: the window closing puts every event back, in order")
	closing.dispose()
	_axis(-0.9)
	_check(Input.is_action_pressed(LEFT), "custody: after the run a pad press reaches the game again")
	_axis(0.0)
	InputMap.action_erase_event(LEFT, key)


func _check(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
		print("ok   %s" % label)
	else:
		_failed += 1
		printerr("FAIL ", label)


const PUSH_LEFT := &"pad_push_left"
const PUSH_RIGHT := &"pad_push_right"
const PUSH_DEADZONE := 0.2


func _push(value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.device = 0
	event.axis = JOY_AXIS_RIGHT_X
	event.axis_value = value
	Input.parse_input_event(event)
	Input.flush_buffered_events()


## What the game reads of the right-hand action, by each call: `[get_action_strength, get_axis, get_vector.x]`.
func _reads() -> Array:
	return [snappedf(Input.get_action_strength(PUSH_RIGHT), 0.0001), snappedf(Input.get_axis(PUSH_LEFT, PUSH_RIGHT), 0.0001), snappedf(Input.get_vector(PUSH_LEFT, PUSH_RIGHT, PUSH_LEFT, PUSH_RIGHT).x, 0.0001)]


## A stick pushed part of the way reads differently by the call (the deadzone scales `get_action_strength()` and `get_axis()` and not
## `get_vector()`), and a replay presses with one number. The binding chooses which read the take keeps: the value the game reads
## live is the value it reads on replay, at 0.25, 0.5, 0.75 and 1.0 of the stick's travel.
func _half_pushed_stick() -> void:
	for action: StringName in [PUSH_LEFT, PUSH_RIGHT]:
		InputMap.add_action(action, PUSH_DEADZONE)
	var left := InputEventJoypadMotion.new()
	left.axis = JOY_AXIS_RIGHT_X
	left.axis_value = -1.0
	InputMap.action_add_event(PUSH_LEFT, left)
	var right := InputEventJoypadMotion.new()
	right.axis = JOY_AXIS_RIGHT_X
	right.axis_value = 1.0
	InputMap.action_add_event(PUSH_RIGHT, right)
	for travel: float in [0.25, 0.5, 0.75, 1.0]:
		for scaled: bool in [false, true]:
			var adapter := GateriInputMapActorAdapter.new(&"player").bind_axis(&"move", PUSH_LEFT, PUSH_RIGHT, &"", &"", GateriInputMapActorAdapter.Strength.SCALED if scaled else GateriInputMapActorAdapter.Strength.RAW)
			_push(travel)
			var live := _reads()
			var recorded := adapter.sample_channel_state()
			_push(0.0)
			adapter.apply_intent_snapshot(recorded)
			var replayed := _reads()
			var mode := "scaled" if scaled else "raw"
			# `scaled` is what get_axis and get_action_strength read, `raw` what get_vector reads.
			var index := [0, 1] if scaled else [2]
			var same := true
			for read: int in index:
				same = same and is_equal_approx(float(live[read]), float(replayed[read]))
			_check(same, "stick at %.2f, %s binding: the game reads %s live and %s on replay (get_action_strength, get_axis, get_vector)" % [travel, mode, live, replayed])
			_check(float(live[0]) > 0.0, "stick at %.2f is past the %.1f deadzone and presses the action" % [travel, PUSH_DEADZONE])
			adapter.dispose()
			_push(0.0)
	_check(is_equal_approx(float(_pushed_scaled_read(0.5)), 0.375), "engine: half travel at a 0.2 deadzone reads 0.375 to get_axis, so a scaled take replays 0.375 and not 0.5")
	for action: StringName in [PUSH_LEFT, PUSH_RIGHT]:
		InputMap.erase_action(action)


func _pushed_scaled_read(travel: float) -> float:
	_push(travel)
	var read := Input.get_axis(PUSH_LEFT, PUSH_RIGHT)
	_push(0.0)
	return read
