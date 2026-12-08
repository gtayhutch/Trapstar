class_name MapIcons
extends RefCounted
## Map pin icons. Each is a colored disc with a small white glyph drawn in code.
## Map art from the UI art list (assets/ui/map/, white silhouettes on
## transparent) replaces the drawn glyph when it's there: lm_home, lm_plug,
## lm_store, lm_hideout, lm_corner, objective, customer, plus player_arrow,
## north and minimap_ring for the arrow and minimap frame. Same files as
## UiIcons.tex("map/<name>"). Canvas items drawing these should use
## TEXTURE_FILTER_LINEAR_WITH_MIPMAPS (the project default is nearest).

const ICON_DIR := "res://assets/ui/map/"
const COLORS := {
	"home": Color(0.3, 0.58, 0.9),
	"plug": Color(0.35, 0.7, 0.36),
	"store": Color(0.88, 0.7, 0.25),
	"hideout": Color(0.62, 0.5, 0.85),
	"corner": Color(0.88, 0.4, 0.34),
	"objective": Color(0.96, 0.66, 0.22),
	"deal": Color(0.25, 0.8, 0.72),
	"metro": Color(0.71, 0.33, 0.16),
}

## Pin id -> art file name (without extension).
const FILES := {
	"home": "lm_home", "plug": "lm_plug", "store": "lm_store", "hideout": "lm_hideout",
	"corner": "lm_corner", "metro": "lm_metro", "objective": "objective", "deal": "customer",
}

static var _textures := {}


static func color_of(id: String) -> Color:
	return COLORS.get(id, Color(0.6, 0.6, 0.65))


## Art for a file name in assets/ui/map/, or null when there is none yet.
static func texture(file: String) -> Texture2D:
	if not _textures.has(file):
		_textures[file] = null
		for ext in [".webp", ".png"]:
			if ResourceLoader.exists(ICON_DIR + file + ext):
				_textures[file] = load(ICON_DIR + file + ext)
				break
	return _textures[file]


## Draws the pin for id centered at `at`, `r` pixels in radius.
static func draw(ci: CanvasItem, id: String, at: Vector2, r: float, alpha := 1.0) -> void:
	var col := color_of(id)
	col.a = alpha
	var white := Color(1, 1, 1, alpha)
	ci.draw_circle(at, r + 2.0, Color(0, 0, 0, 0.65 * alpha))
	ci.draw_circle(at, r, col)
	var tex := texture(FILES.get(id, id))
	if tex:
		var g := r * 0.72
		ci.draw_texture_rect(tex, Rect2(at - Vector2(g, g), Vector2(g, g) * 2.0), false, white)
		return
	var s := r * 0.55
	match id:
		"home":
			ci.draw_colored_polygon(_shift([Vector2(0, -1), Vector2(0.95, -0.05), Vector2(0.65, -0.05),
				Vector2(0.65, 0.8), Vector2(-0.65, 0.8), Vector2(-0.65, -0.05), Vector2(-0.95, -0.05)], at, s), white)
			ci.draw_rect(Rect2(at + Vector2(-0.2, 0.25) * s, Vector2(0.4, 0.55) * s), col)
		"plug":
			for a in [-0.75, 0.0, 0.75]:
				ci.draw_colored_polygon(_leaf(at + Vector2(0, 0.25) * s, s, a), white)
			ci.draw_line(at + Vector2(0, 0.2) * s, at + Vector2(0, 0.95) * s, white, maxf(1.5, s * 0.16))
		"store":
			ci.draw_rect(Rect2(at + Vector2(-0.7, -0.35) * s, Vector2(1.4, 1.15) * s), white)
			ci.draw_arc(at + Vector2(0, -0.35) * s, s * 0.38, PI, TAU, 10, white, maxf(1.5, s * 0.16))
		"hideout":
			ci.draw_colored_polygon(_shift([Vector2(0, -0.95), Vector2(0.95, -0.3), Vector2(0.95, 0.85),
				Vector2(-0.95, 0.85), Vector2(-0.95, -0.3)], at, s), white)
			for i in 3:
				var y := (-0.05 + i * 0.3) * s
				ci.draw_line(at + Vector2(-0.6 * s, y), at + Vector2(0.6 * s, y), col, maxf(1.0, s * 0.14))
		"corner":
			ci.draw_circle(at + Vector2(0, -0.45) * s, s * 0.38, white)
			ci.draw_colored_polygon(_shift([Vector2(-0.8, 0.9), Vector2(-0.6, 0.15), Vector2(0, -0.05),
				Vector2(0.6, 0.15), Vector2(0.8, 0.9)], at, s), white)
		"metro":
			# front of a train: body, windshield, two lights
			ci.draw_rect(Rect2(at + Vector2(-0.62, -0.85) * s, Vector2(1.24, 1.45) * s), white)
			ci.draw_rect(Rect2(at + Vector2(-0.45, -0.65) * s, Vector2(0.9, 0.5) * s), col)
			ci.draw_circle(at + Vector2(-0.33, 0.25) * s, s * 0.12, col)
			ci.draw_circle(at + Vector2(0.33, 0.25) * s, s * 0.12, col)
			ci.draw_line(at + Vector2(-0.4, 0.6) * s, at + Vector2(-0.7, 0.95) * s, white, maxf(1.5, s * 0.14))
			ci.draw_line(at + Vector2(0.4, 0.6) * s, at + Vector2(0.7, 0.95) * s, white, maxf(1.5, s * 0.14))
		"objective":
			ci.draw_colored_polygon(_shift([Vector2(0, -1), Vector2(0.75, 0), Vector2(0, 1), Vector2(-0.75, 0)], at, s), white)
		"deal":
			var font := UiKit.FONT_BOLD
			var fs := int(r * 1.5)
			var w := font.get_string_size("$", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			ci.draw_string(font, at + Vector2(-w * 0.5, fs * 0.36), "$", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, white)


static func _shift(pts: Array, at: Vector2, s: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in pts:
		out.append(at + p * s)
	return out


static func _leaf(base: Vector2, s: float, angle: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in 12:
		var t := float(i) / 11.0
		var y := -t * 1.05
		var x := sin(t * PI) * 0.26
		out.append(Vector2(x, y))
	for i in range(10, 0, -1):
		var t := float(i) / 11.0
		out.append(Vector2(-sin(t * PI) * 0.26, -t * 1.05))
	var res := PackedVector2Array()
	for p in out:
		res.append(base + p.rotated(angle) * s)
	return res
