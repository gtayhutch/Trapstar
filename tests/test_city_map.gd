extends SceneTree
## Headless test for the full map (M), the minimap and map labels.
## Run: godot --headless --path . -s res://tests/test_city_map.gd

var _failures := 0


func _initialize() -> void:
	await process_frame
	var saves = root.get_node("SaveManager")
	var profile = root.get_node("PlayerProfile")
	var phone = root.get_node("Phone")
	var ui = root.get_node("GameUI")
	saves.autosave_slot = -1
	# Loaded at run time: naming these classes in the script would compile the
	# world scripts before the autoloads exist.
	var MapNames = load("res://scripts/map/map_names.gd")
	var CityMapGeometry = load("res://ui/map/city_map_geometry.gd")
	var MapMarkers = load("res://ui/map/map_markers.gd")

	# --- Labels file ---
	check(MapNames.street("S Pauline St") == "S Pauline St", "street name from labels file")
	check(MapNames.street("Nowhere Rd") == "Nowhere Rd", "unknown street keeps its id")
	check(MapNames.street_short("S Pauline St") == "Pauline St", "short name drops the direction")
	check(MapNames.landmark("store") == "47th St Food Mart", "landmark label")
	check(MapNames.neighborhood() != "", "neighborhood name")

	# --- Geometry ---
	var geo = CityMapGeometry.get_shared()
	check(geo.bounds.size.x > 1000.0, "map bounds")
	check(geo.label_spots.size() > 50, "street label spots (%d)" % geo.label_spots.size())
	check(geo.nearest_street(Vector2(-194.5, 100)) == "S Pauline St", "home is on Pauline (%s)" % geo.nearest_street(Vector2(-194.5, 100)))
	check(geo.nearest_street(Vector2(-60, 0)) == "W 47th St", "47th west of Ashford")
	check(geo.nearest_street(Vector2(5000, 5000)) == "", "nothing far off the map")

	# --- In the game scene with the tutorial running ---
	saves.new_game(3)
	profile.set_identity("Tester", profile.character_id, profile.outfit)
	profile.start_tutorial()
	profile.set_tutorial_step(1)
	change_scene_to_file("res://scenes/game/game.tscn")
	for i in 5:
		await process_frame
	for i in 10:
		await physics_frame
	var m = MapMarkers.collect(self)
	check(m.has_player, "player found")
	var ids := []
	var stations := 0
	for l in m.landmarks:
		if l.id == "metro":
			stations += 1
		else:
			ids.append(l.id)
	ids.sort()
	check(ids == ["corner", "hideout", "home", "plug", "store"], "landmarks: %s" % [ids])
	check(stations == 5, "metro station pins (%d)" % stations)
	check(m.objectives.size() == 1 and m.objectives[0].kind == "tutorial", "tutorial objective shown")
	if m.objectives.size() > 0:
		var plug_pos = Vector2.ZERO
		for l in m.landmarks:
			if l.id == "plug":
				plug_pos = l.pos
		check(m.objectives[0].pos.distance_to(plug_pos) < 3.0, "first objective is the plug")
		check(m.objectives[0].route.size() >= 2, "route to the plug")

	check(ui.minimap.is_visible_in_tree(), "minimap shows in game")
	ui.open("map")
	await process_frame
	check(ui.open_screen == "map" and ui.map_screen.visible, "M opens the map")
	check(not ui.minimap.visible, "minimap hides under the full map")
	check(ui.map_screen.view.center.distance_to(m.player_pos) < 1.0, "map opens on the player")
	var before: float = ui.map_screen.view.zoom
	ui.map_screen._zoom_at(Vector2(100, 100), 2.0)
	check(ui.map_screen.view.zoom > before, "zoom in")
	ui.map_screen._zoom_at(Vector2(100, 100), 0.001)
	check(is_equal_approx(ui.map_screen.view.zoom, ui.map_screen.ZOOM_MIN), "zoom clamps")
	var player = get_first_node_in_group("player")
	check(player.input_locked, "map locks the player")
	ui.toggle("map")
	check(ui.open_screen == "" and ui.minimap.visible and not player.input_locked, "M again closes it")

	# --- Accepted deal shows as an objective at the meet spot ---
	get_first_node_in_group("tutorial").queue_free()
	await process_frame
	profile.finish_tutorial()
	var id: int = phone.request_deal("keisha", &"packaged_herb", 2, 90)
	m = MapMarkers.collect(self)
	check(m.objectives.is_empty(), "an unanswered deal has no meet spot yet")
	phone.accept_deal(id, "the corner")
	m = MapMarkers.collect(self)
	check(m.objectives.size() == 1 and m.objectives[0].kind == "deal", "accepted deal is an objective")
	if m.objectives.size() == 1:
		check(m.objectives[0].label == "Meet Keisha", "deal label: %s" % m.objectives[0].label)
	phone.complete_deal(id)
	m = MapMarkers.collect(self)
	check(m.objectives.is_empty(), "done deal leaves the map")

	print("city map tests: %s (%d failures)" % ["PASS" if _failures == 0 else "FAIL", _failures])
	quit(1 if _failures > 0 else 0)


func check(cond: bool, label: String) -> void:
	if cond:
		print("  ok   ", label)
	else:
		_failures += 1
		print("  FAIL ", label)
