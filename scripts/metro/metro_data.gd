class_name MetroData
extends RefCounted
## The metro's layout from data/metro/metro.json: lines (a path along the
## ground plan, track offsets, how many cars) and stations (where the entrance
## is and which way the platform runs). Shared by the 3D line, the map and the
## phone. Positions are world x/z as Vector2 (+x east, +y south).

const PATH := "res://data/metro/metro.json"
## Length of a station's ramp from the street up to the platform, in meters.
const RAMP_RUN := 20.0
## Height of the car floor and platforms above the top of the rail.
const FLOOR_ABOVE_RAIL := 1.0

static var _shared: MetroData

var agency := "Metro Rail"
var rail_y := 7.5
var car_length := 14.0
var car_gap := 1.0
var car_width := 2.8
## id -> Line
var lines := {}
## Ordered station list.
var stations: Array[Station] = []


class Line:
	var id := ""
	var name := ""
	var color := Color(0.7, 0.33, 0.16)
	var path := PackedVector2Array()
	## Distance along the path at each path point.
	var dist := PackedFloat32Array()
	var length := 0.0
	var tracks: Array[float] = []
	## Which side (+1 or -1 lateral) each track's doors open to.
	var door_side: Array[int] = []
	var deck := Vector2(-4.9, 4.9)
	var cars := 3
	## Station ids in path order.
	var stops: Array[String] = []

	func point_at(s: float) -> Vector2:
		s = clampf(s, 0.0, length)
		for i in path.size() - 1:
			if s <= dist[i + 1] or i == path.size() - 2:
				var seg := dist[i + 1] - dist[i]
				var t := 0.0 if seg <= 0.0 else (s - dist[i]) / seg
				return path[i].lerp(path[i + 1], t)
		return path[path.size() - 1]

	## Unit direction of travel (increasing s) at s.
	func tangent_at(s: float) -> Vector2:
		var a := point_at(clampf(s - 4.0, 0.0, length))
		var b := point_at(clampf(s + 4.0, 0.0, length))
		return (b - a).normalized()

	## Lateral unit vector at s: the tangent turned a quarter to the right
	## (for a line running east this points south).
	func normal_at(s: float) -> Vector2:
		var t := tangent_at(s)
		return Vector2(-t.y, t.x)

	## World x/z of a point s along the line, `lateral` meters to the side.
	func offset_point(s: float, lateral: float) -> Vector2:
		return point_at(s) + normal_at(s) * lateral

	## Distance along the line of the path point closest to p.
	func project(p: Vector2) -> float:
		var best := INF
		var best_s := 0.0
		for i in path.size() - 1:
			var q := Geometry2D.get_closest_point_to_segment(p, path[i], path[i + 1])
			var d := q.distance_to(p)
			if d < best:
				best = d
				best_s = dist[i] + path[i].distance_to(q)
		return best_s


class Station:
	var id := ""
	var name := ""
	var line_id := ""
	## "island" (platform between two tracks) or "side" (platform beside one track).
	var kind := "island"
	## Street-level foot of the ramp.
	var entrance := Vector2.ZERO
	## +1 when the platform runs toward increasing s from the entrance, else -1.
	var dir := 1
	var platform_len := 60.0
	## Distance along the line of the ramp foot, the platform's near end and its middle.
	var s_entrance := 0.0
	var s_platform_start := 0.0
	var s_center := 0.0
	## Platform edges across the line, min and max lateral offset.
	var lateral := Vector2(-2.0, 2.0)

	## Optional map pin label (metro.json "map_label"), else "<name> Stn".
	var map_text := ""

	func display_name() -> String:
		return name

	func map_label() -> String:
		return map_text if map_text != "" else "%s Stn" % name


static func shared() -> MetroData:
	if _shared == null:
		_shared = MetroData.new()
		_shared._load(PATH)
	return _shared


func line(id: String) -> Line:
	return lines.get(id)


func station(id: String) -> Station:
	for st in stations:
		if st.id == id:
			return st
	return null


func stations_on(line_id: String) -> Array[Station]:
	var out: Array[Station] = []
	for st in stations:
		if st.line_id == line_id:
			out.append(st)
	return out


func platform_y() -> float:
	return rail_y + FLOOR_ABOVE_RAIL


func _load(path: String) -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		push_error("MetroData: could not read %s" % path)
		return
	var d: Dictionary = parsed
	agency = String(d.get("agency", agency))
	rail_y = float(d.get("rail_y", rail_y))
	car_length = float(d.get("car_length", car_length))
	car_gap = float(d.get("car_gap", car_gap))
	car_width = float(d.get("car_width", car_width))
	for ld in d.get("lines", []):
		var l := Line.new()
		l.id = String(ld.id)
		l.name = String(ld.get("name", l.id))
		l.color = Color(String(ld.get("color", "#b4532a")))
		for p in ld.path:
			l.path.append(Vector2(float(p[0]), float(p[1])))
		var acc := 0.0
		l.dist.append(0.0)
		for i in range(1, l.path.size()):
			acc += l.path[i - 1].distance_to(l.path[i])
			l.dist.append(acc)
		l.length = acc
		for t in ld.tracks:
			l.tracks.append(float(t))
		for s in ld.get("door_side", []):
			l.door_side.append(int(s))
		var deck: Array = ld.get("deck", [-4.9, 4.9])
		l.deck = Vector2(float(deck[0]), float(deck[1]))
		l.cars = int(ld.get("cars", 3))
		for s in ld.get("stops", []):
			l.stops.append(String(s))
		lines[l.id] = l
	for sd in d.get("stations", []):
		var st := Station.new()
		st.id = String(sd.id)
		st.name = String(sd.get("name", st.id))
		st.line_id = String(sd.line)
		st.kind = String(sd.get("kind", "island"))
		st.entrance = Vector2(float(sd.entrance[0]), float(sd.entrance[1]))
		st.dir = 1 if int(sd.get("dir", 1)) >= 0 else -1
		st.platform_len = float(sd.get("platform_len", 60))
		st.map_text = String(sd.get("map_label", ""))
		var l: Line = lines.get(st.line_id)
		if l == null:
			push_error("MetroData: station %s is on unknown line %s" % [st.id, st.line_id])
			continue
		st.s_entrance = l.project(st.entrance)
		st.s_platform_start = st.s_entrance + RAMP_RUN * st.dir
		st.s_center = st.s_platform_start + st.platform_len * 0.5 * st.dir
		var half_car := car_width * 0.5 + 0.05
		if st.kind == "island":
			st.lateral = Vector2(l.tracks[0] + half_car, l.tracks[l.tracks.size() - 1] - half_car)
		else:
			var side := l.door_side[0] if not l.door_side.is_empty() else -1
			var inner := l.tracks[0] + half_car * side
			st.lateral = Vector2(minf(inner, inner + 3.0 * side), maxf(inner, inner + 3.0 * side))
		stations.append(st)
	# Keep each line's stops in path order.
	for l in lines.values():
		l.stops.sort_custom(func(a: String, b: String) -> bool:
			return station(a).s_center < station(b).s_center)
