extends SceneTree
## The door of a live take tells its adapter the take is live and then asks it back (`is_live_take()`): an adapter that was never
## told, or ignores the call, stops the take with a plain message naming the actor; one that follows the call, or whose wrapped adapters
## do, does not. And the live take keeps the operator's keys and pad on every bound action, however the adapter that owns them is
## wrapped: the guide's pointer-plus-keys adapter, one that forgot to forward the door, and one that strips the map anyway.
## Plain objects and engine input, no scene.

const KEY_ACTION := &"door_probe_key"
const PAD_ACTION := &"door_probe_pad"

var _passed := 0
var _failed := 0


## A 1.0 adapter: it overrides `set_live_take()` and never reaches the base class, and keeps the default `is_live_take()`. The door
## tells it through the base class's `tell_live_take()`, so it is still live and its take goes on.
class IgnoresDoor extends GateriPointerActorAdapter:
	func set_live_take(_live: bool) -> void:
		pass


## An adapter that answers from its own state and never follows the door: the take stops, naming the actor.
class AnswersNo extends GateriPointerActorAdapter:
	func is_live_take() -> bool:
		return false


## An adapter that follows the call.
class FollowsDoor extends GateriPointerActorAdapter:
	var live := false

	func set_live_take(value: bool) -> void:
		live = value

	func is_live_take() -> bool:
		return live


## The guide's pointer-plus-keys adapter: the pointer beside an InputMap adapter for the keys, applied in one call, and the inner
## adapter returned from `wrapped_adapters()` so the door reaches it.
class PointerWithKeys extends GateriPointerActorAdapter:
	var keys: GateriInputMapActorAdapter

	func _init(actor_id: StringName) -> void:
		super(actor_id, &"pointer")
		keys = GateriInputMapActorAdapter.new(actor_id)
		keys.bind_button(KEY_ACTION, KEY_ACTION, GateriScenarioSchema.ChannelKind.PRESS_HOLD)
		keys.bind_button(PAD_ACTION, PAD_ACTION, GateriScenarioSchema.ChannelKind.PRESS_HOLD)
		channel_profile().declare(KEY_ACTION, GateriScenarioSchema.ChannelKind.PRESS_HOLD)
		channel_profile().declare(PAD_ACTION, GateriScenarioSchema.ChannelKind.PRESS_HOLD)

	func apply_channel_state(state: Dictionary) -> void:
		keys.apply_channel_state(state)
		super(state)

	func wrapped_adapters() -> Array[GateriScenarioActorAdapter]:
		return [keys]

	func administrative_reset() -> void:
		keys.administrative_reset()
		super()

	func dispose() -> void:
		keys.dispose()
		super()


## A 1.0 wrapper: `set_live_take()` is overridden without `super()`, so only the base class's `tell_live_take()` reaches `keys`.
class OldWrapper extends PointerWithKeys:
	func set_live_take(_live: bool) -> void:
		pass


## The same adapter from an author who never forwarded the door: it returns no wrapped adapter and says nothing to `keys`.
class ForgetsToForward extends PointerWithKeys:
	func wrapped_adapters() -> Array[GateriScenarioActorAdapter]:
		return []


## An adapter that answers the door and then takes the pad off its actions anyway, by some route of its own.
class StripsAnyway extends PointerWithKeys:
	var strip := false

	func apply_channel_state(state: Dictionary) -> void:
		if strip:
			InputMap.action_erase_events(KEY_ACTION)
		super(state)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_door_contract()
	await _live_take_keeps_the_keys()
	print("LIVE_TAKE_DOOR %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _door_contract() -> void:
	var custody := GateriWorkbenchCustody.new()
	var base := GateriPointerActorAdapter.new(&"base")
	_check(not base.is_live_take(), "an adapter that was never told is not live, so the door's refusal can fire for it")
	base.set_live_take(true)
	_check(base.is_live_take(), "and is live once the door has told it")
	base.set_live_take(false)
	_check(not base.is_live_take(), "and not live after the door gives it back")

	var follows := FollowsDoor.new(&"follows")
	custody.begin_door({&"follows": follows})
	_check(follows.live and custody.live_take_refusal() == "", "an adapter that follows the call is live and the take goes on")
	custody.end_door()
	_check(not follows.live, "the door gives it back when the take ends")

	var ignores := IgnoresDoor.new(&"ignores")
	custody.begin_door({&"ignores": ignores})
	_check(ignores.is_live_take() and custody.live_take_refusal() == "", "a 1.0 adapter whose set_live_take() never reaches the base class is still told by the door and the take goes on: %s" % custody.live_take_refusal())
	custody.end_door()
	_check(not ignores.is_live_take(), "and the door gives it back when the take ends")
	var old_wrapper := OldWrapper.new(&"old_wrapper")
	custody.begin_door({&"old_wrapper": old_wrapper})
	_check(old_wrapper.keys.is_live_take() and old_wrapper.is_live_take(), "a wrapper whose set_live_take() skips the base class still tells what it holds, through the door")
	custody.end_door()
	old_wrapper.dispose()

	var answers_no := AnswersNo.new(&"answers_no")
	custody.begin_door({&"answers_no": answers_no})
	var refusal := custody.live_take_refusal()
	_check(refusal.contains("answers_no") and refusal.contains("live-take") and refusal.contains("wrapped_adapters"), "an adapter that answers no to the door stops the take, named in the message, with the way out: %s" % refusal)
	custody.end_door()
	_check(custody.live_take_refusal() == "", "no door open, nothing to refuse")

	var wrapper := PointerWithKeys.new(&"wrapper")
	_check(wrapper.wrapped_adapters() == [wrapper.keys] and not wrapper.is_live_take() and not wrapper.keys.is_live_take(), "a wrapper and the adapter it holds start out of the live-take state")
	wrapper.set_live_take(true)
	_check(wrapper.is_live_take() and wrapper.keys.is_live_take(), "the base class forwards the door to what the wrapper returns from wrapped_adapters()")
	wrapper.keys.set_live_take(false)
	_check(not wrapper.is_live_take(), "a wrapper is live only while everything it holds is")
	wrapper.dispose()

	var input_map := GateriInputMapActorAdapter.new(&"pad")
	_check(not input_map.is_live_take(), "the InputMap adapter starts out of the live-take state")
	input_map.set_live_take(true)
	_check(input_map.is_live_take(), "and enters it when told")
	input_map.set_live_take(false)
	_check(not input_map.is_live_take(), "and leaves it when told")
	input_map.dispose()
	custody.free()


func _bind_probe_actions() -> void:
	for action: StringName in [KEY_ACTION, PAD_ACTION]:
		InputMap.add_action(action, 0.3)
	var key := InputEventKey.new()
	key.physical_keycode = KEY_F13
	InputMap.action_add_event(KEY_ACTION, key)
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_X
	InputMap.action_add_event(PAD_ACTION, pad)


func _events(action: StringName) -> int:
	return InputMap.action_get_events(action).size()


func _press_key(pressed: bool) -> void:
	var key := InputEventKey.new()
	key.physical_keycode = KEY_F13
	key.pressed = pressed
	Input.parse_input_event(key)
	Input.flush_buffered_events()


func _press_pad(pressed: bool) -> void:
	var pad := InputEventJoypadButton.new()
	pad.device = 0
	pad.button_index = JOY_BUTTON_X
	pad.pressed = pressed
	Input.parse_input_event(pad)
	Input.flush_buffered_events()


## One live take of `adapter` as the workbench runs it: the idle apply, then the door opens (from a replay that was never reset when
## `from_replay`, the way a Pro branch take starts), the first three door ticks apply a neutral pointer, and the operator presses a key
## and a pad button. Returns what the take saw.
func _take(adapter: PointerWithKeys, from_replay: bool, label: String) -> Dictionary:
	var custody := GateriWorkbenchCustody.new()
	var neutral := adapter.channel_profile().neutral_state()
	var key_events := _events(KEY_ACTION)
	var pad_events := _events(PAD_ACTION)
	adapter.apply_channel_state(neutral)
	if from_replay:
		adapter.apply_intent_snapshot(neutral)
	else:
		adapter.administrative_reset()
	_check(from_replay == (_events(KEY_ACTION) < key_events), "%s: the replay holds the key off its action, an idle or reset adapter does not (key events %d of %d)" % [label, _events(KEY_ACTION), key_events])
	if adapter is StripsAnyway:
		(adapter as StripsAnyway).strip = true
	custody.begin_door({&"cursor": adapter})
	var refusal := custody.live_take_refusal()
	var seen := {"refusal": refusal, "key_events": [], "pad_events": []}
	for tick in 3:
		adapter.apply_channel_state(neutral)
		(seen["key_events"] as Array).append(_events(KEY_ACTION))
		(seen["pad_events"] as Array).append(_events(PAD_ACTION))
		await physics_frame
	_press_key(true)
	_press_pad(true)
	seen["key_pressed"] = Input.is_action_pressed(KEY_ACTION)
	seen["pad_pressed"] = Input.is_action_pressed(PAD_ACTION)
	var sampled := adapter.keys.sample_channel_state()
	seen["key_sampled"] = bool((sampled[KEY_ACTION] as Dictionary).get("held", false))
	seen["pad_sampled"] = bool((sampled[PAD_ACTION] as Dictionary).get("held", false))
	_press_key(false)
	_press_pad(false)
	custody.end_door()
	seen["key_after"] = _events(KEY_ACTION)
	seen["pad_after"] = _events(PAD_ACTION)
	custody.free()
	adapter.dispose()
	seen["key_total"] = key_events
	seen["pad_total"] = pad_events
	return seen


func _expect_live(seen: Dictionary, label: String) -> void:
	_check(String(seen["refusal"]) == "", "%s: the take is not refused (%s)" % [label, seen["refusal"]])
	_check((seen["key_events"] as Array).all(func(count: int) -> bool: return count == seen["key_total"]) and (seen["pad_events"] as Array).all(func(count: int) -> bool: return count == seen["pad_total"]),
			"%s: every door tick leaves the key and the pad on their actions (key %s of %d, pad %s of %d)" % [label, seen["key_events"], seen["key_total"], seen["pad_events"], seen["pad_total"]])
	_check(bool(seen["key_pressed"]) and bool(seen["pad_pressed"]), "%s: the operator's key and pad button press their actions in the take" % label)
	_check(bool(seen["key_sampled"]) and bool(seen["pad_sampled"]), "%s: and the take samples both as held, so a press lands in the tape" % label)
	_check(seen["key_after"] == seen["key_total"] and seen["pad_after"] == seen["pad_total"], "%s: the map is whole when the take ends" % label)


func _live_take_keeps_the_keys() -> void:
	_bind_probe_actions()
	for from_replay in [false, true]:
		var route := "from a replay with no reset" if from_replay else "from an idle workbench"
		_expect_live(await _take(PointerWithKeys.new(&"cursor"), from_replay, "guide-shaped adapter, %s" % route), "guide-shaped adapter, %s" % route)
		_expect_live(await _take(ForgetsToForward.new(&"cursor"), from_replay, "adapter that forgot to forward, %s" % route), "adapter that forgot to forward, %s" % route)
	var stripped := await _take(StripsAnyway.new(&"cursor"), false, "adapter that strips anyway")
	_check(String(stripped["refusal"]).contains("cursor") and String(stripped["refusal"]).contains(String(KEY_ACTION)),
			"an adapter that holds the pad off by its own route stops the take, naming the actor and the action: %s" % stripped["refusal"])
	_press_key(false)
	_press_pad(false)
	for action: StringName in [KEY_ACTION, PAD_ACTION]:
		InputMap.erase_action(action)


func _check(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		print("FAIL ", label)
