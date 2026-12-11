class_name QuickstartHost
extends GateriScenarioHost
## The whole host: build the game, hand the runner one adapter. `GateriInputMapActorAdapter.from_input_map()` binds every
## input action for you, so there is no list of channels to keep in step with the game.

var _walker: Walker
var _adapter: QuickstartAdapter


func build_world(_document: GateriScenarioDocument) -> PackedStringArray:
	teardown_world()
	_walker = Walker.new()
	add_child(_walker)
	_adapter = QuickstartAdapter.new(&"player", _walker)
	return PackedStringArray()


func teardown_world() -> void:
	if _adapter != null:
		_adapter.dispose()
	_adapter = null
	if is_instance_valid(_walker):
		_walker.free()
	_walker = null


func actor_adapters() -> Dictionary:
	return {&"player": _adapter} if _adapter != null else {}


func clock() -> GateriScenarioClock:
	return GateriScenarioClock.new()


func content_hash() -> String:
	return "inputmap-quickstart-1".sha256_text()
