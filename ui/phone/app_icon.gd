class_name PhoneAppIcon
extends Button
## A home screen app tile: rounded colored square, a drawn symbol, a label
## under it, and a red badge with a count.

var glyph := ""
var tint := Color.GRAY
## assets/ui/phone/app_<glyph> when present (corners already rounded).
var art: Texture2D
var badge := 0:
	set(value):
		badge = value
		queue_redraw()

const TILE := 84.0


func _init(app_glyph: String, app_name: String, color: Color) -> void:
	glyph = app_glyph
	tint = color
	art = UiIcons.tex("phone/app_" + app_glyph)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	text = ""
	flat = true
	focus_mode = Control.FOCUS_NONE
	custom_minimum_size = Vector2(108, 118)
	tooltip_text = app_name
	for s in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		add_theme_stylebox_override(s, StyleBoxEmpty.new())
	var l := UiKit.label(app_name, 17, Color.WHITE, true)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	l.offset_top = -24
	add_child(l)
	mouse_entered.connect(queue_redraw)
	mouse_exited.connect(queue_redraw)


func _draw() -> void:
	var o := Vector2((size.x - TILE) * 0.5, 2)
	var r := Rect2(o, Vector2(TILE, TILE))
	var col := tint.lightened(0.12) if is_hovered() else tint
	if art:
		draw_texture_rect(art, r, false, Color(1.12, 1.12, 1.12) if is_hovered() else Color.WHITE)
		_draw_badge(o)
		return
	draw_style_box(UiKit.box(col, 20), r)
	var c := r.get_center()
	var s := TILE
	var w := Color.WHITE
	match glyph:
		"messages":
			draw_style_box(UiKit.box(w, 14), Rect2(c + Vector2(-0.3, -0.24) * s, Vector2(0.6, 0.42) * s))
			draw_colored_polygon(PackedVector2Array([c + Vector2(-0.16, 0.14) * s, c + Vector2(-0.02, 0.14) * s, c + Vector2(-0.2, 0.3) * s]), w)
			for k in 3:
				draw_circle(c + Vector2(-0.14 + k * 0.14, -0.03) * s, s * 0.035, col)
		"contacts":
			draw_circle(c + Vector2(0, -0.12) * s, s * 0.14, w)
			draw_style_box(UiKit.box(w, 18), Rect2(c + Vector2(-0.26, 0.06) * s, Vector2(0.52, 0.26) * s))
		"deals":
			draw_style_box(UiKit.box(w, 6), Rect2(c + Vector2(-0.22, -0.28) * s, Vector2(0.44, 0.56) * s))
			draw_style_box(UiKit.box(col.darkened(0.3), 3), Rect2(c + Vector2(-0.1, -0.33) * s, Vector2(0.2, 0.1) * s))
			for k in 3:
				var y := -0.1 + k * 0.13
				draw_circle(c + Vector2(-0.12, y) * s, s * 0.03, col)
				draw_line(c + Vector2(-0.05, y) * s, c + Vector2(0.14, y) * s, col, s * 0.04)
		"bank":
			draw_colored_polygon(PackedVector2Array([c + Vector2(-0.3, -0.12) * s, c + Vector2(0, -0.3) * s, c + Vector2(0.3, -0.12) * s]), w)
			for k in 4:
				draw_rect(Rect2(c + Vector2(-0.24 + k * 0.145, -0.08) * s, Vector2(0.07, 0.28) * s), w)
			draw_rect(Rect2(c + Vector2(-0.3, 0.22) * s, Vector2(0.6, 0.07) * s), w)
		"map":
			draw_circle(c + Vector2(0, -0.1) * s, s * 0.2, w)
			draw_colored_polygon(PackedVector2Array([c + Vector2(-0.17, -0.0) * s, c + Vector2(0.17, -0.0) * s, c + Vector2(0, 0.32) * s]), w)
			draw_circle(c + Vector2(0, -0.1) * s, s * 0.08, col)
		"transit":
			draw_style_box(UiKit.box(w, 10), Rect2(c + Vector2(-0.24, -0.3) * s, Vector2(0.48, 0.5) * s))
			draw_style_box(UiKit.box(col, 4), Rect2(c + Vector2(-0.17, -0.22) * s, Vector2(0.34, 0.17) * s))
			draw_circle(c + Vector2(-0.12, 0.08) * s, s * 0.045, col)
			draw_circle(c + Vector2(0.12, 0.08) * s, s * 0.045, col)
			draw_line(c + Vector2(-0.14, 0.22) * s, c + Vector2(-0.26, 0.34) * s, w, s * 0.05)
			draw_line(c + Vector2(0.14, 0.22) * s, c + Vector2(0.26, 0.34) * s, w, s * 0.05)
		"weather":
			# Sun peeking over a cloud.
			draw_circle(c + Vector2(0.1, -0.1) * s, s * 0.16, Color(1.0, 0.82, 0.3))
			draw_circle(c + Vector2(-0.12, 0.06) * s, s * 0.14, w)
			draw_circle(c + Vector2(0.06, 0.02) * s, s * 0.17, w)
			draw_style_box(UiKit.box(w, 12), Rect2(c + Vector2(-0.28, 0.06) * s, Vector2(0.56, 0.18) * s))
		"settings":
			for k in 8:
				var a := TAU * k / 8.0
				draw_line(c, c + Vector2(cos(a), sin(a)) * s * 0.3, w, s * 0.12)
			draw_circle(c, s * 0.22, w)
			draw_circle(c, s * 0.09, col)
	_draw_badge(o)


func _draw_badge(o: Vector2) -> void:
	if badge > 0:
		var bc := o + Vector2(TILE - 4, 4)
		draw_circle(bc, 15, Color(0.9, 0.22, 0.2))
		var f := get_theme_default_font()
		var t := str(badge) if badge < 10 else "9+"
		var tw := f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
		draw_string(f, bc + Vector2(-tw * 0.5, 6), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color.WHITE)
