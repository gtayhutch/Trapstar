extends PhoneApp
## Map: a live top-down view around the player, north up, with pins for the
## store, the packing table and the meet spot. Renders only while open.

const ZOOMS := [40.0, 80.0, 160.0, 320.0]
const HEIGHT := 400.0

var _zoom := 1
var _viewport: SubViewport
var _camera: Camera3D
var _overlay: Control
var _pins: Array = []  # [Node3D, label, color]


func _init() -> void:
	super()
	title = "Map"
	bar_color = Color(0.12, 0.2, 0.3)


func refresh() -> void:
	UiKit.clear(self)
	var frame := SubViewportContainer.new()
	frame.stretch = true
	frame.custom_minimum_size = Vector2(0, 520)
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(frame)
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(360, 520)
	_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	_viewport.positional_shadow_atlas_size = 0
	frame.add_child(_viewport)
	_camera = Camera3D.new()
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.size = ZOOMS[_zoom]
	_camera.far = HEIGHT + 200.0
	_camera.rotation = Vector3(-PI / 2.0, 0, 0)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.1, 0.11, 0.12)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.75, 0.78)
	env.ambient_light_energy = 0.9
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_camera.environment = env
	_viewport.add_child(_camera)
	_overlay = Control.new()
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.draw.connect(_draw_overlay)
	frame.add_child(_overlay)

	var row := UiKit.hbox(8)
	add_child(row)
	var out := UiKit.flat_button("-", Color(0.25, 0.25, 0.27), 22)
	out.custom_minimum_size.x = 56
	out.pressed.connect(func() -> void: _set_zoom(_zoom + 1))
	var zin := UiKit.flat_button("+", Color(0.25, 0.25, 0.27), 22)
	zin.custom_minimum_size.x = 56
	zin.pressed.connect(func() -> void: _set_zoom(_zoom - 1))
	row.add_child(out)
	row.add_child(zin)
	var legend := UiKit.label("N is up", 16, UiKit.DIM)
	legend.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	legend.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	legend.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(legend)
	_find_pins()
	_follow()


func _set_zoom(z: int) -> void:
	_zoom = clampi(z, 0, ZOOMS.size() - 1)
	_camera.size = ZOOMS[_zoom]


func _find_pins() -> void:
	_pins.clear()
	var scene := get_tree().current_scene
	if scene == null:
		return
	for n in scene.find_children("*", "Shop", true, false):
		_pins.append([n, String(n.get("shop_name")) if n.get("shop_name") else "Store", Color(0.3, 0.6, 1.0)])
	for n in scene.find_children("*", "CraftingStation", true, false):
		_pins.append([n, "Packing", Color(0.45, 0.8, 0.45)])
	for n in scene.find_children("*", "CustomerSpawner", true, false):
		if n.meet_point:
			_pins.append([n.meet_point, "Meet", UiKit.AMBER])


func _process(_delta: float) -> void:
	if is_visible_in_tree() and _camera:
		_follow()
		_overlay.queue_redraw()


func _player() -> Node3D:
	return get_tree().get_first_node_in_group("player") as Node3D


func _follow() -> void:
	var p := _player()
	if p and _camera.is_inside_tree():
		_camera.global_position = p.global_position + Vector3(0, HEIGHT, 0)


func _draw_overlay() -> void:
	var p := _player()
	var center := _overlay.size * 0.5
	var scale := _overlay.size.y / maxf(_camera.size, 1.0)
	var font := UiKit.FONT_BOLD
	for pin in _pins:
		var node: Node3D = pin[0]
		if not is_instance_valid(node) or p == null:
			continue
		var d := node.global_position - p.global_position
		var at := center + Vector2(d.x, d.z) * scale
		var inside := Rect2(Vector2(14, 14), _overlay.size - Vector2(28, 28))
		if not inside.has_point(at):
			at = Vector2(clampf(at.x, inside.position.x, inside.end.x), clampf(at.y, inside.position.y, inside.end.y))
		_overlay.draw_circle(at, 9, Color.BLACK)
		_overlay.draw_circle(at, 7, pin[2])
		_overlay.draw_string_outline(font, at + Vector2(12, 6), pin[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 16, 6, Color.BLACK)
		_overlay.draw_string(font, at + Vector2(12, 6), pin[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color.WHITE)
	if p:
		# The player's facing. Forward is -Z; on a north-up map that's up the screen.
		var fwd := -p.global_transform.basis.z
		var dir := Vector2(fwd.x, fwd.z).normalized()
		var side := Vector2(-dir.y, dir.x)
		var tri := PackedVector2Array([center + dir * 14, center - dir * 9 + side * 9, center - dir * 4, center - dir * 9 - side * 9])
		_overlay.draw_colored_polygon(tri, Color.WHITE)
		_overlay.draw_polyline(tri + PackedVector2Array([tri[0]]), Color.BLACK, 2.0)
