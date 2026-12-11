extends SceneTree
## A command line stand-in that prints at most one line and quits with a fixed code.


func _initialize() -> void:
	printerr("SCENARIO_RUN failed: FOREIGN_DOMAIN tape recorded in another domain")
	quit(3)
