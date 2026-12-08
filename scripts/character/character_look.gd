class_name CharacterLook
extends RefCounted
## What a character looks like, as a small save-friendly dictionary of choices:
##   { face, skin, hair, outfit, top, bottom }  (all ints, indexes into the lists below)
## For hair, top and bottom, index 0 keeps the colour painted in the texture.
## make_material() turns a look into a ShaderMaterial for the Kenney character
## mesh: the head comes from the face's skin texture, the body from the outfit's.

const SHADER := preload("res://scripts/character/character_look.gdshader")
const SKIN_DIR := "res://assets/kenney/characters/skins/"

## Head styles. hair is the hair colour painted in that texture (sRGB). keep is
## up to two UV boxes (eyes, brows, mouth) painted in the same colour as the
## hair, which hair recolouring must leave alone.
const FACES: Array[Dictionary] = [
	{"name": "Slick", "tex": "criminal-masculine.png", "hair": Color("220f0f"),
		"keep": [Vector4(0.25, 0.18, 0.375, 0.27)]},
	{"name": "Short", "tex": "skater-masculine.png", "hair": Color("4d160e"),
		"keep": [Vector4(0.249, 0.182, 0.372, 0.21), Vector4(0.3, 0.26, 0.33, 0.286)]},
	{"name": "Scruffy", "tex": "survivorMaleB.png", "hair": Color("a36841"), "keep": []},
	{"name": "Fringe", "tex": "skater-feminine.png", "hair": Color("220f0f"),
		"keep": [Vector4(0.245, 0.18, 0.3, 0.235), Vector4(0.296, 0.248, 0.331, 0.268)]},
]

## Outfits. top/bottom are the main colours painted on the shirt and the pants,
## with how far a pixel may be from them and still count (sRGB distance).
const OUTFITS: Array[Dictionary] = [
	{"name": "Suit", "tex": "criminal-masculine.png",
		"top": Color("ffffff"), "top_tol": 0.12, "bottom": Color("ffffff"), "bottom_tol": 0.12},
	{"name": "Tee and jeans", "tex": "skater-masculine.png",
		"top": Color("f2654c"), "top_tol": 0.1, "bottom": Color("165279"), "bottom_tol": 0.16},
	{"name": "Work shirt", "tex": "survivorMaleB.png",
		"top": Color("ccdde7"), "top_tol": 0.1, "bottom": Color("2a2a2a"), "bottom_tol": 0.08},
	{"name": "Jacket", "tex": "skater-feminine.png",
		"top": Color("ea3031"), "top_tol": 0.14, "bottom": Color("252525"), "bottom_tol": 0.08},
]

## The skin colour painted in every Kenney skin texture.
const SKIN_SRC := Color("f58c6a")
const SKIN_TONES: Array[Color] = [
	Color("f4c8a8"), Color("e3a982"), Color("c78a5c"),
	Color("a2663d"), Color("80502f"), Color("5c3722"),
]

const HAIR_COLORS: Array[Color] = [
	Color(0, 0, 0, 0),  # original
	Color("17110f"), Color("3d2618"), Color("6e4527"),
	Color("8e3b1d"), Color("caa25c"), Color("8d8a86"),
]

const CLOTH_COLORS: Array[Color] = [
	Color(0, 0, 0, 0),  # original
	Color("232323"), Color("e6e6e6"), Color("6a6a6a"), Color("24324f"),
	Color("9e2529"), Color("525d34"), Color("b0966a"), Color("4a2e62"),
]

const KEYS: Array[String] = ["face", "skin", "hair", "outfit", "top", "bottom"]

static var _textures := {}


static func default_look() -> Dictionary:
	return {"face": 1, "skin": 2, "hair": 0, "outfit": 1, "top": 0, "bottom": 0}


static func random_look() -> Dictionary:
	return {
		"face": randi() % FACES.size(),
		"skin": randi() % SKIN_TONES.size(),
		"hair": randi() % HAIR_COLORS.size(),
		"outfit": randi() % OUTFITS.size(),
		"top": randi() % CLOTH_COLORS.size(),
		"bottom": randi() % CLOTH_COLORS.size(),
	}


## How many choices each key has.
static func option_count(key: String) -> int:
	match key:
		"face": return FACES.size()
		"skin": return SKIN_TONES.size()
		"hair": return HAIR_COLORS.size()
		"outfit": return OUTFITS.size()
		"top", "bottom": return CLOTH_COLORS.size()
	return 1


## Fills in missing keys, turns JSON floats back into ints and clamps to range.
static func sanitize(look: Dictionary) -> Dictionary:
	var out := default_look()
	for key in KEYS:
		if look.has(key):
			out[key] = clampi(int(look[key]), 0, option_count(key) - 1)
	return out


static func make_material(look: Dictionary) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	apply(mat, look)
	return mat


## Updates an existing material in place (cheap, so it suits live previews).
static func apply(mat: ShaderMaterial, look: Dictionary) -> void:
	look = sanitize(look)
	var face: Dictionary = FACES[look.face]
	var outfit: Dictionary = OUTFITS[look.outfit]
	mat.set_shader_parameter("face_tex", _texture(face.tex))
	mat.set_shader_parameter("outfit_tex", _texture(outfit.tex))
	mat.set_shader_parameter("skin_src", _rgb(SKIN_SRC))
	mat.set_shader_parameter("skin_color", _rgb(SKIN_TONES[look.skin]))

	mat.set_shader_parameter("recolor_hair", look.hair > 0)
	mat.set_shader_parameter("hair_src", _rgb(face.hair))
	mat.set_shader_parameter("hair_color", _rgb(HAIR_COLORS[look.hair]))
	var keep: Array = face.keep
	mat.set_shader_parameter("face_box", keep[0] if keep.size() > 0 else Vector4.ZERO)
	mat.set_shader_parameter("face_box2", keep[1] if keep.size() > 1 else Vector4.ZERO)

	mat.set_shader_parameter("recolor_top", look.top > 0)
	mat.set_shader_parameter("top_src", _rgb(outfit.top))
	mat.set_shader_parameter("top_color", _rgb(CLOTH_COLORS[look.top]))
	mat.set_shader_parameter("top_tolerance", outfit.top_tol)

	mat.set_shader_parameter("recolor_bottom", look.bottom > 0)
	mat.set_shader_parameter("bottom_src", _rgb(outfit.bottom))
	mat.set_shader_parameter("bottom_color", _rgb(CLOTH_COLORS[look.bottom]))
	mat.set_shader_parameter("bottom_tolerance", outfit.bottom_tol)


## Puts the look on every mesh under `root` (for example a StreetCharacter).
static func dress(root: Node, look: Dictionary) -> ShaderMaterial:
	var mat := make_material(look)
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		mi.material_override = mat
	return mat


## Swatch colour for a choice, for menus. Original colours show what's painted.
static func swatch(key: String, index: int, look: Dictionary) -> Color:
	match key:
		"skin":
			return SKIN_TONES[index]
		"hair":
			return HAIR_COLORS[index] if index > 0 else FACES[int(look.get("face", 0))].hair
		"top", "bottom":
			if index > 0:
				return CLOTH_COLORS[index]
			return OUTFITS[int(look.get("outfit", 0))][key]
	return Color.WHITE


static func _texture(file: String) -> Texture2D:
	if not _textures.has(file):
		_textures[file] = load(SKIN_DIR + file)
	return _textures[file]


# Shader params are plain vec3 in sRGB, so pass the raw channels.
static func _rgb(c: Color) -> Vector3:
	return Vector3(c.r, c.g, c.b)
