extends SceneTree
## Headless test for the pause menu.
## Run: godot --headless --path . -s res://tests/test_pause_menu.gd

var _failures := 0


func _initialize() -> void:
	await process_frame
	var saves = root.get_node("SaveManager")
	var router = root.get_node("SceneRouter")
	var clock = root.get_node("GameClock")
	var econ = root.get_node("Economy")
	var pause = root.get_node("PauseMenu")
	saves.autosave_slot = -1
	for s in saves.SLOT_COUNT:
		saves.delete_save(s)

	# Pause is off on the menu.
	change_scene_to_file(router.MENU_SCENE)
	await _frames(3)
	_press_pause()
	await _frames(2)
	check(not pause.is_open, "pause menu doesn't open on the main menu")

	router.start_new_game(1)
	await _wait_for_scene(router.CHARACTER_SCENE, 5.0)
	check(not root.get_node("PauseMenu").can_open(), "no pause menu in character creation")
	current_scene.set_tutorial_enabled(false)
	current_scene.confirm()
	await _wait_for_scene(router.game_scene(), 5.0)
	check(not clock.paused, "clock runs in game")

	_press_pause()
	await _frames(2)
	check(pause.is_open, "Esc opens pause menu in game")
	check(paused, "scene tree is paused")
	var minute_before: int = clock.minute_of_day
	await _seconds(2.5)
	check(clock.minute_of_day == minute_before, "game time stops while paused")
	check(pause.get_node("%StatusLabel").text.contains("Slot 2"), "status shows the current slot")

	econ.add_cash(250)
	pause.get_node("%SaveButton").pressed.emit()
	check(saves.has_save(1), "Save Game writes the current slot")
	check(pause.get_node("%MessageLabel").text == "Saved to slot 2.", "save message")

	pause.get_node("%LoadButton").pressed.emit()
	await _frames(1)
	check(pause.get_node("%LoadPanel").visible, "load panel opens")
	var list = pause.get_node("%SlotList")
	check(list.get_slot_button(1).text.contains("(current)"), "current slot is marked")
	_press_pause()
	await _frames(2)
	check(pause.is_open and not pause.get_node("%LoadPanel").visible, "Esc backs out of load panel first")

	_press_pause()
	await _frames(2)
	check(not pause.is_open and not paused, "Esc again resumes")

	# Spend money, then load the save from the pause menu.
	econ.spend_cash(700)
	pause.open()
	pause.get_node("%LoadButton").pressed.emit()
	await _frames(1)
	list.get_slot_button(1).pressed.emit()
	await _frames(1)
	check(pause.get_node("%ConfirmDialog").visible, "loading asks to confirm")
	pause.get_node("%ConfirmDialog").confirmed.emit()
	await _wait_for_scene(router.game_scene(), 5.0)
	await _frames(2)
	check(econ.cash == 750, "load restores saved cash (got %d)" % econ.cash)
	check(not pause.is_open and not paused, "game resumes after load")

	# Quit to menu without saving.
	pause.open()
	pause.get_node("%QuitToMenuButton").pressed.emit()
	await _frames(1)
	check(pause.get_node("%ConfirmDialog").visible, "quit asks to confirm")
	econ.add_cash(5)
	pause._on_confirm_alt(&"alt")
	await _wait_for_scene(router.MENU_SCENE, 5.0)
	check(current_scene.scene_file_path == router.MENU_SCENE, "Quit Without Saving goes to menu")
	check(not paused and clock.paused, "tree unpaused, clock paused on menu")
	check(int(saves.get_slot_info(1).get("cash", 0)) == 750, "quit without saving didn't save")

	for s in saves.SLOT_COUNT:
		saves.delete_save(s)
	print("\n%s (%d failures)" % ["PASS" if _failures == 0 else "FAIL", _failures])
	quit(1 if _failures else 0)


func _press_pause() -> void:
	var ev := InputEventAction.new()
	ev.action = &"pause"
	ev.pressed = true
	root.push_input(ev)
	var up := InputEventAction.new()
	up.action = &"pause"
	up.pressed = false
	root.push_input(up)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _seconds(s: float) -> void:
	await create_timer(s, true).timeout


func _wait_for_scene(path: String, timeout: float) -> void:
	var t := 0.0
	while t < timeout:
		await process_frame
		t += root.get_process_delta_time()
		if current_scene and current_scene.scene_file_path == path and not root.get_node("SceneRouter").is_busy():
			return


func check(cond: bool, label: String) -> void:
	if cond:
		print("  ok   ", label)
	else:
		_failures += 1
		printerr("  FAIL ", label)
