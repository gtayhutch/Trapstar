extends SceneTree
## Headless test for Character Select and the first-time tutorial.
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

	# --- Character Select ---
	router.start_new_game(2)
	await _wait_for_scene(router.CHARACTER_SCENE, 5.0)
	var cc = current_scene
	check(cc.scene_file_path == router.CHARACTER_SCENE, "character select opens")
	check(not profile.created, "profile starts blank")
	check(cc.character_id == "bmale_dreads" and cc.outfit == 0, "starts on the first character")
	check(not cc.select_character("slot_4"), "locked slots can't be picked")
	check(cc.character_id == "bmale_dreads", "still on the first character")
	check(cc.select_character("bfemale_dreads"), "second character can be picked")
	check(cc._character.model != null and cc._character.model.scene_file_path.ends_with("bfemale_dreads_v1.scn"), "preview shows the second character")
	cc.select_outfit(4)
	for c: Array in PlayerCharacters.CLIPS:
		check(cc._character.has_clip(c[0]), "outfit 5 (borrowed clips) has clip " + str(c[0]))
	check(cc.select_character("hmale_mustache"), "third character can be picked")
	cc.select_outfit(2)
	check(cc.outfit == 0, "an outfit that isn't made yet can't be picked")
	check(cc._outfit_buttons[1].disabled and not cc._outfit_buttons[0].disabled, "missing outfits are locked")
	check(cc.select_character("bmale_dreads"), "back to the first character")
	cc.select_outfit(3)
	check(cc.outfit == 3, "outfit picked")
	check(cc._character.model != null and cc._character.model.scene_file_path.ends_with("bmale_dreads_v4.scn"), "preview shows outfit 4")
	cc.step_outfit(2)
	check(cc.outfit == 0, "outfits wrap around")
	cc.step_outfit(-1)
	check(cc.outfit == 4, "outfits wrap backwards")
	for c: Array in PlayerCharacters.CLIPS:
		check(cc._character.has_clip(c[0]), "preview has clip " + str(c[0]))
	cc.preview_clip(&"right_hook")
	check(cc._character.current_clip() == &"right_hook", "move buttons play clips")
	cc.set_player_name("   ")
	check(cc.get_node("%StartButton").disabled, "start disabled without a name")
	check(not cc.confirm(), "confirm refuses an empty name")
	cc.set_player_name("  Big   Lou  ")
	check(not cc.get_node("%StartButton").disabled, "start enabled with a name")
	cc.set_tutorial_enabled(true)
	check(cc.confirm(), "confirm starts the game")
	await _wait_for_scene(router.game_scene(), 5.0)
	check(profile.display_name == "Big Lou", "name saved and tidied: '%s'" % profile.display_name)
	check(profile.character_id == "bmale_dreads" and profile.outfit == 4, "character and outfit saved")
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
	var plug = tut._plug
	var store = tut._store
	var player = tut._player
	var body = player.get_node_or_null("Body") if player else null
	check(body != null and body.model != null and body.model.scene_file_path.ends_with("bmale_dreads_v5.scn"), "player body is the chosen outfit")
	check(spawner != null and station != null and plug != null and store != null and player != null, "tutorial found plug, store, table, corner and player")
	check(plug != store, "herb and baggies come from different places")
	check(tut._routes.size() == 4, "a route for every leg")
	check(tut.current_id() == &"move", "starts with moving")
	check(not spawner.active, "customers held back")

	# The places are spread out: real walking between each one.
	var legs := [player.global_position, plug.global_position, store.global_position, station.global_position, spawner.meet_point.global_position]
	for i in legs.size() - 1:
		var d: float = Vector2(legs[i].x - legs[i + 1].x, legs[i].z - legs[i + 1].z).length()
		check(d > 150.0, "leg %d is a real walk (%d m)" % [i + 1, roundi(d)])

	player.global_position += Vector3(0, 0, -4)
	await _frames(3)
	check(tut.current_id() == &"plug", "walking on -> go meet the plug")
	check(tut.marker_target() != plug, "marker follows the route turns first")
	check(tut.distance_left() > 200.0, "distance follows the route: %d m" % roundi(tut.distance_left()))

	_teleport(player, plug)
	await _frames(3)
	check(tut.current_id() == &"buy_herb", "at the plug -> buy herb")
	check(tut.marker_target() == plug, "marker on the plug")
	plug.buy(&"dried_herb", 2)
	await _frames(3)
	check(tut.current_id() == &"buy_herb", "two isn't enough")
	plug.buy(&"dried_herb", 1)
	await _frames(3)
	check(tut.current_id() == &"store", "three herb -> go to the store")

	_teleport(player, store)
	await _frames(3)
	check(tut.current_id() == &"buy_bags", "at the store -> buy baggies")
	store.buy(&"packaging_bag", 3)
	await _frames(3)
	check(tut.current_id() == &"hideout", "baggies -> go to the garage")

	_teleport(player, station)
	await _frames(3)
	check(tut.current_id() == &"pack", "at the garage -> pack")
	for i in 3:
		station.interact(player)
		await _frames(2)
		station.time_left = 0.01
		await _frames(3)
		station.interact(player)
		await _frames(3)
		if i < 2:
			check(tut.current_id() == &"pack", "still packing after %d" % (i + 1))
	check(inv.count(station.recipe.output_id) == 3, "three bagged")
	check(tut.current_id() == &"corner", "all bagged -> corner")
	check(spawner.active, "customers let through on the corner step")
	check(spawner.max_qty == 1, "tutorial customers want one each")

	_teleport(player, spawner.meet_point)
	await _frames(3)
	check(tut.current_id() == &"sell", "at the corner -> sell")
	for i in 3:
		spawner.spawn_customer()
		var c = spawner.current
		check(c != null, "customer %d spawned" % (i + 1))
		if c == null:
			break
		c.global_position = spawner.meet_point.global_position
		c._arrived(c.State.WAITING)
		await _frames(3)
		var cash_before: int = econ.cash
		c.interact(player)
		await _frames(3)
		check(econ.cash > cash_before, "sale %d paid" % (i + 1))
		c._arrived(c.State.LEAVING)
		await _frames(2)
		if i < 2:
			check(tut.current_id() == &"sell", "keep selling after %d" % (i + 1))
	check(tut.sales() == 3, "three sales counted")
	check(profile.tutorial_sales == 3, "tutorial sales kept in the profile for saves")
	check(tut.current_id() == &"done", "three sales -> done")
	check(not profile.is_tutorial_active(), "tutorial marked finished")
	check(spawner.max_qty == 2, "spawner settings restored")

	# Loading a save from mid-tutorial resumes at the right step.
	profile.start_tutorial()
	profile.set_tutorial_step(5)
	tut._sales = profile.tutorial_sales  # what a reload does: sales come from the save
	inv.clear()
	check(tut.STEPS[tut._resume_step()] == &"plug", "resume with empty pockets goes to the plug")
	inv.add_item(&"dried_herb", 3)
	check(tut.STEPS[tut._resume_step()] == &"store", "resume with herb goes to the store")
	inv.add_item(&"packaging_bag", 3)
	check(tut.STEPS[tut._resume_step()] == &"hideout", "resume with herb and bags goes to the garage")
	inv.add_item(station.recipe.output_id, 1)
	check(tut.STEPS[tut._resume_step()] == &"corner", "resume with product goes to the corner")

	# Profile survives a save and load; older saves without it skip the tutorial.
	profile.finish_tutorial()
	saves.save_game(2)
	profile.reset_to_defaults()
	check(saves.load_game(2), "save loads")
	check(profile.display_name == "Big Lou" and profile.character_id == "bmale_dreads" and profile.outfit == 4, "profile restored from save")
	profile.load_save_data({"name": "Old", "look": {"face": 2}})
	check(profile.character_id == PlayerCharacters.DEFAULT_ID and profile.outfit == 0, "old saves with a look get the default character")
	var legacy := {}
	profile.load_save_data(legacy)
	check(not profile.is_tutorial_active(), "save without tutorial data skips the tutorial")

	_end()


func _end() -> void:
	for s in root.get_node("SaveManager").SLOT_COUNT:
		root.get_node("SaveManager").delete_save(s)
	print("\n%s (%d failures)" % ["PASS" if _failures == 0 else "FAIL", _failures])
	quit(1 if _failures else 0)


func _teleport(player, target) -> void:
	var p: Vector3 = target.global_position
	player.global_position = Vector3(p.x + 1.0, p.y + 0.5, p.z)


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
