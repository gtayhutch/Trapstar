extends SceneTree
## Headless test for the sidewalk pedestrians: lanes are built from the map, the crowd fills
## up to the hour's target around the camera, people stay near the ground and keep walking,
## and the crowd thins out at night.
## Run: godot --headless --path . -s res://tests/test_pedestrians.gd

var _failures := 0


func _initialize() -> void:
	await process_frame
	var clock = root.get_node_or_null("GameClock")
	if clock:
		clock.minute_of_day = 13 * 60
	var level: Node = load("res://scenes/world/back_of_the_yards.tscn").instantiate()
	root.add_child(level)
	current_scene = level
	var map = level.get_node("Map")
	# untyped: a typed reference compiles the world scripts before autoloads exist under -s
	var ps = map.pedestrian_system
	check(ps != null, "pedestrian system created")
	check(ps.lanes.size() > 300, "sidewalk lanes built (%d)" % ps.lanes.size())
	check(not ps._links.is_empty(), "corner links built (%d)" % ps._links.size())
	for i in 90:
		await process_frame
	var want: int = ps.target_count()
	check(want > 0, "daytime target above zero (%d)" % want)
	check(ps.active_count() == want, "crowd filled (%d of %d)" % [ps.active_count(), want])
	var cam := level.get_viewport().get_camera_3d()
	var c2 := Vector2(cam.global_position.x, cam.global_position.z)
	var start := {}
	var bad_y := 0
	for p in ps._active:
		start[p] = p.position
		if absf(p.position.y - map.ground_height(p.position.x, p.position.z)) > 0.6:
			bad_y += 1
		check(p.flat_pos().distance_to(c2) <= ps.radius + ps.margin, "%s near camera" % p.name)
	check(bad_y == 0, "everyone on the ground (%d off)" % bad_y)
	for i in 120:
		await process_frame
	# everyone is one of Garrison's NPC models and plays a walk or idle clip
	var animating := 0
	for p in ps._active:
		var ap: AnimationPlayer = p.get_node("Look").animation_player()
		if ap and ap.is_playing() and (ap.current_animation == "walk" or ap.current_animation == "idle"):
			animating += 1
	check(animating == ps._active.size(), "people animate (%d of %d)" % [animating, ps._active.size()])
	var moved := 0
	for p in ps._active:
		if start.has(p) and p.position.distance_to(start[p]) > 0.3:
			moved += 1
	check(moved > ps.active_count() / 2, "people are walking (%d moved)" % moved)
	# A pedestrian recycled from far away (manual LOD updates) animates normally again.
	var p0 = ps._active[0]
	var ap0: AnimationPlayer = p0.get_node("Look").animation_player()
	ap0.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	p0._lod = true
	p0.spawn(p0.lane, p0.k, RandomNumberGenerator.new())
	var ap1: AnimationPlayer = p0.get_node("Look").animation_player()
	check(ap1.callback_mode_process == AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE, "respawned pedestrian animates on its own again")
	if clock:
		clock.minute_of_day = 3 * 60
		check(ps.target_count() < want / 3, "fewer people at 3 AM (%d)" % ps.target_count())
	print("done: %d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


func check(ok: bool, what: String) -> void:
	if ok:
		return
	_failures += 1
	print("FAIL ", what)
