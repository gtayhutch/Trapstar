class_name CrowdCharacter
extends Node3D
## A townsperson: one of Garrison's NPC models (assets/npcs/<name>/<name>.scn, built from his
## Tripo exports by tools/npcs/build_tripo.gd). Each scene is already scaled to height, textured
## and carries "walk", "idle" and "run" clips (most also "greet").
## Used for sidewalk pedestrians, corner customers and the store clerks.

const NPC_DIR := "res://assets/npcs/"
const MODELS := [
	"afemale_hoodie", "amale_sweater", "bfemale_granny", "bfemale_jacket", "bfemale_tracksuit",
	"bmale_jumper", "bmale_puffer", "hmale_mustache", "imale_polo", "lfemale_denim",
	"wfemale_jacket", "wmale_jacket",
]
## Fallback walk speed; each scene stores its own in its "walk_speed" meta.
const DEFAULT_WALK_SPEED := 1.1

## Model to show (a name from MODELS). Empty picks one at random.
@export var model_name := ""
## Clip to play on its own (idle, walk or run). Empty leaves it to the owner.
@export var start_animation: StringName = &""
## If above zero, the walk clip's speed is matched to this ground speed (m/s), for owners that
## move at a fixed pace. Pedestrians set the speed themselves each frame instead.
@export var move_speed := 0.0

## m/s at which the current model's walk clip plays at speed 1 (feet don't slide).
var walk_anim_speed := DEFAULT_WALK_SPEED

## Models taken off pooled pedestrians, kept for reuse by name so a respawn doesn't
## instance a fresh .scn (PedestrianSystem clears it when it leaves the tree).
static var _spare := {}
const SPARE_PER_MODEL := 4

var _model: Node3D
var _player: AnimationPlayer
var _current: StringName


func _ready() -> void:
	add_to_group(&"weather_skip") # people keep their own materials in rain and snow
	if _model != null:
		return # already set up by randomize_look()
	_load(model_name if model_name in MODELS else MODELS.pick_random())
	if start_animation != &"":
		play(start_animation)


## Swaps to a random model (pooled pedestrians call this when they reappear).
func randomize_look(rng: RandomNumberGenerator) -> void:
	var n: String = MODELS[rng.randi() % MODELS.size()]
	if _model == null or _model.name != n:
		_load(n)


func animation_player() -> AnimationPlayer:
	return _player


## Plays "walk", "idle", "run" or "greet". Names the model doesn't have are ignored.
func play(anim: StringName) -> void:
	if _player == null or anim == _current or not _player.has_animation(anim):
		return
	_current = anim
	_player.play(anim, 0.2)
	if move_speed > 0.0:
		_player.speed_scale = move_speed / walk_anim_speed if anim == &"walk" else 1.0


func _load(n: String) -> void:
	# New rigs always start on normal updates; Pedestrian switches distant ones to manual.
	var keep_mode := AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
	var speed := 1.0
	if _player:
		speed = _player.speed_scale
	if _model:
		_stash(_model)
	_current = &""
	var spare: Array = _spare.get(n, [])
	if not spare.is_empty():
		_model = spare.pop_back()
	else:
		var ps: PackedScene = load(NPC_DIR + n + "/" + n + ".scn")
		_model = ps.instantiate()
		_model.name = n
	walk_anim_speed = _model.get_meta(&"walk_speed", DEFAULT_WALK_SPEED)
	if walk_anim_speed <= 0.1:
		walk_anim_speed = DEFAULT_WALK_SPEED
	# The models face +Z; Godot's forward is -Z.
	_model.rotation.y = PI
	add_child(_model)
	for mi: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		# Moving people would smear into the SDFGI volume; they still receive GI.
		mi.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC
		# Out of the weather cover map, like the player (see WeatherFX.NO_COVER_LAYER).
		mi.layers = WeatherFX.NO_COVER_LAYER
	_player = _model.get_node("AnimationPlayer")
	_player.callback_mode_process = keep_mode
	_player.speed_scale = speed
	_player.stop()


## Puts a model aside for reuse, or frees it if there are enough of that one already.
static func _stash(model: Node3D) -> void:
	if model.get_parent():
		model.get_parent().remove_child(model)
	var spare: Array = _spare.get(model.name, [])
	if spare.size() >= SPARE_PER_MODEL:
		model.free()
		return
	spare.append(model)
	_spare[model.name] = spare


## Frees the spare models (call when the crowd goes away).
static func clear_spares() -> void:
	for spare: Array in _spare.values():
		for m: Node in spare:
			if is_instance_valid(m):
				m.free()
	_spare.clear()
