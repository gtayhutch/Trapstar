class_name FacadeStreamer
extends Node3D
## Streams modular building facades around the active camera.
##
## The map is split into square cells. Cells within `radius` of the camera get facades
## (FacadeBuilder) plus textured roofs; cells past `radius + margin` are freed again. The plain
## massings from MapBuilder stay in place everywhere (pulled in slightly behind the facade
## walls), so the far view and collision never change. A few cells are built per frame to
## avoid hitches.

@export var radius := 170.0
@export var margin := 30.0
@export var cell_size := 96.0
@export var cells_per_frame := 2
## Seconds between checks of which cells are needed.
@export var check_interval := 0.25

var map: MapBuilder
var _cells := {} ## Vector2i -> Array of building indices
var _live := {} ## Vector2i -> Node3D
var _road_segs := [] ## [a, b, half_width, class]
var _road_grid := {} ## Vector2i (32 m) -> Array of indices into _road_segs
const ROAD_GRID := 32.0
var _timer := 0.0
var _queue: Array[Vector2i] = []
var _roof_mat: StandardMaterial3D
var stats := {"cells": 0, "pieces": 0, "built": 0, "build_ms": 0.0, "worst_ms": 0.0}
var _first := true


func setup(p_map: MapBuilder) -> void:
	map = p_map
	# Follows the View distance setting.
	add_to_group(&"view_distance")
	var settings := get_node_or_null("/root/Settings")
	if settings:
		radius = settings.facade_radius()
	_cells.clear()
	for i in map.data.buildings.size():
		var b: Dictionary = map.data.buildings[i]
		var key := _cell_of(_center(b.pts))
		if not _cells.has(key):
			_cells[key] = []
		_cells[key].append(i)
	_road_segs.clear()
	_road_grid.clear()
	for r in map.data.roads:
		if r.c == "alley":
			continue
		var line := MapBuilder._pts(r.pts)
		for k in line.size() - 1:
			_add_road_seg([line[k], line[k + 1], float(r.w) * 0.5, r.c])
	# Load every piece now (during map load) so streaming never stalls on a first use.
	for st in FacadeBuilder.STYLES.values():
		for v in st.values():
			if v is String:
				FacadeBuilder._piece(v)
			elif v is Array:
				for nm in v:
					FacadeBuilder._piece(nm)
	for nm in ["Floor_BayWindow", "Prop_FireEscape_Bottom", "Prop_FireEscape_Center", "Prop_FireEscape_Top"]:
		FacadeBuilder._piece(nm)


## Indexes a road segment in every 32 m grid square it passes within 40 m of.
func _add_road_seg(seg: Array) -> void:
	var i := _road_segs.size()
	_road_segs.append(seg)
	var a: Vector2 = seg[0]
	var b: Vector2 = seg[1]
	var lo := Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2.ONE * 40.0
	var hi := Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2.ONE * 40.0
	for gz in range(floori(lo.y / ROAD_GRID), floori(hi.y / ROAD_GRID) + 1):
		for gx in range(floori(lo.x / ROAD_GRID), floori(hi.x / ROAD_GRID) + 1):
			var key := Vector2i(gx, gz)
			if not _road_grid.has(key):
				_road_grid[key] = []
			_road_grid[key].append(i)


func _cell_of(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / cell_size), floori(p.y / cell_size))


static func _center(flat: Array) -> Vector2:
	var c := Vector2.ZERO
	for k in range(0, flat.size(), 2):
		c += Vector2(flat[k], flat[k + 1])
	return c / (flat.size() / 2)


func _process(delta: float) -> void:
	if map == null:
		return
	_timer -= delta
	if _timer <= 0.0:
		_timer = check_interval
		var cam := get_viewport().get_camera_3d()
		if cam:
			_update_needed(Vector2(cam.global_position.x, cam.global_position.z))
			if _first:
				# first fill happens in one go so the opening view is never bare
				_first = false
				while not _queue.is_empty():
					_build_cell(_queue.pop_front())
	for i in cells_per_frame:
		if _queue.is_empty():
			break
		_build_cell(_queue.pop_front())


## Called by Settings when the view distance changes. Cells come and go on the next check.
func set_view_distance(facade_radius: float) -> void:
	radius = facade_radius
	_timer = 0.0


## Builds every cell in range right away (used at load so the player never sees bare blocks).
func build_around(p: Vector2) -> void:
	_update_needed(p)
	while not _queue.is_empty():
		_build_cell(_queue.pop_front())


func _update_needed(p: Vector2) -> void:
	var r_cells := ceili((radius + margin) / cell_size)
	var me := _cell_of(p)
	var want := []
	for dz in range(-r_cells, r_cells + 1):
		for dx in range(-r_cells, r_cells + 1):
			var key := me + Vector2i(dx, dz)
			if not _cells.has(key):
				continue
			var d := _cell_distance(key, p)
			if d <= radius and not _live.has(key) and not _queue.has(key):
				want.append([d, key])
	want.sort_custom(func(a, b): return a[0] < b[0])
	for w in want:
		_queue.append(w[1])
	for key in _live.keys():
		if _cell_distance(key, p) > radius + margin:
			stats.pieces -= _live[key].get_meta("pieces", 0)
			_live[key].queue_free()
			_live.erase(key)
			stats.cells -= 1


func _cell_distance(key: Vector2i, p: Vector2) -> float:
	var lo := Vector2(key) * cell_size
	var q := p.clamp(lo, lo + Vector2.ONE * cell_size)
	return q.distance_to(p)


func _build_cell(key: Vector2i) -> void:
	if _live.has(key):
		return
	var t0 := Time.get_ticks_usec()
	var holder := Node3D.new()
	holder.name = "Cell_%d_%d" % [key.x, key.y]
	add_child(holder)
	_live[key] = holder
	var fb := FacadeBuilder.new()
	var roofs := SurfaceTool.new()
	roofs.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in _cells[key]:
		_dress(fb, map.data.buildings[i], roofs)
	fb.commit(holder)
	var mesh := roofs.commit()
	if mesh.get_surface_count() > 0:
		mesh.surface_set_material(0, _roof_material())
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		holder.add_child(mi)
	holder.set_meta("pieces", fb.instance_count)
	stats.cells += 1
	stats.pieces += fb.instance_count
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	stats.built += 1
	stats.build_ms += ms
	stats.worst_ms = maxf(stats.worst_ms, ms)


## True while cells near the camera are still waiting to be built.
func is_busy() -> bool:
	return not _queue.is_empty()


func _roof_material() -> StandardMaterial3D:
	if _roof_mat == null:
		_roof_mat = StandardMaterial3D.new()
		_roof_mat.vertex_color_use_as_albedo = true
		_roof_mat.vertex_color_is_srgb = true
		_roof_mat.roughness = 0.9
		_roof_mat.uv1_triplanar = true
		_roof_mat.uv1_world_triplanar = true
		_roof_mat.uv1_scale = Vector3.ONE * 0.25
		_roof_mat.albedo_texture = load(FacadeBuilder.MAT_DIR + "T_RoofSlate_BaseColor.png")
		_roof_mat.albedo_color = Color(1.6, 1.6, 1.6)
	return _roof_mat


# ---------------------------------------------------------------- per building

func _style(b: Dictionary, area: float, storefront: bool, seed_i: int) -> String:
	var k: String = b.k
	if k in ["industrial", "warehouse", "garage"] or (area > 4000.0 and not storefront):
		return "industrial"
	if storefront:
		return "store"
	var gable: bool = b.get("roof", "flat") == "gable"
	var roll := (seed_i / 7) % 20
	if gable:
		# cottages: mostly red brick, some worn and cream
		return "brick" if roll < 10 else ("worn" if roll < 17 else "cream")
	if roll < 8:
		return "brick"
	if roll < 14:
		return "worn"
	if roll < 16:
		return "cream"
	return "greystone"


func _dress(fb: FacadeBuilder, b: Dictionary, roofs: SurfaceTool) -> void:
	var poly := MapBuilder._pts(b.pts)
	var c := _center(b.pts)
	var seed_i := absi(hash(Vector2i(roundi(c.x), roundi(c.y))))
	var area := MapBuilder._signed_area(poly)
	var ccw := area > 0.0
	area = absf(area)
	var n := poly.size()
	var fronts := []
	var best := -1
	var best_d := INF
	var arterial := false
	for k in n:
		var a := poly[k]
		var e := poly[(k + 1) % n]
		var d := e - a
		var out := (Vector2(d.y, -d.x) if ccw else Vector2(-d.y, d.x)).normalized()
		var hit := _nearest_road((a + e) * 0.5 + out * 2.0, out)
		fronts.append(hit[0] < 14.0 and d.length() > 3.0)
		if hit[0] < best_d and d.length() > 3.0:
			best_d = hit[0]
			best = k
			arterial = hit[1] in ["secondary", "tertiary"]
	if best >= 0:
		fronts[best] = true
	var storefront := arterial and best_d < 12.0
	var gable: bool = b.get("roof", "flat") == "gable"
	var y0: float = float(b.b)
	var wall_h: float = maxf(float(b.eave) if gable else float(b.h), 2.6)
	var style := _style(b, area, storefront, seed_i)
	var fire_escape := not gable and style != "industrial" and seed_i % 3 == 0
	fb.dress(poly, ccw, y0, wall_h, style, fronts, storefront, seed_i, fire_escape)
	if gable:
		_gable_roof(roofs, b, poly, wall_h, seed_i)
	else:
		_flat_roof(roofs, b, poly, wall_h)


func _nearest_road(p: Vector2, out: Vector2) -> Array:
	var best := INF
	var cls := ""
	var key := Vector2i(floori(p.x / ROAD_GRID), floori(p.y / ROAD_GRID))
	for si in _road_grid.get(key, []):
		var s: Array = _road_segs[si]
		var q := Geometry2D.get_closest_point_to_segment(p, s[0], s[1])
		var v := q - p
		if v.length() > 40.0:
			continue
		var dist := v.length() - float(s[2])
		if dist < best and v.normalized().dot(out) > 0.6:
			best = dist
			cls = s[3]
	return [best, cls]


## Tar roof just under the parapet.
func _flat_roof(st: SurfaceTool, b: Dictionary, poly: PackedVector2Array, wall_h: float) -> void:
	var y := float(b.b) + wall_h + 0.25
	var idx := Geometry2D.triangulate_polygon(poly)
	if idx.is_empty():
		poly = Geometry2D.convex_hull(poly)
		idx = Geometry2D.triangulate_polygon(poly)
	var col := Color(0.32, 0.31, 0.3)
	for t in range(0, idx.size(), 3):
		var p0 := poly[idx[t]]
		var p1 := poly[idx[t + 1]]
		var p2 := poly[idx[t + 2]]
		MapBuilder._tri(st, Vector3(p0.x, y, p0.y), Vector3(p1.x, y, p1.y), Vector3(p2.x, y, p2.y), Vector3.UP, col)


## Gable roof planes with a small overhang, and the brick gable ends.
func _gable_roof(st: SurfaceTool, b: Dictionary, r: PackedVector2Array, wall_h: float, seed_i: int) -> void:
	var ye: float = float(b.b) + wall_h
	var yr: float = maxf(float(b.b) + float(b.h), ye + 1.0)
	var roof: Color = MapBuilder.ROOF_SHINGLE[seed_i % MapBuilder.ROOF_SHINGLE.size()].lightened(0.25)
	var wall := Color(0.62, 0.45, 0.4)
	var center := (r[0] + r[1] + r[2] + r[3]) * 0.25
	var m0 := (r[3] + r[0]) * 0.5
	var m1 := (r[1] + r[2]) * 0.5
	var R0 := Vector3(m0.x, yr, m0.y)
	var R1 := Vector3(m1.x, yr, m1.y)
	MapBuilder._tri(st, Vector3(r[1].x, ye, r[1].y), Vector3(r[2].x, ye, r[2].y), R1,
			Vector3((m1 - center).x, 0, (m1 - center).y).normalized(), wall)
	MapBuilder._tri(st, Vector3(r[3].x, ye, r[3].y), Vector3(r[0].x, ye, r[0].y), R0,
			Vector3((m0 - center).x, 0, (m0 - center).y).normalized(), wall)
	for side in [[0, 1], [2, 3]]:
		var a: Vector2 = r[side[0]]
		var c: Vector2 = r[side[1]]
		var o := ((a + c) * 0.5 - center).normalized() * 0.35
		var ea := Vector3(a.x + o.x, ye - 0.15, a.y + o.y)
		var ec := Vector3(c.x + o.x, ye - 0.15, c.y + o.y)
		var ridge_a: Vector3 = R0 if side[0] == 0 else R1
		var ridge_c: Vector3 = R1 if side[0] == 0 else R0
		var nrm := (ec - ea).cross(ridge_a - ea).normalized()
		if nrm.y < 0.0:
			nrm = -nrm
		MapBuilder._quad(st, ea, ec, ridge_c, ridge_a, nrm, roof)
