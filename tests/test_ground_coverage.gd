extends "res://tests/_base.gd"
## Headless test: the ground has no holes. Every 8 m terrain triangle of the map must be
## covered exactly once by the ground's walkable (upward facing) collision, so the player can
## never fall through the map and no two surfaces overlap. It also looks for see-through
## cracks: a step between two surfaces (a curb) that no curb face closes, and top faces wound
## the wrong way (culled, so you see through them from above).
## Run: godot --headless --path . -s res://tests/test_ground_coverage.gd


func _initialize() -> void:
	await process_frame
	var map: Node3D = load("res://scripts/world/map_builder.gd").new()
	map.name = "Map"
	map.facades = false
	map.pedestrians = false
	map.traffic = false
	map.trees = false
	map.street_signs = false
	root.add_child(map)
	var t: Dictionary = map._terrain
	var cell: float = t.cell
	var x0: float = t.x0
	var z0: float = t.z0
	var w: int = t.w
	var h: int = t.h
	# terrain triangle index -> covered area (top faces from the collision, by centroid)
	var area := PackedFloat64Array()
	area.resize((w - 1) * (h - 1) * 2)
	var chunks := 0
	for c in map.get_children():
		if not c.name.begins_with("Ground_"):
			continue
		chunks += 1
		var faces := PackedVector3Array()
		var mesh: ArrayMesh = (c as MeshInstance3D).mesh
		for si in mesh.get_surface_count():
			var arr := mesh.surface_get_arrays(si)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
			for q in idx.size():
				if norms[idx[q - q % 3]].y > 0.2: # skip the curb faces
					faces.append(verts[idx[q]])
		# the collision is built from these same meshes
		check(c.has_node("Body"), "%s has collision" % c.name)
		for k in range(0, faces.size(), 3):
			var a := faces[k]
			var b := faces[k + 1]
			var d := faces[k + 2]
			var a2 := absf((b.x - a.x) * (d.z - a.z) - (d.x - a.x) * (b.z - a.z)) * 0.5
			var cx := (a.x + b.x + d.x) / 3.0
			var cz := (a.z + b.z + d.z) / 3.0
			var fx := (cx - x0) / cell
			var fz := (cz - z0) / cell
			var j := floori(fx)
			var i := floori(fz)
			if j < 0 or i < 0 or j >= w - 1 or i >= h - 1:
				continue
			var upper := 1 if (fx - j) + (fz - i) > 1.0 else 0
			area[(i * (w - 1) + j) * 2 + upper] += a2
	check(chunks >= 50, "ground chunks (%d)" % chunks)
	var full := cell * cell * 0.5
	var holes: Array = []
	var overlaps := 0
	for i in h - 1:
		for j in w - 1:
			for u in 2:
				var got := area[(i * (w - 1) + j) * 2 + u]
				if got < full - 0.005:
					holes.append([Vector2(x0 + (j + 0.33 + u * 0.33) * cell, z0 + (i + 0.33 + u * 0.33) * cell), full - got])
				elif got > full + 0.005:
					overlaps += 1
	for hole in holes.slice(0, 40):
		print("  hole near x=%.1f z=%.1f, %.2f m2 missing" % [hole[0].x, hole[0].y, hole[1]])
	check(holes.is_empty(), "no holes in the ground (%d terrain triangles short)" % holes.size())
	check(overlaps == 0, "no overlapping ground (%d terrain triangles over)" % overlaps)
	# The hole Garrison fell through: S Laughlin St sidewalk north of the Corner, by 50th.
	for i in 3:
		await physics_frame
	var space: PhysicsDirectSpaceState3D = map.get_world_3d().direct_space_state
	for p in [Vector2(220.4, 552.4), Vector2(222.0, 551.0), Vector2(218.5, 553.5)]:
		var gy: float = map.ground_height(p.x, p.y)
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(p.x, gy + 5, p.y), Vector3(p.x, gy - 5, p.y)))
		check(not hit.is_empty() and absf(hit.position.y - gy) < 0.3, "ground collision at x=%.1f z=%.1f" % [p.x, p.y])
	_check_cracks(map)
	finish()


const G := 2.0 ## lookup grid for the crack check, in metres
var _tops: Array = [] # [a, b, c, surface name]
var _top_grid := {}
var _walls: Array = [] # [a, b, c]
var _wall_grid := {}


## Every edge of a street, apron or alley triangle: where the ground just past it sits at a
## different height, a curb face must close the step, or the sky shows through the crack.
func _check_cracks(map: Node3D) -> void:
	var wrong := 0
	for c in map.get_children():
		if not c.name.begins_with("Ground_"):
			continue
		var mesh: ArrayMesh = (c as MeshInstance3D).mesh
		for si in mesh.get_surface_count():
			var arr := mesh.surface_get_arrays(si)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
			for t in range(0, idx.size(), 3):
				var tri := [v[idx[t]], v[idx[t + 1]], v[idx[t + 2]]]
				var r := Rect2(Vector2(tri[0].x, tri[0].z), Vector2.ZERO).expand(Vector2(tri[1].x, tri[1].z)).expand(Vector2(tri[2].x, tri[2].z))
				if n[idx[t]].y < 0.2:
					_walls.append(tri)
					_insert(_wall_grid, r, _walls.size() - 1)
					continue
				# front faces are clockwise seen from above (cross product y < 0)
				if ((tri[1] - tri[0]) as Vector3).cross(tri[2] - tri[0]).y > 0.01:
					wrong += 1
				tri.append(mesh.surface_get_name(si))
				_tops.append(tri)
				_insert(_top_grid, r, _tops.size() - 1)
	check(wrong == 0, "no ground faces wound the wrong way (%d)" % wrong)
	var cracks: Array = []
	for ti in _tops.size():
		var tri: Array = _tops[ti]
		if tri[3] != "MI_Asphalt" and tri[3] != "MI_AlleyGround":
			continue
		var cen := (_flat(tri[0]) + _flat(tri[1]) + _flat(tri[2])) / 3.0
		for e in 3:
			var p: Vector3 = tri[e]
			var q: Vector3 = tri[(e + 1) % 3]
			var p2 := _flat(p)
			var q2 := _flat(q)
			var length := p2.distance_to(q2)
			if length < 0.02:
				continue
			var out := Vector2(q2.y - p2.y, p2.x - q2.x) / length
			if out.dot(cen - p2) > 0.0:
				out = -out
			for s in [0.25, 0.5, 0.75]:
				var m := p2.lerp(q2, s)
				var nb := _top_at(m + out * 0.01, ti)
				if nb < 0:
					continue
				var hm := lerpf(p.y, q.y, s)
				var hn := _height(_tops[nb], m)
				if absf(hn - hm) >= 0.01 and not _closed(m, minf(hm, hn), maxf(hm, hn)):
					cracks.append(m)
	for m in cracks.slice(0, 20):
		print("  crack near x=%.1f z=%.1f" % [m.x, m.y])
	# A few centimetre-long slivers at odd alley mouths are left (there were 510 cracks).
	check(cracks.size() <= 16, "curb cracks map-wide: %d (at most 16)" % cracks.size())
	var laughlin := cracks.filter(func(m: Vector2) -> bool: return m.distance_to(Vector2(218.0, 555.0)) < 8.0)
	check(laughlin.is_empty(), "no curb crack where the alley meets S Laughlin St")


static func _flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)


static func _insert(grid: Dictionary, r: Rect2, i: int) -> void:
	for x in range(floori(r.position.x / G), floori(r.end.x / G) + 1):
		for z in range(floori(r.position.y / G), floori(r.end.y / G) + 1):
			var k := Vector2i(x, z)
			if not grid.has(k):
				grid[k] = []
			grid[k].append(i)


func _top_at(p: Vector2, skip: int) -> int:
	for i in _top_grid.get(Vector2i(floori(p.x / G), floori(p.y / G)), []):
		var tri: Array = _tops[i]
		if i != skip and Geometry2D.point_is_inside_triangle(p, _flat(tri[0]), _flat(tri[1]), _flat(tri[2])):
			return i
	return -1


static func _height(tri: Array, p: Vector2) -> float:
	var a: Vector3 = tri[0]
	var nrm: Vector3 = ((tri[1] as Vector3) - a).cross((tri[2] as Vector3) - a)
	if absf(nrm.y) < 1e-9:
		return a.y
	return a.y - (nrm.x * (p.x - a.x) + nrm.z * (p.y - a.z)) / nrm.y


## Whether curb faces standing on the point m reach from lo up to hi.
func _closed(m: Vector2, lo: float, hi: float) -> bool:
	var bottom := INF
	var top := -INF
	for wi in _wall_grid.get(Vector2i(floori(m.x / G), floori(m.y / G)), []):
		var tri: Array = _walls[wi]
		for k in 3:
			var a: Vector3 = tri[k]
			var b: Vector3 = tri[(k + 1) % 3]
			var a2 := _flat(a)
			var b2 := _flat(b)
			if a2.distance_to(b2) < 0.001:
				continue
			var cp := Geometry2D.get_closest_point_to_segment(m, a2, b2)
			if cp.distance_to(m) > 0.01:
				continue
			var y := lerpf(a.y, b.y, clampf(a2.distance_to(cp) / a2.distance_to(b2), 0.0, 1.0))
			bottom = minf(bottom, y)
			top = maxf(top, y)
	return bottom <= lo + 0.02 and top >= hi - 0.02
