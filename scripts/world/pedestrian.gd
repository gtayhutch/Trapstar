class_name Pedestrian
extends AnimatableBody3D
## One person on the sidewalk, driven by PedestrianSystem. Walks lane points, keeps to the
## right, turns at corners, sometimes stops for a moment, and waits when the player or
## someone else is in the way. Some stand around (loiter) by the building line for a while
## before they move on. Pooled: park() hides it, spawn() puts it back on a lane.

const TURN_CHANCE := 0.35 ## chance to turn onto a linked lane at a corner
const PAUSE_CHANCE := 0.015 ## chance per lane point to stop for a few seconds
const LOITER_CHANCE := 0.15 ## share of people who spawn standing around

var system: PedestrianSystem
var collide := true
var lane := 0
var k := 0 ## index of the lane point we are walking to
var dir := 1
var speed := 1.3
var wait := 0.0
var lod_phase := 0
var _model: CrowdCharacter
var _anim: AnimationPlayer
var _skip_link := false
var _slow := 1.0
var _blocked := 0.0
var _lod_accum := 0.0
var _lod := false
var _rng: RandomNumberGenerator
var _shape: CollisionShape3D


func _ready() -> void:
	sync_to_physics = false
	collision_layer = PhysicsLayers.NPCS
	collision_mask = 0
	_shape = CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.75
	_shape.shape = cap
	_shape.position.y = 0.875
	add_child(_shape)
	_model = CrowdCharacter.new()
	_model.name = "Look"
	_model.randomize_look(system._rng)
	add_child(_model)
	_anim = _model.animation_player()
	lod_phase = get_index() % PedestrianSystem.LOD_FRAMES


func flat_pos() -> Vector2:
	return Vector2(position.x, position.z)


func park() -> void:
	visible = false
	process_mode = Node.PROCESS_MODE_DISABLED
	if _shape:
		_shape.disabled = true
	position = Vector3(0, -500, 0)


func spawn(p_lane: int, p_index: int, rng: RandomNumberGenerator) -> void:
	_rng = rng
	lane = p_lane
	var pts: PackedVector3Array = system.lanes[lane].p
	k = p_index
	dir = 1 if rng.randf() < 0.5 else -1
	if k + dir < 0 or k + dir >= pts.size():
		dir = -dir
	speed = rng.randf_range(1.05, 1.5)
	_slow = 1.0
	_blocked = 0.0
	_skip_link = true
	_model.randomize_look(rng)
	_anim = _model.animation_player()
	_lod = false
	if _anim:
		# A rig reused from a far-away pedestrian may still be on manual (LOD) updates.
		_anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
	visible = true
	process_mode = Node.PROCESS_MODE_INHERIT
	_shape.disabled = not collide
	var room: Vector2 = system.room_at(lane, k)
	if rng.randf() < LOITER_CHANCE and room.x > 0.6:
		# stand by the building line, facing the street (not inside a narrow sidewalk's wall)
		var o: Vector2 = system.lanes[lane].o[k]
		position = pts[k] + Vector3(o.x, 0, o.y) * minf(1.1, room.x - 0.4)
		_face(Vector2(-o.x, -o.y))
		wait = rng.randf_range(10.0, 45.0)
	else:
		position = _target()
		_advance()
		wait = 0.0
	_play(&"idle" if wait > 0.0 else &"walk")


## Looks around: slows behind people, waits for the player. Called a few times a second.
func sense(others: Array[Pedestrian], player: Node3D) -> void:
	_slow = 1.0
	var fwd := -global_basis.z
	var f2 := Vector2(fwd.x, fwd.z).normalized()
	var me := flat_pos()
	if player != null:
		var to := Vector2(player.global_position.x, player.global_position.z) - me
		var d := to.length()
		if d < 1.6 and d > 0.01 and f2.dot(to / d) > 0.3:
			_slow = 0.0
	if _slow > 0.0:
		for o in others:
			if o == self:
				continue
			var to := o.flat_pos() - me
			var d := to.length()
			if d < 1.1 and d > 0.01 and f2.dot(to / d) > 0.75:
				_slow = 0.0 if o.wait > 0.0 else 0.4
				break


func step(delta: float, lod: bool, lod_tick: bool) -> void:
	_set_lod(lod, delta, lod_tick)
	if wait > 0.0:
		wait -= delta
		_play(&"idle")
		return
	if _slow <= 0.0:
		_blocked += delta
		_play(&"idle")
		if _blocked > 3.0:
			# give up and walk the other way
			_blocked = 0.0
			dir = -dir
			_skip_link = true
			_advance()
		return
	_blocked = 0.0
	var tgt := _target()
	var to := tgt - position
	var dist := to.length()
	var move := speed * _slow * delta
	if dist <= move + 0.05:
		position = tgt
		_arrive()
	else:
		position += to / dist * move
	if Vector2(to.x, to.z).length() > 0.05:
		_face(Vector2(to.x, to.z), delta)
	_play(&"walk")
	if _anim:
		_anim.speed_scale = speed * _slow / _model.walk_anim_speed


## Current lane point shifted to the right of the walking direction.
func _target() -> Vector3:
	var pts: PackedVector3Array = system.lanes[lane].p
	var p := pts[k]
	var prev_i := clampi(k - dir, 0, pts.size() - 1)
	var f := Vector2(p.x - pts[prev_i].x, p.z - pts[prev_i].z)
	if prev_i == k:
		var next_i := clampi(k + dir, 0, pts.size() - 1)
		f = Vector2(pts[next_i].x - p.x, pts[next_i].z - p.z)
	if f.length() < 0.001:
		return p
	f = f.normalized()
	var right := Vector2(-f.y, f.x)
	# Keep right, but no further than the sidewalk allows on that side.
	var room: Vector2 = system.room_at(lane, k)
	var o: Vector2 = system.lanes[lane].o[k]
	var limit := room.x if right.dot(o) > 0.0 else room.y
	var keep := clampf(minf(PedestrianSystem.KEEP_RIGHT, limit - 0.35), 0.0, PedestrianSystem.KEEP_RIGHT)
	return p + Vector3(right.x, 0, right.y) * keep


func _arrive() -> void:
	if _rng.randf() < PAUSE_CHANCE and not system.lanes[lane].r[k]:
		wait = _rng.randf_range(1.5, 5.0)
	_advance()


## Picks the next lane point: on along the lane, round a corner, or back the way we came.
func _advance() -> void:
	var pts: PackedVector3Array = system.lanes[lane].p
	var at_end := k + dir < 0 or k + dir >= pts.size()
	var links: Array = [] if _skip_link else system.links_at(lane, k)
	_skip_link = false
	if not links.is_empty() and (at_end or _rng.randf() < TURN_CHANCE):
		var here := position
		var e: Vector2i = links[_rng.randi() % links.size()]
		lane = e.x
		k = e.y
		var lp: PackedVector3Array = system.lanes[lane].p
		# head away from where we were, mostly
		var best_dir := 1
		var best_d := -1.0
		for d: int in [1, -1]:
			var j := k + d
			if j < 0 or j >= lp.size():
				continue
			var dd := Vector2(lp[j].x - here.x, lp[j].z - here.z).length()
			if dd > best_d:
				best_d = dd
				best_dir = d
		dir = best_dir
		if _rng.randf() < 0.2 and k - dir >= 0 and k - dir < lp.size():
			dir = -dir
		_skip_link = true # don't bounce straight back over the same link
		return
	if at_end:
		dir = -dir
	k = clampi(k + dir, 0, pts.size() - 1)


func _face(d: Vector2, delta := -1.0) -> void:
	var yaw := atan2(-d.x, -d.y)
	if delta < 0.0:
		rotation.y = yaw
	else:
		rotation.y = lerp_angle(rotation.y, yaw, minf(1.0, delta * 8.0))


func _play(anim: StringName) -> void:
	_model.play(anim)
	if anim == &"idle" and _anim:
		_anim.speed_scale = 1.0


func _set_lod(lod: bool, delta: float, tick: bool) -> void:
	if _anim == null:
		return
	if lod != _lod:
		_lod = lod
		_lod_accum = 0.0
		_anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL if lod \
				else AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
	if lod:
		_lod_accum += delta
		if tick:
			_anim.advance(_lod_accum)
			_lod_accum = 0.0
