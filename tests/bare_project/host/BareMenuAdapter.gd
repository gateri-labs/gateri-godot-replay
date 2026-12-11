class_name BareMenuAdapter
extends GateriInputMapActorAdapter
## A menu driven by `ui_down` and `ui_accept`, the way a keyboard or a pad drives one. The menu is real GUI: its buttons take
## their focus and their press from action *events*, which only the adapter's event door delivers.

var _menu: BareMenu


func _init(id: StringName, menu: BareMenu) -> void:
	super(id)
	_menu = menu
	bind_button(&"down", &"ui_down", GateriScenarioSchema.ChannelKind.PULSE)
	bind_button(&"accept", &"ui_accept", GateriScenarioSchema.ChannelKind.PULSE)


## The fixture for an actor that is only driven: it opts out of the recording the InputMap adapter does, so the workbench's
## refusal to arm on a scenario with nothing to record stays covered.
func records_consumed_intent() -> bool:
	return false


func observe() -> Dictionary:
	return {"focus": _menu.focus_index(), "activated": _menu.activations}


func checkpoint_state() -> Dictionary:
	return {"focus": _menu.focus_index(), "activated": _menu.activations, "last": _menu.last_activated}
