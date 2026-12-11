extends SceneTree
## A long live take stays small and closes fast: the workbench records a held walk with Basic's 60 s limit lifted (the seam Pro
## uses), then proves what a long take must hold, whatever its length:
##   - memory grows by bytes a tick, at most twice what the tape weighs on disk (the slope past the runner's telemetry samples),
##   - the work that closes the take costs milliseconds and not the take's length, at any frame pacing,
##   - the take replays exactly in this process and verifies in a fresh one,
##   - what the replay and the verify allocated is gone when they finish,
##   - the process's resident memory (not only Godot's own counter, which cannot see what the allocator keeps after a free) grows
##     less than `RSS_GROWTH_BUDGET_MB` from the end of the take through its stop, replay and verify, and a second take adds a
##     small step at most (Linux; no /proc elsewhere).
## Usage: `--script res://long_take_test.gd -- [ticks]`; 10800 ticks (3 minutes) by default, which is what the check runs. The
## ten minute take of the soak is `-- 36000`. Prints one `LONG_TAKE` line of numbers and one `LONG_TAKE n passed, m failed`.

const STOP_FRAME_BUDGET_MS := 5.0
## The most the process may grow from the end of a take through its stop, an exact replay and a fresh-process verify. A stop that
## expands the whole take (every event as a dictionary, a text of the file, a copy to hash) leaves its peak resident for good:
## it was 350 MB after a three minute take and 1.2 GB after ten.
const RSS_GROWTH_BUDGET_MB := 200.0
## What a second take in the same window may add on top of that: its own tape, nothing the first one left behind.
const RSS_SECOND_TAKE_BUDGET_MB := 50.0
## The runner keeps the telemetry samples of a pass's first `SAMPLE_LIMIT` ticks (7,200, about 20 MB) for an in-process reader and
## then stops, so that much of a take's first two minutes is a one-time cost with its own bound. The memory the take itself
## costs is measured past it.
const SLOPE_FROM_TICK := GateriScenarioTelemetryRecorder.SAMPLE_LIMIT + 600

var _passed := 0
var _failed := 0
## When the recording announced the finished take, in microseconds of the engine clock (0 until it does).
var _finished_at_us := 0


func _initialize() -> void:
	Input.use_accumulated_input = false
	_run.call_deferred()


func _key(code: int, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code as Key
	event.physical_keycode = code as Key
	event.pressed = pressed
	Input.parse_input_event(event)


func _until(done: Callable, limit: int) -> bool:
	var frames := 0
	while not done.call() and frames < limit:
		await physics_frame
		frames += 1
	return done.call()


func _mb() -> float:
	return OS.get_static_memory_usage() / 1048576.0


## The process's resident memory in MiB (Linux: /proc), -1 where there is none. Godot's own static counter cannot see memory the
## allocator keeps after a free, so it cannot see a stop that expands the whole take and drops it.
static func rss_mb() -> float:
	var status := FileAccess.open("/proc/self/status", FileAccess.READ)
	if status == null:
		return -1.0
	while not status.eof_reached():
		var line := status.get_line()
		if line.begins_with("VmRSS:"):
			return float(line.get_slice(":", 1).strip_edges().get_slice(" ", 0)) / 1024.0
	return -1.0


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var ticks := int(args[0]) if args.size() > 0 else 10800
	var scene := (load("res://addons/gateri_replay/workbench/GateriWorkbench.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	var wb := scene as GateriWorkbench
	for _i in 3:
		await physics_frame
	_check(wb.open_scenario("bare_walk"), "the workbench opens the bare walk")
	for _i in 3:
		await physics_frame
	# Basic's own take stops at 60 s; a long take lifts it (Pro does this on joining), and checkpoints go to the disk quickly.
	wb.recording.take_limit_ticks = 0
	wb.recording.flush_seconds = 5.0
	(wb.get_node("%Record") as Button).pressed.emit()
	_check(await _until(func() -> bool: return wb.recording.is_recording(), 600), "the take starts")
	_key(KEY_RIGHT, true)
	var marks: Array[Vector2] = []
	var step := maxi(1, ticks / 20)
	var wall_start := Time.get_ticks_usec()
	while wb.recording.is_recording() and wb.runner.current_tick() < ticks:
		await physics_frame
		var tick := wb.runner.current_tick()
		if tick % step == 0 and (marks.is_empty() or int(marks[-1].x) != tick):
			marks.append(Vector2(tick, _mb()))
	_key(KEY_RIGHT, false)
	var take_wall_s := (Time.get_ticks_usec() - wall_start) / 1e6
	_check(wb.recording.is_recording() and wb.runner.current_tick() >= ticks, "the take ran %d ticks with no limit (stopped at %d)" % [ticks, wb.runner.current_tick()])
	var held_mb := _mb()
	var rss_held := rss_mb()
	# The close is timed from the stop key to the take being announced, which is the work of the closing frame. Timing to the next
	# physics frame instead would add the idle wait of a paced run (up to one 16.7 ms tick), which is not cost and grows with nothing.
	wb.recording.take_finished.connect(func(_closed: GateriScenarioTape) -> void: _finished_at_us = Time.get_ticks_usec(), CONNECT_ONE_SHOT)
	var stop_start := Time.get_ticks_usec()
	_key(KEY_ESCAPE, true)
	_key(KEY_ESCAPE, false)
	if _finished_at_us == 0:
		await physics_frame
	var stop_ms := (_finished_at_us - stop_start) / 1000.0 if _finished_at_us > 0 else 1e6
	await physics_frame
	_check(await _until(func() -> bool: return not wb.recording.is_recording(), 600), "the take closes")
	wb.recording.wait_for_write()
	var tape := wb.source_tape
	_check(tape != null and tape.input_count() >= ticks, "the tape holds every tick of the take (%d of %d)" % [tape.input_count() if tape != null else -1, ticks])
	var saved := wb.recording.last_saved_path()
	var disk_bytes := FileAccess.get_file_as_bytes(saved).size() if not saved.is_empty() else 0
	_check(disk_bytes > 0, "the take is on disk")
	var disk_per_tick := float(disk_bytes) / float(maxi(1, ticks))
	# Memory: the slope of the take past the telemetry samples, against what a tick weighs on disk.
	var from_mark := marks[0]
	for mark in marks:
		if mark.x >= float(SLOPE_FROM_TICK):
			from_mark = mark
			break
	var to_mark := marks[-1]
	var slope_per_tick := (to_mark.y - from_mark.y) * 1048576.0 / maxf(1.0, to_mark.x - from_mark.x)
	_check(from_mark.x >= float(SLOPE_FROM_TICK) and to_mark.x - from_mark.x >= 1800.0, "the take is long enough to measure a slope past the telemetry samples (ticks %d to %d)" % [from_mark.x, to_mark.x])
	_check(slope_per_tick <= 2.0 * disk_per_tick, "memory grows %.0f bytes a tick over the take, at most twice the %.0f the tape weighs on disk" % [slope_per_tick, disk_per_tick])
	_check(stop_ms <= STOP_FRAME_BUDGET_MS, "the work that closes a take of %d ticks costs %.2f ms (budget %.0f ms)" % [ticks, stop_ms, STOP_FRAME_BUDGET_MS])
	# Replay in this process, exactly.
	var settled_mb := _mb()
	var rss_settled := rss_mb()
	wb.set_tape(tape, false)
	wb.transport.replay_exact()
	await physics_frame
	await _until(func() -> bool: return wb.runner.state in [GateriScenarioRunner.State.FINISHED, GateriScenarioRunner.State.FAILED], 60 * 900)
	var replay_line := wb.log_lines()[-1] as String
	_check(replay_line.begins_with("Replay matches the tape 100%"), "the take replays exactly: %s" % replay_line)
	for _i in 3:
		await physics_frame
	var after_replay_mb := _mb()
	var rss_replay := rss_mb()
	# Verify in a fresh engine process.
	wb.set_tape(tape, true)
	wb.verify.verify_tape_in_hand()
	var report: Dictionary = await wb.verify.finished
	_check(bool(report.get("verified", false)), "a fresh process replays the take exactly")
	for _i in 3:
		await physics_frame
	var after_verify_mb := _mb()
	var rss_verify := rss_mb()
	_check(after_replay_mb <= settled_mb + 4.0, "the replay leaves nothing behind: %.1f MB after it, %.1f before" % [after_replay_mb, settled_mb])
	_check(after_verify_mb <= settled_mb + 4.0, "the verify leaves nothing behind: %.1f MB after it, %.1f before" % [after_verify_mb, settled_mb])
	# A second take in this window.
	(wb.get_node("%Record") as Button).pressed.emit()
	_check(await _until(func() -> bool: return wb.recording.is_recording(), 600), "a second take starts")
	_key(KEY_LEFT, true)
	var second_ticks := maxi(600, ticks / 3)
	while wb.recording.is_recording() and wb.runner.current_tick() < second_ticks:
		await physics_frame
	_key(KEY_LEFT, false)
	_key(KEY_ESCAPE, true)
	_key(KEY_ESCAPE, false)
	_check(await _until(func() -> bool: return not wb.recording.is_recording(), 600), "the second take closes")
	wb.recording.wait_for_write()
	for _i in 3:
		await physics_frame
	var rss_second := rss_mb()
	if rss_held >= 0.0:
		_check(rss_verify - rss_held <= RSS_GROWTH_BUDGET_MB, "resident memory grows %.0f MB from the end of the take through stop, replay and verify (budget %.0f)" % [rss_verify - rss_held, RSS_GROWTH_BUDGET_MB])
		_check(rss_second - rss_verify <= RSS_SECOND_TAKE_BUDGET_MB, "a second take adds %.0f MB (budget %.0f)" % [rss_second - rss_verify, RSS_SECOND_TAKE_BUDGET_MB])
	print("LONG_TAKE_RSS held=%.1f stopped=%.1f replayed=%.1f verified=%.1f second_take=%.1f" % [rss_held, rss_settled, rss_replay, rss_verify, rss_second])
	print("LONG_TAKE ticks=%d take_wall_s=%.1f held_mb=%.1f slope_B_per_tick=%.0f disk_B_per_tick=%.0f stop_frame_ms=%.2f settled_mb=%.1f after_replay_mb=%.1f after_verify_mb=%.1f" % [
			ticks, take_wall_s, held_mb, slope_per_tick, disk_per_tick, stop_ms, settled_mb, after_replay_mb, after_verify_mb])
	await wb.shutdown()
	scene.queue_free()
	for _i in 3:
		await physics_frame
	Input.use_accumulated_input = true
	print("LONG_TAKE %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 and _passed > 0 else 1)


func _check(condition: bool, message: String) -> bool:
	if condition:
		_passed += 1
		print("ok   %s" % message)
	else:
		_failed += 1
		printerr("FAIL %s" % message)
	return condition
