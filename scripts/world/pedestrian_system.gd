class_name PedestrianSystem
extends Node3D
## People walking the sidewalks around the camera.
##
## Walking lanes run down the middle of the sidewalk on both sides of every street (alleys
## excluded). Where lanes meet at corners they are linked, so people turn onto cross streets,
## and a lane carries on across the road at a junction, so people cross streets too.
##
## Only the area around the camera is populated: people are kept between `spawn_min` and
## `radius` meters away when they appear, and go back to a pool once they are past
## `radius + margin`. The number on the street follows the time of day when GameClock is
## running. Far people animate at a reduced rate.

@export var max_count := 60
@export var radius := 110.0
@export var margin := 15.0
## New people appear at least this far from the camera (after the first fill).
@export var spawn_min := 45.0
## Past this distance animations are only updated every few frames.
@export var anim_lod_distance := 40.0
## Scale the crowd by hour with GameClock (fewer people at night).
@export var follow_clock := true
@export var collide_with_player := true

const LANE_STEP := 3.0 ## meters between lane points
const LANE_FROM_CURB := 1.5 ## lane center, measured from the curb into the sidewalk
const KEEP_RIGHT := 0.55 ## people walk this far right of the lane center
const LINK_DIST := 4.5 ## lane points closer than this on different lanes are linked
const SIDEWALK_TOP := 0.0 ## sidewalks sit on the terrain (GroundMesher)
const ROAD_TOP := GroundMesher.ROAD_Y
const GRID := 24.0
const LOD_FRAMES := 4
## Share of max_count out on the street for each hour, midnight first.
const HOURLY := [0.18, 0.12, 0.08, 0.06, 0.06, 0.1, 0.25, 0.5, 0.75, 0.7, 0.7, 0.8,
		0.9, 0.85, 0.8, 0.85, 0.95, 1.0, 0.95, 0.8, 0.6, 0.45, 0.35, 0.25]

var map: MapBuilder
## Each lane: {"p": PackedVector3Array (x, surface y, z), "o": PackedVector2Array outward
## normals (away from the road, toward the buildings), "r": PackedByteArray, 1 where the
## point is out on a crossing street, "w": PackedVector2Array room from the lane point
## toward the buildings (x) and toward the curb (y), in meters}
var lanes: Array[Dictionary] = []
var _links := {} ## lane * 65536 + index -> Array of Vector2i(lane, index)
var _grid := {} ## Vector2i -> Array of Vector2i(lane, index)
var _active: Array[Pedestrian] = []
var _pool: Array[Pedestrian] = []
var _rng := RandomNumberGenerator.new()
var _first_fill := true
var _created := 0
var _frame := 0
var _fill_stuck := 0 ## frames in a row the first fill made no progress
var stats := {"lanes": 0, "points": 0, "links": 0, "active": 0, "spawned": 0}


func setup(p_map: MapBuilder) -> void:
	map = p_map
	_rng.randomize()
	_build_lanes()
	# People are created on first use, a couple per frame, so map load stays quick.


# ------------------------------------------------------------------ lanes

func _build_lanes() -> void:
	# Reuse the map's road index rather than building a second one.
	var sd: StreetDresser = map.street_dresser if map.street_dresser else StreetDresser.new(map)
	_index_buildings()
	for ri in map.data.roads.size():
		var r: Dictionary = map.data.roads[ri]
		if r.c == "alley" or r.c == "pedestrian" or r.c == "service":
			continue
		var line := MapBuilder._pts(r.pts)
		if line.size() < 2:
			continue
		for side: float in [-1.0, 1.0]:
			var pts := PackedVector3Array()
			var outs := PackedVector2Array()
			var road := PackedByteArray()
			var room_at := PackedVector2Array()
			for k in line.size() - 1:
				var a := line[k]
				var b := line[k + 1]
				var seg := b - a
				var length := seg.length()
				if length < 0.01:
					continue
				var dir := seg / length
				var nrm := Vector2(-dir.y, dir.x) * side
				var steps := maxi(1, roundi(length / LANE_STEP))
				var last := 1 if k == line.size() - 2 else 0
				for s in steps + last:
					var curb := a.lerp(b, float(s) / steps) + nrm * float(r.w) * 0.5
					# keep clear of building walls that come up to the curb
					var room := _wall_distance(curb, nrm, LANE_FROM_CURB * 2.0 + 0.5)
					if room < 0.9:
						# no sidewalk to speak of here: end the lane, start another past it
						if pts.size() >= 2:
							lanes.append({"p": pts, "o": outs, "r": road, "w": room_at})
						pts = PackedVector3Array()
						outs = PackedVector2Array()
						road = PackedByteArray()
						room_at = PackedVector2Array()
						continue
					var from_curb := minf(LANE_FROM_CURB, room * 0.5)
					var c := curb + nrm * from_curb
					var on_road: bool = sd._on_other_road(c, ri, 0.3, false)
					var y := map.ground_height(c.x, c.y) + (ROAD_TOP if on_road else SIDEWALK_TOP)
					pts.append(Vector3(c.x, y, c.y))
					outs.append(nrm)
					road.append(1 if on_road else 0)
					room_at.append(Vector2(room - from_curb, from_curb))
			if pts.size() >= 2:
				lanes.append({"p": pts, "o": outs, "r": road, "w": room_at})
	# spatial grid and corner links
	for li in lanes.size():
		var pts: PackedVector3Array = lanes[li].p
		for k in pts.size():
			if lanes[li].r[k]:
				continue # people don't appear or turn corners out in the road
			var key := _cell(Vector2(pts[k].x, pts[k].z))
			if not _grid.has(key):
				_grid[key] = []
			_grid[key].append(Vector2i(li, k))
	var n_links := 0
	for li in lanes.size():
		var pts: PackedVector3Array = lanes[li].p
		for k in pts.size():
			if lanes[li].r[k]:
				continue
			var p := Vector2(pts[k].x, pts[k].z)
			var c := _cell(p)
			var found := []
			for dz in range(-1, 2):
				for dx in range(-1, 2):
					for e: Vector2i in _grid.get(c + Vector2i(dx, dz), []):
						if e.x == li:
							continue
						var q: Vector3 = lanes[e.x].p[e.y]
						if p.distance_to(Vector2(q.x, q.z)) < LINK_DIST:
							found.append(e)
			if not found.is_empty():
				_links[li * 65536 + k] = found
				n_links += found.size()
	var n_pts := 0
	for l in lanes:
		n_pts += l.p.size()
	stats.lanes = lanes.size()
	stats.points = n_pts
	stats.links = n_links
	# The building index is only needed while laying out lanes (thousands of polygons).
	_bgrid.clear()
	_bpolys.clear()


func _exit_tree() -> void:
	CrowdCharacter.clear_spares()


## Room at a lane point: x toward the buildings, y toward the curb.
func room_at(lane: int, index: int) -> Vector2:
	var w: PackedVector2Array = lanes[lane].get("w", PackedVector2Array())
	return w[index] if index < w.size() else Vector2(LANE_FROM_CURB, LANE_FROM_CURB)


## Buildings indexed by grid cell, for the wall clearance check.
var _bgrid := {}
var _bpolys: Array[PackedVector2Array] = []


func _index_buildings() -> void:
	for b in map.data.buildings:
		var poly := MapBuilder._pts(b.pts)
		var i := _bpolys.size()
		_bpolys.append(poly)
		var lo := poly[0]
		var hi := poly[0]
		for q in poly:
			lo = Vector2(minf(lo.x, q.x), minf(lo.y, q.y))
			hi = Vector2(maxf(hi.x, q.x), maxf(hi.y, q.y))
		for gz in range(floori(lo.y / GRID), floori(hi.y / GRID) + 1):
			for gx in range(floori(lo.x / GRID), floori(hi.x / GRID) + 1):
				var key := Vector2i(gx, gz)
				if not _bgrid.has(key):
					_bgrid[key] = []
				_bgrid[key].append(i)


## Distance from `from` along `dir` to the first building wall, up to `max_d`.
func _wall_distance(from: Vector2, dir: Vector2, max_d: float) -> float:
	var to := from + dir * max_d
	var best := max_d
	var seen := {}
	for key in [_cell(from), _cell(to)]:
		for i: int in _bgrid.get(key, []):
			if seen.has(i):
				continue
			seen[i] = true
			var poly := _bpolys[i]
			if Geometry2D.is_point_in_polygon(from, poly):
				return 0.0
			for e in poly.size():
				var hit = Geometry2D.segment_intersects_segment(from, to, poly[e], poly[(e + 1) % poly.size()])
				if hit != null:
					best = minf(best, from.distance_to(hit))
	return best


func _cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / GRID), floori(p.y / GRID))


func links_at(lane: int, index: int) -> Array:
	return _links.get(lane * 65536 + index, [])


# ------------------------------------------------------------------ crowd

func target_count() -> int:
	var share := 1.0
	if follow_clock:
		var clock := get_node_or_null("/root/GameClock")
		if clock != null:
			share = HOURLY[clampi(clock.hour, 0, 23)]
	return roundi(max_count * share)


## True until the crowd has filled up for the first time after loading.
func is_filling() -> bool:
	return _first_fill


func _process(delta: float) -> void:
	if map == null:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	_frame += 1
	var cam_pos := cam.global_position
	var c2 := Vector2(cam_pos.x, cam_pos.z)
	var player := get_tree().get_first_node_in_group("player") as Node3D
	# despawn far ones
	for i in range(_active.size() - 1, -1, -1):
		var p := _active[i]
		if p.flat_pos().distance_to(c2) > radius + margin:
			_release(i)
	# fill up to the target, a few per frame
	var want := target_count()
	var tries := 0
	var before := _active.size()
	while _active.size() < want and tries < 6:
		if _pool.is_empty():
			if _created >= max_count or tries >= 2:
				break
			_pool.append(_create())
		tries += 1
		_try_spawn(c2, 0.0 if _first_fill else spawn_min)
	if _active.size() >= want or _created >= max_count and _pool.is_empty():
		_first_fill = false
	elif _first_fill:
		# Few lane points in range (a spawn at the edge of the map): don't hold up the
		# loading screen's warm-up waiting for a crowd that can't fit.
		_fill_stuck = 0 if _active.size() > before else _fill_stuck + 1
		if _fill_stuck > 120:
			_first_fill = false
	# when the crowd shrinks (night falls), send home people who are out of the way
	if _active.size() > want and _frame % 30 == 0:
		for i in _active.size():
			if _active[i].flat_pos().distance_to(c2) > spawn_min:
				_release(i)
				break
	# Avoidance checks don't need every frame: each person looks around every 6th frame,
	# spread so a sixth of the crowd checks on any one frame.
	for i in _active.size():
		var p := _active[i]
		var d := p.flat_pos().distance_to(c2)
		var lod := d > anim_lod_distance
		if (i + _frame) % 6 == 0:
			p.sense(_active, player)
		p.step(delta, lod, _frame % LOD_FRAMES == p.lod_phase)
	stats.active = _active.size()


func _create() -> Pedestrian:
	var p := Pedestrian.new()
	p.name = "Pedestrian%d" % _created
	_created += 1
	p.system = self
	p.collide = collide_with_player
	add_child(p)
	p.park()
	return p


func _try_spawn(c2: Vector2, min_d: float) -> void:
	var r := sqrt(_rng.randf_range(min_d * min_d, radius * radius))
	var ang := _rng.randf() * TAU
	var spot := c2 + Vector2(cos(ang), sin(ang)) * r
	var best := Vector2i(-1, -1)
	var best_d := INF
	var c := _cell(spot)
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			for e: Vector2i in _grid.get(c + Vector2i(dx, dz), []):
				var q: Vector3 = lanes[e.x].p[e.y]
				var d := spot.distance_to(Vector2(q.x, q.z))
				if d < best_d:
					best_d = d
					best = e
	if best.x < 0:
		return
	var q: Vector3 = lanes[best.x].p[best.y]
	var dist := c2.distance_to(Vector2(q.x, q.z))
	if dist < min_d or dist > radius:
		return
	var p: Pedestrian = _pool.pop_back()
	p.spawn(best.x, best.y, _rng)
	_active.append(p)
	stats.spawned += 1


func _release(i: int) -> void:
	var p := _active[i]
	_active.remove_at(i)
	p.park()
	_pool.append(p)


func active_count() -> int:
	return _active.size()
