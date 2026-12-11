class_name BarePointerKeysAdapter
extends BarePointerAdapter
## The shape of an RTS cursor: a pointer adapter that also declares a key channel (`mark`, the action `bare_mark`), composed
## with an InputMap adapter the way a buyer's cursor adapter is. The panel counts presses of the action, so a take that loses
## the key replays with `marks=0`.

const MARK_CHANNEL := &"mark"
const MARK_ACTION := &"bare_mark"

var _keys: GateriInputMapActorAdapter


func _init(id: StringName, panel: BarePointerPanel) -> void:
	super(id, panel)
	_keys = GateriInputMapActorAdapter.new(id)
	_keys.bind_button(MARK_CHANNEL, MARK_ACTION, GateriScenarioSchema.ChannelKind.PRESS_HOLD)
	_keys.set_event_door(true)
	channel_profile().declare(MARK_CHANNEL, GateriScenarioSchema.ChannelKind.PRESS_HOLD)


func set_viewport(viewport: Viewport) -> GateriPointerActorAdapter:
	_keys.set_viewport(viewport)
	return super(viewport)


## The door tells this adapter a live take runs; returning the adapter it holds is all it takes to pass that on.
func wrapped_adapters() -> Array[GateriScenarioActorAdapter]:
	return [_keys]


func apply_channel_state(state: Dictionary) -> void:
	_keys.apply_channel_state(state)
	super(state)


func encode_channel_state(state: Dictionary) -> Dictionary:
	var packet := super(state)
	packet.merge(_keys.encode_channel_state(state))
	return packet


func apply_intent_snapshot(snapshot: Dictionary) -> void:
	_keys.apply_intent_snapshot(snapshot)
	super(snapshot)


func decode_intent_snapshot(snapshot: Dictionary) -> Dictionary:
	var state := super(snapshot)
	state.merge(_keys.decode_intent_snapshot(snapshot))
	return state


## The panel polls `Input.is_action_just_pressed()`, so a recorded snapshot is applied at the tail of the tick before, as the InputMap
## adapter's own is (the edge then reads on the step the take read it on).
func applies_consumed_intent_between_ticks() -> bool:
	return true


## `BARE_KEYS=blind` leaves the adapter as a buyer who forgot the seam: declared key channel, nothing that samples it.
func samples_door_channels() -> bool:
	return OS.get_environment("BARE_KEYS") != "blind"


func sample_door_channels() -> Dictionary:
	return _keys.sample_channel_state()


func administrative_reset() -> void:
	_keys.administrative_reset()
	super()


func dispose() -> void:
	_keys.dispose()
	super()


func checkpoint_state() -> Dictionary:
	var state := super()
	state["marks"] = _panel.marks
	state["key_events"] = _panel.key_events
	return state
