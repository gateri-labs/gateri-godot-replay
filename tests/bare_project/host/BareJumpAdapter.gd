class_name BareJumpAdapter
extends GateriInputMapActorAdapter
## The jumper's one actor: the base class drives and records the `jump` action through the InputMap, this subclass says what a
## checkpoint compares.

var _body: BareJumper


func _init(id: StringName, body: BareJumper) -> void:
	super(id)
	_body = body
	bind_button(&"jump", &"jump")


func observe() -> Dictionary:
	return {"position": _body.global_position}


func checkpoint_state() -> Dictionary:
	return {
		"y": checkpoint_scalar(_body.global_position.y),
		"vy": checkpoint_scalar(_body.velocity.y),
		"jumps": _body.jumps,
		"cuts": _body.cuts,
	}


## What the game read, step by step: the part of a take the edge flow compares between the recorded run and the replay.
func reads() -> Array:
	return _body.reads.duplicate(true)
