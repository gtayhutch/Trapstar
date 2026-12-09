class_name PlayerModel
extends Node3D
## Shows one playable character in one outfit (scenes built by tools/npcs/build_tripo.gd
## with --all-clips) and plays its clips. Used by the character select preview and as the
## player's body in the world.

signal clip_finished(clip: StringName)

@export var character_id := PlayerCharacters.DEFAULT_ID
@export var outfit := 0
@export var start_clip: StringName = &"idle"
## Shadow only: the body is not drawn but still casts a shadow (first-person player).
@export var shadow_only := false

var model: Node3D
var _anim: AnimationPlayer
var _clip: StringName = &""


func _ready() -> void:
	if model == null:
		show_outfit(character_id, outfit)


## Swaps the shown model. Keeps the current clip playing on the new one.
func show_outfit(id: String, outfit_index: int) -> void:
	var path := PlayerCharacters.scene_path(id, outfit_index)
	character_id = id
	outfit = outfit_index
	if model != null:
		model.queue_free()
		model = null
		_anim = null
	if path == "":
		return
	var ps := load(path) as PackedScene
	if ps == null:
		push_warning("PlayerModel: can't load " + path)
		return
	model = ps.instantiate()
	add_child(model)
	if shadow_only:
		for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	_anim = model.get_node_or_null("AnimationPlayer")
	if _anim:
		_anim.animation_finished.connect(func(n: StringName) -> void: clip_finished.emit(n))
	var clip := _clip if _clip != &"" else start_clip
	_clip = &""
	play(clip)


func has_clip(clip: StringName) -> bool:
	return _anim != null and _anim.has_animation(clip)


func current_clip() -> StringName:
	return _clip


## Plays a clip (cross-faded). Unknown clips are ignored.
func play(clip: StringName, speed := 1.0, blend := 0.25) -> void:
	if not has_clip(clip):
		return
	_anim.speed_scale = speed
	if clip == _clip and _anim.is_playing():
		return
	_clip = clip
	_anim.play(clip, blend)


func set_speed(speed: float) -> void:
	if _anim:
		_anim.speed_scale = speed


## Metres per second the walk (or run) clip covers at speed 1, for matching feet to movement.
func clip_speed(clip: StringName) -> float:
	if model == null:
		return 1.0
	var key := &"run_speed" if clip == &"run" else &"walk_speed"
	return maxf(float(model.get_meta(key, 1.2)), 0.1)
