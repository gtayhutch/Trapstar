class_name GroundMesher
extends RefCounted
## One seamless ground surface for the whole map.
##
## Every spot of ground belongs to exactly one surface: street asphalt, an alley apron, an
## alley, a sidewalk, a rail bed, a park or lot, or plain yard. The shapes are cut against
## each other in that priority order and against the terrain triangles, so nothing overlaps
## (no z-fighting) and every piece lies on one flat terrain triangle at a fixed offset (no
## floating edges, and the terrain never pokes through).
##
## Everything sits on the terrain except the street asphalt, which is sunk by a curb height,
## and alley aprons, which ramp down from the sidewalk to the street. Where a lower surface
## meets a higher one, a vertical curb face closes the step.

const ROAD_Y := -0.14 ## street asphalt below the sidewalk/yard grade (curb height)
const CURB_RADIUS := 3.5 ## rounded curb corners at street junctions
const PROBE := 0.05 ## how far past an edge to look for the surface beside it
## Where the first probe finds another street, closer looks for a sliver of sidewalk squeezed
## between two overlapping streets (a few millimetres to a couple of centimetres wide).
const SLIVER_PROBES := [0.01, 0.004]
const TOP_PROBE := 0.004 ## where a curb face reads the height of the ground beside it

enum Layer { ROAD, APRON, ALLEY, WALK, RAIL, AREA, YARD }

const ASPHALT_TINT := Color(0.72, 0.72, 0.74)
const WEAR := Color(1, 0.75, 0.75) ## light vertex wear in the kit shader

var map: MapBuilder
var dresser: StreetDresser

## Each shape: {layer, poly: PackedVector2Array, color, o: Vector2 (uv origin), d: Vector2 (uv axis), tile}
var _shapes: Array[Dictionary] = []
var _cells := {} ## terrain cell Vector2i -> Array[int] shape indices, priority order
var _cell: float
var _x0: float
var _z0: float
var _w: int
var _h: int

var _chunks := {} ## chunk Vector2i -> {material key -> GroundBuf}
var stats := {}


func _init(p_map: MapBuilder, p_dresser: StreetDresser) -> void:
	map = p_map
	dresser = p_dresser
	var t: Dictionary = map._terrain
	_cell = t.cell
	_x0 = t.x0
	_z0 = t.z0
	_w = t.w
	_h = t.h


## Builds the ground meshes as children of the map. The result is cached in user://, so only
## the first run after the map data or this script changes pays for the cutting.
func build() -> void:
	var t0 := Time.get_ticks_msec()
	var key := _cache_key()
	if _load_cache(key):
		stats["cached"] = true
		stats["ms_load"] = Time.get_ticks_msec() - t0
		return
	_collect_shapes()
	var t1 := Time.get_ticks_msec()
	_mesh_terrain()
	var t2 := Time.get_ticks_msec()
	_commit(key)
	stats["shapes"] = _shapes.size()
	stats["ms_shapes"] = t1 - t0
	stats["ms_mesh"] = t2 - t1
	stats["ms_commit"] = Time.get_ticks_msec() - t2


# ---------------------------------------------------------------- shapes

func _collect_shapes() -> void:
	var roads: Array = map.data.roads
	var ends := _road_ends()
	var bands: Array = [] # [poly, rect] street sidewalk bands, for alley aprons
	var alley_polys: Array = []
	for i in roads.size():
		var r: Dictionary = roads[i]
		var line := MapBuilder._pts(r.pts)
		if line.size() < 2:
			continue
		var half := float(r.w) * 0.5
		var street: bool = r.c != "alley" and r.c != "pedestrian"
		var frame := _frame(line)
		if street:
			for poly in _outline(line, half, ends, i, true):
				_gutter(_add(Layer.ROAD, poly, Color.WHITE, frame[0], frame[1], StreetDresser.ASPHALT_TILE, -half), line, half)
			var bh := half + MapBuilder.SIDEWALK
			for poly in _outline(line, bh, ends, i, true, MapBuilder.SIDEWALK):
				_add(Layer.WALK, poly, Color.WHITE, frame[0], frame[1], StreetDresser.SLAB, -half)
				bands.append([poly, _rect(poly)])
		else:
			for poly in _outline(line, half, ends, i, false):
				alley_polys.append([poly, frame, line, half])
	for f in _fillets():
		_gutter(_add(Layer.ROAD, f, Color.WHITE, Vector2.ZERO, Vector2(0, 1), StreetDresser.ASPHALT_TILE, 0.0), PackedVector2Array(), 0.0)
	for ap in alley_polys:
		var poly: PackedVector2Array = ap[0]
		var frame: Array = ap[1]
		var rect := _rect(poly)
		for b in bands:
			if not rect.intersects(b[1]):
				continue
			for piece in Geometry2D.intersect_polygons(poly, b[0]):
				_add(Layer.APRON, piece, Color.WHITE, frame[0], frame[1], StreetDresser.ASPHALT_TILE, 0.0)
		_gutter(_add(Layer.ALLEY, poly, Color.WHITE, frame[0], frame[1], StreetDresser.ASPHALT_TILE, 0.0), ap[2], ap[3])
	for r in map.data.rails:
		var line := MapBuilder._pts(r.pts)
		if line.size() < 2:
			continue
		for poly in Geometry2D.offset_polyline(line, 2.0, Geometry2D.JOIN_MITER, Geometry2D.END_BUTT):
			_add(Layer.RAIL, poly, MapBuilder.RAIL_COLOR, Vector2.ZERO, Vector2(0, 1), 1.0, 0.0)
	for a in map.data.areas:
		var col: Color = MapBuilder.AREA_COLOR.get(a.k, MapBuilder.AREA_COLOR.lot)
		if a.k == "lot" and MapBuilder.LOT_GROUND.has(a.get("c", "")):
			col.a = MapBuilder.LOT_GROUND[a.c]
		_add(Layer.AREA, MapBuilder._pts(a.pts), col, Vector2.ZERO, Vector2(0, 1), 1.0, 0.0)
	# priority order inside each cell: layer first, then the order shapes were added
	for key in _cells:
		(_cells[key] as Array).sort_custom(func(x: int, y: int) -> bool:
			var lx: int = _shapes[x].layer
			var ly: int = _shapes[y].layer
			return lx < ly or (lx == ly and x < y))


func _add(layer: int, poly: PackedVector2Array, col: Color, o: Vector2, d: Vector2, tile: float, u0: float) -> int:
	if poly.size() < 3 or absf(_signed_area(poly)) < 0.01:
		return -1
	var idx := _shapes.size()
	var rect := _rect(poly)
	_shapes.append({"layer": layer, "poly": poly, "color": col, "o": o, "d": d, "tile": tile, "u0": u0, "rect": rect})
	var j0 := clampi(floori((rect.position.x - _x0) / _cell), 0, _w - 2)
	var j1 := clampi(floori((rect.end.x - _x0) / _cell), 0, _w - 2)
	var i0 := clampi(floori((rect.position.y - _z0) / _cell), 0, _h - 2)
	var i1 := clampi(floori((rect.end.y - _z0) / _cell), 0, _h - 2)
	for i in range(i0, i1 + 1):
		for j in range(j0, j1 + 1):
			var key := Vector2i(j, i)
			if not _cells.has(key):
				_cells[key] = []
			_cells[key].append(idx)
	return idx


## Remembers the centre line of a street or alley shape, so its vertices can carry
## where they sit across it (the weather shader pools rain in gutters from that).
## An empty line marks a curb-corner fillet, which is all gutter.
func _gutter(idx: int, line: PackedVector2Array, half: float) -> void:
	if idx >= 0:
		_shapes[idx]["line"] = line
		_shapes[idx]["half"] = half


## Vertex colour for a street or alley vertex: r = half width / 20 m, a = side-to-side
## position (-1 one edge, 0 centre, 1 other edge) as 0..1. g and b keep the kit's wear.
## Signed, so it interpolates straight across the street. (weather_pool in weather.gdshaderinc)
static func _gutter_color(shape: Dictionary, p: Vector2) -> Color:
	var line: PackedVector2Array = shape.line
	var half: float = shape.half
	if line.size() < 2:
		return Color(1.0 / 20.0, WEAR.g, WEAR.b, 0.975)
	var best := INF
	var lat := 0.0
	for k in line.size() - 1:
		var a := line[k]
		var b := line[k + 1]
		var q := Geometry2D.get_closest_point_to_segment(p, a, b)
		var dist := q.distance_to(p)
		if dist < best:
			best = dist
			lat = dist * signf((b - a).cross(p - a))
	return Color(clampf(half / 20.0, 0.0, 0.98), WEAR.g, WEAR.b, clampf(lat / maxf(half, 0.1) * 0.5 + 0.5, 0.0, 1.0))


static func _rect(poly: PackedVector2Array) -> Rect2:
	var r := Rect2(poly[0], Vector2.ZERO)
	for p in poly:
		r = r.expand(p)
	return r


static func _signed_area(poly: PackedVector2Array) -> float:
	var s := 0.0
	for k in poly.size():
		var a := poly[k]
		var b := poly[(k + 1) % poly.size()]
		s += a.x * b.y - b.x * a.y
	return s * 0.5


## UV frame for a street: origin at its start, axis along its longest segment.
static func _frame(line: PackedVector2Array) -> Array:
	var best := Vector2(0, 1)
	var best_l := -1.0
	for k in line.size() - 1:
		var l := line[k].distance_to(line[k + 1])
		if l > best_l:
			best_l = l
			best = (line[k + 1] - line[k]) / maxf(l, 0.001)
	return [line[0], best]


## Endpoint of every road -> half widths of the other roads meeting there, and "bridge": how
## far to stretch a street end that stops short of another street end facing it (the map data
## has small gaps where a street crosses an alley).
func _road_ends() -> Dictionary:
	var out := {}
	var roads: Array = map.data.roads
	var tips: Array = [] # [road, end point, outward direction]
	for i in roads.size():
		var line := MapBuilder._pts(roads[i].pts)
		if line.size() < 2 or roads[i].c == "alley" or roads[i].c == "pedestrian":
			continue
		tips.append([i, line[0], (line[0] - line[1]).normalized()])
		tips.append([i, line[line.size() - 1], (line[line.size() - 1] - line[line.size() - 2]).normalized()])
	for i in roads.size():
		var line := MapBuilder._pts(roads[i].pts)
		if line.size() < 2:
			continue
		for e in [line[0], line[line.size() - 1]]:
			var others := {"street": INF, "any": INF, "bridge": 0.0}
			for si in dresser._grid.get(Vector2i(floori(e.x / StreetDresser.GRID), floori(e.y / StreetDresser.GRID)), []):
				var s: Array = dresser._segs[si]
				if s[4] == i:
					continue
				if Geometry2D.get_closest_point_to_segment(e, s[0], s[1]).distance_to(e) > 1.0:
					continue
				others.any = minf(others.any, float(s[2]))
				if s[3] != "alley":
					others.street = minf(others.street, float(s[2]))
			if others.street == INF:
				for t in tips:
					if t[0] == i or (t[1] as Vector2).distance_to(e) > 15.0:
						continue
					var gap: Vector2 = t[1] - e
					var tip_out: Vector2 = t[2]
					if gap.length() > 0.5 and gap.normalized().dot(-tip_out) > 0.95:
						others.bridge = maxf(others.bridge, gap.length() * 0.5 + 0.25)
			out["%d|%d,%d" % [i, roundi(e.x * 10.0), roundi(e.y * 10.0)]] = others
	return out


## Outline of a road strip `half` wide on each side. Ends that meet another road are pushed
## past the junction by the narrower of the two half widths, so corners close without the
## strip poking out the far side of a narrower crossing street. Dead ends are cut square.
func _outline(line: PackedVector2Array, half: float, ends: Dictionary, road: int, street: bool, extra := 0.0) -> Array:
	var pts := line.duplicate()
	var n := pts.size()
	for k in [0, n - 1]:
		var e: Vector2 = line[k]
		var info: Dictionary = ends.get("%d|%d,%d" % [road, roundi(e.x * 10.0), roundi(e.y * 10.0)], {})
		var other: float = info.get("street" if street else "any", INF)
		var ext: float
		if other != INF:
			ext = minf(half, other + extra)
		elif street and info.get("bridge", 0.0) > 0.0:
			ext = info.bridge
		else:
			continue
		var nb: Vector2 = line[1] if k == 0 else line[n - 2]
		pts[k] = e + (e - nb).normalized() * ext
	return Geometry2D.offset_polyline(pts, half, Geometry2D.JOIN_MITER, Geometry2D.END_BUTT)


## Rounded curb returns: the sliver of street between the two curb lines and the arc.
func _fillets() -> Array:
	var out := []
	for j in dresser._junctions():
		var hit: Vector2 = j.pos
		var arms: Array = j.arms
		for k in arms.size():
			var a1: Array = arms[k]
			var a2: Array = arms[(k + 1) % arms.size()]
			if a1[0] == a2[0]:
				continue
			var u1: Vector2 = a1[1]
			var u2: Vector2 = a2[1]
			var sin_t := absf(u1.cross(u2))
			if sin_t < 0.5 or u1.dot(u2) < -0.5:
				continue
			var c0 := hit + u1 * float(a2[2]) / sin_t + u2 * float(a1[2]) / sin_t
			var theta := u1.angle_to(u2)
			var half_t := absf(theta) * 0.5
			var tl := CURB_RADIUS / tan(half_t)
			if tl > 6.0:
				continue
			var t1 := c0 + u1 * tl
			var t2 := c0 + u2 * tl
			var center := c0 + (u1 + u2).normalized() * CURB_RADIUS / sin(half_t)
			var b1 := (t1 - center).angle()
			var b2 := (t2 - center).angle()
			var sweep := wrapf(b2 - b1, -PI, PI)
			var poly := PackedVector2Array([c0, t1])
			for s in range(1, 8):
				poly.append(center + Vector2.from_angle(b1 + sweep * s / 8.0) * CURB_RADIUS)
			poly.append(t2)
			out.append(poly)
	return out


# ---------------------------------------------------------------- heights

## Ground (terrain) height at a point, matching the terrain triangles exactly.
func terrain_y(p: Vector2) -> float:
	return map.ground_height(p.x, p.y)


## Distance from p to the nearest street curb (negative on the asphalt).
func _curb_distance(p: Vector2) -> float:
	var best := INF
	for si in dresser._grid.get(Vector2i(floori(p.x / StreetDresser.GRID), floori(p.y / StreetDresser.GRID)), []):
		var s: Array = dresser._segs[si]
		if s[3] == "alley":
			continue
		best = minf(best, Geometry2D.get_closest_point_to_segment(p, s[0], s[1]).distance_to(p) - float(s[2]))
	return best


## Offset above the terrain of a layer's surface at p.
func layer_offset(layer: int, p: Vector2) -> float:
	match layer:
		Layer.ROAD:
			return ROAD_Y
		Layer.APRON:
			return lerpf(ROAD_Y, 0.0, clampf(_curb_distance(p) / MapBuilder.SIDEWALK, 0.0, 1.0))
	return 0.0


## The shape that owns point p (highest priority shape containing it), or -1 for yard.
func shape_at(p: Vector2) -> int:
	var key := Vector2i(clampi(floori((p.x - _x0) / _cell), 0, _w - 2), clampi(floori((p.y - _z0) / _cell), 0, _h - 2))
	for si in _cells.get(key, []):
		var s: Dictionary = _shapes[si]
		if (s.rect as Rect2).grow(0.01).has_point(p) and Geometry2D.is_point_in_polygon(p, s.poly):
			return si
	return -1


func layer_at(p: Vector2) -> int:
	var si := shape_at(p)
	return Layer.YARD if si < 0 else int(_shapes[si].layer)


# ---------------------------------------------------------------- meshing

func _mesh_terrain() -> void:
	# one job per render chunk, run on all cores (Geometry2D and the shape tables are read-only)
	var jobs_by_chunk := {}
	for i in range(_h - 1):
		for j in range(_w - 1):
			var ck := Vector2i(floori((_x0 + j * _cell) / map.chunk_size), floori((_z0 + i * _cell) / map.chunk_size))
			if not jobs_by_chunk.has(ck):
				var job := GroundJob.new()
				job.chunk = ck
				jobs_by_chunk[ck] = job
			(jobs_by_chunk[ck] as GroundJob).cells.append(Vector2i(j, i))
	var jobs: Array = jobs_by_chunk.values()
	if OS.get_processor_count() > 1:
		var gid := WorkerThreadPool.add_group_task(func(k: int) -> void: _run_job(jobs[k]), jobs.size(), -1, true, "GroundMesher")
		WorkerThreadPool.wait_for_group_task_completion(gid)
	else:
		for job in jobs:
			_run_job(job)
	var walls := 0
	for job in jobs:
		_chunks[job.chunk] = job.bufs
		walls += job.walls
	stats["walls"] = walls


func _run_job(job: GroundJob) -> void:
	var yard_col := Color(0.33, 0.31, 0.26, MapBuilder.GROUND_YARD)
	var hs: PackedFloat32Array = map._heights
	for cell in job.cells:
		var j := cell.x
		var i := cell.y
		var p00 := Vector2(_x0 + j * _cell, _z0 + i * _cell)
		var p10 := p00 + Vector2(_cell, 0)
		var p01 := p00 + Vector2(0, _cell)
		var p11 := p00 + Vector2(_cell, _cell)
		var h00 := hs[i * _w + j]
		var h10 := hs[i * _w + j + 1]
		var h01 := hs[(i + 1) * _w + j]
		var h11 := hs[(i + 1) * _w + j + 1]
		var list: Array = _cells.get(cell, [])
		# the two terrain triangles (same split as MapBuilder), as [poly, plane origin, slope x, slope z]
		var planes := [[PackedVector2Array([p00, p10, p01]), Vector3(p00.x, h00, p00.y), (h10 - h00) / _cell, (h01 - h00) / _cell],
				[PackedVector2Array([p10, p11, p01]), Vector3(p11.x, h11, p11.y), (h11 - h01) / _cell, (h11 - h10) / _cell]]
		for pl in planes:
			job.plane = pl
			if list.is_empty():
				_emit_piece(job, pl[0], -1, yard_col)
			else:
				_cut(job, pl[0], list, yard_col)


## Height of the job's terrain triangle at p.
static func _plane_y(job: GroundJob, p: Vector2) -> float:
	var o: Vector3 = job.plane[1]
	return o.y + float(job.plane[2]) * (p.x - o.x) + float(job.plane[3]) * (p.y - o.z)


## Cuts one terrain triangle into the pieces owned by each shape, in priority order.
func _cut(job: GroundJob, tri: PackedVector2Array, list: Array, yard_col: Color) -> void:
	var rest: Array = [tri]
	for si in list:
		var s: Dictionary = _shapes[si]
		var shape: PackedVector2Array = s.poly
		var next: Array = []
		var work: Array = rest.duplicate()
		var guard := 0
		while not work.is_empty():
			var r: PackedVector2Array = work.pop_back()
			if not _rect(r).intersects(s.rect):
				next.append(r)
				continue
			var inside := Geometry2D.intersect_polygons(r, shape)
			if inside.is_empty():
				next.append(r)
				continue
			var area_in := 0.0
			for piece in inside:
				area_in += absf(_signed_area(piece))
			var outside: Array = []
			if area_in < absf(_signed_area(r)) - 0.001:
				outside = Geometry2D.clip_polygons(r, shape)
				if _has_hole(outside):
					if guard < 16:
						# the shape sits inside this piece; split it so the cut leaves no hole
						guard += 1
						work.append_array(_split(r, s.rect.get_center()))
						continue
					# Still a hole after all the splits: the piece around it can't be drawn
					# without covering the shape, so leave this piece uncut (yard, no overlap).
					next.append(r)
					continue
			for piece in inside:
				_emit_piece(job, piece, si, Color.WHITE)
			next.append_array(outside)
		rest = next
		if rest.is_empty():
			return
	for r in rest:
		_emit_piece(job, r, -1, yard_col)


static func _has_hole(polys: Array) -> bool:
	if polys.size() < 2:
		return false
	var cw := Geometry2D.is_polygon_clockwise(polys[0])
	for p in polys:
		if Geometry2D.is_polygon_clockwise(p) != cw:
			return true
	return false


## Splits a polygon in two along a line through `at`, across its longer side.
static func _split(poly: PackedVector2Array, at: Vector2) -> Array:
	var r := _rect(poly)
	var big := 1e4
	var a: PackedVector2Array
	var b: PackedVector2Array
	if r.size.x >= r.size.y:
		var x := clampf(at.x, r.position.x + r.size.x * 0.25, r.end.x - r.size.x * 0.25)
		a = PackedVector2Array([Vector2(x - big, -big), Vector2(x, -big), Vector2(x, big), Vector2(x - big, big)])
		b = PackedVector2Array([Vector2(x, -big), Vector2(x + big, -big), Vector2(x + big, big), Vector2(x, big)])
	else:
		var z := clampf(at.y, r.position.y + r.size.y * 0.25, r.end.y - r.size.y * 0.25)
		a = PackedVector2Array([Vector2(-big, z - big), Vector2(big, z - big), Vector2(big, z), Vector2(-big, z)])
		b = PackedVector2Array([Vector2(-big, z), Vector2(big, z), Vector2(big, z + big), Vector2(-big, z + big)])
	return Geometry2D.intersect_polygons(poly, a) + Geometry2D.intersect_polygons(poly, b)


static func _buf(job: GroundJob, key: String) -> GroundBuf:
	var c: Dictionary = job.bufs
	if not c.has(key):
		var b := GroundBuf.new()
		b.kit = key != "ground"
		c[key] = b
	return c[key]


const LAYER_MAT := {Layer.ROAD: "MI_Asphalt", Layer.APRON: "MI_AlleyGround", Layer.ALLEY: "MI_AlleyGround",
		Layer.WALK: "MI_Sidewalk"}


## Emits one flat piece lying inside the job's terrain triangle.
func _emit_piece(job: GroundJob, poly: PackedVector2Array, si: int, col: Color) -> void:
	if poly.size() < 3:
		return
	var idx: PackedInt32Array
	if poly.size() == 3:
		idx = PackedInt32Array([0, 1, 2])
	else:
		var tri := _triangulate(poly)
		poly = tri[0]
		idx = tri[1]
		if idx.is_empty():
			return
	var count := poly.size()
	var layer: int = Layer.YARD if si < 0 else int(_shapes[si].layer)
	var mat_key: String = LAYER_MAT.get(layer, "ground")
	var buf := _buf(job, mat_key)
	var flat := layer != Layer.APRON
	var off := layer_offset(layer, poly[0]) if flat else 0.0
	var start := buf.v.size()
	var shape: Dictionary = {} if si < 0 else _shapes[si]
	var kit := mat_key != "ground"
	for k in count:
		var p := poly[k]
		buf.v.append(Vector3(p.x, _plane_y(job, p) + (off if flat else layer_offset(layer, p)), p.y))
		if kit:
			var uv := _uv(shape, p)
			buf.uv.append(uv)
			buf.uv2.append(uv * 0.25)
		else:
			buf.uv.append(p)
	# flat piece: one normal and tangent for all of it
	var nrm := Vector3(-float(job.plane[2]), 1.0, -float(job.plane[3])).normalized()
	if not flat:
		# sloped apron: the area-weighted normal of all its triangles (one sliver triangle
		# alone can point anywhere, and a sideways normal reads as a curb face)
		nrm = Vector3.ZERO
		for t in range(0, idx.size(), 3):
			var a := buf.v[start + idx[t]]
			var tn := (buf.v[start + idx[t + 1]] - a).cross(buf.v[start + idx[t + 2]] - a)
			nrm += tn * signf(tn.y)
		nrm = nrm.normalized() if nrm.length_squared() > 1e-12 else Vector3.UP
	var tan_dir := Vector3.RIGHT
	var along := Vector3.BACK
	if kit:
		col = WEAR
		var d: Vector2 = shape.d
		tan_dir = Vector3(-d.y, 0, d.x)
		along = Vector3(d.x, 0, d.y)
	elif si >= 0:
		col = shape.color
	var tan := (tan_dir - nrm * nrm.dot(tan_dir)).normalized()
	var w := -signf(nrm.cross(tan).dot(along))
	var tw := PackedFloat32Array([tan.x, tan.y, tan.z, w])
	var ns := PackedVector3Array()
	ns.resize(count)
	ns.fill(nrm)
	buf.n.append_array(ns)
	var cs := PackedColorArray()
	cs.resize(count)
	cs.fill(col)
	if kit and shape.has("line"):
		for k in count:
			cs[k] = _gutter_color(shape, poly[k])
	buf.c.append_array(cs)
	for k in count:
		buf.t.append_array(tw)
	# front faces are clockwise seen from above. Ear clipping keeps the polygon's winding, but
	# the Delaunay fallback in _triangulate() does not, so each triangle is checked on its own
	# (a triangle wound the wrong way is culled: a see-through hole from above).
	for t in range(0, idx.size(), 3):
		var p0 := poly[idx[t]]
		buf.i.append(start + idx[t])
		if (poly[idx[t + 1]] - p0).cross(poly[idx[t + 2]] - p0) < 0.0:
			buf.i.append(start + idx[t + 2])
			buf.i.append(start + idx[t + 1])
		else:
			buf.i.append(start + idx[t + 1])
			buf.i.append(start + idx[t + 2])
	if layer == Layer.ROAD or layer == Layer.APRON:
		var vs := buf.v.slice(start, start + count)
		_walls(job, poly, vs, layer)


## Triangles for a cut piece, as [points, indices]. Geometry2D.triangulate_polygon (ear
## clipping) gives up on the pieces the clipper sometimes returns: repeated or collinear
## points, or an outline that touches itself. A dropped piece was a hole in the ground with
## no collision (the player fell through), so this falls back step by step.
static func _triangulate(poly: PackedVector2Array) -> Array:
	var idx := Geometry2D.triangulate_polygon(poly)
	if not idx.is_empty():
		return [poly, idx]
	# 1. drop repeated and collinear points, then try again
	var clean := _clean(poly)
	if clean.size() < 3:
		return [poly, PackedInt32Array()]
	idx = Geometry2D.triangulate_polygon(clean)
	if not idx.is_empty():
		return [clean, idx]
	# 2. Delaunay over the outline, keeping the triangles that lie inside it
	var del := Geometry2D.triangulate_delaunay(clean)
	for t in range(0, del.size(), 3):
		var c := (clean[del[t]] + clean[del[t + 1]] + clean[del[t + 2]]) / 3.0
		if Geometry2D.is_point_in_polygon(c, clean):
			idx.append_array([del[t], del[t + 1], del[t + 2]])
	return [clean, idx]


## The polygon without repeated points or points on a straight run.
static func _clean(poly: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in poly:
		if out.is_empty() or out[out.size() - 1].distance_squared_to(p) > 1e-8:
			out.append(p)
	if out.size() > 1 and out[0].distance_squared_to(out[out.size() - 1]) <= 1e-8:
		out.remove_at(out.size() - 1)
	var changed := true
	while changed and out.size() > 3:
		changed = false
		for k in out.size():
			var a := out[(k + out.size() - 1) % out.size()]
			var b := out[k]
			var c := out[(k + 1) % out.size()]
			if absf((b - a).cross(c - b)) <= 1e-6 * maxf((c - a).length(), 1e-3):
				out.remove_at(k)
				changed = true
				break
	return out


func _uv(shape: Dictionary, p: Vector2) -> Vector2:
	var d: Vector2 = shape.d
	var q: Vector2 = p - (shape.o as Vector2)
	var tile: float = shape.tile
	# u across the street (from its curb), v along it
	return Vector2(q.dot(Vector2(-d.y, d.x)) - float(shape.u0), q.dot(d)) / tile


## Curb faces along the edges of a sunken piece where the neighbouring ground is higher.
## One edge can run past several neighbours (a street edge passes an alley apron and then a
## sidewalk), so each edge is split where the surface beside it changes and every run gets
## its own face. Judging a whole edge by the surface at its middle left a see-through crack
## where the curb carries on past an apron.
func _walls(job: GroundJob, poly: PackedVector2Array, v: PackedVector3Array, layer: int) -> void:
	var n := poly.size()
	var ccw := _signed_area(poly) > 0.0
	for k in n:
		var p := poly[k]
		var q := poly[(k + 1) % n]
		var e := q - p
		var length := e.length()
		if length < 0.01:
			continue
		# (No skip for edges on a terrain triangle's edge: a curb that runs exactly along a
		# grid line would lose its face. The layer probe below already skips edges where the
		# next triangle carries on the same surface.)
		var out := Vector2(e.y, -e.x) / length if ccw else Vector2(-e.y, e.x) / length
		var vp := v[k]
		var vq := v[(k + 1) % n]
		for run in _neighbour_runs(p, q, out):
			var t0: float = run[0]
			var t1: float = run[1]
			var nl: int = run[2]
			if nl == layer or nl == Layer.ROAD:
				continue
			var a2 := p.lerp(q, t0)
			var b2 := p.lerp(q, t1)
			var top_a := _plane_y(job, a2) + layer_offset(nl, a2 + out * TOP_PROBE)
			var top_b := _plane_y(job, b2) + layer_offset(nl, b2 + out * TOP_PROBE)
			var bot_a := vp.lerp(vq, t0)
			var bot_b := vp.lerp(vq, t1)
			if top_a - bot_a.y < 0.005 and top_b - bot_b.y < 0.005:
				continue
			_curb_face(job, a2, b2, bot_a, bot_b, top_a, top_b, out)


## Splits the edge p..q into runs by the surface just outside it, as [t0, t1, layer] with t
## from 0 at p to 1 at q. Changes are found to about a centimetre.
func _neighbour_runs(p: Vector2, q: Vector2, out: Vector2) -> Array:
	var length := p.distance_to(q)
	var steps := maxi(1, ceili(length / RUN_STEP))
	var at := func(t: float) -> int:
		var m := p.lerp(q, t)
		var l := layer_at(m + out * PROBE)
		for d in SLIVER_PROBES:
			if l != Layer.ROAD:
				break
			l = layer_at(m + out * float(d))
		return l
	var runs: Array = []
	var t0 := 0.0
	var l0: int = at.call(0.5 / steps)
	for s in range(1, steps):
		var tm := (s + 0.5) / steps
		var lm: int = at.call(tm)
		if lm == l0:
			continue
		# the change lies between the two sample points: bisect it
		var lo := (s - 0.5) / steps
		var hi := tm
		while (hi - lo) * length > 0.01:
			var mid := (lo + hi) * 0.5
			if at.call(mid) == l0:
				lo = mid
			else:
				hi = mid
		var cut := (lo + hi) * 0.5
		runs.append([t0, cut, l0])
		t0 = cut
		l0 = lm
	runs.append([t0, 1.0, l0])
	return runs


const RUN_STEP := 0.5 ## spacing of the neighbour probes along a curb edge, in metres (1.5 m
## missed short runs of sidewalk between an apron and a corner)


## One curb face along p..q: bottoms vp, vq on the sunken piece, tops top_p, top_q on the
## higher ground beside it, facing the sunken side.
func _curb_face(job: GroundJob, p: Vector2, q: Vector2, vp: Vector3, vq: Vector3, top_p: float, top_q: float, out: Vector2) -> void:
	var e := q - p
	var length := e.length()
	if length < 0.002:
		return
	var bot_p := vp - Vector3(0, 0.03, 0)
	var bot_q := vq - Vector3(0, 0.03, 0)
	var a := Vector3(p.x, maxf(top_p, bot_p.y), p.y)
	var b := Vector3(q.x, maxf(top_q, bot_q.y), q.y)
	var facing := Vector3(-out.x, 0, -out.y) # toward the sunken side, where it is seen from
	var buf := _buf(job, "MI_Sidewalk")
	var u0 := (p.x + p.y) / StreetDresser.SLAB
	var u1 := u0 + length / StreetDresser.SLAB
	var quad := [[bot_p, Vector2(u0, 0.0)], [bot_q, Vector2(u1, 0.0)],
			[b, Vector2(u1, 0.06)], [a, Vector2(u0, 0.06)]]
	var tan := Vector3(e.x, 0, e.y) / length
	var w := -signf(facing.cross(tan).dot(Vector3.UP))
	var start := buf.v.size()
	var tw := PackedFloat32Array([tan.x, tan.y, tan.z, w])
	for qv in quad:
		buf.v.append(qv[0])
		buf.n.append(facing)
		buf.t.append_array(tw)
		buf.c.append(Color(1, 0.6, 0.6))
		buf.uv.append(qv[1])
		buf.uv2.append(qv[1] * 0.25)
	var order: Array = [0, 1, 2, 0, 2, 3]
	if (bot_q - bot_p).cross(b - bot_p).dot(facing) >= 0.0:
		order = [0, 2, 1, 0, 3, 2]
	for qi in order:
		buf.i.append(start + qi)
	job.walls += 1


# ---------------------------------------------------------------- commit

func _commit(key: String) -> void:
	var meshes := {}
	for ck in _chunks:
		var c: Dictionary = _chunks[ck]
		var mesh := ArrayMesh.new()
		for mat_key in SURFACES:
			if not c.has(mat_key):
				continue
			var buf: GroundBuf = c[mat_key]
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, buf.arrays())
			mesh.surface_set_name(mesh.get_surface_count() - 1, mat_key)
		if mesh.get_surface_count() > 0:
			meshes["%d_%d" % [ck.x, ck.y]] = mesh
	_chunks.clear()
	_save_cache(key, meshes)
	_add_meshes(meshes)


const SURFACES := ["ground", "MI_Sidewalk", "MI_AlleyGround", "MI_Asphalt"]


func _add_meshes(meshes: Dictionary) -> void:
	var mats := {}
	for name in meshes:
		var mesh: ArrayMesh = meshes[name]
		for i in mesh.get_surface_count():
			var mat_key := mesh.surface_get_name(i)
			if not mats.has(mat_key):
				mats[mat_key] = _material(mat_key)
			mesh.surface_set_material(i, mats[mat_key])
		var mi := MeshInstance3D.new()
		mi.name = "Ground_" + name
		mi.mesh = mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		map.add_child(mi)
		if map.build_collision and not Engine.is_editor_hint():
			var body := StaticBody3D.new()
			body.name = "Body"
			var cs := CollisionShape3D.new()
			var shape := ConcavePolygonShape3D.new()
			shape.set_faces(collision_faces(mesh))
			cs.shape = shape
			body.add_child(cs)
			mi.add_child(body)


## How far a curb's foot is pulled out into the street in the collision, so the 14 cm step
## becomes a ramp a walking capsule rides up (0.14 m over 0.35 m is about 22 degrees).
const CURB_RAMP := 0.35


## The ground's collision: the drawn surface itself (so feet, wheels and rays meet the asphalt
## where it is drawn), except that the vertical curb faces lean out into ramps.
static func collision_faces(mesh: ArrayMesh) -> PackedVector3Array:
	var faces := PackedVector3Array()
	for si in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(si)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV] if arr[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
		var count := idx.size() if not idx.is_empty() else verts.size()
		for t in range(0, count, 3):
			var ids := [idx[t], idx[t + 1], idx[t + 2]] if not idx.is_empty() else [t, t + 1, t + 2]
			var tri := [verts[ids[0]], verts[ids[1]], verts[ids[2]]]
			var n: Vector3 = norms[ids[0]]
			if absf(n.y) < 0.2:
				# a curb face: its normal points to the street side; move the bottom edge out
				# _walls() marks the bottom edge with v = 0 (top v = 0.06); that holds on a slope,
				# where comparing heights would pick the wrong corner. Heights only as a fallback.
				var top := maxf(tri[0].y, maxf(tri[1].y, tri[2].y))
				var out := Vector3(n.x, 0, n.z).normalized() * CURB_RAMP
				for k in 3:
					var bottom: bool = uvs[ids[k]].y < 0.03 if not uvs.is_empty() else tri[k].y < top - 0.05
					if bottom:
						tri[k] += out
			faces.append(tri[0])
			faces.append(tri[1])
			faces.append(tri[2])
	return faces


# ---------------------------------------------------------------- cache

const VERSION := 5 ## bump when the meshing changes, to drop old caches
const CACHE_DIR := "user://cache/ground/"


func _cache_key() -> String:
	var parts := [VERSION, FileAccess.get_md5(map.map_path), map.chunk_size, Engine.get_version_info().string]
	# while developing, edits to the scripts that shape the ground also invalidate the cache
	for f in ["res://scripts/world/ground_mesher.gd", "res://scripts/world/street_dresser.gd", "res://scripts/world/map_builder.gd"]:
		if FileAccess.file_exists(f):
			parts.append(FileAccess.get_modified_time(f))
	# The map's file name leads the key, so each map keeps (and replaces) only its own cache.
	return "%s_%s" % [map.map_path.get_file().get_basename(), str(parts).md5_text().substr(0, 16)]


func _load_cache(key: String) -> bool:
	if Engine.is_editor_hint():
		return false
	var index := CACHE_DIR + key + "/index.txt"
	if not FileAccess.file_exists(index):
		return false
	var names := FileAccess.get_file_as_string(index).split("\n", false)
	var meshes := {}
	for name in names:
		var mesh := ResourceLoader.load(CACHE_DIR + key + "/" + name + ".res", "ArrayMesh", ResourceLoader.CACHE_MODE_IGNORE) as ArrayMesh
		if mesh == null:
			return false
		meshes[name] = mesh
	_add_meshes(meshes)
	return true


func _save_cache(key: String, meshes: Dictionary) -> void:
	if Engine.is_editor_hint():
		return
	# Keep only the current cache for this map; other maps' caches stay.
	var prefix := key.substr(0, key.rfind("_") + 1)
	if DirAccess.dir_exists_absolute(CACHE_DIR):
		for old in DirAccess.get_directories_at(CACHE_DIR):
			if old == key or (old.contains("_") and not old.begins_with(prefix)):
				continue
			var od := CACHE_DIR + old + "/"
			for f in DirAccess.get_files_at(od):
				DirAccess.remove_absolute(od + f)
			DirAccess.remove_absolute(od)
	var dir := CACHE_DIR + key + "/"
	if DirAccess.make_dir_recursive_absolute(dir) != OK:
		return
	for name in meshes:
		if ResourceSaver.save(meshes[name], dir + name + ".res", ResourceSaver.FLAG_COMPRESS) != OK:
			return
	# written last, so a half-written cache is never used
	var f := FileAccess.open(dir + "index.txt", FileAccess.WRITE)
	if f:
		f.store_string("\n".join(PackedStringArray(meshes.keys())))


func _material(key: String) -> Material:
	if key == "ground":
		return map._mat("ground")
	var mat: ShaderMaterial = load(FacadeBuilder.MAT_DIR + key + ".tres")
	if key == "MI_Asphalt":
		mat = mat.duplicate()
		mat.set_shader_parameter("color_tint", ASPHALT_TINT)
		mat.set_shader_parameter("weather_pool_mode", 1)
	elif key == "MI_AlleyGround":
		mat = mat.duplicate()
		mat.set_shader_parameter("weather_pool_mode", 2)
	return mat
