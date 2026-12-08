class_name Player
extends CharacterBody3D
## Simple first person controller with a look-at interaction ray.

signal prompt_changed(text: String)

@export var walk_speed := 4.5
@export var sprint_speed := 7.0
@export var jump_velocity := 4.2
@export var mouse_sensitivity := 0.0025
@export var interact_distance := 2.6
## Metres walked between footstep sounds.
@export var step_length := 2.0

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var ray: RayCast3D = $Head/Camera3D/InteractRay

var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)
## When true, movement and look are disabled (for example while a menu is open).
var input_locked := false

var _look_scale := 1.0
var _invert_y := false
var _current_target: Node = null
var _last_prompt := ""
var _step_travel := 0.0


func _ready() -> void:
	add_to_group("player")
	ray.target_position = Vector3(0, 0, -interact_distance)
	ray.add_exception(self)
	_apply_settings()
	Settings.changed.connect(func(section, _key, _value): if section == "controls": _apply_settings())
	capture_mouse()


func _apply_settings() -> void:
	_look_scale = float(Settings.get_value("controls", "mouse_sensitivity"))
	_invert_y = bool(Settings.get_value("controls", "invert_y"))
	camera.fov = float(Settings.get_value("controls", "fov"))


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
		head.rotation.x = clampf(head.rotation.x, deg_to_rad(-85), deg_to_rad(85))
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		capture_mouse()
	elif event.is_action_pressed("pause"):
		release_mouse()
	elif event.is_action_pressed("interact"):
		if _current_target != null:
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

	var sprinting := not input_locked and move != Vector2.ZERO and Input.is_action_pressed("sprint") and Needs.can_sprint()
	Needs.exerting = sprinting
	var speed := (sprint_speed if sprinting else walk_speed) * Needs.speed_multiplier()
	var dir := (transform.basis * Vector3(move.x, 0, move.y)).normalized()
	velocity.x = dir.x * speed
	velocity.z = dir.z * speed
	move_and_slide()
	_update_footsteps(delta)

	_update_target()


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
		Sfx.play_ui(self, Sfx.FOOTSTEPS.pick_random(), -14.0)


func _update_target() -> void:
	var target: Node = null
	if not input_locked and ray.is_colliding():
		target = InteractionTarget.resolve(ray.get_collider())
	if target != _current_target:
		_current_target = target
	_refresh_prompt()


func _refresh_prompt(force := false) -> void:
	var text := ""
	if _current_target != null and is_instance_valid(_current_target):
		text = _current_target.get_prompt(self)
	if force or text != _last_prompt:
		_last_prompt = text
		prompt_changed.emit(text)
