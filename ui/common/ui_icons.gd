class_name UiIcons
extends RefCounted
## Game UI art in assets/ui (HUD, items, phone, map). Look a picture up by its
## short path, e.g. UiIcons.tex("map/lm_home") or UiIcons.item(&"dried_herb").
## Returns null when the file isn't there, so callers keep their drawn
## placeholder. Sources and sizes: assets/ui/README.md.

const ROOT := "res://assets/ui/"

## Needs bars (white silhouettes, tint in code).
const NEED_HEALTH := "hud/need_health"
const NEED_FOOD := "hud/need_food"
const NEED_HYDRATION := "hud/need_hydration"
const NEED_SLEEP := "hud/need_sleep"
const BAR_FRAME := "hud/bar_frame"

## Map and minimap (white silhouettes, tint in code). Player arrow points up.
const PLAYER_ARROW := "map/player_arrow"
const OBJECTIVE := "map/objective"
const WAYPOINT := "map/waypoint"
const CUSTOMER := "map/customer"
const NORTH := "map/north"
const MINIMAP_RING := "map/minimap_ring"
const MAP_PAPER := "map/map_paper"
## Landmark kind -> icon. Kinds match map site / POI types.
const LANDMARKS := {
	"home": "map/lm_home",
	"plug": "map/lm_plug",
	"store": "map/lm_store",
	"hideout": "map/lm_hideout",
	"corner": "map/lm_corner",
	"park": "map/lm_park",
	"school": "map/lm_school",
	"church": "map/lm_church",
	"police": "map/lm_police",
	"hospital": "map/lm_hospital",
	"gas": "map/lm_gas",
	"food": "map/lm_food",
	"transit": "map/lm_transit",
}

static var _cache := {}


static func tex(path: String) -> Texture2D:
	if _cache.has(path):
		return _cache[path]
	var full := ROOT + path + ".webp"
	var t: Texture2D = load(full) if ResourceLoader.exists(full) else null
	_cache[path] = t
	return t


static func item(id: StringName) -> Texture2D:
	return tex("items/" + String(id))


static func landmark(kind: String) -> Texture2D:
	return tex(LANDMARKS.get(kind, "")) if LANDMARKS.has(kind) else null


## A 9-slice style box from a frame picture (margin in texture pixels, drawn
## 1:1, which is why frame art is stored small). Null when the file is missing.
static func frame(path: String, margin: float, content := -1.0) -> StyleBox:
	var t := tex(path)
	if t == null:
		return null
	var sb := StyleBoxTexture.new()
	sb.texture = t
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		sb.set_texture_margin(side, margin)
		sb.set_content_margin(side, margin if content < 0.0 else content)
	return sb


## The whole picture stretched over the box (square slot frames).
static func stretched(path: String, content := 0.0) -> StyleBox:
	var t := tex(path)
	if t == null:
		return null
	var sb := StyleBoxTexture.new()
	sb.texture = t
	sb.set_content_margin_all(content)
	return sb
