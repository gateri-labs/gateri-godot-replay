extends SceneTree
## One of two library windows saving the same scenario file as fast as it can: `-- <path> <name> <saves>`. The hostile-input
## check starts two of these at once and then reads the file they fought over.


func _initialize() -> void:
	var arguments := OS.get_cmdline_user_args()
	var store := GateriScenarioStore.new()
	var refused := 0
	for index in int(arguments[2]):
		var document := GateriScenarioDocument.create("%s %d" % [arguments[1], index])
		document.actors.append({"id": "a", "role": "player", "actor_kind": "a", "team": "player", "behavior": "scripted",
				"transform": {"position": [0.0, 0.0, 0.0], "yaw_deg": 0.0}})
		var errors := store.save_document(document, arguments[0], false)["errors"] as PackedStringArray
		if not errors.is_empty():
			refused += 1
			if refused == 1:
				print("first refusal: ", errors[0])
	print("STORE_WRITER %s refused=%d" % [arguments[1], refused])
	quit(0)
