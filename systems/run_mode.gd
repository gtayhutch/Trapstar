class_name RunMode
extends RefCounted
## Tells a normal game run apart from a headless test run, so tests never touch
## the player's real saves or settings. A run counts as a test when Godot was
## started with a script from res://tests/ (godot --headless -s res://tests/x.gd)
## or with the "--test-data" user argument (godot ... -- --test-data).

static var _is_test := -1


static func is_test() -> bool:
	if _is_test == -1:
		_is_test = 0
		for arg in OS.get_cmdline_args():
			# Windows shells pass tests\\test_x.gd: compare with forward slashes.
			var a: String = arg.replace("\\", "/")
			if a.begins_with("res://tests/") or a.begins_with("tests/") or a.contains("/tests/test_"):
				_is_test = 1
		if "--test-data" in OS.get_cmdline_user_args():
			_is_test = 1
	return _is_test == 1


## `path` for a normal run; a sibling under user://test/ for a test run.
static func user_path(path: String) -> String:
	if not is_test():
		return path
	return path.replace("user://", "user://test/")
