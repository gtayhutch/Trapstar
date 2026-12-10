class_name TrafficSystem
extends Node3D
## City vehicles: police SUVs on patrol, a garbage truck working the alleys by day, buses on
## the main streets, and an ambulance and a fire truck now and then out on a call.
##
## Vehicles drive along road center lines (Vehicle keeps right of it). Roads are linked where
## they cross or where one ends on another, so at each crossing a vehicle may turn onto the
## other road (only onto road classes its kind uses). At a dead end it turns around.
##
## Only a few vehicles exist, kept around the camera: one that ends up farther than
## `recycle_distance` is moved to a road `spawn_min`..`spawn_max` meters from the camera.

@export var police_count := 3
@export var garbage_count := 1
@export var bus_count := 2
@export var ambulance_count := 1
@export var fire_count := 1
## Garbage pickup hours (GameClock), start inclusive, end exclusive.
@export var garbage_hours := Vector2i(6, 15)
@export var spawn_min := 70.0
@export var spawn_max := 220.0
@export var recycle_distance := 380.0
## Chance to turn at each crossing a vehicle passes.
@export var turn_chance := 0.4
## Police: chance per crossing passed to pull over with the lights on for a while.
@export var pull_over_chance := 0.06
## For tests and screenshots: ignore garbage_hours.
@export var garbage_always := false

const GRID := 32.0
const LINK_DIST := 1.5 ## a road end this close to another road links the two
const MIN_RUN := 12.0 ## don't turn onto a stretch shorter than this

var map: MapBuilder
var vehicles: Array[Vehicle] = []
var _lines: Array[PackedVector2Array] = []
var _cum: Array[PackedFloat32Array] = [] ## distance along the road at each point
var _class: PackedStringArray = []
var _half := PackedFloat32Array()
## Per road: Array of [dist, other_road, other_dist], sorted by dist.
var _links: Array = []
var _rng := RandomNumberGenerator.new()
var _timer := 0.0
var stats := {"roads": 0, "links": 0}


func setup(p_map: MapBuilder) -> void:
	map = p_map
	_rng.randomize()
	_build_network()
	for i in police_count:
		_add("police")
	for i in garbage_count:
		_add("garbage")
	for i in bus_count:
		_add("bus")
	for i in ambulance_count:
		_add("ambulance")
	for i in fire_count:
		_add("fire")


func _add(kind: String) -> void:
	var v := Vehicle.new()
	v.kind = kind
	v.name = "%s_%d" % [kind.capitalize(), vehicles.size()]
	v.system = self
	add_child(v)
	vehicles.append(v)
	v.visible = false
	# Out of physics until spawned (a disabled body is removed from physics), so
	# unspawned and off-duty vehicles don't leave an invisible wall at the origin.
	v.process_mode = Node.PROCESS_MODE_DISABLED


# ------------------------------------------------------------------ network

func _build_network() -> void:
	var grid := {}
	for ri in map.data.roads.size():
		var r: Dictionary = map.data.roads[ri]
		var line := MapBuilder._pts(r.pts)
		var cum := PackedFloat32Array([0.0])
		for k in range(1, line.size()):
			cum.append(cum[k - 1] + line[k - 1].distance_to(line[k]))
		_lines.append(line)
		_cum.append(cum)
		_class.append(r.c)
		_half.append(float(r.w) * 0.5)
		_links.append([])
		if r.c == "pedestrian" or r.c == "service" or line.size() < 2:
			continue
		for k in line.size() - 1:
			var lo := line[k].min(line[k + 1]) - Vector2.ONE * LINK_DIST
			var hi := line[k].max(line[k + 1]) + Vector2.ONE * LINK_DIST
			for gz in range(floori(lo.y / GRID), floori(hi.y / GRID) + 1):
				for gx in range(floori(lo.x / GRID), floori(hi.x / GRID) + 1):
					var key := Vector2i(gx, gz)
					if not grid.has(key):
						grid[key] = []
					grid[key].append(Vector2i(ri, k))
	var seen := {}
	for key: Vector2i in grid:
		var segs: Array = grid[key]
		for i in segs.size():
			for j in range(i + 1, segs.size()):
				var s: Vector2i = segs[i]
				var t: Vector2i = segs[j]
				if s.x == t.x:
					continue
				var hit := _meet(s, t)
				if hit.is_empty():
					continue
				# keyed the same whichever road came first, so a crossing is linked once
				var pair := Vector2i(mini(s.x, t.x), maxi(s.x, t.x))
				var on_lo: float = hit[0] if s.x < t.x else hit[1]
				var on_hi: float = hit[1] if s.x < t.x else hit[0]
				var where := Vector2i(roundi(on_lo / 4.0), roundi(on_hi / 4.0))
				var id := "%d_%d_%d_%d" % [pair.x, pair.y, where.x, where.y]
				if seen.has(id):
					continue
				seen[id] = true
				_links[s.x].append([hit[0], t.x, hit[1]])
				_links[t.x].append([hit[1], s.x, hit[0]])
				stats.links += 1
	for l: Array in _links:
		l.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	stats.roads = _lines.size()


## Where segment s (road, index) meets segment t: [dist along s's road, dist along t's road],
## or [] if they don't. Crossings count, and so does a road end within LINK_DIST of the other.
func _meet(s: Vector2i, t: Vector2i) -> Array:
	var a := _lines[s.x][s.y]
	var b := _lines[s.x][s.y + 1]
	var c := _lines[t.x][t.y]
	var d := _lines[t.x][t.y + 1]
	var hit = Geometry2D.segment_intersects_segment(a, b, c, d)
	if hit != null:
		return [_cum[s.x][s.y] + a.distance_to(hit), _cum[t.x][t.y] + c.distance_to(hit)]
	# a road end touching the other segment
	var ends := []
	if s.y == 0:
		ends.append([a, true])
	if s.y == _lines[s.x].size() - 2:
		ends.append([b, true])
	if t.y == 0:
		ends.append([c, false])
	if t.y == _lines[t.x].size() - 2:
		ends.append([d, false])
	for e: Array in ends:
		var p: Vector2 = e[0]
		var q: Vector2
		if e[1]:
			q = Geometry2D.get_closest_point_to_segment(p, c, d)
			if q.distance_to(p) <= LINK_DIST:
				return [_cum[s.x][s.y] + a.distance_to(p), _cum[t.x][t.y] + c.distance_to(q)]
		else:
			q = Geometry2D.get_closest_point_to_segment(p, a, b)
			if q.distance_to(p) <= LINK_DIST:
				return [_cum[s.x][s.y] + a.distance_to(q), _cum[t.x][t.y] + c.distance_to(p)]
	return []


func road_class(r: int) -> String:
	return _class[r]


func road_half(r: int) -> float:
	return _half[r]


func road_length(r: int) -> float:
	return _cum[r][_cum[r].size() - 1]


## Streets are sunk to GroundMesher.ROAD_Y; alleys sit on the terrain.
func surface_offset(r: int) -> float:
	return 0.0 if _class[r] == "alley" else GroundMesher.ROAD_Y


## [position, unit direction] at `d` meters along road `r`.
func point_on(r: int, d: float) -> Array:
	var line := _lines[r]
	var cum := _cum[r]
	d = clampf(d, 0.0, cum[cum.size() - 1])
	var k := cum.bsearch(d, true) - 1
	k = clampi(k, 0, line.size() - 2)
	var seg := line[k + 1] - line[k]
	var length := maxf(seg.length(), 0.001)
	return [line[k] + seg * ((d - cum[k]) / length), seg / length]


# ------------------------------------------------------------------ driving

## Moves `v` along the network by `step` meters, taking turns at crossings and
## turning around at dead ends.
func advance(v: Vehicle, step: float) -> void:
	var old := v.dist
	var new := old + step * v.dirn
	var allowed: Array = v.cfg.roads
	var length := road_length(v.road)
	# crossings passed on the way, in the order they come (links are sorted by distance)
	var links: Array = _links[v.road]
	for li in links.size():
		var l: Array = links[li] if v.dirn > 0.0 else links[links.size() - 1 - li]
		var at: float = l[0]
		var passed := (at > old and at <= new) if v.dirn > 0.0 else (at < old and at >= new)
		if not passed:
			continue
		var other: int = l[1]
		if not _class[other] in allowed:
			continue
		var near_end := (length - at < 6.0) if v.dirn > 0.0 else (at < 6.0)
		var chance := turn_chance
		if v.kind == "garbage":
			# the truck works alleys: always turn into one, only leave one at its end
			chance = 1.0 if _class[other] == "alley" else (0.0 if _class[v.road] == "alley" else turn_chance)
		if not near_end and _rng.randf() >= chance:
			if v.kind == "police" and _rng.randf() < pull_over_chance and _class[v.road] != "alley":
				v.pull_over(_rng.randf_range(15.0, 35.0))
			continue
		var dirs := _ways_out(other, l[2])
		if dirs.is_empty():
			continue
		v.road = other
		v.dirn = dirs[_rng.randi() % dirs.size()]
		v.dist = float(l[2]) + (absf(new - at)) * v.dirn
		return
	if new < 0.0 or new > length:
		# dead end or a road end with no allowed link: turn around
		v.dirn = -v.dirn
		v.dist = clampf(new, 0.0, length)
		return
	v.dist = new


## How many links road `r` has to roads of the `allowed` classes.
func _exits(r: int, allowed: Array) -> int:
	var n := 0
	for l: Array in _links[r]:
		if _class[l[1]] in allowed:
			n += 1
	return n


## Directions (+1/-1) from `d` along road `r` with at least MIN_RUN meters of road.
func _ways_out(r: int, d: float) -> Array:
	var out := []
	if road_length(r) - d >= MIN_RUN:
		out.append(1.0)
	if d >= MIN_RUN:
		out.append(-1.0)
	return out


## Meters of free road ahead of `v` (player, people, other vehicles), capped at 30.
## Vehicle uses it as a speed limit, so it creeps up and stops ~4 m short.
func clear_ahead(v: Vehicle) -> float:
	var fwd := v.global_basis.z
	var p := v.global_position
	var half_len: float = (v.cfg.size as Vector3).z * 0.5
	var best := 30.0
	var others: Array[Vector3] = []
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player:
		others.append(player.global_position)
	if map.pedestrian_system:
		for ped: Node3D in map.pedestrian_system._active:
			if ped.global_position.distance_squared_to(p) < 900.0:
				others.append(ped.global_position)
	for o in vehicles:
		if o != v and o.visible and o.global_position.distance_squared_to(p) < 1600.0:
			# rear, middle and front: a car crossing ahead blocks along its whole length
			var hl: float = (o.cfg.size as Vector3).z * 0.5
			others.append(o.global_position - o.global_basis.z * hl)
			others.append(o.global_position)
			others.append(o.global_position + o.global_basis.z * hl)
	for q in others:
		var rel := q - p
		var ahead := rel.dot(fwd) - half_len
		if ahead < -0.5 or ahead > 30.0:
			continue
		var side := absf(rel.dot(v.global_basis.x))
		if side < (v.cfg.size as Vector3).x * 0.5 + 0.9:
			best = minf(best, maxf(ahead - 4.0, 0.0))
	return best


# ------------------------------------------------------------------ population

func _process(delta: float) -> void:
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = 0.5
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var cp := cam.global_position
	for v in vehicles:
		var on_duty := v.kind != "garbage" or garbage_always or _garbage_hours()
		if not on_duty:
			if v.visible:
				_park(v)
			continue
		if not v.visible or v.global_position.distance_to(cp) > recycle_distance:
			_spawn_near(v, cp)


func _garbage_hours() -> bool:
	var h: int = GameClock.hour
	return h >= garbage_hours.x and h < garbage_hours.y


func _park(v: Vehicle) -> void:
	v.visible = false
	v.road = -1
	v.process_mode = Node.PROCESS_MODE_DISABLED


## Puts `v` on a random allowed road between spawn_min and spawn_max from `cp`.
func spawn_near(v: Vehicle, cp: Vector3) -> bool:
	return _spawn_near(v, cp)


func _spawn_near(v: Vehicle, cp: Vector3) -> bool:
	var allowed: Array = Vehicle.KINDS[v.kind].roads
	var prefer_alley := v.kind == "garbage"
	for attempt in 400:
		var r := _rng.randi() % _lines.size()
		if not _class[r] in allowed or road_length(r) < 2.0 * MIN_RUN:
			continue
		if prefer_alley and _class[r] != "alley" and attempt < 300:
			continue
		if _exits(r, allowed) < 2:
			continue # a stub that would leave the vehicle shuttling back and forth
		var d := _rng.randf_range(MIN_RUN, road_length(r) - MIN_RUN)
		var p: Vector2 = point_on(r, d)[0]
		var dd := Vector2(cp.x, cp.z).distance_to(p)
		if dd < spawn_min or dd > spawn_max:
			continue
		var taken := false
		for o in vehicles:
			if o != v and o.visible and Vector2(o.global_position.x, o.global_position.z).distance_to(p) < 15.0:
				taken = true
		if taken:
			continue  # another vehicle is already there
		v.process_mode = Node.PROCESS_MODE_INHERIT
		v.place(r, d, 1.0 if _rng.randf() < 0.5 else -1.0)
		v.visible = true
		return true
	return false
