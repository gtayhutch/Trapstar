class_name Player
extends CharacterBody3D
## The player: first- or third-person controller with a look-at interaction ray.
## Carries the chosen character (PlayerProfile). In first person the body is drawn without its
## head under the camera (Settings controls/show_body) and a full copy casts the shadow; in
## third person the full body is drawn and turns toward where it moves, with an
## over-the-shoulder camera that pulls in when a wall is behind it. V switches views.

signal prompt_changed(text: String)
signal view_changed(third_person: bool)

@export var walk_speed := 4.5
@export var sprint_speed := 7.0
## Speed while holding the walk key (Left Alt).
@export var stroll_speed := 1.6
@export var jump_velocity := 4.2
@export var mouse_sensitivity := 0.0025
@export var interact_distance := 2.6
## Metres walked between footstep sounds.
@export var step_length := 2.0

@export_group("Third person")
## Camera offset from the head pivot: x to the shoulder side, y up. Distance comes from Settings.
@export var shoulder_offset := Vector2(0.55, 0.12)
## Radius of the sphere the camera sweeps for walls.
@export var camera_radius := 0.22
## How fast the body turns toward its movement (rad/s-ish, exponential).
@export var turn_rate := 11.0
## Follow smoothing of the camera pivot (higher follows tighter).
@export var follow_rate := Vector2(22.0, 12.0)
## Seconds to blend between first and third person.
@export var switch_time := 0.3

## How far behind the camera the headless first-person body keeps its neck (m).
const FP_BODY_BACK := 0.2

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var ray: RayCast3D = $Head/Camera3D/InteractRay

var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)
## When true, movement and look are disabled (for example while a menu is open).
var input_locked := false
## True in third-person view.
var third_person := false

var _look_scale := 1.0
var _invert_y := false
var _current_target: Node = null
var _last_prompt := ""
var _step_travel := 0.0
## Full body: casts the shadow in first person, drawn in third person.
var _body: PlayerModel
## Headless body drawn under the first-person camera.
var _fp_body: PlayerModel
var _show_fp_body := true
var _shoulder_side := 1.0
var _camera_distance := 2.8
## 0 = first person, 1 = third person; eases between them on a switch.
var _view_blend := 0.0
## World yaw the body faces (third person turns it toward movement).
var _body_yaw := 0.0
var _gait := 0.0
var _stairs := 0.0
var _climb_time := 0.0
var _pivot := Vector3.ZERO
## Fraction of the full camera distance that's free of walls (eases back out).
var _arm := 1.0
var _cam_shape := SphereShape3D.new()
## Physics positions before and after the last step, to draw the third-person view smoothly
## between steps on high refresh monitors.
var _prev_pos := Vector3.ZERO
var _face := 0.0


func _ready() -> void:
	add_to_group("player")
	ray.target_position = Vector3(0, 0, -interact_distance)
	ray.add_exception(self)
	# Look-at targets are world props and people (customers, Dre, clerks).
	ray.collision_mask = PhysicsLayers.WORLD | PhysicsLayers.NPCS | PhysicsLayers.VEHICLES | PhysicsLayers.INTERACT
	_cam_shape.radius = camera_radius
	_apply_settings()
	Settings.changed.connect(_on_settings_changed)
	capture_mouse()
	_body = _make_body("Body", false)
	_body_yaw = rotation.y
	_face = rotation.y
	_prev_pos = global_position
	third_person = int(Settings.get_value("controls", "camera_view")) == Settings.CameraView.THIRD_PERSON
	_view_blend = 1.0 if third_person else 0.0
	_pivot = head.global_position
	_refresh_bodies()
	PlayerProfile.profile_changed.connect(_on_profile_changed)


func _make_body(node_name: String, headless: bool) -> PlayerModel:
	var b := PlayerModel.new()
	b.name = node_name
	b.locomotion = true
	b.hide_head = headless
	b.character_id = PlayerProfile.character_id
	b.outfit = PlayerProfile.outfit
	b.top_level = true  # turns on its own, not with the look yaw
	add_child(b)
	b.global_transform = Transform3D(Basis(Vector3.UP, rotation.y + PI), global_position)
	return b


func _on_profile_changed() -> void:
	for b: PlayerModel in [_body, _fp_body]:
		if b and (b.character_id != PlayerProfile.character_id or b.outfit != PlayerProfile.outfit):
			b.show_outfit(PlayerProfile.character_id, PlayerProfile.outfit)


func _on_settings_changed(section: String, key: String, _value: Variant) -> void:
	if section != "controls":
		return
	_apply_settings()
	if key == "camera_view":
		var want := int(Settings.get_value("controls", "camera_view")) == Settings.CameraView.THIRD_PERSON
		if want != third_person:
			set_third_person(want)
	elif key == "show_body":
		_refresh_bodies()


func _apply_settings() -> void:
	_look_scale = float(Settings.get_value("controls", "mouse_sensitivity"))
	_invert_y = bool(Settings.get_value("controls", "invert_y"))
	camera.fov = float(Settings.get_value("controls", "fov"))
	_show_fp_body = bool(Settings.get_value("controls", "show_body"))
	_shoulder_side = -1.0 if int(Settings.get_value("controls", "shoulder")) == 0 else 1.0
	_camera_distance = float(Settings.get_value("controls", "camera_distance"))


## Switches between first and third person (eased over switch_time). Saved as the
## controls/camera_view setting so the choice sticks.
func set_third_person(on: bool) -> void:
	if on == third_person:
		return
	third_person = on
	if on:
		_body_yaw = rotation.y
		_pivot = head.global_position
		_arm = 0.0
		# Third person allows less look-up/down than first person.
		head.rotation.x = clampf(head.rotation.x, deg_to_rad(-70.0), deg_to_rad(55.0))
	var view := Settings.CameraView.THIRD_PERSON if on else Settings.CameraView.FIRST_PERSON
	if int(Settings.get_value("controls", "camera_view")) != view:
		Settings.set_value("controls", "camera_view", view)
		Settings.save()
	_refresh_bodies()
	view_changed.emit(on)


## Moves the player somewhere new (home, a platform, a loaded save) without the
## third-person camera sweeping across the city to catch up.
func teleport(pos: Vector3, yaw: float = rotation.y) -> void:
	global_position = pos
	rotation.y = yaw
	velocity = Vector3.ZERO
	_prev_pos = pos
	_body_yaw = yaw
	_face = yaw
	_pivot = head.global_position
	_arm = 0.0
	_place_bodies(pos)
	if camera.top_level:
		_update_camera(0.0, pos + head.position)


## Moves the player with something they stand in (a train car): the camera pivot and
## the smoothing positions move too, so the third-person view doesn't trail behind.
func carry(to: Vector3, turn := 0.0) -> void:
	var shift := to - global_position
	global_position = to
	_prev_pos += shift
	_pivot += shift
	if turn != 0.0:
		rotate_y(turn)
		_body_yaw += turn
		_face += turn


func toggle_view() -> void:
	set_third_person(not third_person)


## Which bodies exist and how they draw, for the current view.
func _refresh_bodies() -> void:
	var fp_drawn := _view_blend < 0.5
	var want_fp := fp_drawn and _show_fp_body
	if want_fp and _fp_body == null:
		_fp_body = _make_body("FirstPersonBody", true)
	elif not want_fp and _fp_body != null:
		_fp_body.queue_free()
		_fp_body = null
	if _body:
		var shadow := fp_drawn or _camera_too_close()
		if _body.shadow_only != shadow:
			_body.shadow_only = shadow


func _camera_too_close() -> bool:
	return _view_blend > 0.5 and camera.global_position.distance_to(_pivot) < 0.75


func capture_mouse() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func release_mouse() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func set_input_locked(locked: bool) -> void:
	input_locked = locked
	if locked:
		release_mouse()
	else:
		capture_mouse()


func _unhandled_input(event: InputEvent) -> void:
	if input_locked:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var sens := mouse_sensitivity * _look_scale
		rotate_y(-event.relative.x * sens)
		head.rotate_x(-event.relative.y * sens * (-1.0 if _invert_y else 1.0))
		var lo := -70.0 if third_person else -85.0
		var hi := 55.0 if third_person else 85.0
		head.rotation.x = clampf(head.rotation.x, deg_to_rad(lo), deg_to_rad(hi))
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		capture_mouse()
	elif event.is_action_pressed("pause"):
		release_mouse()
	elif event.is_action_pressed("toggle_view"):
		toggle_view()
	elif event.is_action_pressed("interact"):
		if _current_target != null and is_instance_valid(_current_target):
			_current_target.interact(self)
			_refresh_prompt(true)


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= gravity * delta

	var move := Vector2.ZERO
	if not input_locked:
		move = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		if Input.is_action_just_pressed("jump") and is_on_floor():
			velocity.y = jump_velocity

	var strolling := not input_locked and Input.is_action_pressed("walk")
	var sprinting := not input_locked and not strolling and move != Vector2.ZERO \
		and Input.is_action_pressed("sprint") and Needs.can_sprint()
	Needs.exerting = sprinting
	var base := stroll_speed if strolling else (sprint_speed if sprinting else walk_speed)
	var speed := base * Needs.speed_multiplier()
	var dir := (transform.basis * Vector3(move.x, 0, move.y)).normalized()
	velocity.x = dir.x * speed
	velocity.z = dir.z * speed
	var y_before := global_position.y
	_prev_pos = global_position
	move_and_slide()
	_update_footsteps(delta)
	_update_body(delta, move, strolling, sprinting, global_position.y - y_before)

	_update_target()


## Turns and animates the bodies: gait blends idle/walk/run, stairs fade in when climbing.
func _update_body(delta: float, move: Vector2, strolling: bool, sprinting: bool, climb: float) -> void:
	if _body == null:
		return
	var horizontal := Vector2(velocity.x, velocity.z).length()
	var target_gait := 0.0
	if horizontal > 0.3:
		target_gait = 1.0 if strolling else 2.0
	_gait = move_toward(_gait, target_gait, delta * 4.0)
	# Only a steady climb (stairs, a ramp) counts: a single curb step is over in a
	# frame or two and shouldn't flash the stairs clip.
	var rising := is_on_floor() and horizontal > 0.5 and climb / maxf(delta, 0.001) > 0.6
	_climb_time = _climb_time + delta if rising else maxf(_climb_time - delta * 2.0, 0.0)
	var climbing := _climb_time > 0.2
	_stairs = move_toward(_stairs, 1.0 if climbing else 0.0, delta * 5.0)

	var ground_speed := horizontal
	var face := rotation.y
	if third_person:
		# Turn toward the direction of travel; stand still facing where we last went.
		if horizontal > 0.3:
			var target := atan2(-velocity.x, -velocity.z)
			_body_yaw = lerp_angle(_body_yaw, target, 1.0 - exp(-turn_rate * delta))
		face = _body_yaw
	elif move != Vector2.ZERO:
		# First person: legs angle toward strafes (up to 60 degrees) and backpedal backwards.
		var local := Vector2(move.x, move.y)
		if local.y > 0.1:
			local = -local
			ground_speed = -horizontal
		var lean := clampf(atan2(-local.x, -local.y), deg_to_rad(-60), deg_to_rad(60))
		_body_yaw = lerp_angle(_body_yaw, rotation.y + lean, 1.0 - exp(-turn_rate * delta))
		face = _body_yaw
	else:
		_body_yaw = lerp_angle(_body_yaw, rotation.y, 1.0 - exp(-turn_rate * delta))
		face = _body_yaw

	for b: PlayerModel in [_body, _fp_body]:
		if b:
			b.set_locomotion(_gait, ground_speed, _stairs)
	_face = face


## Feet position drawn this frame: the physics position in first person (the camera is locked
## to it), interpolated between physics steps in third person.
func _draw_feet() -> Vector3:
	var t := smoothstep(0.0, 1.0, _view_blend)
	if t <= 0.0:
		return global_position
	var smooth := _prev_pos.lerp(global_position, Engine.get_physics_interpolation_fraction())
	return global_position.lerp(smooth, t)


## Puts the bodies at the player's feet. The headless first-person body sits a little behind
## the camera so looking down shows the chest and legs, not the inside of the neck.
func _place_bodies(feet: Vector3) -> void:
	if _body == null:
		return
	var basis := Basis(Vector3.UP, _face + PI)
	_body.global_transform = Transform3D(basis, feet)
	if _fp_body:
		# Keep the neck a fixed distance behind the camera, so leaning clips (run) never bring
		# the shoulders in front of it. Uses last frame's pose; one frame late is invisible.
		var back := Basis(Vector3.UP, rotation.y) * Vector3(0, 0, FP_BODY_BACK)
		var shift := Vector3.ZERO
		var neck := _fp_body.bone_offset(&"mixamorig_Neck")
		if neck != Vector3.INF:
			shift = basis * neck
			shift.y = 0.0
		_fp_body.global_transform = Transform3D(basis, feet + back - shift)


func _process(delta: float) -> void:
	var goal := 1.0 if third_person else 0.0
	if _view_blend != goal:
		_view_blend = move_toward(_view_blend, goal, delta / maxf(switch_time, 0.01))
		_refresh_bodies()
	var feet := _draw_feet()
	_place_bodies(feet)
	_update_camera(delta, feet + head.position)
	if _body and _view_blend > 0.5:
		var shadow := _camera_too_close()
		if _body.shadow_only != shadow:
			_body.shadow_only = shadow


## First person: the camera sits in the head. Third person: it rides behind the shoulder on a
## smoothed pivot and sweeps a sphere back from the head so walls push it in, never through.
func _update_camera(delta: float, target: Vector3) -> void:
	var t := smoothstep(0.0, 1.0, _view_blend)
	if t <= 0.0:
		camera.top_level = false
		camera.transform = Transform3D.IDENTITY
		_pivot = head.global_position
		return
	camera.top_level = true
	var kh := 1.0 - exp(-follow_rate.x * delta)
	var kv := 1.0 - exp(-follow_rate.y * delta)
	_pivot = Vector3(lerpf(_pivot.x, target.x, kh), lerpf(_pivot.y, target.y, kv), lerpf(_pivot.z, target.z, kh))
	var pivot := target.lerp(_pivot, t)
	var look := head.global_basis.orthonormalized()
	var offset := look * Vector3(shoulder_offset.x * _shoulder_side, shoulder_offset.y, _camera_distance) * t
	var free := _free_fraction(pivot, offset)
	# Snap in when a wall comes between, ease back out when it clears.
	_arm = free if free < _arm else move_toward(_arm, free, delta * 2.5)
	camera.global_transform = Transform3D(look, pivot + offset * _arm)


## How much of pivot -> pivot + offset the camera sphere can travel before it hits the world.
## People (pedestrians, customers) don't block the camera.
func _free_fraction(from: Vector3, offset: Vector3) -> float:
	if not is_inside_tree() or offset.length_squared() < 0.0001:
		return 1.0
	var space := get_world_3d().direct_space_state
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _cam_shape
	q.transform = Transform3D(Basis.IDENTITY, from)
	q.motion = offset
	# Walls and cars stop the camera; people and walk-through things (an open gate) don't.
	q.collision_mask = PhysicsLayers.WORLD | PhysicsLayers.VEHICLES
	var exclude: Array[RID] = [get_rid()]
	var last := 1.0
	for i in 4:
		q.exclude = exclude
		var r := space.cast_motion(q)
		if r.is_empty() or r[1] >= 1.0:
			return 1.0
		last = r[0]
		var probe := PhysicsShapeQueryParameters3D.new()
		probe.shape = _cam_shape
		probe.collision_mask = q.collision_mask
		probe.exclude = exclude
		probe.transform = Transform3D(Basis.IDENTITY, from + offset * r[1])
		var hits := space.intersect_shape(probe, 8)
		var blocked := hits.is_empty()
		for h in hits:
			var c: Object = h.collider
			if c is CharacterBody3D or (c is Node and (c as Node).is_in_group(&"camera_ignore")):
				exclude.append(h.rid)
			else:
				blocked = true
		if blocked:
			return r[0]
	# Still hitting people after four tries: stop at the last hit rather than clip through.
	return last


func _update_footsteps(delta: float) -> void:
	if not is_on_floor():
		return
	var horizontal := Vector2(velocity.x, velocity.z).length()
	if horizontal < 0.5:
		_step_travel = step_length * 0.6
		return
	_step_travel += horizontal * delta
	if _step_travel >= step_length:
		_step_travel = 0.0
		Sfx.play_at(self, Sfx.FOOTSTEPS.pick_random(), -8.0)  # positional, with pitch jitter


func _update_target() -> void:
	var target: Node = null
	if not input_locked:
		var collider: Object = _third_person_look() if camera.top_level else _first_person_look()
		if collider:
			target = InteractionTarget.resolve(collider)
	if target != _current_target:
		_current_target = target
	_refresh_prompt()


func _first_person_look() -> Object:
	ray.target_position = Vector3(0, 0, -interact_distance)
	ray.force_raycast_update()  # the camera moved this frame; don't act on last frame's hit
	return ray.get_collider() if ray.is_colliding() else null


## In third person, look along the camera's line of sight but start level with the
## player's head, so a wall or a crate between the camera and the player doesn't block
## what the player is facing.
func _third_person_look() -> Object:
	var fwd := -camera.global_basis.z
	var origin := camera.global_position + fwd * maxf((head.global_position - camera.global_position).dot(fwd), 0.0)
	var q := PhysicsRayQueryParameters3D.create(origin, origin + fwd * interact_distance, ray.collision_mask, [get_rid()])
	q.collide_with_areas = ray.collide_with_areas
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit.collider if not hit.is_empty() else null


func _refresh_prompt(force := false) -> void:
	var text := ""
	if _current_target != null and is_instance_valid(_current_target):
		text = _current_target.get_prompt(self)
	if force or text != _last_prompt:
		_last_prompt = text
		prompt_changed.emit(text)
