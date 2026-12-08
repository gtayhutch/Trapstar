class_name ItemIcon
extends Control
## Draws an item's icon. Uses ItemData.icon, then assets/ui/items/<id>.webp, otherwise a
## simple drawn placeholder picked by item id or category, so every item has
## something readable until real icon art (128x128 PNG) is added.

const CATEGORY_COLORS := {
	ItemData.Category.INGREDIENT: Color(0.32, 0.55, 0.3),
	ItemData.Category.PRODUCT: Color(0.85, 0.6, 0.2),
	ItemData.Category.TOOL: Color(0.4, 0.5, 0.65),
	ItemData.Category.MISC: Color(0.5, 0.5, 0.5),
	ItemData.Category.FOOD: Color(0.75, 0.45, 0.35),
}
## Placeholder shape per item id. Anything not listed uses its category's shape.
const GLYPHS := {
	&"dried_herb": "leaf",
	&"herb_seed": "seed",
	&"fertilizer": "jug",
	&"packaging_bag": "bag",
	&"packaged_herb": "bag_full",
	&"water_bottle": "bottle",
	&"soda_can": "can",
	&"energy_drink": "energy",
	&"chips": "chips",
	&"hot_food": "burrito",
	&"sandwich": "burrito",
	&"coffee": "can",
	&"bandage": "pills",
}
const CATEGORY_GLYPHS := {
	ItemData.Category.INGREDIENT: "leaf",
	ItemData.Category.PRODUCT: "bag_full",
	ItemData.Category.TOOL: "wrench",
	ItemData.Category.MISC: "box",
	ItemData.Category.FOOD: "burrito",
}

var item_id: StringName = &"":
	set(value):
		item_id = value
		queue_redraw()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


static func color_for(id: StringName) -> Color:
	var item := ItemDB.get_item(id)
	return CATEGORY_COLORS.get(item.category, Color.GRAY) if item else Color.GRAY


func _draw() -> void:
	if item_id == &"":
		return
	var item := ItemDB.get_item(item_id)
	var tex: Texture2D = item.icon if item and item.icon else UiIcons.item(item_id)
	if tex:
		var side := minf(size.x, size.y)
		draw_texture_rect(tex, Rect2((size - Vector2(side, side)) * 0.5, Vector2(side, side)), false)
		return
	var glyph: String = GLYPHS.get(item_id, CATEGORY_GLYPHS.get(item.category if item else ItemData.Category.MISC, "box"))
	var c := color_for(item_id)
	var s := minf(size.x, size.y)
	var o := (size - Vector2(s, s)) * 0.5
	var p := func(x: float, y: float) -> Vector2: return o + Vector2(x, y) * s
	match glyph:
		"leaf":
			var pts := PackedVector2Array()
			for i in 17:
				var t := float(i) / 16.0
				pts.append(p.call(0.5 + sin(t * PI) * 0.26 * (1.0 if i < 9 else 1.0), 0.12 + t * 0.7))
			for i in range(16, -1, -1):
				var t := float(i) / 16.0
				pts.append(p.call(0.5 - sin(t * PI) * 0.26, 0.12 + t * 0.7))
			draw_colored_polygon(pts, Color(0.42, 0.7, 0.32))
			draw_line(p.call(0.5, 0.18), p.call(0.5, 0.9), Color(0.2, 0.4, 0.18), s * 0.04)
			for k in 3:
				var y := 0.35 + k * 0.15
				draw_line(p.call(0.5, y + 0.06), p.call(0.66, y - 0.04), Color(0.2, 0.4, 0.18), s * 0.025)
				draw_line(p.call(0.5, y + 0.06), p.call(0.34, y - 0.04), Color(0.2, 0.4, 0.18), s * 0.025)
		"seed":
			for k in 3:
				var cx := 0.33 + k * 0.17
				var cy := 0.55 - (k % 2) * 0.14
				var pts := PackedVector2Array()
				for i in 20:
					var a := TAU * i / 20.0
					pts.append(p.call(cx + cos(a) * 0.1, cy + sin(a) * 0.15))
				draw_colored_polygon(pts, Color(0.55, 0.4, 0.22))
				draw_line(p.call(cx, cy - 0.1), p.call(cx, cy + 0.1), Color(0.35, 0.24, 0.12), s * 0.02)
		"jug":
			draw_rect(Rect2(p.call(0.28, 0.3), Vector2(0.44, 0.58) * s), Color(0.35, 0.5, 0.7))
			draw_rect(Rect2(p.call(0.42, 0.14), Vector2(0.16, 0.16) * s), Color(0.25, 0.35, 0.5))
			draw_rect(Rect2(p.call(0.32, 0.48), Vector2(0.36, 0.2) * s), Color(0.9, 0.85, 0.5))
		"bag", "bag_full":
			var body := PackedVector2Array([p.call(0.26, 0.26), p.call(0.74, 0.26), p.call(0.78, 0.86), p.call(0.22, 0.86)])
			draw_colored_polygon(body, Color(0.85, 0.88, 0.9, 0.35))
			if glyph == "bag_full":
				draw_colored_polygon(PackedVector2Array([p.call(0.25, 0.5), p.call(0.75, 0.46), p.call(0.77, 0.84), p.call(0.23, 0.84)]), Color(0.38, 0.62, 0.3))
				for k in 5:
					draw_circle(p.call(0.3 + k * 0.1, 0.6 + (k % 2) * 0.12), s * 0.035, Color(0.28, 0.48, 0.22))
			draw_polyline(PackedVector2Array([body[0], body[1], body[2], body[3], body[0]]), Color(0.92, 0.94, 0.96), s * 0.03)
			draw_line(p.call(0.26, 0.34), p.call(0.74, 0.34), Color(0.85, 0.3, 0.3), s * 0.035)
		"wrench":
			draw_line(p.call(0.3, 0.75), p.call(0.65, 0.35), c.lightened(0.3), s * 0.1)
			draw_circle(p.call(0.68, 0.3), s * 0.13, c.lightened(0.3))
			draw_circle(p.call(0.74, 0.24), s * 0.06, Color(0, 0, 0, 0.6))
		"bottle":
			draw_rect(Rect2(p.call(0.36, 0.3), Vector2(0.28, 0.6) * s), Color(0.6, 0.8, 0.95, 0.55))
			draw_rect(Rect2(p.call(0.36, 0.55), Vector2(0.28, 0.35) * s), Color(0.35, 0.6, 0.9, 0.6))
			draw_colored_polygon(PackedVector2Array([p.call(0.36, 0.3), p.call(0.64, 0.3), p.call(0.56, 0.2), p.call(0.44, 0.2)]), Color(0.6, 0.8, 0.95, 0.55))
			draw_rect(Rect2(p.call(0.43, 0.12), Vector2(0.14, 0.08) * s), Color(0.2, 0.45, 0.85))
			draw_rect(Rect2(p.call(0.36, 0.42), Vector2(0.28, 0.1) * s), Color(0.95, 0.95, 0.95))
		"can", "energy":
			var body_c := Color(0.8, 0.15, 0.15) if glyph == "can" else Color(0.15, 0.15, 0.18)
			draw_rect(Rect2(p.call(0.32, 0.2), Vector2(0.36, 0.66) * s), body_c)
			draw_rect(Rect2(p.call(0.34, 0.14), Vector2(0.32, 0.06) * s), Color(0.75, 0.75, 0.78))
			draw_rect(Rect2(p.call(0.34, 0.86), Vector2(0.32, 0.04) * s), Color(0.75, 0.75, 0.78))
			if glyph == "can":
				draw_line(p.call(0.32, 0.5), p.call(0.68, 0.42), Color.WHITE, s * 0.05)
			else:
				draw_colored_polygon(PackedVector2Array([p.call(0.54, 0.28), p.call(0.4, 0.56), p.call(0.5, 0.56), p.call(0.44, 0.78), p.call(0.6, 0.46), p.call(0.5, 0.46)]), Color(0.5, 0.95, 0.2))
		"chips":
			var bag := PackedVector2Array([p.call(0.28, 0.16), p.call(0.72, 0.16), p.call(0.76, 0.86), p.call(0.24, 0.86)])
			draw_colored_polygon(bag, Color(0.95, 0.75, 0.15))
			draw_rect(Rect2(p.call(0.28, 0.16), Vector2(0.44, 0.06) * s), Color(0.8, 0.2, 0.15))
			draw_rect(Rect2(p.call(0.25, 0.8), Vector2(0.5, 0.06) * s), Color(0.8, 0.2, 0.15))
			draw_circle(p.call(0.5, 0.5), s * 0.13, Color(0.98, 0.88, 0.5))
			draw_circle(p.call(0.5, 0.5), s * 0.13, Color(0.75, 0.5, 0.1), false, s * 0.02)
		"burrito":
			draw_set_transform(p.call(0.5, 0.52), -0.5, Vector2.ONE)
			draw_rect(Rect2(Vector2(-0.34, -0.14) * s, Vector2(0.68, 0.28) * s), Color(0.92, 0.82, 0.6))
			draw_circle(Vector2(-0.34, 0) * s, s * 0.14, Color(0.92, 0.82, 0.6))
			draw_circle(Vector2(0.34, 0) * s, s * 0.14, Color(0.85, 0.72, 0.5))
			draw_circle(Vector2(0.34, 0) * s, s * 0.08, Color(0.55, 0.3, 0.15))
			draw_rect(Rect2(Vector2(-0.1, -0.15) * s, Vector2(0.14, 0.3) * s), Color(0.6, 0.6, 0.65, 0.8))
			draw_set_transform(Vector2.ZERO)
		"pills":
			draw_rect(Rect2(p.call(0.32, 0.3), Vector2(0.36, 0.58) * s), Color(0.95, 0.6, 0.15))
			draw_rect(Rect2(p.call(0.3, 0.16), Vector2(0.4, 0.14) * s), Color(0.95, 0.95, 0.95))
			draw_rect(Rect2(p.call(0.36, 0.46), Vector2(0.28, 0.24) * s), Color(0.98, 0.96, 0.9))
			draw_line(p.call(0.5, 0.5), p.call(0.5, 0.66), Color(0.85, 0.2, 0.2), s * 0.05)
			draw_line(p.call(0.42, 0.58), p.call(0.58, 0.58), Color(0.85, 0.2, 0.2), s * 0.05)
		_:
			draw_rect(Rect2(p.call(0.22, 0.3), Vector2(0.56, 0.5) * s), c)
			draw_rect(Rect2(p.call(0.22, 0.3), Vector2(0.56, 0.12) * s), c.lightened(0.2))
