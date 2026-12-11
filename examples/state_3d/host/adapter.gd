class_name State3DAdapter
extends GateriInputMapActorAdapter
## Every input action is a channel (`bind_input_map()`). The checkpoint holds the 3D state a replay must reproduce: the player's
## and the crate's transforms (a Transform3D, a Basis and a Quaternion are all legal replay values) and the crate's velocities.

var _world: State3DWorld


func _init(id: StringName, world: State3DWorld) -> void:
	super(id)
	_world = world
	bind_input_map()


func observe() -> Dictionary:
	return {"x": _world.player.position.x}


func checkpoint_state() -> Dictionary:
	var crate := _world.crate
	return {
		"player": _world.player.global_transform,
		"player_velocity": checkpoint_vector(_world.player.velocity, 0.0001),
		"crate": crate.global_transform,
		"crate_basis": crate.global_basis,
		"crate_rotation": crate.global_basis.get_rotation_quaternion(),
		"crate_velocity": crate.linear_velocity,
		"crate_spin": crate.angular_velocity,
	}
