class_name PhoneApp
extends VBoxContainer
## Base for a phone app screen. PhoneUI puts it under a title bar with a back
## button. Apps rebuild themselves in refresh(); `arg` is whatever the caller
## passed when opening it (a contact id for a message thread, for example).

## The PhoneUI that owns this screen.
var phone: Node
var arg: Variant
var title := ""
## Title bar color. Transparent keeps the phone's usual dark bar.
var bar_color := Color(0.1, 0.1, 0.11)


func _init() -> void:
	add_theme_constant_override("separation", 10)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL


## Called after the screen is added. Rebuild everything here.
func refresh() -> void:
	pass


## Rebuilds an open app on a timer (live boards) without jumping the scroll.
## Does nothing while the app isn't on screen.
func live_refresh() -> void:
	if not is_visible_in_tree():
		return
	var scroll := get_parent()
	while scroll and not scroll is ScrollContainer:
		scroll = scroll.get_parent()
	var keep := (scroll as ScrollContainer).scroll_vertical if scroll else 0
	refresh()
	if scroll:
		scroll.set_deferred("scroll_vertical", keep)


## Width of the usable screen area, for wrapped labels.
func content_width() -> float:
	return phone.inner_width() if phone else 340.0


## A tappable list row: a flat button whose content is `row`.
func list_row(row: Control, on_press: Callable, height := 76.0) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, height)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var normal := UiKit.box(Color(1, 1, 1, 0.04), 12)
	var hover := UiKit.box(Color(1, 1, 1, 0.1), 12)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	b.add_theme_stylebox_override("hover_pressed", hover)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 10
	row.offset_right = -10
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ignore_mouse(row)
	b.add_child(row)
	b.pressed.connect(on_press)
	return b


func section(text: String) -> Label:
	var l := UiKit.label(text.to_upper(), 16, UiKit.DIM, true)
	add_child(l)
	return l


func empty_note(text: String) -> Label:
	var l := UiKit.wrapped(text, 19, UiKit.DIM, content_width())
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(l)
	return l


func _ignore_mouse(n: Node) -> void:
	for c in n.get_children():
		if c is Control:
			c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_ignore_mouse(c)
