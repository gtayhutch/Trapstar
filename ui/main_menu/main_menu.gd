extends Control
## Main menu: Continue, New Game, Load Game, Settings (not built yet), Quit.
## New Game and Load Game both open the slot panel on the right.

enum PanelMode { NONE, NEW_GAME, LOAD_GAME }

@onready var _continue_button: Button = %ContinueButton
@onready var _new_button: Button = %NewGameButton
@onready var _load_button: Button = %LoadGameButton
@onready var _settings_button: Button = %SettingsButton
@onready var _quit_button: Button = %QuitButton
@onready var _version_label: Label = %VersionLabel
@onready var _slot_panel: Control = %SlotPanel
@onready var _slot_title: Label = %SlotTitle
@onready var _slot_list: SaveSlotList = %SlotList
@onready var _back_button: Button = %BackButton
@onready var _confirm: ConfirmationDialog = %ConfirmDialog

var _mode := PanelMode.NONE
var _pending: Callable


func _ready() -> void:
	_version_label.text = "v%s" % ProjectSettings.get_setting("application/config/version", "0.0.0")
	_continue_button.pressed.connect(_on_continue)
	_new_button.pressed.connect(_open_slots.bind(PanelMode.NEW_GAME))
	_load_button.pressed.connect(_open_slots.bind(PanelMode.LOAD_GAME))
	_settings_button.disabled = true  # Settings screen comes later.
	_settings_button.tooltip_text = "Coming soon"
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
	_close_slots()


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
	_slot_panel.show()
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
