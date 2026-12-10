class_name MetroMaterials
extends RefCounted
## Materials for the metro, from Garrison's textures in assets/metro (made by
## tools/metro/process_metro.py: <name>_BaseColor/_Normal/_ORM.webp). UVs from
## MetroMesh are in meters, so each entry gives how many meters one tile covers.
## Vertex colors tint the texture (white = as painted). "plain" is untextured.

const SURFACES := "res://assets/metro/surfaces/"
const DECALS := "res://assets/metro/decals/"
const MODELS := "res://assets/metro/models/"
const AUDIO := "res://assets/metro/audio/"

## key -> [texture name, meters per tile]
const TEXTURES := {
	"girder": ["metro_steel_girder", 2.4],
	"steel_dark": ["metro_steel_dark", 1.5],
	"column_base": ["metro_column_base", 1.2],
	"deck": ["metro_deck_underside", 4.0],
	"track_bed": ["metro_track_bed", 2.7],
	"rail": ["metro_rail", 0.6],
	"platform": ["metro_platform_concrete", 3.0],
	"edge": ["metro_platform_edge", 0.5],
	"stairs": ["metro_stair_tread", 2.6],
	"canopy": ["metro_canopy_underside", 2.0],
	"brick": ["metro_entrance_brick", 1.15],
	"floor": ["metro_entrance_floor", 2.0],
	"fluted": ["train_body_fluted", 1.4],
	"train_floor": ["train_floor", 1.2],
	"seat": ["train_seat", 0.8],
	"ceiling": ["train_ceiling", 1.6],
}

static var _cache := {}
static var _textures := {}


static func texture(path: String) -> Texture2D:
	if not _textures.has(path):
		_textures[path] = load(path) if ResourceLoader.exists(path) else null
	return _textures[path]


static func decal(name: String) -> Texture2D:
	return texture(DECALS + name + ".webp")


static func model(name: String) -> PackedScene:
	var p := MODELS + name + ".glb"
	if not _textures.has(p):
		_textures[p] = load(p) if ResourceLoader.exists(p) else null
	return _textures[p]


static func sound(name: String, loop := false) -> AudioStream:
	var p := AUDIO + name + ".ogg"
	var key := p + (":loop" if loop else "")
	if not _textures.has(key):
		var s: AudioStream = load(p) if ResourceLoader.exists(p) else null
		if s and loop and "loop" in s:
			s = s.duplicate()
			s.loop = true
		_textures[key] = s
	return _textures[key]


static func get_material(key: String) -> Material:
	if _cache.has(key):
		return _cache[key]
	var m: BaseMaterial3D
	var entry: Array = TEXTURES.get(key, [])
	var base: Texture2D = texture(SURFACES + entry[0] + "_BaseColor.webp") if not entry.is_empty() else null
	if base:
		var om := ORMMaterial3D.new()
		om.albedo_texture = base
		om.normal_enabled = true
		om.normal_texture = texture(SURFACES + entry[0] + "_Normal.webp")
		om.orm_texture = texture(SURFACES + entry[0] + "_ORM.webp")
		var s := 1.0 / float(entry[1])
		om.uv1_scale = Vector3(s, s, 1.0)
		om.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		m = om
	else:
		m = StandardMaterial3D.new()
		m.roughness = 0.8
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	_cache[key] = m
	return m


## Same textures, mapped by object-space triplanar, for imported models that have
## no usable UVs (the cab shell).
static func triplanar(key: String) -> Material:
	var k := key + "#tri"
	if _cache.has(k):
		return _cache[k]
	var m := (get_material(key) as BaseMaterial3D).duplicate() as BaseMaterial3D
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE * m.uv1_scale.x
	m.vertex_color_use_as_albedo = false
	_cache[k] = m
	return m
