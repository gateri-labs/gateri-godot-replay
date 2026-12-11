class_name QuickstartAdapter
extends GateriInputMapActorAdapter
## The adapter: every action is already a channel (`bind_input_map()`). All that is left is what a replay must reproduce.

var _walker: Walker


func _init(id: StringName, walker: Walker) -> void:
	super(id)
	_walker = walker
	bind_input_map()


# What the scenario's `wait_for` conditions read.
func observe() -> Dictionary:
	return {"x": _walker.position.x}


# What a replay must match at every checkpoint.
func checkpoint_state() -> Dictionary:
	return {"x": checkpoint_scalar(_walker.position.x), "height": checkpoint_scalar(_walker.height)}
