extends SceneTree
## A command line stand-in that prints one line every frame and never quits, for the streaming, cancel and timeout cases.

var _frame := 0


func _process(_delta: float) -> bool:
	_frame += 1
	print("chatter %d" % _frame)
	return false
