extends Node
## Autoload "SceneRouter". Moves between the splash, the main menu and the game,
## using a fade to black. It pauses GameClock outside of gameplay.

signal scene_changed(path: String)
## Emitted as the fade to black starts, before the scene is swapped.
signal scene_changing(path: String, fade_time: float)

const SPLASH_SCENE := "res://scenes/boot/splash.tscn"
const MENU_SCENE := "res://ui/main_menu/main_menu.tscn"
const CHARACTER_SCENE := "res://ui/character_select/character_select.tscn"
## First existing path wins. Put the real gameplay scene first.
const GAME_SCENES: Array[String] = [
	"res://scenes/game/game.tscn",
	"res://scenes/slice/slice.tscn",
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
## Character Select. Nothing is written to the slot until the character is made.
func start_new_game(slot: int) -> void:
	if _busy:
		return  # a double click: the first one is already changing scenes
	SaveManager.new_game(slot)
	_change(CHARACTER_SCENE, false)


## Called by Character Select once the player confirms: saves the fresh game
## to its slot and drops the player into the world.
func enter_new_game() -> void:
	if _busy:
		return
	SaveManager.save_game(SaveManager.current_slot)
	_change(game_scene(), true)


## Loads the slot and enters the game. Returns false if the slot can't be read.
func continue_game(slot: int) -> bool:
	if _busy:
		return true  # already loading (a double click)
	if SaveManager.get_slot_info(slot).is_empty():
		return false  # missing or unreadable: stay where we are
	# The save is applied behind the fade, after the old scene is gone, so nothing in the
	# scene being left reacts to the loaded data (a player rebuilding its body, customers
	# leaving for deals).
	_change(game_scene(), true, func() -> bool: return SaveManager.load_game(slot))
	return true


func quit_game() -> void:
	get_tree().quit()


## `before_load`, if given, runs behind the fade once the old scene is freed and before the
## new one loads; if it returns false the game goes to the main menu instead.
func _change(path: String, gameplay: bool, before_load := Callable()) -> void:
	if _busy:
		return
	_busy = true
	scene_changing.emit(path, fade_time)
	_show_loading_card(gameplay)
	GameClock.paused = true
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	await _fade_to(1.0)
	get_tree().paused = false
	if before_load.is_valid():
		get_tree().unload_current_scene()
		await get_tree().process_frame  # the old scene is freed at the end of this frame
		if not before_load.call():
			push_error("SceneRouter: loading the save failed; back to the menu")
			path = MENU_SCENE
			gameplay = false
			_loading_card.hide()
	var err := get_tree().change_scene_to_file(path)
	if err != OK and path != MENU_SCENE:
		# scene_changed never fires for a scene that failed to open: fall back to the menu.
		push_error("SceneRouter: can't open %s (%s); back to the menu" % [path, error_string(err)])
		path = MENU_SCENE
		gameplay = false
		_loading_card.hide()
		err = get_tree().change_scene_to_file(path)
	if err != OK:
		push_error("SceneRouter: can't open %s (%s)" % [path, error_string(err)])
		_loading_card.hide()
		await _fade_to(0.0)
		_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_busy = false
		return
	await get_tree().scene_changed
	if not gameplay:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Settings.apply_to_scene()
	if gameplay:
		await _warm_up()
	GameClock.paused = not gameplay
	scene_changed.emit(path)
	if gameplay and OS.is_debug_build() and not _headless():
		StartupHitchLog.attach(get_tree())
	await _fade_to(0.0)
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_busy = false


## Warm-up behind the loading screen. The world is already rendering under the
## black fade, so anything drawn now gets its shaders compiled now instead of in
## the first seconds of play: the first facade fill, the crowd filling in, and a
## look all the way round from the spawn point. Then it waits until the GPU
## stops compiling new pipelines (or warmup_max_sec runs out) and SDFGI and eye
## adaptation have had a moment to settle.
## Longest the warm-up may hold the loading screen, in seconds.
@export var warmup_max_sec := 12.0
const WARMUP_HEADINGS := 8
const WARMUP_FRAMES_PER_HEADING := 3
## Frames in a row with no new pipeline before the warm-up counts as done.
const WARMUP_QUIET_FRAMES := 30
## Seconds the last warm-up took, plus the pipelines it compiled (for the hitch log and tests).
var last_warmup := {"sec": 0.0, "pipelines": 0, "timed_out": false}


func _warm_up() -> void:
	var tree := get_tree()
	var t0 := Time.get_ticks_msec()
	var p0 := pipeline_compilations()
	var player := tree.get_first_node_in_group("player")
	var player_mode := Node.PROCESS_MODE_INHERIT
	if player:
		# No falling, walking or looking around while the screen is black.
		player_mode = player.process_mode
		player.process_mode = Node.PROCESS_MODE_DISABLED
	# Facade streamer and crowd do their first fill on these frames.
	for i in 3:
		await _next_drawn_frame()
	var cam := get_viewport().get_camera_3d()
	if cam and not _headless():
		var saved := cam.global_transform
		for i in WARMUP_HEADINGS:
			if not is_instance_valid(cam):
				break  # the scene was swapped out under the warm-up (quit to menu)
			var yaw := saved.basis.get_euler().y + TAU * i / WARMUP_HEADINGS
			cam.global_transform = Transform3D(Basis.from_euler(Vector3(-0.12, yaw, 0.0)), saved.origin)
			for f in WARMUP_FRAMES_PER_HEADING:
				await _next_drawn_frame()
		if is_instance_valid(cam):
			cam.global_transform = saved
	var quiet := 0
	var last := pipeline_compilations()
	var timed_out := false
	while quiet < WARMUP_QUIET_FRAMES:
		if Time.get_ticks_msec() - t0 > warmup_max_sec * 1000.0:
			timed_out = true
			break
		await _next_drawn_frame()
		var n := pipeline_compilations()
		quiet = quiet + 1 if n == last and not _crowd_filling() else 0
		last = n
	if is_instance_valid(player):
		player.process_mode = player_mode
	last_warmup = {"sec": (Time.get_ticks_msec() - t0) / 1000.0,
		"pipelines": pipeline_compilations() - p0, "timed_out": timed_out}
	if OS.is_debug_build():
		print("SceneRouter: warm-up %.1f s, %d pipelines compiled%s" % [last_warmup.sec,
			last_warmup.pipelines, " (hit the time cap)" if timed_out else ""])


## Every GPU pipeline compiled so far (all kinds). Goes up when something new is drawn.
static func pipeline_compilations() -> int:
	var total := 0
	for info in [RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_CANVAS,
			RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_MESH,
			RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SURFACE,
			RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_DRAW,
			RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SPECIALIZATION]:
		total += RenderingServer.get_rendering_info(info)
	return total


func _crowd_filling() -> bool:
	var map := get_tree().get_first_node_in_group(&"map_builder")
	if map == null or map.get("pedestrian_system") == null:
		return false
	return map.pedestrian_system.is_filling()


func _next_drawn_frame() -> void:
	if _headless():
		await get_tree().process_frame
	else:
		await RenderingServer.frame_post_draw


static func _headless() -> bool:
	return DisplayServer.get_name() == "headless"


func _fade_to(alpha: float) -> void:
	var tween := create_tween()
	tween.tween_property(_fade_rect, "modulate:a", alpha, fade_time)
	await tween.finished


## Loading screen shown over the fade while a gameplay scene loads: one of the
## assets/ui/menu/loading_N pictures plus a tip. Plain black when none exist.
const LOADING_TIPS: Array[String] = [
	"Customers text between 9 AM and 11 PM. Answer fast or they find someone else.",
	"The 47th St Food Mart sells baggies. Every sale needs one.",
	"Press {phone} to pull out your phone and {inventory} to check your pockets.",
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
	# Only the picture that is shown gets loaded.
	var pics: Array[String] = []
	if gameplay:
		for i in range(1, 4):
			var path := "res://assets/ui/menu/loading_%d.webp" % i
			if ResourceLoader.exists(path):
				pics.append(path)
	_loading_card.visible = not pics.is_empty()
	if _loading_card.visible:
		_loading_pic.texture = load(pics.pick_random())
		_loading_tip.text = Settings.keys(LOADING_TIPS.pick_random())
