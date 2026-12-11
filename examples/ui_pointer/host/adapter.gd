class_name UiPointerAdapter
extends GateriPointerActorAdapter
## The mouse adapter: the toolkit pushes the recorded mouse, the button reacts, and this reports what the click changed. A replay
## must reproduce `clicks` at every checkpoint, so a click that hit nothing shows as a mismatch.

var _host: UiPointerHost


func _init(id: StringName, host: UiPointerHost) -> void:
	super(id)
	_host = host


func observe() -> Dictionary:
	return checkpoint_state()


func checkpoint_state() -> Dictionary:
	return {"clicks": _host.clicks()}
