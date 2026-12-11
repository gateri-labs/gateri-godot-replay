class_name BareJumper
extends CharacterBody3D
## The game of the edge flow: a capsule on a floor that jumps on `is_action_just_pressed()` and cuts the jump short on
## `is_action_just_released()`, the two reads a platformer makes of one key. It keeps what it read, tick by tick, so a take and its
## replay can be compared on the edges themselves and not only on where they leave the body.

const JUMP_SPEED := 6.0
const GRAVITY := 20.0

var jumps := 0
var cuts := 0
## One `[step, just_pressed, pressed, just_released]` per physics step in which any of the three was true.
var reads: Array = []
var _steps := 0


func _physics_process(delta: float) -> void:
	_steps += 1
	var just_pressed := Input.is_action_just_pressed(&"jump")
	var pressed := Input.is_action_pressed(&"jump")
	var just_released := Input.is_action_just_released(&"jump")
	if just_pressed or pressed or just_released:
		reads.append([_steps, just_pressed, pressed, just_released])
	if is_on_floor():
		if just_pressed:
			velocity.y = JUMP_SPEED
			jumps += 1
	else:
		velocity.y -= GRAVITY * delta
		if just_released and velocity.y > 0.0:
			velocity.y *= 0.5
			cuts += 1
	move_and_slide()
