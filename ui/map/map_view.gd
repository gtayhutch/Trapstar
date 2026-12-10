class_name MapView
extends Control
## A pannable, zoomable, rotatable view of the city map with the player,
## landmarks, objectives and street names drawn on top. Used by the full map
## (M), the minimap and the phone's map app.
##
## Map coordinates are world meters (x east, z south). `zoom` is pixels per meter.

const LABEL_COLOR := Color(0.86, 0.85, 0.8)
const LABEL_MAJOR := Color(0.98, 0.9, 0.7)
const ROUTE_COLOR := Color(0.96, 0.66, 0.22, 0.9)

## Map point shown at the middle of the view.
var center := Vector2.ZERO
var zoom := 1.0
## Turns the map on screen (radians). The minimap turns so the player faces up.
var view_rotation := 0.0
var street_labels := true
var street_label_size := 15
var landmark_labels := true
var icon_radius := 11.0
## Keep objectives that are off the view pinned to its edge, inset by this many pixels (< 0 = off).
var edge_inset := -1.0
## The edge is a circle (minimap) instead of the view's rectangle.
var round_edge := false
var markers := MapMarkers.new()

var geometry: CityMapGeometry
var _world: Node2D
var _overlay: Control
var _time := 0.0
## Street label layout for the last view (center, zoom, rotation, size): placing labels
## checks every label against every placed one, so it only reruns when the view moves.
var _label_key := []
var _labels: Array = []  # [screen pos, angle, text, width, major]
var _view_key := []


func _ready() -> void:
	clip_contents = true
	geometry = CityMapGeometry.get_shared(get_tree())
	_world = Node2D.new()
	_world.name = "Streets"
	add_child(_world)
	geometry.instance_into(_world)
	_overlay = Control.new()
	_overlay.name = "Overlay"
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_overlay.draw.connect(_draw_overlay)
	add_child(_overlay)
	resized.connect(_apply)
	_apply()
	# The map UI is made at boot, before a level has cleared buildings off its gameplay
	# sites: pick up the level's own geometry once it's loaded.
	var router := get_node_or_null("/root/SceneRouter")
	if router:
		router.scene_changed.connect(_on_scene_changed)
	visibility_changed.connect(_refresh_geometry)


func _on_scene_changed(_path: String) -> void:
	_refresh_geometry()


## Swaps to the current shared geometry if it changed (a level loaded or unloaded).
func _refresh_geometry() -> void:
	if not is_inside_tree():
		return
	var g := CityMapGeometry.get_shared(get_tree())
	if g == geometry:
		return
	geometry = g
	for c in _world.get_children():
		_world.remove_child(c)  # now, so old and new layers never draw together for a frame
		c.queue_free()
	geometry.instance_into(_world)
	_label_key = []
	_view_key = []


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_time += delta
	var key := [center, zoom, view_rotation, size]
	if key != _view_key:
		_view_key = key
		_apply()
	# Objective pins pulse, so the overlay redraws while there are any; otherwise only
	# when the view or the markers change.
	if not markers.objectives.is_empty() or markers.signature() != _drawn_markers or key != _drawn_view:
		_drawn_view = key
		_drawn_markers = markers.signature()
		_overlay.queue_redraw()


var _drawn_view := []
var _drawn_markers := ""


## Sets what's drawn on top. Call each frame (or whenever things move).
func set_markers(m: MapMarkers) -> void:
	markers = m


func world_to_screen(p: Vector2) -> Vector2:
	return (p - center).rotated(view_rotation) * zoom + size * 0.5


func screen_to_world(s: Vector2) -> Vector2:
	return ((s - size * 0.5) / zoom).rotated(-view_rotation) + center


## Keeps the view inside the map, with a little slack at the edges.
func clamp_center() -> void:
	if geometry:
		var r := geometry.bounds.grow(60.0)
		center = Vector2(clampf(center.x, r.position.x, r.end.x), clampf(center.y, r.position.y, r.end.y))


func _apply() -> void:
	if _world:
		_world.transform = Transform2D(view_rotation, Vector2(zoom, zoom), 0.0,
			size * 0.5 - center.rotated(view_rotation) * zoom)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), CityMapGeometry.BACKGROUND)


# --- Overlay ---------------------------------------------------------------

func _draw_overlay() -> void:
	if size.x < 64.0 or size.y < 64.0:
		return
	if street_labels:
		_draw_street_labels()
	_draw_routes()
	for l in markers.landmarks:
		if not _under_objective(l.pos):
			_draw_pin(l.id, l.pos, l.label, false, Color.WHITE)
	for o in markers.objectives:
		_draw_pin("objective" if o.kind == "tutorial" else "deal", o.pos, o.label, true, o.color)
	if markers.has_player:
		_draw_player()


## An objective sits on this spot (a deal at the corner), so its pin wins.
func _under_objective(pos: Vector2) -> bool:
	for o in markers.objectives:
		if pos.distance_to(o.pos) < 12.0:
			return true
	return false


func _draw_street_labels() -> void:
	if geometry == null:
		return
	var fs := street_label_size
	var font := UiKit.FONT_BOLD
	var key := [center, zoom, view_rotation, size]
	if key != _label_key:
		_label_key = key
		_layout_labels(font, fs)
	for l: Array in _labels:
		_overlay.draw_set_transform(l[0], l[1])
		var at := Vector2(-float(l[3]) * 0.5, fs * 0.36)
		_overlay.draw_string_outline(font, at, l[2], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 5, CityMapGeometry.BACKGROUND)
		_overlay.draw_string(font, at, l[2], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, LABEL_MAJOR if l[4] else LABEL_COLOR)
	_overlay.draw_set_transform(Vector2.ZERO)


func _layout_labels(font: Font, fs: int) -> void:
	_labels.clear()
	var view := Rect2(Vector2.ZERO, size).grow(40.0)
	var placed: Array = []  # [center, radius]
	var by_name := {}
	for spot in geometry.label_spots:
		var sp := world_to_screen(spot.at)
		if not view.has_point(sp):
			continue
		var text := MapNames.street_short(spot.name)
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		if spot.length * zoom < w + 18.0:
			continue
		var radius := w * 0.5 + 4.0
		var blocked := false
		for p in placed:
			if sp.distance_to(p[0]) < radius + p[1]:
				blocked = true
				break
		if not blocked:
			for q in by_name.get(text, []):
				if sp.distance_to(q) < 320.0:
					blocked = true
					break
		if blocked:
			continue
		placed.append([sp, radius])
		if not by_name.has(text):
			by_name[text] = []
		by_name[text].append(sp)
		var angle := wrapf(float(spot.angle) + view_rotation, -PI, PI)
		if angle > PI / 2.0 or angle < -PI / 2.0:
			angle = wrapf(angle + PI, -PI, PI)
		_labels.append([sp, angle, text, w, spot.major])


func _draw_routes() -> void:
	for o in markers.objectives:
		var route: PackedVector2Array = o.route
		if route.is_empty():
			continue
		var pts := PackedVector2Array()
		if markers.has_player:
			pts.append(world_to_screen(markers.player_pos))
		for p in route:
			pts.append(world_to_screen(p))
		var width := clampf(zoom * 3.0, 2.5, 6.0)
		for i in pts.size() - 1:
			_overlay.draw_dashed_line(pts[i], pts[i + 1], Color(0, 0, 0, 0.5), width + 3.0, 10.0)
			_overlay.draw_dashed_line(pts[i], pts[i + 1], ROUTE_COLOR, width, 10.0)
		for i in range(1, pts.size() - 1):
			_overlay.draw_circle(pts[i], width * 0.5, ROUTE_COLOR)


func _draw_pin(icon: String, pos: Vector2, text: String, objective: bool, color: Color) -> void:
	var sp := world_to_screen(pos)
	var r := icon_radius * (1.15 if objective else 1.0)
	var clamped := false
	if objective and edge_inset >= 0.0:
		var c := size * 0.5
		if round_edge:
			var max_r := minf(size.x, size.y) * 0.5 - edge_inset
			if sp.distance_to(c) > max_r:
				sp = c + (sp - c).normalized() * max_r
				clamped = true
		else:
			var inner := Rect2(Vector2.ZERO, size).grow(-edge_inset)
			if not inner.has_point(sp):
				sp = Vector2(clampf(sp.x, inner.position.x, inner.end.x), clampf(sp.y, inner.position.y, inner.end.y))
				clamped = true
	elif not Rect2(Vector2.ZERO, size).grow(r * 2.0).has_point(sp):
		return
	if objective:
		var pulse := fmod(_time * 1.2, 1.0)
		_overlay.draw_arc(sp, r + 3.0 + pulse * r * 1.2, 0, TAU, 32, Color(color, 0.8 * (1.0 - pulse)), 2.5)
	MapIcons.draw(_overlay, icon, sp, r * (0.85 if clamped else 1.0))
	if landmark_labels and text != "" and not clamped:
		var font := UiKit.FONT_BOLD
		var fs := 16 if objective else 15
		var at := sp + Vector2(r + 7.0, fs * 0.36)
		_overlay.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 6, Color(0, 0, 0, 0.85))
		_overlay.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, color)


func _draw_player() -> void:
	var sp := world_to_screen(markers.player_pos)
	var dir := Vector2.from_angle(markers.player_heading + view_rotation)
	var side := dir.orthogonal()
	var s := icon_radius * 1.05
	var art := MapIcons.texture("player_arrow")
	if art:
		_overlay.draw_set_transform(sp, dir.angle() + PI / 2.0)
		_overlay.draw_texture_rect(art, Rect2(-Vector2(s, s) * 1.3, Vector2(s, s) * 2.6), false)
		_overlay.draw_set_transform(Vector2.ZERO)
		return
	var tri := PackedVector2Array([sp + dir * s * 1.2, sp - dir * s * 0.8 + side * s * 0.85,
		sp - dir * s * 0.35, sp - dir * s * 0.8 - side * s * 0.85])
	_overlay.draw_circle(sp, s * 1.6, Color(1, 1, 1, 0.08))
	_overlay.draw_colored_polygon(tri, Color.WHITE)
	_overlay.draw_polyline(tri + PackedVector2Array([tri[0]]), Color(0.05, 0.05, 0.06), 2.0, true)
