class_name BareHost
extends GateriScenarioHost
## The smallest host that runs the runner contract: one actor, no world, the default physics clock.

var _adapters: Dictionary = {}
var _view: BareView
var _game_viewport: SubViewport
var _menu: BareMenu
var _panel: BarePointerPanel
var _probe: BareStepProbe
var _jumper: BareJumper
var _jump_floor: StaticBody3D
## What the workbench asked of the optional seams (`workbench_inspect`, `workbench_set_overlay`), one entry each, in order.
var seam_log := PackedStringArray()


## Live input for a recording: each walker that is being observed reads the arrow keys once a tick, after the runner's head.
func _physics_process(_delta: float) -> void:
	_fail("before_tick_physics")
	for adapter: GateriScenarioActorAdapter in _adapters.values():
		if adapter is BareAdapter:
			(adapter as BareAdapter).read_live_input()


## The marker the video lane films: a picture of the walkers, which no simulation state reads.
func bind(game_viewport: SubViewport) -> PackedStringArray:
	_fail("bind")
	_game_viewport = game_viewport
	_view = BareView.new()
	_view.adapters = Callable(self, "actor_adapters")
	game_viewport.add_child(_view)
	return PackedStringArray()


func teardown() -> void:
	_fail("teardown")
	super.teardown()
	if is_instance_valid(_view):
		_view.free()
	_view = null
	_game_viewport = null


## The divergence clip lane's stamp styles: `BARE_STAMP_STYLE=off` turns the stamp off, a corner name moves it there.
func footage_stamp() -> Dictionary:
	var style := OS.get_environment("BARE_STAMP_STYLE")
	if style == "":
		return {}
	return {"enabled": false} if style == "off" else {"corner": style}


## The marker a host draws at the first divergent tick: a ring on the walker, and one line the lane counts.
func draw_divergence(field: String, recorded: String, replayed: String) -> void:
	if is_instance_valid(_view):
		_view.marked = true
	print("BARE_DRAW_DIVERGENCE %s recorded=%s replayed=%s" % [field, recorded, replayed])


## `BARE_REBUILD=1` opts into the second build before a recording (`rebuild_before_record()`); the default is one build.
func rebuild_before_record() -> bool:
	_fail("rebuild_before_record")
	return OS.get_environment("BARE_REBUILD") == "1"


## One line a build, which the check counts: one build for the recording, one for its exact replay, plus one more with the opt-in.
func build_world(document: GateriScenarioDocument) -> PackedStringArray:
	_fail("build_world")
	print("BARE_BUILD_WORLD")
	teardown_world()
	for actor: Dictionary in document.actors:
		var id := StringName(String(actor.get("id", "")))
		if String(actor.get("actor_kind", "")) == "menu":
			_menu = BareMenu.new()
			_game_viewport.add_child(_menu)
			var menu_adapter := BareMenuAdapter.new(id, _menu)
			# `BARE_DOOR=off` leaves the adapter as it comes: the event door is shut, and the menu never hears a key.
			if OS.get_environment("BARE_DOOR") != "off":
				menu_adapter.set_viewport(_game_viewport).set_event_door(true)
			_adapters[id] = menu_adapter
			continue
		if String(actor.get("actor_kind", "")) == "jumper":
			_adapters[id] = BareJumpAdapter.new(id, _build_jumper())
			continue
		if String(actor.get("actor_kind", "")) == "pointer":
			_panel = BarePointerPanel.new()
			_game_viewport.add_child(_panel)
			_adapters[id] = BarePointerAdapter.new(id, _panel).set_viewport(_game_viewport)
			continue
		if String(actor.get("actor_kind", "")) == "pointer_keys":
			if not InputMap.has_action(&"bare_mark"):
				InputMap.add_action(&"bare_mark")
				var mark_key := InputEventKey.new()
				mark_key.physical_keycode = KEY_M
				InputMap.action_add_event(&"bare_mark", mark_key)
				# A pad button beside the key: the operator's pad is recorded through the door like the key.
				var mark_pad := InputEventJoypadButton.new()
				mark_pad.button_index = JOY_BUTTON_A
				InputMap.action_add_event(&"bare_mark", mark_pad)
			_panel = BarePointerPanel.new()
			_game_viewport.add_child(_panel)
			_adapters[id] = BarePointerKeysAdapter.new(id, _panel).set_viewport(_game_viewport)
			continue
		var adapter := BareAdapter.new(id)
		if String(actor.get("actor_kind", "")) == "seeded_walker":
			adapter.seed_from(document.seed_value)
		if _probe == null:
			_probe = BareStepProbe.new()
			_game_viewport.add_child(_probe)
		adapter.probe = _probe
		_adapters[adapter.actor_id()] = adapter
	return PackedStringArray()


## The edge flow's world: a floor and a capsule on it, in the game viewport, and the one InputMap action its game reads.
func _build_jumper() -> BareJumper:
	if not InputMap.has_action(&"jump"):
		InputMap.add_action(&"jump")
		var key := InputEventKey.new()
		key.physical_keycode = KEY_SPACE
		InputMap.action_add_event(&"jump", key)
		# A pad trigger beside the key, so the flow can show a resting or a pushed pad neither recorded nor replayed.
		var trigger := InputEventJoypadMotion.new()
		trigger.axis = JOY_AXIS_TRIGGER_RIGHT
		trigger.axis_value = 1.0
		InputMap.action_add_event(&"jump", trigger)
	var floor_body := StaticBody3D.new()
	floor_body.name = "JumpFloor"
	var floor_shape := CollisionShape3D.new()
	var slab := BoxShape3D.new()
	slab.size = Vector3(20.0, 1.0, 20.0)
	floor_shape.shape = slab
	floor_body.add_child(floor_shape)
	floor_body.position = Vector3(0.0, -0.5, 0.0)
	_game_viewport.add_child(floor_body)
	_jump_floor = floor_body
	var jumper := BareJumper.new()
	jumper.name = "Jumper"
	var shape := CollisionShape3D.new()
	shape.shape = CapsuleShape3D.new()
	jumper.add_child(shape)
	jumper.position = Vector3(0.0, 1.0, 0.0)
	_game_viewport.add_child(jumper)
	_jumper = jumper
	return jumper


func teardown_world() -> void:
	_fail("teardown_world")
	if is_instance_valid(_jumper):
		_jumper.free()
	_jumper = null
	if is_instance_valid(_jump_floor):
		_jump_floor.free()
	_jump_floor = null
	if is_instance_valid(_probe):
		_probe.free()
	_probe = null
	if is_instance_valid(_menu):
		# One line a world, which the check reads: how many times the menu's buttons were pressed, and which was last.
		print("BARE_MENU activated=%d last=%d" % [_menu.activations, _menu.last_activated])
		_menu.free()
	_menu = null
	if is_instance_valid(_panel):
		# One line a world, which the check reads: the presses the button counted and the cell the item ended in.
		print("BARE_POINTER clicks=%d drops=%d item_slot=%d" % [_panel.clicks, _panel.drops, _panel.item_slot])
		print("BARE_UI late_clicks=%d wheel=%d doubles=%d" % [_panel.late_clicks, _panel.wheel, _panel.doubles])
		print("BARE_KEYS marks=%d events=%d" % [_panel.marks, _panel.key_events])
		_panel.free()
	_panel = null
	for adapter: GateriScenarioActorAdapter in _adapters.values():
		adapter.dispose()
	_adapters.clear()


## The UI targets of the bare panel (`count_button`, `slot_0`, `slot_1`, `wheel_pad`, and `late_button` once a scenario spawns it).
func ui_target_rect(target_id: StringName) -> Rect2:
	return _panel.target_rect(target_id) if is_instance_valid(_panel) else Rect2()


func actor_adapters() -> Dictionary:
	_fail("actor_adapters")
	return _adapters.duplicate()


func clock() -> GateriScenarioClock:
	_fail("clock")
	return GateriScenarioClock.new()


func content_hash() -> String:
	_fail("content_hash")
	return "bare-host-content-1".sha256_text()


## A gameplay camera and an inspection camera, so the workbench's drag-to-inspect has one to move.
func workbench_cameras() -> Array[Dictionary]:
	return [{"id": &"bare_game", "label": "Game", "gameplay": true, "inspect": false}, {"id": &"bare_orbit", "label": "Orbit", "gameplay": false, "inspect": true}]


func workbench_inspect(op: StringName, amount: Vector2) -> void:
	seam_log.append("inspect %s %s" % [op, amount])


func workbench_overlays() -> Array[StringName]:
	return [&"bare_grid"]


func workbench_set_overlay(id: StringName, on: bool) -> void:
	seam_log.append("overlay %s %s" % [id, on])


func workbench_stage_presets() -> Array[StringName]:
	return [&"none", &"bare_arena"]


func workbench_actor_templates() -> Array[Dictionary]:
	return [{"id": &"bare_walker", "label": "Walker", "actor": {"role": "player", "actor_kind": "walker", "team": "player",
			"behavior": "scripted", "transform": {"position": [0.0, 0.0, 0.0], "yaw_deg": 0.0}}}]


## `BARE_FAIL=<hook>` makes that one hook fail the way a script bug does (a call on null: an engine script error, and the hook
## returns nothing), so the hostile-input check can show what a run does with a host that breaks in each seam.
func _fail(hook: String) -> void:
	if OS.get_environment("BARE_FAIL") == hook:
		var nothing: Object = null
		nothing.call(&"hook_failed")


func viewport_size() -> Vector2i:
	_fail("viewport_size")
	return super.viewport_size()


func before_tick() -> void:
	_fail("before_tick")
	super.before_tick()


func cameras() -> Dictionary:
	_fail("cameras")
	return super.cameras()


func channel_profile_for(actor: Dictionary) -> GateriScenarioChannelProfile:
	_fail("channel_profile_for")
	return super.channel_profile_for(actor)


func tape_provenance(document: GateriScenarioDocument) -> Dictionary:
	_fail("tape_provenance")
	return super.tape_provenance(document)


func source_revision() -> String:
	_fail("source_revision")
	return super.source_revision()


func run_report_lines() -> PackedStringArray:
	_fail("run_report_lines")
	return super.run_report_lines()


func begin_run_observation(parent: Node) -> void:
	_fail("begin_run_observation")
	super.begin_run_observation(parent)


func end_run_observation() -> void:
	_fail("end_run_observation")
	super.end_run_observation()


func release_after_free() -> Callable:
	_fail("release_after_free")
	return super.release_after_free()
