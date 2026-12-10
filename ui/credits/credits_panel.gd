class_name CreditsPanel
extends Control
## Full-screen credits list over the main menu. The text comes from
## res://data/credits.json, so licence attributions live in one place.
## Esc, the Back button or a click outside the card closes it.

signal closed

const CREDITS_PATH := "res://data/credits.json"

var _back: Button
var _scroll: ScrollContainer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	hide()
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.75)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			close())
	add_child(shade)
	var card := UiKit.panel(Color(0.07, 0.07, 0.08, 0.97), 12, 28)
	card.set_anchors_preset(Control.PRESET_CENTER)
	card.custom_minimum_size = Vector2(820, 640)
	card.position = -card.custom_minimum_size / 2.0
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(card)
	var v := UiKit.vbox(14)
	card.add_child(v)
	v.add_child(UiKit.header("Credits", 40))
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	v.add_child(_scroll)
	var list := UiKit.vbox(6)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(list)
	for section in sections():
		var head := UiKit.label(String(section.get("title", "")).to_upper(), 18, UiKit.AMBER, true)
		head.add_theme_constant_override("line_spacing", 0)
		list.add_child(head)
		if section.has("note"):
			list.add_child(UiKit.wrapped(String(section.note), 15, UiKit.DIM, 700))
		for line in section.get("lines", []):
			list.add_child(UiKit.wrapped(String(line), 18, UiKit.TEXT, 700))
		var gap := Control.new()
		gap.custom_minimum_size.y = 12
		list.add_child(gap)
	_back = Button.new()
	_back.text = "Back"
	_back.custom_minimum_size = Vector2(160, 48)
	_back.size_flags_horizontal = Control.SIZE_SHRINK_END
	_back.pressed.connect(close)
	# The only thing to focus here: keep Tab and the arrows from reaching the menu behind.
	var self_path := NodePath(".")
	_back.focus_neighbor_left = self_path
	_back.focus_neighbor_right = self_path
	_back.focus_neighbor_top = self_path
	_back.focus_neighbor_bottom = self_path
	_back.focus_next = self_path
	_back.focus_previous = self_path
	v.add_child(_back)


## The credit sections from the JSON file (empty if it's missing or broken).
static func sections() -> Array:
	var text := FileAccess.get_file_as_string(CREDITS_PATH)
	var parsed: Variant = JSON.parse_string(text) if text != "" else null
	if parsed is Dictionary and parsed.get("sections") is Array:
		return parsed.sections
	push_warning("Credits: %s is missing or broken" % CREDITS_PATH)
	return []


func open() -> void:
	show()
	_scroll.scroll_vertical = 0
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.15)
	_back.grab_focus.call_deferred()


func close() -> void:
	if not visible:
		return
	hide()
	closed.emit()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	# Arrow keys and a pad's d-pad scroll the list.
	if event.is_action_pressed("ui_down", true) or event.is_action_pressed("ui_up", true):
		_scroll.scroll_vertical += 60 if event.is_action("ui_down") else -60
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()
