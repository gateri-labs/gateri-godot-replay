extends SceneTree
## Runs the workbench UI automation: opens the real workbench scene on the project's host and adds the driver beside it.
##   godot --path <project> --script res://ui_audit/ui_runner.gd -- --scenario=<id> [--stills=<dir>] [--panels]
## `--stills=<dir>` needs a rendering display (Xvfb); without it the run is the headless contract. Ends with
## `UI_AUDIT <passed> passed, <failed> failed` and exit 0 only when none failed (tools/ui_audit.sh).

const WORKBENCH_SCENE := "res://addons/gateri_replay/workbench/GateriWorkbench.tscn"


func _initialize() -> void:
	var bench := (load(WORKBENCH_SCENE) as PackedScene).instantiate() as GateriWorkbench
	var driver := (load("res://ui_audit/UiAudit.gd") as GDScript).new() as Node
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--scenario="):
			driver.set("scenario", argument.trim_prefix("--scenario="))
		elif argument.begins_with("--stills="):
			driver.set("stills_dir", argument.trim_prefix("--stills="))
		elif argument.begins_with("--plant="):
			driver.set("plant", argument.trim_prefix("--plant="))
		elif argument == "--panels":
			driver.set("with_panels", true)
	bench.initial_scenario = ""
	bench.remember_state = false
	root.add_child(bench)
	bench.add_child(driver)
