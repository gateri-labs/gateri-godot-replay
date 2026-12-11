class_name UiPointerHost
extends GateriScenarioHost
## A complete mouse-driven game: one button, in the game viewport the toolkit hands `bind()`. The three things a UI game must do
## are marked (1) to (3).

var _game_viewport: SubViewport
var _button: Button
var _adapter: UiPointerAdapter
var _clicks := 0


# (1) Keep the viewport `bind()` is handed. The toolkit pushes the recorded mouse into it, so the game's controls must live in it.
func bind(game_viewport: SubViewport) -> PackedStringArray:
	_game_viewport = game_viewport
	return PackedStringArray()


func build_world(_document: GateriScenarioDocument) -> PackedStringArray:
	teardown_world()
	_clicks = 0
	_button = Button.new()
	_button.text = "Count"
	_button.position = Vector2(100, 70)
	_button.size = Vector2(120, 40)
	_button.pressed.connect(func() -> void: _clicks += 1)
	_game_viewport.add_child(_button)
	# (2) Give the adapter the same viewport, or every click is pushed into nothing: the run is then refused.
	_adapter = UiPointerAdapter.new(&"ui", self).set_viewport(_game_viewport) as UiPointerAdapter
	return PackedStringArray()


func teardown_world() -> void:
	if _adapter != null:
		_adapter.dispose()
	_adapter = null
	if is_instance_valid(_button):
		_button.free()
	_button = null


func actor_adapters() -> Dictionary:
	return {&"ui": _adapter} if _adapter != null else {}


func clicks() -> int:
	return _clicks


# (3) Answer where each named control is, in the game viewport's pixels. A scenario then says `"target": "count_button"`.
func ui_target_rect(target_id: StringName) -> Rect2:
	if target_id == &"count_button" and is_instance_valid(_button):
		return _button.get_global_rect()
	return Rect2()


func clock() -> GateriScenarioClock:
	return GateriScenarioClock.new()


func content_hash() -> String:
	return "ui-pointer-1".sha256_text()
