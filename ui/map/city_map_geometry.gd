class_name CityMapGeometry
extends RefCounted
## The drawn street map of the neighborhood, made from the same JSON the 3D city
## is built from (data/map/back_of_the_yards.json). Parsed once and shared by the
## full map, the minimap and the phone's map app.
##
## The map is drawn in world meters (x east, z south as screen y), as tiles of
## cached canvas commands, so panning and zooming only change a transform and
## off-screen tiles are culled.

const MAP_PATH := "res://data/map/back_of_the_yards.json"
const TILE := 250.0

## Draw order, bottom to top.
enum Layer { AREAS, ALLEYS, STREETS, MAJOR, BUILDINGS, RAILS, METRO }

const BACKGROUND := Color("16181c")
const AREA_COLORS := {
	"green": Color("1f3326"),
	"industrial": Color("1f2025"),
	"brownfield": Color("221f1c"),
	"railway": Color("221e24"),
}
const ALLEY := Color("272a30")
const STREET := Color("454852")
const MAJOR_STREET := Color("6a6658")
const BUILDING := Color("2f3239")
const BUILDING_BIG := Color("2b2d33")
const RAIL := Color("5d4f45")
const MAJOR_CLASSES := ["primary", "secondary", "tertiary"]

static var _cache: CityMapGeometry
static var _cache_key := -1

var bounds := Rect2()
## [{pts: PackedVector2Array, w: float, c: String, name: String}], named streets only.
var streets: Array[Dictionary] = []
## Street label anchors, longest straight first: {name, at, angle, length}.
var label_spots: Array[Dictionary] = []
## Flat list of street segments for nearest-street lookups: [a, b, name, ...].
var _segments: Array = []
## layer -> tile key -> {tris: [pts, colors], lines: [[pts, width, color]], dashes: [...]}
var _tiles := {}


## The shared geometry. Uses the live map's data when a MapBuilder is in the tree
## (so buildings removed for gameplay sites are gone here too), else the file.
static func get_shared(tree: SceneTree = null) -> CityMapGeometry:
	var data: Dictionary = {}
	var map := MapSite.find_map(tree) if tree else null
	if map and not map.data.is_empty():
		data = map.data
	# Keyed on the building list's contents (count plus a sample of positions), so a level
	# that cleared different sites gets its own geometry.
	var key: int = _data_key(data)
	if _cache and (_cache_key == key or data.is_empty()):
		return _cache
	if data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(MAP_PATH))
		data = parsed if parsed is Dictionary else {}
	_cache = CityMapGeometry.new()
	_cache._build(data)
	_cache_key = key
	return _cache


static func _data_key(data: Dictionary) -> int:
	if data.is_empty():
		return 0
	var b: Array = data.get("buildings", [])
	var h := b.size()
	for i in range(0, b.size(), maxi(1, b.size() / 64)):
		var pts: Array = b[i].get("pts", [])
		h = hash([h, pts[0], pts[1]]) if pts.size() >= 2 else hash([h, i])
	return h


static func _pts(flat: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(flat.size() / 2)
	for i in out.size():
		out[i] = Vector2(flat[i * 2], flat[i * 2 + 1])
	return out


func _build(data: Dictionary) -> void:
	var b: Array = data.get("meta", {}).get("bounds", [-1000, -1000, 1000, 1000])
	bounds = Rect2(Vector2(b[0], b[1]), Vector2(b[2] - b[0], b[3] - b[1]))
	for a in data.get("areas", []):
		var kind: String = a.get("c", "")
		var color: Color
		if a.get("k", "") == "green":
			color = AREA_COLORS.green
		elif AREA_COLORS.has(kind):
			color = AREA_COLORS[kind]
		else:
			continue
		_add_polygon(Layer.AREAS, _pts(a.pts), color)
	for r in data.get("roads", []):
		var pts := _pts(r.pts)
		if pts.size() < 2:
			continue
		var c: String = r.get("c", "")
		var w := float(r.get("w", 8))
		var layer := Layer.ALLEYS if c == "alley" else (Layer.MAJOR if c in MAJOR_CLASSES else Layer.STREETS)
		var color: Color = ALLEY if layer == Layer.ALLEYS else (MAJOR_STREET if layer == Layer.MAJOR else STREET)
		if c in ["service", "pedestrian"]:
			color = ALLEY
			w = minf(w, 5.0)
		_add_line(layer, pts, w, color)
		var nm: String = r.get("name", "")
		if nm != "" and c != "alley":
			streets.append({"pts": pts, "w": w, "c": c, "name": nm})
			for i in pts.size() - 1:
				_segments.append_array([pts[i], pts[i + 1], nm])
	for bld in data.get("buildings", []):
		var poly := _pts(bld.pts)
		if poly.size() >= 3:
			_add_polygon(Layer.BUILDINGS, poly, BUILDING_BIG if bld.get("k", "") in ["industrial", "building", "retail", "school", "church", "public"] else BUILDING)
	for r in data.get("rails", []):
		var pts := _pts(r.pts)
		if pts.size() >= 2:
			_add_line(Layer.RAILS, pts, 1.6, RAIL, true)
	_add_metro()
	_build_label_spots()


## The elevated metro (data/metro/metro.json) as a thick line in its color.
func _add_metro() -> void:
	if not FileAccess.file_exists(MetroData.PATH):
		return
	var md := MetroData.shared()
	for l in md.lines.values():
		# in ~100 m pieces so each lands in the tile it crosses; outlines first
		for pass_ in 2:
			var s := 0.0
			while s < l.length - 0.5:
				var e := minf(s + 100.0, l.length)
				var piece := PackedVector2Array([l.point_at(s), l.point_at((s + e) * 0.5), l.point_at(e)])
				if pass_ == 0:
					_add_line(Layer.METRO, piece, 7.0, Color(0.05, 0.05, 0.06, 0.9))
				else:
					_add_line(Layer.METRO, piece, 4.5, l.color)
				s = e


func _tile(layer: int, at: Vector2) -> Dictionary:
	var key := Vector2i(floori(at.x / TILE), floori(at.y / TILE))
	if not _tiles.has(layer):
		_tiles[layer] = {}
	var tiles: Dictionary = _tiles[layer]
	if not tiles.has(key):
		tiles[key] = {"points": PackedVector2Array(), "colors": PackedColorArray(),
			"indices": PackedInt32Array(), "lines": [], "dashes": []}
	return tiles[key]


func _add_polygon(layer: int, poly: PackedVector2Array, color: Color) -> void:
	var idx := Geometry2D.triangulate_polygon(poly)
	if idx.is_empty():
		return
	var center := Vector2.ZERO
	for p in poly:
		center += p
	var t := _tile(layer, center / poly.size())
	var base: int = t.points.size()
	t.points.append_array(poly)
	for p in poly:
		t.colors.append(color)
	for i in idx:
		t.indices.append(base + i)


func _add_line(layer: int, pts: PackedVector2Array, width: float, color: Color, dashed := false) -> void:
	# Long roads go in ~100 m pieces, each into the tile it crosses, so a tile's bounds stay
	# tile-sized and culling works (one road across the map would otherwise sit in one tile).
	const PIECE := 100.0
	var piece := PackedVector2Array([pts[0]])
	var run := 0.0
	for i in range(1, pts.size()):
		var a := pts[i - 1]
		var b := pts[i]
		var seg := a.distance_to(b)
		var at := 0.0
		while run + (seg - at) > PIECE:
			at += PIECE - run
			var cut := a.lerp(b, at / seg)
			piece.append(cut)
			_add_piece(layer, piece, width, color, dashed)
			piece = PackedVector2Array([cut])
			run = 0.0
		run += seg - at
		piece.append(b)
	if piece.size() >= 2:
		_add_piece(layer, piece, width, color, dashed)


func _add_piece(layer: int, pts: PackedVector2Array, width: float, color: Color, dashed: bool) -> void:
	var t := _tile(layer, (pts[0] + pts[pts.size() - 1]) * 0.5)
	(t.dashes if dashed else t.lines).append([pts, width, color])


## Picks where street names can go: the longest straight piece of each road.
func _build_label_spots() -> void:
	for s in streets:
		var pts: PackedVector2Array = s.pts
		var best := -1
		var best_len := 0.0
		for i in pts.size() - 1:
			var l := pts[i].distance_to(pts[i + 1])
			if l > best_len:
				best_len = l
				best = i
		if best < 0 or best_len < 40.0:
			continue
		var a := pts[best]
		var b := pts[best + 1]
		var angle := (b - a).angle()
		if angle > PI / 2.0 or angle < -PI / 2.0:
			angle += PI  # keep text upright
		angle = wrapf(angle, -PI, PI)
		label_spots.append({"name": s.name, "at": (a + b) * 0.5, "angle": angle, "length": best_len, "major": s.c in MAJOR_CLASSES})
	label_spots.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		if x.major != y.major:
			return x.major
		return x.length > y.length)


## Name id (as in the map data) of the named street nearest a point, within
## max_distance meters, else "".
func nearest_street(at: Vector2, max_distance := 25.0) -> String:
	var best := max_distance
	var name := ""
	var i := 0
	while i < _segments.size():
		var a: Vector2 = _segments[i]
		var b: Vector2 = _segments[i + 1]
		i += 3
		# quick reject on the bounding box
		if at.x < minf(a.x, b.x) - best or at.x > maxf(a.x, b.x) + best \
				or at.y < minf(a.y, b.y) - best or at.y > maxf(a.y, b.y) + best:
			continue
		var d := at.distance_to(Geometry2D.get_closest_point_to_segment(at, a, b))
		if d < best:
			best = d
			name = _segments[i - 1]
	return name


## Adds the map's drawing nodes (one per layer and tile) under a Node2D.
func instance_into(parent: Node2D) -> void:
	for layer in Layer.values():
		var holder := Node2D.new()
		holder.name = Layer.keys()[layer]
		parent.add_child(holder)
		for key in _tiles.get(layer, {}):
			var tile := MapTile.new()
			tile.data = _tiles[layer][key]
			holder.add_child(tile)


## One tile of one layer. Its draw commands are recorded once and reused.
class MapTile extends Node2D:
	var data: Dictionary

	func _draw() -> void:
		if not data.indices.is_empty():
			RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), data.indices, data.points, data.colors)
		for l in data.lines:
			var pts: PackedVector2Array = l[0]
			var w: float = l[1]
			var c: Color = l[2]
			draw_polyline(pts, c, w)
			# round the joints and ends so street pieces meet cleanly
			for p in pts:
				draw_circle(p, w * 0.5, c)
		for l in data.dashes:
			var pts: PackedVector2Array = l[0]
			for i in pts.size() - 1:
				draw_dashed_line(pts[i], pts[i + 1], l[2], l[1], 6.0)
