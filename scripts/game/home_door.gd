class_name HomeDoor
extends Node3D
## The player's front door. Interact to go inside and sleep (see Needs).
##
## The city buildings come from map data, so the door finds its own wall: once
## physics is up it casts left and right of where it starts and moves onto the
## nearest building face, turned to face the street. A small stoop covers any
## gap between the collision footprint and the drawn wall.

## How far to look for a wall, in meters, on each side.
@export var search_distance := 25.0

var _built := false


func _ready() -> void:
	_build()
	_find_wall.call_deferred()


func get_prompt(_player: Node) -> String:
	if not Needs.can_sleep():
		return "Home. Not tired yet (sleep %d)" % roundi(Needs.sleep)
	if Needs.is_bedtime():
		return "[E] Go to bed (until %s)" % _wake_label()
	return "[E] Take a nap (%s)" % _duration_label(Needs.planned_sleep_minutes())


func interact(_player: Node) -> void:
	if not Needs.can_sleep():
		Sfx.play_ui(self, Sfx.ERROR, -12.0)
		SliceUtil.toast(get_tree(), "You're not tired yet. Come back when your sleep bar is lower.")
		return
	var ui := get_node_or_null("/root/GameUI")
	if ui and ui.needs:
		ui.needs.sleep_at_home()
	else:
		Needs.sleep_now()


func _wake_label() -> String:
	var h: int = GameClock.config.wake_hour
	return "%d %s" % [12 if h % 12 == 0 else h % 12, "AM" if h < 12 else "PM"]


func _duration_label(minutes: int) -> String:
	var h := minutes / 60
	var m := minutes % 60
	if h == 0:
		return "%d min" % m
	return "%dh %02dm" % [h, m] if m else "%d hours" % h


func _find_wall() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	if not is_inside_tree():
		return  # the level was left before the colliders were ready
	var space := get_world_3d().direct_space_state
	var origin := global_position + Vector3.UP * 1.2
	var skip: Array[RID] = [$Body.get_rid()]
	for p in get_tree().get_nodes_in_group("player"):
		if p is CollisionObject3D:
			skip.append(p.get_rid())
	var best := {}
	var best_d := INF
	for dir in [global_basis.x, -global_basis.x]:
		var q := PhysicsRayQueryParameters3D.create(origin, origin + dir * search_distance)
		q.collide_with_areas = false
		q.collision_mask = PhysicsLayers.WORLD  # walls, not a passing car or person
		q.exclude = skip
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			continue
		var d := origin.distance_to(hit.position)
		if d < best_d and absf(hit.normal.y) < 0.3:
			best_d = d
			best = hit
	if best.is_empty():
		return
	var n: Vector3 = best.normal
	n.y = 0.0
	n = n.normalized()
	var p: Vector3 = best.position
	# Floor height a step out from the wall (straight down the wall face could hit a cornice).
	var out := p + n * 0.8
	var fq := PhysicsRayQueryParameters3D.create(Vector3(out.x, origin.y + 3.0, out.z), Vector3(out.x, origin.y - 10.0, out.z))
	fq.collision_mask = PhysicsLayers.WORLD
	fq.exclude = skip
	var floor_hit := space.intersect_ray(fq)
	var y: float = floor_hit.position.y if not floor_hit.is_empty() else global_position.y
	global_position = Vector3(p.x, y, p.z)
	look_at(global_position - n, Vector3.UP)  # -Z into the wall, so the door's front (+Z) faces out.


func _build() -> void:
	if _built:
		return
	_built = true
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.32, 0.17, 0.1)
	wood.roughness = 0.7
	var frame_mat := StandardMaterial3D.new()
	frame_mat.albedo_color = Color(0.66, 0.64, 0.55)
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.55, 0.53, 0.5)
	stone.roughness = 0.95
	var brass := StandardMaterial3D.new()
	brass.albedo_color = Color(0.8, 0.65, 0.3)
	brass.metallic = 0.8
	brass.roughness = 0.35
	# Door faces +Z, its back against the wall at z = 0.
	_box("Frame", Vector3(1.3, 2.35, 0.12), Vector3(0, 1.175 + 0.2, 0.06), frame_mat)
	_box("Door", Vector3(1.05, 2.15, 0.08), Vector3(0, 1.075 + 0.2, 0.14), wood)
	_box("PanelTop", Vector3(0.8, 0.7, 0.03), Vector3(0, 1.75 + 0.2, 0.19), wood)
	_box("PanelLow", Vector3(0.8, 0.8, 0.03), Vector3(0, 0.65 + 0.2, 0.19), wood)
	_box("Knob", Vector3(0.07, 0.07, 0.07), Vector3(0.38, 1.05 + 0.2, 0.22), brass)
	_box("Stoop", Vector3(1.8, 0.2, 1.1), Vector3(0, 0.1, 0.35), stone)
	_box("Step", Vector3(1.8, 0.1, 0.4), Vector3(0, 0.05, 1.1), stone)
	var sign := Label3D.new()
	sign.text = "HOME"
	sign.font_size = 48
	sign.pixel_size = 0.004
	sign.modulate = Color(0.96, 0.66, 0.22)
	sign.outline_size = 8
	sign.position = Vector3(0, 2.75, 0.2)
	add_child(sign)
	var light := OmniLight3D.new()
	light.name = "PorchLight"
	light.position = Vector3(0, 2.7, 0.5)
	light.light_color = Color(1.0, 0.8, 0.55)
	light.light_energy = 1.2
	light.omni_range = 5.0
	light.add_to_group(&"night_lights")
	add_child(light)
	var body := StaticBody3D.new()
	body.name = "Body"
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.3, 2.4, 0.3)
	shape.shape = box
	shape.position = Vector3(0, 1.4, 0.15)
	body.add_child(shape)
	add_child(body)


func _box(n: String, size: Vector3, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.name = n
	var m := BoxMesh.new()
	m.size = size
	mi.mesh = m
	mi.material_override = mat
	mi.position = pos
	add_child(mi)
