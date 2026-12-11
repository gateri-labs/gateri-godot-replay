extends SceneTree
## The journal an earlier session left is never erased by the next take: it is kept under a dated name, the same way twice in one
## second, and its content is untouched. Plain files under user://, no scene.

var _passed := 0
var _failed := 0


func _initialize() -> void:
	var folder := "user://recovery_journal_test"
	DirAccess.make_dir_recursive_absolute(folder)
	var journal := folder.path_join(GateriWorkbenchRecording.RECOVERY_FILE)
	var kept_paths: Array[String] = []
	for round in 2:
		var file := FileAccess.open(journal, FileAccess.WRITE)
		file.store_line('{"recovery_journal": 1, "round": %d}' % round)
		file.close()
		var kept := GateriWorkbenchRecording.keep_earlier_journal(journal)
		kept_paths.append(kept)
		_check(not FileAccess.file_exists(journal), "round %d: the journal's own name is free for the next take" % round)
		_check(kept != journal and FileAccess.file_exists(kept) and kept.get_file().begins_with("recording_recovery.2"), "round %d: the earlier journal is kept at %s" % [round, kept])
		_check(FileAccess.get_file_as_string(kept).contains('"round": %d' % round), "round %d: its content is whole" % round)
	_check(kept_paths[0] != kept_paths[1], "two journals from the same second keep separate names (%s, %s)" % [kept_paths[0].get_file(), kept_paths[1].get_file()])
	for path: String in kept_paths:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(folder))
	print("RECOVERY_JOURNAL %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _check(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		print("FAIL ", label)
