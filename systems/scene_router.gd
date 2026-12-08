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
	_build_loading_card()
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
	_show_loading_card(gameplay)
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


## Loading screen shown over the fade while a gameplay scene loads: one of the
## assets/ui/menu/loading_N pictures plus a tip. Plain black when none exist.
const LOADING_TIPS: Array[String] = [
	"Customers text between 9 AM and 11 PM. Answer fast or they find someone else.",
	"The 47th St Food Mart sells baggies. Every sale needs one.",
	"Press Tab to pull out your phone and I to check your pockets.",
	"Keep an eye on the clock. Meet-ups expire if you take too long.",
	"Bagging at the hideout turns loose product into something you can sell.",
]
var _loading_card: Control
var _loading_pic: TextureRect
var _loading_tip: Label


func _build_loading_card() -> void:
	_loading_card = Control.new()
	_loading_card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_loading_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_loading_card.hide()
	_fade_rect.add_child(_loading_card)
	_loading_pic = TextureRect.new()
	_loading_pic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_loading_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_loading_pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_loading_pic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_loading_pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_loading_card.add_child(_loading_pic)
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	box.offset_left = 80
	box.offset_bottom = -80
	box.add_theme_constant_override("separation", 10)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_loading_card.add_child(box)
	var title := Label.new()
	title.text = "LOADING"
	title.theme_type_variation = &"HeaderLabel"
	title.add_theme_color_override("font_color", Color(0.96, 0.66, 0.22))
	box.add_child(title)
	_loading_tip = Label.new()
	_loading_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_loading_tip.custom_minimum_size = Vector2(560, 0)
	_loading_tip.add_theme_font_size_override("font_size", 22)
	_loading_tip.add_theme_color_override("font_color", Color(0.9, 0.88, 0.83))
	box.add_child(_loading_tip)


func _show_loading_card(gameplay: bool) -> void:
	var pics: Array[Texture2D] = []
	for i in range(1, 4):
		var path := "res://assets/ui/menu/loading_%d.webp" % i
		if ResourceLoader.exists(path):
			pics.append(load(path))
	_loading_card.visible = gameplay and not pics.is_empty()
	if _loading_card.visible:
		_loading_pic.texture = pics.pick_random()
		_loading_tip.text = LOADING_TIPS.pick_random()
