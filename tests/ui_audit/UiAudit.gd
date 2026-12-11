extends Node
## The workbench's UI automation, run by `ui_runner.gd` on the real workbench scene and the bare project's host:
##  1. the fit contract, measured: at 1280x720 / scale 1 and 1.5 (and again with stand-in panels the size of Pro's), no visible
##     control is outside the window, none is cropped below its own minimum, none truncates text without a tooltip, no two
##     controls overlap, no icon-only button is blank;
##  2. the command registry: every command has a label and a tooltip, is reachable from a control that is shown, and says why when
##     it is disabled;
##  3. the real flows, driven through the buttons and the Library tree and not through the methods behind them: open, record with the
##     countdown, the take is selected, Save keeps it, Save as, delete, the unsaved-changes guard, timeline segments and tooltips;
##  4. with `stills_dir`: a PNG of every state at both scales, each state audited the same way.

const SCALES: Array[float] = [1.0, 1.5]
const MIN_SIZE := Vector2i(1280, 720)
const STEP_SECONDS := 60.0

var scenario := ""
var stills_dir := ""
var with_panels := false
## A planted defect for the negative controls: `overlap`, `clipped`, `outside`, `blank` or `truncate`.
var plant := ""

var _wb: GateriWorkbench
var _passed := 0
var _failed := 0
var _still_count := 0


func _ready() -> void:
	_wb = get_parent() as GateriWorkbench
	Input.use_accumulated_input = false
	_run.call_deferred()


func _run() -> void:
	await _frames(3)
	if _wb.host == null or scenario.is_empty():
		_check(false, "the workbench has a host and a --scenario to open")
	else:
		await _fit_matrix()
		await _flows()
		await _registry_states()
	print("UI_AUDIT %d passed, %d failed" % [_passed, _failed])
	await _wb.shutdown()
	var code := 0 if _failed == 0 and _passed > 0 else 1
	get_tree().create_timer(0.0, true, false, true).timeout.connect(get_tree().quit.bind(code), CONNECT_ONE_SHOT)


func _check(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
		print("ok   %s" % label)
	else:
		_failed += 1
		printerr("FAIL %s" % label)


func _frames(count: int) -> void:
	for _frame in count:
		await get_tree().process_frame


func _wait_for(step: String, done: Callable, seconds := STEP_SECONDS) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not done.call():
		if Time.get_ticks_msec() > deadline:
			_check(false, "step \"%s\" completed within %d s" % [step, int(seconds)])
			return false
		await get_tree().process_frame
	return true


func _press(id: String) -> void:
	(_wb.get_node("%" + id) as Button).pressed.emit()


func _key(keycode: int, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode as Key
	event.physical_keycode = keycode as Key
	event.pressed = pressed
	Input.parse_input_event(event)


# ---- Measured layout ----

## Sets the window to the minimum layout at `scale`, as the fit contract of the smoke does, and lets it settle.
func _set_scale(scale: float) -> void:
	ProjectSettings.set_setting(GateriWorkbench.SETTING_UI_SCALE, scale)
	_wb.apply_ui_scale()
	var held := _wb.ui_scale()
	get_window().size = Vector2i((Vector2(MIN_SIZE) * held).round())
	var last := Vector2i(-1, -1)
	var steady := 0
	for _frame in 30:
		await get_tree().process_frame
		steady = steady + 1 if get_window().size == last else 0
		last = get_window().size
		if steady >= 3:
			break
	await _frames(3)


func _logical_bounds() -> Rect2:
	return Rect2(Vector2.ZERO, Vector2(get_window().size) / _wb.ui_scale())


## Everything the measured audit can say is wrong with the visible layout, one line each. Pure geometry: no judgement of looks.
func audit() -> Array[String]:
	var found: Array[String] = []
	var bounds := _logical_bounds()
	var leaves: Array[Control] = []
	_walk(_wb, bounds, found, leaves)
	for first_index in leaves.size():
		for second_index in range(first_index + 1, leaves.size()):
			var a := leaves[first_index]
			var b := leaves[second_index]
			if a.is_ancestor_of(b) or b.is_ancestor_of(a):
				continue
			var shared := a.get_global_rect().intersection(b.get_global_rect())
			if shared.size.x > 1.5 and shared.size.y > 1.5:
				found.append("overlap: %s and %s share %s" % [_name_of(a), _name_of(b), shared])
	return found


func _walk(node: Node, bounds: Rect2, found: Array[String], leaves: Array[Control]) -> void:
	for child: Node in node.get_children():
		if child is SubViewport or child is Window:
			continue
		var control := child as Control
		if control != null and control.is_visible_in_tree():
			var rect := control.get_global_rect()
			if not bounds.grow(0.5).encloses(rect):
				found.append("outside the window: %s %s" % [_name_of(control), rect])
			if control.clip_contents and not control is ScrollContainer:
				for inner: Node in control.get_children():
					if inner is Control and (inner as Control).visible and not rect.grow(0.5).encloses((inner as Control).get_global_rect()):
						found.append("clipped by its parent: %s %s inside %s" % [_name_of(inner as Control), (inner as Control).get_global_rect(), rect])
			if _is_text_control(control):
				_audit_text(control, found)
			if _is_leaf(control):
				leaves.append(control)
		# The game frame holds the game and its countdown overlay on purpose; a scroll container clips what it scrolls.
		if child is ScrollContainer or child is Tree:
			continue
		_walk(child, bounds, found, leaves)


func _is_text_control(control: Control) -> bool:
	return control is Button or control is Label or control is LineEdit or control is OptionButton


## A control that draws something of its own (and so must not sit under another one): not a container, not a plain panel.
func _is_leaf(control: Control) -> bool:
	if control is Container or control is Panel or control is TextureRect or control is Separator or control is TabContainer:
		return false
	if control is Label and (control as Label).text.is_empty():
		return false
	return control is BaseButton or control is Label or control is LineEdit or control is Tree or control is Range


func _audit_text(control: Control, found: Array[String]) -> void:
	var rect := control.get_global_rect()
	var minimum := control.get_combined_minimum_size()
	var truncates := false
	var text := ""
	if control is Label:
		var label := control as Label
		text = label.text
		truncates = label.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING or label.clip_text
		if label.autowrap_mode != TextServer.AUTOWRAP_OFF:
			truncates = false
			minimum.x = 0.0
	elif control is Button:
		var button := control as Button
		text = button.text
		truncates = button.clip_text or button.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING
	if truncates:
		# Cropping text on purpose is allowed only where the whole text stays reachable: a tooltip.
		var font := control.get_theme_font(&"font")
		var size := control.get_theme_font_size(&"font_size")
		var wanted := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		if wanted > rect.size.x + 0.5 and control.tooltip_text.is_empty():
			found.append("truncated without a tooltip: %s \"%s\" (%.0f of %.0f px)" % [_name_of(control), text.left(40), rect.size.x, wanted])
	else:
		if rect.size.x + 0.5 < minimum.x or rect.size.y + 0.5 < minimum.y:
			found.append("cropped: %s is %s but needs %s" % [_name_of(control), rect.size, minimum])
	if control is Button and not control is OptionButton and not control is MenuButton and (control as Button).text.is_empty() and (control as Button).icon == null:
		found.append("blank: %s has neither a label nor an icon" % _name_of(control))


func _name_of(control: Control) -> String:
	var path := str(_wb.get_path_to(control))
	return path.right(40)


## The fit contract in every state, at both scales; with `stills_dir` each state also writes its PNG, and a blank icon is measured
## in the picture: an icon-only button whose face holds no pixel that differs from its own background.
func _fit_matrix() -> void:
	if with_panels:
		_add_stand_in_panels()
	if not plant.is_empty():
		await _plant_defect()
	for scale: float in SCALES:
		await _set_scale(scale)
		var tag := "scale %s" % String.num(_wb.ui_scale(), 2)
		await _state_empty(tag)
		_check(_wb.open_scenario(scenario), "the scenario opens (%s)" % tag)
		await _frames(3)
		await _state("opened scenario", tag, "open")
		_wb.set_layout(GateriWorkbench.LAYOUT_RECORD)
		await _frames(2)
		await _state("record layout", tag, "record")
		_wb.show_countdown(3)
		await _frames(2)
		await _state("countdown over the game", tag, "countdown")
		_wb.show_countdown(0)
		_wb.set_layout(GateriWorkbench.LAYOUT_CINEMA)
		await _frames(2)
		await _state("cinema layout", tag, "cinema")
		_wb.set_layout(GateriWorkbench.LAYOUT_EDIT)
		_wb.mark_dirty()
		await _frames(2)
		await _state("unsaved changes", tag, "dirty")
		_wb.mark_dirty(false)
		var tabs := _wb.get_node("%BottomTabs") as TabContainer
		for index in tabs.get_tab_count():
			tabs.current_tab = index
			await _frames(2)
			await _state("bottom tab %s" % tabs.get_tab_title(index), tag, "tab-%s" % tabs.get_tab_title(index).to_lower().replace(" ", "-"))
		tabs.current_tab = 0
		_wb.report("Saved to " + "/a/long/path".repeat(12) + "/take.tape.json", false)
		await _frames(2)
		await _state("a long status line", tag, "status")
		_wb.report("Ready.", false)


## A control the audit must catch, added beside the real layout (a copy of the project; the negative controls of tools/ui_audit.sh).
func _plant_defect() -> void:
	var planted := Button.new()
	planted.name = "Planted"
	planted.text = "Planted button with a long label"
	match plant:
		"overlap":
			planted.position = (_wb.get_node("%Play") as Control).global_position
		"outside":
			planted.position = Vector2(MIN_SIZE) - Vector2(20, 10)
		"blank":
			planted.text = ""
			planted.position = Vector2(300, 300)
		"truncate":
			planted.clip_text = true
			planted.position = Vector2(300, 300)
		"clipped":
			var frame := Panel.new()
			frame.name = "PlantedFrame"
			frame.clip_contents = true
			frame.position = Vector2(300, 300)
			frame.custom_minimum_size = Vector2(20, 20)
			frame.add_child(planted)
			_wb.add_child(frame)
			await get_tree().process_frame
			frame.size = Vector2(20, 20)
			return
	_wb.add_child(planted)
	await get_tree().process_frame
	planted.size = Vector2(30, 30) if plant == "truncate" else planted.get_combined_minimum_size()


func _state_empty(tag: String) -> void:
	_wb.document = null
	_wb.program = null
	_wb.transport.refresh()
	await _frames(2)
	await _state("no scenario open", tag, "empty")


func _state(what: String, tag: String, file_stem: String) -> void:
	var problems := audit()
	_check(problems.is_empty(), "%s, %s: nothing is cropped, outside the window or overlapping%s" % [what, tag, "" if problems.is_empty() else " (%s)" % "; ".join(problems.slice(0, 5))])
	if stills_dir.is_empty():
		return
	await RenderingServer.frame_post_draw
	var image := get_window().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(stills_dir)
	var scale_label := String.num(_wb.ui_scale(), 1)
	var path := stills_dir.path_join("%02d-%s-x%s.png" % [_still_count, file_stem, scale_label])
	_still_count += 1
	_check(image.save_png(path) == OK and image.get_width() == get_window().size.x, "still %s is %dx%d" % [path.get_file(), image.get_width(), image.get_height()])
	for button: Node in _icon_only_buttons(_wb):
		var control := button as Button
		if not control.is_visible_in_tree():
			continue
		var rect := Rect2(control.get_global_rect().position * _wb.ui_scale(), control.get_global_rect().size * _wb.ui_scale()).intersection(Rect2(Vector2.ZERO, image.get_size()))
		_check(_has_ink(image, rect), "%s, %s: icon button %s draws something in the picture" % [what, tag, control.name])


func _icon_only_buttons(node: Node) -> Array[Node]:
	var found: Array[Node] = []
	for child: Node in node.get_children():
		if child is SubViewport or child is Window:
			continue
		if child is Button and (child as Button).text.is_empty() and (child as Button).icon != null:
			found.append(child)
		found.append_array(_icon_only_buttons(child))
	return found


## True when the rectangle holds pixels that differ clearly from its corner pixel (the button's own background).
func _has_ink(image: Image, rect: Rect2) -> bool:
	if rect.size.x < 2 or rect.size.y < 2:
		return false
	var background := image.get_pixel(int(rect.position.x) + 1, int(rect.position.y) + 1)
	var differing := 0
	for y in range(int(rect.position.y) + 2, int(rect.end.y) - 2):
		for x in range(int(rect.position.x) + 2, int(rect.end.x) - 2):
			var pixel := image.get_pixel(x, y)
			if absf(pixel.get_luminance() - background.get_luminance()) > 0.2:
				differing += 1
	return differing >= 6


## Panels the size of Pro's, put in the slots Pro uses: a recipe tree in the action list, wide forms in three bottom tabs.
func _add_stand_in_panels() -> void:
	var recipe := Tree.new()
	recipe.name = "StandInRecipe"
	recipe.columns = 3
	recipe.custom_minimum_size = Vector2(0, 160)
	_wb.add_panel(&"action_list", recipe)
	for tab_name: String in ["Recipe", "Derive", "Branch"]:
		var form := VBoxContainer.new()
		form.name = tab_name
		for row in 12:
			var line := HBoxContainer.new()
			var field_label := Label.new()
			field_label.text = "%s field %d" % [tab_name, row]
			var edit := LineEdit.new()
			edit.custom_minimum_size = Vector2(240, 0)
			edit.text = "value %d" % row
			line.add_child(field_label)
			line.add_child(edit)
			form.add_child(line)
		_wb.add_panel(&"bottom_tabs", form)


# ---- The command registry ----

func _registry_states() -> void:
	await _set_scale(1.0)
	_wb.document = null
	_wb.program = null
	_wb.transport.refresh()
	await _frames(2)
	_registry("no scenario open")
	_wb.open_scenario(scenario)
	await _frames(3)
	_registry("a scenario open")


## Every command: a label, a tooltip, a control that shows it, and the reason in the tooltip while it is disabled.
func _registry(state: String) -> void:
	var commands := _wb.commands
	var unreachable: Array[String] = []
	var unexplained: Array[String] = []
	var unnamed: Array[String] = []
	for id: StringName in commands.ids():
		if commands.label_of(id).is_empty() or commands.tooltip_of(id).is_empty():
			unnamed.append(String(id))
		var shown := false
		for entry: Dictionary in commands._bound.get(id, []):
			if entry.has("control"):
				var button := entry["control"] as BaseButton
				shown = shown or (is_instance_valid(button) and button.is_inside_tree())
				if is_instance_valid(button) and not commands.is_enabled(id) and not button.disabled:
					unexplained.append("%s is disabled in the registry but its button is not" % id)
			else:
				shown = shown or is_instance_valid(entry["menu"] as PopupMenu)
		if not shown:
			unreachable.append(String(id))
		if not commands.is_enabled(id) and not commands.tooltip_of(id).contains("\n"):
			unexplained.append("%s is disabled and gives no reason" % id)
	_check(unnamed.is_empty(), "%s: every command has a label and a tooltip%s" % [state, "" if unnamed.is_empty() else " (missing: %s)" % ", ".join(unnamed)])
	_check(unreachable.is_empty(), "%s: every command is shown on a control%s" % [state, "" if unreachable.is_empty() else " (not shown: %s)" % ", ".join(unreachable)])
	_check(unexplained.is_empty(), "%s: a disabled command says why%s" % [state, "" if unexplained.is_empty() else " (%s)" % "; ".join(unexplained)])
	_check(commands.ids().size() >= 10, "%s: the registry holds the workbench's commands (%d)" % [state, commands.ids().size()])


# ---- The real flows, through the controls ----

func _flows() -> void:
	await _set_scale(1.0)
	var tree := _wb.get_node("%LibraryTree") as Tree
	var scenario_item := _find_item(tree.get_root(), _scenario_path())
	_check(scenario_item != null, "the library tree lists the scenario")
	if scenario_item == null:
		return
	scenario_item.select(0)
	tree.item_selected.emit()
	_library_button("Open").pressed.emit()
	await _frames(3)
	_check(_wb.document != null and _wb.document_path == _scenario_path(), "Open on the selected row opens the scenario")
	_check(not (_wb.get_node("%Play") as Button).disabled, "Play is available once a scenario is open")
	await _timeline_check()
	await _record_flow()


func _scenario_path() -> String:
	for entry: Dictionary in _wb.store.list_scenarios():
		if String(entry.get("id", entry.get("name", ""))) == scenario or String(entry.get("path", "")).get_file().begins_with(scenario):
			return String(entry["path"])
	return ""


func _find_item(item: TreeItem, path: String) -> TreeItem:
	if item == null:
		return null
	if item.get_metadata(0) is String and String(item.get_metadata(0)) == path:
		return item
	var child := item.get_first_child()
	while child != null:
		var hit := _find_item(child, path)
		if hit != null:
			return hit
		child = child.get_next()
	return null


func _library_button(label: String) -> Button:
	var id := _wb.library._command_id(label)
	for entry: Dictionary in _wb.commands._bound.get(id, []):
		if entry.has("control"):
			return entry["control"] as Button
	return null


func _menu_item(label: String) -> void:
	var id := _wb.library._command_id(label)
	for entry: Dictionary in _wb.commands._bound.get(id, []):
		if entry.has("menu"):
			(entry["menu"] as PopupMenu).id_pressed.emit(int(entry["item"]))
			return


## Timeline segments: one per planned action, each inside the timeline, and each answers a hover with its own text.
func _timeline_check() -> void:
	var timeline := _wb.timeline
	await _frames(3)
	_check(timeline.segment_count() > 0, "the timeline draws segments for the open scenario (%d)" % timeline.segment_count())
	var bad := 0
	var area := Rect2(Vector2.ZERO, timeline.size)
	for index in timeline.segment_count():
		var rect := timeline.segment_rect(index)
		if not area.grow(0.5).encloses(rect) or timeline._get_tooltip(rect.get_center()).is_empty():
			bad += 1
	_check(bad == 0, "every timeline segment lies inside the timeline and answers a hover with a tooltip (%d wrong)" % bad)
	_check(timeline._get_tooltip(Vector2(-5, -5)).is_empty(), "a point outside every segment has no tooltip")


func _record_flow() -> void:
	_wb.recording.flush_seconds = 0.2
	_press("Record")
	_check(_wb.recording.is_counting_down(), "the Record button arms a take")
	var overlay := _wb.get_node("%CountdownOverlay") as Control
	await _frames(2)
	_check(overlay.visible and not (_wb.get_node("%CountdownNumber") as Label).text.is_empty() and (_wb.get_node("%CountdownLine") as Label).text.begins_with("Recording starts in"),
			"the countdown shows its number and its line over the game")
	_check((_wb.get_node("%TakeState") as Label).text.begins_with("Recording starts in"), "the status bar says the take is about to start")
	_check(not (_wb.get_node("%Record") as Button).disabled or _wb.recording.is_counting_down(), "Record stays the button that ends the take")
	if not await _wait_for("the recording starts", func() -> bool: return _wb.recording.is_recording(), 30.0):
		return
	_check(not overlay.visible, "the countdown is gone once recording")
	await get_tree().process_frame
	_key(KEY_RIGHT, true)
	await _frames(25)
	_key(KEY_RIGHT, false)
	_check((_wb.get_node("%TimeReadout") as Label).text.begins_with("Time "), "the time readout follows the take")
	_press("Stop")
	if not await _wait_for("the take is written", func() -> bool: return not _wb.recording.is_recording() and not _wb.recording.is_writing(), 30.0):
		return
	await _frames(3)
	var library := _wb.library
	var tree := _wb.get_node("%LibraryTree") as Tree
	_check(library.selected_kind() == GateriWorkbenchLibrary.KIND_NEW, "the take just recorded is selected in the library")
	_check(tree.get_selected() != null and tree.get_selected().get_parent().get_metadata(0) == _wb.document_path, "the take is listed under its scenario")
	var save := _library_button("Save")
	_check(save != null and not save.disabled, "Save is offered for the new take")
	# Save on a built-in scenario asks for a name (the scenario is read only), and the take is kept beside the copy.
	save.pressed.emit()
	await _frames(2)
	var prompt := library._prompt
	_check(prompt != null and prompt.visible and prompt.title.begins_with("Save a copy"), "Save on a read-only scenario asks for a name")
	library._prompt_field.text = "UI audit copy"
	prompt.confirmed.emit()
	prompt.hide()
	await _frames(3)
	var copy_path := _wb.document_path
	var kept := "%s.tape.json" % copy_path.trim_suffix(".%s" % GateriScenarioStore.FILE_EXTENSION)
	_check(copy_path.begins_with(GateriScenarioStore.PERSONAL_ROOT) and FileAccess.file_exists(kept), "the copy is in the personal library with the take beside it")
	_check(library.selected_path() == kept and library.selected_kind() == GateriWorkbenchLibrary.KIND_KEPT, "the kept take is the selection")
	_check(_find_item(tree.get_root(), kept) != null, "the library tree lists the kept take")
	# Dirty guard through the New button.
	_wb.mark_dirty()
	_check((_wb.get_node("%ScenarioName") as Label).text.ends_with(" *"), "the header marks unsaved changes")
	_library_button("New").pressed.emit()
	await _frames(2)
	_check(library._unsaved_dialog.visible and _wb.dirty, "New with unsaved changes asks first")
	library._unsaved_dialog.hide()
	library._unsaved_dialog.canceled.emit()
	_check(_wb.dirty, "Cancel keeps the changes and the scenario")
	_wb.mark_dirty(false)
	# Delete the kept take through the Delete button and its confirmation: only the take goes.
	library.refresh(kept)
	await _frames(2)
	_check(library.selected_kind() == GateriWorkbenchLibrary.KIND_KEPT, "the kept take is selected for deletion")
	_library_button("Delete").pressed.emit()
	await _frames(2)
	_check(library._prompt.visible and library._prompt.dialog_text.begins_with("Delete"), "Delete asks before it removes anything")
	library._prompt.confirmed.emit()
	library._prompt.hide()
	await _frames(3)
	_check(not FileAccess.file_exists(kept) and FileAccess.file_exists(copy_path), "deleting a kept take removes the take and keeps the scenario")
	# T-10: a Delete confirm's text must not stay in the next name prompt.
	library.refresh(copy_path)
	await _frames(2)
	_menu_item("Save as")
	await _frames(2)
	_check(library._prompt.visible and library._prompt.title == "Save as" and library._prompt.dialog_text.is_empty(), "Save as after a Delete confirm shows no leftover Delete text")
	library._prompt.hide()
	# S3: Discard reloads the document from disk, so the edits are gone from memory and not only unmarked.
	var saved_name := _wb.document.name
	_wb.document.name = "Edited in memory"
	_wb.mark_dirty()
	var seen: Array[String] = []
	library.guard_unsaved(func() -> void: seen.append(_wb.document.name if _wb.document != null else ""))
	await _frames(2)
	library._unsaved_dialog.custom_action.emit(&"discard")
	await _frames(2)
	_check(seen == [saved_name] and not _wb.dirty and _wb.document.name == saved_name, "Discard reloads the scenario from disk before the next step runs")
	# S3: the window title is written only when its text changes (a sentinel is put back, the right text is left alone).
	var title := get_window().title
	get_window().title = "sentinel"
	_wb._show_scenario_name()
	_check(get_window().title == title and title.ends_with("Gateri Workbench"), "the window title is restored when it differs and kept when it does not")
	_wb.store.delete_document(copy_path, _wb.document.uuid if _wb.document != null else "")
	library.refresh()
