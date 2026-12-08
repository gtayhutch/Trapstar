extends SceneTree
## Headless test for splash -> menu -> character creation -> game, and load game.
## Run: godot --headless --path . -s res://tests/test_screen_flow.gd

var _failures := 0


func _initialize() -> void:
	await process_frame
	var saves = root.get_node("SaveManager")
	var router = root.get_node("SceneRouter")
	var clock = root.get_node("GameClock")
	var econ = root.get_node("Economy")
	saves.autosave_slot = -1
	for s in saves.SLOT_COUNT:
		saves.delete_save(s)

	change_scene_to_file(router.SPLASH_SCENE)
	await process_frame
	await process_frame
	check(current_scene.name == "Splash", "splash loads")
	await _wait_for_scene(router.MENU_SCENE, 12.0)
	check(current_scene.scene_file_path == router.MENU_SCENE, "splash hands off to menu")
	check(clock.paused, "clock paused in menu")

	var menu = current_scene
	check(menu.get_node("%ContinueButton").disabled, "continue disabled with no saves")
	check(menu.get_node("%LoadGameButton").disabled, "load disabled with no saves")

	# New game in slot 2 (index 1).
	menu.get_node("%NewGameButton").pressed.emit()
	check(menu.get_node("%SlotPanel").visible, "slot panel opens")
	check(menu.get_node("%SlotList").get_child_count() == saves.SLOT_COUNT, "one row per slot")
	await process_frame
	menu.get_node("%SlotList").get_slot_button(1).pressed.emit()
	await _wait_for_scene(router.CHARACTER_SCENE, 5.0)
	check(current_scene.scene_file_path == router.CHARACTER_SCENE, "new game opens character creation")
	check(clock.paused, "clock paused in character creation")
	check(not saves.has_save(1), "nothing saved before the character is made")
	current_scene.set_tutorial_enabled(false)
	current_scene.confirm()
	await _wait_for_scene(router.game_scene(), 5.0)
	check(current_scene.scene_file_path == router.game_scene(), "new game opens game scene")
	check(not clock.paused, "clock runs in game")
	check(router.last_warmup.sec > 0.0 and not router.last_warmup.timed_out, "warm-up ran behind the loading screen")
	var player := get_first_node_in_group("player") as Node
	check(player != null and player.process_mode != Node.PROCESS_MODE_DISABLED, "player gets control back after the warm-up")
	check(saves.current_slot == 1, "new game uses chosen slot")
	check(saves.has_save(1), "new game saved once the character is made")

	econ.add_cash(1234)
	saves.save_game()
	router.go_to_menu()
	await _wait_for_scene(router.MENU_SCENE, 5.0)
	menu = current_scene
	await process_frame
	check(not menu.get_node("%ContinueButton").disabled, "continue enabled after save")
	check(menu.latest_slot() == 1, "latest slot detected")
	var row_text: String = menu.get_node("%SlotList").slot_text(1, saves.get_slot_info(1))
	check(row_text.contains("$1,734"), "slot row shows cash: " + row_text)
	check(row_text.contains(root.get_node("PlayerProfile").display_name), "slot row shows the name: " + row_text)

	saves.new_game(0)  # scramble state, then continue should restore it
	menu.get_node("%ContinueButton").pressed.emit()
	await _wait_for_scene(router.game_scene(), 5.0)
	check(econ.cash == 1734, "continue restores the save")

	for s in saves.SLOT_COUNT:
		saves.delete_save(s)
	print("\n%s (%d failures)" % ["PASS" if _failures == 0 else "FAIL", _failures])
	quit(1 if _failures else 0)


func _wait_for_scene(path: String, timeout: float) -> void:
	var t := 0.0
	while t < timeout:
		await process_frame
		t += root.get_process_delta_time()
		if current_scene and current_scene.scene_file_path == path and not root.get_node("SceneRouter")._busy:
			return


func check(cond: bool, label: String) -> void:
	if cond:
		print("  ok   ", label)
	else:
		_failures += 1
		printerr("  FAIL ", label)
