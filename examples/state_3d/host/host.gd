class_name State3DHost
extends GateriScenarioHost
## Build the 3D world, hand the runner one adapter.

var _world: State3DWorld
var _adapter: State3DAdapter


func build_world(_document: GateriScenarioDocument) -> PackedStringArray:
	teardown_world()
	_world = State3DWorld.new()
	add_child(_world)
	_adapter = State3DAdapter.new(&"player", _world)
	return PackedStringArray()


func teardown_world() -> void:
	if _adapter != null:
		_adapter.dispose()
	_adapter = null
	if is_instance_valid(_world):
		_world.free()
	_world = null


func actor_adapters() -> Dictionary:
	return {&"player": _adapter} if _adapter != null else {}


func clock() -> GateriScenarioClock:
	return GateriScenarioClock.new()


func content_hash() -> String:
	return "state-3d-1".sha256_text()
