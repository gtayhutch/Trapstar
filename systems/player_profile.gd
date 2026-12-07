extends Node
## Autoload "PlayerProfile". Who the player is: the name and look picked on the
## Character Creation screen, plus whether the first-time tutorial is still running.
## Saved under the "player" key.

signal profile_changed
signal tutorial_changed(step: int, done: bool)

const MAX_NAME_LENGTH := 18
const NAME_IDEAS: Array[String] = [
	"Dre", "Marcus", "Tasha", "Lil Ray", "Nico", "Keisha", "Manny", "Jules",
	"Big Lou", "Renee", "Tony", "Vic", "Dee", "Sal", "Rico", "Nia",
]

var display_name := "Stranger"
var look: Dictionary = CharacterLook.default_look()
## False until the Character Creation screen is confirmed for this save.
var created := false
## Defaults to done, so saves made before the tutorial existed skip it.
## Character Creation turns it on for new games.
var tutorial_done := true
var tutorial_step := 0


func _ready() -> void:
	SaveManager.register("player", self)


static func clean_name(text: String) -> String:
	var n := text.strip_edges().replace("\n", " ")
	while n.contains("  "):
		n = n.replace("  ", " ")
	return n.left(MAX_NAME_LENGTH)


static func random_name() -> String:
	return NAME_IDEAS.pick_random()


func set_identity(new_name: String, new_look: Dictionary) -> void:
	var n := clean_name(new_name)
	display_name = n if n != "" else "Stranger"
	look = CharacterLook.sanitize(new_look)
	created = true
	profile_changed.emit()


func start_tutorial() -> void:
	tutorial_done = false
	tutorial_step = 0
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
		"look": look,
		"created": created,
		"tutorial_done": tutorial_done,
		"tutorial_step": tutorial_step,
	}


func load_save_data(data: Dictionary) -> void:
	display_name = str(data.get("name", "Stranger"))
	look = CharacterLook.sanitize(data.get("look", {}))
	created = bool(data.get("created", true))
	tutorial_done = bool(data.get("tutorial_done", true))
	tutorial_step = int(data.get("tutorial_step", 0))
	profile_changed.emit()


func reset_to_defaults() -> void:
	display_name = "Stranger"
	look = CharacterLook.default_look()
	created = false
	tutorial_done = true
	tutorial_step = 0
	profile_changed.emit()
