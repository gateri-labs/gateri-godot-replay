extends SceneTree
## Runtime contract for scenario scheduling, input edges, terminal closure and exact playback.
## Uses a semantic fake adapter, but the real GateriScenarioRunner/Compiler/Tape implementation. The
## adversarial matrix below models the post-policy packet the production adapter consumes: camera
## look remains a semantic input beside movement and action edges, while replay must not consult a
## physical fallback when a tape has a gap.

const Schema := preload("res://addons/gateri_replay/core/GateriScenarioSchema.gd")
const RuntimeDomain := preload("res://addons/gateri_replay/core/GateriScenarioRuntimeDomain.gd")
## The one game-shaped part of this contract: the checkpoint-schema binding a tape records. The game's file reads its adapters;
## `tools/check.sh` copies this test into a project that holds the addon and nothing else, with a stand-in at the same path.
const Binding := preload("res://fixtures/RunnerCheckpointBinding.gd")

var _passed := 0
var _failed := 0
var _last_result: Dictionary = {}
var _runner: GateriScenarioRunner
var _adapter: _FakeAdapter
var _consumer: _FakeConsumer


class _FakeAdapter extends GateriScenarioActorAdapter:
	var profile := GateriScenarioChannelProfile.new()
	var pending: Dictionary = {}
	var consumed: Array[Dictionary] = []
	var source_kinds: Array[StringName] = []
	var physical_fallbacks := 0
	var physical_state: Dictionary = {}
	var corrupt_next_snapshot := false
	var command_resets := 0
	var add_unexpected_field_next_snapshot := false
	## Ticks whose consumed snapshot is corrupted as it is consumed, as a set. Models a transient
	## off-cadence fault: a tick that diverges and is back the next one, between two checkpoints.
	var corrupt_ticks: Dictionary = {}
	var reset_count := 0
	## Merged into the checkpoint state: a value the replay contract refuses (a Node) is a game that put one there.
	var checkpoint_extra: Dictionary = {}
	## True: the telemetry packet carries a leaf no declared channel owns, as an adapter that forgot one writes.
	var stray_packet_leaf := false

	func _init() -> void:
		profile.declare(&"move", Schema.ChannelKind.VECTOR2)
		profile.declare(&"look", Schema.ChannelKind.VECTOR2)
		profile.declare(&"sprint", Schema.ChannelKind.LEVEL)
		profile.declare(&"jump", Schema.ChannelKind.PRESS_HOLD)
		profile.declare(&"guard", Schema.ChannelKind.PRESS_HOLD)
		profile.declare(&"light", Schema.ChannelKind.PRESS_HOLD_RELEASE)
		profile.declare(&"heavy", Schema.ChannelKind.PRESS_HOLD_RELEASE)
		profile.declare(&"dash", Schema.ChannelKind.PULSE)
		profile.declare(&"lock", Schema.ChannelKind.PULSE)
		physical_state = profile.neutral_state()

	func actor_id() -> StringName:
		return &"player"

	func channel_profile() -> GateriScenarioChannelProfile:
		return profile

	func apply_channel_state(state: Dictionary) -> void:
		pending = state.duplicate(true)
		source_kinds.append(&"channel")

	func encode_channel_state(state: Dictionary) -> Dictionary:
		return state.duplicate(true)

	func apply_intent_snapshot(snapshot: Dictionary) -> void:
		pending = snapshot.duplicate(true)
		source_kinds.append(&"snapshot")

	func decode_intent_snapshot(snapshot: Dictionary) -> Dictionary:
		return snapshot.duplicate(true)

	func observe() -> Dictionary:
		var pending_move := Vector2.ZERO
		if pending.has(&"move"):
			pending_move = ((pending.get(&"move", {}) as Dictionary).get(&"vector", Vector2.ZERO)) as Vector2
		return {"position": Vector3.ZERO, "grounded": true, "pending_move": pending_move}

	func checkpoint_state() -> Dictionary:
		var state := {
			"consumed_count": consumed.size(),
			"last": consumed.back().duplicate(true) if not consumed.is_empty() else {},
		}
		state.merge(checkpoint_extra)
		return state

	func sample_channels(_channel_ids: PackedStringArray) -> Dictionary:
		return {"stray": 1} if stray_packet_leaf else {}

	func administrative_reset() -> void:
		pending.clear()
		reset_count += 1

	func supports_command(command_id: StringName) -> bool:
		return command_id == &"reset_actor"

	func command_ids() -> Array[StringName]:
		return [&"reset_actor"]

	func execute_command(command_id: StringName, _params: Dictionary) -> Dictionary:
		if command_id != &"reset_actor":
			return {"error": "unsupported command"}
		# A reset clears the queued intent. The tick's taped snapshot is what the recording re-queued after it.
		pending.clear()
		command_resets += 1
		return {"reset": true}

	func consume_pending() -> void:
		var consumed_state: Dictionary
		if pending.is_empty():
			physical_fallbacks += 1
			source_kinds.append(&"physical")
			consumed_state = physical_state.duplicate(true)
		else:
			consumed_state = pending.duplicate(true)
		if corrupt_next_snapshot or corrupt_ticks.has(consumed.size()):
			var look := consumed_state.get(&"look", {}) as Dictionary
			look[&"vector"] = Vector2(999.0, -999.0)
			consumed_state[&"look"] = look
			corrupt_next_snapshot = false
		elif add_unexpected_field_next_snapshot:
			consumed_state[&"unexpected_physical_mouse_state"] = true
			add_unexpected_field_next_snapshot = false
		consumed.append(consumed_state)
		pending.clear()

	func clear_run_evidence() -> void:
		pending.clear()
		consumed.clear()
		source_kinds.clear()
		physical_fallbacks = 0
		corrupt_next_snapshot = false
		command_resets = 0
		corrupt_ticks.clear()
		add_unexpected_field_next_snapshot = false
		checkpoint_extra = {}
		stray_packet_leaf = false


class _FakeCommandAdapter extends GateriScenarioActorAdapter:
	var profile := GateriScenarioChannelProfile.new()
	var remaining_ticks := 0
	var position_ticks := 0
	var command_count := 0
	var apply_count := 0

	func actor_id() -> StringName:
		return &"enemy"

	func channel_profile() -> GateriScenarioChannelProfile:
		return profile

	func apply_channel_state(_state: Dictionary) -> void:
		apply_count += 1
		if remaining_ticks > 0:
			position_ticks += 1
			remaining_ticks -= 1

	func observe() -> Dictionary:
		return {"position_ticks": position_ticks}

	func checkpoint_state() -> Dictionary:
		return {"position_ticks": position_ticks, "remaining_ticks": remaining_ticks}

	func supports_command(command_id: StringName) -> bool:
		return command_id == &"advance"

	func command_ids() -> Array[StringName]:
		return [&"advance"]

	func execute_command(command_id: StringName, params: Dictionary) -> Dictionary:
		if command_id != &"advance":
			return {"error": "unsupported command"}
		remaining_ticks = maxi(0, int(params.get("ticks", 0)))
		command_count += 1
		return {"ticks": remaining_ticks}

	func administrative_reset() -> void:
		remaining_ticks = 0

	func clear_run_evidence() -> void:
		remaining_ticks = 0
		position_ticks = 0
		command_count = 0
		apply_count = 0


class _FakeConsumer extends Node:
	var adapter: _FakeAdapter
	var runner: GateriScenarioRunner

	func _ready() -> void:
		process_physics_priority = 0

	func _physics_process(_delta: float) -> void:
		if adapter != null and runner != null and runner.state == GateriScenarioRunner.State.RUNNING:
			adapter.consume_pending()


class _FakeTimeAuthority extends GateriScenarioClock:
	var calls: Array[Dictionary] = []
	var _baseline_scale := float(Engine.time_scale)
	var _baseline_ticks := int(Engine.physics_ticks_per_second)
	var _base_speed := 1.0

	func review_speed() -> float:
		return _base_speed

	func set_review_speed(speed: float, preserve_physics_precision: bool) -> bool:
		calls.append({"speed": speed, "preserve_physics_precision": preserve_physics_precision})
		_base_speed = speed
		Engine.time_scale = _baseline_scale * speed
		var tick_multiplier := maxf(1.0, speed) if preserve_physics_precision else 1.0
		Engine.physics_ticks_per_second = maxi(1, roundi(float(_baseline_ticks) * tick_multiplier))
		return true


class _RejectingTimeAuthority extends GateriScenarioClock:
	var calls := 0

	func set_review_speed(_speed: float, _preserve_physics_precision: bool) -> bool:
		calls += 1
		return false


## A simulation that steps itself at its own rate: the runner's physics hooks stay idle and the test is the game,
## calling `begin_tick()` and `end_tick()` around each step.
class _SteppedClock extends GateriScenarioClock:
	var rate := 60

	func tick_source() -> TickSource:
		return TickSource.HOST_STEPPED

	func tick_rate() -> int:
		return rate

	func time_scale() -> float:
		return 1.0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_adapter = _FakeAdapter.new()
	_consumer = _FakeConsumer.new()
	_consumer.adapter = _adapter
	get_root().add_child(_consumer)
	_runner = GateriScenarioRunner.new()
	_runner.run_finished.connect(_on_run_finished)
	get_root().add_child(_runner)
	_consumer.runner = _runner

	await _test_edge_lifecycle_and_exact_replay()
	await _test_pre_tick_telemetry_is_phase_equivalent_in_exact_replay()
	await _test_command_only_adapter_ticks_identically_in_exact_replay()
	await _test_same_tick_reset_and_held_intent_replays_in_record_order()
	await _test_adjacent_bounded_axis_replacement_has_no_neutral_tick()
	await _test_scaled_clock_profile_and_exact_seek()
	await _test_synchronous_start_failure_publishes_fresh_result()
	await _test_adversarial_camera_relative_and_mixed_exact_replay()
	await _test_off_cadence_divergence_needs_per_tick_proof()
	await _test_administrative_stop_does_not_manufacture_release()
	await _test_recorded_terminal_closure_stays_administrative_on_recipe_replay()
	await _test_host_stepped_clock_runs_the_physics_schedule()
	await _test_recording_whose_stream_fails_fails_with_its_message()
	await _test_recording_with_a_refused_semantic_state_fails_at_its_first_tick()
	_test_interactive_recorder_closes_a_hold_administratively_and_derives_a_recipe()
	_test_derive_recipe_survives_a_take_that_ends_holding_a_direction()
	_test_new_uuid_leaves_the_global_random_stream_alone()

	_runner.dispose()
	_consumer.adapter = null
	_runner.queue_free()
	_consumer.queue_free()
	_runner = null
	_consumer = null
	_adapter = null
	await process_frame
	print("DETERMINISTIC_SCENARIO_RUNNER %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _test_edge_lifecycle_and_exact_replay() -> void:
	var document := _document([
		_block(Schema.ACTION_TAP, {"channel": "light", "duration_s": 0.01}),
		_block(Schema.ACTION_DOWN, {"channel": "guard"}),
		_block(Schema.ACTION_WAIT, {"duration_s": 0.02}),
		_block(Schema.ACTION_UP, {"channel": "guard"}),
		_block(Schema.ACTION_DOWN, {"channel": "heavy"}),
		_block(Schema.ACTION_END),
	])
	var program := GateriScenarioCompiler.compile(document, {&"player": _adapter.profile})
	_check(program.errors.is_empty(), "edge-lifecycle recipe compiles")
	var wrong_recipe_adapter := _FakeCommandAdapter.new()
	var wrong_recipe_identity_errors := _runner.configure(program, {&"player": wrong_recipe_adapter})
	_check(_errors_contain(wrong_recipe_identity_errors, "bound to adapter identity enemy"), "recipe runner rejects an adapter bound under the wrong actor identity")
	var unexpected_recipe_actor_errors := _runner.configure(program, {&"player": _adapter, &"intruder": _adapter})
	_check(_errors_contain(unexpected_recipe_actor_errors, "bound unexpected actor intruder"), "recipe runner rejects a live actor outside the compiled authority set")
	_adapter.clear_run_evidence()
	var announced_checkpoints: Array[Dictionary] = []
	var on_checkpoint := func(tick: int, gameplay_us: int, state: Dictionary) -> void:
		announced_checkpoints.append({"tick": tick, "gameplay_us": gameplay_us, "state": state})
	_runner.checkpoint_recorded.connect(on_checkpoint)
	var recipe_result := await _run_program(program)
	_runner.checkpoint_recorded.disconnect(on_checkpoint)
	_check(String(recipe_result.get("status", "")) == "completed", "edge-lifecycle recipe completes")
	_check(not announced_checkpoints.is_empty() and announced_checkpoints == _runner.checkpoints(), "every checkpoint the run keeps was announced as it was sampled, in order, with its state")
	_check(_runner.checkpoint_count() == announced_checkpoints.size(), "checkpoint_count is the size of checkpoints() without the copy")
	var recipe_telemetry := _runner.telemetry_samples()
	var shared_samples := _runner.shared_telemetry_samples()
	_check(not shared_samples.is_empty() and shared_samples == recipe_telemetry, "shared telemetry samples hold what the copying accessor returns")
	var recipe_terminal_sample := recipe_telemetry.back() as Dictionary if not recipe_telemetry.is_empty() else {}
	_check(_runner.completed_tick() == int(recipe_terminal_sample.get("tick", -2)), "completed-tick latch preserves the terminal telemetry tick after recipe finish")
	_check(_runner.completed_gameplay_us() == int(recipe_terminal_sample.get("gameplay_us", -2)), "completed-tick latch preserves the terminal telemetry gameplay time after recipe finish")
	_check(_runner.completed_tick() == int(recipe_result.get("ticks", 0)) - 1, "completed-tick identity remains the produced terminal tick while current tick is the next cursor")
	_check(_adapter.physical_fallbacks == 0, "recipe owns every actor input tick without physical fallback")
	_check(_adapter.consumed.size() == int(recipe_result.get("ticks", -1)), "terminal queued state is consumed before administrative finish")

	var light_pressed := _matching_ticks(_adapter.consumed, &"light", &"pressed")
	var light_released := _matching_ticks(_adapter.consumed, &"light", &"released")
	var guard_pressed := _matching_ticks(_adapter.consumed, &"guard", &"pressed")
	var guard_held := _matching_ticks(_adapter.consumed, &"guard", &"held")
	var heavy_pressed := _matching_ticks(_adapter.consumed, &"heavy", &"pressed")
	var heavy_released := _matching_ticks(_adapter.consumed, &"heavy", &"released")
	_check(light_pressed.size() == 1 and light_released.size() == 1, "Tap emits exactly one light press and one light release")
	_check(guard_pressed.size() == 1 and not guard_held.is_empty(), "guard Down begins with one press and sustains its held level")
	_check(_first_false_after(_adapter.consumed, &"guard", &"held", guard_held.back()), "guard Up is represented by the held-level falling edge")
	_check(heavy_pressed.size() == 1 and heavy_released.size() == 1, "unmatched heavy Down AUTO-CLOSES after one real press")
	_check(heavy_pressed[0] < heavy_released[0], "AUTO-CLOSED release never erases or shares the press tick")
	_check(not _same_tick_edges(_adapter.consumed, &"heavy"), "one channel never receives press and release on the same tick")
	var auto_closed := false
	for span: Dictionary in (recipe_result.get("observed_spans", []) as Array):
		if StringName(span.get("channel", "")) == &"heavy" and StringName(span.get("closure", "")) == Schema.CLOSURE_AUTO:
			auto_closed = true
	_check(auto_closed, "runtime evidence labels unmatched terminal hold AUTO-CLOSED")

	var generated_inputs := _runner.input_trace()
	var generated_states := _adapter.consumed.duplicate(true)
	var generated_hash := String(recipe_result.get("final_state_hash", ""))
	var tape := GateriScenarioTape.create(program.content_hash, document.seed_value, _runner.initial_semantic_state(), Engine.physics_ticks_per_second, GateriScenarioTape.KIND_GENERATED)
	for segment: Dictionary in _runner.clock_segments():
		_check(tape.record_clock_segment(int(segment.get("start_tick", 0)), segment).is_empty(), "generated clock segment records")
	for entry: Dictionary in generated_inputs:
		_check(tape.record_intent_snapshot(
			int(entry.get("tick", 0)), StringName(entry.get("actor_id", "")),
			entry.get("intent", {}) as Dictionary, int(entry.get("gameplay_us", 0)),
			int(entry.get("clock_segment", 0)), StringName(entry.get("source_kind", "generated")),
		).is_empty(), "generated semantic input records in order")
	var tape_errors := tape.validate(program.content_hash)
	_check(tape_errors.is_empty(), "generated exact tape validates against recipe content: %s" % tape_errors)

	# Runner-level exact replay must fail closed even when a direct harness caller skips the UI's
	# compatibility preflight. A tape is evidence for its recorded cadence/content only.
	var live_ticks_before_mismatch := Engine.physics_ticks_per_second
	Engine.physics_ticks_per_second = live_ticks_before_mismatch + 1
	var cadence_errors := _runner.configure_exact(tape, {&"player": _adapter})
	_check(_errors_contain(cadence_errors, "base physics rate"), "direct exact runner refuses a tape recorded at a different live physics cadence")
	Engine.physics_ticks_per_second = live_ticks_before_mismatch
	var content_errors := _runner.configure_exact(tape, {&"player": _adapter}, null, "f".repeat(64))
	_check(not content_errors.is_empty(), "direct exact runner refuses an explicitly mismatched content revision")
	# The runtime domain binds every exact replay whatever the caller supplies: a created tape records this
	# process's domain, and one recorded in another domain, or in none, is refused by name, never replayed.
	var here := String(tape.content_hashes.get(RuntimeDomain.CONTENT_KEY, ""))
	_check(here == RuntimeDomain.id(), "a created tape records this process's runtime domain: %s" % here)
	# A caller cannot supply the domain: copying an old tape's content map into a new tape must not forge its domain.
	var forged := GateriScenarioTape.create(program.content_hash, document.seed_value, {}, Engine.physics_ticks_per_second,
		GateriScenarioTape.KIND_GENERATED, {RuntimeDomain.CONTENT_KEY: "0".repeat(RuntimeDomain.ID_LENGTH), "action_motion": "a".repeat(64)})
	_check(String(forged.content_hashes.get(RuntimeDomain.CONTENT_KEY, "")) == RuntimeDomain.id()
		and String(forged.content_hashes.get("action_motion", "")) == "a".repeat(64),
		"a supplied runtime domain is overwritten with this run's at creation; the other domains are kept")
	var same_domain := _runner.configure_exact(tape, {&"player": _adapter}, null, program.content_hash)
	_check(same_domain.is_empty(), "a tape from this runtime domain configures: %s" % same_domain)
	tape.content_hashes = {RuntimeDomain.CONTENT_KEY: "0".repeat(RuntimeDomain.ID_LENGTH)}
	var foreign_domain := _runner.configure_exact(tape, {&"player": _adapter}, null, program.content_hash)
	_check(_errors_contain(foreign_domain, RuntimeDomain.REFUSAL), "a tape recorded in another runtime domain is refused as FOREIGN_DOMAIN")
	tape.content_hashes = {}
	var no_domain := _runner.configure_exact(tape, {&"player": _adapter}, null, program.content_hash)
	_check(_errors_contain(no_domain, RuntimeDomain.REFUSAL), "a tape that records no runtime domain is refused as FOREIGN_DOMAIN")
	# Content identity is more than the combat moveset. A tape records every gameplay-content domain
	# it consumed. Missing live evidence for a recorded domain cannot prove compatibility, and from
	# envelope v3 a live domain the tape never recorded cannot either -- that is what binds the
	# player's rules and checkpoint packet. An older tape is diagnostic-only.
	tape.content_hashes = {"action_motion": "a".repeat(64), RuntimeDomain.CONTENT_KEY: here}
	var domain_ok := _runner.configure_exact(tape, {&"player": _adapter}, null, program.content_hash,
		{"action_motion": "a".repeat(64)})
	_check(domain_ok.is_empty(), "exact runner accepts a tape whose content domains all match: %s" % domain_ok)
	var domain_drift := _runner.configure_exact(tape, {&"player": _adapter}, null, program.content_hash,
		{"action_motion": "b".repeat(64)})
	_check(_errors_contain(domain_drift, "action_motion content"),
		"exact runner refuses a tape recorded against different authored-motion content")
	var domain_unknown := _runner.configure_exact(tape, {&"player": _adapter}, null, program.content_hash,
		{"some_future_domain": "c".repeat(64)})
	_check(_errors_contain(domain_unknown, "cannot verify recorded action_motion"),
		"exact runner refuses a recorded domain the runtime cannot verify")
	var extra_live_domain := _runner.configure_exact(tape, {&"player": _adapter}, null, program.content_hash,
		{"action_motion": "a".repeat(64), "player_rules": "c".repeat(64)})
	_check(_errors_contain(extra_live_domain, "did not record player_rules"),
		"a v3 tape that never recorded a domain the runtime binds is refused (a rule change cannot hide)")
	tape.content_hashes = {"action_motion": "a".repeat(64), "player_rules": "c".repeat(64), RuntimeDomain.CONTENT_KEY: here}
	var bound := _runner.configure_exact(tape, {&"player": _adapter}, null, program.content_hash,
		{"action_motion": "a".repeat(64), "player_rules": "c".repeat(64)})
	_check(bound.is_empty(), "and accepted once it recorded every live domain: %s" % bound)
	var rules_drift := _runner.configure_exact(tape, {&"player": _adapter}, null, program.content_hash,
		{"action_motion": "a".repeat(64), "player_rules": "d".repeat(64)})
	_check(_errors_contain(rules_drift, "player_rules content"),
		"a tape recorded under different player rules is refused while combat and motion content match")
	# The same binding guards the checkpoint packet itself: a tape's checkpoints are only comparable
	# with the packet they were taken with, so a stale packet is refused by name, never silently
	# accepted. The live value comes from the adapter's own schema const, so this stays the refusal
	# proof across future bumps.
	var live_schema := Binding.live()
	var stale_schema := Binding.stale_player()
	var stale_enemy := Binding.stale_enemy()
	tape.content_hashes = {"action_motion": "a".repeat(64), "player_rules": "c".repeat(64), "checkpoint_schema": stale_enemy, RuntimeDomain.CONTENT_KEY: here}
	var enemy_drift := _runner.configure_exact(tape, {&"player": _adapter}, null, program.content_hash,
		{"action_motion": "a".repeat(64), "player_rules": "c".repeat(64), "checkpoint_schema": live_schema})
	_check(_errors_contain(enemy_drift, "checkpoint_schema content"),
		"a tape recorded under an older enemy checkpoint packet is refused by name")
	tape.content_hashes = {"action_motion": "a".repeat(64), "player_rules": "c".repeat(64), "checkpoint_schema": stale_schema, RuntimeDomain.CONTENT_KEY: here}
	var schema_drift := _runner.configure_exact(tape, {&"player": _adapter}, null, program.content_hash,
		{"action_motion": "a".repeat(64), "player_rules": "c".repeat(64), "checkpoint_schema": live_schema})
	_check(_errors_contain(schema_drift, "checkpoint_schema content"),
		"a tape recorded under an older checkpoint packet is refused while rules and motion content match")
	tape.content_hashes = {"action_motion": "a".repeat(64), "player_rules": "c".repeat(64), RuntimeDomain.CONTENT_KEY: here}
	var schema_missing := _runner.configure_exact(tape, {&"player": _adapter}, null, program.content_hash,
		{"action_motion": "a".repeat(64), "player_rules": "c".repeat(64), "checkpoint_schema": live_schema})
	_check(_errors_contain(schema_missing, "did not record checkpoint_schema"),
		"a tape that never recorded its checkpoint packet is refused once the runtime binds it")
	tape.content_hashes = {"action_motion": "a".repeat(64), "player_rules": "c".repeat(64), "checkpoint_schema": live_schema, RuntimeDomain.CONTENT_KEY: here}
	var schema_ok := _runner.configure_exact(tape, {&"player": _adapter}, null, program.content_hash,
		{"action_motion": "a".repeat(64), "player_rules": "c".repeat(64), "checkpoint_schema": live_schema})
	_check(schema_ok.is_empty(), "and accepted once it records the live checkpoint packet: %s" % schema_ok)
	tape.content_hashes = {}
	tape.envelope_version = 2
	var domain_legacy := _runner.configure_exact(tape, {&"player": _adapter}, null, program.content_hash,
		{"action_motion": "b".repeat(64)})
	_check(_errors_contain(domain_legacy, "convert it to a recipe"),
		"a tape from before the binding envelope is diagnostic-only against a runtime that binds domains")
	# A tape from before the runtime domain cannot say which machine it came from, so it is no longer exact evidence even for
	# a caller that binds no content: that was a silent cross-domain pass.
	var legacy_unbound := _runner.configure_exact(tape, {&"player": _adapter}, null, program.content_hash)
	_check(_errors_contain(legacy_unbound, RuntimeDomain.REFUSAL), "and is refused as FOREIGN_DOMAIN for a caller that binds none")
	tape.envelope_version = GateriScenarioTape.TAPE_ENVELOPE_VERSION
	tape.content_hashes = {RuntimeDomain.CONTENT_KEY: here}

	var missing_actor_errors := _runner.configure_exact(tape, {}, null, program.content_hash)
	_check(_errors_contain(missing_actor_errors, "requires adapter for recorded actor player"), "direct exact runner refuses to discard a recorded actor whose adapter is missing")
	var unexpected_actor_errors := _runner.configure_exact(tape, {&"player": _adapter, &"intruder": _adapter}, null, program.content_hash)
	_check(_errors_contain(unexpected_actor_errors, "bound unexpected actor intruder"), "direct exact runner refuses an extra live actor outside the tape's semantic authority set")
	var wrong_exact_identity_errors := _runner.configure_exact(tape, {&"player": _FakeCommandAdapter.new()}, null, program.content_hash)
	_check(_errors_contain(wrong_exact_identity_errors, "bound to adapter identity enemy"), "direct exact runner refuses an adapter bound under the wrong recorded actor identity")

	# Configuration can only prove tape/runtime compatibility. After administrative reset, exact
	# replay must also prove the live actor state is the tape's recorded pre-tick-zero state.
	_adapter.clear_run_evidence()
	var initial_guard_errors := _runner.configure_exact(tape, {&"player": _adapter}, null, program.content_hash)
	_check(initial_guard_errors.is_empty(), "exact initial-state guard configures against compatible tape")
	_adapter.consumed.append({"unexpected_initial_state": true})
	_runner.start(GateriScenarioRunner.Mode.EXACT_TAPE)
	_check(_runner.state == GateriScenarioRunner.State.FAILED and _runner.completed_tick() == -1, "exact replay refuses a mismatched live initial semantic state before tick 0")

	_adapter.clear_run_evidence()
	_last_result.clear()
	var exact_errors := _runner.configure_exact(tape, {&"player": _adapter}, null, program.content_hash)
	_check(exact_errors.is_empty(), "exact tape configures without resampling or content drift: %s" % exact_errors)
	_runner.start(GateriScenarioRunner.Mode.EXACT_TAPE)
	await _wait_for_runner()
	var exact_result := _last_result.duplicate(true)
	_check(String(exact_result.get("status", "")) == "completed", "exact tape replay completes")
	_check(_adapter.physical_fallbacks == 0, "exact replay supplies explicit neutral rather than sampling physical input")
	_check(_adapter.consumed == generated_states, "exact replay consumes the same complete semantic packet on every tick")
	_check(String(exact_result.get("final_state_hash", "")) == generated_hash, "exact replay reaches the same final semantic hash")
	_check(_all_sources_are(_adapter.source_kinds, &"snapshot"), "exact replay enters only through adapter semantic snapshots")


func _test_pre_tick_telemetry_is_phase_equivalent_in_exact_replay() -> void:
	var document := _document([
		_block(Schema.ACTION_SET_AXIS, {"channel": "move", "vector": [0.0, -1.0], "duration_s": 0.06}),
		_block(Schema.ACTION_WAIT, {"duration_s": 0.04}),
	])
	var program := GateriScenarioCompiler.compile(document, {&"player": _adapter.profile})
	_check(program.errors.is_empty(), "pre-tick telemetry phase recipe compiles")
	_adapter.clear_run_evidence()
	var recipe_result := await _run_program(program)
	_check(String(recipe_result.get("status", "")) == "completed", "pre-tick telemetry phase recipe completes")
	var recipe_samples := _runner.telemetry_samples()
	var recipe_head_moves := _pre_tick_pending_moves(recipe_samples)
	var recipe_semantic_hashes := _telemetry_semantic_hashes(recipe_samples)
	_check(not recipe_head_moves.is_empty(), "recipe emits pre-tick telemetry observations")
	_check(recipe_semantic_hashes.size() == recipe_samples.size() and not recipe_semantic_hashes.has(""), "recipe telemetry carries one valid semantic authority hash per tick")
	_check(_all_pre_tick_phases_are_tick_head(recipe_samples), "recipe labels pre-tick observations as tick-head/pre-input")
	_check(_all_vectors_zero(recipe_head_moves), "recipe tick-head observations are captured before current-tick move input is applied")

	var generated_inputs := _runner.input_trace()
	var tape := GateriScenarioTape.create(
		program.content_hash, document.seed_value, _runner.initial_semantic_state(),
		Engine.physics_ticks_per_second, GateriScenarioTape.KIND_GENERATED,
	)
	for segment: Dictionary in _runner.clock_segments():
		_check(tape.record_clock_segment(int(segment.get("start_tick", 0)), segment).is_empty(), "pre-tick telemetry clock segment records")
	for entry: Dictionary in generated_inputs:
		_check(tape.record_intent_snapshot(
			int(entry.get("tick", 0)), StringName(entry.get("actor_id", "")),
			entry.get("intent", {}) as Dictionary, int(entry.get("gameplay_us", 0)),
			int(entry.get("clock_segment", 0)), StringName(entry.get("source_kind", "generated")),
		).is_empty(), "pre-tick telemetry semantic input records")
	_check(tape.validate(program.content_hash).is_empty(), "pre-tick telemetry exact tape validates")

	_adapter.clear_run_evidence()
	_last_result.clear()
	var exact_errors := _runner.configure_exact(tape, {&"player": _adapter})
	_check(exact_errors.is_empty(), "pre-tick telemetry exact tape configures")
	_runner.start(GateriScenarioRunner.Mode.EXACT_TAPE)
	await _wait_for_runner()
	var exact_result := _last_result.duplicate(true)
	_check(String(exact_result.get("status", "")) == "completed", "pre-tick telemetry exact replay completes")
	var exact_samples := _runner.telemetry_samples()
	var exact_head_moves := _pre_tick_pending_moves(exact_samples)
	var exact_semantic_hashes := _telemetry_semantic_hashes(exact_samples)
	_check(_all_pre_tick_phases_are_tick_head(exact_samples), "exact replay labels pre-tick observations as tick-head/pre-input")
	_check(exact_semantic_hashes == recipe_semantic_hashes, "recipe and exact replay match semantic gameplay authority on every telemetry tick")
	_check(_all_vectors_zero(exact_head_moves), "exact replay tick-head observations are captured before tape input is applied")
	_check(exact_head_moves == recipe_head_moves, "recipe and exact replay pre-tick observations describe the same semantic phase")


func _test_command_only_adapter_ticks_identically_in_exact_replay() -> void:
	var command_adapter := _FakeCommandAdapter.new()
	var document := _document([
		_block(Schema.ACTION_WAIT, {"duration_s": 0.10}),
	])
	document.actors.append({
		"id": "enemy", "role": "agent", "actor_kind": "enemy", "team": "enemy",
		"behavior": "scripted", "transform": {"position": [0.0, 1.0, -3.0], "yaw_deg": 0.0},
	})
	document.tracks.append({"actor": "enemy", "blocks": [
		_block(Schema.ACTION_COMMAND, {"command": "advance", "params": {"ticks": 3}}),
		_block(Schema.ACTION_WAIT, {"duration_s": 0.10}),
	]})
	var program := GateriScenarioCompiler.compile(document, {
		&"player": _adapter.profile,
		&"enemy": command_adapter.profile,
	})
	_check(program.errors.is_empty(), "command-only exact regression recipe compiles")
	_adapter.clear_run_evidence()
	command_adapter.clear_run_evidence()
	_last_result.clear()
	var configure_errors := _runner.configure(program, {
		&"player": _adapter,
		&"enemy": command_adapter,
	})
	_check(configure_errors.is_empty(), "command-only recipe configures")
	_runner.start(GateriScenarioRunner.Mode.RECIPE)
	await _wait_for_runner()
	var recipe_result := _last_result.duplicate(true)
	var recipe_position := command_adapter.position_ticks
	var recipe_apply_count := command_adapter.apply_count
	_check(String(recipe_result.get("status", "")) == "completed", "command-only recipe completes")
	_check(recipe_position == 3, "command-only adapter advances persistent command state for all requested ticks")
	_check(command_adapter.command_count == 1, "command-only recipe executes the command edge once")

	var tape := GateriScenarioTape.create(
		program.content_hash, document.seed_value, _runner.initial_semantic_state(),
		Engine.physics_ticks_per_second, GateriScenarioTape.KIND_GENERATED,
	)
	for segment: Dictionary in _runner.clock_segments():
		_check(tape.record_clock_segment(int(segment.get("start_tick", 0)), segment).is_empty(), "command-only clock segment records")
	# This fixture's command is an instantaneous tick-0 event. Preserve the production tape ordering:
	# clock profile first, external commands second, semantic input snapshots third.
	for external: Dictionary in _runner.external_trace():
		_check(tape.record_external(
			int(external.get("tick", 0)), StringName(external.get("event_type", "")),
			external.get("payload", {}) as Dictionary,
		).is_empty(), "command-only external command records")
	for entry: Dictionary in _runner.input_trace():
		_check(tape.record_intent_snapshot(
			int(entry.get("tick", 0)), StringName(entry.get("actor_id", "")),
			entry.get("intent", {}) as Dictionary, int(entry.get("gameplay_us", 0)),
			int(entry.get("clock_segment", 0)), StringName(entry.get("source_kind", "generated")),
		).is_empty(), "command-only semantic input records")
	_check(tape.validate(program.content_hash).is_empty(), "command-only exact tape validates")

	_adapter.clear_run_evidence()
	command_adapter.clear_run_evidence()
	_last_result.clear()
	var exact_errors := _runner.configure_exact(tape, {
		&"player": _adapter,
		&"enemy": command_adapter,
	})
	_check(exact_errors.is_empty(), "command-only exact tape configures")
	_runner.start(GateriScenarioRunner.Mode.EXACT_TAPE)
	await _wait_for_runner()
	var exact_result := _last_result.duplicate(true)
	_check(String(exact_result.get("status", "")) == "completed", "command-only exact replay completes")
	_check(command_adapter.position_ticks == recipe_position, "exact replay advances command-only persistent state identically")
	_check(command_adapter.apply_count == recipe_apply_count, "exact replay ticks command-only adapter on every recipe-equivalent frame")
	_check(command_adapter.command_count == 1, "exact replay executes the external command edge once")


## A tick carrying both a reset and a still-held intent replays in record order.
##
## Record feeds command-then-intent per actor (`_advance_cursor` before `_compose_channel_state`), so
## the recording re-queues the held intent AFTER the reset clears it. Replay must feed the same
## order: intents-first replayed the reset over the intent and rested one tick the recording moved
## on. The command-only test above cannot catch that: its command is a tick-0 instantaneous event
## with no held intent across it.
func _test_same_tick_reset_and_held_intent_replays_in_record_order() -> void:
	var saved_physical := _adapter.physical_state.duplicate(true)
	_adapter.physical_state = _adapter.profile.neutral_state()
	var document := _document([
		_block(Schema.ACTION_DOWN, {"channel": "guard"}),
		_block(Schema.ACTION_WAIT, {"duration_s": 0.05}),
		_block(Schema.ACTION_COMMAND, {"command": "reset_actor"}),
		_block(Schema.ACTION_WAIT, {"duration_s": 0.05}),
		_block(Schema.ACTION_UP, {"channel": "guard"}),
	])
	var program := GateriScenarioCompiler.compile(document, {&"player": _adapter.profile})
	_check(program.errors.is_empty(), "reset-order recipe compiles")
	_adapter.clear_run_evidence()
	var recipe_result := await _run_program(program)
	_check(String(recipe_result.get("status", "")) == "completed", "reset-order recipe completes")
	var recipe_states := _adapter.consumed.duplicate(true)
	_check(_adapter.command_resets == 1, "the recipe executed the reset edge once")
	var externals := _runner.external_trace()
	_check(externals.size() == 1
		and String((externals[0] as Dictionary).get("event_type", "")) == "actor_command",
		"the recipe records the reset as one actor_command external")
	var reset_tick := int((externals[0] as Dictionary).get("tick", -1)) if not externals.is_empty() else -1
	_check(reset_tick > 0 and reset_tick < recipe_states.size(),
		"the reset lands mid-hold with taped intent on its tick")
	var reset_state := (recipe_states[reset_tick] as Dictionary) \
		if reset_tick >= 0 and reset_tick < recipe_states.size() else {}
	_check(bool((reset_state.get(&"guard", {}) as Dictionary).get("held", false)),
		"the recording re-queued the still-held guard after the same-tick reset")

	var tape := GateriScenarioTape.create(
		program.content_hash, document.seed_value, _runner.initial_semantic_state(),
		Engine.physics_ticks_per_second, GateriScenarioTape.KIND_GENERATED,
	)
	for segment: Dictionary in _runner.clock_segments():
		_check(tape.record_clock_segment(int(segment.get("start_tick", 0)), segment).is_empty(), "reset-order clock segment records")
	# The tape is one tick-ordered event stream, so a mid-run external interleaves with the inputs
	# around it -- externals before intents within the tick, the record order -- rather than
	# recording after them (which the tick-order rule refuses).
	var stream: Array[Dictionary] = []
	for external: Dictionary in _runner.external_trace():
		stream.append({"tick": int(external.get("tick", 0)), "external": true, "event": external})
	for entry: Dictionary in _runner.input_trace():
		stream.append({"tick": int(entry.get("tick", 0)), "external": false, "event": entry})
	stream.sort_custom(func(left: Dictionary, right: Dictionary) -> bool:
		if int(left["tick"]) != int(right["tick"]):
			return int(left["tick"]) < int(right["tick"])
		return bool(left["external"]) and not bool(right["external"]))
	for item: Dictionary in stream:
		var event := item["event"] as Dictionary
		if bool(item["external"]):
			_check(tape.record_external(
				int(event.get("tick", 0)), StringName(event.get("event_type", "")),
				event.get("payload", {}) as Dictionary,
			).is_empty(), "reset-order external command records")
		else:
			_check(tape.record_intent_snapshot(
				int(event.get("tick", 0)), StringName(event.get("actor_id", "")),
				event.get("intent", {}) as Dictionary, int(event.get("gameplay_us", 0)),
				int(event.get("clock_segment", 0)), StringName(event.get("source_kind", "generated")),
			).is_empty(), "reset-order semantic input records")
	_check(tape.validate(program.content_hash).is_empty(), "reset-order exact tape validates")

	_adapter.clear_run_evidence()
	_last_result.clear()
	var exact_errors := _runner.configure_exact(tape, {&"player": _adapter})
	_check(exact_errors.is_empty(), "reset-order exact tape configures")
	_runner.start(GateriScenarioRunner.Mode.EXACT_TAPE)
	await _wait_for_runner()
	var exact_result := _last_result.duplicate(true)
	_check(String(exact_result.get("status", "")) == "completed", "reset-order exact replay completes")
	_check(_adapter.command_resets == 1, "exact replay executes the taped same-tick reset (the order check is not vacuous)")
	_check(_adapter.physical_fallbacks == 0, "exact replay never falls back to physical input on the reset tick")
	var replay_reset := (_adapter.consumed[reset_tick] as Dictionary) \
		if reset_tick >= 0 and reset_tick < _adapter.consumed.size() else {}
	_check(bool((replay_reset.get(&"guard", {}) as Dictionary).get("held", false)),
		"the reset tick itself carries the held guard, not a cleared tick")
	_check(_adapter.consumed == recipe_states, "exact replay consumes the re-queued held intent after the same-tick reset")
	_check(_all_sources_are(_adapter.source_kinds, &"snapshot"), "reset-tick replay enters only through semantic snapshots")
	_adapter.physical_state = saved_physical


func _test_adjacent_bounded_axis_replacement_has_no_neutral_tick() -> void:
	var document := _document([
		_block(Schema.ACTION_SET_AXIS, {"channel": "move", "vector": [0.0, -1.0], "duration_s": 0.05}),
		_block(Schema.ACTION_SET_AXIS, {"channel": "move", "vector": [1.0, 0.0], "duration_s": 0.05}),
		_block(Schema.ACTION_WAIT, {"duration_s": 0.05}),
	])
	var program := GateriScenarioCompiler.compile(document, {&"player": _adapter.profile})
	_check(program.errors.is_empty(), "adjacent bounded-axis replacement recipe compiles")
	_adapter.clear_run_evidence()
	var recipe_result := await _run_program(program)
	_check(String(recipe_result.get("status", "")) == "completed", "adjacent bounded-axis replacement recipe completes")
	var recipe_states := _adapter.consumed.duplicate(true)
	var last_forward := -1
	var first_right := -1
	for index in range(recipe_states.size()):
		var state := recipe_states[index] as Dictionary
		var move := ((state.get(&"move", {}) as Dictionary).get(&"vector", Vector2.ZERO)) as Vector2
		if move.is_equal_approx(Vector2(0.0, -1.0)):
			last_forward = index
		elif first_right < 0 and move.is_equal_approx(Vector2(1.0, 0.0)):
			first_right = index
	_check(last_forward >= 0 and first_right == last_forward + 1,
		"adjacent bounded set_axis replaces direction on the next authority tick without an inserted neutral frame")
	if first_right >= 0:
		var replacement_state := recipe_states[first_right] as Dictionary
		var replacement_move := ((replacement_state.get(&"move", {}) as Dictionary).get(&"vector", Vector2.ZERO)) as Vector2
		_check(replacement_move.is_equal_approx(Vector2(1.0, 0.0)), "axis replacement tick carries the incoming vector directly")

	var tape := GateriScenarioTape.create(
		program.content_hash, document.seed_value, _runner.initial_semantic_state(),
		Engine.physics_ticks_per_second, GateriScenarioTape.KIND_GENERATED,
	)
	for segment: Dictionary in _runner.clock_segments():
		_check(tape.record_clock_segment(int(segment.get("start_tick", 0)), segment).is_empty(), "axis-replacement clock segment records")
	for entry: Dictionary in _runner.input_trace():
		_check(tape.record_intent_snapshot(
			int(entry.get("tick", 0)), StringName(entry.get("actor_id", "")),
			entry.get("intent", {}) as Dictionary, int(entry.get("gameplay_us", 0)),
			int(entry.get("clock_segment", 0)), StringName(entry.get("source_kind", "generated")),
		).is_empty(), "axis-replacement semantic input records")
	_check(tape.validate(program.content_hash).is_empty(), "axis-replacement exact tape validates")

	_adapter.clear_run_evidence()
	_last_result.clear()
	var exact_errors := _runner.configure_exact(tape, {&"player": _adapter})
	_check(exact_errors.is_empty(), "axis-replacement exact tape configures")
	_runner.start(GateriScenarioRunner.Mode.EXACT_TAPE)
	await _wait_for_runner()
	var exact_result := _last_result.duplicate(true)
	_check(String(exact_result.get("status", "")) == "completed", "axis-replacement exact replay completes")
	_check(_adapter.consumed == recipe_states, "axis-replacement exact replay preserves every semantic vector tick")


func _test_scaled_clock_profile_and_exact_seek() -> void:
	var original_engine_scale := Engine.time_scale
	var original_physics_ticks := Engine.physics_ticks_per_second
	var document := _document([
		_block(Schema.ACTION_WAIT, {"duration_s": 0.2}),
	])
	document.clock["gameplay_scale"] = 0.5
	var program := GateriScenarioCompiler.compile(document, {&"player": _adapter.profile})
	_check(program.errors.is_empty(), "scaled recipe compiles")
	_check(is_equal_approx(program.gameplay_scale, 0.5), "compiler carries the non-default gameplay scale into the program")
	_adapter.clear_run_evidence()
	var recipe_authority := _FakeTimeAuthority.new()
	var recipe_result := await _run_program(program, recipe_authority)
	var expected_step := int(round(1_000_000.0 * 0.5 / float(original_physics_ticks)))
	_check(String(recipe_result.get("status", "")) == "completed", "scaled recipe completes")
	_check(int(recipe_result.get("gameplay_us", -1)) == int(recipe_result.get("ticks", 0)) * expected_step, "scaled recipe elapsed gameplay uses the profile step on every authority tick")
	var recipe_segments := recipe_result.get("clock_segments", []) as Array
	_check(not recipe_segments.is_empty() and int((recipe_segments[0] as Dictionary).get("tick_gameplay_us", 0)) == expected_step, "scaled recipe records its effective gameplay step")
	_check(recipe_authority.calls.size() == 2 and is_equal_approx(float(recipe_authority.calls[0].get("speed", 0.0)), 0.5) \
			and is_equal_approx(float(recipe_authority.calls[1].get("speed", 0.0)), 1.0), "scaled recipe applies and restores its profile through the existing time authority")
	_check(is_equal_approx(Engine.time_scale, original_engine_scale), "scaled recipe restores global Engine.time_scale after completion")
	_check(Engine.physics_ticks_per_second == original_physics_ticks, "scaled recipe restores the authoritative physics rate")

	var generated_states := _adapter.consumed.duplicate(true)
	var generated_hash := String(recipe_result.get("final_state_hash", ""))
	var tape := GateriScenarioTape.create(
		program.content_hash, document.seed_value, _runner.initial_semantic_state(),
		original_physics_ticks, GateriScenarioTape.KIND_GENERATED,
	)
	for segment: Dictionary in _runner.clock_segments():
		_check(tape.record_clock_segment(int(segment.get("start_tick", 0)), segment).is_empty(), "scaled clock segment records")
	for entry: Dictionary in _runner.input_trace():
		_check(tape.record_intent_snapshot(
			int(entry.get("tick", 0)), StringName(entry.get("actor_id", "")),
			entry.get("intent", {}) as Dictionary, int(entry.get("gameplay_us", 0)),
			int(entry.get("clock_segment", 0)), StringName(entry.get("source_kind", "generated")),
		).is_empty(), "scaled generated input records")
	_check(tape.validate(program.content_hash).is_empty(), "scaled exact tape validates")
	var stable_envelope_hash := tape.tape_hash()
	_check(not stable_envelope_hash.is_empty(), "scaled exact tape exposes a stable full-envelope evidence hash")
	var serialized_tape := tape.to_dictionary()
	_check(String(serialized_tape.get("tape_hash", "")) == stable_envelope_hash, "persisted tape dictionary carries its semantic evidence hash")
	var round_tripped_tape := GateriScenarioTape.from_dictionary(serialized_tape)
	_check(round_tripped_tape.validate(program.content_hash).is_empty(), "full-envelope exact tape validates after persisted JSON-semantics round trip")
	_check(round_tripped_tape.tape_hash() == stable_envelope_hash, "full-envelope evidence hash survives persisted JSON-semantics round trip")
	var tampered_serialized_tape := serialized_tape.duplicate(true)
	var tampered_clock_segments := tampered_serialized_tape.get("clock_segments", []) as Array
	var tampered_clock := tampered_clock_segments[0] as Dictionary
	tampered_clock["gameplay_scale"] = float(tampered_clock.get("gameplay_scale", 1.0)) * 0.75
	var tampered_persisted_tape := GateriScenarioTape.from_dictionary(tampered_serialized_tape)
	_check(_errors_contain(tampered_persisted_tape.validate(program.content_hash), "persisted hash does not match"), "persisted tape hash rejects structurally valid outer-envelope tampering on load")

	# The outer gameplay scale is consumed by GateriScenarioRunner exact playback but is intentionally not
	# duplicated into the embedded replay core's clock event. It must therefore still alter the scenario
	# envelope hash even though the embedded replay-core hash remains unchanged.
	var original_gameplay_scale := float(tape.clock_segments[0].get("gameplay_scale", 1.0))
	tape.clock_segments[0]["gameplay_scale"] = original_gameplay_scale * 0.75
	_check(tape.tape_hash() != stable_envelope_hash, "outer exact-playback gameplay scale is bound into the evidence hash")
	tape.clock_segments[0]["gameplay_scale"] = original_gameplay_scale
	_check(tape.tape_hash() == stable_envelope_hash, "restoring outer exact-playback clock data restores the evidence hash")

	# Mirrored clock fields are stronger: changing only the envelope must both change identity and
	# fail validation because the hashed replay clock event still describes the original simulation.
	var original_tick_gameplay_us := int(tape.clock_segments[0].get("tick_gameplay_us", 0))
	tape.clock_segments[0]["tick_gameplay_us"] = original_tick_gameplay_us + 1
	var mirrored_errors := tape.validate(program.content_hash)
	_check(tape.tape_hash() != stable_envelope_hash, "mirrored clock tampering changes the full-envelope evidence hash")
	_check(_errors_contain(mirrored_errors, "disagrees with its hashed replay clock event"), "mirrored clock tampering fails exact-tape validation")
	tape.clock_segments[0]["tick_gameplay_us"] = original_tick_gameplay_us

	# A first segment after tick zero previously made early exact ticks silently borrow the live
	# runtime clock. Refuse that fallback even when the rest of the tape is otherwise valid.
	var original_start_tick := int(tape.clock_segments[0].get("start_tick", 0))
	tape.clock_segments[0]["start_tick"] = 1
	var missing_baseline_errors := tape.validate(program.content_hash)
	_check(_errors_contain(missing_baseline_errors, "must begin at tick 0"), "exact tape rejects a clock envelope with no tick-zero authority")
	tape.clock_segments[0]["start_tick"] = original_start_tick
	_check(tape.validate(program.content_hash).is_empty(), "scaled exact tape revalidates after adversarial clock mutations are restored")
	_check(tape.tape_hash() == stable_envelope_hash, "scaled exact tape hash returns to its original identity after restoration")

	_adapter.clear_run_evidence()
	_last_result.clear()
	var exact_authority := _FakeTimeAuthority.new()
	_check(_runner.configure_exact(tape, {&"player": _adapter}, exact_authority).is_empty(), "scaled exact tape configures")
	_runner.start(GateriScenarioRunner.Mode.EXACT_TAPE)
	await _wait_for_runner()
	var exact_result := _last_result.duplicate(true)
	_check(String(exact_result.get("status", "")) == "completed", "scaled exact replay completes")
	_check(int(exact_result.get("gameplay_us", -1)) == int(recipe_result.get("gameplay_us", -2)), "exact replay preserves scaled elapsed gameplay")
	_check(String(exact_result.get("final_state_hash", "")) == generated_hash, "scaled exact replay reaches the recipe hash")
	_check(_adapter.consumed == generated_states, "scaled exact replay consumes the same semantic packets")
	_check(exact_authority.calls.size() == 2 and is_equal_approx(float(exact_authority.calls[0].get("speed", 0.0)), 0.5) \
			and is_equal_approx(float(exact_authority.calls[1].get("speed", 0.0)), 1.0), "scaled exact replay reapplies and restores the recorded profile")
	_check(is_equal_approx(Engine.time_scale, original_engine_scale), "exact replay restores global Engine.time_scale")
	_check(Engine.physics_ticks_per_second == original_physics_ticks, "exact replay restores the authoritative physics rate")

	var authority := _FakeTimeAuthority.new()
	_adapter.clear_run_evidence()
	_last_result.clear()
	_check(_runner.configure(program, {&"player": _adapter}, authority).is_empty(), "scaled recipe reconfigures for seek")
	_runner.mode = GateriScenarioRunner.Mode.RECIPE
	_runner.seek_to_tick(6)
	var seek_guard := 0
	while _runner.state == GateriScenarioRunner.State.RUNNING and seek_guard < 120:
		seek_guard += 1
		await physics_frame
	_check(_runner.state == GateriScenarioRunner.State.PAUSED, "scaled seek pauses at its deterministic target")
	_check(_runner.current_tick() == 6, "scaled seek reaches the requested authority tick")
	_check(_runner.current_gameplay_us() == 6 * expected_step, "scaled seek elapsed gameplay matches recipe playback")
	_check(authority.calls.size() == 1 and is_equal_approx(float(authority.calls[0].get("speed", 0.0)), 0.5), "scaled seek keeps the real profile active instead of changing its logical step for wall-clock acceleration")
	_runner.stop(&"seek_verified")
	_check(authority.calls.size() == 2 and is_equal_approx(float(authority.calls[1].get("speed", 0.0)), 1.0), "stopping a scaled seek restores the prior time profile")
	_check(is_equal_approx(Engine.time_scale, original_engine_scale), "scaled seek restores global Engine.time_scale")
	_check(Engine.physics_ticks_per_second == original_physics_ticks, "scaled seek restores the authoritative physics rate")


func _test_synchronous_start_failure_publishes_fresh_result() -> void:
	var document := _document([
		_block(Schema.ACTION_WAIT, {"duration_s": 0.05}),
	])
	document.clock["gameplay_scale"] = 0.5
	var program := GateriScenarioCompiler.compile(document, {&"player": _adapter.profile})
	_check(program.errors.is_empty(), "fresh-result regression recipe compiles")
	_adapter.clear_run_evidence()
	var seeded_result := await _run_program(program, _FakeTimeAuthority.new())
	_check(String(seeded_result.get("status", "")) == "completed" and int(seeded_result.get("ticks", 0)) > 0, "fresh-result regression seeds a real previous successful run")
	var seeded_hash := String(seeded_result.get("final_state_hash", ""))
	# Intentionally do NOT clear `_last_result`: this models the workbench/capture failure that used
	# to read the previous recipe result when the next start failed before its first physics tick.
	var rejecting_authority := _RejectingTimeAuthority.new()
	var configure_errors := _runner.configure(program, {&"player": _adapter}, rejecting_authority)
	_check(configure_errors.is_empty(), "fresh-result regression failing run configures before start")
	_runner.start(GateriScenarioRunner.Mode.RECIPE)
	var failed_result := _last_result.duplicate(true)
	_check(_runner.state == GateriScenarioRunner.State.FAILED, "synchronous clock rejection leaves the runner failed")
	_check(String(failed_result.get("status", "")) == "failed", "synchronous start failure publishes a fresh failed result instead of stale success")
	_check(int(failed_result.get("ticks", -1)) == 0 and int(failed_result.get("gameplay_us", -1)) == 0, "pre-tick failed result has zero run-local tick/time identity")
	_check(_errors_contain(failed_result.get("errors", PackedStringArray()) as PackedStringArray, "clock profile could not acquire"), "fresh failed result carries the synchronous start cause")
	_check(String(failed_result.get("final_state_hash", "")) != seeded_hash or String(failed_result.get("status", "")) != String(seeded_result.get("status", "")), "failed invocation cannot be mistaken for the seeded successful result")
	_check(rejecting_authority.calls == 1, "fresh-result regression genuinely reaches the rejecting production time-authority seam")


func _test_adversarial_camera_relative_and_mixed_exact_replay() -> void:
	_check(Engine.physics_ticks_per_second == 60, "scenario matrix runs on the authoritative 60 Hz physics clock")
	var snapshots: Array[Dictionary] = []
	for tick in 40:
		snapshots.append(_adversarial_state(tick))
	var saw_forward_yaw := false
	var saw_west_diagonal := false
	var saw_east_diagonal := false
	var saw_light_with_yaw := false
	var saw_heavy_with_yaw := false
	var saw_jump_with_yaw := false
	var rapid_yaw_changes := 0
	var previous_look := Vector2.ZERO
	var lock_pulses := 0
	for snapshot: Dictionary in snapshots:
		var move := (snapshot[&"move"] as Dictionary)[&"vector"] as Vector2
		var look := (snapshot[&"look"] as Dictionary)[&"vector"] as Vector2
		if is_equal_approx(move.x, 0.0) and move.y < -0.9 and not look.is_zero_approx():
			saw_forward_yaw = true
		if move.x < -0.6 and move.y < -0.6:
			saw_west_diagonal = true
		if move.x > 0.6 and move.y < -0.6:
			saw_east_diagonal = true
		if bool((snapshot[&"light"] as Dictionary).get("held", false)) and not look.is_zero_approx():
			saw_light_with_yaw = true
		if bool((snapshot[&"heavy"] as Dictionary).get("held", false)) and not look.is_zero_approx():
			saw_heavy_with_yaw = true
		if bool((snapshot[&"jump"] as Dictionary).get("held", false)) and not look.is_zero_approx():
			saw_jump_with_yaw = true
		if bool((snapshot[&"lock"] as Dictionary).get("pulse", false)):
			lock_pulses += 1
		if not previous_look.is_zero_approx() and look.dot(previous_look) < 0.0:
			rapid_yaw_changes += 1
		previous_look = look
	_check(saw_forward_yaw, "matrix covers W while yaw changes")
	_check(saw_west_diagonal and saw_east_diagonal, "matrix covers W+A and W+D diagonals")
	_check(saw_light_with_yaw and saw_heavy_with_yaw, "matrix covers LMB/RMB attacks while yaw changes")
	_check(saw_jump_with_yaw, "matrix covers jump/aerial look input")
	_check(rapid_yaw_changes >= 8, "matrix covers rapid yaw changes during combat and movement")
	_check(lock_pulses == 2, "matrix covers hard-lock acquisition/change pulses")
	var tape := GateriScenarioTape.create(
		"a".repeat(64), 8080, {"player": {"consumed_count": 0, "last": {}}},
		Engine.physics_ticks_per_second, GateriScenarioTape.KIND_RECORDED,
	)
	var segment := {
		"id": 0, "start_tick": 0, "start_gameplay_us": 0,
		"physics_ticks_per_second": Engine.physics_ticks_per_second,
		"engine_time_scale": 1.0, "tick_gameplay_us": 16667,
	}
	_check(tape.record_clock_segment(0, segment).is_empty(), "adversarial tape records its 60 Hz clock segment")
	var input_errors := PackedStringArray()
	for tick in snapshots.size():
		input_errors.append_array(tape.record_intent_snapshot(
			tick, &"player", snapshots[tick], tick * 16667, 0, &"physical_input",
		))
	_check(input_errors.is_empty(), "camera/action matrix records every semantic tick")
	var checkpoint_errors := PackedStringArray()
	checkpoint_errors.append_array(tape.record_checkpoint(0, {
		"player": {"consumed_count": 1, "last": snapshots[0]},
	}))
	checkpoint_errors.append_array(tape.record_checkpoint(30, {
		"player": {"consumed_count": 31, "last": snapshots[30]},
	}))
	_check(checkpoint_errors.is_empty(), "recorded matrix retains semantic checkpoints")
	_check(tape.validate("a".repeat(64)).is_empty(), "camera/action matrix tape validates at 60 Hz")
	_check(int((tape.replay_tape["header"] as Dictionary).get("tick_rate", 0)) == Engine.physics_ticks_per_second, "tape preserves the authoritative physics rate")
	_check(tape.checkpoint_count() == 2, "matrix replay has two checkable checkpoints")

	var physical_leak := _adapter.profile.neutral_state()
	physical_leak[&"move"] = {"vector": Vector2(-1.0, -1.0).normalized()}
	physical_leak[&"look"] = {"vector": Vector2(900.0, -450.0)}
	physical_leak[&"heavy"] = {"pressed": false, "held": true, "released": false}
	_adapter.physical_state = physical_leak
	var first_replay := await _run_exact_tape(tape)
	_check(String(first_replay.get("status", "")) == "completed", "camera/action matrix exact replay completes")
	_check(int(first_replay.get("ticks", -1)) == snapshots.size(), "exact replay retains every 60 Hz tick")
	_check(int(first_replay.get("gameplay_us", -1)) == snapshots.size() * 16667, "exact replay retains integer gameplay elapsed time")
	_check(_adapter.physical_fallbacks == 0, "exact replay never samples nonzero physical movement/look state")
	_check(_adapter.consumed == snapshots, "exact replay preserves W/yaw, diagonal, aerial and mixed-action packets")
	_check(_all_sources_are(_adapter.source_kinds, &"snapshot"), "full exact replay enters only through semantic snapshots")
	_check((first_replay.get("divergence", {}) as Dictionary).is_empty(), "first exact replay has no divergence")

	var first_hash := String(first_replay.get("final_state_hash", ""))
	var second_replay := await _run_exact_tape(tape)
	_check(String(second_replay.get("status", "")) == "completed", "second exact replay completes")
	_check(String(second_replay.get("final_state_hash", "")) == first_hash, "two consecutive exact replays share the final semantic hash")
	_check(_adapter.consumed == snapshots, "two consecutive exact replays consume the same semantic packet")

	var divergent_replay := await _run_exact_tape(tape, true)
	_print_result("diverged_replay", divergent_replay)
	var divergence := divergent_replay.get("divergence", {}) as Dictionary
	# It runs to the tape's end for diagnosis, and its result says it diverged: a caller that reads only `status` and
	# `errors` must not see a pass.
	_check(String(divergent_replay.get("status", "")) == "diverged",
		"a divergent replay ends diverged, not completed (%s)" % divergent_replay.get("status", ""))
	_check(int(divergent_replay.get("ticks", -1)) == snapshots.size(), "a divergent replay still runs every tick for diagnosis")
	var divergence_line := "Exact replay diverged at tick %d (%s: expected %s, got %s)." % [
		int(divergence.get("tick", -1)), String(divergence.get("first_divergent_field", "")),
		String(divergence.get("expected_value", "")), String(divergence.get("actual_value", "")),
	]
	_check((divergent_replay.get("errors", PackedStringArray()) as PackedStringArray).has(divergence_line),
		"a divergent replay's errors name its tick, first differing field and both values (%s)" % divergent_replay.get("errors", []))
	_check(int(divergence.get("tick", -1)) == 0, "divergence reports the first divergent checkpoint tick")
	_check(String(divergence.get("first_divergent_field", "")).contains("player.last.look.vector"), "divergence reports the first divergent look field")
	var extra_field_replay := await _run_exact_tape(tape, false, true)
	var extra_field_divergence := extra_field_replay.get("divergence", {}) as Dictionary
	_check(String(extra_field_divergence.get("first_divergent_field", "")).contains("player.last.unexpected_physical_mouse_state"), "divergence reports an unexpected semantic field")

	# A divergence that reconverges is still a divergence. This recording differs from what the replay
	# produces at one middle checkpoint only -- a field that took another value for a tick and was back
	# the next -- and agrees again at the last one, so the end state is identical. The replay has to name
	# that tick rather than pass on the end state: the checkpoint packet is only as good as the ticks it
	# is compared on, which is why exact evidence is taken with a checkpoint on every one.
	var transient := GateriScenarioTape.create(
		"a".repeat(64), 8082, {"player": {"consumed_count": 0, "last": {}}},
		Engine.physics_ticks_per_second, GateriScenarioTape.KIND_RECORDED,
	)
	_check(transient.record_clock_segment(0, segment).is_empty(), "transient tape records its clock segment")
	var transient_errors := PackedStringArray()
	for tick in snapshots.size():
		transient_errors.append_array(transient.record_intent_snapshot(
			tick, &"player", snapshots[tick], tick * 16667, 0, &"physical_input",
		))
	var bent := (snapshots[12] as Dictionary).duplicate(true)
	bent[&"transient_probe"] = true
	transient_errors.append_array(transient.record_checkpoint(0, {"player": {"consumed_count": 1, "last": snapshots[0]}}))
	transient_errors.append_array(transient.record_checkpoint(12, {"player": {"consumed_count": 13, "last": bent}}))
	transient_errors.append_array(transient.record_checkpoint(30, {"player": {"consumed_count": 31, "last": snapshots[30]}}))
	_check(transient_errors.is_empty(), "transient tape records its inputs and three checkpoints")
	var transient_replay := await _run_exact_tape(transient)
	var transient_divergence := transient_replay.get("divergence", {}) as Dictionary
	_check(int(transient_divergence.get("tick", -1)) == 12
		and String(transient_divergence.get("first_divergent_field", "")).contains("transient_probe"),
		"a one-tick divergence that reconverges is reported at its tick (%s)" % transient_divergence)
	_check(String(transient_replay.get("final_state_hash", "")) == first_hash,
		"even though the replay ends in the same state as a clean one")
	_check(String(transient_replay.get("status", "")) == "diverged",
		"and it ends diverged, not completed, on that same end state (%s)" % transient_replay.get("status", ""))

	# A sparse/legacy tape must explicitly neutralise its missing tick. This is the adversarial case
	# that catches physical mouse movement leaking into exact playback between two recorded samples.
	var sparse := GateriScenarioTape.create(
		"b".repeat(64), 8081, {"player": {"consumed_count": 0, "last": {}}},
		Engine.physics_ticks_per_second, GateriScenarioTape.KIND_RECORDED,
	)
	_check(sparse.record_clock_segment(0, segment).is_empty(), "sparse tape records its clock segment")
	_check(sparse.record_intent_snapshot(0, &"player", snapshots[0], 0, 0, &"physical_input").is_empty(), "sparse tape records its first sample")
	_check(sparse.record_intent_snapshot(2, &"player", snapshots[2], 33334, 0, &"physical_input").is_empty(), "sparse tape records its later sample")
	_check(sparse.record_checkpoint(0, {"player": {"consumed_count": 1, "last": snapshots[0]}}).is_empty(), "sparse tape records its first checkpoint")
	_check(sparse.record_checkpoint(2, {"player": {"consumed_count": 3, "last": snapshots[2]}}).is_empty(), "sparse tape records its later checkpoint")
	var sparse_result := await _run_exact_tape(sparse)
	_check(String(sparse_result.get("status", "")) == "completed", "sparse exact replay completes")
	_check(_adapter.physical_fallbacks == 0, "missing exact ticks receive explicit neutral instead of physical input")
	_check(_adapter.consumed.size() == 3 and _adapter.consumed[1] == _adapter.profile.neutral_state(), "missing exact tick is a complete neutral packet")
	_check(_adapter.consumed[0] == snapshots[0] and _adapter.consumed[2] == snapshots[2], "sparse replay preserves samples on both sides of the neutral gap")
	for source: StringName in _adapter.source_kinds:
		_check(source != &"physical", "sparse replay never enters the physical fallback seam")


func _adversarial_state(tick: int) -> Dictionary:
	var state := _adapter.profile.neutral_state()
	var move := Vector2.ZERO
	var look := Vector2.ZERO
	if tick < 6:
		# W while the camera yaws: movement and look intentionally coexist.
		move = Vector2(0.0, -1.0)
		look = Vector2(12.0, -1.0)
	elif tick < 12:
		# W+A then W+D are the two diagonal keyboard directions that must survive quantisation.
		move = Vector2(-1.0, -1.0).normalized() if tick < 9 else Vector2(1.0, -1.0).normalized()
		look = Vector2(24.0 if tick % 2 == 0 else -18.0, 2.0)
	elif tick < 18:
		move = Vector2(1.0, -1.0).normalized()
		look = Vector2(40.0, -5.0) if tick % 2 == 0 else Vector2(-36.0, 4.0)
	else:
		move = Vector2(0.0, -0.35)
		look = Vector2(32.0, -6.0) if tick % 2 == 0 else Vector2(-28.0, 5.0)
	state[&"move"] = {"vector": move}
	state[&"look"] = {"vector": look}
	if tick == 18:
		state[&"light"] = {"pressed": true, "held": true, "released": false}
	elif tick in [19, 20]:
		state[&"light"] = {"pressed": false, "held": true, "released": false}
	elif tick == 21:
		state[&"light"] = {"pressed": false, "held": false, "released": true}
	if tick == 22 or tick == 31:
		state[&"lock"] = {"pulse": true}
	if tick == 24:
		state[&"jump"] = {"pressed": true, "held": true}
	elif tick == 25:
		state[&"jump"] = {"pressed": false, "held": true}
	elif tick == 26:
		state[&"jump"] = {"pressed": false, "held": false}
	if tick == 27:
		state[&"heavy"] = {"pressed": true, "held": true, "released": false}
	elif tick == 28:
		state[&"heavy"] = {"pressed": false, "held": true, "released": false}
	elif tick == 29:
		state[&"heavy"] = {"pressed": false, "held": false, "released": true}
	if tick == 32:
		state[&"dash"] = {"pulse": true}
	return state


## An injected fault between two persisted checkpoints must not report exact. The sparse tape
## below carries checkpoints at ticks 0 and 30 only; corrupting tick 12 reconverges before the next
## one, so the sparse replay compares nothing that saw it and the terminal state agrees. That replay
## passing is the premise, not the verdict: the per-tick tape of the same inputs must name tick 12.
## This is what the wrapper's cold per-tick corroboration exists to provide.
func _test_off_cadence_divergence_needs_per_tick_proof() -> void:
	var snapshots: Array[Dictionary] = []
	for tick in 40:
		snapshots.append(_adversarial_state(tick))
	var segment := {
		"id": 0, "start_tick": 0, "start_gameplay_us": 0,
		"physics_ticks_per_second": Engine.physics_ticks_per_second,
		"engine_time_scale": 1.0, "tick_gameplay_us": 16667,
	}
	var sparse := GateriScenarioTape.create(
		"c".repeat(64), 8083, {"player": {"consumed_count": 0, "last": {}}},
		Engine.physics_ticks_per_second, GateriScenarioTape.KIND_RECORDED,
	)
	_check(sparse.record_clock_segment(0, segment).is_empty(), "off-cadence sparse tape records its clock segment")
	var sparse_errors := PackedStringArray()
	for tick in snapshots.size():
		sparse_errors.append_array(sparse.record_intent_snapshot(
			tick, &"player", snapshots[tick], tick * 16667, 0, &"physical_input",
		))
	sparse_errors.append_array(sparse.record_checkpoint(0, {"player": {"consumed_count": 1, "last": snapshots[0]}}))
	sparse_errors.append_array(sparse.record_checkpoint(30, {"player": {"consumed_count": 31, "last": snapshots[30]}}))
	_check(sparse_errors.is_empty(), "off-cadence sparse tape records its inputs and two checkpoints")
	_check(sparse.checkpoint_count() == 2, "off-cadence sparse tape carries checkpoints at ticks 0 and 30 only")
	var dense := GateriScenarioTape.create(
		"c".repeat(64), 8083, {"player": {"consumed_count": 0, "last": {}}},
		Engine.physics_ticks_per_second, GateriScenarioTape.KIND_RECORDED,
	)
	_check(dense.record_clock_segment(0, segment).is_empty(), "off-cadence per-tick tape records its clock segment")
	var dense_errors := PackedStringArray()
	for tick in snapshots.size():
		dense_errors.append_array(dense.record_intent_snapshot(
			tick, &"player", snapshots[tick], tick * 16667, 0, &"physical_input",
		))
		dense_errors.append_array(dense.record_checkpoint(tick, {
			"player": {"consumed_count": tick + 1, "last": snapshots[tick]},
		}))
	_check(dense_errors.is_empty(), "off-cadence per-tick tape records its inputs and forty checkpoints")
	_check(dense.checkpoint_count() == snapshots.size(), "off-cadence per-tick tape carries a checkpoint on every tick")

	var clean := await _run_exact_tape(sparse)
	_check(String(clean.get("status", "")) == "completed"
		and (clean.get("divergence", {}) as Dictionary).is_empty(), "off-cadence fixture replays clean without injected faults")
	var clean_hash := String(clean.get("final_state_hash", ""))

	var sparse_replay := await _run_exact_tape(sparse, false, false, {12: true})
	_check(String(sparse_replay.get("status", "")) == "completed", "off-cadence sparse replay completes")
	_check((sparse_replay.get("divergence", {}) as Dictionary).is_empty()
		and int(sparse_replay.get("checkpoints_compared", -1)) == 2,
		"the sparse replay compares only its two checkpoints and cannot see the injected tick-12 fault (this documents the hole, not a pass)")
	_check(String(sparse_replay.get("final_state_hash", "")) == clean_hash,
		"and the sparse replay ends in the same terminal state, so terminal equality alone would call it exact")

	var dense_replay := await _run_exact_tape(dense, false, false, {12: true})
	var dense_divergence := dense_replay.get("divergence", {}) as Dictionary
	_check(int(dense_replay.get("checkpoints_compared", -1)) == snapshots.size(),
		"the per-tick replay compares every checkpoint the tape carries")
	_check(int(dense_divergence.get("tick", -1)) == 12
		and String(dense_divergence.get("first_divergent_field", "")).contains("player.last.look.vector"),
		"the per-tick replay names the injected fault at tick 12 (%s)" % dense_divergence)
	_check(String(dense_replay.get("final_state_hash", "")) == clean_hash,
		"even though the per-tick replay reconverges to the same terminal state")


func _run_exact_tape(tape: GateriScenarioTape, corrupt_first := false, add_extra_field := false, corrupt_ticks: Dictionary = {}) -> Dictionary:
	_last_result.clear()
	_adapter.clear_run_evidence()
	_adapter.corrupt_next_snapshot = corrupt_first
	_adapter.corrupt_ticks = corrupt_ticks.duplicate()
	_adapter.add_unexpected_field_next_snapshot = add_extra_field
	var errors := _runner.configure_exact(tape, {&"player": _adapter})
	_check(errors.is_empty(), "adversarial exact tape configures without resampling: %s" % errors)
	if not errors.is_empty():
		return {}
	_runner.start(GateriScenarioRunner.Mode.EXACT_TAPE)
	await _wait_for_runner()
	return _last_result.duplicate(true)


func _test_administrative_stop_does_not_manufacture_release() -> void:
	var program := GateriScenarioCompiler.compile(_document([
		_block(Schema.ACTION_DOWN, {"channel": "heavy"}),
		_block(Schema.ACTION_WAIT, {"duration_s": 1.0}),
	]), {&"player": _adapter.profile})
	_check(program.errors.is_empty(), "stop-mid-hold recipe compiles")
	_adapter.clear_run_evidence()
	_last_result.clear()
	_check(_runner.configure(program, {&"player": _adapter}).is_empty(), "stop-mid-hold recipe configures")
	_runner.start(GateriScenarioRunner.Mode.RECIPE)
	for _index in 4:
		await physics_frame
	_runner.stop(&"aborted")
	var count_at_stop := _adapter.consumed.size()
	await physics_frame
	_check(String(_last_result.get("status", "")) == "aborted", "Stop ends the run administratively")
	_check(_adapter.consumed.size() == count_at_stop, "Stop does not enqueue an extra gameplay tick")
	_check(_matching_ticks(_adapter.consumed, &"heavy", &"pressed").size() == 1, "held heavy was genuinely pressed before Stop")
	_check(_matching_ticks(_adapter.consumed, &"heavy", &"released").is_empty(), "Stop never manufactures a heavy release edge")
	_check(_adapter.pending.is_empty(), "Stop clears queued transient input")
	var admin_closed := false
	for span: Dictionary in (_last_result.get("observed_spans", []) as Array):
		if StringName(span.get("channel", "")) == &"heavy" and StringName(span.get("closure", "")) == Schema.CLOSURE_ADMIN:
			admin_closed = true
	_check(admin_closed, "Stop marks the truncated hold as administrative closure")


## `GateriScenarioRecorder` is the interactive stage's recorder: it takes the intent an actor consumed, closes a hold that was
## still down at the stop without inventing a release, and derives an editable recipe from the tape. No command in the
## product's CLI drives it, so this is the case that keeps it from rotting.
func _test_interactive_recorder_closes_a_hold_administratively_and_derives_a_recipe() -> void:
	var recorder := GateriScenarioRecorder.new()
	var started := recorder.begin({&"player": _adapter}, "recorder-content", 11, {}, 60, Schema.new_uuid(), "recorder-scenario",
		{"source": "contract"})
	_check(started != null and recorder.tape == started, "the recorder begins a tape")
	var neutral := _adapter.channel_profile().neutral_state()
	var held := neutral.duplicate(true)
	(held[&"heavy"] as Dictionary)["held"] = true
	recorder.record(&"player", neutral, 0, 16667, 0, &"channel")
	recorder.record(&"player", held, 1, 33333, 0, &"channel")
	recorder.record(&"player", held, 2, 50000, 0, &"channel")
	_check(recorder.sample_count() == 3, "every consumed tick is one sample")
	var tape := recorder.stop_administratively({"status": "stopped"})
	_check(tape != null and tape.has_truncated_hold(), "a hold still down at the stop is closed administratively")
	_check(String(((tape.terminal_closures.get("player", {}) as Dictionary)).get("heavy", "")) == String(Schema.CLOSURE_ADMIN),
		"the closure names the held channel")
	recorder.record(&"player", neutral, 3, 66667, 0, &"channel")
	_check(recorder.sample_count() == 3, "a stopped recorder takes no more samples")
	var template := _document([_block(Schema.ACTION_WAIT, {"duration_s": 0.1})])
	var derived := recorder.derive_recipe(template)
	var recipe := derived.get("document", null) as GateriScenarioDocument
	_check(recipe != null and recipe.name.ends_with(" (recorded)") and recipe.source_uuid == template.uuid,
		"the derived recipe is a recorded copy that names its template")
	_check(recipe != null and not recipe.tracks.is_empty(), "the derived recipe carries the actor's track")
	recorder.dispose()
	_check(recorder.tape == null, "dispose drops the tape")


## A take that stops while a direction is held used to crash `derive_recipe` (an axis hold was cast as a button block).
## The hold is still reported as truncated and gets its marker; only a button hold carries the closure on its block.
func _test_derive_recipe_survives_a_take_that_ends_holding_a_direction() -> void:
	var recorder := GateriScenarioRecorder.new()
	recorder.begin({&"player": _adapter}, "recorder-content", 11, {}, 60, Schema.new_uuid(), "recorder-axis-scenario", {"source": "contract"})
	var neutral := _adapter.channel_profile().neutral_state()
	var moving := neutral.duplicate(true)
	moving[&"move"] = {"vector": Vector2(1.0, 0.0)}
	recorder.record(&"player", neutral, 0, 16667, 0, &"channel")
	recorder.record(&"player", moving, 1, 33333, 0, &"channel")
	recorder.record(&"player", moving, 2, 50000, 0, &"channel")
	recorder.stop_administratively({"status": "stopped"})
	var derived := recorder.derive_recipe(_document([_block(Schema.ACTION_WAIT, {"duration_s": 0.1})]))
	var recipe := derived.get("document", null) as GateriScenarioDocument
	_check(recipe != null, "a take that ends holding a direction derives a recipe")
	_check((((derived.get("actors", {}) as Dictionary).get("player", {}) as Dictionary).get("truncated_channels", []) as Array).has("move"),
		"the held direction is reported as a truncated channel")
	_check(not (derived.get("warnings", []) as Array).is_empty(), "the held direction raises a truncation warning")
	recorder.dispose()


## The toolkit makes identifiers while a game's own generator may be seeded; the global stream must not move.
func _test_new_uuid_leaves_the_global_random_stream_alone() -> void:
	seed(12345)
	var expected := randi()
	seed(12345)
	var first := Schema.new_uuid()
	var second := Schema.new_uuid()
	_check(randi() == expected, "new_uuid draws nothing from the global random stream")
	_check(Schema.is_uuid(first) and Schema.is_uuid(second) and first != second, "new_uuid gives distinct well-formed identifiers")


func _test_recorded_terminal_closure_stays_administrative_on_recipe_replay() -> void:
	var program := GateriScenarioCompiler.compile(_document([
		_block(Schema.ACTION_DOWN, {"channel": "heavy", "terminal_closure": String(Schema.CLOSURE_ADMIN)}),
		_block(Schema.ACTION_END),
	]), {&"player": _adapter.profile})
	_check(program.errors.is_empty(), "recorded truncated-hold recipe compiles with explicit administrative closure")
	_adapter.clear_run_evidence()
	var result := await _run_program(program)
	_check(String(result.get("status", "")) == "completed", "recorded truncated-hold recipe replay completes")
	_check(_matching_ticks(_adapter.consumed, &"heavy", &"pressed").size() == 1, "recorded truncated hold preserves its real press")
	_check(_matching_ticks(_adapter.consumed, &"heavy", &"released").is_empty(), "recorded truncated hold replay does not invent a heavy release")
	var admin_closed := false
	for span: Dictionary in (result.get("observed_spans", []) as Array):
		if StringName(span.get("channel", "")) == &"heavy" and StringName(span.get("closure", "")) == Schema.CLOSURE_ADMIN:
			admin_closed = true
	_check(admin_closed, "recorded truncated hold retains administrative closure evidence")


## The host-stepped tick source (`GateriScenarioClock.TickSource.HOST_STEPPED`): physics frames advance nothing, each
## `begin_tick()` and `end_tick()` pair is one tick, and a step at the physics rate runs the recipe the physics-frame
## source runs, tick for tick, to the same final state. At another rate the gameplay step is the clock's.
func _test_host_stepped_clock_runs_the_physics_schedule() -> void:
	var document := _document([
		_block(Schema.ACTION_TAP, {"channel": "light", "duration_s": 0.02}),
		_block(Schema.ACTION_WAIT, {"duration_s": 0.05}),
		_block(Schema.ACTION_DOWN, {"channel": "guard"}),
		_block(Schema.ACTION_WAIT, {"duration_s": 0.03}),
		_block(Schema.ACTION_UP, {"channel": "guard"}),
	])
	var program := GateriScenarioCompiler.compile(document, {&"player": _adapter.profile})
	_check(program.errors.is_empty(), "host-stepped recipe compiles")
	_adapter.clear_run_evidence()
	var physics_result := await _run_program(program)
	var physics_consumed := _adapter.consumed.duplicate(true)
	_check(String(physics_result.get("status", "")) == "completed", "physics-frame reference run completes")

	var clock := _SteppedClock.new()
	clock.rate = Engine.physics_ticks_per_second
	var stepped_result := await _run_host_stepped(program, clock)
	_check(String(stepped_result.get("status", "")) == "completed", "host-stepped run completes")
	_check(int(stepped_result.get("ticks", -1)) == int(physics_result.get("ticks", -2)) \
			and int(stepped_result.get("gameplay_us", -1)) == int(physics_result.get("gameplay_us", -2)),
		"host-stepped run at the physics rate takes the physics-frame run's ticks and gameplay time")
	_check(_adapter.consumed == physics_consumed, "host-stepped run feeds the actor the physics-frame run's input on every tick")
	_check(String(stepped_result.get("final_state_hash", "")) == String(physics_result.get("final_state_hash", "")),
		"host-stepped run ends in the physics-frame run's final state")

	clock = _SteppedClock.new()
	clock.rate = 20
	var slow_result := await _run_host_stepped(program, clock)
	var segments := slow_result.get("clock_segments", []) as Array
	_check(String(slow_result.get("status", "")) == "completed" \
			and int(slow_result.get("gameplay_us", -1)) == int(slow_result.get("ticks", 0)) * 50_000,
		"a 20 Hz host-stepped clock advances 50 ms of gameplay time a tick")
	_check(not segments.is_empty() and int((segments[0] as Dictionary).get("physics_ticks_per_second", 0)) == 20,
		"the clock segment records the host clock's tick rate")


## A recording whose telemetry stream meets a leaf no declared channel owns fails at that tick with the stream's message.
## It used to complete with no error, the problem only in `close_telemetry_stream()`'s summary. The same recipe with the
## same stream and no stray leaf completes, so the failure is the stream's.
func _test_recording_whose_stream_fails_fails_with_its_message() -> void:
	var program := GateriScenarioCompiler.compile(_document([
		_block(Schema.ACTION_TAP, {"channel": "light", "duration_s": 0.05}),
	]), {&"player": _adapter.profile})
	_check(program.errors.is_empty(), "stream-failure recipe compiles")
	var clean := await _run_recording_with_stream(program, false)
	_check(String((clean["result"] as Dictionary).get("status", "")) == "completed" and String(clean["stream_error"]) == "",
		"a recording whose stream meets no problem completes (%s, %s)" % [(clean["result"] as Dictionary).get("status", ""), clean["stream_error"]])
	var broken := await _run_recording_with_stream(program, true)
	var result := broken["result"] as Dictionary
	_print_result("stream_failed_recording", result)
	var stream_error := String(broken["stream_error"])
	_check(stream_error.contains("lies in no declared channel"), "the stream met the stray leaf (%s)" % stream_error)
	_check(String(result.get("status", "")) == "failed", "a recording whose telemetry stream failed fails (%s)" % result.get("status", ""))
	_check(int(result.get("ticks", -1)) == 1, "it fails at the tick the stream failed, its first (ticks=%d)" % int(result.get("ticks", -1)))
	_check((result.get("errors", PackedStringArray()) as PackedStringArray).has("Telemetry stream: %s" % stream_error),
		"its errors carry the stream's message (%s)" % result.get("errors", []))


## A recipe recorded with its telemetry streamed to a file, as a headless run records: `{result, stream_error}`, the
## second from the stream's close summary. `stray_leaf` gives the actor's packet a leaf no channel owns.
func _run_recording_with_stream(program: GateriScenarioProgram, stray_leaf: bool) -> Dictionary:
	_adapter.clear_run_evidence()
	_adapter.stray_packet_leaf = stray_leaf
	_last_result.clear()
	var path := ProjectSettings.globalize_path("res://tmp/system/scenario-runner-contract/stream.zst")
	_check(_runner.configure(program, {&"player": _adapter}).is_empty(), "streamed recipe configures")
	_runner.start(GateriScenarioRunner.Mode.RECIPE)
	_check(_runner.stream_telemetry_to(path, {"scenario": {"name": "runner_stream"}}) == OK, "the recording opens its telemetry stream")
	# The stream also reports a stray leaf with push_error: expected here, so it stays out of the log the lanes read
	# (`Engine.print_error_messages`, documented for this use in test suites, doc/classes/Engine.xml 4.7.2). It hides
	# every error print, a failed check's included, so it covers the wait alone and the wait's own check follows it.
	Engine.print_error_messages = not stray_leaf
	var guard := 0
	while _runner.state in [GateriScenarioRunner.State.RUNNING, GateriScenarioRunner.State.PAUSED] and guard < 600:
		guard += 1
		await physics_frame
	Engine.print_error_messages = true
	_check(guard < 600, "streamed recording terminates inside its hard deterministic budget")
	var summary := _runner.close_telemetry_stream()
	_adapter.stray_packet_leaf = false
	DirAccess.remove_absolute(path)
	return {"result": _last_result.duplicate(true), "stream_error": String(summary.get("error", ""))}


## A recording whose semantic state the replay contract refuses (a Node in an actor's checkpoint state) fails at its
## first tick with the validator's message, the one an exact replay of its tape is refused with. It used to complete
## with no error, an empty final hash and a tape that held no checkpoint.
func _test_recording_with_a_refused_semantic_state_fails_at_its_first_tick() -> void:
	var program := GateriScenarioCompiler.compile(_document([
		_block(Schema.ACTION_TAP, {"channel": "light", "duration_s": 0.05}),
	]), {&"player": _adapter.profile})
	_check(program.errors.is_empty(), "refused-state recipe compiles")
	_adapter.clear_run_evidence()
	_adapter.checkpoint_extra = {"owner": _consumer}
	var refusals := GateriScenarioReplayContract.validate_semantic_value({"player": _adapter.checkpoint_state()})
	var result := await _run_program(program)
	_adapter.checkpoint_extra = {}
	_print_result("refused_state_recording", result)
	var errors := result.get("errors", PackedStringArray()) as PackedStringArray
	_check(refusals.size() == 1 and refusals[0].begins_with("root.player.owner contains unsupported type Object"),
		"the validator refuses the Node in the checkpoint state (%s)" % refusals)
	_check(String(result.get("status", "")) == "failed",
		"a recording whose semantic state the validator refuses fails (%s)" % result.get("status", ""))
	_check(int(result.get("ticks", -1)) == 1, "it fails at its first tick (ticks=%d)" % int(result.get("ticks", -1)))
	_check(refusals.size() == 1 and errors == PackedStringArray(["Semantic state at tick 0: %s" % refusals[0]]),
		"its errors are the validator's message at tick 0, once (%s)" % errors)


## Runs `program` as a game that steps itself would: physics frames pass with no tick, then each step is
## `begin_tick()`, the actor consuming its input, `end_tick()`.
func _run_host_stepped(program: GateriScenarioProgram, clock: GateriScenarioClock) -> Dictionary:
	_last_result.clear()
	_adapter.clear_run_evidence()
	# The game's step consumes the input here, not the physics-frame consumer.
	_consumer.runner = null
	_check(_runner.configure(program, {&"player": _adapter}, clock).is_empty(), "host-stepped recipe configures")
	_runner.start(GateriScenarioRunner.Mode.RECIPE)
	for _frame in 3:
		await physics_frame
	_check(_runner.current_tick() == 0 and _adapter.consumed.is_empty(), "physics frames advance no host-stepped tick")
	var guard := 0
	while _runner.state == GateriScenarioRunner.State.RUNNING and guard < 600:
		guard += 1
		_runner.begin_tick()
		_adapter.consume_pending()
		_runner.end_tick()
	_check(guard < 600, "host-stepped run terminates inside its hard deterministic budget")
	_consumer.runner = _runner
	return _last_result.duplicate(true)


func _run_program(program: GateriScenarioProgram, time_authority: GateriScenarioClock = null) -> Dictionary:
	_last_result.clear()
	var errors := _runner.configure(program, {&"player": _adapter}, time_authority)
	_check(errors.is_empty(), "recipe configures against its declared adapter")
	_runner.start(GateriScenarioRunner.Mode.RECIPE)
	await _wait_for_runner()
	return _last_result.duplicate(true)


func _wait_for_runner() -> void:
	var guard := 0
	while _runner.state in [GateriScenarioRunner.State.RUNNING, GateriScenarioRunner.State.PAUSED] and guard < 600:
		guard += 1
		await physics_frame
	_check(guard < 600, "runner terminates inside its hard deterministic budget")


func _on_run_finished(result: Dictionary) -> void:
	_last_result = result.duplicate(true)


func _telemetry_semantic_hashes(samples: Array[Dictionary]) -> Array[String]:
	var result: Array[String] = []
	for sample: Dictionary in samples:
		result.append(String(sample.get("semantic_state_hash", "")))
	return result


func _pre_tick_pending_moves(samples: Array[Dictionary]) -> Array[Vector2]:
	var result: Array[Vector2] = []
	for sample: Dictionary in samples:
		var observations := sample.get("pre_tick_observations", {}) as Dictionary
		var player := observations.get("player", {}) as Dictionary
		result.append(player.get("pending_move", Vector2.ZERO) as Vector2)
	return result


func _all_pre_tick_phases_are_tick_head(samples: Array[Dictionary]) -> bool:
	for sample: Dictionary in samples:
		if String(sample.get("pre_tick_observation_phase", "")) != "tick_head_pre_input":
			return false
	return not samples.is_empty()


func _all_vectors_zero(values: Array[Vector2]) -> bool:
	for value: Vector2 in values:
		if not value.is_zero_approx():
			return false
	return true


func _document(blocks: Array[Dictionary]) -> GateriScenarioDocument:
	var document := GateriScenarioDocument.create("Runner lifecycle")
	document.stage = {"preset": "neutral_studio", "options": {}}
	document.clock = {"base_physics_ticks": Engine.physics_ticks_per_second, "gameplay_scale": 1.0, "preserve_precision": true}
	document.limits = {"max_duration_s": 3.0, "pre_roll_s": 0.0, "post_roll_s": 0.0}
	document.actors = [{
		"id": "player", "role": "player", "actor_kind": "player", "team": "player",
		"behavior": "scripted", "transform": {"position": [0.0, 1.0, 0.0], "yaw_deg": 0.0},
	}]
	document.tracks = [{"actor": "player", "blocks": blocks}]
	return document


func _block(kind: StringName, values: Dictionary = {}) -> Dictionary:
	var block := {"id": Schema.new_uuid(), "kind": String(kind)}
	for key: Variant in values.keys():
		block[key] = values[key]
	return block


static func _matching_ticks(samples: Array[Dictionary], channel: StringName, field: StringName) -> Array[int]:
	var ticks: Array[int] = []
	for index in samples.size():
		var value: Dictionary = samples[index].get(channel, {}) as Dictionary
		if bool(value.get(field, false)):
			ticks.append(index)
	return ticks


static func _first_false_after(samples: Array[Dictionary], channel: StringName, field: StringName, start: int) -> bool:
	for index in range(start + 1, samples.size()):
		var value: Dictionary = samples[index].get(channel, {}) as Dictionary
		if not bool(value.get(field, false)):
			return true
	return false


static func _same_tick_edges(samples: Array[Dictionary], channel: StringName) -> bool:
	for sample: Dictionary in samples:
		var value: Dictionary = sample.get(channel, {}) as Dictionary
		if bool(value.get("pressed", false)) and bool(value.get("released", false)):
			return true
	return false


static func _all_sources_are(values: Array[StringName], expected: StringName) -> bool:
	if values.is_empty():
		return false
	for value: StringName in values:
		if value != expected:
			return false
	return true


static func _errors_contain(errors: PackedStringArray, needle: String) -> bool:
	for error: String in errors:
		if error.contains(needle):
			return true
	return false


## One line a case: how the run ended, as a caller reading the result sees it.
func _print_result(case_name: String, result: Dictionary) -> void:
	print("RUNNER_RESULT %s status=%s ticks=%d errors=%s" % [
		case_name, result.get("status", ""), int(result.get("ticks", -1)), result.get("errors", PackedStringArray()),
	])


func _check(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
		print("PASS: %s" % label)
	else:
		_failed += 1
		printerr("FAIL: %s" % label)
