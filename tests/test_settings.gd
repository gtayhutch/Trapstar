extends SceneTree
## Headless test for the Settings autoload, the settings screen, the splash
## skip and Settings inside the pause menu.
## Run: godot --headless --path . -s res://tests/test_settings.gd

var _failures := 0


func _initialize() -> void:
	await process_frame
	var settings = root.get_node("Settings")
	var saves = root.get_node("SaveManager")
	var router = root.get_node("SceneRouter")
	var pause = root.get_node("PauseMenu")
	saves.autosave_slot = -1
	var backup := FileAccess.get_file_as_string(settings.PATH) if FileAccess.file_exists(settings.PATH) else ""

	# Values apply right away and survive a save/load.
	settings.reset_to_defaults()
	settings.set_value("audio", "music", 0.25)
	var music_bus := AudioServer.get_bus_index("Music")
	check(music_bus != -1, "Music bus exists")
	check(absf(AudioServer.get_bus_volume_db(music_bus) - linear_to_db(0.25)) < 0.01, "music volume applied")
	settings.set_value("audio", "sfx", 0.0)
	check(AudioServer.is_bus_mute(AudioServer.get_bus_index("SFX")), "zero volume mutes the bus")
	settings.set_value("display", "max_fps", 60)
	check(Engine.max_fps == 60, "fps cap applied")
	settings.set_value("controls", "fov", 90.0)

	# Graphics: options apply to the viewport, presets set them all, and
	# changing one by hand switches the preset to Custom.
	var vp := root.get_viewport()
	check(settings.get_value("graphics", "preset") == settings.Preset.HIGH, "default preset is High")
	settings.set_value("graphics", "preset", settings.Preset.LOW)
	check(vp.msaa_3d == Viewport.MSAA_DISABLED and vp.screen_space_aa == Viewport.SCREEN_SPACE_AA_FXAA,
		"Low preset: no MSAA, FXAA")
	check(int(settings.get_value("graphics", "view_distance")) == 0, "Low preset sets view distance")
	settings.set_value("graphics", "msaa", 3)
	check(vp.msaa_3d == Viewport.MSAA_8X, "MSAA 8x applied")
	check(settings.get_value("graphics", "preset") == settings.Preset.CUSTOM, "hand change makes preset Custom")
	settings.set_value("graphics", "msaa", 0)
	check(settings.get_value("graphics", "preset") == settings.Preset.LOW, "matching values go back to Low")
	settings.set_value("graphics", "upscaler", settings.Upscaler.FSR2)
	settings.set_value("graphics", "render_scale", 0.67)
	check(vp.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR2 and is_equal_approx(vp.scaling_3d_scale, 0.67),
		"FSR 2 at 67% applied")
	settings.set_value("graphics", "taa", true)
	check(not vp.use_taa, "TAA skipped under FSR 2")
	settings.set_value("graphics", "upscaler", settings.Upscaler.OFF)
	check(vp.use_taa and is_equal_approx(vp.scaling_3d_scale, 1.0), "upscaling off renders native, TAA on")
	settings.set_value("graphics", "anisotropic", 2)
	check(vp.anisotropic_filtering_level == Viewport.ANISOTROPY_4X, "anisotropic filtering applied")
	settings.set_value("display", "max_fps", -1)
	check(Engine.max_fps == settings.monitor_refresh_rate(), "match-monitor fps cap")
	settings.set_value("display", "max_fps", 60)
	settings.set_value("display", "show_fps", true)
	check(settings.find_child("FpsCounter", true, false) != null, "fps counter shown")
	settings.set_value("display", "show_fps", false)
	settings.set_value("graphics", "preset", settings.Preset.ULTRA)
	check(bool(settings.get_value("graphics", "volumetric_fog")) and int(settings.get_value("graphics", "shadows")) == 4,
		"Ultra preset turns on volumetric fog and ultra shadows")
	check(int(settings.get_value("graphics", "gi")) == 2, "Ultra preset turns on high global illumination")
	check(bool(settings.get_value("graphics", "contact_shadows")) and TextureStreaming.min_lod_override == 0,
		"Ultra preset turns on contact shadows and full-size textures")
	settings.set_value("graphics", "preset", settings.Preset.LOW)
	check(int(settings.get_value("graphics", "gi")) == 0 and bool(settings.get_value("graphics", "camera_fx")),
		"Low preset turns GI off but leaves camera effects as the player set them")
	check(not bool(settings.get_value("graphics", "contact_shadows")) and int(settings.get_value("graphics", "texture_quality")) == 0,
		"Low preset turns contact shadows off and texture quality down")
	check(TextureStreaming.min_lod_override == 2 and TextureStreaming.memory_budget_mb_override == 1024,
		"Low texture quality caps streamed textures at quarter size and 1 GB")
	settings.set_value("graphics", "preset", settings.Preset.ULTRA)

	# Rebinding swaps keys when they clash.
	var e_key := InputEventKey.new()
	e_key.physical_keycode = KEY_E
	var swapped = settings.rebind(&"jump", e_key)
	check(swapped == &"interact", "rebinding onto a used key swaps it")
	check(settings.events_match(settings.get_binding(&"jump"), e_key), "jump now on E")
	check(settings.get_binding(&"interact").physical_keycode == KEY_SPACE, "interact took Space")
	check(settings.save(), "settings saved")

	settings.reset_to_defaults()
	check(settings.get_binding(&"jump").physical_keycode == KEY_SPACE, "reset restores default binding")
	settings.load_settings()
	check(absf(float(settings.get_value("audio", "music")) - 0.25) < 0.001, "music volume reloads")
	check(float(settings.get_value("controls", "fov")) == 90.0, "fov reloads")
	check(settings.get_binding(&"jump").physical_keycode == KEY_E, "binding reloads")
	check(settings.get_value("graphics", "preset") == settings.Preset.ULTRA, "preset reloads")

	# Old settings files: vsync bool and a single quality level carry over.
	var old_cfg := ConfigFile.new()
	old_cfg.set_value("display", "vsync", false)
	old_cfg.set_value("graphics", "quality", 1)
	old_cfg.set_value("graphics", "render_scale", 0.75)
	old_cfg.save(settings.PATH)
	settings.reset_to_defaults()
	settings.load_settings()
	check(settings.get_value("display", "vsync_mode") == settings.VsyncMode.OFF, "old vsync off carries over")
	check(settings.get_value("graphics", "preset") == settings.Preset.MEDIUM, "old quality maps to preset")
	check(settings.get_value("graphics", "upscaler") == settings.Upscaler.FSR2, "old render scale keeps FSR 2")
	settings.reset_to_defaults()

	# Splash: a key press skips the studio card to the advisory.
	change_scene_to_file(router.SPLASH_SCENE)
	await _frames(3)
	var splash = current_scene
	check(splash.current_card() == 0, "splash starts on studio card")
	splash.skip_card()
	await _seconds(0.4)
	check(splash.current_card() == 1, "skip moves to the advisory card")
	splash._finish()
	await _wait_for_scene(router.MENU_SCENE, 5.0)

	# Main menu Settings button opens the screen; Esc closes it.
	var menu = current_scene
	var btn: Button = menu.get_node("%SettingsButton")
	check(not btn.disabled, "Settings button enabled on main menu")
	btn.pressed.emit()
	await _frames(1)
	var screen = menu.get_node("%Settings")
	check(screen.visible, "settings screen opens from main menu")
	var music_slider: HSlider = screen.find_child("Music", true, false)
	check(music_slider != null, "music slider built")
	music_slider.value = 0.5
	check(absf(float(settings.get_value("audio", "music")) - 0.5) < 0.001, "slider changes the setting")
	screen.start_listening(&"sprint")
	check(screen.listening_action == &"sprint", "binding button waits for a key")
	var esc := InputEventKey.new()
	esc.physical_keycode = KEY_ESCAPE
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	root.push_input(esc)
	await _frames(1)
	check(screen.listening_action == &"" and screen.visible, "Esc cancels listening but keeps screen open")
	_press(&"ui_cancel")
	await _frames(1)
	check(not screen.visible, "Esc closes settings")

	# Pause menu Settings.
	router.start_new_game(0)
	await _wait_for_scene(router.game_scene(), 5.0)
	pause.open()
	await _frames(1)
	pause.get_node("%SettingsButton").pressed.emit()
	await _frames(1)
	var pscreen = pause.get_node("%Settings")
	check(pscreen.visible and not pause.get_node("%MainPanel").visible, "settings opens from pause menu")
	_press(&"pause")
	await _frames(2)
	check(pause.is_open and not pscreen.visible and pause.get_node("%MainPanel").visible,
		"Esc closes pause settings, menu stays open")
	pause.close()
	var player = get_first_node_in_group("player") if has_method("get_first_node_in_group") else null
	if player == null and get_nodes_in_group("player").size() > 0:
		player = get_nodes_in_group("player")[0]
	if player:
		settings.set_value("controls", "fov", 82.0)
		check(is_equal_approx(player.camera.fov, 82.0), "player camera follows the FOV setting")
		settings.set_value("graphics", "view_distance", 0)
		check(is_equal_approx(player.camera.far, settings.VIEW_DISTANCES[0].far), "camera far follows view distance")
	var streamers := get_nodes_in_group(settings.VIEW_DISTANCE_GROUP)
	if streamers.size() > 0:
		check(is_equal_approx(streamers[0].radius, settings.VIEW_DISTANCES[0].facades), "facade radius follows view distance")
	settings.set_value("graphics", "shadows", 0)
	await _frames(2)
	var lit := false
	for l in current_scene.find_children("*", "DirectionalLight3D", true, false):
		lit = lit or l.shadow_enabled
	check(not lit, "shadows off keeps the sun's shadow off")
	var env: Environment = current_scene.find_children("*", "WorldEnvironment", true, false)[0].environment
	settings.set_value("graphics", "fog", false)
	check(not env.fog_enabled, "fog toggle reaches the scene environment")
	var gscreen = pause.get_node("%Settings")
	check(gscreen.find_child("Upscaler", true, false) != null and gscreen.find_child("ViewDistance", true, false) != null,
		"graphics rows built")

	settings.reset_to_defaults()
	for s in saves.SLOT_COUNT:
		saves.delete_save(s)
	if backup.is_empty():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(settings.PATH))
	else:
		var f := FileAccess.open(settings.PATH, FileAccess.WRITE)
		f.store_string(backup)
	print("\n%s (%d failures)" % ["PASS" if _failures == 0 else "FAIL", _failures])
	quit(1 if _failures else 0)


func _press(action: StringName) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = true
	root.push_input(ev)
	var up := InputEventAction.new()
	up.action = action
	up.pressed = false
	root.push_input(up)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _seconds(s: float) -> void:
	await create_timer(s, true).timeout


func _wait_for_scene(path: String, timeout: float) -> void:
	var t := 0.0
	while t < timeout:
		await process_frame
		t += root.get_process_delta_time()
		if current_scene and current_scene.scene_file_path == path and not root.get_node("SceneRouter").is_busy():
			return


func check(cond: bool, label: String) -> void:
	if cond:
		print("  ok   ", label)
	else:
		_failures += 1
		printerr("  FAIL ", label)
