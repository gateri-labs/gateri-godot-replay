class_name NondeterministicHost
extends GateriScenarioHost
## The quickstart host, with the actor's `actor_kind` choosing which way the game is not repeatable.

var _walker: Walker
var _adapter: QuickstartAdapter


func build_world(document: GateriScenarioDocument) -> PackedStringArray:
	teardown_world()
	_walker = Walker.new()
	_walker.cause = String((document.actors[0] as Dictionary).get("actor_kind", "random_jitter"))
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
	return "nondeterministic-1".sha256_text()
