extends RefCounted
## Stand-in for the game's checkpoint-schema binding in the bare project: a game binds whatever packet versions its adapters
## write, and the runner only compares the text it is given.


static func live() -> String:
	return "bare:2"


static func stale_player() -> String:
	return "bare:1"


static func stale_enemy() -> String:
	return "bare:1;enemy:1"
