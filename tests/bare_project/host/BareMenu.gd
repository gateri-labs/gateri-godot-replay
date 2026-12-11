class_name BareMenu
extends VBoxContainer
## Three buttons in a column; the first holds focus. `activations` counts presses and `last_activated` is the index of the
## last one, which no tick of the simulation sets: only the GUI's own handling of an action event does.

var activations := 0
var last_activated := -1


func _ready() -> void:
	for index in 3:
		var button := Button.new()
		button.text = "Entry %d" % index
		button.pressed.connect(_on_pressed.bind(index))
		add_child(button)
	(get_child(0) as Button).grab_focus()


func focus_index() -> int:
	for index in get_child_count():
		if (get_child(index) as Control).has_focus():
			return index
	return -1


func _on_pressed(index: int) -> void:
	activations += 1
	last_activated = index
