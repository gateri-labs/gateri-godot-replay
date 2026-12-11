extends SceneTree
## Custody belongs to the action, not to the adapter object: every adapter bound to an action shares one record of the events the
## action held before any adapter took them, and they go back once, in their original order, when the last holder lets go. While the
## workbench idles, custody leaves the built-in `ui_*` actions with the operator (they drive the workbench's own tree and buttons) and
## takes the game's own actions; a replay takes both. A take that begins where a replay stopped (a Pro branch from a checkpoint runs no reset)
## starts with nothing the replay pressed still held. Plain engine input and the InputMap adapter, no scene.

const SHARED := &"custody_probe_shared"
const OTHER := &"custody_probe_other"
## Actions with no device event of their own (a game binds some only to what a recipe presses): nothing restores them when custody ends.
const BARE_LEFT := &"custody_probe_bare_left"
const BARE_RIGHT := &"custody_probe_bare_right"

var _passed := 0
var _failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for action: StringName in [SHARED, OTHER]:
		InputMap.add_action(action, 0.3)
	var key := InputEventKey.new()
	key.physical_keycode = KEY_F13
	InputMap.action_add_event(SHARED, key)
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_X
	InputMap.action_add_event(SHARED, pad)
	var other_key := InputEventKey.new()
	other_key.physical_keycode = KEY_F14
	InputMap.action_add_event(OTHER, other_key)
	_shared_actions()
	_idle_leaves_ui_actions()
	_idle_after_a_replay_gives_ui_back()
	await _branch_take_starts_released()
	_reset_makes_a_chained_run_fresh()
	_reset_does_not_leave_a_survivor_holding()
	for action: StringName in [SHARED, OTHER]:
		InputMap.erase_action(action)
	print("INPUT_CUSTODY_OWNERSHIP %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _events(action: StringName) -> Array:
	var out: Array = []
	for event: InputEvent in InputMap.action_get_events(action):
		out.append(event)
	return out


func _adapter(id: StringName) -> GateriInputMapActorAdapter:
	return GateriInputMapActorAdapter.new(id).bind_button(&"shared", SHARED, GateriScenarioSchema.ChannelKind.PRESS_HOLD)


## A player and a menu actor that both bind one action (`pause`): one record, restored once, in order.
func _shared_actions() -> void:
	var original := _events(SHARED)
	var neutral := {&"shared": {"held": false}}
	var player := _adapter(&"player")
	var menu := _adapter(&"menu")
	player.apply_channel_state(neutral)
	_check(_events(SHARED).is_empty(), "the first adapter takes the action's device events")
	menu.apply_channel_state(neutral)
	_check(_events(SHARED).is_empty(), "a second adapter bound to the same action finds it held and joins it")
	player.administrative_reset()
	_check(_events(SHARED).is_empty(), "when the first lets go the second still holds the action: nothing is put back under its replay")
	menu.dispose()
	_check(_events(SHARED) == original, "the last holder puts the events back, once, the same objects in the same order (%d of %d)" % [_events(SHARED).size(), original.size()])
	player.dispose()
	_check(_events(SHARED) == original, "a holder that already let go changes nothing when it is disposed")

	# Freed holders: the adapter that took the action goes away first, an error that never reached dispose().
	player = _adapter(&"player")
	menu = _adapter(&"menu")
	player.apply_channel_state(neutral)
	menu.apply_channel_state(neutral)
	player = null
	_check(_events(SHARED).is_empty(), "a holder freed mid-replay does not release the adapter that still holds the action")
	menu = null
	_check(_events(SHARED) == original, "and the events are back once the last holder is freed")

	# The door opens: every holder's events come back at once, and the next replay takes them again.
	player = _adapter(&"player")
	menu = _adapter(&"menu")
	player.apply_channel_state(neutral)
	menu.apply_channel_state(neutral)
	GateriInputMapActorAdapter.set_door_live(true)
	_check(_events(SHARED) == original, "a live take gives back every holder's events at once")
	player.apply_channel_state(neutral)
	_check(_events(SHARED) == original, "and no adapter takes them while the door is open")
	GateriInputMapActorAdapter.set_door_live(false)
	player.apply_channel_state(neutral)
	_check(_events(SHARED).is_empty(), "an adapter whose record the door emptied takes the action again once the take is over")
	player.dispose()
	_check(_events(SHARED) == original, "and gives it back on dispose")
	menu.dispose()
	_check(_events(SHARED) == original, "a holder the door released has nothing left to give back")


## The workbench applies neutral input while idle: the game's actions are held, the built-in `ui_*` ones stay with the operator.
func _idle_leaves_ui_actions() -> void:
	var ui_events := _events(&"ui_accept")
	_check(not ui_events.is_empty(), "the engine's ui_accept holds its default keys")
	var adapter := GateriInputMapActorAdapter.new(&"menu")
	adapter.bind_button(&"accept", &"ui_accept", GateriScenarioSchema.ChannelKind.PRESS_HOLD)
	adapter.bind_button(&"other", OTHER, GateriScenarioSchema.ChannelKind.PRESS_HOLD)
	var other_events := _events(OTHER)
	var neutral := {&"accept": {"held": false}, &"other": {"held": false}}
	GateriInputMapActorAdapter.set_idle_apply(true)
	adapter.apply_channel_state(neutral)
	GateriInputMapActorAdapter.set_idle_apply(false)
	_check(_events(&"ui_accept") == ui_events, "idle: the workbench's own arrow keys and Enter still reach the workbench (ui_accept keeps %d of %d events)" % [_events(&"ui_accept").size(), ui_events.size()])
	_check(_events(OTHER).is_empty(), "idle: the game's own action is held off")
	adapter.apply_channel_state(neutral)
	_check(_events(&"ui_accept").is_empty() and _events(OTHER).is_empty(), "a replay takes both, though the idle apply came first")
	adapter.administrative_reset()
	_check(_events(&"ui_accept") == ui_events and _events(OTHER) == other_events, "and one reset gives both back")
	adapter.dispose()


## A replay takes every bound action, `ui_*` included; the workbench then idles with neutral input and no reset in between. The idle
## apply steps custody down: the built-in actions go back to the operator (focus navigation works), the game's own stay held.
func _idle_after_a_replay_gives_ui_back() -> void:
	var ui_events := _events(&"ui_accept")
	var other_events := _events(OTHER)
	var adapter := GateriInputMapActorAdapter.new(&"menu")
	adapter.bind_button(&"accept", &"ui_accept", GateriScenarioSchema.ChannelKind.PRESS_HOLD)
	adapter.bind_button(&"other", OTHER, GateriScenarioSchema.ChannelKind.PRESS_HOLD)
	var neutral := {&"accept": {"held": false}, &"other": {"held": false}}
	adapter.apply_channel_state(neutral)
	_check(_events(&"ui_accept").is_empty() and _events(OTHER).is_empty(), "a replay holds ui_accept and the game's action")
	GateriInputMapActorAdapter.set_idle_apply(true)
	adapter.apply_channel_state(neutral)
	_check(_events(&"ui_accept") == ui_events, "back to idle after a full replay: ui_accept is the operator's again (%d of %d events)" % [_events(&"ui_accept").size(), ui_events.size()])
	_check(_events(OTHER).is_empty(), "and the game's own action stays held")
	GateriInputMapActorAdapter.set_idle_apply(false)
	adapter.apply_channel_state(neutral)
	_check(_events(&"ui_accept").is_empty() and _events(OTHER).is_empty(), "the next replay takes ui_accept again")
	adapter.dispose()
	_check(_events(&"ui_accept") == ui_events and _events(OTHER) == other_events, "and dispose gives both back")


## A reset empties the custody table under an adapter that survives it. The adapter must notice and take its actions again: a reset
## that zeroed the epoch would match an adapter that last saw epoch 0 and leave it believing it holds what the table no longer does.
func _reset_does_not_leave_a_survivor_holding() -> void:
	GateriInputMapActorAdapter.reset_process_state()
	var original := _events(SHARED)
	var survivor := _adapter(&"survivor")
	var neutral := {&"shared": {"held": false}}
	survivor.apply_channel_state(neutral)
	_check(_events(SHARED).is_empty(), "the survivor holds the action")
	var found := GateriInputMapActorAdapter.reset_process_state()
	_check("_custody_table" in found and _events(SHARED) == original, "the reset names the held record and puts the events back")
	survivor.apply_channel_state(neutral)
	_check(_events(SHARED).is_empty(), "an adapter that survived the reset takes custody again on its next state, so a replay owns its action")
	survivor.dispose()
	_check(_events(SHARED) == original, "and gives it back on dispose")
	GateriInputMapActorAdapter.reset_process_state()


## A branch from a checkpoint restores the world by replay and begins its take with no reset: the observation that starts the take
## lets go of what the tape held, or a character keeps running with nobody holding a key.
func _branch_take_starts_released() -> void:
	for action: StringName in [BARE_LEFT, BARE_RIGHT]:
		InputMap.add_action(action, 0.3)
	var adapter := GateriInputMapActorAdapter.new(&"player").bind_axis(&"move", BARE_LEFT, BARE_RIGHT)
	adapter.apply_intent_snapshot({&"move": {"vector": Vector2(1.0, 0.0)}})
	_check(Input.is_action_pressed(BARE_RIGHT), "the tape's held input is pressed at the branch tick")
	adapter.start_consumed_intent_observation()
	_check(not Input.is_action_pressed(BARE_RIGHT) and Input.get_action_strength(BARE_RIGHT) == 0.0, "the take's first sample finds it let go")
	await physics_frame
	var sampled := adapter.sample_channel_state()
	_check((sampled[&"move"] as Dictionary)["vector"] == Vector2.ZERO, "and the take records no input until the operator presses something")
	adapter.stop_consumed_intent_observation()
	adapter.dispose()
	for action: StringName in [BARE_LEFT, BARE_RIGHT]:
		InputMap.erase_action(action)


## Two runs in one process. The first leaves a door live, the idle flag on and a held custody record (its adapter never disposed).
## `reset_process_state()` names exactly those four statics, hands the events back, and the second run behaves as the first did in a
## fresh process; without the reset it does not (negative control: the live door stops the second run taking custody at all).
func _reset_makes_a_chained_run_fresh() -> void:
	GateriInputMapActorAdapter.reset_process_state()
	var original := _events(SHARED)
	var script := GateriInputMapActorAdapter as GDScript
	var fresh := _run_once(&"fresh")
	_check(fresh == [true, true], "a fresh run takes custody and gives it back")
	_check(GateriInputMapActorAdapter.reset_process_state().is_empty(), "a clean process has nothing to reset")

	var first := _adapter(&"first")
	first.apply_channel_state({&"shared": {"held": false}})
	GateriInputMapActorAdapter.set_idle_apply(true)
	GateriInputMapActorAdapter.set_door_live(true)
	GateriInputMapActorAdapter.set_door_live(false)
	GateriInputMapActorAdapter.set_door_live(true)
	_check(not (script.get("_custody_table") as Dictionary).is_empty() or script.get("_custody_epoch") != 0, "the first run leaves process state behind")

	# Negative control: the next run inherits the live door and takes nothing.
	var inherited := _run_once(&"inherited")
	_check(inherited != fresh, "without the reset a chained run differs from a fresh one")

	var found := GateriInputMapActorAdapter.reset_process_state()
	_check(found == PackedStringArray(["_door_live", "_idle_apply"]), "the reset names what it found: %s" % [found])
	_check(_events(SHARED) == original, "the InputMap is intact after the reset")
	_check(not script.get("_door_live") and not script.get("_idle_apply") and (script.get("_custody_table") as Dictionary).is_empty(), "the door, the idle flag and the record hold their post-boot values")
	_check(_run_once(&"chained") == fresh, "a run after the reset equals the fresh run")
	_check(GateriInputMapActorAdapter.reset_process_state().is_empty(), "a second reset finds nothing")
	first = null

	# A custody record still held: the reset hands the events back.
	var holder := _adapter(&"holder")
	holder.apply_channel_state({&"shared": {"held": false}})
	_check(_events(SHARED).is_empty(), "the holder took the action")
	_check("_custody_table" in GateriInputMapActorAdapter.reset_process_state(), "a held record is named")
	_check(_events(SHARED) == original, "and its events are back in the original order")
	holder.dispose()


## One run: take custody, report that the action's events left, dispose, report that they came back.
func _run_once(id: StringName) -> Array:
	var adapter := _adapter(id)
	adapter.apply_channel_state({&"shared": {"held": false}})
	var took := _events(SHARED).is_empty()
	adapter.dispose()
	return [took, not _events(SHARED).is_empty()]


func _check(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		print("FAIL ", label)
