class_name BarePointerAdapter
extends GateriPointerActorAdapter
## The pointer adapter of the bare project's panel: the toolkit's adapter pushes the mouse, the panel's GUI does the rest, and
## this reports what the GUI changed.

var _panel: BarePointerPanel


func _init(id: StringName, panel: BarePointerPanel) -> void:
	super(id)
	_panel = panel


func observe() -> Dictionary:
	return checkpoint_state()


func checkpoint_state() -> Dictionary:
	return {"clicks": _panel.clicks, "drops": _panel.drops, "item_slot": _panel.item_slot,
		"late_clicks": _panel.late_clicks, "wheel": _panel.wheel, "doubles": _panel.doubles}


## `spawn_late` adds a button to the panel on the tick the command runs (a scenario then clicks it by name).
func supports_command(command_id: StringName) -> bool:
	return command_id == &"spawn_late"


func command_ids() -> Array[StringName]:
	return [&"spawn_late"]


func execute_command(command_id: StringName, _params: Dictionary) -> Dictionary:
	if command_id != &"spawn_late":
		return {"error": "unsupported"}
	_panel.spawn_late()
	return {}
