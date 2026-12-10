class_name Minimap
extends Control
## The round minimap in the top left corner. Follows the player and turns with
## them (forward is always up), with an N marker on the ring, objectives pinned
## to the edge when they're out of range, and the street you're on underneath.

const DIAMETER := 228.0
## Pixels per meter, so the circle shows about 95 m around the player.
const ZOOM := 1.2
const STREET_EVERY := 0.3

var view: MapView
var rotate_with_player := true

var _mask: Control
var _ring: Control
var _street: Label
var _street_time := 0.0
var _ring_rotation := INF


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(DIAMETER, DIAMETER + 34)
	size = custom_minimum_size

	_mask = Control.new()
	_mask.name = "Mask"
	_mask.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mask.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	_mask.size = Vector2(DIAMETER, DIAMETER)
	_mask.draw.connect(func() -> void: _mask.draw_circle(_mask.size * 0.5, DIAMETER * 0.5, Color.WHITE))
	add_child(_mask)

	view = MapView.new()
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	view.size = _mask.size
	view.zoom = ZOOM
	view.street_labels = false
	view.landmark_labels = false
	view.icon_radius = 9.0
	view.edge_inset = 13.0
	view.round_edge = true
	_mask.add_child(view)

	_ring = Control.new()
	_ring.name = "Ring"
	_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ring.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_ring.size = _mask.size
	_ring.draw.connect(_draw_ring)
	add_child(_ring)

	_street = UiKit.label("", 17, UiKit.TEXT, true)
	_street.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_street.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_street.add_theme_constant_override("outline_size", 6)
	# Centered under the circle; the minimap sits 24 px from the screen edge, so this is as
	# far left as it can start without clipping.
	_street.position = Vector2(-24, DIAMETER + 4)
	_street.size = Vector2(DIAMETER + 48, 26)
	_street.clip_text = true
	add_child(_street)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	var m := MapMarkers.collect(get_tree())
	view.set_markers(m)
	view.center = m.player_pos
	view.view_rotation = (-PI / 2.0 - m.player_heading) if rotate_with_player else 0.0
	if not is_equal_approx(view.view_rotation, _ring_rotation):
		_ring_rotation = view.view_rotation
		_ring.queue_redraw()
	_street_time -= delta
	if _street_time <= 0.0:
		_street_time = STREET_EVERY
		var id := view.geometry.nearest_street(m.player_pos) if view.geometry and m.has_player else ""
		_street.text = MapNames.street(id)


func _draw_ring() -> void:
	var c := _ring.size * 0.5
	var r := DIAMETER * 0.5
	var ring := MapIcons.texture("minimap_ring")
	if ring:
		_ring.draw_texture_rect(ring, Rect2(Vector2.ZERO, _ring.size), false)
	else:
		_ring.draw_arc(c, r - 1.5, 0, TAU, 96, Color(0.04, 0.04, 0.05, 0.95), 4.0, true)
		_ring.draw_arc(c, r - 4.5, 0, TAU, 96, Color(1, 1, 1, 0.12), 1.5, true)
	# North marker on the ring.
	var north := c + Vector2(0, -1).rotated(view.view_rotation) * (r - 2.0)
	var n_art := MapIcons.texture("north")
	if n_art:
		_ring.draw_texture_rect(n_art, Rect2(north - Vector2(13, 13), Vector2(26, 26)), false)
		return
	_ring.draw_circle(north, 12.0, Color(0.04, 0.04, 0.05, 0.95))
	var font := UiKit.FONT_BOLD
	var w := font.get_string_size("N", HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
	_ring.draw_string(font, north + Vector2(-w * 0.5, 6), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, UiKit.AMBER)
