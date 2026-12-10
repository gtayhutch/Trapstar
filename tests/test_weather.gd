extends "res://tests/_base.gd"
## Headless test for the Weather autoload and the material layer: forecasts are
## stable per seed and follow the season, rain soaks and dries, snow builds and
## melts, saves round-trip, and props' StandardMaterial3D get the weather shader.
## Run: godot --headless --path . -s res://tests/test_weather.gd


func _initialize() -> void:
	await process_frame
	var w = root.get_node("Weather")
	var clock = root.get_node("GameClock")
	clock.paused = true
	w.seed_base = 1234
	w._forecast_cache.clear()

	# Forecast: four blocks, stable, and snow only in seasons that allow it.
	var f1: Array = w.forecast(5)
	w._forecast_cache.clear()
	check(f1 == w.forecast(5), "forecast is stable for a seed")
	check(f1.size() == 4, "four blocks a day")
	var summer_snow := 0
	var winter_snow := 0
	for day in range(1, 200):
		var f: Array = w.forecast(day)
		if w.season(day) == w.Season.SUMMER:
			summer_snow += f.count(w.Kind.SNOW)
		elif w.season(day) == w.Season.WINTER:
			winter_snow += f.count(w.Kind.SNOW)
	check(summer_snow == 0, "no summer snow")
	check(winter_snow > 0, "winter brings snow (%d blocks)" % winter_snow)
	var r: Vector2 = w.temperature_range(10)
	check(r.x < r.y, "low below high (%s)" % r)

	# Rain soaks things and fills puddles; a dry spell dries them.
	w.set_forced(w.Kind.RAIN)
	for k in w._sim:
		w._sim[k] = 0.0
	clock.advance_minutes(60)
	check(w._sim.rain > 0.5, "rain falls after an hour (%.2f)" % w._sim.rain)
	check(w._sim.wetness > 0.9, "ground soaked (%.2f)" % w._sim.wetness)
	check(w._sim.puddles > 0.2, "puddles forming (%.2f)" % w._sim.puddles)
	w.set_forced(w.Kind.CLEAR)
	clock.advance_minutes(400)
	check(w._sim.rain == 0.0, "rain stopped")
	check(w._sim.wetness < 0.05, "dried out (%.2f)" % w._sim.wetness)
	check(w._sim.puddles < 0.05, "puddles gone (%.2f)" % w._sim.puddles)

	# Snow builds over a couple of hours.
	w.set_forced(w.Kind.SNOW)
	clock.advance_minutes(200)
	check(w._sim.snow_cover > 0.9, "snow covers the ground (%.2f)" % w._sim.snow_cover)
	var cover: float = w._sim.snow_cover

	# Save and load.
	var data: Dictionary = w.get_save_data()
	w.load_save_data({})
	check(w._sim.snow_cover == 0.0, "load of empty data clears")
	w.load_save_data(JSON.parse_string(JSON.stringify(data)))
	check(is_equal_approx(w._sim.snow_cover, cover), "snow cover saved")
	check(w.seed_base == 1234, "seed saved")

	# It melts once it stops (faster outside winter, but always eventually).
	w.set_forced(w.Kind.CLEAR)
	clock.advance_minutes(3000)
	check(w._sim.snow_cover < 0.05, "snow melted (%.2f)" % w._sim.snow_cover)
	w.set_forced(-1)

	# Settle (F10) on dry weather dries everything at once.
	w.set_forced(w.Kind.RAIN)
	w.settle()
	w.set_forced(w.Kind.CLEAR)
	w.settle()
	check(w._sim.wetness == 0.0 and w._sim.puddles == 0.0 and w._sim.snow_cover == 0.0, "settle on clear dries out")
	w.set_forced(-1)

	# Material layer: a plain prop material converts, glass and lamps don't.
	var wm = load("res://scripts/world/weather_materials.gd")
	var plain := StandardMaterial3D.new()
	plain.albedo_color = Color(0.4, 0.3, 0.2)
	plain.roughness = 0.6
	var conv = wm.convert_material(plain)
	check(conv is ShaderMaterial, "prop material converted")
	check(conv.shader.code.contains("WEATHER_FRAGMENT"), "converted shader calls the weather layer")
	check(conv.get_shader_parameter("albedo") == Color(0.4, 0.3, 0.2), "albedo carried over")
	check(wm.convert_material(plain) == conv, "conversion cached")
	var glass := StandardMaterial3D.new()
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	check(wm.convert_material(glass) == glass, "transparent left alone")
	var lamp := StandardMaterial3D.new()
	lamp.emission_enabled = true
	check(wm.convert_material(lamp) == lamp, "emissive left alone")
	var tri := StandardMaterial3D.new()
	tri.uv1_triplanar = true
	tri.uv1_world_triplanar = true
	tri.normal_enabled = true
	var conv2 = wm.convert_material(tri)
	check(conv2 is ShaderMaterial and conv2.shader != conv.shader, "triplanar normal-mapped variant")
	var same := StandardMaterial3D.new()
	same.albedo_color = Color.RED
	check(wm.convert_material(same).shader == conv.shader, "same features share one shader")

	finish()
