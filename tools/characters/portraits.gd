extends SceneTree
## Renders a card portrait (head and shoulders, transparent background) of each unlocked
## character in its first outfit to res://assets/characters/portraits/<id>.png.
## Needs a real renderer (not --headless):
##   godot --path . -s res://tools/characters/portraits.gd
## A hand-made portrait can replace the file at any time.

const SIZE := Vector2i(276, 368)


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("portraits.gd needs a renderer: run it without --headless")
		quit(1)
		return
	await process_frame
	for id in PlayerCharacters.unlocked_ids():
		var vp := SubViewport.new()
		vp.size = SIZE
		vp.transparent_bg = true
		vp.own_world_3d = true
		vp.msaa_3d = Viewport.MSAA_4X
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(vp)
		var env := WorldEnvironment.new()
		env.environment = Environment.new()
		env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.environment.ambient_light_color = Color(0.55, 0.55, 0.6)
		env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
		vp.add_child(env)
		var key := DirectionalLight3D.new()
		key.light_color = Color(1, 0.86, 0.68)
		key.light_energy = 1.4
		key.rotation_degrees = Vector3(-30, 35, 0)
		vp.add_child(key)
		var rim := DirectionalLight3D.new()
		rim.light_color = Color(0.55, 0.7, 1)
		rim.light_energy = 0.8
		rim.rotation_degrees = Vector3(-20, 160, 0)
		vp.add_child(rim)
		var body := PlayerModel.new()
		body.character_id = id
		body.start_clip = &"idle"
		body.rotation_degrees.y = 12
		vp.add_child(body)
		await process_frame
		# Frame on this rig's head, so short and tall characters both fill the card.
		var head: Vector3 = body.bone_offset(&"mixamorig_Head")
		var eye_y := head.y + 0.05 if head != Vector3.INF else 1.52
		var cam := Camera3D.new()
		cam.fov = 24
		cam.position = Vector3(0, eye_y, 2.0)
		cam.rotation_degrees.x = 0
		vp.add_child(cam)
		cam.current = true
		await create_timer(1.0).timeout
		await RenderingServer.frame_post_draw
		var img := vp.get_texture().get_image()
		var path := "res://assets/characters/portraits/%s.png" % id
		img.save_png(path)
		print("saved ", path)
		vp.queue_free()
	quit()
