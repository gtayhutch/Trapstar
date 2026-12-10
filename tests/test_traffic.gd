extends "res://tests/_base.gd"
## Headless test for city vehicles and street lanterns: the road network links up, police
## SUVs and the garbage truck spawn near the camera on their road classes, sit on the road,
## keep driving (and turn), brake for the player, the truck goes home outside pickup hours,
## and streets carry the Chicago lantern posts.
## Run: godot --headless --path . -s res://tests/test_traffic.gd


func _initialize() -> void:
	await process_frame
	var clock = root.get_node("GameClock")
	clock.minute_of_day = 9 * 60
	var level: Node = load("res://scenes/world/back_of_the_yards.tscn").instantiate()
	root.add_child(level)
	current_scene = level
	var map = level.get_node("Map")
	var ts = map.traffic_system # untyped: see test_pedestrians.gd
	check(ts != null, "traffic system created")
	check(ts.stats.links > 500, "roads linked at crossings (%d)" % ts.stats.links)
	for i in 70:  # two spawn ticks: a spot already taken waits for the next one
		await physics_frame
	var cam := level.get_viewport().get_camera_3d()
	var count := {}
	var start := {}
	for v in ts.vehicles:
		if not v.visible:
			continue
		count[v.kind] = count.get(v.kind, 0) + 1
		match v.kind:
			"garbage":
				check(ts.road_class(v.road) == "alley", "garbage truck starts in an alley")
			"bus":
				check(ts.road_class(v.road) in ["secondary", "tertiary"], "bus on a main street")
			"ambulance", "fire":
				check(v.lights_on == v.responding, "%s lights on only on a call" % v.kind)
		var dc: float = v.global_position.distance_to(cam.global_position)
		check(dc < ts.spawn_max + 40.0, "%s near the camera (%.0f m)" % [v.name, dc])
		start[v] = [v.global_position, v.road]
	check(count.get("police", 0) == ts.police_count, "police on patrol (%d)" % count.get("police", 0))
	check(count.get("garbage", 0) == 1, "garbage truck out at 9 AM")
	check(count.get("bus", 0) == ts.bus_count, "buses running (%d)" % count.get("bus", 0))
	check(count.get("ambulance", 0) == 1 and count.get("fire", 0) == 1, "ambulance and fire truck out")
	for v in ts.vehicles:
		var mesh: Mesh = (v._mesh as MeshInstance3D).mesh
		check(mesh != null and mesh.get_surface_count() > 0, "%s has its model" % v.kind)
	var roads_seen := {}
	var off_ground := 0
	for i in 600:
		await physics_frame
		if i % 30 == 0:
			for v in ts.vehicles:
				if not v.visible:
					continue
				roads_seen[v.road] = true
				var g: float = map.ground_height(v.global_position.x, v.global_position.z) + ts.surface_offset(v.road)
				if absf(v.global_position.y - g) > 0.5:
					off_ground += 1
	check(off_ground == 0, "vehicles sit on the road (%d off)" % off_ground)
	var moved := 0
	for v in start:
		if v.odometer > 15.0:
			moved += 1
	for v in start:
		print("  %s drove %.1f m, speed %.1f, stop %.1f, clear %.1f, road %s" % [v.name, v.odometer, v.speed, v.stop_timer, ts.clear_ahead(v), ts.road_class(v.road)])
	check(moved == start.size(), "vehicles drive (%d of %d)" % [moved, start.size()])
	# At least one car turned off its starting road (spawns are random, so how
	# many roads show up in 10 s varies).
	var turned := 0
	for v in start:
		if is_instance_valid(v) and v.road != start[v][1]:
			turned += 1
	check(turned > 0 or roads_seen.size() > start.size(), "vehicles turn onto other roads (%d turned, %d roads)" % [turned, roads_seen.size()])
	# brakes for the player standing in front
	var v = null
	for o in ts.vehicles:
		if o.kind == "police" and o.visible:
			v = o
	var player := root.get_tree().get_first_node_in_group("player") as Node3D
	check(v != null and player != null, "a police SUV and the player to test braking")
	if v and player:
		v.stop_timer = 0.0
		player.global_position = v.global_position + v.global_basis.z * 5.0 + Vector3.UP
		check(ts.clear_ahead(v) < 1.0, "police SUV brakes for the player")
	clock.minute_of_day = 20 * 60
	for i in 40:
		await process_frame
	for o in ts.vehicles:
		if o.kind == "garbage":
			check(not o.visible, "garbage truck off duty at 8 PM")
	var sd_pieces := 0
	var holder: Node = map.get_node("StreetPieces")
	for mmi in holder.find_children("*", "MultiMeshInstance3D", true, false):
		if mmi.multimesh.mesh.resource_path.ends_with("chicago_lantern_mesh.res") or mmi.multimesh.mesh.get_aabb().size.y > 5.0 and mmi.multimesh.mesh.get_aabb().size.y < 5.5:
			sd_pieces += mmi.multimesh.instance_count
	# a bus at a stop pulls over to the curb (a visible one if there is one)
	var bus = null
	for o in ts.vehicles:
		if o.kind == "bus" and (bus == null or (o.visible and not bus.visible)):
			bus = o
	check(bus != null, "traffic has a bus to check")
	if bus:
		bus.stop_timer = 10.0
		for i in 90:
			await physics_frame
		var at: Array = ts.point_on(bus.road, bus.dist)
		var off := Vector2(bus.global_position.x, bus.global_position.z).distance_to(at[0])
		check(off > ts.road_half(bus.road) - 2.5, "bus pulls in to the curb at a stop (%.1f m off center)" % off)
	check(sd_pieces > 300, "Chicago lantern posts on the streets (%d)" % sd_pieces)
	var props := {}
	for mmi in holder.find_children("*", "MultiMeshInstance3D", true, false):
		var path: String = mmi.multimesh.mesh.resource_path
		for nm in ["dumpster_mesh", "mailbox_mesh", "stopsign_mesh"]:
			if path.ends_with(nm + ".res"):
				props[nm] = props.get(nm, 0) + mmi.multimesh.instance_count
	print("  street props: ", props)
	check(props.get("dumpster_mesh", 0) > 50, "dumpsters in the alleys (%d)" % props.get("dumpster_mesh", 0))
	check(props.get("mailbox_mesh", 0) > 10, "mailboxes on main-street corners (%d)" % props.get("mailbox_mesh", 0))
	check(props.get("stopsign_mesh", 0) > 50, "stop signs use the model (%d)" % props.get("stopsign_mesh", 0))
	check(not holder.find_children("PropColliders_*", "StaticBody3D", false, false).is_empty(), "dumpsters and mailboxes are solid")
	# whole-building models on footprints they fit
	var fs = map.facade_streamer
	check(fs != null, "facade streamer present")
	if fs:  # guards the null access only; the check above fails the test
		for key in fs._cells.keys():
			fs._build_cell(key)
		print("  building models placed: %d %s" % [fs.stats.models, fs.model_spots])
		check(fs.stats.models > 15, "building models placed on matching footprints (%d)" % fs.stats.models)
		var used := {}
		for f: Dictionary in fs.model_fits.values():
			used[f.name] = true
		var total: int = load("res://scripts/world/building_models.gd").models().size()
		print("  main-street leftovers: %d, models used %d of %d" % [fs.stats.leftovers, used.size(), total])
		check(fs.stats.leftovers > 20, "leftover models on 47th and Ashland (%d)" % fs.stats.leftovers)
		check(used.size() >= total - 3, "nearly every building model is used (%d of %d)" % [used.size(), total])
	finish()
