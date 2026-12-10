extends "res://tests/_base.gd"
## Headless test for the Back of the Yards blockout: map data loads, meshes and collision
## are built, and the player lands on the ground at the spawn corner.
## Run: godot --headless --path . -s res://tests/test_map.gd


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

	# Buildings are solid: a ray dropped on a tall building's middle lands on its roof, and
	# one fired at its wall from the street side stops at the wall.
	var tall := 0
	var roofs := 0
	var walls := 0
	for b: Dictionary in map.data.buildings:
		if float(b.h) < 8.0 or tall >= 40:
			continue
		var poly: PackedVector2Array = map._pts(b.pts)
		var c := Vector2.ZERO
		for p in poly:
			c += p
		c /= poly.size()
		if not Geometry2D.is_point_in_polygon(c, poly):
			continue
		tall += 1
		var base: float = float(b.b)
		var down := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(c.x, base + 80.0, c.y), Vector3(c.x, base - 5.0, c.y)))
		if not down.is_empty() and down.position.y > base + 4.0:
			roofs += 1
		# from 20 m outside the nearest wall, aimed at the middle
		var edge := Geometry2D.get_closest_point_to_segment(c, poly[0], poly[1])
		for i in poly.size() - 1:
			var e := Geometry2D.get_closest_point_to_segment(c, poly[i], poly[i + 1])
			if e.distance_to(c) < edge.distance_to(c):
				edge = e
		var out := edge + (edge - c).normalized() * 20.0
		var y := base + 3.0
		var side := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(out.x, y, out.y), Vector3(c.x, y, c.y)))
		if not side.is_empty() and Vector2(side.position.x, side.position.z).distance_to(out) < out.distance_to(c) - 0.5:
			walls += 1
	check(tall >= 20, "tall buildings sampled (%d)" % tall)
	check(roofs >= tall * 0.9, "rays land on building roofs (%d of %d)" % [roofs, tall])
	check(walls >= tall * 0.9, "building walls stop a ray from the street (%d of %d)" % [walls, tall])
	finish()
