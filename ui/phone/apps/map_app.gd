extends PhoneApp
## Map: the same drawn street map as the full map (M), north up and following
## the player, with landmarks and active objectives. Press M for the big map.

const ZOOMS := [0.6, 1.0, 1.6, 2.6]

var _zoom := 1
var _view: MapView


func _init() -> void:
	super()
	title = "Map"
	bar_color = Color(0.12, 0.2, 0.3)


func refresh() -> void:
	UiKit.clear(self)
	var frame := PanelContainer.new()
	var sb := UiKit.box(CityMapGeometry.BACKGROUND, 10)
	frame.add_theme_stylebox_override("panel", sb)
	frame.custom_minimum_size = Vector2(0, 520)
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(frame)
	_view = MapView.new()
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view.zoom = ZOOMS[_zoom]
	_view.street_label_size = 13
	_view.icon_radius = 9.0
	_view.edge_inset = 14.0
	frame.add_child(_view)

	var row := UiKit.hbox(8)
	add_child(row)
	var out := UiKit.flat_button("-", Color(0.25, 0.25, 0.27), 22)
	out.custom_minimum_size.x = 56
	out.pressed.connect(func() -> void: _set_zoom(_zoom - 1))
	var zin := UiKit.flat_button("+", Color(0.25, 0.25, 0.27), 22)
	zin.custom_minimum_size.x = 56
	zin.pressed.connect(func() -> void: _set_zoom(_zoom + 1))
	row.add_child(out)
	row.add_child(zin)
	var legend := UiKit.label(Settings.keys("{map} for the full map"), 16, UiKit.DIM)
	legend.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	legend.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	legend.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(legend)
	_follow()


func _set_zoom(z: int) -> void:
	_zoom = clampi(z, 0, ZOOMS.size() - 1)
	if _view:
		_view.zoom = ZOOMS[_zoom]


func _process(_delta: float) -> void:
	if is_visible_in_tree() and _view:
		_follow()


func _follow() -> void:
	var m := MapMarkers.collect(get_tree())
	_view.set_markers(m)
	_view.center = m.player_pos
