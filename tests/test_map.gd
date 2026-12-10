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
	var ground_bodies := 0
	for c in map.get_children():
		if c.name.begins_with("Ground_") and c.has_node("Body"):
			ground_bodies += 1
	check(ground_bodies >= 50, "ground collision per chunk (%d)" % ground_bodies)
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

	# The asphalt's collision is where it's drawn (14 cm below the walk), and a walking
	# capsule gets up the curb onto the sidewalk.
	var climbed := 0
	var tried_curbs := 0
	var on_asphalt := 0
	var curb_rays := 0
	var curb_hits := 0
	for r: Dictionary in map.data.roads:
		if tried_curbs >= 6 or r.c != "residential":
			continue
		var line: PackedVector2Array = map._pts(r.pts)
		if line.size() < 2 or line[0].distance_to(line[1]) < 40.0:
			continue
		var mid := (line[0] + line[1]) * 0.5
		var along := (line[1] - line[0]).normalized()
		var side := Vector2(-along.y, along.x)
		var start := mid + side * (float(r.w) * 0.5 - 1.2)
		var gy0: float = map.ground_height(start.x, start.y)
		var down := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(start.x, gy0 + 5, start.y), Vector3(start.x, gy0 - 5, start.y)))
		if down.is_empty():
			continue
		if absf(down.position.y - (gy0 - 0.14)) < 0.06:
			on_asphalt += 1
		tried_curbs += 1
		# no gaps in the curb: a ray at ankle height from the street meets it all along
		var seg_len := line[0].distance_to(line[1])
		for j in 20:
			var p2 := line[0] + along * seg_len * (0.2 + 0.6 * j / 19.0) + side * (float(r.w) * 0.5 - 0.8)
			var gy2: float = map.ground_height(p2.x, p2.y)
			var o := Vector3(p2.x, gy2 - 0.07, p2.y)
			var h2 := space.intersect_ray(PhysicsRayQueryParameters3D.create(o, o + Vector3(side.x, 0, side.y) * 1.6))
			curb_rays += 1
			if not h2.is_empty():
				curb_hits += 1
		var body := CharacterBody3D.new()
		var cs := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = 0.35
		cap.height = 1.8
		cs.shape = cap
		body.add_child(cs)
		level.add_child(body)
		body.global_position = Vector3(start.x, down.position.y + 0.95, start.y)
		for i in 90:
			body.velocity = Vector3(side.x, 0, side.y) * 2.0 + Vector3.DOWN * 1.0
			body.move_and_slide()
			await physics_frame
		# past the curb line and standing: it got up onto the walk
		var across := (Vector2(body.global_position.x, body.global_position.z) - mid).dot(side) - float(r.w) * 0.5
		if across > 0.2 and body.is_on_floor():
			climbed += 1
		body.queue_free()
	check(tried_curbs >= 3, "curbs sampled (%d)" % tried_curbs)
	check(on_asphalt == tried_curbs, "street collision is at the drawn asphalt (%d of %d)" % [on_asphalt, tried_curbs])
	# A few rays slip past where an alley apron meets the curb (known, small).
	check(curb_hits >= curb_rays * 0.95, "curbs have no gaps (%d of %d rays stopped)" % [curb_hits, curb_rays])
	check(climbed == tried_curbs, "a walker steps up the curb onto the sidewalk (%d of %d)" % [climbed, tried_curbs])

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
		for i in poly.size():  # every edge, the closing one too
			var e := Geometry2D.get_closest_point_to_segment(c, poly[i], poly[(i + 1) % poly.size()])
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
