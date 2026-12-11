class_name ComposedPointerAdapter
extends GateriPointerActorAdapter
## The shape a buyer's cursor adapter takes: a pointer adapter that holds a typed `GateriInputMapActorAdapter` for the keys
## beside the mouse. It exists so the exit-leak test loads the two toolkit adapters through a type reference, as a game does.

var _keys: GateriInputMapActorAdapter


func _init(actor_id: StringName) -> void:
	super(actor_id)
	_keys = GateriInputMapActorAdapter.from_input_map(actor_id)


func dispose() -> void:
	_keys.dispose()
	super()
