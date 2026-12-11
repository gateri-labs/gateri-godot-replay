extends SceneTree
## The easy-setup pieces on plain engine objects: the adapter built from the InputMap, the quick actions JSON, the document's
## exactness field and the best-effort verdict words. No game, no child engine.

var _passed := 0
var _failed := 0


func _initialize() -> void:
	_input_map()
	_quick_actions()
	_generated_palette()
	_exactness()
	await _recording()
	print("EASY_SETUP %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _input_map() -> void:
	for action: String in ["move_left", "move_right", "move_up", "move_down", "jump", "fire", "look_left", "scrub_up", "ui_extra"]:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
	var adapter := GateriInputMapActorAdapter.from_input_map(&"player")
	var profile := adapter.channel_profile()
	_check(profile.has_channel(&"move") and profile.has_channel(&"jump") and profile.has_channel(&"fire"),
			"from_input_map: the move axis and each button are channels")
	_check(not profile.has_channel(&"move_left") and not profile.has_channel(&"ui_accept") and not profile.has_channel(&"ui_extra"),
			"from_input_map: an axis's actions are not also buttons, and ui_* is skipped by default")
	_check(profile.has_channel(&"look_left") and profile.has_channel(&"scrub_up"),
			"from_input_map: a half pair stays a button")
	_check(adapter.validate_setup({}).is_empty(), "from_input_map: every bound action exists")
	_check(GateriInputMapActorAdapter.from_input_map(&"p", {"include_ui": true}).channel_profile().has_channel(&"ui_accept"),
			"from_input_map: include_ui binds the built-in ui actions")
	_check(not GateriInputMapActorAdapter.from_input_map(&"p", {"skip": ["fire"]}).channel_profile().has_channel(&"fire"),
			"from_input_map: skip leaves an action out")
	var overridden := GateriInputMapActorAdapter.from_input_map(&"p", {"axes": {"steer": {"left": "look_left", "right": "fire"}}})
	_check(overridden.channel_profile().has_channel(&"steer") and not overridden.channel_profile().has_channel(&"fire"),
			"from_input_map: a JSON axes override names the pairs")


func _quick_actions() -> void:
	var good := '{\n  "actions": [\n    {"label": "Jump", "hint": "tap", "block": {"kind": "press"}},\n    {"label": "Fire", "block": {"kind": "press"}}\n  ]\n}\n'
	var loaded := GateriQuickActions.parse(good)
	_check((loaded["errors"] as PackedStringArray).is_empty() and (loaded["actions"] as Array).size() == 2, "quick actions: a good file loads")
	_check(GateriQuickActions.parse(GateriQuickActions.to_json(loaded["actions"] as Array[Dictionary]))["actions"] == loaded["actions"],
			"quick actions: to_json reads back to the same list")
	var bad := '{\n  "actions": [\n    {"label": "Jump", "block": {"kind": "press"}},\n    {"label": "Oops", "blok": {}}\n  ]\n}\n'
	var refused := GateriQuickActions.parse(bad, "f.json")
	_check((refused["actions"] as Array).is_empty() and (refused["errors"] as PackedStringArray).size() == 1
			and String((refused["errors"] as PackedStringArray)[0]).begins_with("f.json line 4: entry 2"),
			"quick actions: a bad entry loads nothing and the error names its line (4)")
	_check(not (GateriQuickActions.parse("{ nope", "f.json")["errors"] as PackedStringArray).is_empty(), "quick actions: broken JSON is refused")
	_check((GateriQuickActions.load_file("res://no_such_quick_actions.json")["errors"] as PackedStringArray).is_empty(),
			"quick actions: a missing file is no actions, not an error")


func _generated_palette() -> void:
	var profile := GateriScenarioChannelProfile.new()
	profile.declare(&"steer", GateriScenarioSchema.ChannelKind.VECTOR2, "Steer")
	profile.declare(&"zap", GateriScenarioSchema.ChannelKind.PULSE, "Zap")
	profile.declare(&"boost", GateriScenarioSchema.ChannelKind.PRESS_HOLD, "Boost")
	var actions := GateriQuickActions.generated(profile, [&"reset", &"alpha"] as Array[StringName])
	var labels := PackedStringArray()
	for action: Dictionary in actions:
		labels.append(String(action["label"]))
	_check(labels == PackedStringArray(["Tap Boost", "Hold Boost 0.5 s", "Steer up 0.5 s", "Steer down 0.5 s", "Steer left 0.5 s", "Steer right 0.5 s",
			"Tap Zap", "Run alpha", "Run reset"]), "generated palette: channel id text order, a pulse only taps, four spans, commands last (%s)" % ", ".join(labels))
	var reread := GateriQuickActions.parse(GateriQuickActions.to_json(actions))
	_check((reread["errors"] as PackedStringArray).is_empty() and reread["actions"] == actions, "generated palette: it writes out as a valid quick actions file and reads back")
	var valid := true
	for action: Dictionary in actions:
		var block := (action["block"] as Dictionary).duplicate(true)
		block["id"] = "b1"
		var doc := GateriScenarioDocument.create("p")
		doc.actors.append({"id": "a", "role": "player", "actor_kind": "a", "team": "player", "behavior": "scripted",
				"transform": {"position": [0.0, 0.0, 0.0], "yaw_deg": 0.0}})
		doc.tracks.append({"actor": "a", "blocks": [block]})
		var program := GateriScenarioCompiler.compile(doc, {&"a": profile})
		if not program.errors.is_empty():
			valid = false
			printerr("generated block refused: ", action["label"], " ", program.errors)
	_check(valid and not actions.is_empty(), "generated palette: every entry compiles as a block of the declared actor")
	_check(GateriQuickActions.generated(GateriScenarioChannelProfile.new()).is_empty() and GateriQuickActions.generated(null).is_empty(),
			"generated palette: an actor that declares nothing offers nothing")


func _exactness() -> void:
	var document := GateriScenarioDocument.create("e")
	var before := document.to_dictionary()
	_check(not before.has("exactness") and not document.is_best_effort(), "exactness: exact is the default and is not written")
	var hash_exact := document.content_hash()
	document.exactness = GateriScenarioDocument.EXACTNESS_BEST_EFFORT
	_check(document.to_dictionary().get("exactness", "") == "best_effort" and document.content_hash() == hash_exact,
			"exactness: best_effort is written and is not content, so a tape stays valid")
	_check(GateriScenarioDocument.from_dictionary(document.to_dictionary()).is_best_effort(), "exactness: best_effort round-trips")
	var odd := GateriScenarioDocument.from_dictionary(before.merged({"exactness": "maybe"}))
	_check(not odd.validate().is_empty() and String(odd.validate()[0]).contains("exactness"), "exactness: another word is refused by validate")
	var divergence := {"tick": 42, "divergent_field_count": 3}
	_check(GateriScenarioRunVerdict.inexact_line(divergence) == "REPLAY_INEXACT first_tick=42 fields=3", "verdict: the REPLAY_INEXACT line")
	_check(GateriScenarioRunVerdict.is_inexact({"status": "diverged", "divergence": divergence}, true)
			and not GateriScenarioRunVerdict.is_inexact({"status": "diverged", "divergence": divergence}, false)
			and not GateriScenarioRunVerdict.is_inexact({"status": "failed", "divergence": {}}, true),
			"verdict: only a best-effort divergence is inexact")


## The adapter records: what it samples from `Input` is the exact inverse of what `apply_channel_state` presses, so a take replays the
## same reads, and it emits one snapshot per physics frame while observed (never while the tree is paused).
func _recording() -> void:
	var adapter := GateriInputMapActorAdapter.from_input_map(&"player")
	_check(adapter.records_consumed_intent(), "recording: the adapter records consumed intent")
	var states: Array[Dictionary] = [
		{&"move": {"vector": Vector2(0.5, -1.0)}, &"jump": {"pressed": true, "held": true}, &"fire": {"pressed": false, "held": false}},
		{&"move": {"vector": Vector2(-0.25, 0.75)}, &"jump": {"pressed": false, "held": true}, &"fire": {"pressed": true, "held": true}},
		{&"move": {"vector": Vector2.ZERO}, &"jump": {"pressed": false, "held": false}, &"fire": {"pressed": false, "held": false}},
	]
	for state: Dictionary in states:
		adapter.apply_channel_state(state)
		var sampled := adapter.sample_channel_state()
		_check((sampled[&"move"] as Dictionary)["vector"].is_equal_approx(state[&"move"]["vector"])
				and bool((sampled[&"jump"] as Dictionary)["held"]) == bool(state[&"jump"]["held"])
				and bool((sampled[&"fire"] as Dictionary)["held"]) == bool(state[&"fire"]["held"]),
				"recording: the sample is the inverse of what apply pressed (%s)" % [state[&"move"]["vector"]])
		# And the sample, applied again, presses the same thing.
		adapter.apply_intent_snapshot(adapter.decode_intent_snapshot(sampled))
		_check(adapter.sample_channel_state()[&"move"]["vector"].is_equal_approx(state[&"move"]["vector"]), "recording: a sample replays to the same sample")
	adapter.dispose()
	var snapshots: Array[Dictionary] = []
	adapter.consumed_intent_snapshot.connect(func(snapshot: Dictionary, source: StringName) -> void: snapshots.append({"snapshot": snapshot, "source": source}))
	adapter.start_consumed_intent_observation()
	await physics_frame
	await physics_frame
	_check(snapshots.size() == 2 and snapshots[0]["source"] == &"physical", "recording: one physical snapshot per physics frame while observed (%d)" % snapshots.size())
	paused = true
	await physics_frame
	paused = false
	_check(snapshots.size() == 2, "recording: nothing is sampled while the tree is paused")
	adapter.stop_consumed_intent_observation()
	await physics_frame
	_check(snapshots.size() == 2, "recording: nothing is sampled once observation stops")


func _check(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL ", label)
