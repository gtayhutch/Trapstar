extends Node
## Autoload "PlayerProfile". Who the player is: the name, character and outfit picked on the
## Character Select screen, plus whether the first-time tutorial is still running.
## Saved under the "player" key.

signal profile_changed
signal tutorial_changed(step: int, done: bool)

const MAX_NAME_LENGTH := 18
## Name ideas for the player. None of them are phone contacts (Dre, Tone,
## Keisha, Manny, Renee), so the player never shares a name with the cast.
const NAME_IDEAS: Array[String] = [
	"Marcus", "Tasha", "Lil Ray", "Nico", "Jules", "Big Lou", "Vic", "Dee",
	"Sal", "Rico", "Nia", "Jaylen", "Bree", "Quan", "Mo", "Kiki",
]

var display_name := "Stranger"
## Playable character id (see PlayerCharacters) and which of its outfits is worn.
var character_id := PlayerCharacters.DEFAULT_ID
var outfit := 0
## False until the Character Select screen is confirmed for this save.
var created := false
## Defaults to done, so saves made before the tutorial existed skip it.
## Character Select turns it on for new games.
var tutorial_done := true
var tutorial_step := 0
## Sales made during the tutorial, kept so a reload mid-tutorial counts them.
var tutorial_sales := 0


func _ready() -> void:
	SaveManager.register("player", self)


static func clean_name(text: String) -> String:
	var n := text.strip_edges().replace("\n", " ")
	while n.contains("  "):
		n = n.replace("  ", " ")
	return n.left(MAX_NAME_LENGTH)


static func random_name() -> String:
	return NAME_IDEAS.pick_random()


func set_identity(new_name: String, new_character: String, new_outfit: int) -> void:
	var n := clean_name(new_name)
	display_name = n if n != "" else "Stranger"
	_set_character(new_character, new_outfit)
	created = true
	profile_changed.emit()


func start_tutorial() -> void:
	tutorial_done = false
	tutorial_step = 0
	tutorial_sales = 0
	tutorial_changed.emit(tutorial_step, tutorial_done)


func set_tutorial_step(step: int) -> void:
	tutorial_step = step
	tutorial_changed.emit(tutorial_step, tutorial_done)


func finish_tutorial() -> void:
	tutorial_done = true
	tutorial_changed.emit(tutorial_step, tutorial_done)


func is_tutorial_active() -> bool:
	return not tutorial_done


func get_save_data() -> Dictionary:
	return {
		"name": display_name,
		"character": character_id,
		"outfit": outfit,
		"created": created,
		"tutorial_done": tutorial_done,
		"tutorial_step": tutorial_step,
		"tutorial_sales": tutorial_sales,
	}


func load_save_data(data: Dictionary) -> void:
	display_name = str(data.get("name", "Stranger"))
	# Saves from before Character Select have a "look" instead: they get the default character.
	_set_character(str(data.get("character", "")), int(data.get("outfit", 0)))
	created = bool(data.get("created", true))
	tutorial_done = bool(data.get("tutorial_done", true))
	tutorial_step = int(data.get("tutorial_step", 0))
	tutorial_sales = int(data.get("tutorial_sales", 0))
	profile_changed.emit()


func reset_to_defaults() -> void:
	display_name = "Stranger"
	_set_character(PlayerCharacters.DEFAULT_ID, 0)
	created = false
	tutorial_done = true
	tutorial_step = 0
	tutorial_sales = 0
	profile_changed.emit()


## Scene of the chosen character in the chosen outfit.
func model_scene_path() -> String:
	return PlayerCharacters.scene_path(character_id, outfit)


func _set_character(id: String, outfit_index: int) -> void:
	var pair := PlayerCharacters.sanitize(id, outfit_index)
	character_id = pair[0]
	outfit = pair[1]
