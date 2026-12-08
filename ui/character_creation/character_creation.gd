class_name CharacterCreation
extends Control
## Character Creation, opened by New Game after a save slot is picked.
## Name, head style, skin tone, hair colour, outfit and its colours, with a live
## 3D preview the player can turn by dragging. Start saves the new game to its
## slot and enters the world, with the first-time tutorial on unless unticked.

const ROWS: Array[Dictionary] = [
	{"key": "face", "label": "Head", "kind": "stepper"},
	{"key": "skin", "label": "Skin tone", "kind": "swatch"},
	{"key": "hair", "label": "Hair colour", "kind": "swatch"},
	{"key": "outfit", "label": "Outfit", "kind": "stepper"},
	{"key": "top", "label": "Top colour", "kind": "swatch"},
	{"key": "bottom", "label": "Bottom colour", "kind": "swatch"},
]
const ACCENT := Color("f0a030")
const SWATCH_SIZE := Vector2(42, 42)
const TURN_SPEED := 0.01

@onready var _name_edit: LineEdit = %NameEdit
@onready var _random_name_button: Button = %RandomNameButton
@onready var _rows: VBoxContainer = %Rows
@onready var _tutorial_toggle: CheckButton = %TutorialToggle
@onready var _back_button: Button = %BackButton
@onready var _randomize_button: Button = %RandomizeButton
@onready var _start_button: Button = %StartButton
@onready var _preview: SubViewportContainer = %Preview
@onready var _turntable: Node3D = %Turntable
@onready var _character: Node3D = %Character
@onready var _panel: Control = %Panel
@onready var _music: AudioStreamPlayer = %Music

var look: Dictionary = CharacterLook.default_look()
var _material: ShaderMaterial
var _value_labels := {}  # key -> Label (steppers)
var _swatches := {}  # key -> Array[Button]
var _dragging := false
var _target_turn := 0.0


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	look = CharacterLook.random_look()
	_name_edit.max_length = PlayerProfile.MAX_NAME_LENGTH
	_name_edit.placeholder_text = "Your name"
	_name_edit.text = PlayerProfile.random_name()
	_name_edit.text_changed.connect(func(_t: String) -> void: _refresh_start())
	_name_edit.text_submitted.connect(func(_t: String) -> void: _start_button.grab_focus())
	_random_name_button.pressed.connect(_on_random_name)
	_randomize_button.pressed.connect(_on_randomize)
	_back_button.pressed.connect(_on_back)
	_start_button.pressed.connect(_on_start)
	_tutorial_toggle.button_pressed = true
	_preview.gui_input.connect(_on_preview_input)
	_build_rows()
	# The character builds its model in its own _ready, which has run by now.
	_material = CharacterLook.dress(_character, look)
	_refresh_all()
	_play_intro()
	_start_music()
	_name_edit.grab_focus.call_deferred()


func _process(delta: float) -> void:
	if not _dragging:
		# Ease toward the chosen angle (Randomize spins the character once).
		_turntable.rotation.y = lerp_angle(_turntable.rotation.y, _target_turn, 1.0 - exp(-4.0 * delta))


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_back()


## Changes one choice and updates the preview and the menu.
func set_choice(key: String, index: int) -> void:
	var count := CharacterLook.option_count(key)
	look[key] = wrapi(index, 0, count)
	CharacterLook.apply(_material, look)
	_refresh_all()


func step_choice(key: String, delta: int) -> void:
	set_choice(key, int(look[key]) + delta)


func get_player_name() -> String:
	return PlayerProfile.clean_name(_name_edit.text)


func set_player_name(text: String) -> void:
	_name_edit.text = text
	_refresh_start()


## Saves the character and starts the game. Returns false if the name is empty.
func confirm() -> bool:
	if get_player_name() == "" or SceneRouter.is_busy():
		return false
	PlayerProfile.set_identity(get_player_name(), look)
	if _tutorial_toggle.button_pressed:
		PlayerProfile.start_tutorial()
	else:
		PlayerProfile.finish_tutorial()
	SceneRouter.enter_new_game()
	return true


func set_tutorial_enabled(on: bool) -> void:
	_tutorial_toggle.button_pressed = on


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


func _on_randomize() -> void:
	look = CharacterLook.random_look()
	CharacterLook.apply(_material, look)
	_refresh_all()
	_target_turn += TAU


func _on_preview_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
		if not event.pressed:
			_target_turn = _turntable.rotation.y
	elif event is InputEventMouseMotion and _dragging:
		_turntable.rotation.y += event.relative.x * TURN_SPEED
		_target_turn = _turntable.rotation.y


# --- Menu rows -------------------------------------------------------------

func _build_rows() -> void:
	for child in _rows.get_children():
		child.queue_free()
	for row: Dictionary in ROWS:
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 4)
		_rows.add_child(box)
		var label := Label.new()
		label.text = row.label
		label.theme_type_variation = &"DimLabel"
		box.add_child(label)
		if row.kind == "stepper":
			box.add_child(_make_stepper(row.key))
		else:
			box.add_child(_make_swatches(row.key))


func _make_stepper(key: String) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	var prev := Button.new()
	prev.text = "<"
	prev.custom_minimum_size = Vector2(56, 48)
	prev.pressed.connect(step_choice.bind(key, -1))
	h.add_child(prev)
	var value := Label.new()
	value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value.theme_type_variation = &"AccentLabel"
	value.add_theme_font_size_override("font_size", 26)
	h.add_child(value)
	var next := Button.new()
	next.text = ">"
	next.custom_minimum_size = Vector2(56, 48)
	next.pressed.connect(step_choice.bind(key, 1))
	h.add_child(next)
	_value_labels[key] = value
	return h


func _make_swatches(key: String) -> Control:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 8)
	flow.add_theme_constant_override("v_separation", 8)
	var group := ButtonGroup.new()
	var buttons: Array[Button] = []
	for i in CharacterLook.option_count(key):
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = group
		b.custom_minimum_size = SWATCH_SIZE
		b.focus_mode = Control.FOCUS_ALL
		b.pressed.connect(set_choice.bind(key, i))
		if i == 0 and key in ["hair", "top", "bottom"]:
			b.tooltip_text = "Original"
		flow.add_child(b)
		buttons.append(b)
	_swatches[key] = buttons
	return flow


func _refresh_all() -> void:
	for key: String in _value_labels:
		var list: Array = CharacterLook.FACES if key == "face" else CharacterLook.OUTFITS
		_value_labels[key].text = list[int(look[key])].name
	for key: String in _swatches:
		var buttons: Array = _swatches[key]
		for i in buttons.size():
			var b: Button = buttons[i]
			_style_swatch(b, CharacterLook.swatch(key, i, look), i == 0 and key != "skin")
			b.set_pressed_no_signal(i == int(look[key]))
	_refresh_start()


func _style_swatch(b: Button, color: Color, is_original: bool) -> void:
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = color
		sb.set_corner_radius_all(4)
		var w := 2
		var border := Color(0, 0, 0, 0.6)
		match state:
			"hover":
				border = Color(1, 1, 1, 0.7)
			"pressed", "hover_pressed":
				border = ACCENT
				w = 4
			"focus":
				sb.draw_center = false
				border = Color(1, 1, 1, 0.9)
				w = 2
				sb.expand_margin_left = 3
				sb.expand_margin_right = 3
				sb.expand_margin_top = 3
				sb.expand_margin_bottom = 3
		sb.border_color = border
		sb.set_border_width_all(w)
		b.add_theme_stylebox_override(state, sb)
	# "Original" swatches show the painted colour with a small mark on them.
	b.text = "•" if is_original else ""
	b.add_theme_color_override("font_color", Color(1, 1, 1, 0.8) if color.get_luminance() < 0.5 else Color(0, 0, 0, 0.7))
	b.add_theme_color_override("font_pressed_color", b.get_theme_color("font_color"))
	b.add_theme_color_override("font_hover_color", b.get_theme_color("font_color"))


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
	SceneRouter.scene_changing.connect(func(_p: String, time: float) -> void:
		create_tween().tween_property(_music, "volume_db", -40.0, time))
