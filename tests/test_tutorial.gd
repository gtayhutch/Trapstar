extends SceneTree
## Headless test for Character Creation and the first-time tutorial.
## Run: godot --headless --path . -s res://tests/test_tutorial.gd

var _failures := 0


func _initialize() -> void:
	await process_frame
	var saves = root.get_node("SaveManager")
	var router = root.get_node("SceneRouter")
	var profile = root.get_node("PlayerProfile")
	var inv = root.get_node("Inventory")
	var econ = root.get_node("Economy")
	saves.autosave_slot = -1
	for s in saves.SLOT_COUNT:
		saves.delete_save(s)

	# --- Character Creation ---
	router.start_new_game(2)
	await _wait_for_scene(router.CHARACTER_SCENE, 5.0)
	var cc = current_scene
	check(cc.scene_file_path == router.CHARACTER_SCENE, "character creation opens")
	check(not profile.created, "profile starts blank")
	cc.set_choice("face", 3)
	cc.set_choice("skin", 5)
	cc.set_choice("hair", 99)  # wraps around
	cc.step_choice("outfit", -1)
	check(cc.look.face == 3 and cc.look.skin == 5, "choices stick")
	check(cc.look.hair >= 0 and cc.look.hair < 7, "choices wrap in range")
	cc.set_player_name("   ")
	check(cc.get_node("%StartButton").disabled, "start disabled without a name")
	check(not cc.confirm(), "confirm refuses an empty name")
	cc.set_player_name("  Big   Lou  ")
	check(not cc.get_node("%StartButton").disabled, "start enabled with a name")
	var chosen: Dictionary = cc.look.duplicate()
	cc.set_tutorial_enabled(true)
	check(cc.confirm(), "confirm starts the game")
	await _wait_for_scene(router.game_scene(), 5.0)
	check(profile.display_name == "Big Lou", "name saved and tidied: '%s'" % profile.display_name)
	check(profile.look == chosen, "look saved")
	check(profile.is_tutorial_active(), "tutorial on")
	check(saves.has_save(2), "game written to the chosen slot")

	# --- Tutorial ---
	await process_frame
	await process_frame
	var tut = _find_tutorial()
	check(tut != null, "tutorial added to the game scene")
	if tut == null:
		_end()
		return
	var spawner = tut._spawner
	var station = tut._station
	var shop = tut._shop
	var player = tut._player
	check(spawner != null and station != null and shop != null and player != null, "tutorial found shop, table, corner and player")
	check(tut.current_id() == &"move", "starts with moving")
	check(not spawner.active, "customers held back")

	player.global_position += Vector3(4, 0, 0)
	await _frames(3)
	check(tut.current_id() == &"store", "walking on -> store")

	for id in station.recipe.inputs:
		shop.buy(id, int(station.recipe.inputs[id]))
	await _frames(3)
	check(tut.current_id() == &"pack", "buying supplies skips ahead to packing: " + tut.current_id())

	station.interact(player)
	await _frames(3)
	check(tut.current_id() == &"collect", "packing started -> collect")
	station.time_left = 0.01
	await _frames(3)
	station.interact(player)
	await _frames(3)
	check(inv.has(station.recipe.output_id), "product collected")
	check(tut.current_id() == &"corner", "product in hand -> corner")
	check(spawner.active, "customers let through on the corner step")
	check(spawner.max_qty == 1, "tutorial customer wants just one")

	spawner.spawn_customer()
	var c = spawner.current
	check(c != null, "customer spawned")
	c.global_position = spawner.meet_point.global_position
	c._arrived(c.State.WAITING)
	player.global_position = c.global_position + Vector3(1, 0, 0)
	await _frames(3)
	check(tut.current_id() == &"sell", "near a waiting customer -> sell")

	var cash_before: int = econ.cash
	c.interact(player)
	await _frames(3)
	check(econ.cash > cash_before, "sale paid")
	check(tut.current_id() == &"done", "sale -> done")
	check(not profile.is_tutorial_active(), "tutorial marked finished")
	check(spawner.max_qty == 2, "spawner settings restored")

	# Loading a save from mid-tutorial resumes at the right step.
	profile.start_tutorial()
	profile.set_tutorial_step(5)
	inv.clear()
	check(tut.STEPS[tut._resume_step()] == &"store", "resume with empty pockets goes to the store")
	inv.add_item(station.recipe.output_id, 1)
	check(tut.STEPS[tut._resume_step()] == &"corner", "resume with product goes to the corner")

	# Profile survives a save and load; older saves without it skip the tutorial.
	profile.finish_tutorial()
	saves.save_game(2)
	profile.reset_to_defaults()
	check(saves.load_game(2), "save loads")
	check(profile.display_name == "Big Lou" and profile.look == chosen, "profile restored from save")
	var legacy := {}
	profile.load_save_data(legacy)
	check(not profile.is_tutorial_active(), "save without tutorial data skips the tutorial")

	_end()


func _end() -> void:
	for s in root.get_node("SaveManager").SLOT_COUNT:
		root.get_node("SaveManager").delete_save(s)
	print("\n%s (%d failures)" % ["PASS" if _failures == 0 else "FAIL", _failures])
	quit(1 if _failures else 0)


func _find_tutorial():
	var list := get_nodes_in_group("tutorial")
	return list[0] if list.size() > 0 else null


func _frames(n: int) -> void:
	for i in n:
		await process_frame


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
