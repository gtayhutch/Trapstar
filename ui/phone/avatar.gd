class_name PhoneAvatar
extends Control
## A colored circle with a contact's first initial.

var letter := ""
var tint := Color.GRAY


func _init(contact_id := "", diameter := 52.0) -> void:
	custom_minimum_size = Vector2(diameter, diameter)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if contact_id != "":
		letter = Phone.contact_name(contact_id).left(1).to_upper()
		tint = Phone.contact_color(contact_id)


func _draw() -> void:
	var r := minf(size.x, size.y) * 0.5
	var c := size * 0.5
	draw_circle(c, r, tint)
	var f := UiKit.FONT_BOLD
	var fs := int(r * 1.05)
	var sz := f.get_string_size(letter, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	draw_string(f, c + Vector2(-sz.x * 0.5, fs * 0.36), letter, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
