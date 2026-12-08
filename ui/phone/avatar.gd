class_name PhoneAvatar
extends Control
## A contact's photo when there is one, otherwise a colored circle with their initial.

var letter := ""
var tint := Color.GRAY
## Contact photo (assets/ui/phone/contact_<id>, already cut to a circle).
var photo: Texture2D


func _init(contact_id := "", diameter := 52.0) -> void:
	custom_minimum_size = Vector2(diameter, diameter)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	photo = UiIcons.tex("phone/contact_" + (contact_id if contact_id != "" else "unknown"))
	if contact_id != "":
		letter = Phone.contact_name(contact_id).left(1).to_upper()
		tint = Phone.contact_color(contact_id)


func _draw() -> void:
	var r := minf(size.x, size.y) * 0.5
	var c := size * 0.5
	if photo:
		draw_texture_rect(photo, Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0), false)
		draw_arc(c, r - 0.5, 0, TAU, 48, Color(tint, 0.9), 2.0, true)
		return
	draw_circle(c, r, tint)
	var f := UiKit.FONT_BOLD
	var fs := int(r * 1.05)
	var sz := f.get_string_size(letter, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	draw_string(f, c + Vector2(-sz.x * 0.5, fs * 0.36), letter, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
