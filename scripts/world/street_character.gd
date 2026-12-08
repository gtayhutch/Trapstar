class_name StreetCharacter
extends Node3D
## A low poly, animated person (Kenney Animated Characters) for NPCs.
## Loads the shared body, puts a skin texture on it, and borrows the walk and idle
## clips from the animation files, which share the same skeleton.

const MODEL := preload("res://assets/kenney/characters/character-medium.glb")
const ANIM_FILES := {
	&"walk": "res://assets/kenney/characters/anims/walk.glb",
	&"idle": "res://assets/kenney/characters/anims/idle.glb",
}
const SKINS: Array[String] = [
	"res://assets/kenney/characters/skins/criminal-masculine.png",
	"res://assets/kenney/characters/skins/survivorMaleB.png",
	"res://assets/kenney/characters/skins/skater-masculine.png",
	"res://assets/kenney/characters/skins/skater-feminine.png",
	# Darker skin tone variants recoloured from the originals.
	"res://assets/kenney/characters/skins/skater-masculine-dark.png",
	"res://assets/kenney/characters/skins/criminal-masculine-dark.png",
]
## The source model is about 3.76 units tall; this brings it to roughly 1.8 m.
const MODEL_SCALE := 0.48

static var _library: AnimationLibrary

## Skin texture to use. Empty picks one at random.
@export_file("*.png") var skin := ""
@export var start_animation: StringName = &"idle"

var _player: AnimationPlayer
var _current: StringName


func _ready() -> void:
	add_to_group(&"weather_skip") # people keep their own materials in rain and snow
	var model: Node3D = MODEL.instantiate()
	model.name = "Model"
	model.scale = Vector3.ONE * MODEL_SCALE
	# The model faces +Z; Godot's look_at() points -Z at the target, so turn it around.
	model.rotation.y = PI
	add_child(model)

	var tex: Texture2D = load(skin if skin != "" else SKINS.pick_random())
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.roughness = 1.0
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		mi.material_override = mat

	_player = AnimationPlayer.new()
	_player.name = "AnimationPlayer"
	model.add_child(_player)
	_player.root_node = NodePath("..")
	_player.add_animation_library(&"", _get_library())
	play(start_animation)


## Plays "walk" or "idle". Unknown names are ignored.
func play(anim: StringName) -> void:
	if _player == null or anim == _current or not _player.has_animation(anim):
		return
	_current = anim
	_player.play(anim, 0.2)


static func _get_library() -> AnimationLibrary:
	if _library != null:
		return _library
	_library = AnimationLibrary.new()
	for key: StringName in ANIM_FILES:
		var scene: PackedScene = load(ANIM_FILES[key])
		var inst := scene.instantiate()
		var src := inst.find_child("AnimationPlayer", true, false) as AnimationPlayer
		if src:
			for name in src.get_animation_list():
				var a := src.get_animation(name)
				if a.length > 0.05:
					var copy: Animation = a.duplicate()
					copy.loop_mode = Animation.LOOP_LINEAR
					_library.add_animation(key, copy)
					break
		inst.free()
	return _library
