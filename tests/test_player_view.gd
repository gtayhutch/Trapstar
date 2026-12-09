extends SceneTree
## Headless test for the player body and the first / third-person camera.
## Run: godot --headless --path . -s res://tests/test_player_view.gd

var _failures := 0


func _initialize() -> void:
	await process_frame
	var saves = root.get_node("SaveManager")
	var settings = root.get_node("Settings")
	saves.autosave_slot = -1
	saves.new_game(3)
	var backup := FileAccess.get_file_as_string(settings.PATH) if FileAccess.file_exists(settings.PATH) else ""
	settings.set_value("controls", "camera_view", 0)
	settings.set_value("controls", "show_body", true)

	var level: Node = load("res://scenes/slice/slice.tscn").instantiate()
	root.add_child(level)
	current_scene = level
	await process_frame
	await process_frame
	var player = level.get_node("Player")

	# First person: the full body only casts the shadow, a headless body is drawn.
	var body = player.get_node("Body")
	check(body != null and body.has_locomotion(), "body uses the locomotion tree")
	check(body.shadow_only, "first person: full body is shadow only")
	var fp = player.get_node_or_null("FirstPersonBody")
	check(fp != null and fp.hide_head, "first person: headless body drawn")
	check(fp.model.find_children("HeadHider", "", true, false).size() == 1, "head hider on the first-person skeleton")
	check(not player.camera.top_level and player.camera.position.is_zero_approx(), "first person camera in the head")

	settings.set_value("controls", "show_body", false)
	await process_frame
	check(player.get_node_or_null("FirstPersonBody") == null or player.get_node("FirstPersonBody").is_queued_for_deletion(),
		"show body off removes the first-person body")
	settings.set_value("controls", "show_body", true)

	# Third person via the toggle action.
	var ev := InputEventAction.new()
	ev.action = &"toggle_view"
	ev.pressed = true
	player._unhandled_input(ev)
	check(player.third_person, "V switches to third person")
	check(int(settings.get_value("controls", "camera_view")) == 1, "view saved to settings")
	for i in 40:
		await process_frame
	check(not body.shadow_only, "third person: body drawn")
	check(player.get_node_or_null("FirstPersonBody") == null, "third person: no headless body")
	var head_pos: Vector3 = player.head.global_position
	var cam_pos: Vector3 = player.camera.global_position
	var back: Vector3 = player.global_basis.z
	print("  camera offset ", cam_pos - head_pos)
	check((cam_pos - head_pos).dot(back) > 1.0, "third person camera sits behind the player")
	check(player.global_basis.x.dot(cam_pos - head_pos) > 0.2, "camera over the right shoulder")

	# Wall behind: the camera pulls in instead of going through it.
	var wall := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(6, 4, 0.3)
	cs.shape = box
	wall.add_child(cs)
	level.add_child(wall)
	wall.global_transform = Transform3D(player.global_basis, head_pos + back * 1.2)
	await physics_frame
	await physics_frame
	for i in 5:
		await process_frame
	var pulled: float = (player.camera.global_position - head_pos).dot(back)
	print("  camera distance with wall ", pulled)
	check(pulled < 1.2 - 0.15, "wall pulls the camera in front of it")
	wall.queue_free()

	# Locomotion: moving forward runs the body toward the move direction.
	Input.action_press("move_left")
	for i in 40:
		await physics_frame
	Input.action_release("move_left")
	await process_frame
	var left: Vector3 = -player.global_basis.x
	print("  gait ", player._gait)
	check(player._gait > 1.5, "gait reaches run while moving")
	check(body.global_basis.z.dot(left) > 0.8, "body turns toward its movement (models face +Z)")

	# Back to first person.
	player.toggle_view()
	for i in 300:
		await process_frame
		if player._view_blend <= 0.0:
			break
	check(not player.camera.top_level, "back in first person")
	check(body.shadow_only, "first person again: full body shadow only")

	if backup != "":
		var f := FileAccess.open(settings.PATH, FileAccess.WRITE)
		f.store_string(backup)
	print("player view tests: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(1 if _failures else 0)


func check(cond: bool, label: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + label)
	if not cond:
		_failures += 1
