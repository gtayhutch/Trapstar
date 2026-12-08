extends Node
## Autoload "SceneRouter". Moves between the splash, the main menu and the game,
## using a fade to black. It pauses GameClock outside of gameplay.

signal scene_changed(path: String)
## Emitted as the fade to black starts, before the scene is swapped.
signal scene_changing(path: String, fade_time: float)

const SPLASH_SCENE := "res://scenes/boot/splash.tscn"
const MENU_SCENE := "res://ui/main_menu/main_menu.tscn"
const CHARACTER_SCENE := "res://ui/character_creation/character_creation.tscn"
## First existing path wins. Put the real gameplay scene first.
const GAME_SCENES: Array[String] = [
	"res://scenes/game/game.tscn",
	"res://scenes/slice/slice.tscn",
	"res://scenes/main/main.tscn",
]

@export var fade_time: float = 0.35

var _fade_layer: CanvasLayer
var _fade_rect: ColorRect
var _busy := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_fade_layer = CanvasLayer.new()
	_fade_layer.layer = 128
	add_child(_fade_layer)
	_fade_rect = ColorRect.new()
	_fade_rect.color = Color.BLACK
	_fade_rect.modulate.a = 0.0
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade_layer.add_child(_fade_rect)
	_sync_clock_with_scene.call_deferred()


## Time only runs in gameplay. Running a gameplay scene straight from the
## editor (F6) still works because only the splash and menu pause the clock.
func _sync_clock_with_scene() -> void:
	var scene := get_tree().current_scene
	if scene and scene.scene_file_path in [SPLASH_SCENE, MENU_SCENE, CHARACTER_SCENE]:
		GameClock.paused = true


func is_busy() -> bool:
	return _busy


func game_scene() -> String:
	for path in GAME_SCENES:
		if ResourceLoader.exists(path):
			return path
	return GAME_SCENES[-1]


func go_to_menu() -> void:
	_change(MENU_SCENE, false)


## Resets every system for a new game in the given save slot and opens
## Character Creation. Nothing is written to the slot until the character is made.
func start_new_game(slot: int) -> void:
	SaveManager.new_game(slot)
	_change(CHARACTER_SCENE, false)


## Called by Character Creation once the player confirms: saves the fresh game
## to its slot and drops the player into the world.
func enter_new_game() -> void:
	SaveManager.save_game(SaveManager.current_slot)
	_change(game_scene(), true)


## Loads the slot and enters the game. Returns false if the slot can't be read.
func continue_game(slot: int) -> bool:
	if not SaveManager.load_game(slot):
		return false
	_change(game_scene(), true)
	return true


func quit_game() -> void:
	get_tree().quit()


func _change(path: String, gameplay: bool) -> void:
	if _busy:
		return
	_busy = true
	scene_changing.emit(path, fade_time)
	GameClock.paused = true
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	await _fade_to(1.0)
	get_tree().paused = false
	var err := get_tree().change_scene_to_file(path)
	if err != OK:
		push_error("SceneRouter: can't open %s (%s)" % [path, error_string(err)])
	await get_tree().scene_changed
	GameClock.paused = not gameplay
	if not gameplay:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Settings.apply_to_scene()
	scene_changed.emit(path)
	await _fade_to(0.0)
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_busy = false


func _fade_to(alpha: float) -> void:
	var tween := create_tween()
	tween.tween_property(_fade_rect, "modulate:a", alpha, fade_time)
	await tween.finished
