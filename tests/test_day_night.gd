extends SceneTree
## Headless test for DayNightCycle: sun path, moon, night lights and the map's lamp pool.
## Untyped on purpose: the classes under test use autoloads, so they can't be
## compiled before this script runs.
## Run: godot --headless --path . -s res://tests/test_day_night.gd

var _failures := 0


func _initialize() -> void:
	await process_frame
	var clock = root.get_node("GameClock")
	# Clear skies: overcast weather dims the sun (checked further down).
	var weather = root.get_node("Weather")
	weather.set_forced(0)
	weather.settle()
	var level: Node = load("res://scenes/world/back_of_the_yards.tscn").instantiate()
	root.add_child(level)
	current_scene = level
	await process_frame
	var dn = level.get_node("DayNight")
	var sun: DirectionalLight3D = level.get_node("Sun")
	check(dn.moon != null, "moon light created")
	var env: Environment = level.get_node("WorldEnvironment").environment
	check(env.sky.sky_material is ShaderMaterial, "physical sky shader in use")
	var sky_mat: ShaderMaterial = env.sky.sky_material
	var noise3d = sky_mat.get_shader_parameter("cloud_noise_3d")
	check(noise3d is ImageTexture3D and noise3d.get_depth() == 128, "3D cloud noise built from its atlas")

	var noon: Vector3 = dn.sun_direction(12.75)
	check(noon.y > 0.7, "sun high around noon (%.2f)" % noon.y)
	check(noon.z > 0.3, "noon sun sits to the south (+Z)")
	check(dn.sun_direction(7.0).x > 0.5, "morning sun in the east (+X)")
	check(dn.sun_direction(18.5).x < -0.5, "evening sun in the west")
	check(dn.sun_direction(0.0).y < -0.3, "sun below the horizon at midnight")
	check(absf(dn.sun_direction(dn.config.sunrise_hour).y) < 0.01, "sun on the horizon at sunrise")

	# Daytime
	clock.minute_of_day = 13 * 60
	await _frames(3)
	check(sun.visible and sun.light_energy > 0.8, "sun lit at 1 PM")
	check(dn.night_amount < 0.01, "no night at 1 PM")
	weather.set_forced(3)
	weather.settle()
	await _frames(3)
	dn._refresh(true)
	check(sun.light_energy < 0.4, "storm clouds dim the sun (%.2f)" % sun.light_energy)
	check(float(sky_mat.get_shader_parameter("cloud_coverage")) > 0.9, "storm closes the cloud deck")
	check(float(sky_mat.get_shader_parameter("cloud_top_km")) > 4.0, "storm clouds tower up")
	check(float(sky_mat.get_shader_parameter("cloud_base_km")) < 1.0, "storm cloud base is low")
	weather.set_forced(0)
	weather.settle()
	dn._refresh(true)
	await _frames(3)
	check(sun.shadow_enabled and not dn.moon.shadow_enabled, "sun casts the shadows by day")
	var pool = level.get_node("Map/StreetLights")
	check(pool.heads.size() > 300, "street lamps placed along the map (%d)" % pool.heads.size())
	check(pool.bulb_material.emission_energy_multiplier < 0.01, "bulbs dark by day")
	var win := load(dn.WINDOW_MATERIAL) as ShaderMaterial
	check(float(win.get_shader_parameter("night_glow")) < 0.01, "windows not glowing by day")

	# Night
	clock.minute_of_day = 23 * 60
	await _frames(3)
	check(not sun.visible, "sun off at 11 PM")
	check(dn.night_amount > 0.99, "full night at 11 PM")
	dn._refresh(true)
	check(float(sky_mat.get_shader_parameter("city_glow")) > 0.1, "city light glow in the night sky")
	check(float(sky_mat.get_shader_parameter("star_intensity")) > 0.5, "stars out on a clear night")
	check(pool.bulb_material.emission_energy_multiplier > 1.0, "bulbs glow at night")
	check(float(win.get_shader_parameter("night_glow")) > 1.0, "lit windows glow at night")
	pool._timer = 0.0
	await _frames(2)
	var cam = level.get_viewport().get_camera_3d()
	var lit := 0
	for c in pool.get_children():
		if c is SpotLight3D and c.visible:
			lit += 1
	check(lit > 0 and lit <= pool.pool_size, "nearby lamps light up (%d of %d)" % [lit, pool.pool_size])
	var phase: float = dn.moon_phase()
	check(phase > 0.0 and phase < 1.0, "moon phase in range (%.2f)" % phase)
	clock.day += 15
	check(absf(fposmod(dn.moon_phase() - phase, 1.0) - 15.0 / dn.config.moon_cycle_days) < 0.001, "moon phase advances with days")

	level.queue_free()
	await process_frame
	check(float(win.get_shader_parameter("night_glow")) == 0.0, "window material reset on exit")
	print("done: %d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func check(cond: bool, label: String) -> void:
	if cond:
		print("PASS ", label)
	else:
		_failures += 1
		print("FAIL ", label)
