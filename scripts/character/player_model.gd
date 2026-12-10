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
@export var shadow_only := false:
	set(v):
		shadow_only = v
		_apply_shadow_mode()
## Hides the head and casts no shadow: the body the first-person camera sees when looking down.
@export var hide_head := false
## Drives the clips from an AnimationTree that blends idle, walk, run and stairs by gait
## (see set_locomotion) instead of playing one clip at a time.
@export var locomotion := false

var model: Node3D
var _anim: AnimationPlayer
var _clip: StringName = &""
var _tree: AnimationTree
var _skeleton: Skeleton3D
var _walk_speed := 1.2
var _run_speed := 4.5


func _ready() -> void:
	if model == null:
		show_outfit(character_id, outfit)


## Swaps the shown model. Keeps the current clip playing on the new one.
func show_outfit(id: String, outfit_index: int) -> void:
	var path := PlayerCharacters.scene_path(id, outfit_index)
	# Load the new one first: a bad id or a missing file keeps the current model.
	var ps := load(path) as PackedScene if path != "" and ResourceLoader.exists(path) else null
	if ps == null:
		push_warning("PlayerModel: can't load outfit %s/%d (%s)" % [id, outfit_index, path])
		return
	character_id = id
	outfit = outfit_index
	if model != null:
		model.queue_free()
		model = null
		_anim = null
		_tree = null
		_skeleton = null
	model = ps.instantiate()
	add_child(model)
	_apply_shadow_mode()
	_anim = model.get_node_or_null("AnimationPlayer")
	if _anim:
		_anim.animation_finished.connect(func(n: StringName) -> void: clip_finished.emit(n))
	_walk_speed = clip_speed(&"walk")
	_run_speed = clip_speed(&"run")
	if hide_head:
		var sk := model.find_children("*", "Skeleton3D", true, false)
		if not sk.is_empty():
			var hider := HeadHider.new()
			hider.name = "HeadHider"
			sk[0].add_child(hider)
	if locomotion and _anim:
		_build_tree()
		return
	var clip := _clip if _clip != &"" else start_clip
	_clip = &""
	play(clip)


## A bone's posed position relative to this node (unscaled by it), or Vector3.INF if missing.
func bone_offset(bone: StringName) -> Vector3:
	if model == null:
		return Vector3.INF
	if _skeleton == null or not is_instance_valid(_skeleton):
		var found := model.find_children("*", "Skeleton3D", true, false)
		if found.is_empty():
			return Vector3.INF
		_skeleton = found[0]
	var i := _skeleton.find_bone(bone)
	if i < 0:
		return Vector3.INF
	var world := _skeleton.global_transform * _skeleton.get_bone_global_pose(i).origin
	return global_basis.inverse() * (world - global_position)


func has_clip(clip: StringName) -> bool:
	return _anim != null and _anim.has_animation(clip)


func current_clip() -> StringName:
	return _clip


## Plays a clip (cross-faded). Unknown clips are ignored.
func play(clip: StringName, speed := 1.0, blend := 0.25) -> void:
	if not has_clip(clip) or has_locomotion():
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


func _apply_shadow_mode() -> void:
	if model == null:
		return
	var mode := GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	if shadow_only:
		mode = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	elif hide_head:
		mode = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		mi.cast_shadow = mode
		# Visual layer 2 only: people stay out of the weather cover map (WeatherFX),
		# so they don't stamp dry, snow-free silhouettes onto the ground.
		mi.layers = WeatherFX.NO_COVER_LAYER


# --- Locomotion -------------------------------------------------------------------------
# Tree: BlendSpace1D on gait (0 idle, 1 walk, 2 run) -> Blend2 with the stairs clip
# -> TimeScale that matches the feet to the real ground speed.

const _GAIT := &"parameters/gait/blend_position"
const _STAIRS := &"parameters/stairs/blend_amount"
const _SCALE := &"parameters/speed/scale"


func _build_tree() -> void:
	_anim.stop()
	_anim.active = false
	var root := AnimationNodeBlendTree.new()
	var gait := AnimationNodeBlendSpace1D.new()
	gait.min_space = 0.0
	gait.max_space = 2.0
	gait.sync = true
	for point: Array in [[&"idle", 0.0], [&"walk", 1.0], [&"run", 2.0]]:
		var a := AnimationNodeAnimation.new()
		a.animation = point[0]
		gait.add_blend_point(a, point[1], -1, point[0])
	root.add_node(&"gait", gait, Vector2(0, 0))
	var stairs_clip := AnimationNodeAnimation.new()
	stairs_clip.animation = &"run_upstairs" if _anim.has_animation(&"run_upstairs") else &"run"
	root.add_node(&"stairs_clip", stairs_clip, Vector2(0, 200))
	var stairs := AnimationNodeBlend2.new()
	stairs.sync = true
	root.add_node(&"stairs", stairs, Vector2(250, 0))
	var speed := AnimationNodeTimeScale.new()
	root.add_node(&"speed", speed, Vector2(450, 0))
	root.connect_node(&"stairs", 0, &"gait")
	root.connect_node(&"stairs", 1, &"stairs_clip")
	root.connect_node(&"speed", 0, &"stairs")
	root.connect_node(&"output", 0, &"speed")
	_tree = AnimationTree.new()
	_tree.name = "Locomotion"
	_tree.tree_root = root
	model.add_child(_tree)
	_tree.root_node = _tree.get_path_to(model)
	_tree.anim_player = _tree.get_path_to(_anim)
	_tree.set(_GAIT, 0.0)
	_tree.set(_STAIRS, 0.0)
	_tree.set(_SCALE, 1.0)
	_tree.active = true
	_clip = &"idle"


## True when the locomotion tree is driving the clips.
func has_locomotion() -> bool:
	return _tree != null and _tree.active


## Feeds the locomotion tree. gait: 0 idle, 1 walk, 2 run (fractions blend). ground_speed in
## m/s sets the playback rate so feet match movement; negative plays backwards (backpedal).
## stairs 0..1 fades in the stairs clip.
func set_locomotion(gait: float, ground_speed: float, stairs := 0.0) -> void:
	if not has_locomotion():
		return
	gait = clampf(gait, 0.0, 2.0)
	_tree.set(_GAIT, gait)
	_tree.set(_STAIRS, clampf(stairs, 0.0, 1.0))
	# The speed the blended clips cover at rate 1.
	var natural: float
	if gait <= 1.0:
		natural = _walk_speed * gait
	else:
		natural = lerpf(_walk_speed, _run_speed, gait - 1.0)
	var rate := 1.0
	if natural > 0.3:
		rate = clampf(absf(ground_speed) / natural, 0.6, 1.8)
	if ground_speed < 0.0 and gait > 0.05:
		rate = -rate
	_tree.set(_SCALE, rate)
	_clip = &"idle" if gait < 0.5 else (&"walk" if gait < 1.5 else &"run")
