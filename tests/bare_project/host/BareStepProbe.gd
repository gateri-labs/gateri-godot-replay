class_name BareStepProbe
extends Node
## A game node that steps before every other node of a physics frame, as a user's game may (priority -1000, below the runner's
## head at -60 and below any priority the workbench could pick). It counts its steps, so the walker's checkpoint changes on the
## first step of a run: a take that began after that step would record a different tick 0 than its replay sees.

var steps := 0


func _init() -> void:
	process_physics_priority = -1000
	process_mode = Node.PROCESS_MODE_PAUSABLE


func _physics_process(_delta: float) -> void:
	steps += 1
