class_name BareWheelArea
extends Panel
## A pad that counts what a pointer does over it: wheel notches (up is plus) and double-click presses. Both change only when the GUI
## hands the pad a real mouse event, so a scroll or double click block is judged on them.

var panel: BarePointerPanel


func _gui_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton or not (event as InputEventMouseButton).pressed:
		return
	var button := event as InputEventMouseButton
	if button.button_index == MOUSE_BUTTON_WHEEL_UP:
		panel.wheel += 1
	elif button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		panel.wheel -= 1
	elif button.double_click:
		panel.doubles += 1
