extends SceneTree
## A command line stand-in that prints at most one line and quits with a fixed code.


func _initialize() -> void:
	print("seven")
	quit(7)
