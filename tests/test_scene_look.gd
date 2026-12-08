extends SceneTree
## Headless test for SceneLook: the look config reaches the Environment, the
## colour grade LUT is built, and graphics settings switch GI, eye adaptation
## and camera effects.
## Run: godot --headless --path . -s res://tests/test_scene_look.gd

var _failures := 0


func _initialize() -> void:
	await process_frame
	var settings = root.get_node("Settings")
	var backup := FileAccess.get_file_as_string(settings.PATH) if FileAccess.file_exists(settings.PATH) else ""
	settings.reset_to_defaults()

	var cfg: Resource = load("res://data/config/look.tres")
	check(cfg != null, "look.tres loads")

	var scene := Node3D.new()
	var we := WorldEnvironment.new()
	we.environment = Environment.new()
	scene.add_child(we)
	var sun := DirectionalLight3D.new()
	scene.add_child(sun)
	var look: Node = load("res://scripts/world/scene_look.gd").new()
	look.world_environment = we
	look.sun = sun
	scene.add_child(look)
	root.add_child(scene)
	current_scene = scene
	await process_frame

	var env := we.environment
	check(env.tonemap_mode == cfg.tonemapper, "tone mapper from config")
	check(env.ambient_light_source == Environment.AMBIENT_SOURCE_SKY, "sky-shaded ambient")
	var lut := env.adjustment_color_correction as ImageTexture3D
	check(lut != null and lut.get_width() == cfg.lut_size, "colour grade LUT built")
	var grey: Vector3 = look.grade_color(cfg, Vector3(0.5, 0.5, 0.5))
	check(absf(grey.x - 0.5) < 0.06 and absf(grey.y - 0.5) < 0.06 and absf(grey.z - 0.5) < 0.06,
		"grade keeps mid grey near grey (%s)" % grey)
	var black: Vector3 = look.grade_color(cfg, Vector3.ZERO)
	check(black.x > 0.0 and black.x < 0.05, "grade lifts black a little")

	settings.set_value("graphics", "preset", settings.Preset.HIGH)
	check(env.sdfgi_enabled and env.sdfgi_cascades == cfg.sdfgi_cascades[1], "High preset: SDFGI low")
	check(env.ssr_enabled, "High preset: reflections on")
	settings.set_value("graphics", "gi", 0)
	check(not env.sdfgi_enabled, "GI off")
	settings.set_value("graphics", "gi", 2)
	check(env.sdfgi_enabled and env.sdfgi_cascades == cfg.sdfgi_cascades[2], "GI high")
	check(we.camera_attributes is CameraAttributesPractical and we.camera_attributes.auto_exposure_enabled,
		"eye adaptation on by default")
	settings.set_value("graphics", "eye_adaptation", false)
	check(not we.camera_attributes.auto_exposure_enabled, "eye adaptation off")
	var fx: CanvasLayer = look.find_child("CameraFX", true, false)
	check(fx != null and fx.visible, "camera effects layer shown")
	settings.set_value("graphics", "camera_fx", false)
	check(fx != null and not fx.visible, "camera effects hidden")
	check(sun.light_angular_distance > 0.0, "soft sun at High shadows")
	settings.set_value("graphics", "shadows", 1)
	check(is_zero_approx(sun.light_angular_distance), "hard sun at Low shadows")

	scene.queue_free()
	settings.reset_to_defaults()
	if backup != "":
		var f := FileAccess.open(settings.PATH, FileAccess.WRITE)
		f.store_string(backup)
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(settings.PATH))
	print("test_scene_look: %s" % ("PASS" if _failures == 0 else "%d FAILED" % _failures))
	quit(1 if _failures else 0)


func check(cond: bool, what: String) -> void:
	if cond:
		print("  ok   ", what)
	else:
		_failures += 1
		print("  FAIL ", what)
