class_name BareAdapter
extends GateriScenarioActorAdapter
## A point that moves along x at the held `move` vector, one fixed step a physics frame.

const SPEED := 2.0

var _id: StringName
var _profile := GateriScenarioChannelProfile.new()
var _move := Vector2.ZERO
var _position := Vector3.ZERO
## The video lane's planted mutant: the `BARE_MUTANT_CALL`th step (the environment, counted from 1) moves the point 0.1 further than
## the tape's, so a replay of a tape recorded without it diverges there. Unset (the default), nothing changes.
var _steps := 0
var _mutant_step := int(OS.get_environment("BARE_MUTANT_CALL"))
## True while the workbench records: the point then reads the arrow keys itself and reports the vector it consumed.
var _observing := false
## A seeded walker draws its sideways step from this generator, seeded by the scenario's seed (null on an unseeded one).
var _seeded: RandomNumberGenerator
## The step probe the host built with this walker: its count is part of the checkpoint (null on an adapter built without one).
var probe: BareStepProbe


func _init(id: StringName) -> void:
	_id = id
	_profile.declare(&"move", GateriScenarioSchema.ChannelKind.VECTOR2)


## Makes this walker a seeded one: every step it takes also moves it a little sideways by a draw from `scenario_seed`'s sequence,
## so the seed is part of what happens and a tape recorded under another seed holds other positions.
func seed_from(scenario_seed: int) -> void:
	_seeded = RandomNumberGenerator.new()
	_seeded.seed = scenario_seed


func actor_id() -> StringName:
	return _id


func channel_profile() -> GateriScenarioChannelProfile:
	return _profile


func records_consumed_intent() -> bool:
	return true


func start_consumed_intent_observation() -> void:
	_observing = true


func stop_consumed_intent_observation() -> void:
	_observing = false


## Called by the host every physics frame: while recording, the point consumes the arrow keys as its intent.
func read_live_input() -> void:
	if _observing:
		_consume(Input.get_vector(&"ui_left", &"ui_right", &"ui_up", &"ui_down"))


func apply_channel_state(state: Dictionary) -> void:
	_consume((state.get(&"move", {}) as Dictionary).get(&"vector", Vector2.ZERO) as Vector2)


func encode_channel_state(state: Dictionary) -> Dictionary:
	return state.duplicate(true)


func apply_intent_snapshot(snapshot: Dictionary) -> void:
	_consume((snapshot.get(&"move", {}) as Dictionary).get(&"vector", Vector2.ZERO) as Vector2)


func decode_intent_snapshot(snapshot: Dictionary) -> Dictionary:
	return snapshot.duplicate(true)


func observe() -> Dictionary:
	return {"position": _position}


func checkpoint_state() -> Dictionary:
	var state := {"x": checkpoint_scalar(_position.x), "z": checkpoint_scalar(_position.z)}
	if probe != null:
		state["probe_steps"] = probe.steps
	return state


func administrative_reset() -> void:
	_move = Vector2.ZERO


func _consume(vector: Vector2) -> void:
	_move = vector
	if _observing:
		consumed_intent_snapshot.emit({&"move": {&"vector": vector}}, &"physical")
	var step := 1.0 / float(Engine.physics_ticks_per_second)
	_position += Vector3(_move.x, 0.0, _move.y) * SPEED * step
	_steps += 1
	if _seeded != null:
		_position.z += _seeded.randf_range(-0.01, 0.01)
	if _steps == _mutant_step:
		_position.x += 0.1


func position_now() -> Vector3:
	return _position
