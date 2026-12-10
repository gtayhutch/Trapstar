extends SceneTree
## Shared helpers for the headless tests (each test extends this file).
## - check() counts failures; finish() prints the result and quits with 1 on any failure.
## - _wait_for_scene() fails the test when the scene never arrives, instead of carrying on
##   and skipping checks.
## - A watchdog ends a test that stops making progress (a script error inside a coroutine
##   stops that coroutine, so quit() is never reached), so a run can never hang.
## Don't name game classes (class_name) at the top level of a test: a test script compiles
## before the autoloads exist, so the world scripts they pull in fail to compile. Load them
## at run time with load("res://...") instead.

## Seconds of real time before the watchdog fails the test.
var watchdog_seconds := 300.0

var _failures := 0
var _started_ms := Time.get_ticks_msec()
var _done := false


func _process(_delta: float) -> bool:
	if not _done and Time.get_ticks_msec() - _started_ms > watchdog_seconds * 1000.0:
		_failures += 1
		printerr("  FAIL watchdog: test still running after %ds (a script error or a stuck wait)" % int(watchdog_seconds))
		finish()
	return false


func check(cond: bool, label: String) -> void:
	if cond:
		print("  ok   ", label)
	else:
		_failures += 1
		printerr("  FAIL ", label)


## Prints the summary and quits: exit code 1 when any check failed.
func finish() -> void:
	if _done:
		return
	_done = true
	print("\n%s (%d failures)" % ["PASS" if _failures == 0 else "FAIL", _failures])
	quit(1 if _failures else 0)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _seconds(s: float) -> void:
	await create_timer(s, true).timeout


## Presses and releases an input action.
func _press(action: StringName) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = true
	root.push_input(ev)
	var up := InputEventAction.new()
	up.action = action
	up.pressed = false
	root.push_input(up)


## Waits until the router has finished loading `path`. Counts frames at the fixed test
## frame rate, so `timeout` is game seconds. A timeout is a failure.
func _wait_for_scene(path: String, timeout := 30.0) -> bool:
	var router := root.get_node("SceneRouter")
	var t := 0.0
	while t < timeout:
		await process_frame
		t += root.get_process_delta_time()
		if current_scene and current_scene.scene_file_path == path and not router.is_busy():
			return true
	check(false, "timed out waiting for %s (now on %s)" % [path.get_file(),
		current_scene.scene_file_path.get_file() if current_scene else "nothing"])
	return false
