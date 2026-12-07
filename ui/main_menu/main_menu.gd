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
@onready var _slot_list: VBoxContainer = %SlotList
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
	_confirm.confirmed.connect(func(): if _pending.is_valid(): _pending.call())
	if OS.has_feature("web"):
		_quit_button.hide()
	_refresh_main_buttons()
	_close_slots()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and _slot_panel.visible:
		get_viewport().set_input_as_handled()
		_close_slots()


## Most recently saved slot, or -1 if there are no saves.
func latest_slot() -> int:
	var best := -1
	var best_time := ""
	for slot in SaveManager.SLOT_COUNT:
		var info := SaveManager.get_slot_info(slot)
		if info.is_empty():
			continue
		var t: String = info.get("saved_at", "")
		if best == -1 or t > best_time:
			best = slot
			best_time = t
	return best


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
	_build_slot_rows()
	_slot_panel.show()


func _close_slots() -> void:
	_mode = PanelMode.NONE
	_slot_panel.hide()
	_refresh_main_buttons()


func _build_slot_rows() -> void:
	for child in _slot_list.get_children():
		child.queue_free()
	var first_focus: Button = null
	for slot in SaveManager.SLOT_COUNT:
		var info := SaveManager.get_slot_info(slot)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var main := Button.new()
		main.custom_minimum_size = Vector2(0, 80)
		main.add_theme_font_size_override("font_size", 22)
		main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		main.alignment = HORIZONTAL_ALIGNMENT_LEFT
		main.text = _slot_text(slot, info)
		if _mode == PanelMode.LOAD_GAME and info.is_empty():
			main.disabled = true
		main.pressed.connect(_on_slot_pressed.bind(slot, info))
		row.add_child(main)
		if not info.is_empty():
			var del := Button.new()
			del.text = "Delete"
			del.custom_minimum_size = Vector2(110, 80)
			del.add_theme_font_size_override("font_size", 20)
			del.pressed.connect(_ask.bind(
				"Delete save in slot %d? This can't be undone." % (slot + 1),
				_delete_slot.bind(slot)))
			row.add_child(del)
		_slot_list.add_child(row)
		if first_focus == null and not main.disabled:
			first_focus = main
	if first_focus:
		first_focus.grab_focus.call_deferred()


func _slot_text(slot: int, info: Dictionary) -> String:
	if info.is_empty():
		return "Slot %d    Empty" % (slot + 1)
	return "Slot %d    Day %d, %s    $%s\n%s" % [
		slot + 1,
		int(info.get("day", 1)),
		info.get("time", ""),
		_format_money(int(info.get("cash", 0))),
		_format_saved_at(info.get("saved_at", "")),
	]


func _on_slot_pressed(slot: int, info: Dictionary) -> void:
	if _mode == PanelMode.LOAD_GAME:
		if not SceneRouter.continue_game(slot):
			_ask_info("That save couldn't be read.")
	elif info.is_empty():
		SceneRouter.start_new_game(slot)
	else:
		_ask("Overwrite slot %d with a new game?" % (slot + 1),
			SceneRouter.start_new_game.bind(slot))


func _delete_slot(slot: int) -> void:
	SaveManager.delete_save(slot)
	if latest_slot() == -1 and _mode == PanelMode.LOAD_GAME:
		_close_slots()
	else:
		_build_slot_rows()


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


static func _format_money(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	return ("-" if n < 0 else "") + s + out


## "2026-12-07T10:25:00" -> "Saved 2026-12-07 10:25"
static func _format_saved_at(stamp: String) -> String:
	if stamp.is_empty():
		return ""
	return "Saved " + stamp.replace("T", " ").left(16)
