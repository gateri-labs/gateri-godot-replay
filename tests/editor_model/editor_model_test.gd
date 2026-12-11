extends SceneTree
## The Scenarios dock's model contract. It runs in a copy of the bare project that holds the addon, with this folder copied to
## `res://editor_model/`: the model starts real child engines (the toolkit's own `run` and `replay` routes), and the fixtures
## stand in for the command line where a case needs an exit code or a stream the real routes do not give. Prints
## `GATERI_EDITOR_MODEL <n> passed, <m> failed`.

const Model := preload("res://addons/gateri_replay/editor/model/GateriReplayDockModel.gd")
const Reader := preload("res://addons/gateri_replay/editor/model/GateriReplayVerdictReader.gd")
const Slots := preload("res://addons/gateri_replay/editor/GateriReplayDockSlots.gd")
const Targets := preload("res://addons/gateri_replay/editor/model/GateriReplayUiTargets.gd")
const Record := preload("res://addons/gateri_replay/editor/GateriReplayRecord.gd")

const WALK := "res://scenarios/builtin/bare_walk.scenario.json"
const FIXTURES := "res://editor_model/fixtures/"
const WALL_BOUND_MSEC := 120000

var _passed := 0
var _failed := 0
var _project := ""
var _runs := ""
var _stamp := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_project = ProjectSettings.globalize_path("res://")
	_runs = _project.path_join("editor_runs")

	# 1. Discovery lists a broken scenario as an ERROR row, never hides it.
	var broken := FileAccess.open("res://scenarios/bad.scenario.json", FileAccess.WRITE)
	broken.store_string('{"not": "a scenario"}')
	broken.close()
	var model := _model()
	model.discover()
	var walk := _row_at(model, WALK)
	var bad := _row_at(model, "res://scenarios/bad.scenario.json")
	_check(not walk.is_empty() and int(walk["state"]) == Reader.State.IDLE, "1 discovery: bare_walk is an IDLE row")
	_check(not bad.is_empty() and int(bad["state"]) == Reader.State.ERROR and not String(bad["reason"]).is_empty(),
			"1 discovery: a scenario that does not parse is an ERROR row carrying the store's message")
	DirAccess.remove_absolute("res://scenarios/bad.scenario.json")

	# 2. A scenario runs as two children, record then replay, and passes.
	model = _model()
	model.discover()
	var lines_seen := [0]
	model.output_line.connect(func(_job: int, _line: String, _err: bool) -> void: lines_seen[0] += 1)
	await _session(model, model.run_scenarios(PackedStringArray([WALK])))
	walk = _row_at(model, WALK)
	var steps := model.children_of(int(walk["id"]))
	var recorded_dir := String(walk["output_dir"])
	_check(int(walk["state"]) == Reader.State.PASSED and steps.size() == 2 and int(model.row_of(steps[0])["state"]) == Reader.State.PASSED
			and int(model.row_of(steps[1])["state"]) == Reader.State.PASSED, "2 run: the job and both steps PASSED")
	_check(FileAccess.file_exists(recorded_dir.path_join("result.json")) and FileAccess.file_exists(recorded_dir.path_join("tape.json"))
			and FileAccess.file_exists(recorded_dir.path_join("record.log")) and FileAccess.file_exists(recorded_dir.path_join("replay.log")),
			"2 run: result.json, the tape and both step logs exist")
	_check(int(walk["elapsed_ms"]) > 0 and lines_seen[0] > 0, "2 run: elapsed time and streamed output lines were recorded")
	var tape := recorded_dir.path_join("tape.json")

	# 3. Parity with the command line: `verify --scenario=bare_walk` in the same project agrees with the row.
	var cli_output: Array = []
	var cli_code := OS.execute(OS.get_executable_path(), GateriScenarioVerify.child_arguments(Model.DEFAULT_ENTRY, 60, ["verify", "--scenario=bare_walk"], _project), cli_output, true)
	_check(cli_code == 0 and int(walk["state"]) == Reader.State.PASSED, "3 parity: the command line verify exits 0 where the dock row is PASSED")

	# 4. Verifying the recorded tape passes.
	model = _model()
	await _session(model, model.verify_tapes(PackedStringArray([tape])))
	_check(int(_row_at(model, tape)["state"]) == Reader.State.PASSED, "4 verify: the recorded tape PASSED")

	# 5. A host that moves 0.1 percent faster diverges, at the tick and field the command line names.
	var adapter_path := "res://host/BareAdapter.gd"
	var adapter_source := FileAccess.get_file_as_string(adapter_path)
	_write(adapter_path, adapter_source.replace("const SPEED := 2.0\n", "const SPEED := 2.002\n"))
	cli_output = []
	OS.execute(OS.get_executable_path(), GateriScenarioVerify.child_arguments(Model.DEFAULT_ENTRY, 60, ["verify", tape], _project), cli_output, true)
	var cli_tick := _first_group(String("".join(cli_output)), "diverged at tick (\\d+) \\(walker\\.x")
	model = _model()
	await _session(model, model.verify_tapes(PackedStringArray([tape])))
	var diverged := _row_at(model, tape)
	var divergence_rows := model.children_of(model.children_of(int(diverged["id"]))[0])
	_write(adapter_path, adapter_source)
	_check(int(diverged["state"]) == Reader.State.DIVERGED and divergence_rows.size() == 1, "5 mutant: the row is DIVERGED with one divergence row")
	var detail := model.row_of(divergence_rows[0]) if not divergence_rows.is_empty() else {}
	_check(not detail.is_empty() and String(detail["divergence"]["field"]) == "walker.x" and not cli_tick.is_empty() and str(int(detail["divergence"]["tick"])) == cli_tick,
			"5 mutant: the divergence names walker.x at the tick the command line prints (%s)" % cli_tick)

	# 6. A tape whose envelope is 5 is refused with no child started.
	var parsed: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(tape))
	parsed["envelope_version"] = 5
	var envelope_tape := _runs.path_join("envelope-5.json")
	DirAccess.make_dir_recursive_absolute(_runs)
	_write(envelope_tape, JSON.stringify(parsed))
	model = _model()
	await _session(model, model.verify_tapes(PackedStringArray([envelope_tape])))
	var refused := _row_at(model, envelope_tape)
	var refused_step := model.row_of(model.children_of(int(refused["id"]))[0])
	_check(int(refused["state"]) == Reader.State.REFUSED and String(refused_step["command"]).is_empty() and String(refused_step["log_path"]).is_empty(),
			"6 envelope 4: REFUSED and no child was started")

	# 7. K-2: a result.json that is a directory is not a pass.
	model = _model("s7")
	DirAccess.make_dir_recursive_absolute(_runs.path_join("s7/0-bare_walk/result.json"))
	await _session(model, model.run_scenarios(PackedStringArray([WALK])))
	_check(int(_row_at(model, WALK)["state"]) in [Reader.State.FAILED, Reader.State.ERROR], "7 K-2: an unwritable result.json is FAILED or ERROR, never PASSED")

	# 8 to 10. A command line that says nothing, exits oddly or names a domain or a leak.
	await _fixture_case("quit_silent", Reader.State.ERROR, "exit 0 without a passing verdict", "8 silent exit 0")
	await _fixture_case("quit_seven", Reader.State.ERROR, "exit 7", "9 exit 7")
	await _fixture_case("quit_three", Reader.State.FOREIGN_DOMAIN, "FOREIGN_DOMAIN", "10 exit 3")
	await _fixture_case("quit_four", Reader.State.STATE_LEAK, "leak", "10 exit 4")

	# 11. Streaming, then cancel: the lines arrive while the child runs, the row is CANCELLED, the process is gone.
	model = _model("", {"entry_script": FIXTURES + "chatter.gd"})
	var streamed := [0]
	model.output_line.connect(func(_job: int, _line: String, _err: bool) -> void: streamed[0] += 1)
	model.run_scenarios(PackedStringArray([WALK]))
	var deadline := Time.get_ticks_msec() + 30000
	while streamed[0] < 5 and Time.get_ticks_msec() < deadline:
		await process_frame
		model.poll(Time.get_ticks_msec())
	var before_cancel: int = streamed[0]
	model.cancel()
	await _pump(model)
	var gone := await _gone(model.last_pid)
	_check(before_cancel >= 5 and int(_row_at(model, WALK)["state"]) == Reader.State.CANCELLED and gone,
			"11 cancel: %d lines streamed before it, the row is CANCELLED and the process is gone" % before_cancel)

	# 12. The same child under a one second timeout.
	model = _model("", {"entry_script": FIXTURES + "chatter.gd", "timeout_ms": 1000})
	await _session(model, model.run_scenarios(PackedStringArray([WALK])))
	gone = await _gone(model.last_pid)
	_check(int(_row_at(model, WALK)["state"]) == Reader.State.ERROR and String(_row_at(model, WALK)["reason"]).contains("timed out") and gone,
			"12 timeout: ERROR 'timed out' and the process is gone")

	# 13. rerun_failed runs only the rows that did not pass.
	model = _model()
	await _session(model, model.verify_tapes(PackedStringArray([tape, envelope_tape])))
	var rerun_id := model.rerun_failed()
	var queued := model.children_of(int(_row_at(model, envelope_tape)["id"]))
	await _pump(model)
	_check(rerun_id >= 0 and int(_row_at(model, envelope_tape)["state"]) == Reader.State.REFUSED and model.summary()["steps_total"] == 1 and queued.size() == 1,
			"13 rerun_failed: only the refused tape ran again (steps in the session: %d)" % int(model.summary()["steps_total"]))

	# 14. A saved session loads as it was.
	var saved_path := _runs.path_join("last_session.json")
	_check(model.save_session(saved_path) == OK, "14 session: saved")
	var reloaded := Model.new()
	reloaded.configure({"runs_root": _runs})
	var same := reloaded.load_session(saved_path) == OK and reloaded.order == model.order
	for id: int in model.order:
		var left := model.row_of(id)
		var right := reloaded.row_of(id)
		same = same and not right.is_empty() and left["state"] == right["state"] and left["label"] == right["label"] and left["path"] == right["path"] and left["reason"] == right["reason"]
	_check(same, "14 session: a new model loads the same rows and states")
	_check(reloaded.rerun_last() >= 0, "14 session: the loaded session can be run again")
	await _pump(reloaded)

	# 15. The verdict table, one assertion a row.
	_reader_table(recorded_dir)

	# The dock's slots sort by id text.
	var slots := Slots.new()
	slots.register(&"toolbar", &"b", {"text": "b"})
	slots.register(&"toolbar", &"a", {"text": "a"})
	var ids := []
	for entry: Dictionary in slots.entries(&"toolbar"):
		ids.append(String(entry["id"]))
	_check(ids == ["a", "b"], "slots: entries are sorted by id text")

	# The Record button's scene comes from the `workbench` slot: the highest priority wins, so a companion's window replaces Basic's.
	var windows := Slots.new()
	_check(windows.workbench_scene().is_empty(), "workbench slot: empty registry names no scene")
	windows.register(&"workbench", Record.WORKBENCH_ID, Record.workbench_entry())
	_check(windows.workbench_scene() == Record.WORKBENCH_SCENE, "workbench slot: Basic's own scene when alone")
	windows.register(&"workbench", &"pro_workbench", {"scene": "res://pro.tscn", "priority": 100})
	_check(windows.workbench_scene() == "res://pro.tscn", "workbench slot: a companion's higher priority wins")
	windows.unregister(&"workbench", Record.WORKBENCH_ID)
	_check(windows.workbench_scene() == "res://pro.tscn" and not windows.is_empty(),
			"workbench slot: Basic leaving keeps the companion's entry and the registry")

	# Inside the editor a static of a non-tool script is empty; the store's roots must be readable there.
	_check((load("res://addons/gateri_replay/core/GateriScenarioStore.gd") as GDScript).is_tool(), "store: a tool script, so its roots read in the editor")

	# The copied command line quotes for the shell it will be pasted into.
	_check(Model._quote_word("a b", "Linux") == "'a b'" and Model._quote_word("it's", "Linux") == "'it'\\''s'", "quote: POSIX single quotes")
	_check(Model._quote_word("C:/My Game/x.exe", "Windows") == '"C:/My Game/x.exe"', "quote: Windows double quotes")
	_check(Model._quote_word("plain", "Windows") == "plain", "quote: a plain word stays bare")

	_ui_targets()
	_record_entry()

	print("GATERI_EDITOR_MODEL %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


## the UI target ids on a scene's controls, on plain nodes: a name's validity, who carries it, duplicates, the status text.
func _ui_targets() -> void:
	var root := Control.new()
	root.name = "Root"
	var play := Button.new()
	play.name = "Play"
	var again := Button.new()
	again.name = "Again"
	var deep := Panel.new()
	deep.name = "Deep"
	var nested := Button.new()
	nested.name = "Nested"
	root.add_child(play)
	root.add_child(again)
	root.add_child(deep)
	deep.add_child(nested)
	play.set_meta(Targets.META, "play_button")
	again.set_meta(Targets.META, "play_button")
	nested.set_meta(Targets.META, "slot-1")
	var ids := Targets.ids_in(root)
	_check(ids.keys().size() == 2 and ids["slot-1"] == PackedStringArray(["Deep/Nested"]), "ui targets: ids_in finds nested controls by path")
	_check(ids["play_button"] == PackedStringArray(["Again", "Play"]), "ui targets: paths of one id are sorted by text")
	var dupes := Targets.duplicates(root)
	_check(dupes.keys() == ["play_button"], "ui targets: only the id two controls carry is a duplicate")
	var shared := Targets.status(root, play, "play_button")
	_check(shared["level"] == "warn" and String(shared["text"]).contains("Again") and not String(shared["text"]).contains("Play,"),
			"ui targets: a duplicate warns and names the other control, not itself")
	_check(Targets.status(root, nested, "slot-1")["level"] == "ok", "ui targets: a unique id is ok")
	_check(Targets.status(root, play, "has space")["level"] == "error" and Targets.status(root, play, "a/b")["level"] == "error",
			"ui targets: a name that is not an identifier is an error")
	_check(Targets.status(root, play, "x".repeat(65))["level"] == "error" and Targets.status(root, play, "x".repeat(64))["level"] == "ok",
			"ui targets: 64 characters is the limit")
	_check(Targets.problem_with("").is_empty() and Targets.status(root, play, "")["level"] == "ok", "ui targets: an empty id means no target")
	_check(Targets.status(root, root, "slot-1")["level"] == "warn", "ui targets: the scene root is checked against the others too")
	root.free()


## Record is a Basic toolbar slot entry the dock calls with its model.
func _record_entry() -> void:
	var entry := Record.entry()
	_check(entry["text"] == "Record" and (entry["command"] as Callable).is_valid(), "record: the toolbar entry has a label and a callable command")
	_check(FileAccess.file_exists(Record.WORKBENCH_SCENE), "record: the workbench scene it plays exists in the addon")
	var tip := String(entry["tooltip"])
	_check(tip.contains("Record with F4, stop with Escape"), "record: the tooltip names the default keys: %s" % tip)
	ProjectSettings.set_setting("gateri_replay/workbench/key_record", KEY_F3)
	ProjectSettings.set_setting("gateri_replay/workbench/key_stop", KEY_F6)
	_check(Record.tooltip().contains("Record with F3, stop with F6"), "record: the tooltip follows the project's two key settings: %s" % Record.tooltip())
	ProjectSettings.set_setting("gateri_replay/workbench/key_record", null)
	ProjectSettings.set_setting("gateri_replay/workbench/key_stop", null)
	var slots := Slots.new()
	slots.register(&"toolbar", Record.SLOT_ID, entry)
	slots.register(&"toolbar", &"pro_thing", {"text": "Pro"})
	var ids := []
	for found: Dictionary in slots.entries(&"toolbar"):
		ids.append(String(found["id"]))
	_check(ids == ["basic_record", "pro_thing"], "record: the entry sits in the toolbar slot beside a companion's")
	slots.unregister(&"toolbar", Record.SLOT_ID)
	_check(slots.entries(&"toolbar").size() == 1, "record: unregister removes only its own entry")


func _reader_table(good_dir: String) -> void:
	var run_ok := PackedStringArray(["SCENARIO_RUN completed ticks=10 exact=false output=/x"])
	var replay_ok := PackedStringArray(["SCENARIO_COLD_REPLAY completed ticks=10 checkpoints=3 exact=true tape=/t.json"])
	var diverge := PackedStringArray(["SCENARIO_COLD_REPLAY diverged at tick 812 (walker.x: expected 1.000, got 1.002).", "SCENARIO_COLD_REPLAY failed ticks=10 checkpoints=3 exact=false tape=/t.json"])
	var nothing := PackedStringArray()
	_check(int(Reader.read("run", 0, run_ok, good_dir)["state"]) == Reader.State.PASSED, "15 table: run, exit 0, a completed line and a result.json is PASSED")
	_check(int(Reader.read("run", 0, run_ok, _runs.path_join("nowhere"))["state"]) == Reader.State.ERROR, "15 table: run, exit 0, no result.json is ERROR")
	_check(int(Reader.read("run", 0, nothing, good_dir)["state"]) == Reader.State.ERROR, "15 table: run, exit 0, no verdict line is ERROR")
	_check(int(Reader.read("run", 0, PackedStringArray(["SCENARIO_RUN failed ticks=1 exact=false output=/x"]), good_dir)["state"]) == Reader.State.ERROR,
			"15 table: run, exit 0, a failed line is ERROR")
	_check(int(Reader.read("replay", 0, replay_ok, "")["state"]) == Reader.State.PASSED, "15 table: replay, exit 0, exact=true is PASSED")
	_check(int(Reader.read("replay", 0, PackedStringArray(["SCENARIO_COLD_REPLAY completed ticks=10 checkpoints=3 exact=false tape=/t.json"]), "")["state"]) == Reader.State.ERROR,
			"15 table: replay, exit 0, exact=false is ERROR")
	_check(int(Reader.read("replay", 0, diverge, "")["state"]) == Reader.State.ERROR, "15 table: replay, exit 0 beside a divergence line is ERROR")
	var found := Reader.read("replay", 1, diverge, "")
	_check(int(found["state"]) == Reader.State.DIVERGED and int(found["divergence"]["tick"]) == 812 and found["divergence"]["field"] == "walker.x"
			and found["divergence"]["expected"] == "1.000" and found["divergence"]["actual"] == "1.002", "15 table: exit 1 with a divergence line is DIVERGED, with tick, field, expected and actual")
	var failed := Reader.read("run", 1, PackedStringArray(["a", "boom"]), "")
	_check(int(failed["state"]) == Reader.State.FAILED and failed["reason"] == "boom", "15 table: exit 1 with no divergence line is FAILED, reason the last line")
	var refused := Reader.read("replay", 2, PackedStringArray(["SCENARIO_VERIFY refused: bad tape."]), "")
	_check(int(refused["state"]) == Reader.State.REFUSED and refused["reason"] == "bad tape.", "15 table: exit 2 with a refused line is REFUSED with its text")
	_check(Reader.read("replay", 2, nothing, "")["reason"] == "refused (no reason printed)", "15 table: exit 2 with no line says so")
	var domain := Reader.read("replay", 3, PackedStringArray(["x", "tape is FOREIGN_DOMAIN: other"]), "")
	_check(int(domain["state"]) == Reader.State.FOREIGN_DOMAIN and String(domain["reason"]).contains("FOREIGN_DOMAIN"), "15 table: exit 3 is FOREIGN_DOMAIN with the naming line")
	_check(int(Reader.read("replay", 4, nothing, "")["state"]) == Reader.State.STATE_LEAK, "15 table: exit 4 is STATE_LEAK")
	_check(int(Reader.read("replay", 0, replay_ok, "", true)["state"]) == Reader.State.CANCELLED, "15 table: a cancelled child is CANCELLED whatever it printed")
	var other := Reader.read("replay", 9, nothing, "")
	_check(int(other["state"]) == Reader.State.ERROR and other["reason"] == "exit 9", "15 table: any other code is ERROR 'exit n'")
	_check(int(Reader.read("replay", -1, nothing, "")["state"]) == Reader.State.ERROR, "15 table: -1 is ERROR")


func _fixture_case(fixture: String, expected_state: int, reason_part: String, label: String) -> void:
	var model := _model("", {"entry_script": FIXTURES + fixture + ".gd"})
	await _session(model, model.run_scenarios(PackedStringArray([WALK])))
	var row := _row_at(model, WALK)
	_check(int(row["state"]) == expected_state and String(row["reason"]).contains(reason_part), "%s: %s with a reason naming '%s' (got %s: %s)" % [
			label, Reader.state_name(expected_state), reason_part, Reader.state_name(int(row["state"])), row["reason"]])


func _model(stamp := "", extra := {}) -> Model:
	_stamp += 1
	var config := {"project_path": _project, "runs_root": _runs, "stamp": stamp if not stamp.is_empty() else "t%d" % _stamp, "timeout_ms": 120000}
	config.merge(extra, true)
	var model := Model.new()
	model.configure(config)
	return model


func _session(model: Model, session_id: int) -> void:
	_check(session_id >= 0, "a session started")
	await _pump(model)


func _pump(model: Model) -> void:
	var deadline := Time.get_ticks_msec() + WALL_BOUND_MSEC
	while model.is_busy() and Time.get_ticks_msec() < deadline:
		await process_frame
		model.poll(Time.get_ticks_msec())
	_check(not model.is_busy(), "the session ended inside the wall bound")


## True when no process has this id within two seconds. The model reaped the child (`OS.is_process_running` on a reaped id is
## an engine error), so the question goes to the operating system.
func _gone(pid: int) -> bool:
	if pid <= 0:
		return false
	var deadline := Time.get_ticks_msec() + 2000
	while Time.get_ticks_msec() < deadline:
		if _absent(pid):
			return true
		await process_frame
	return false


func _absent(pid: int) -> bool:
	if OS.get_name() == "Windows":
		var listing: Array = []
		OS.execute("tasklist", ["/FI", "PID eq %d" % pid, "/NH"], listing, true)
		return not "".join(listing).contains(str(pid))
	return OS.execute("kill", ["-0", str(pid)]) != 0


func _row_at(model: Model, path: String) -> Dictionary:
	for id: int in model.order:
		var row: Dictionary = model.rows[id]
		if int(row["parent"]) < 0 and row["path"] == path:
			return row
	return {}


static func _first_group(text: String, pattern: String) -> String:
	var regex := RegEx.new()
	regex.compile(pattern)
	var found := regex.search(text)
	return found.get_string(1) if found != null else ""


static func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _check(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL %s" % label)
