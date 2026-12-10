extends "res://tests/_base.gd"
## Headless test: solid street props (lantern posts, cobra-head poles, stop signs, street-name
## sign poles, dumpsters, mailboxes, chain-link lot fences, iron front fences) stop a walking
## player-sized capsule, and their colliders are batched per chunk.
## Run: godot --headless --path . -s res://tests/test_prop_collision.gd

## Loaded at run time: naming the class here would compile the world scripts before the
## autoloads exist, and the whole test would fail to load.
var _dresser: Script


func _initialize() -> void:
	await process_frame
	_dresser = load("res://scripts/world/street_dresser.gd")
	var level: Node = load("res://scenes/world/back_of_the_yards.tscn").instantiate()
	root.add_child(level)
	current_scene = level
	var map = level.get_node("Map")
	var player = level.get_node_or_null("Player")
	if player:
		player.process_mode = Node.PROCESS_MODE_DISABLED
	# build the facade cells around a few spots so front fences exist
	var fs = map.facade_streamer
	if fs:
		for key in fs._cells.keys():
			fs._build_cell(key)
	for i in 10:
		await physics_frame

	var kinds := {} ## label -> Array of [shape, global transform]
	var bodies := 0
	var shapes := 0
	for body: StaticBody3D in map.find_children("*Colliders_*", "StaticBody3D", true, false):
		bodies += 1
		check_group(body)
		for cs: CollisionShape3D in body.get_children():
			shapes += 1
			var lbl := _label(body.name, cs.shape)
			if not kinds.has(lbl):
				kinds[lbl] = []
			if kinds[lbl].size() < 12:
				kinds[lbl].append([cs.shape, cs.global_transform])
	print("  prop collider bodies %d, shapes %d" % [bodies, shapes])
	for k in kinds:
		print("  ", k, ": sampled ", kinds[k].size())
	check(bodies > 20 and shapes > 2000, "props have colliders batched per chunk (%d bodies, %d shapes)" % [bodies, shapes])
	for lbl in ["lantern", "stop sign", "cobra lamp", "dumpster", "mailbox", "lot fence", "front fence", "name sign", "stoop"]:
		check(kinds.has(lbl), "%s colliders exist" % lbl)

	var space: PhysicsDirectSpaceState3D = level.get_viewport().world_3d.direct_space_state
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.3
	capsule.height = 1.8
	for lbl in kinds:
		if lbl == "stoop":
			continue # a ramp: walked up, not blocked
		var blocked := 0
		var tried := 0
		for item: Array in kinds[lbl]:
			var xf: Transform3D = item[1]
			# walk at the prop from 1.5 m away, across a wall's face or straight at a post
			var dir := xf.basis.z.normalized() if item[0] is BoxShape3D else Vector3.RIGHT
			dir.y = 0.0
			dir = dir.normalized()
			var gy: float = map.ground_height(xf.origin.x, xf.origin.z)
			var start := Vector3(xf.origin.x, gy + 1.0, xf.origin.z) - dir * 1.5
			var q := PhysicsShapeQueryParameters3D.new()
			q.shape = capsule
			q.transform = Transform3D(Basis.IDENTITY, start)
			if not space.intersect_shape(q, 1).is_empty():
				continue # starting spot already inside something (a wall, another prop)
			q.motion = dir * 3.0
			var r := space.cast_motion(q)
			tried += 1
			if not r.is_empty() and r[0] < 0.95:
				blocked += 1
		check(tried > 0 and blocked == tried, "%s stops the player (%d of %d)" % [lbl, blocked, tried])
	# a stoop ramp is gentle enough to walk up
	if kinds.has("stoop"):
		var xf: Transform3D = kinds.stoop[0][1]
		check(xf.basis.y.normalized().angle_to(Vector3.UP) < deg_to_rad(45.0), "stoop ramp is walkable (%.0f deg)" % rad_to_deg(xf.basis.y.normalized().angle_to(Vector3.UP)))
	finish()


func _label(body_name: String, shape: Shape3D) -> String:
	if body_name.begins_with("LotFence"):
		return "lot fence"
	if body_name.begins_with("FenceColliders"):
		if shape is BoxShape3D and is_equal_approx((shape as BoxShape3D).size.y, 0.3):
			return "stoop"
		return "front fence"
	if body_name.begins_with("SignColliders"):
		return "name sign"
	if shape is CylinderShape3D:
		var r: float = (shape as CylinderShape3D).radius
		for piece in _dresser.PIECE_POST:
			if is_equal_approx(r, _dresser.PIECE_POST[piece][0]):
				return {"Lantern": "lantern", "StopSign": "stop sign", "StreetLamp": "cobra lamp"}[piece]
	if shape is BoxShape3D:
		var s: Vector3 = (shape as BoxShape3D).size
		if s.is_equal_approx(_dresser.PROP_BOX.Dumpster):
			return "dumpster"
		if s.is_equal_approx(_dresser.PROP_BOX.Mailbox):
			return "mailbox"
	return "other"


func check_group(body: Node) -> void:
	if not body.is_in_group(&"camera_ignore"):
		_failures += 1
		print("FAIL %s is not in camera_ignore" % body.name)
