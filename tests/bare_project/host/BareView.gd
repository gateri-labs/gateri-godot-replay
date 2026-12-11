class_name BareView
extends Node2D
## What the bare host shows: a floor line and one disc a walker, x along the floor and z up the picture.

const UNIT := 100.0

## `() -> Dictionary` of the host's adapters.
var adapters := Callable()
## Set by the host's `draw_divergence`: a ring on each walker from then on.
var marked := false


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, Vector2(320, 180)), Color(0.12, 0.14, 0.2))
	draw_line(Vector2(20, 150), Vector2(300, 150), Color(0.5, 0.55, 0.65), 2.0)
	if not adapters.is_valid():
		return
	for adapter: GateriScenarioActorAdapter in (adapters.call() as Dictionary).values():
		if not adapter is BareAdapter:
			continue
		var at := (adapter as BareAdapter).position_now()
		draw_circle(Vector2(40.0 + at.x * UNIT, 140.0 + at.z * UNIT), 8.0, Color(0.95, 0.75, 0.2))
		if marked:
			draw_arc(Vector2(40.0 + at.x * UNIT, 140.0 + at.z * UNIT), 14.0, 0.0, TAU, 24, Color(0.9, 0.15, 0.15), 2.0)
