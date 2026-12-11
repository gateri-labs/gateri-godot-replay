class_name BareSlot
extends Control
## One cell of a two-cell tray. A filled cell can be dragged and an empty one takes a drop, both through the engine's own
## drag and drop (`_get_drag_data`, `_can_drop_data`, `_drop_data`), which only a real pointer press, a move past the drag
## threshold and a release deliver.

var panel: BarePointerPanel
var index := 0
var filled := false


func _get_drag_data(_at_position: Vector2) -> Variant:
	return {"from": index} if filled else null


func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
	return not filled and data is Dictionary and (data as Dictionary).has("from")


func _drop_data(_at_position: Vector2, data: Variant) -> void:
	panel.move_item(int((data as Dictionary)["from"]), index)
