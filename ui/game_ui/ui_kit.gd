class_name UiKit
extends RefCounted
## Small builders shared by the inventory and phone screens, which are made in code.

const AMBER := Color(0.96, 0.66, 0.22)
const TEXT := Color(0.9, 0.88, 0.83)
const DIM := Color(0.58, 0.56, 0.52)
const GOOD := Color(0.45, 0.8, 0.45)
const BAD := Color(0.9, 0.38, 0.32)
const PANEL := Color(0.055, 0.055, 0.06, 0.94)
const FONT_HEAD := preload("res://assets/fonts/Oswald-Variable.ttf")
const FONT_BOLD := preload("res://assets/fonts/Barlow-SemiBold.ttf")


static func label(text: String, size := 20, color := TEXT, bold := false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if bold:
		l.add_theme_font_override("font", FONT_BOLD)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func header(text: String, size := 30, color := TEXT) -> Label:
	var l := label(text, size, color)
	l.add_theme_font_override("font", FONT_HEAD)
	return l


## A label that wraps. Needs a minimum width (an autowrap Label with none can hang layout).
static func wrapped(text: String, size := 20, color := TEXT, min_width := 120.0) -> Label:
	var l := label(text, size, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = min_width
	return l


static func box(color: Color, radius := 8, border := 0, border_color := Color.TRANSPARENT) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(radius)
	if border > 0:
		sb.set_border_width_all(border)
		sb.border_color = border_color
	sb.anti_aliasing = true
	return sb


static func panel(color: Color, radius := 8, pad := 12) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := box(color, radius)
	sb.set_content_margin_all(pad)
	p.add_theme_stylebox_override("panel", sb)
	return p


static func margin(all := 12) -> MarginContainer:
	var m := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, all)
	return m


static func vbox(sep := 8) -> VBoxContainer:
	var b := VBoxContainer.new()
	b.add_theme_constant_override("separation", sep)
	return b


static func hbox(sep := 8) -> HBoxContainer:
	var b := HBoxContainer.new()
	b.add_theme_constant_override("separation", sep)
	return b


## A flat button for phone screens: rounded, colored, no theme border.
static func flat_button(text: String, color: Color, size := 20, text_color := Color.WHITE) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_ALL  # keyboard and pad can reach it
	b.add_theme_font_size_override("font_size", size)
	b.add_theme_font_override("font", FONT_BOLD)
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(state, text_color)
	var normal := box(color, 10)
	normal.content_margin_left = 14
	normal.content_margin_right = 14
	normal.content_margin_top = 6
	normal.content_margin_bottom = 6
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = color.lightened(0.15)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = color.darkened(0.2)
	var disabled := normal.duplicate() as StyleBoxFlat
	disabled.bg_color = Color(color.darkened(0.5), 0.6)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("hover_pressed", pressed)
	b.add_theme_stylebox_override("disabled", disabled)
	# A visible ring for keyboard and pad focus, so Enter/Space never fires an unseen button.
	var focus := StyleBoxFlat.new()
	focus.draw_center = false
	focus.border_color = AMBER
	focus.set_border_width_all(2)
	focus.set_corner_radius_all(10)
	focus.expand_margin_left = 2
	focus.expand_margin_right = 2
	focus.expand_margin_top = 2
	focus.expand_margin_bottom = 2
	b.add_theme_stylebox_override("focus", focus)
	b.add_theme_color_override("font_disabled_color", Color(text_color, 0.4))
	return b


static func clear(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()


static func money(amount: int) -> String:
	var s := str(absi(amount))
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	return ("-$" if amount < 0 else "$") + s + out
