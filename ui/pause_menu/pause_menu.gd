extends CanvasLayer
## Autoload "PauseMenu". Esc (the "pause" action) during gameplay pauses the
## game and opens this menu. It is off on the splash and main menu.
##
## Gameplay UI that also uses Esc (shop windows and so on) should close itself
## in _unhandled_input and mark the event handled; the pause menu then waits
## for the next press.

signal opened
signal closed

@onready var _root: Control = %Root
@onready var _main_panel: Control = %MainPanel
@onready var _status_label: Label = %StatusLabel
@onready var _message_label: Label = %MessageLabel
@onready var _resume_button: Button = %ResumeButton
@onready var _save_button: Button = %SaveButton
@onready var _load_button: Button = %LoadButton
@onready var _settings_button: Button = %SettingsButton
@onready var _menu_button: Button = %QuitToMenuButton
@onready var _desktop_button: Button = %QuitToDesktopButton
@onready var _load_panel: Control = %LoadPanel
@onready var _slot_list: SaveSlotList = %SlotList
@onready var _load_back_button: Button = %LoadBackButton
@onready var _confirm: ConfirmationDialog = %ConfirmDialog
@onready var _settings: SettingsMenu = %Settings

var is_open := false
var _on_yes: Callable
var _on_alt: Callable
var _alt_button: Button
## "Unstuck": takes the player home when they're wedged somewhere they can't leave.
var _unstuck_button: Button


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 100
	_root.hide()
	_resume_button.pressed.connect(close)
	_save_button.pressed.connect(_on_save)
	_load_button.pressed.connect(_open_load)
	_settings_button.pressed.connect(_open_settings)
	_settings.closed.connect(_on_settings_closed)
	_menu_button.pressed.connect(_ask_quit.bind(false))
	_desktop_button.pressed.connect(_ask_quit.bind(true))
	_load_back_button.pressed.connect(_close_load)
	_slot_list.slot_chosen.connect(_on_slot_chosen)
	_slot_list.delete_requested.connect(func(slot): _ask(
		"Delete save in slot %d? This can't be undone." % (slot + 1), "Delete",
		_slot_list.delete_slot.bind(slot)))
	_alt_button = _confirm.add_button("Quit Without Saving", true, "alt")
	_confirm.confirmed.connect(func(): if _on_yes.is_valid(): _on_yes.call())
	_confirm.custom_action.connect(_on_confirm_alt)
	if OS.has_feature("web"):
		_desktop_button.hide()
	_unstuck_button = _settings_button.duplicate() as Button
	_unstuck_button.unique_name_in_owner = false
	_unstuck_button.name = "UnstuckButton"
	_unstuck_button.text = "Unstuck (Go Home)"
	_settings_button.add_sibling(_unstuck_button)
	_unstuck_button.pressed.connect(func(): _ask(
		"Stuck somewhere? You'll walk back home. Time doesn't skip and nothing is lost.",
		"Go Home", _unstuck))


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("pause"):
		return
	if is_open:
		get_viewport().set_input_as_handled()
		if _settings.visible:
			_settings.close()
		elif _load_panel.visible:
			_close_load()
		else:
			close()
	elif can_open():
		get_viewport().set_input_as_handled()
		open()


## True while a gameplay scene is up and no scene change is running.
func can_open() -> bool:
	var scene := get_tree().current_scene
	if scene == null or SceneRouter.is_busy():
		return false
	return not scene.scene_file_path in [SceneRouter.SPLASH_SCENE, SceneRouter.MENU_SCENE, SceneRouter.CHARACTER_SCENE]


func open() -> void:
	if is_open:
		return
	is_open = true
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_refresh_status()
	_message_label.text = ""
	_unstuck_button.visible = get_tree().get_first_node_in_group(&"game_level") != null
	# Not while a sleep or blackout fade is running: it moves the player itself.
	var ui := get_node_or_null("/root/GameUI")
	_unstuck_button.disabled = ui != null and ui.get("needs") != null and ui.needs.is_busy()
	_close_load(false)
	_root.show()
	_resume_button.grab_focus.call_deferred()
	opened.emit()


func close() -> void:
	if not is_open:
		return
	is_open = false
	_settings.close()
	_root.hide()
	_confirm.hide()
	get_tree().paused = false
	_recapture_player_mouse()
	closed.emit()


## Closes without resuming play, for when the scene is about to change.
func _unstuck() -> void:
	close()
	get_tree().call_group(&"shop_menu", &"close_menu")  # hands the controls back first
	get_tree().call_group(&"game_level", &"send_player_home")
	SliceUtil.toast(get_tree(), "You made your way back home.")


func _close_for_scene_change() -> void:
	is_open = false
	_root.hide()
	_confirm.hide()


func _open_settings() -> void:
	_main_panel.hide()
	_settings.open()


func _on_settings_closed() -> void:
	_main_panel.show()
	if is_open:
		_settings_button.grab_focus.call_deferred()


func _refresh_status() -> void:
	_status_label.text = "Day %d, %s    %s    Slot %d" % [
		GameClock.day, GameClock.get_time_string(),
		SaveSlotList.format_money(Economy.cash), SaveManager.current_slot + 1]


func _on_save() -> void:
	var ok := SaveManager.save_game()
	_message_label.text = ("Saved to slot %d." % (SaveManager.current_slot + 1)) if ok else "Save failed."


func _open_load() -> void:
	_slot_list.current_slot = SaveManager.current_slot
	_slot_list.refresh()
	_main_panel.hide()
	_load_panel.show()
	_slot_list.focus_first.call_deferred()


func _close_load(refocus := true) -> void:
	_load_panel.hide()
	_main_panel.show()
	if is_open and refocus:
		_load_button.grab_focus.call_deferred()


func _on_slot_chosen(slot: int, _info: Dictionary) -> void:
	_ask("Load slot %d? Anything you haven't saved will be lost." % (slot + 1), "Load",
		func():
			_close_for_scene_change()
			if not SceneRouter.continue_game(slot):
				open()
				_message_label.text = "That save couldn't be read.")


func _ask_quit(to_desktop: bool) -> void:
	var leave := func():
		_close_for_scene_change()
		if to_desktop:
			SceneRouter.quit_game()
		else:
			SceneRouter.go_to_menu()
	var save_then_leave := func():
		if SaveManager.save_game():
			leave.call()
		else:
			# Don't quit on a failed write: the player would lose everything since the last save.
			_message_label.text = "Couldn't save the game. Check disk space, or quit without saving."
	var where := "the desktop" if to_desktop else "the main menu"
	_ask("Quit to %s? Save first so you don't lose progress." % where,
		"Save and Quit", save_then_leave, leave)


## Shows the confirm dialog. alt adds a "Quit Without Saving" style button.
func _ask(text: String, yes_text: String, on_yes: Callable, alt: Callable = Callable()) -> void:
	_on_yes = on_yes
	_on_alt = alt
	_confirm.dialog_text = text
	_confirm.ok_button_text = yes_text
	_alt_button.visible = alt.is_valid()
	_confirm.popup_centered()


func _on_confirm_alt(action: StringName) -> void:
	if action == &"alt" and _on_alt.is_valid():
		_confirm.hide()
		_on_alt.call()


func _recapture_player_mouse() -> void:
	for node in get_tree().get_nodes_in_group("player"):
		if node.has_method("capture_mouse") and not node.get("input_locked"):
			node.capture_mouse()
			return
