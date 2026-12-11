class_name Walker
extends Node
## The game: a point that walks with the move keys and jumps. It reads the InputMap and knows nothing about the toolkit.

var position := Vector2.ZERO
var height := 0.0
var _vertical_speed := 0.0


func _physics_process(delta: float) -> void:
	position.x += Input.get_axis("move_left", "move_right") * 120.0 * delta
	if Input.is_action_just_pressed("jump") and height == 0.0:
		_vertical_speed = 300.0
	_vertical_speed -= 900.0 * delta
	height = maxf(height + _vertical_speed * delta, 0.0)
	if height == 0.0:
		_vertical_speed = 0.0
