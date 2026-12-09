class_name PlayerCharacters
extends RefCounted
## The playable characters: four slots, each with five outfits. A slot with no outfits is
## locked (shown on the select screen as "Coming soon"). To add a character, build its
## outfits into res://assets/characters/<id>_v<n>/ (see assets/characters/README.md) and
## fill in its slot below.

const SLOTS: Array[Dictionary] = [
	{
		"id": "bmale_dreads",
		"name": "Dreads",
		"portrait": "res://assets/characters/portraits/bmale_dreads.png",
		"outfits": [
			{"name": "Hoodie", "scene": "res://assets/characters/bmale_dreads_v1/bmale_dreads_v1.scn"},
			{"name": "Puffer", "scene": "res://assets/characters/bmale_dreads_v2/bmale_dreads_v2.scn"},
			{"name": "Bomber", "scene": "res://assets/characters/bmale_dreads_v3/bmale_dreads_v3.scn"},
			{"name": "Jersey", "scene": "res://assets/characters/bmale_dreads_v4/bmale_dreads_v4.scn"},
			{"name": "Work jacket", "scene": "res://assets/characters/bmale_dreads_v5/bmale_dreads_v5.scn"},
		],
	},
	{"id": "slot_2", "name": "Coming soon", "portrait": "", "outfits": []},
	{"id": "slot_3", "name": "Coming soon", "portrait": "", "outfits": []},
	{"id": "slot_4", "name": "Coming soon", "portrait": "", "outfits": []},
]
const OUTFITS_PER_CHARACTER := 5
const DEFAULT_ID := "bmale_dreads"

## Clips every character has, in the order the preview buttons show them, with a label.
const CLIPS: Array[Array] = [
	[&"idle", "Idle"], [&"wait", "Wait"], [&"look_around", "Look around"], [&"greet", "Greet"],
	[&"walk", "Walk"], [&"run", "Run"], [&"run_upstairs", "Stairs"], [&"sit", "Sit"],
	[&"right_hook", "Hook"], [&"left_haymaker", "Haymaker"],
]


static func count() -> int:
	return SLOTS.size()


static func index_of(id: String) -> int:
	for i in SLOTS.size():
		if SLOTS[i].id == id:
			return i
	return -1


static func slot(id: String) -> Dictionary:
	var i := index_of(id)
	return SLOTS[i] if i >= 0 else {}


static func is_unlocked(id: String) -> bool:
	var s := slot(id)
	return not s.is_empty() and not (s.outfits as Array).is_empty()


static func outfit_count(id: String) -> int:
	var s := slot(id)
	return 0 if s.is_empty() else (s.outfits as Array).size()


static func display_name(id: String) -> String:
	var s := slot(id)
	return "" if s.is_empty() else str(s.name)


static func outfit_name(id: String, outfit: int) -> String:
	if not is_unlocked(id):
		return ""
	return str(slot(id).outfits[clampi(outfit, 0, outfit_count(id) - 1)].name)


## Scene path of a character in an outfit, or "" for a locked or unknown character.
static func scene_path(id: String, outfit: int) -> String:
	if not is_unlocked(id):
		return ""
	return str(slot(id).outfits[clampi(outfit, 0, outfit_count(id) - 1)].scene)


## Returns a valid [id, outfit] pair, falling back to the default character.
static func sanitize(id: String, outfit: int) -> Array:
	if not is_unlocked(id):
		id = DEFAULT_ID
	return [id, clampi(outfit, 0, outfit_count(id) - 1)]


static func unlocked_ids() -> Array[String]:
	var out: Array[String] = []
	for s: Dictionary in SLOTS:
		if not (s.outfits as Array).is_empty():
			out.append(str(s.id))
	return out
