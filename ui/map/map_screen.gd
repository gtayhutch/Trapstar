class_name MapScreen
extends Control
## The full map (M). North up. Drag to pan, wheel to zoom at the cursor, W A S D
## or arrow keys to pan, Space to jump back to the player. Side panel lists the
## active objectives and the places you know; click one to find it on the map.

const ZOOM_MIN := 0.5
const ZOOM_MAX := 5.0
const ZOOM_OPEN := 1.1
const PAN_SPEED := 700.0  # screen pixels per second
const SIDE_WIDTH := 340.0

var view: MapView
var _dragging := false
var _objectives: VBoxContainer
var _places: VBoxContainer
var _title: Label
var _where: Label
var _list_key := ""


func _ready() -> void:
	# A drag that was going when the map closed (button let go off-screen) must not resume.
	visibility_changed.connect(func() -> void: _dragging = false)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.03, 0.035, 0.97)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)

	var outer := UiKit.margin(36)
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(outer)
	var col := UiKit.vbox(14)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outer.add_child(col)

	# Header: neighborhood name and where you are.
	var head := UiKit.hbox(16)
	col.add_child(head)
	_title = UiKit.header(MapNames.neighborhood().to_upper(), 40, UiKit.TEXT)
	head.add_child(_title)
	_where = UiKit.label("", 20, UiKit.DIM, true)
	_where.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_where.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_where)
	var hint := UiKit.label(Settings.keys("Drag or {move_forward} {move_left} {move_back} {move_right} to move    Wheel to zoom    Space: find me    {map} / Esc: close"), 17, UiKit.DIM)
	hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(hint)

	var body := UiKit.hbox(16)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(body)

	var frame := PanelContainer.new()
	var sb := UiKit.box(CityMapGeometry.BACKGROUND, 14, 2, Color(1, 1, 1, 0.1))
	sb.set_content_margin_all(2)
	frame.add_theme_stylebox_override("panel", sb)
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(frame)
	view = MapView.new()
	view.mouse_filter = Control.MOUSE_FILTER_STOP
	view.edge_inset = 22.0
	view.gui_input.connect(_on_view_input)
	frame.add_child(view)

	var side := UiKit.panel(Color(0.07, 0.07, 0.08), 14, 18)
	side.custom_minimum_size.x = SIDE_WIDTH
	body.add_child(side)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	side.add_child(scroll)
	var list := UiKit.vbox(10)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	list.add_child(UiKit.header("OBJECTIVES", 24, UiKit.AMBER))
	_objectives = UiKit.vbox(8)
	list.add_child(_objectives)
	var gap := Control.new()
	gap.custom_minimum_size.y = 10
	list.add_child(gap)
	list.add_child(UiKit.header("PLACES", 24, UiKit.AMBER))
	_places = UiKit.vbox(6)
	list.add_child(_places)


## Called when the map opens: centers on the player at the default zoom.
func open() -> void:
	_dragging = false
	var m := MapMarkers.collect(get_tree())
	view.set_markers(m)
	view.center = m.player_pos if m.has_player else Vector2.ZERO
	view.zoom = ZOOM_OPEN
	view.clamp_center()
	_list_key = ""
	_refresh_lists(m)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	var m := MapMarkers.collect(get_tree())
	view.set_markers(m)
	_refresh_lists(m)
	var street := view.geometry.nearest_street(m.player_pos) if view.geometry and m.has_player else ""
	_where.text = ("You're on %s" % MapNames.street(street)) if street != "" else ""
	var pan := Vector2.ZERO
	if Input.is_action_pressed("move_left") or Input.is_physical_key_pressed(KEY_LEFT):
		pan.x -= 1
	if Input.is_action_pressed("move_right") or Input.is_physical_key_pressed(KEY_RIGHT):
		pan.x += 1
	if Input.is_action_pressed("move_forward") or Input.is_physical_key_pressed(KEY_UP):
		pan.y -= 1
	if Input.is_action_pressed("move_back") or Input.is_physical_key_pressed(KEY_DOWN):
		pan.y += 1
	if pan != Vector2.ZERO:
		view.center += pan.normalized() * PAN_SPEED * delta / view.zoom
		view.clamp_center()


func _unhandled_key_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event.pressed:
		return
	match (event as InputEventKey).physical_keycode:
		KEY_SPACE:
			var m := view.markers
			if m.has_player:
				view.center = m.player_pos
				view.clamp_center()
			get_viewport().set_input_as_handled()
		KEY_EQUAL, KEY_KP_ADD:
			_zoom_at(view.size * 0.5, 1.25)
			get_viewport().set_input_as_handled()
		KEY_MINUS, KEY_KP_SUBTRACT:
			_zoom_at(view.size * 0.5, 0.8)
			get_viewport().set_input_as_handled()


func _on_view_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
			_dragging = mb.pressed
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom_at(mb.position, 1.15)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom_at(mb.position, 1.0 / 1.15)
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		if mm.button_mask == 0:
			_dragging = false  # the release went elsewhere (pause menu, focus lost)
			return
		view.center -= mm.relative / view.zoom
		view.clamp_center()


## Zooms keeping the map point under `at` (view pixels) in place.
func _zoom_at(at: Vector2, factor: float) -> void:
	var before := view.screen_to_world(at)
	view.zoom = clampf(view.zoom * factor, ZOOM_MIN, ZOOM_MAX)
	view.center += before - view.screen_to_world(at)
	view.clamp_center()


func _focus(pos: Vector2) -> void:
	view.center = pos
	view.zoom = maxf(view.zoom, 1.6)
	view.clamp_center()


func _refresh_lists(m: MapMarkers) -> void:
	var key := ""
	for o in m.objectives:
		key += "%s|%s|" % [o.label, o.sub]
	for l in m.landmarks:
		key += l.label + "|"
	if key == _list_key:
		return
	_list_key = key
	UiKit.clear(_objectives)
	UiKit.clear(_places)
	if m.objectives.is_empty():
		_objectives.add_child(UiKit.wrapped("Nothing right now. Deals you accept on your phone show up here.", 17, UiKit.DIM, SIDE_WIDTH - 40))
	for o in m.objectives:
		_objectives.add_child(_row("objective" if o.kind == "tutorial" else "deal", o.label, o.sub, o.pos))
	for l in m.landmarks:
		_places.add_child(_row(l.id, l.label, "", l.pos))


func _row(icon: String, text: String, sub: String, pos: Vector2) -> Control:
	var b := Button.new()
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(SIDE_WIDTH - 40, 46 if sub != "" else 36)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var hover := UiKit.box(Color(1, 1, 1, 0.06), 8)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	b.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.pressed.connect(_focus.bind(pos))
	var row := UiKit.hbox(10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b.add_child(row)
	var dot := Control.new()
	dot.custom_minimum_size = Vector2(30, 30)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dot.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	dot.draw.connect(func() -> void: MapIcons.draw(dot, icon, dot.size * 0.5, 12.0))
	row.add_child(dot)
	var col := UiKit.vbox(0)
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(col)
	var t := UiKit.label(text, 18, UiKit.TEXT, true)
	t.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	col.add_child(t)
	if sub != "":
		var s := UiKit.label(sub, 15, UiKit.DIM)
		s.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		col.add_child(s)
	return b
