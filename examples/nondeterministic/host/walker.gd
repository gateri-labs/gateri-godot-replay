class_name Walker
extends Node
## A walker that is not repeatable, on purpose, in the two commonest ways. `cause` picks one.
##   "random_jitter": an unseeded `randf()` moves it each tick. The fix: draw from a RandomNumberGenerator the host seeds
##       from the scenario's seed, and keep that generator in the state a checkpoint reads.
##   "wall_clock":    its speed follows `Time.get_ticks_usec()`, real time, not ticks. The fix: use the tick's `delta` (a
##       fixed step) or a tick counter, never the wall clock, to decide anything that changes the game.

var cause := "random_jitter"
var position := Vector2.ZERO


func _physics_process(delta: float) -> void:
	var speed := 120.0
	if cause == "wall_clock":
		speed += float(Time.get_ticks_usec() % 1000) / 10.0
	position.x += Input.get_axis("move_left", "move_right") * speed * delta
	if cause == "random_jitter":
		position.x += randf() * 0.01
