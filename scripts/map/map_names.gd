@tool
class_name MapNames
extends RefCounted
## Display names for the city: streets, landmarks and the neighborhood.
## They come from data/map/map_labels.json so the names can be swapped (for
## example to anonymize real street names) without touching the map data.
## The map JSON keeps its own street names as ids; the labels file maps each
## id to the name players see on the map, minimap and street signs.

const LABELS_PATH := "res://data/map/map_labels.json"

static var _data: Dictionary = {}


static func _labels() -> Dictionary:
	if _data.is_empty():
		var text := FileAccess.get_file_as_string(LABELS_PATH)
		var parsed: Variant = JSON.parse_string(text) if not text.is_empty() else null
		_data = parsed if parsed is Dictionary else {"_missing": true}
	return _data


## Drops the cached file, so the next lookup reads it again.
static func reload() -> void:
	_data = {}


## The name players see for a street id from the map data ("" stays "").
static func street(id: String) -> String:
	if id.is_empty():
		return ""
	return String(_labels().get("streets", {}).get(id, id))


## A shorter street name for map labels: "S Pauline St" -> "Pauline St".
static func street_short(id: String) -> String:
	var n := street(id)
	for prefix in ["N ", "S ", "E ", "W "]:
		if n.begins_with(prefix):
			return n.substr(2)
	return n


## Just the name part, for directions in dialogue: "S Pauline St" -> "Pauline", "W 47th St" -> "47th".
static func street_word(id: String) -> String:
	var n := street_short(id)
	for suffix in [" St", " Ave", " Pl", " Blvd", " Rd", " Dr", " Ct"]:
		if n.ends_with(suffix):
			return n.left(n.length() - suffix.length())
	return n


## Fills {pauline}-style street placeholders in a line of text from street_word().
## `streets` maps placeholder -> street id in the map data.
static func fill_streets(text: String, streets: Dictionary) -> String:
	var words := {}
	for key: String in streets:
		words[key] = street_word(streets[key])
	return text.format(words)


static func landmark(id: String, fallback := "") -> String:
	return String(_labels().get("landmarks", {}).get(id, fallback if fallback != "" else id.capitalize()))


static func neighborhood() -> String:
	return String(_labels().get("neighborhood", "Back of the Pens"))
