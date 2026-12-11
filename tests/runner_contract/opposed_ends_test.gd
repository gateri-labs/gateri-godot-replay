extends SceneTree
## A take that holds both ends of an axis at once (a key one way, a stick the other) must replay what the game read, not their net.
##
## Gemleap's `PlayerIntent` reads `move_left` and `move_right` separately, so both held means no move. A take that recorded only the
## net (right minus left) replayed one end, and the replay ran where the take stood still: a saved take that did not replay.
## Engine fact (core/input/input.cpp, 4.7.2): each action keeps one state per device and event; `is_action_pressed()` is true when any
## is pressed, so a key and a stick for opposite actions are both held at once.

const LEFT := &"opposed_probe_left"
const RIGHT := &"opposed_probe_right"
const DEADZONE := 0.3

var _passed := 0
var _failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	InputMap.add_action(LEFT, DEADZONE)
	InputMap.add_action(RIGHT, DEADZONE)
	_bind_stick(LEFT, -1.0)
	_bind_stick(RIGHT, 1.0)
	var key := InputEventKey.new()
	key.physical_keycode = KEY_F15
	InputMap.action_add_event(RIGHT, key)
	_both_ends_are_kept()
	_one_end_is_what_it_was()
	_old_tapes_press_the_net()
	_malformed_ends_fall_back_to_the_net()
	_disk_round_trip()
	_tape_file_round_trip()
	for action: StringName in [LEFT, RIGHT]:
		InputMap.erase_action(action)
	print("OPPOSED_ENDS %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _check(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
		print("ok   %s" % label)
	else:
		_failed += 1
		print("FAIL %s" % label)


func _bind_stick(action: StringName, direction: float) -> void:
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


func _key(pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_F15
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _adapter() -> GateriInputMapActorAdapter:
	return GateriInputMapActorAdapter.new(&"player").bind_axis(&"move", LEFT, RIGHT)


func _rest() -> void:
	_key(false)
	_axis(0.0)
	Input.action_release(LEFT)
	Input.action_release(RIGHT)


## What the game reads: each action's pressed state, as a game that reads the two separately sees it.
func _reads() -> Array:
	return [Input.is_action_pressed(LEFT), Input.is_action_pressed(RIGHT)]


func _both_ends_are_kept() -> void:
	var adapter := _adapter()
	_key(true)
	_axis(-0.6)
	var live := _reads()
	_check(live == [true, true], "live: the key and the stick held the two ends at once")
	var state: Dictionary = adapter.sample_channel_state()[&"move"]
	_check(state.has("ends") and (state["ends"] as Array).size() == 4, "recording: both ends down carry their four strengths (%s)" % str(state))
	_check(is_equal_approx((state["vector"] as Vector2).x, 1.0 - 0.6), "recording: the net stays beside them (%s)" % str(state["vector"]))
	for key: Variant in state.keys():
		_check(typeof(key) == TYPE_STRING, "recording: the state key %s is a String, as the reader looks it up" % str(key))
	_rest()
	_check(_reads() == [false, false], "rest: nothing is held")
	adapter.apply_intent_snapshot({&"move": state})
	_check(_reads() == live, "replay: the game reads both ends held, as the take did (%s)" % str(_reads()))
	_check(is_equal_approx(Input.get_action_raw_strength(LEFT), 0.6) and is_equal_approx(Input.get_action_raw_strength(RIGHT), 1.0),
			"replay: each end is pressed at the strength it was read at (%f, %f)" % [Input.get_action_raw_strength(LEFT), Input.get_action_raw_strength(RIGHT)])
	adapter.apply_intent_snapshot({&"move": {"vector": Vector2.ZERO}})
	_check(_reads() == [false, false], "replay: a neutral snapshot lets both ends go")
	adapter.dispose()
	_rest()
	# Equal ends net to zero; the take still held them.
	adapter = _adapter()
	_key(true)
	_axis(-1.0)
	var equal: Dictionary = adapter.sample_channel_state()[&"move"]
	_check((equal["vector"] as Vector2).is_zero_approx() and equal.has("ends"), "recording: equal ends net to zero and are still recorded")
	_check(GateriScenarioRecorder._channel_is_engaged(GateriScenarioSchema.ChannelKind.VECTOR2, equal), "recording: equal ends count as an engaged channel")
	_rest()
	adapter.apply_intent_snapshot({&"move": equal})
	_check(_reads() == [true, true], "replay: equal ends are both held again")
	adapter.dispose()
	_rest()


func _one_end_is_what_it_was() -> void:
	var adapter := _adapter()
	_key(true)
	var state: Dictionary = adapter.sample_channel_state()[&"move"]
	_check(not state.has("ends") and state.size() == 1 and state["vector"] == Vector2(1.0, 0.0), "recording: one end held records the vector alone, as before (%s)" % str(state))
	_rest()
	_axis(-0.035)
	state = adapter.sample_channel_state()[&"move"]
	_check(not state.has("ends") and state["vector"] == Vector2.ZERO, "recording: a resting stick under the deadzone records nothing")
	_rest()
	adapter.dispose()


func _old_tapes_press_the_net() -> void:
	var adapter := _adapter()
	adapter.apply_intent_snapshot({&"move": {"vector": Vector2(0.5, 0.0)}})
	_check(_reads() == [false, true] and is_equal_approx(Input.get_action_raw_strength(RIGHT), 0.5), "replay: a snapshot with no ends presses the net, as every earlier tape does")
	adapter.dispose()
	_rest()


func _malformed_ends_fall_back_to_the_net() -> void:
	var adapter := _adapter()
	adapter.apply_intent_snapshot({&"move": {"vector": Vector2(0.5, 0.0), "ends": [1.0, "x", 0.0, 0.0]}})
	_check(_reads() == [false, true], "replay: ends that are not four numbers are ignored")
	adapter.apply_intent_snapshot({&"move": {"vector": Vector2(-0.5, 0.0), "ends": [1.0, 2.0]}})
	_check(_reads() == [true, false], "replay: ends of the wrong length are ignored")
	adapter.dispose()
	_rest()


## The tape stores the snapshot as JSON text; the ends must come back as the same four numbers.
func _disk_round_trip() -> void:
	var adapter := _adapter()
	_key(true)
	_axis(-0.6)
	var state: Dictionary = adapter.sample_channel_state()
	var text := JSON.stringify(JSON.from_native(state))
	var back := JSON.to_native(JSON.parse_string(text)) as Dictionary
	_rest()
	adapter.apply_intent_snapshot(back)
	_check(_reads() == [true, true], "disk: a snapshot read back from its JSON text still presses both ends")
	adapter.dispose()
	_rest()


## The `ends` key must survive the storage a saved take goes through: a compact take (packed columns), written by the windowed writer,
## read back by the loader, validated, and the loaded snapshot applied: both ends press again, and the loaded take hashes as written.
func _tape_file_round_trip() -> void:
	var adapter := _adapter()
	_key(true)
	_axis(-0.6)
	var state: Dictionary = adapter.sample_channel_state()
	_rest()
	var segment := {"id": 0, "start_tick": 0, "start_gameplay_us": 0, "physics_ticks_per_second": 60, "engine_time_scale": 1.0,
			"tick_gameplay_us": 16667, "gameplay_scale": 1.0}
	for compactly in [false, true]:
		var label := "compact tape" if compactly else "plain tape"
		var tape := GateriScenarioTape.create("", 7, {"player": {"x": 0.0}}, 60)
		if compactly:
			tape.record_compactly()
		tape.record_clock_segment(0, segment)
		tape.record_intent_snapshot(0, &"player", state, 0, 0, &"physical")
		tape.record_intent_snapshot(1, &"player", state, 16667, 0, &"physical")
		var path := "user://opposed_ends_%d.tape.json" % OS.get_process_id()
		var store := GateriScenarioStore.new()
		_check((store.write_tape(tape, path) as PackedStringArray).is_empty(), "%s: the take with both ends down is written" % label)
		var loaded := store.load_tape(path)
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		var back := loaded["tape"] as GateriScenarioTape
		_check((loaded["errors"] as PackedStringArray).is_empty() and back != null, "%s: and loads back clean" % label)
		var intent := (back.input_at(0)["intent"] as Dictionary).get("move", {}) as Dictionary
		_check(intent.has("ends") and (intent["ends"] as Array).size() == 4, "%s: the saved take still holds the four ends (%s)" % [label, str(intent)])
		_check(back.tape_hash() == tape.tape_hash(), "%s: the loaded take hashes as the recorded one" % label)
		var loaded_adapter := _adapter()
		loaded_adapter.apply_intent_snapshot(back.input_at(0)["intent"] as Dictionary)
		_check(_reads() == [true, true], "%s: the loaded snapshot presses both ends again" % label)
		loaded_adapter.dispose()
		_rest()
	adapter.dispose()
