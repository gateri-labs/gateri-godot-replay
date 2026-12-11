@tool
extends EditorPlugin
## Test only (tools/check.sh, the exit check). Waits for the editor to settle, switches each toolkit plugin named in the
## `GATERI_EXIT_PROBE_PLUGINS` environment variable (comma separated plugin folder names) off, which runs its `_exit_tree`, and
## then looks for Engine metadata whose key starts with `gateri_`. A script object left in Engine metadata outlives the script
## language at exit and aborts the process on Godot 4.7.2, so a toolkit key left behind is a failure, not a leak to tolerate.
## Prints `EXIT_PROBE ok` or `EXIT_PROBE FAIL <keys>` and quits with the matching code.

const _SETTLE_FRAMES := 60


func _enter_tree() -> void:
	# Without the variable this is only an import pass and the probe stays out of the way.
	if not OS.get_environment("GATERI_EXIT_PROBE_PLUGINS").is_empty():
		_run.call_deferred()


func _run() -> void:
	for _i in _SETTLE_FRAMES:
		await get_tree().process_frame
	var names := OS.get_environment("GATERI_EXIT_PROBE_PLUGINS").split(",", false)
	var held := PackedStringArray()
	for name: String in names:
		if not EditorInterface.is_plugin_enabled(name):
			held.append("plugin %s was not enabled before the probe" % name)
	var before := _toolkit_meta()
	if before.is_empty():
		held.append("no toolkit Engine metadata was set before the plugins left, so the probe proves nothing")
	for name: String in names:
		EditorInterface.set_plugin_enabled(name, false)
	for _i in 5:
		await get_tree().process_frame
	var left := _toolkit_meta()
	if not left.is_empty():
		held.append("left after the plugins' _exit_tree: %s" % ", ".join(left))
	if held.is_empty():
		print("EXIT_PROBE ok before=%s" % ", ".join(before))
		get_tree().quit(0)
	else:
		printerr("EXIT_PROBE FAIL %s" % "; ".join(held))
		get_tree().quit(1)


func _toolkit_meta() -> PackedStringArray:
	var keys := PackedStringArray()
	for key: StringName in Engine.get_meta_list():
		if String(key).begins_with("gateri_"):
			keys.append(String(key))
	keys.sort()
	return keys
