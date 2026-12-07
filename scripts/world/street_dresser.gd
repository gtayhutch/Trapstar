class_name StreetDresser
extends RefCounted
## Dresses the map's streets with the Quaternius Downtown City MegaKit.
##
## - Asphalt, alley and sidewalk ribbons get the kit's asphalt and concrete materials with
##   proper UVs (MapBuilder still lays out the ribbons).
## - Raised sidewalk slabs with a curb (Sidewalk_Straight_3m) line both sides of every street,
##   stopping where another street crosses.
## - Road markings: double yellow center lines and broken lane lines on arterials, crosswalks
##   where streets meet, plus manholes and storm drains.
## - Rounded curb corners and stop signs at junctions.
## Kit pieces are batched per 200 m chunk as MultiMeshes and fade out with distance; the flat
## ribbons underneath stay as the far view.

const SLAB := 3.0 ## sidewalk piece length and width
const ASPHALT_TILE := 6.0 ## meters per texture repeat on roads
const ARTERIAL := ["secondary", "tertiary"]
const GRID := 32.0

var map: MapBuilder
var chunk_size := 200.0
var _segs := [] ## [a, b, half_width, class, road_index, a_is_road_start, b_is_road_end]
var _grid := {}
var _batches := {} ## "chunk|piece|part" -> Array[Transform3D]
var _batch_mesh := {}
var _batch_range := {}
var counts := {}
## World positions just under each street lamp's bulb, for StreetLightPool.
var lamp_heads := PackedVector3Array()
## Emissive material for lamp bulbs; StreetLightPool owns it and dims it by day.
var bulb_material: Material


func _init(p_map: MapBuilder) -> void:
	map = p_map
	for i in map.data.roads.size():
		var r: Dictionary = map.data.roads[i]
		if r.c == "pedestrian":
			continue
		var line := MapBuilder._pts(r.pts)
		for k in line.size() - 1:
			_add_seg([line[k], line[k + 1], float(r.w) * 0.5, r.c, i, k == 0, k == line.size() - 2])


func _add_seg(seg: Array) -> void:
	var idx := _segs.size()
	_segs.append(seg)
	var a: Vector2 = seg[0]
	var b: Vector2 = seg[1]
	var pad := float(seg[2]) + 4.0
	var lo := Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2.ONE * pad
	var hi := Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2.ONE * pad
	for gz in range(floori(lo.y / GRID), floori(hi.y / GRID) + 1):
		for gx in range(floori(lo.x / GRID), floori(hi.x / GRID) + 1):
			var key := Vector2i(gx, gz)
			if not _grid.has(key):
				_grid[key] = []
			_grid[key].append(idx)


## True if `p` is on the carriageway of a street other than `road` (plus `pad` meters).
## Alleys count only when `alleys` is set. Past the dead end of a street (like the far side
## of a T junction) doesn't count.
## `skip_same_name` treats roads sharing a street name (split carriageways) as one road.
func _on_other_road(p: Vector2, road: int, pad: float, alleys: bool, skip_same_name := false) -> bool:
	var own_name: String = map.data.roads[road].get("name", "") if skip_same_name else ""
	for si in _grid.get(Vector2i(floori(p.x / GRID), floori(p.y / GRID)), []):
		var s: Array = _segs[si]
		if s[4] == road or (s[3] == "alley" and not alleys):
			continue
		if own_name != "" and map.data.roads[s[4]].get("name", "") == own_name:
			continue
		var a: Vector2 = s[0]
		var ab: Vector2 = s[1] - a
		var t := (p - a).dot(ab) / maxf(ab.length_squared(), 0.001)
		var over := 0.3 / maxf(ab.length(), 0.001)
		if (s[5] and t < -over) or (s[6] and t > 1.0 + over):
			continue
		var q := a + ab * clampf(t, 0.0, 1.0)
		if q.distance_to(p) < float(s[2]) + pad:
			return true
	return false


# ---------------------------------------------------------------- ribbons with UVs

## Textured strip along a polyline, draped over the terrain. u runs across, v along.
func ribbon(st: SurfaceTool, line: PackedVector2Array, width: float, lift: float, tile: float, cap: bool) -> void:
	if line.size() < 2:
		return
	var pts := PackedVector2Array()
	for k in range(line.size() - 1):
		var a := line[k]
		var b := line[k + 1]
		var steps := maxi(1, ceili(a.distance_to(b) / MapBuilder.SEGMENT_STEP))
		for s in steps:
			pts.append(a.lerp(b, float(s) / steps))
	pts.append(line[line.size() - 1])
	if cap:
		pts[0] += (pts[0] - pts[1]).normalized() * width * 0.5
		pts[pts.size() - 1] += (pts[pts.size() - 1] - pts[pts.size() - 2]).normalized() * width * 0.5
	var half := width * 0.5
	var left := []
	var right := []
	var vs := []
	var dist := 0.0
	for k in pts.size():
		if k > 0:
			dist += pts[k].distance_to(pts[k - 1])
		var dir: Vector2
		if k == 0:
			dir = pts[1] - pts[0]
		elif k == pts.size() - 1:
			dir = pts[k] - pts[k - 1]
		else:
			dir = pts[k + 1] - pts[k - 1]
		var side := Vector2(-dir.y, dir.x).normalized() * half
		var l := pts[k] + side
		var r := pts[k] - side
		left.append(Vector3(l.x, map.ground_height(l.x, l.y) + lift, l.y))
		right.append(Vector3(r.x, map.ground_height(r.x, r.y) + lift, r.y))
		vs.append(dist / tile)
	var u := width / tile
	for k in pts.size() - 1:
		var quad := [[left[k], 0.0, vs[k]], [left[k + 1], 0.0, vs[k + 1]],
				[right[k + 1], u, vs[k + 1]], [right[k], u, vs[k]]]
		for tri in [[0, 1, 2], [0, 2, 3]]:
			var a: Vector3 = quad[tri[0]][0]
			var b: Vector3 = quad[tri[1]][0]
			var c: Vector3 = quad[tri[2]][0]
			var order: Array = tri if (b - a).cross(c - a).y < 0.0 else [tri[0], tri[2], tri[1]] # clockwise = front face
			for i in order:
				st.set_color(Color(1, 0.75, 0.75)) # light vertex wear in the kit shader
				st.set_normal(Vector3.UP)
				st.set_uv(Vector2(quad[i][1], quad[i][2]))
				st.set_uv2(Vector2(quad[i][1], quad[i][2]) * 0.25)
				st.add_vertex(quad[i][0])


## Builds the street surfaces (replaces MapBuilder's flat-colored road ribbons).
func build_surfaces() -> void:
	var walk := SurfaceTool.new()
	var road := SurfaceTool.new()
	var alley := SurfaceTool.new()
	for st in [walk, road, alley]:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in map.data.roads:
		var line := MapBuilder._pts(r.pts)
		if r.c != "alley" and r.c != "pedestrian":
			ribbon(walk, line, float(r.w) + MapBuilder.SIDEWALK * 2.0, 0.06, SLAB, true)
	for r in map.data.roads:
		var line := MapBuilder._pts(r.pts)
		if r.c == "alley" or r.c == "pedestrian":
			ribbon(alley, line, float(r.w), 0.1, ASPHALT_TILE, true)
		else:
			ribbon(road, line, float(r.w), 0.1, ASPHALT_TILE, true)
	_add_surface("Sidewalks", walk, "MI_Concrete")
	_add_surface("Roads", road, "MI_Asphalt", Color(0.78, 0.78, 0.8))
	_add_surface("Alleys", alley, "MI_Concrete", Color(0.62, 0.6, 0.57))


func _add_surface(node_name: String, st: SurfaceTool, mat_name: String, tint := Color.WHITE) -> void:
	st.generate_tangents()
	var mesh := st.commit()
	if mesh.get_surface_count() == 0:
		return
	var mat: ShaderMaterial = load(FacadeBuilder.MAT_DIR + mat_name + ".tres")
	if tint != Color.WHITE:
		mat = mat.duplicate()
		mat.set_shader_parameter("color_tint", tint)
	mesh.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	map.add_child(mi)


# ---------------------------------------------------------------- kit pieces

func _place(pos: Vector3, piece: String, xf: Transform3D, fade: float) -> void:
	var chunk := Vector2i(floori(pos.x / chunk_size), floori(pos.z / chunk_size))
	var parts: Array
	match piece:
		"StopSign": parts = _stop_sign()
		"StreetLamp": parts = _street_lamp()
		_: parts = FacadeBuilder._piece(piece)
	for i in parts.size():
		var key := "%d_%d|%s|%d" % [chunk.x, chunk.y, piece, i]
		if not _batches.has(key):
			_batches[key] = []
			_batch_mesh[key] = parts[i][0]
			_batch_range[key] = fade
		_batches[key].append(xf * (parts[i][1] as Transform3D))
	counts[piece] = counts.get(piece, 0) + 1


## Walks a polyline in steps of about `step` meters; calls f(pos, dir, along) per step center.
func _walk(line: PackedVector2Array, step: float, f: Callable) -> void:
	var along := 0.0
	for k in line.size() - 1:
		var a := line[k]
		var b := line[k + 1]
		var length := a.distance_to(b)
		if length < 0.5:
			continue
		var dir := (b - a) / length
		var n := maxi(1, roundi(length / step))
		var s := length / n
		for i in n:
			f.call(a + dir * (i + 0.5) * s, dir, s, along + (i + 0.5) * s)
		along += length


func build_pieces() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 47
	for ri in map.data.roads.size():
		var r: Dictionary = map.data.roads[ri]
		if r.c == "pedestrian":
			continue
		var line := MapBuilder._pts(r.pts)
		var half := float(r.w) * 0.5
		if r.c == "alley":
			continue
		var arterial: bool = r.c in ARTERIAL
		# sidewalk slabs, both sides, curb facing the road
		for side in [-1.0, 1.0]:
			_walk(line, SLAB, func(p: Vector2, dir: Vector2, s: float, along: float) -> void:
				var nrm: Vector2 = Vector2(-dir.y, dir.x) * side # points away from the road
				var c: Vector2 = p + nrm * (half + SLAB * 0.5)
				if _on_other_road(c, ri, SLAB * 0.5, false):
					return
				# leave room for the corner piece: trim the slab to what's outside it
				if _on_other_road(c, ri, SLAB * 1.5, false):
					var best := Vector2(0, -1) # start, end along the slab
					var run_start := INF
					var n := 30
					for k in n + 1:
						var t := -s * 0.5 + s * k / n
						var free := k < n and not _on_other_road(c + dir * t, ri, SLAB, false)
						if free and run_start == INF:
							run_start = t
						elif not free and run_start != INF:
							if t - run_start > best.y - best.x:
								best = Vector2(run_start, t)
							run_start = INF
					if run_start != INF and s * 0.5 - run_start > best.y - best.x:
						best = Vector2(run_start, s * 0.5)
					if best.y - best.x < 0.3:
						return
					c += dir * (best.x + best.y) * 0.5
					s = best.y - best.x
				var y := map.ground_height(c.x, c.y) + 0.25
				var x3 := Vector3(dir.x, 0, dir.y)
				var z3 := Vector3(-nrm.x, 0, -nrm.y) # kit curb is on local +Z
				if x3.cross(Vector3.UP).dot(z3) < 0.0:
					x3 = -x3
				var pos := Vector3(c.x, y, c.y)
				var roll := rng.randi() % 14
				var piece := "Sidewalk_Straight_3m"
				if roll == 0:
					piece = "Sidewalk_Straight_3m_Broken1"
				elif roll == 1:
					piece = "Sidewalk_Straight_3m_Broken2"
				_place(pos, piece, Transform3D(Basis(x3 * (s / SLAB), Vector3.UP, z3), pos), 220.0)
				# storm drain at the curb now and then
				if rng.randi() % 12 == 0:
					var d: Vector2 = p + nrm * (half - 0.45)
					var dp := Vector3(d.x, map.ground_height(d.x, d.y) + 0.11, d.y)
					_place(dp, "Prop_Drain", Transform3D(Basis(x3, Vector3.UP, z3), dp), 90.0))
		# markings and manholes
		_walk(line, 6.0, func(p: Vector2, dir: Vector2, s: float, along: float) -> void:
			if _on_other_road(p, ri, 2.0, false):
				return
			var x3 := Vector3(dir.x, 0, dir.y)
			var z3 := x3.cross(Vector3.UP).normalized()
			var y := map.ground_height(p.x, p.y) + 0.1
			if arterial:
				var pos := Vector3(p.x, y + 0.125, p.y)
				_place(pos, "Decal_DoubleYellow_Straight", Transform3D(Basis(x3 * (s / 6.0), Vector3.UP, z3), pos), 200.0)
				if half >= 6.5:
					for off in [-half * 0.5, half * 0.5]:
						var lp: Vector2 = p + Vector2(z3.x, z3.z) * off
						var lpos := Vector3(lp.x, map.ground_height(lp.x, lp.y) + 0.1 + 0.145, lp.y)
						_place(lpos, "Decal_BrokenLine_Straight", Transform3D(Basis(x3 * (s / 6.0), Vector3.UP, z3), lpos), 200.0)
			if int(along / 6.0) % 8 == 3:
				var mp := p + Vector2(z3.x, z3.z) * rng.randf_range(-half * 0.5, half * 0.5)
				var mpos := Vector3(mp.x, map.ground_height(mp.x, mp.y) + 0.11, mp.y)
				_place(mpos, "Prop_ManholeCover", Transform3D(Basis(x3, Vector3.UP, z3), mpos), 90.0))
	_crosswalks()
	_junction_pieces()
	_street_lamps()


## Crosswalk across each street just before it enters a crossing street.
func _crosswalks() -> void:
	var done := {}
	for i in _segs.size():
		var s: Array = _segs[i]
		if s[3] == "alley":
			continue
		var a: Vector2 = s[0]
		var b: Vector2 = s[1]
		for sj in _grid.get(Vector2i(floori(a.x / GRID), floori(a.y / GRID)), []) + \
				_grid.get(Vector2i(floori(b.x / GRID), floori(b.y / GRID)), []):
			var t: Array = _segs[sj]
			if t[4] == s[4] or t[3] == "alley":
				continue
			var hit = Geometry2D.segment_intersects_segment(a, b, t[0], t[1])
			if hit == null:
				# streets often end exactly on the crossing street's centerline
				var qa := Geometry2D.get_closest_point_to_segment(a, t[0], t[1])
				var qb := Geometry2D.get_closest_point_to_segment(b, t[0], t[1])
				if qa.distance_to(a) < 1.0:
					hit = a
				elif qb.distance_to(b) < 1.0:
					hit = b
				else:
					continue
			var key := "%d_%d_%d" % [s[4], roundi(hit.x), roundi(hit.y)]
			if done.has(key):
				continue
			done[key] = true
			var dir := (b - a).normalized()
			var tdir := (t[1] - t[0] as Vector2).normalized()
			var sin_t := absf(dir.cross(tdir))
			if sin_t < 0.5:
				continue
			var back := (float(t[2]) + MapBuilder.SIDEWALK * 0.5 + 0.5) / sin_t
			for sgn in [-1.0, 1.0]:
				var c: Vector2 = hit + dir * back * sgn
				if not _segment_near(c, s[4]):
					continue # the street ends here (T junction)
				var x3 := Vector3(dir.x, 0, dir.y)
				var z3 := x3.cross(Vector3.UP).normalized()
				var pos := Vector3(c.x, map.ground_height(c.x, c.y) + 0.1 + 0.155, c.y)
				var across := float(s[2]) * 2.0
				_place(pos, "Decal_Crosswalk_Wide", Transform3D(Basis(x3 * 0.8, Vector3.UP, z3 * (across / 11.4)), pos), 200.0)


func _segment_near(p: Vector2, road: int) -> bool:
	for si in _grid.get(Vector2i(floori(p.x / GRID), floori(p.y / GRID)), []):
		var s: Array = _segs[si]
		if s[4] == road and Geometry2D.get_closest_point_to_segment(p, s[0], s[1]).distance_to(p) < 0.5:
			return true
	return false


func commit(parent: Node3D) -> int:
	var nodes := 0
	var holders := {}
	for key in _batches:
		var xfs: Array = _batches[key]
		# One holder per chunk, placed at the chunk center so distance fading is per chunk.
		var ck: String = (key as String).get_slice("|", 0)
		if not holders.has(ck):
			var cx := int(ck.get_slice("_", 0))
			var cz := int(ck.get_slice("_", 1))
			var h := Node3D.new()
			h.name = "Street_" + ck
			h.position = Vector3((cx + 0.5) * chunk_size, 0, (cz + 0.5) * chunk_size)
			parent.add_child(h)
			holders[ck] = h
		var holder: Node3D = holders[ck]
		var inv := holder.transform.affine_inverse()
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _batch_mesh[key]
		mm.instance_count = xfs.size()
		for i in xfs.size():
			mm.set_instance_transform(i, inv * (xfs[i] as Transform3D))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# range is measured to the chunk center, so add half a chunk diagonal
		mmi.visibility_range_end = float(_batch_range[key]) + chunk_size * 0.7
		mmi.visibility_range_end_margin = 20.0
		holder.add_child(mmi)
		nodes += 1
	_batches.clear()
	return nodes


# ---------------------------------------------------------------- junctions

## Street junctions: {"pos": Vector2, "arms": [[road_index, dir, half_width, class], ...]}.
## Every street leaving the junction is one arm; a street passing through gives two.
func _junctions() -> Array:
	var found := {}
	var out := []
	for i in _segs.size():
		var s: Array = _segs[i]
		if s[3] == "alley":
			continue
		var cells := {}
		for p in [s[0], s[1], (s[0] + s[1]) * 0.5]:
			cells[Vector2i(floori(p.x / GRID), floori(p.y / GRID))] = true
		for cell in cells:
			for sj in _grid.get(cell, []):
				if sj <= i:
					continue
				var t: Array = _segs[sj]
				if t[4] == s[4] or t[3] == "alley":
					continue
				var hit = Geometry2D.segment_intersects_segment(s[0], s[1], t[0], t[1])
				if hit == null:
					for e in [s[0], s[1]]:
						if Geometry2D.get_closest_point_to_segment(e, t[0], t[1]).distance_to(e) < 1.0:
							hit = e
					for e in [t[0], t[1]]:
						if Geometry2D.get_closest_point_to_segment(e, s[0], s[1]).distance_to(e) < 1.0:
							hit = e
				if hit == null:
					continue
				var key := Vector2i(roundi(hit.x / 3.0), roundi(hit.y / 3.0))
				var seen := false
				for dz in [-1, 0, 1]:
					for dx in [-1, 0, 1]:
						seen = seen or found.has(key + Vector2i(dx, dz))
				if seen:
					continue
				found[key] = true
				out.append({"pos": hit, "arms": _arms(hit)})
	return out


func _arms(hit: Vector2) -> Array:
	var arms := []
	for si in _grid.get(Vector2i(floori(hit.x / GRID), floori(hit.y / GRID)), []):
		var s: Array = _segs[si]
		if s[3] == "alley":
			continue
		var a: Vector2 = s[0]
		var b: Vector2 = s[1]
		if Geometry2D.get_closest_point_to_segment(hit, a, b).distance_to(hit) > 1.5:
			continue
		var dirs := []
		if a.distance_to(hit) < 1.5:
			dirs.append(b - a)
		elif b.distance_to(hit) < 1.5:
			dirs.append(a - b)
		else:
			dirs.append(b - a)
			dirs.append(a - b)
		for d in dirs:
			var u: Vector2 = (d as Vector2).normalized()
			var dup := false
			for arm in arms:
				if arm[0] == s[4] and (arm[1] as Vector2).dot(u) > 0.98:
					dup = true
			if not dup:
				arms.append([s[4], u, float(s[2]), s[3]])
	arms.sort_custom(func(x: Array, y: Array) -> bool: return (x[1] as Vector2).angle() < (y[1] as Vector2).angle())
	return arms


## Rounded curb corners between neighboring streets, and stop signs on side streets.
func _junction_pieces() -> void:
	for j in _junctions():
		var hit: Vector2 = j.pos
		var arms: Array = j.arms
		var roads := {}
		for arm in arms:
			roads[arm[0]] = true
		if roads.size() < 2:
			continue
		for k in arms.size():
			var a1: Array = arms[k]
			var a2: Array = arms[(k + 1) % arms.size()]
			if a1[0] != a2[0]:
				_corner(hit, a1, a2)
		for arm in arms:
			if arms.size() >= 3 and arm[3] in ["residential", "unclassified", "unknown"]:
				_stop_sign_at(hit, arm, arms)


func _corner(hit: Vector2, a1: Array, a2: Array) -> void:
	var u1: Vector2 = a1[1]
	var u2: Vector2 = a2[1]
	var sin_t := u1.cross(u2)
	if absf(sin_t) < 0.7 or u1.dot(u2) < -0.2:
		return
	sin_t = absf(sin_t)
	# a1 runs along u1, so its curb is a1's half width off the a1 line (measured along u2)
	var c := hit + u1 * (float(a2[2]) + SLAB * 0.5) / sin_t + u2 * (float(a1[2]) + SLAB * 0.5) / sin_t
	var x3 := Vector3(u1.x, 0, u1.y) / sin_t
	var z3 := -Vector3(u2.x, 0, u2.y) / sin_t
	if x3.cross(Vector3.UP).dot(z3) < 0.0: # mirror: swap the two streets' roles
		x3 = Vector3(u2.x, 0, u2.y) / sin_t
		z3 = -Vector3(u1.x, 0, u1.y) / sin_t
	var pos := Vector3(c.x, map.ground_height(c.x, c.y) + 0.25, c.y)
	_place(pos, "Sidewalk_Corner_Round_3m", Transform3D(Basis(x3, Vector3.UP, z3), pos), 220.0)


func _stop_sign_at(hit: Vector2, arm: Array, arms: Array) -> void:
	var u: Vector2 = arm[1]
	var cross_half := 0.0
	for other in arms:
		if other[0] != arm[0] and other[3] != "service":
			var sin_t := absf(u.cross(other[1]))
			if sin_t > 0.5:
				cross_half = maxf(cross_half, float(other[2]) / sin_t)
	if cross_half == 0.0:
		return
	var m := -u # direction of traffic coming into the junction
	var right := Vector2(-m.y, m.x)
	var p := hit + u * (cross_half + SLAB + 0.6) + right * (float(arm[2]) + 0.5)
	if _on_other_road(p, arm[0], 0.3, false):
		return
	var pos := Vector3(p.x, map.ground_height(p.x, p.y) + 0.25, p.y)
	var z3 := Vector3(u.x, 0, u.y) # sign face (+Z) looks at the oncoming traffic
	_place(pos, "StopSign", Transform3D(Basis(Vector3.UP.cross(z3), Vector3.UP, z3), pos), 120.0)


var _stop_parts := []

## A plain Chicago stop sign on a post, built once (the kit has no traffic signs).
func _stop_sign() -> Array:
	if not _stop_parts.is_empty():
		return _stop_parts
	var post := StandardMaterial3D.new()
	post.albedo_color = Color(0.45, 0.46, 0.45)
	post.metallic = 0.6
	post.roughness = 0.5
	var face := StandardMaterial3D.new()
	face.albedo_texture = load("res://assets/street/stop_sign.png")
	face.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	face.roughness = 0.6
	var back := StandardMaterial3D.new()
	back.albedo_color = Color(0.55, 0.56, 0.55)
	back.metallic = 0.5
	var pole := BoxMesh.new()
	pole.size = Vector3(0.06, 2.4, 0.06)
	pole.material = post
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r := 0.38
	var quad := [Vector3(-r, -r, 0.04), Vector3(r, -r, 0.04), Vector3(r, r, 0.04), Vector3(-r, r, 0.04)]
	var uvs := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
	for i in [0, 2, 1, 0, 3, 2]: # clockwise seen from +Z
		st.set_normal(Vector3.BACK)
		st.set_uv(uvs[i])
		st.add_vertex(quad[i])
	st.set_material(face)
	var front := st.commit()
	var plate := CylinderMesh.new() # octagonal back plate
	plate.top_radius = r * 0.98
	plate.bottom_radius = r * 0.98
	plate.height = 0.02
	plate.radial_segments = 8
	plate.rings = 0
	plate.material = back
	_stop_parts = [
		[pole, Transform3D(Basis(), Vector3(0, 1.2, 0))],
		[front, Transform3D(Basis(), Vector3(0, 2.2, 0))],
		[plate, Transform3D(Basis(Vector3.RIGHT, PI * 0.5).rotated(Vector3.BACK, PI / 8.0), Vector3(0, 2.2, 0.02))],
	]
	return _stop_parts


# ---------------------------------------------------------------- street lamps

const LAMP_SCALE := 12.0 ## Kenney light-curved is ~0.68 units tall; x12 gives an 8 m cobra-head pole
const LAMP_ARM := 2.2 ## meters from the pole to the bulb, toward the road
const LAMP_HEAD_Y := 7.75 ## bulb height above the pole base
const LAMP_SPACING := {"secondary": 32.0, "tertiary": 34.0, "alley": 46.0}
const LAMP_SPACING_DEFAULT := 38.0

## Cobra-head lamps along every street and alley. Arterials get both sides,
## side streets alternate sides, alleys get one side.
func _street_lamps() -> void:
	for ri in map.data.roads.size():
		var r: Dictionary = map.data.roads[ri]
		if r.c == "pedestrian" or r.c == "service":
			continue
		var line := MapBuilder._pts(r.pts)
		var half := float(r.w) * 0.5
		var alley: bool = r.c == "alley"
		var both: bool = r.c in ARTERIAL
		var spacing: float = LAMP_SPACING.get(r.c, LAMP_SPACING_DEFAULT)
		var count := [0]
		_walk(line, spacing, func(p: Vector2, dir: Vector2, _s: float, _along: float) -> void:
			count[0] += 1
			var sides: Array = [-1.0, 1.0] if both else [1.0 if count[0] % 2 == 0 or alley else -1.0]
			for side in sides:
				var nrm: Vector2 = Vector2(-dir.y, dir.x) * side # away from the road
				var off: float = half + (0.4 if alley else 0.7)
				var c: Vector2 = p + nrm * off
				if _on_other_road(c, ri, 2.5, alley) or _on_other_road(p, ri, 6.0, false, true):
					continue
				var pos := Vector3(c.x, map.ground_height(c.x, c.y) + (0.0 if alley else 0.25), c.y)
				var z3 := Vector3(nrm.x, 0, nrm.y) # Kenney arm reaches along local -Z, so -Z faces the road
				var xf := Transform3D(Basis(Vector3.UP.cross(z3), Vector3.UP, z3), pos)
				_place(pos, "StreetLamp", xf, 260.0)
				lamp_heads.append(pos + Vector3(0, LAMP_HEAD_Y - 0.25, 0) - z3 * LAMP_ARM))


var _lamp_parts := []

func _street_lamp() -> Array:
	if not _lamp_parts.is_empty():
		return _lamp_parts
	var ps: PackedScene = load("res://assets/kenney/city-kit-roads/light-curved.glb")
	var out := []
	if ps:
		var root := ps.instantiate()
		FacadeBuilder._collect(root, Transform3D.IDENTITY, out)
		root.free()
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.2, 0.21, 0.2)
	metal.metallic = 0.5
	metal.roughness = 0.55
	var s := Basis.from_scale(Vector3.ONE * LAMP_SCALE)
	for part in out:
		var mesh: Mesh = (part[0] as Mesh).duplicate()
		for i in mesh.get_surface_count():
			mesh.surface_set_material(i, metal)
		_lamp_parts.append([mesh, Transform3D(s, Vector3.ZERO) * (part[1] as Transform3D)])
	var bulb := BoxMesh.new()
	bulb.size = Vector3(0.38, 0.06, 0.7)
	bulb.material = bulb_material
	_lamp_parts.append([bulb, Transform3D(Basis(), Vector3(0, LAMP_HEAD_Y, -LAMP_ARM))])
	return _lamp_parts
