extends SceneTree
## Headless test for the Back of the Yards blockout: map data loads, meshes and collision
## are built, and the player lands on the ground at the spawn corner.
## Run: godot --headless --path . -s res://tests/test_map.gd

var _failures := 0


func _initialize() -> void:
	await process_frame
	var t0 := Time.get_ticks_msec()
	var level: Node = load("res://scenes/world/back_of_the_yards.tscn").instantiate()
	root.add_child(level)
	current_scene = level
	print("map built in %d ms" % (Time.get_ticks_msec() - t0))
	var map = level.get_node("Map")
	check(map.data.buildings.size() > 3000, "thousands of buildings in data (%d)" % map.data.buildings.size())
	check(map.data.roads.size() > 300, "roads in data (%d)" % map.data.roads.size())
	var chunks := 0
	for c in map.get_children():
		if c.name.begins_with("Buildings_"):
			chunks += 1
	check(chunks >= 50, "building chunks built (%d)" % chunks)
	check(map.has_node("Terrain/Body"), "terrain collision")
	check(map.has_node("StreetSigns"), "street signs")
	check(absf(map.ground_height(0, 0)) < 0.5, "origin is near base elevation")

	for i in 120:
		await physics_frame
	var space: PhysicsDirectSpaceState3D = level.get_viewport().world_3d.direct_space_state
	var q := PhysicsRayQueryParameters3D.create(Vector3(9, 50, 9), Vector3(9, -50, 9))
	var hit := space.intersect_ray(q)
	check(not hit.is_empty(), "ray hits ground at spawn")
	var player = level.get_node("Player")
	var gy: float = map.ground_height(9, 9)
	check(player.is_on_floor(), "player standing (y=%.2f, ground=%.2f)" % [player.global_position.y, gy])
	check(absf(player.global_position.y - gy) < 1.0, "player near ground height")

	# a tall building should block a horizontal ray somewhere along 47th St's north side
	print("done: %d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


func check(cond: bool, label: String) -> void:
	if cond:
		print("PASS ", label)
	else:
		_failures += 1
		print("FAIL ", label)
