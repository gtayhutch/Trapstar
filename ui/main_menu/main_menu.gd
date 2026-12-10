extends Control
## Main menu: Continue, New Game, Load Game, Settings, Credits, Quit.
## New Game and Load Game both open the slot panel on the right.
## Art and music come from UiArt paths; with none present the backdrop shader
## paints a placeholder skyline and the title is drawn in text.

enum PanelMode { NONE, NEW_GAME, LOAD_GAME }

@onready var _continue_button: Button = %ContinueButton
@onready var _new_button: Button = %NewGameButton
@onready var _load_button: Button = %LoadGameButton
@onready var _settings_button: Button = %SettingsButton
@onready var _credits_button: Button = %CreditsButton
@onready var _quit_button: Button = %QuitButton
@onready var _version_label: Label = %VersionLabel
@onready var _slot_panel: Control = %SlotPanel
@onready var _slot_title: Label = %SlotTitle
@onready var _slot_list: SaveSlotList = %SlotList
@onready var _back_button: Button = %BackButton
@onready var _confirm: ConfirmationDialog = %ConfirmDialog
@onready var _settings: SettingsMenu = %Settings
@onready var _background: TextureRect = %Background
@onready var _backdrop: ColorRect = %Backdrop
@onready var _left: Control = %Left
@onready var _title_logo: TextureRect = %TitleLogo
@onready var _title: Label = %Title
@onready var _buttons: Control = %Buttons
@onready var _music: AudioStreamPlayer = %Music

var _mode := PanelMode.NONE
var _pending: Callable
var _credits: CreditsPanel


func _ready() -> void:
	_version_label.text = "v%s" % ProjectSettings.get_setting("application/config/version", "0.0.0")
	%Subtitle.text = "%s  ·  CHICAGO" % MapNames.neighborhood().to_upper()
	_continue_button.pressed.connect(_on_continue)
	_new_button.pressed.connect(_open_slots.bind(PanelMode.NEW_GAME))
	_load_button.pressed.connect(_open_slots.bind(PanelMode.LOAD_GAME))
	_settings_button.pressed.connect(_open_settings)
	_settings.closed.connect(func(): _settings_button.grab_focus())
	_credits = CreditsPanel.new()
	add_child(_credits)
	_credits_button.pressed.connect(_open_credits)
	_credits.closed.connect(func(): _credits_button.grab_focus())
	_quit_button.pressed.connect(SceneRouter.quit_game)
	_back_button.pressed.connect(_close_slots)
	_slot_list.slot_chosen.connect(_on_slot_chosen)
	_slot_list.delete_requested.connect(func(slot): _ask(
		"Delete save in slot %d? This can't be undone." % (slot + 1),
		_slot_list.delete_slot.bind(slot)))
	_slot_list.slot_deleted.connect(_on_slot_deleted)
	_confirm.confirmed.connect(func(): if _pending.is_valid(): _pending.call())
	if OS.has_feature("web"):
		_quit_button.hide()
	_load_art()
	_close_slots()
	_play_intro()


func _load_art() -> void:
	var bg := UiArt.texture(UiArt.MENU_BACKGROUND)
	_background.texture = bg
	var mat := _backdrop.material as ShaderMaterial
	mat.set_shader_parameter("show_placeholder", bg == null)
	if bg:
		# Real art is busier than the placeholder: shade more behind the menu.
		mat.set_shader_parameter("left_shade", 0.85)
		mat.set_shader_parameter("grain", 0.04)
	var logo := UiArt.texture(UiArt.TITLE_LOGO)
	_title_logo.texture = logo
	_title_logo.visible = logo != null
	_title.visible = logo == null
	var song := UiArt.audio(UiArt.MENU_MUSIC)
	if song:
		_music.stream = song
		_music.volume_db = -30.0
		_music.play()
		create_tween().tween_property(_music, "volume_db", 0.0, 2.5)
		SceneRouter.scene_changing.connect(_fade_out_music)


func _fade_out_music(_path: String, time: float) -> void:
	create_tween().tween_property(_music, "volume_db", -40.0, time)


## Title and buttons slide in; the background drifts slowly.
func _play_intro() -> void:
	var x := _left.position.x
	_left.position.x = x - 40.0
	_left.modulate.a = 0.0
	var t := create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	t.tween_property(_left, "position:x", x, 0.9)
	t.tween_property(_left, "modulate:a", 1.0, 0.7)
	var delay := 0.25
	for b in _buttons.get_children():
		b.modulate.a = 0.0
		t.tween_property(b, "modulate:a", 1.0, 0.4).set_delay(delay)
		delay += 0.07
	if _background.texture:
		_background.pivot_offset = _background.size / 2.0
		_background.resized.connect(func(): _background.pivot_offset = _background.size / 2.0)
		var drift := create_tween().set_loops().set_trans(Tween.TRANS_SINE)
		drift.tween_property(_background, "scale", Vector2.ONE * 1.06, 30.0)
		drift.tween_property(_background, "scale", Vector2.ONE, 30.0)


func _open_credits() -> void:
	_hide_slots()  # the credits take the focus: no need to re-read the saves or refocus the menu
	_credits.open()


func _open_settings() -> void:
	_hide_slots()
	_settings.open()


func _hide_slots() -> void:
	_mode = PanelMode.NONE
	_slot_panel.hide()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and _slot_panel.visible:
		get_viewport().set_input_as_handled()
		_close_slots()


func latest_slot() -> int:
	return SaveSlotList.latest_slot()


func _refresh_main_buttons() -> void:
	var has_any := latest_slot() != -1
	_continue_button.disabled = not has_any
	_load_button.disabled = not has_any
	var first := _continue_button if has_any else _new_button
	first.grab_focus.call_deferred()


func _on_continue() -> void:
	var slot := latest_slot()
	if slot != -1:
		SceneRouter.continue_game(slot)


func _open_slots(mode: PanelMode) -> void:
	_mode = mode
	_slot_title.text = "New Game: choose a slot" if mode == PanelMode.NEW_GAME else "Load Game"
	_slot_list.allow_empty = mode == PanelMode.NEW_GAME
	_slot_list.refresh()
	_slot_panel.modulate.a = 0.0
	_slot_panel.show()
	create_tween().tween_property(_slot_panel, "modulate:a", 1.0, 0.15)
	_slot_list.focus_first.call_deferred()


func _close_slots() -> void:
	_mode = PanelMode.NONE
	_slot_panel.hide()
	_refresh_main_buttons()


func _on_slot_chosen(slot: int, info: Dictionary) -> void:
	if _mode == PanelMode.LOAD_GAME:
		if not SceneRouter.continue_game(slot):
			_ask_info("That save couldn't be read.")
	elif info.is_empty():
		SceneRouter.start_new_game(slot)
	else:
		_ask("Overwrite slot %d with a new game?" % (slot + 1),
			SceneRouter.start_new_game.bind(slot))


func _on_slot_deleted(_slot: int) -> void:
	if latest_slot() == -1 and _mode == PanelMode.LOAD_GAME:
		_close_slots()


func _ask(text: String, on_yes: Callable) -> void:
	_pending = on_yes
	_confirm.dialog_text = text
	_confirm.get_cancel_button().show()
	_confirm.popup_centered()


func _ask_info(text: String) -> void:
	_pending = Callable()
	_confirm.dialog_text = text
	_confirm.get_cancel_button().hide()
	_confirm.popup_centered()
