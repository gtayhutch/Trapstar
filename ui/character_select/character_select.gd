class_name CharacterSelect
extends Control
## Character Select, opened by New Game after a save slot is picked.
## Four character slots (locked ones say "Coming soon"), five outfits each, a name, and a
## live 3D preview the player can turn by dragging and try the character's moves on.
## Start saves the new game to its slot and enters the world, with the first-time
## tutorial on unless unticked.

const ACCENT := Color("f0a030")
const CARD_SIZE := Vector2(138, 184)
const OUTFIT_BUTTON := Vector2(64, 52)
const TURN_SPEED := 0.01
## Clips that play once in the preview, then go back to idle.
const ONE_SHOTS: Array[StringName] = [&"greet", &"sit", &"right_hook", &"left_haymaker"]

@onready var _name_edit: LineEdit = %NameEdit
@onready var _random_name_button: Button = %RandomNameButton
@onready var _cards: HBoxContainer = %Cards
@onready var _character_name: Label = %CharacterName
@onready var _outfits: HBoxContainer = %Outfits
@onready var _outfit_prev: Button = %OutfitPrev
@onready var _outfit_next: Button = %OutfitNext
@onready var _outfit_name: Label = %OutfitName
@onready var _clips: HFlowContainer = %Clips
@onready var _tutorial_toggle: CheckButton = %TutorialToggle
@onready var _back_button: Button = %BackButton
@onready var _start_button: Button = %StartButton
@onready var _preview: SubViewportContainer = %Preview
@onready var _turntable: Node3D = %Turntable
@onready var _character: PlayerModel = %Character
@onready var _panel: Control = %Panel
@onready var _music: AudioStreamPlayer = %Music

var character_id := PlayerCharacters.DEFAULT_ID
var outfit := 0
var _card_buttons: Array[Button] = []
var _outfit_buttons: Array[Button] = []
var _clip_buttons := {}  # StringName -> Button
var _dragging := false
var _target_turn := 0.0


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_name_edit.max_length = PlayerProfile.MAX_NAME_LENGTH
	_name_edit.placeholder_text = "Your name"
	_name_edit.text = PlayerProfile.random_name()
	_name_edit.text_changed.connect(func(_t: String) -> void: _refresh_start())
	# Enter with an empty name stays in the box (the Start button is disabled then).
	_name_edit.text_submitted.connect(func(_t: String) -> void: if not _start_button.disabled: _start_button.grab_focus())
	_random_name_button.pressed.connect(_on_random_name)
	_outfit_prev.pressed.connect(func() -> void: step_outfit(-1))
	_outfit_next.pressed.connect(func() -> void: step_outfit(1))
	_back_button.pressed.connect(_on_back)
	_start_button.pressed.connect(_on_start)
	_tutorial_toggle.button_pressed = true
	_preview.gui_input.connect(_on_preview_input)
	_character.clip_finished.connect(_on_clip_finished)
	_build_cards()
	_build_outfits()
	_build_clips()
	select_character(PlayerCharacters.DEFAULT_ID)
	_play_intro()
	_start_music()
	_name_edit.grab_focus.call_deferred()


func _process(delta: float) -> void:
	if not _dragging:
		_turntable.rotation.y = lerp_angle(_turntable.rotation.y, _target_turn, 1.0 - exp(-4.0 * delta))


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_back()


## Picks a character slot. Locked slots are refused (returns false).
func select_character(id: String) -> bool:
	if not PlayerCharacters.is_unlocked(id):
		return false
	var changed := id != character_id
	character_id = id
	if changed:
		outfit = 0
	_show()
	if changed:
		_play_clip(&"greet")
	return true


## Picks an outfit of the current character (wraps around).
func select_outfit(index: int) -> void:
	outfit = wrapi(index, 0, PlayerCharacters.outfit_count(character_id))
	_show()


func step_outfit(delta: int) -> void:
	select_outfit(outfit + delta)


func get_player_name() -> String:
	return PlayerProfile.clean_name(_name_edit.text)


func set_player_name(text: String) -> void:
	_name_edit.text = text
	_refresh_start()


## Saves the character and starts the game. Returns false if the name is empty.
func confirm() -> bool:
	if get_player_name() == "" or SceneRouter.is_busy():
		return false
	PlayerProfile.set_identity(get_player_name(), character_id, outfit)
	if _tutorial_toggle.button_pressed:
		PlayerProfile.start_tutorial()
	else:
		PlayerProfile.finish_tutorial()
	SceneRouter.enter_new_game()
	return true


func set_tutorial_enabled(on: bool) -> void:
	_tutorial_toggle.button_pressed = on


## Plays one of the character's clips in the preview (as the move buttons do).
func preview_clip(clip: StringName) -> void:
	_play_clip(clip)


func _on_start() -> void:
	if not confirm():
		Sfx.play_ui(self, Sfx.ERROR)
		_name_edit.grab_focus()


func _on_back() -> void:
	if not SceneRouter.is_busy():
		SceneRouter.go_to_menu()


func _on_random_name() -> void:
	var current := _name_edit.text
	var n := current
	for i in 8:
		n = PlayerProfile.random_name()
		if n != current:
			break
	set_player_name(n)


func _on_preview_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
		if not event.pressed:
			_target_turn = _turntable.rotation.y
	elif event is InputEventMouseMotion and _dragging:
		_turntable.rotation.y += event.relative.x * TURN_SPEED
		_target_turn = _turntable.rotation.y


func _on_clip_finished(clip: StringName) -> void:
	if clip in ONE_SHOTS:
		_play_clip(&"idle")


func _play_clip(clip: StringName) -> void:
	_character.play(clip)
	for c: StringName in _clip_buttons:
		(_clip_buttons[c] as Button).set_pressed_no_signal(c == _character.current_clip())


# --- Building the menu -----------------------------------------------------

func _build_cards() -> void:
	for child in _cards.get_children():
		child.queue_free()
	_card_buttons.clear()
	var group := ButtonGroup.new()
	for i in PlayerCharacters.count():
		var s: Dictionary = PlayerCharacters.SLOTS[i]
		var unlocked := PlayerCharacters.is_unlocked(s.id)
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = group
		b.custom_minimum_size = CARD_SIZE
		b.focus_mode = Control.FOCUS_ALL
		b.disabled = not unlocked
		b.tooltip_text = str(s.name) if unlocked else "Coming soon"
		b.pressed.connect(select_character.bind(str(s.id)))
		_style_card(b, unlocked)
		var box := VBoxContainer.new()
		box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		box.offset_left = 6
		box.offset_top = 6
		box.offset_right = -6
		box.offset_bottom = -6
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_theme_constant_override("separation", 4)
		b.add_child(box)
		var pic := TextureRect.new()
		pic.size_flags_vertical = Control.SIZE_EXPAND_FILL
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		pic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var portrait := str(s.portrait)
		if unlocked and portrait != "" and ResourceLoader.exists(portrait):
			pic.texture = load(portrait)
		box.add_child(pic)
		if pic.texture == null:
			var mark := Label.new()
			mark.text = "?" if not unlocked else str(s.name).left(1)
			mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			mark.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			mark.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			mark.add_theme_font_size_override("font_size", 64)
			mark.add_theme_color_override("font_color", Color(1, 1, 1, 0.18))
			pic.add_child(mark)
		var label := Label.new()
		label.text = str(s.name) if unlocked else "Coming soon"
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.theme_type_variation = &"DimLabel" if not unlocked else &""
		label.add_theme_font_size_override("font_size", 17)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(label)
		_cards.add_child(b)
		_card_buttons.append(b)


func _build_outfits() -> void:
	for child in _outfits.get_children():
		child.queue_free()
	_outfit_buttons.clear()
	var group := ButtonGroup.new()
	for i in PlayerCharacters.OUTFITS_PER_CHARACTER:
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = group
		b.text = str(i + 1)
		b.custom_minimum_size = OUTFIT_BUTTON
		b.add_theme_font_size_override("font_size", 24)
		b.pressed.connect(select_outfit.bind(i))
		_outfits.add_child(b)
		_outfit_buttons.append(b)


func _build_clips() -> void:
	for child in _clips.get_children():
		child.queue_free()
	_clip_buttons.clear()
	var group := ButtonGroup.new()
	for c: Array in PlayerCharacters.CLIPS:
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = group
		b.text = c[1]
		b.custom_minimum_size = Vector2(0, 44)
		b.add_theme_font_size_override("font_size", 18)
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(_play_clip.bind(c[0]))
		_clips.add_child(b)
		_clip_buttons[c[0]] = b


func _show() -> void:
	if _character.character_id != character_id or _character.outfit != outfit or _character.model == null:
		_character.show_outfit(character_id, outfit)
	var count := PlayerCharacters.outfit_count(character_id)
	for i in _card_buttons.size():
		_card_buttons[i].set_pressed_no_signal(PlayerCharacters.SLOTS[i].id == character_id)
	for i in _outfit_buttons.size():
		# Outfits not made yet stay in the row, locked, so every character shows five slots.
		_outfit_buttons[i].disabled = i >= count
		_outfit_buttons[i].tooltip_text = "" if i < count else "Coming soon"
		_outfit_buttons[i].set_pressed_no_signal(i == outfit)
	_character_name.text = PlayerCharacters.display_name(character_id)
	_outfit_name.text = PlayerCharacters.outfit_name(character_id, outfit)
	for c: StringName in _clip_buttons:
		var b: Button = _clip_buttons[c]
		b.visible = _character.has_clip(c)
		b.set_pressed_no_signal(c == _character.current_clip())
	_refresh_start()


func _style_card(b: Button, unlocked: bool) -> void:
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.09, 0.085, 0.08, 0.95) if unlocked else Color(0.06, 0.06, 0.06, 0.7)
		sb.set_corner_radius_all(6)
		var w := 2
		var border := Color(1, 1, 1, 0.12)
		match state:
			"hover":
				border = Color(1, 1, 1, 0.6)
			"pressed", "hover_pressed":
				border = ACCENT
				w = 4
				sb.bg_color = Color(0.16, 0.12, 0.07, 0.95)
			"focus":
				sb.draw_center = false
				border = Color(1, 1, 1, 0.9)
				sb.expand_margin_left = 3
				sb.expand_margin_right = 3
				sb.expand_margin_top = 3
				sb.expand_margin_bottom = 3
			"disabled":
				border = Color(1, 1, 1, 0.06)
		sb.border_color = border
		sb.set_border_width_all(w)
		b.add_theme_stylebox_override(state, sb)


func _refresh_start() -> void:
	_start_button.disabled = get_player_name() == ""


# --- Presentation ----------------------------------------------------------

func _play_intro() -> void:
	var x := _panel.position.x
	_panel.position.x = x + 60.0
	_panel.modulate.a = 0.0
	var t := create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	t.tween_property(_panel, "position:x", x, 0.7)
	t.tween_property(_panel, "modulate:a", 1.0, 0.5)
	_turntable.rotation.y = -0.9
	_target_turn = 0.35


func _start_music() -> void:
	var song := UiArt.audio(UiArt.MENU_MUSIC)
	if song == null:
		return
	_music.stream = song
	_music.volume_db = -30.0
	_music.play()
	create_tween().tween_property(_music, "volume_db", -6.0, 2.0)
	SceneRouter.scene_changing.connect(_fade_out_music)


func _fade_out_music(_path: String, time: float) -> void:
	create_tween().tween_property(_music, "volume_db", -40.0, time)
