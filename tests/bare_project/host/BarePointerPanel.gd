class_name BarePointerPanel
extends Control
## A button that counts its presses and a two-cell tray holding one item, laid out by hand in the 320 by 180 viewport.
## `clicks`, `drops` and `item_slot` change only when the GUI handles a real mouse event, so they are the state a pointer
## scenario is judged on. `BARE_BUTTON_SHIFT` (pixels, the environment) moves the button right, the planted mutant of the
## check: a tape recorded without it clicks where the button no longer is.

var clicks := 0
var drops := 0
var item_slot := 0
## Presses of the button `spawn_late()` adds, wheel notches the pad saw (up is plus), and double-click presses it saw.
var late_clicks := 0
var wheel := 0
var doubles := 0
## Presses of the `bare_mark` action (the key beside the mouse in the pointer-and-keys scenario), counted from `Input` once a physics step.
var marks := 0
## Presses of the same action as an input event reached `_input` (a game that reads events, not `Input`, counts here).
var key_events := 0
var _slots: Array[BareSlot] = []
var _late_box: VBoxContainer
## The UI targets a scenario names (`click` with `"target": "count_button"`), by name.
var _targets: Dictionary = {}


func _ready() -> void:
	var button := Button.new()
	button.text = "Count"
	button.position = Vector2(10.0 + float(OS.get_environment("BARE_BUTTON_SHIFT").to_int()), 10.0)
	button.size = Vector2(70.0, 24.0)
	button.pressed.connect(_on_pressed)
	add_child(button)
	for index in 2:
		var slot := BareSlot.new()
		slot.panel = self
		slot.index = index
		slot.position = Vector2(110.0 + 90.0 * index, 10.0)
		slot.size = Vector2(50.0, 50.0)
		add_child(slot)
		_slots.append(slot)
	_slots[0].filled = true
	_targets[&"count_button"] = button
	_targets[&"slot_0"] = _slots[0]
	_targets[&"slot_1"] = _slots[1]
	var pad := BareWheelArea.new()
	pad.panel = self
	pad.position = Vector2(10.0, 100.0)
	pad.size = Vector2(100.0, 50.0)
	add_child(pad)
	_targets[&"wheel_pad"] = pad
	# A box with a label already in it: a button added to it has no place until the engine's next layout pass.
	_late_box = VBoxContainer.new()
	_late_box.position = Vector2(190.0, 100.0)
	_late_box.size = Vector2(120.0, 70.0)
	var heading := Label.new()
	heading.text = "Late"
	_late_box.add_child(heading)
	add_child(_late_box)


## Adds a button to the box this tick: its rect is (0, 0) until the layout runs, then it sits under the label. The scenario
## names it `late_button`, and a block that does resolves it one tick later.
func spawn_late() -> void:
	var late := Button.new()
	late.text = "Late"
	late.custom_minimum_size = Vector2(60.0, 20.0)
	late.pressed.connect(func() -> void: late_clicks += 1)
	_late_box.add_child(late)
	_targets[&"late_button"] = late


## The host's `ui_target_rect()`: a control's rect in the viewport, empty for a name the panel does not know or a control that is
## not in the tree or has no size yet.
func target_rect(target_id: StringName) -> Rect2:
	var control: Control = _targets.get(target_id, null) as Control
	if control == null or not is_instance_valid(control) or not control.is_visible_in_tree():
		return Rect2()
	return control.get_global_rect()


func move_item(from_slot: int, to_slot: int) -> void:
	_slots[from_slot].filled = false
	_slots[to_slot].filled = true
	item_slot = to_slot
	drops += 1


## Polled, as a game that reads `Input` does: the take's key reaches the engine's input state, and the replay's adapter presses it there.
func _physics_process(_delta: float) -> void:
	if InputMap.has_action(&"bare_mark") and Input.is_action_just_pressed(&"bare_mark"):
		marks += 1


func _input(event: InputEvent) -> void:
	if InputMap.has_action(&"bare_mark") and event.is_action_pressed(&"bare_mark") and not event.is_echo():
		key_events += 1


func _on_pressed() -> void:
	clicks += 1
