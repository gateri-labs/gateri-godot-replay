class_name State3DWorld
extends Node3D
## The game: a floor, a player (CharacterBody3D) that walks with the move keys, jumps and shoves a crate, and the crate
## (RigidBody3D). It reads the InputMap and knows nothing about the toolkit.

var player: CharacterBody3D
var crate: RigidBody3D


func _init() -> void:
	var floor_body := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	var floor_box := BoxShape3D.new()
	floor_box.size = Vector3(40.0, 1.0, 40.0)
	floor_shape.shape = floor_box
	floor_body.add_child(floor_shape)
	floor_body.position = Vector3(0.0, -0.5, 0.0)
	add_child(floor_body)
	player = CharacterBody3D.new()
	var player_shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	player_shape.shape = capsule
	player.add_child(player_shape)
	player.position = Vector3(0.0, 1.0, 0.0)
	add_child(player)
	crate = RigidBody3D.new()
	var crate_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.8, 0.8, 0.8)
	crate_shape.shape = box
	crate.add_child(crate_shape)
	crate.position = Vector3(2.0, 1.5, 0.3)
	crate.rotation = Vector3(0.0, 0.4, 0.0)
	add_child(crate)


func _physics_process(delta: float) -> void:
	var wish := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	player.velocity.x = wish.x * 3.0
	player.velocity.z = wish.y * 3.0
	if player.is_on_floor():
		player.velocity.y = 5.0 if Input.is_action_pressed("jump") else 0.0
	else:
		player.velocity.y -= 12.0 * delta
	var push := Vector3(player.velocity.x, 0.0, player.velocity.z)
	player.move_and_slide()
	# A CharacterBody3D does not push bodies by itself, and the slide has already stopped it: hand the crate the speed it walked at.
	for index in player.get_slide_collision_count():
		var other := player.get_slide_collision(index).get_collider()
		if other is RigidBody3D:
			(other as RigidBody3D).apply_central_impulse(push * 0.12)
