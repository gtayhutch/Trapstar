class_name CrowdCharacter
extends Node3D
## A low poly townsperson from the Quaternius Ultimate Animated Character Pack (CC0).
##
## Each model's parts (skin, shirt, pants, hair...) are merged once into a single surface
## with a shared shader, so a person is one draw call. Skin tone, shirt, pants and hair
## colors are per-instance shader parameters, which gives a lot of variety from 13 models.
## Plays the pack's own "Walk", "Idle" and "Run" clips (asked for as walk / idle / run).
##
## Also shows Garrison's own scanned-style NPCs (assets/npcs/<name>/<name>.scn, made from his
## Tripo exports by tools/npcs/build_tripo.gd). Those keep their painted textures (no recolor)
## and carry "walk" / "idle" / "run" clips (Tripo's own, or retargeted Kenney ones), most also
## "greet". SCANNED_SHARE of people use them.

const DIR := "res://assets/quaternius/characters/"
const SHADER := preload("res://assets/quaternius/characters/crowd.gdshader")
## Model file, and whether its shirt and pants take random colors (casual clothes do;
## suits, work clothes and the old-timers keep their outfit).
const MODELS := [
	["Casual_Male", true], ["Casual_Female", true], ["Casual2_Male", true],
	["Casual2_Female", true], ["Casual3_Male", true], ["Casual3_Female", true],
	["Casual_Bald", true], ["Suit_Male", false], ["Suit_Female", false],
	["Worker_Male", false], ["Worker_Female", false], ["OldClassy_Male", false],
	["OldClassy_Female", false],
]
## Garrison's NPC models (folder and scene name under NPC_DIR).
const NPC_DIR := "res://assets/npcs/"
const SCANNED := [
	"afemale_hoodie", "amale_sweater", "bfemale_granny", "bfemale_jacket", "bfemale_tracksuit",
	"bmale_jumper", "bmale_puffer", "hmale_mustache", "imale_polo", "lfemale_denim",
	"wfemale_jacket", "wmale_jacket",
]
const SCANNED_SHARE := 0.5
## m/s at which each kind's walk clip plays at speed 1 (feet don't slide).
const WALK_SPEED_QUATERNIUS := 1.3
## Fallback; each scene stores its own walk speed in its "walk_speed" meta.
const WALK_SPEED_SCANNED := 1.1
## Material name -> slot code in the shader.
const SLOTS := {"Skin": 1, "Shirt": 2, "Pants": 3, "Hair": 4}
const ANIMS := {&"walk": &"Walk", &"idle": &"Idle", &"run": &"Run"}
## The models are about 3.13 units tall; this makes them about 1.75 m.
const MODEL_SCALE := 0.56

const SKIN_TONES := [
	Color(0.27, 0.17, 0.12), Color(0.36, 0.23, 0.15), Color(0.45, 0.3, 0.2),
	Color(0.55, 0.38, 0.26), Color(0.62, 0.44, 0.31), Color(0.72, 0.53, 0.4),
	Color(0.82, 0.64, 0.52), Color(0.88, 0.72, 0.6),
]
const SHIRTS := [
	Color(0.1, 0.1, 0.11), Color(0.16, 0.2, 0.3), Color(0.45, 0.45, 0.45),
	Color(0.85, 0.85, 0.82), Color(0.42, 0.1, 0.1), Color(0.3, 0.33, 0.2),
	Color(0.6, 0.5, 0.35), Color(0.2, 0.3, 0.45), Color(0.65, 0.2, 0.15),
	Color(0.25, 0.25, 0.27), Color(0.75, 0.6, 0.2),
]
const PANTS := [
	Color(0.15, 0.2, 0.32), Color(0.22, 0.3, 0.45), Color(0.08, 0.08, 0.09),
	Color(0.5, 0.45, 0.33), Color(0.3, 0.3, 0.3), Color(0.25, 0.22, 0.17),
]
const HAIR := [
	Color(0.04, 0.03, 0.03), Color(0.1, 0.06, 0.03), Color(0.2, 0.12, 0.06),
	Color(0.35, 0.22, 0.1), Color(0.45, 0.45, 0.45), Color(0.6, 0.45, 0.2),
]

static var _meshes := {} ## model name -> merged ArrayMesh
static var _material: ShaderMaterial

## Model to show. Empty picks one at random.
@export var model_name := ""
## Clip to play on its own (idle, walk or run). Empty leaves it to the owner.
@export var start_animation: StringName = &""

var _model: Node3D
var _mesh: MeshInstance3D
var _player: AnimationPlayer
var _current: StringName
var _recolor := true
var _scanned := false
## m/s at which the current model's walk clip plays at speed 1.
var walk_anim_speed := WALK_SPEED_QUATERNIUS


func _ready() -> void:
	add_to_group(&"weather_skip")
	if _model != null:
		return # already set up by randomize_look()
	if model_name == "":
		var m: Array = MODELS.pick_random()
		_load(m[0], m[1])
	elif model_name in SCANNED:
		_load_scanned(model_name)
	else:
		_load(model_name, true)
	if start_animation != &"":
		play(start_animation)


## Swaps to a random model and outfit (pooled pedestrians call this when they reappear).
func randomize_look(rng: RandomNumberGenerator) -> void:
	if not SCANNED.is_empty() and rng.randf() < SCANNED_SHARE:
		var n: String = SCANNED[rng.randi() % SCANNED.size()]
		if _model == null or _model.name != n:
			_load_scanned(n)
		return
	var m: Array = MODELS[rng.randi() % MODELS.size()]
	if _model == null or _model.name != m[0]:
		_load(m[0], m[1])
	_recolor = m[1]
	_mesh.set_instance_shader_parameter(&"skin_tone", SKIN_TONES[rng.randi() % SKIN_TONES.size()])
	var off := Color(0, 0, 0, 0)
	_mesh.set_instance_shader_parameter(&"shirt_color", SHIRTS[rng.randi() % SHIRTS.size()] if _recolor else off)
	_mesh.set_instance_shader_parameter(&"pants_color", PANTS[rng.randi() % PANTS.size()] if _recolor else off)
	_mesh.set_instance_shader_parameter(&"hair_color", HAIR[rng.randi() % HAIR.size()] if rng.randf() < 0.7 else off)


func animation_player() -> AnimationPlayer:
	return _player


## Plays "walk", "idle" or "run". Unknown names are ignored.
func play(anim: StringName) -> void:
	var clip: StringName = anim if _scanned else ANIMS.get(anim, &"")
	if _player == null or clip == &"" or clip == _current or not _player.has_animation(clip):
		return
	_current = clip
	_player.play(clip, 0.2)


func _load(file: String, recolor: bool) -> void:
	var keep := _drop_model()
	_scanned = false
	walk_anim_speed = WALK_SPEED_QUATERNIUS
	_recolor = recolor
	var ps: PackedScene = load(DIR + file + ".glb")
	_model = ps.instantiate()
	_model.name = file
	_model.scale = Vector3.ONE * MODEL_SCALE
	# The models face +Z; Godot's forward is -Z.
	_model.rotation.y = PI
	add_child(_model)
	_mesh = _model.find_children("*", "MeshInstance3D", true, false)[0]
	_mesh.mesh = _merged(file, _mesh.mesh)
	_mesh.material_override = null
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	# Layer 2 only: people don't count as cover in the weather cover map (WeatherFX).
	_mesh.layers = 2
	_player = _model.find_child("AnimationPlayer", true, false)
	for clip: StringName in ANIMS.values():
		if _player.has_animation(clip):
			_player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	_player.callback_mode_process = keep[0]
	_player.speed_scale = keep[1]


## One of Garrison's models: already scaled to height, textured and animated in its scene.
func _load_scanned(n: String) -> void:
	var keep := _drop_model()
	_scanned = true
	_recolor = false
	var ps: PackedScene = load(NPC_DIR + n + "/" + n + ".scn")
	_model = ps.instantiate()
	walk_anim_speed = _model.get_meta(&"walk_speed", WALK_SPEED_SCANNED)
	if walk_anim_speed <= 0.1:
		walk_anim_speed = WALK_SPEED_SCANNED
	_model.name = n
	# The models face +Z; Godot's forward is -Z.
	_model.rotation.y = PI
	add_child(_model)
	_mesh = _model.find_children("*", "MeshInstance3D", true, false)[0]
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	# People stay out of the weather cover map and keep their own materials (WeatherFX).
	_mesh.layers = 2
	_player = _model.get_node("AnimationPlayer")
	_player.callback_mode_process = keep[0]
	_player.speed_scale = keep[1]


## Frees the current model; returns its player's [process mode, speed] to carry over.
func _drop_model() -> Array:
	var keep := [AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE, 1.0]
	if _player:
		keep = [_player.callback_mode_process, _player.speed_scale]
	if _model:
		_model.free()
	_model = null
	_player = null
	_current = &""
	return keep


## One surface with the part colors and slot codes in the vertex colors.
static func _merged(key: String, src: Mesh) -> ArrayMesh:
	if _meshes.has(key):
		return _meshes[key]
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = SHADER
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for s in src.get_surface_count():
		var a := src.surface_get_arrays(s)
		var mat := src.surface_get_material(s)
		var col := Color.WHITE
		if mat is BaseMaterial3D:
			col = (mat as BaseMaterial3D).albedo_color
		var slot: int = SLOTS.get(mat.resource_name if mat else "", 0)
		col.a = slot / 10.0
		var base := pos.size()
		var p: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		pos.append_array(p)
		nrm.append_array(a[Mesh.ARRAY_NORMAL])
		bones.append_array(a[Mesh.ARRAY_BONES])
		weights.append_array(a[Mesh.ARRAY_WEIGHTS])
		for i in p.size():
			cols.append(col)
		var si: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		for i in si:
			idx.append(base + i)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pos
	arrays[Mesh.ARRAY_NORMAL] = nrm
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = idx
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	out.surface_set_material(0, _material)
	_meshes[key] = out
	return out
