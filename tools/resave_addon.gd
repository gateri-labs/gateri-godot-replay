## Loads every shipped .tres and .tscn of the addon and saves it back in place, as the editor would. `tools/check.sh` runs it on a
## copy and fails when the copy differs; run it in a project that holds the addon to make the shipped files canonical.
extends SceneTree
func _init() -> void:
	var failed := 0
	var stack: Array[String] = ["res://addons/gateri_replay"]
	while not stack.is_empty():
		var dir: String = stack.pop_back()
		for sub in DirAccess.get_directories_at(dir):
			stack.append(dir.path_join(sub))
		for file in DirAccess.get_files_at(dir):
			if file.get_extension() in ["tres", "tscn"]:
				var res: Resource = load(dir.path_join(file))
				if res == null or ResourceSaver.save(res, dir.path_join(file)) != OK:
					printerr("RESAVE failed ", dir.path_join(file)); failed += 1
	quit(failed)
