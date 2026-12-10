class_name StreetDresser
extends RefCounted
## Dresses the map's streets with the Quaternius Downtown City MegaKit.
##
## - The ground itself (asphalt, sidewalks with curbs, alleys) is built by GroundMesher, which
##   uses this class's street segments and junctions.
## - Road markings: double yellow center lines and broken lane lines on arterials, crosswalks
##   where streets meet, plus manholes and storm drains, all laid on the sunken asphalt.
## - Stop signs at junctions, Chicago lantern posts on streets, cobra-head lamps in alleys.
## Kit pieces are batched per 200 m chunk as MultiMeshes and fade out with distance.

const SLAB := 3.0 ## sidewalk slab size, meters per texture repeat on sidewalks
const ASPHALT_TILE := 6.0 ## meters per texture repeat on roads
const ARTERIAL := ["secondary", "tertiary"]
const GRID := 32.0
const ROAD_Y := GroundMesher.ROAD_Y
const LOD_CELL := 50.0
## Render layer for lantern posts only. StreetLightPool's lights leave it out: each pool light
## sits on the post's axis just under the glass and would floodlight the pole from inside.
const LANTERN_LAYER := 1 << 2
## Pieces batched per LOD_CELL instead of per chunk (see _place).
const LOD_PIECES := ["Lantern", "Dumpster", "Mailbox", "StopSign"]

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
## Chicago lantern material (glass glows by night); also owned by StreetLightPool.
var lantern_material: Material
## Colliders for the solid pieces (posts, poles, bins), built per chunk by commit().
var colliders := PropColliders.new()
## Collision per piece placed with _place: [radius, height] makes an upright cylinder at the
## piece's origin. Sizes are a little inside the models so the player brushes rather than
## bumps; tops stop below the lamp heads and sign plates, which are out of reach anyway.
const PIECE_POST := {
	"StopSign": [0.06, 2.3],
	"StreetLamp": [0.22, 3.0],
	"Lantern": [0.12, 3.0],
}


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


# ---------------------------------------------------------------- kit pieces

func _place(pos: Vector3, piece: String, xf: Transform3D, fade: float) -> void:
	var chunk := Vector2i(floori(pos.x / chunk_size), floori(pos.z / chunk_size))
	var parts: Array
	match piece:
		"StopSign": parts = _stop_sign()
		"StreetLamp": parts = _street_lamp()
		"Lantern": parts = _lantern()
		"Dumpster", "Mailbox": parts = _model_parts(piece)
		_: parts = FacadeBuilder._piece(piece)
	# Lantern posts and Garrison's street props are detailed enough that their LODs matter, and
	# a MultiMesh picks its LOD from its whole bounds, so they are batched per 50 m cell instead
	# of per chunk.
	var cell := ""
	if piece in LOD_PIECES:
		cell = ":%d_%d" % [floori(pos.x / LOD_CELL), floori(pos.z / LOD_CELL)]
	for i in parts.size():
		var key := "%d_%d|%s%s|%d" % [chunk.x, chunk.y, piece, cell, i]
		if not _batches.has(key):
			_batches[key] = []
			_batch_mesh[key] = parts[i][0]
			_batch_range[key] = fade
		_batches[key].append(xf * (parts[i][1] as Transform3D))
	counts[piece] = counts.get(piece, 0) + 1
	if PIECE_POST.has(piece) and not parts.is_empty():
		colliders.post(xf.origin, PIECE_POST[piece][0], PIECE_POST[piece][1])


## Places a flat piece on the street asphalt (GroundMesher.ROAD_Y below the grade), tilted to
## the slope of the terrain over its half extents `ex` (along x3) and `ez` (along z3).
## `lift` is how far the piece's origin sits above the asphalt.
func _place_on_road(p: Vector2, x3: Vector3, z3: Vector3, sx: float, sz: float, ex: float, ez: float,
		lift: float, piece: String, fade: float) -> void:
	var dx := Vector2(x3.x, x3.z) * ex
	var dz := Vector2(z3.x, z3.z) * ez
	var gx := (map.ground_height(p.x + dx.x, p.y + dx.y) - map.ground_height(p.x - dx.x, p.y - dx.y)) / (2.0 * ex)
	var gz := (map.ground_height(p.x + dz.x, p.y + dz.y) - map.ground_height(p.x - dz.x, p.y - dz.y)) / (2.0 * ez)
	var bx := x3 + Vector3.UP * gx
	var bz := z3 + Vector3.UP * gz
	var by := bz.cross(bx).normalized()
	var pos := Vector3(p.x, map.ground_height(p.x, p.y) + ROAD_Y + lift, p.y)
	_place(pos, piece, Transform3D(Basis(bx * sx, by, bz * sz), pos), fade)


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
		# storm drains at the curb now and then (GroundMesher draws the sidewalks and curbs)
		for side in [-1.0, 1.0]:
			_walk(line, SLAB, func(p: Vector2, dir: Vector2, _s: float, _along: float) -> void:
				if rng.randi() % 12 != 0:
					return
				var nrm: Vector2 = Vector2(-dir.y, dir.x) * side # points away from the road
				if _on_other_road(p + nrm * (half + SLAB * 0.5), ri, SLAB * 1.5, false):
					return
				var x3 := Vector3(dir.x, 0, dir.y)
				var z3 := Vector3(-nrm.x, 0, -nrm.y)
				if x3.cross(Vector3.UP).dot(z3) < 0.0:
					x3 = -x3
				var d: Vector2 = p + nrm * (half - 0.45)
				var dp := Vector3(d.x, map.ground_height(d.x, d.y) + ROAD_Y + 0.003, d.y)
				_place(dp, "Prop_Drain", Transform3D(Basis(x3, Vector3.UP, z3), dp), 90.0))
		# markings and manholes, laid on the sunken asphalt and tilted with the terrain
		_walk(line, 6.0, func(p: Vector2, dir: Vector2, s: float, along: float) -> void:
			if _on_other_road(p, ri, 2.0, false):
				return
			var x3 := Vector3(dir.x, 0, dir.y)
			var z3 := x3.cross(Vector3.UP).normalized()
			if arterial:
				# decal quads sit 0.11 / 0.13 below their origin; keep them 2 cm over the road
				_place_on_road(p, x3, z3, s / 6.0, 1.0, s * 0.5, 0.3, 0.11 + 0.02, "Decal_DoubleYellow_Straight", 200.0)
				if half >= 6.5:
					for off in [-half * 0.5, half * 0.5]:
						var lp: Vector2 = p + Vector2(z3.x, z3.z) * off
						_place_on_road(lp, x3, z3, s / 6.0, 1.0, s * 0.5, 0.2, 0.13 + 0.02, "Decal_BrokenLine_Straight", 200.0)
			if int(along / 6.0) % 8 == 3:
				var mp := p + Vector2(z3.x, z3.z) * rng.randf_range(-half * 0.5, half * 0.5)
				_place_on_road(mp, x3, z3, 1.0, 1.0, 0.5, 0.5, 0.012, "Prop_ManholeCover", 90.0))
	_crosswalks()
	_junction_pieces()
	_street_lamps()
	_dumpsters(rng)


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
				var across := float(s[2]) * 2.0
				_place_on_road(c, x3, z3, 0.8, across / 11.4, 1.9, across * 0.5, 0.15 + 0.02, "Decal_Crosswalk_Wide", 200.0)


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
		# Range is measured to the batch's bounds centre: pad by half the batch's diagonal,
		# a 50 m LOD cell for the detailed pieces, else the whole chunk.
		var span := LOD_CELL if (key as String).get_slice("|", 1).contains(":") else chunk_size
		mmi.visibility_range_end = float(_batch_range[key]) + span * 0.7
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		mmi.visibility_range_end_margin = 20.0
		if (key as String).get_slice("|", 1).begins_with("Lantern"):
			mmi.layers = LANTERN_LAYER
		holder.add_child(mmi)
		nodes += 1
	_batches.clear()
	if map.build_collision:
		nodes += colliders.commit(parent, "PropColliders")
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
		# every grid cell the segment's box covers: a long segment can cross a street
		# anywhere along it, not only near its ends or middle
		var cells := {}
		var lo := Vector2(minf(s[0].x, s[1].x), minf(s[0].y, s[1].y)) - Vector2.ONE
		var hi := Vector2(maxf(s[0].x, s[1].x), maxf(s[0].y, s[1].y)) + Vector2.ONE
		for gz in range(floori(lo.y / GRID), floori(hi.y / GRID) + 1):
			for gx in range(floori(lo.x / GRID), floori(hi.x / GRID) + 1):
				cells[Vector2i(gx, gz)] = true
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


## Stop signs on side streets. (GroundMesher rounds the curb corners.)
func _junction_pieces() -> void:
	for j in _junctions():
		var hit: Vector2 = j.pos
		var arms: Array = j.arms
		var roads := {}
		for arm in arms:
			roads[arm[0]] = true
		if roads.size() < 2:
			continue
		for arm in arms:
			if arms.size() >= 3 and arm[3] in ["residential", "unclassified", "unknown"]:
				_stop_sign_at(hit, arm, arms)
		_mailbox_at(hit, arms)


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
	var pos := Vector3(p.x, map.ground_height(p.x, p.y), p.y)
	var z3 := Vector3(u.x, 0, u.y) # sign face (+Z) looks at the oncoming traffic
	_place(pos, "StopSign", Transform3D(Basis(Vector3.UP.cross(z3), Vector3.UP, z3), pos), 120.0)


var _stop_parts := []

## Garrison's weathered stop sign (tools/buildings/bake_models.gd); the plain one built in
## code below is the fallback if the model is missing.
const STOP_SIGN_MESH := "res://assets/street/stop_sign_model/stopsign_mesh.res"

func _stop_sign() -> Array:
	if not _stop_parts.is_empty():
		return _stop_parts
	if ResourceLoader.exists(STOP_SIGN_MESH):
		_stop_parts = [[load(STOP_SIGN_MESH), Transform3D.IDENTITY]]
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
## Streets get Garrison's Chicago twin-lantern posts (5.35 m, lanterns 0.5 m either side of the
## pole along the curb). Alleys keep the cobra heads, like Chicago's alley lights.
const LANTERN_MESH := "res://assets/street/chicago_lantern/chicago_lantern_mesh.res"
const LANTERN_LIGHT_Y := 4.75 ## pool light height, just under the lantern glass (glass 4.8-5.3 m)
const LAMP_SPACING := {"secondary": 28.0, "tertiary": 30.0, "alley": 46.0}
const LAMP_SPACING_DEFAULT := 32.0

## Lamps along every street and alley. Arterials get both sides,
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
				var pos := Vector3(c.x, map.ground_height(c.x, c.y), c.y)
				var z3 := Vector3(nrm.x, 0, nrm.y) # Kenney arm reaches along local -Z, so -Z faces the road
				var xf := Transform3D(Basis(Vector3.UP.cross(z3), Vector3.UP, z3), pos)
				if alley:
					_place(pos, "StreetLamp", xf, 260.0)
					lamp_heads.append(pos + Vector3(0, LAMP_HEAD_Y - 0.25, 0) - z3 * LAMP_ARM)
				else:
					_place(pos, "Lantern", xf, 220.0)
					lamp_heads.append(pos + Vector3(0, LANTERN_LIGHT_Y, 0)))


var _lamp_parts := []
var _lantern_parts := []

## Lantern post mesh (with LODs); its material comes from StreetLightPool so the glass
## glows at night.
func _lantern() -> Array:
	if _lantern_parts.is_empty():
		var mesh: Mesh = load(LANTERN_MESH)
		if lantern_material:
			mesh = mesh.duplicate()
			mesh.surface_set_material(0, lantern_material)
		_lantern_parts.append([mesh, Transform3D.IDENTITY])
	return _lantern_parts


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


# ---------------------------------------------------------------- street props

## Garrison's Tripo street props (tools/props/build_props.gd): front toward +Z, origin on the
## ground under the middle.
const PROP_MESH := {
	"Dumpster": "res://assets/street/dumpster/dumpster_mesh.res",
	"Mailbox": "res://assets/street/mailbox/mailbox_mesh.res",
}
## Collider size per prop (slightly inside the model).
const PROP_BOX := {"Dumpster": Vector3(1.8, 1.3, 1.4), "Mailbox": Vector3(0.5, 1.2, 0.55)}
## Alleys: a dumpster at DUMPSTER_CHANCE of the spots DUMPSTER_STEP meters apart.
const DUMPSTER_STEP := 24.0
const DUMPSTER_CHANCE := 0.15
## Share of arterial junctions with a mailbox on one corner.
const MAILBOX_CHANCE := 0.5
var _prop_parts := {}


func _model_parts(piece: String) -> Array:
	if not _prop_parts.has(piece):
		_prop_parts[piece] = [[load(PROP_MESH[piece]), Transform3D.IDENTITY]] if ResourceLoader.exists(PROP_MESH[piece]) else []
	return _prop_parts[piece]


func _prop(piece: String, p: Vector2, face: Vector2, fade: float) -> void:
	if _model_parts(piece).is_empty():
		return
	var z3 := Vector3(face.x, 0, face.y).normalized()
	var pos := Vector3(p.x, map.ground_height(p.x, p.y), p.y)
	var xf := Transform3D(Basis(Vector3.UP.cross(z3), Vector3.UP, z3), pos)
	_place(pos, piece, xf, fade)
	colliders.box(xf, PROP_BOX[piece])


## Dumpsters at the edge of the alleys, lids toward the alley, now and then.
func _dumpsters(rng: RandomNumberGenerator) -> void:
	for ri in map.data.roads.size():
		var r: Dictionary = map.data.roads[ri]
		if r.c != "alley":
			continue
		var line := MapBuilder._pts(r.pts)
		var half := float(r.w) * 0.5
		_walk(line, DUMPSTER_STEP, func(p: Vector2, dir: Vector2, _s: float, _along: float) -> void:
			if rng.randf() >= DUMPSTER_CHANCE:
				return
			var side := -1.0 if rng.randi() % 2 == 0 else 1.0
			var nrm: Vector2 = Vector2(-dir.y, dir.x) * side # away from the alley
			var c: Vector2 = p + nrm * (half + 0.75)
			if _on_other_road(c, ri, 3.0, true) or _on_other_road(p, ri, 8.0, false):
				return
			_prop("Dumpster", c, -nrm, 120.0))


## A blue mailbox on one corner of some junctions on the main streets, slot toward the street.
func _mailbox_at(hit: Vector2, arms: Array) -> void:
	var h := absi(hash(Vector2i(roundi(hit.x), roundi(hit.y))))
	if float(h % 1000) / 1000.0 >= MAILBOX_CHANCE:
		return
	var main := []
	for arm in arms:
		if arm[3] in ARTERIAL:
			main.append(arm)
	if main.is_empty():
		return
	var arm: Array = main[(h / 1000) % main.size()]
	var u: Vector2 = arm[1]
	var cross_half := 0.0
	for other in arms:
		if other[0] != arm[0] and other[3] != "service":
			var sin_t := absf(u.cross(other[1]))
			if sin_t > 0.5:
				cross_half = maxf(cross_half, float(other[2]) / sin_t)
	if cross_half == 0.0:
		return
	var right := Vector2(u.y, -u.x) if (h / 7) % 2 == 0 else Vector2(-u.y, u.x)
	var p := hit + u * (cross_half + SLAB + 1.5) + right * (float(arm[2]) + 1.1)
	if _on_other_road(p, arm[0], 0.8, false):
		return
	_prop("Mailbox", p, -right, 120.0)
