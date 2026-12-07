@tool
extends MapBuilder
## Test variant of the map: buildings whose center is inside `test_rect` get modular facades
## from the chosen kit, the rest stay plain massings. Used to compare kits before a rollout.

@export_enum("massing", "quaternius") var kit_name := "quaternius"
@export var test_rect := Rect2(-205, 5, 410, 195)
## Facade pieces past this distance are hidden (0 = never). The massing roof stays.
@export var facade_range := 0.0
## Facade batches are grouped in cells this size so distance culling is fine grained.
@export var facade_cell := 64.0

var facade: FacadeBuilder
var _road_segs := [] ## [a, b, half_width, class]


func _build_buildings() -> void:
	if kit_name == "massing":
		super()
		return
	facade = FacadeBuilder.new(kit_name)
	_collect_roads()
	var plain := {}
	var hidden := {}
	var roofs := {}
	for b in data.buildings:
		var poly := _pts(b.pts)
		var c := Vector2.ZERO
		for p in poly:
			c += p
		c /= poly.size()
		var key := Vector2i(floori(c.x / chunk_size), floori(c.y / chunk_size))
		var seed_i := absi(hash(Vector2i(roundi(c.x), roundi(c.y))))
		var target := plain
		if test_rect.has_point(c):
			target = hidden
			var cell := Vector2i(floori(c.x / facade_cell), floori(c.y / facade_cell))
			_dress(b, poly, cell, seed_i, roofs)
		if not target.has(key):
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			target[key] = st
		if b.get("roof", "flat") == "gable":
			_gable(target[key], b, poly, seed_i)
		else:
			_prism(target[key], b, poly, seed_i)
	for key in plain:
		_add_mesh("Buildings_%d_%d" % [key.x, key.y], plain[key], "building", true)
	# Massings under the facades: collision, and the far view once facades fade out.
	for key in hidden:
		var nm := "Massing_%d_%d" % [key.x, key.y]
		_add_mesh(nm, hidden[key], "building", true)
		var mi: MeshInstance3D = get_node(nm)
		if facade_range > 0.0:
			mi.visibility_range_begin = facade_range
		else:
			mi.visible = false
	for key in roofs:
		_add_mesh("Roofs_%d_%d" % [key.x, key.y], roofs[key], "roof_tex", false)
	var holder := Node3D.new()
	holder.name = "Facades"
	add_child(holder)
	var nodes := facade.commit(holder, facade_range)
	print("FacadeTest kit=%s pieces=%d multimesh_nodes=%d" % [kit_name, facade.instance_count, nodes])


func _mat(key: String) -> StandardMaterial3D:
	if key == "roof_tex" and not _materials.has(key):
		var m := StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.vertex_color_is_srgb = true
		m.roughness = 0.9
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE * 0.25
		m.albedo_texture = load("res://assets/quaternius/downtown/T_RoofSlate_BaseColor.png")
		m.albedo_color = Color(1.6, 1.6, 1.6)
		_materials[key] = m
	return super(key)


func _style(b: Dictionary, poly: PackedVector2Array, storefront: bool, seed_i: int) -> String:
	var k: String = b.k
	var area := absf(_signed_area(poly))
	if k in ["industrial", "warehouse", "garage"] or (area > 4000.0 and not storefront):
		return "industrial"
	if storefront:
		return "store"
	if b.get("roof", "flat") == "flat" and seed_i % 5 == 0:
		return "greystone"
	return "brick"


func _dress(b: Dictionary, poly: PackedVector2Array, chunk: Vector2i, seed_i: int, roofs: Dictionary) -> void:
	var ccw := _signed_area(poly) > 0.0
	var n := poly.size()
	var fronts := []
	var best := -1
	var best_d := INF
	var arterial := false
	for k in n:
		var a := poly[k]
		var c := poly[(k + 1) % n]
		var d := c - a
		var out := (Vector2(d.y, -d.x) if ccw else Vector2(-d.y, d.x)).normalized()
		var probe := (a + c) * 0.5 + out * 2.0
		var hit := _nearest_road(probe, out)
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
	var wall_h: float = float(b.eave) if gable else float(b.h)
	var style := _style(b, poly, storefront, seed_i)
	facade.dress(chunk, poly, ccw, y0, maxf(wall_h, 2.6), style, fronts, storefront, seed_i)
	if not roofs.has(chunk):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		roofs[chunk] = st
	if gable:
		_gable_roof_only(roofs[chunk], b, poly, seed_i)
	else:
		_flat_roof_only(roofs[chunk], b, poly)


## Tar roof cap just under the parapet.
func _flat_roof_only(st: SurfaceTool, b: Dictionary, poly: PackedVector2Array) -> void:
	var y := float(b.b) + maxf(float(b.h), 2.6) + 0.25
	var idx := Geometry2D.triangulate_polygon(poly)
	if idx.is_empty():
		poly = Geometry2D.convex_hull(poly)
		idx = Geometry2D.triangulate_polygon(poly)
	var col := Color(0.32, 0.31, 0.3)
	for t in range(0, idx.size(), 3):
		var p0 := poly[idx[t]]
		var p1 := poly[idx[t + 1]]
		var p2 := poly[idx[t + 2]]
		_tri(st, Vector3(p0.x, y, p0.y), Vector3(p1.x, y, p1.y), Vector3(p2.x, y, p2.y), Vector3.UP, col)


## Gable roof planes and end triangles (no walls) for a dressed building.
func _gable_roof_only(st: SurfaceTool, b: Dictionary, r: PackedVector2Array, seed_i: int) -> void:
	var ye: float = float(b.b) + maxf(float(b.eave), 2.6)
	var yr: float = maxf(float(b.b) + float(b.h), ye + 1.0)
	var roof: Color = ROOF_SHINGLE[seed_i % ROOF_SHINGLE.size()].lightened(0.25)
	var wall := Color(0.62, 0.45, 0.4)
	var center := (r[0] + r[1] + r[2] + r[3]) * 0.25
	var m0 := (r[3] + r[0]) * 0.5
	var m1 := (r[1] + r[2]) * 0.5
	var R0 := Vector3(m0.x, yr, m0.y)
	var R1 := Vector3(m1.x, yr, m1.y)
	_tri(st, Vector3(r[1].x, ye, r[1].y), Vector3(r[2].x, ye, r[2].y), R1,
			Vector3((m1 - center).x, 0, (m1 - center).y).normalized(), wall)
	_tri(st, Vector3(r[3].x, ye, r[3].y), Vector3(r[0].x, ye, r[0].y), R0,
			Vector3((m0 - center).x, 0, (m0 - center).y).normalized(), wall)
	for side in [[0, 1], [2, 3]]:
		var a: Vector2 = r[side[0]]
		var c: Vector2 = r[side[1]]
		var o := ((a + c) * 0.5 - center).normalized() * 0.35 # small overhang
		var ea := Vector3(a.x + o.x, ye - 0.15, a.y + o.y)
		var ec := Vector3(c.x + o.x, ye - 0.15, c.y + o.y)
		var ridge_a: Vector3 = R0 if side[0] == 0 else R1
		var ridge_c: Vector3 = R1 if side[0] == 0 else R0
		var nrm := (ec - ea).cross(ridge_a - ea).normalized()
		if nrm.y < 0.0:
			nrm = -nrm
		_quad(st, ea, ec, ridge_c, ridge_a, nrm, roof)


func _collect_roads() -> void:
	_road_segs.clear()
	var grow := test_rect.grow(40.0)
	for r in data.roads:
		var line := _pts(r.pts)
		for k in line.size() - 1:
			if grow.has_point(line[k]) or grow.has_point(line[k + 1]):
				_road_segs.append([line[k], line[k + 1], float(r.w) * 0.5, r.c])


## Distance from `p` to the nearest road edge that lies in front (along `out`), and its class.
func _nearest_road(p: Vector2, out: Vector2) -> Array:
	var best := INF
	var cls := ""
	for s in _road_segs:
		var q := Geometry2D.get_closest_point_to_segment(p, s[0], s[1])
		var v := q - p
		if s[3] == "alley":
			continue
		var dist := v.length() - float(s[2])
		if dist < best and v.normalized().dot(out) > 0.6:
			best = dist
			cls = s[3]
	return [best, cls]
