class_name Customer
extends Node3D
## An NPC who walks to a meeting spot, asks for a product, pays, and leaves.
## Built in code so the spawner needs no extra scene: an animated low poly person, a collider for the interaction ray, and a Label3D speech bubble.

signal finished(customer: Customer)

enum State { ARRIVING, WAITING, LEAVING }

const WALK_SPEED := 2.2

var wanted_id: StringName
var wanted_qty := 1
var offer := 0
## Seconds the customer waits before giving up.
var patience := 75.0
## Phone deal this customer is here for (0 for walk-ups), and who they are.
var deal_id := 0
var contact_name := ""

var state := State.ARRIVING
var _said := ""
var _label: Label3D
var _tween: Tween
var _model: CrowdCharacter


func setup(item_id: StringName, qty: int, price: int) -> void:
	wanted_id = item_id
	wanted_qty = qty
	offer = price
	_build_body()


func walk_to(target: Vector3, then_state: State) -> void:
	if _tween:
		_tween.kill()
	var from := global_position
	var flat_target := Vector3(target.x, from.y, target.z)
	if from.distance_to(flat_target) > 0.01:
		look_at(flat_target, Vector3.UP)
	var duration := from.distance_to(flat_target) / WALK_SPEED
	if _model:
		_model.play(&"walk")
	_tween = create_tween()
	# Walk across the ground, not along a straight line at the start height: the meet
	# spots sit on slopes and curbs.
	_tween.tween_method(func(t: float) -> void: _walk_step(from, target, t), 0.0, 1.0, duration)
	_tween.tween_callback(func() -> void: _arrived(then_state))


func _walk_step(from: Vector3, to: Vector3, t: float) -> void:
	var p := from.lerp(to, t)
	var ground := _ground_y(p)
	global_position = Vector3(p.x, ground if not is_nan(ground) else p.y, p.z)


## Height of the ground under p (a ray down onto static world geometry), or NAN.
func _ground_y(p: Vector3) -> float:
	if not is_inside_tree():
		return NAN
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 1.5, p + Vector3.DOWN * 3.0)
	q.collide_with_areas = false
	q.collision_mask = PhysicsLayers.WORLD
	var player := get_tree().get_first_node_in_group("player") as CollisionObject3D
	var skip: Array[RID] = []
	for b in find_children("*", "CollisionObject3D", true, false):
		skip.append((b as CollisionObject3D).get_rid())
	if player:
		skip.append(player.get_rid())
	q.exclude = skip
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return NAN if hit.is_empty() else float(hit.position.y)


func _arrived(then_state: State) -> void:
	state = then_state
	if _model:
		_model.play(&"idle")
	if state == State.WAITING:
		var player := get_tree().get_first_node_in_group("player") as Node3D
		if player:
			var p := player.global_position
			var face := Vector3(p.x, global_position.y, p.z)
			if face.distance_to(global_position) > 0.01:  # the player may stand on the spot
				look_at(face, Vector3.UP)
	elif state == State.LEAVING:
		finished.emit(self)
		queue_free()


func _process(delta: float) -> void:
	if state == State.WAITING and _player_within(40.0):
		# Waits patiently until the player shows up nearby, then the clock runs.
		patience -= delta
		if patience <= 0.0:
			_say("Forget it.")
			if deal_id:
				Phone.fail_deal(deal_id)
				deal_id = 0
			leave()
			return
	_update_label()


func _player_within(distance: float) -> bool:
	var player := get_tree().get_first_node_in_group("player") as Node3D
	return player == null or player.global_position.distance_to(global_position) <= distance


func leave() -> void:
	if state == State.LEAVING:
		return
	state = State.LEAVING
	var spawner := get_parent() as CustomerSpawner
	if spawner:
		walk_to(spawner.exit_point.global_position, State.LEAVING)
	else:
		finished.emit(self)
		queue_free()


func get_prompt(_player: Node) -> String:
	match state:
		State.WAITING:
			var have := Inventory.count(wanted_id)
			if have >= wanted_qty:
				return "[E] Sell %dx %s for %s" % [wanted_qty, SliceUtil.item_name(wanted_id), SliceUtil.money(offer)]
			return "Wants %dx %s for %s (you have %d)" % [wanted_qty, SliceUtil.item_name(wanted_id), SliceUtil.money(offer), have]
		_:
			return ""


func interact(_player: Node) -> void:
	if state != State.WAITING:
		return
	if not Inventory.has(wanted_id, wanted_qty):
		SliceUtil.toast(get_tree(), "You don't have %dx %s." % [wanted_qty, SliceUtil.item_name(wanted_id)])
		Sfx.play_ui(self, Sfx.ERROR)
		return
	if not Inventory.remove_item(wanted_id, wanted_qty):
		return
	Economy.add_cash(offer, "sale:%s" % wanted_id)
	if deal_id:
		Phone.complete_deal(deal_id)
		deal_id = 0
	SliceUtil.toast(get_tree(), "Sold %dx %s for %s." % [wanted_qty, SliceUtil.item_name(wanted_id), SliceUtil.money(offer)])
	Sfx.play_ui(self, Sfx.SELL)
	_say("Pleasure doing business.")
	leave()


func _say(text: String) -> void:
	_said = text


func _update_label() -> void:
	if _label == null:
		return
	if _said != "":
		_label.text = _said
	elif state == State.WAITING:
		_label.text = ("%s\n" % contact_name if contact_name else "") + "%dx %s\n%s  (%ds)" % [wanted_qty, SliceUtil.item_name(wanted_id), SliceUtil.money(offer), ceili(patience)]
	else:
		_label.text = ""


func _build_body() -> void:
	_model = CrowdCharacter.new()
	_model.name = "Body"
	_model.move_speed = WALK_SPEED
	_model.start_animation = &"walk"
	add_child(_model)

	# A moving body (it walks with the customer): AnimatableBody3D, not a StaticBody3D
	# that the physics engine is told never moves.
	var hit := AnimatableBody3D.new()
	hit.sync_to_physics = false
	hit.collision_layer = PhysicsLayers.NPCS
	hit.collision_mask = 0
	var shape := CollisionShape3D.new()
	var cap_shape := CapsuleShape3D.new()
	cap_shape.radius = 0.35
	cap_shape.height = 1.8
	shape.shape = cap_shape
	shape.position.y = 0.9
	hit.add_child(shape)
	hit.add_to_group(&"camera_ignore")  # the third-person camera passes through people
	add_child(hit)

	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.position.y = 2.15
	_label.font_size = 40
	_label.pixel_size = 0.004
	_label.outline_size = 10
	_label.no_depth_test = true
	add_child(_label)
