extends SceneTree
## Headless test for the elevated metro: structure and stations get built, the
## timetable moves trains between stops, fare gates charge and open, and a
## player standing in a car is carried to the next station.
## Run: godot --headless --path . -s res://tests/test_metro.gd

var _failures := 0


func _initialize() -> void:
	await process_frame
	var level: Node = load("res://scenes/world/back_of_the_yards.tscn").instantiate()
	root.add_child(level)
	current_scene = level
	await physics_frame
	var metro = level.get_node("Metro")
	if metro.get("data") == null:
		print("FAIL metro script did not load")
		quit(1)
		return
	var data = metro.data
	check(data.stations.size() == 5, "five stations in data (%d)" % data.stations.size())
	check(data.lines.size() == 2, "two lines (%d)" % data.lines.size())
	var structure := 0
	for c in metro.get_children():
		if String(c.name).begins_with("Structure_"):
			structure += 1
	check(structure >= 15, "structure chunks built (%d)" % structure)
	check(metro.gates.size() == 5, "a fare gate per station (%d)" % metro.gates.size())
	check(metro.trains.size() == 3, "two Rust Line trains and one shuttle (%d)" % metro.trains.size())

	# Timetable: a train starts at the first stop and gets to the next one.
	var tt = metro.timetables["rust"]
	var s0: float = tt.state_at(0.0).s
	var s1: float = tt.state_at(tt.segments[1].t1 + 1.0).s
	check(absf(s0 - data.station("damon").s_center) < 0.1, "cycle starts at Damon")
	check(absf(s1 - data.station("ashford").s_center) < 0.1, "first move ends at Ashford")
	check(tt.cycle > 200.0 and tt.cycle < 600.0, "rust cycle %.0f s" % tt.cycle)
	var deps: Array = metro.departures("ashford")
	check(deps.size() >= 2, "departures listed at Ashford (%d)" % deps.size())
	var towards := {}
	for d in deps:
		towards[d.toward] = true
	check(towards.has("Rosine") and towards.has("Damon"), "trains both ways from Ashford")
	check(not metro.departures("packers").is_empty(), "shuttle departures at Packers")

	# Columns stand on the ground and stay off 47th... the line crosses Ashford here.
	var map = level.get_node("Map")
	check(map != null, "map present")

	# Fare gate: closed until paid, then opens; costs FARE.
	var player = level.get_node("Player")
	var gate_info: Dictionary = metro.gates[1]
	var gate = gate_info.gate
	var outside: Vector3 = gate.global_transform * Vector3(-1.5, 0.5, 0)
	player.global_position = outside
	await physics_frame
	await physics_frame
	check(not gate.open, "gate shut before paying")
	var economy = root.get_node("Economy")
	var cash_before: int = economy.cash
	gate.interact(player)
	check(economy.cash == cash_before - metro.FARE, "fare charged (%d -> %d)" % [cash_before, economy.cash])
	await physics_frame
	await physics_frame
	check(gate.open, "gate opens once paid")

	# Walk from the street through the paid gate up the ramp to the platform.
	var st = data.station("ashford")
	var l = data.line("rust")
	var e2: Vector2 = l.offset_point(st.s_entrance - 3.0 * st.dir, 0.0)
	player.global_position = Vector3(e2.x, map.ground_height(e2.x, e2.y) + 0.2, e2.y)
	var up2: Vector2 = l.tangent_at(st.s_entrance) * st.dir
	player.rotation.y = atan2(-up2.x, -up2.y)
	for i in 10:
		await physics_frame
	Input.action_press("move_forward")
	var top_y := -100.0
	for i in 60 * 10:
		await physics_frame
		top_y = maxf(top_y, player.global_position.y)
	Input.action_release("move_forward")
	var along: float = l.project(Vector2(player.global_position.x, player.global_position.z))
	print("walked to s=%.1f (platform starts %.1f), y=%.2f" % [along, st.s_platform_start, player.global_position.y])
	check(absf(player.global_position.y - data.platform_y()) < 0.3, "walked up onto the platform (y %.2f)" % player.global_position.y)
	check((along - st.s_platform_start) * st.dir > 5.0, "walked along the platform")

	# Ride: stand in the first Rust train while it waits at Damon, ride to Ashford.
	metro.service_time = 3.0
	await physics_frame
	var train: Dictionary = metro.trains[0]
	var car = train.cars[1]
	check(car.doors > 0.5, "doors open at the first stop (%.2f)" % car.doors)
	player.global_position = car.global_transform * Vector3(0, 0.1, 0)
	player.velocity = Vector3.ZERO
	var start: Vector3 = player.global_position
	for i in 20:
		await physics_frame
	check(player.is_on_floor(), "standing on the car floor")
	# Jump ahead to just before the train leaves, then ride in real physics frames.
	metro.service_time = tt.segments[0].t1 - 0.5
	var max_frames := int((tt.segments[1].t1 - tt.segments[1].t0 + 4.0) * 60.0)
	var rode := false
	for i in max_frames:
		await physics_frame
		if not car.contains(player.global_position):
			break
		if tt.state_at(metro.service_time).stop == "ashford" and not tt.state_at(metro.service_time).moving:
			rode = true
			break
	check(car.contains(player.global_position), "still inside the car after the trip")
	check(rode, "reached Ashford")
	var moved: float = Vector2(player.global_position.x - start.x, player.global_position.z - start.z).length()
	check(moved > 600.0, "carried %.0f m" % moved)
	check(metro.player_riding(), "line knows the player is riding")

	print("done: %d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


func check(cond: bool, label: String) -> void:
	if cond:
		print("PASS ", label)
	else:
		_failures += 1
		print("FAIL ", label)
