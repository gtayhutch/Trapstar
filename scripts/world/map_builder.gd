@tool
class_name MapBuilder
extends Node3D
## Builds the low poly neighborhood blockout from the map JSON made by tools/map_pipeline.
## Terrain, sidewalks, streets, alleys, rail beds, green lots and building massings are
## generated as merged chunk meshes with static collision. Runs in the editor too, so the
## map shows up when the scene is opened (generated nodes are not saved into the scene).

const SIDEWALK := 3.0 ## Extra width on each side of a street for the sidewalk, in meters.
const SEGMENT_STEP := 6.0 ## Road ribbons are split this often so they follow the terrain.

@export_file("*.json") var map_path := "res://data/map/back_of_the_yards.json"
@export var chunk_size := 200.0
@export var build_collision := true
@export var street_signs := true
## Stream modular facades (Quaternius kit) around the camera. Off in the editor.
@export var facades := true
## Kit asphalt, sidewalks with curbs, road markings, manholes (Quaternius kit).
@export var street_kit := true
## People walking the sidewalks around the camera (PedestrianSystem). Off in the editor.
@export var pedestrians := true
## Police SUVs on patrol and the garbage truck in the alleys (TrafficSystem). Off in the editor.
@export var traffic := true
## Street and yard trees from the lidar canopy (TreePlanter).
@export var trees := true
## How far the plain massing walls are pulled in behind the facade walls, in meters.
@export var facade_inset := 0.3
## Click in the inspector to regenerate after changing the JSON.
@export var rebuild_now := false:
	set(value):
		if value and is_inside_tree():
			build()

var data: Dictionary = {}
## Timings and counts from the last GroundMesher run.
var ground_stats := {}
var _terrain: Dictionary = {}
var _heights := PackedFloat32Array()
var _materials := {}
var facade_streamer: FacadeStreamer
var pedestrian_system: PedestrianSystem
var traffic_system: TrafficSystem
## The road index built with the street kit, shared with the systems that need one (the
## pedestrians ask it which lane points lie out on a crossing street).
var street_dresser: StreetDresser


func _ready() -> void:
	add_to_group(&"map_builder")
	build()


## Ground height (relative to the map base) at a world x/z, from the terrain grid.
func ground_height(x: float, z: float) -> float:
	if _heights.is_empty():
		return 0.0
	var w: int = _terrain.w
	var h: int = _terrain.h
	var cell: float = _terrain.cell
	var fx := clampf((x - float(_terrain.x0)) / cell, 0.0, w - 1.001)
	var fz := clampf((z - float(_terrain.z0)) / cell, 0.0, h - 1.001)
	var j := int(fx)
	var i := int(fz)
	var tx := fx - j
	var tz := fz - i
	var a := _heights[i * w + j]
	var b := _heights[i * w + j + 1]
	var c := _heights[(i + 1) * w + j]
	var d := _heights[(i + 1) * w + j + 1]
	# planar on the same two triangles the terrain mesh uses (diagonal from b to c), so
	# anything placed here sits exactly on the visible ground
	if tx + tz <= 1.0:
		return a + (b - a) * tx + (c - a) * tz
	return d + (c - d) * (1.0 - tx) + (b - d) * (1.0 - tz)


func build() -> void:
	for child in get_children():
		child.free()
	# The old systems were children: drop the references to the freed nodes.
	facade_streamer = null
	pedestrian_system = null
	traffic_system = null
	street_dresser = null
	var text := FileAccess.get_file_as_string(map_path)
	if text.is_empty():
		push_error("MapBuilder: could not read %s" % map_path)
		return
	data = JSON.parse_string(text)
	_terrain = data.terrain
	_heights = PackedFloat32Array(_terrain.y)
	_apply_clear_zones()
	_build_terrain()
	_build_flat_layers()
	if _use_facades():
		# before the massings: buildings that get a whole-building model skip theirs
		facade_streamer = FacadeStreamer.new()
		facade_streamer.name = "Facades"
		add_child(facade_streamer)
		facade_streamer.setup(self)
	_build_buildings()
	if trees and data.has("trees"):
		var holder := Node3D.new()
		holder.name = "Trees"
		add_child(holder)
		TreePlanter.plant(holder, data.trees.v, build_collision and not Engine.is_editor_hint(),
				data.roads, street_kit, ground_height)
	if street_signs:
		_build_signs()
	if pedestrians and not Engine.is_editor_hint():
		pedestrian_system = PedestrianSystem.new()
		pedestrian_system.name = "Pedestrians"
		add_child(pedestrian_system)
		pedestrian_system.setup(self)
	if traffic and not Engine.is_editor_hint():
		traffic_system = TrafficSystem.new()
		traffic_system.name = "Traffic"
		add_child(traffic_system)
		traffic_system.setup(self)


## Gameplay sites (MapSite nodes in the "map_clear_zone" group) stand where a real
## building was. Drops every building whose footprint overlaps a site's footprint,
## before anything is built, so massings, facades and pedestrian lanes all agree.
## Sites only need to be in the tree, which they are before any _ready() runs.
var _clear_zones: Array[PackedVector2Array] = []


func _apply_clear_zones() -> void:
	if not is_inside_tree() or Engine.is_editor_hint():
		return
	var zones: Array[PackedVector2Array] = []
	for site in get_tree().get_nodes_in_group(&"map_clear_zone"):
		if site.has_method("clear_polygon"):
			var poly: PackedVector2Array = site.clear_polygon()
			if poly.size() >= 3:
				zones.append(poly)
	_clear_zones = zones
	if zones.is_empty():
		return
	var kept: Array = []
	var modelled: Dictionary = facade_streamer.model_fits if facade_streamer else {}
	for bi in data.buildings.size():
		var b: Dictionary = data.buildings[bi]
		var poly := _pts(b.pts)
		var hit := false
		for zone in zones:
			if not Geometry2D.intersect_polygons(poly, zone).is_empty():
				hit = true
				break
		if not hit:
			kept.append(b)
	data.buildings = kept
	if data.has("trees"):
		# no trees growing through a site either
		var tv: Array = data.trees.v
		var keep_t := []
		for i in range(0, tv.size(), 5):
			var p := Vector2(tv[i], tv[i + 1])
			var inside := false
			for zone in zones:
				if Geometry2D.is_point_in_polygon(p, zone) or _dist_to_poly(p, zone) < 2.0:
					inside = true
					break
			if not inside:
				keep_t.append_array(tv.slice(i, i + 5))
		data.trees.v = keep_t


static func _dist_to_poly(p: Vector2, poly: PackedVector2Array) -> float:
	var best := INF
	for k in poly.size():
		var q := Geometry2D.get_closest_point_to_segment(p, poly[k], poly[(k + 1) % poly.size()])
		best = minf(best, q.distance_to(p))
	return best


func _use_facades() -> bool:
	return facades and not Engine.is_editor_hint()


# ---------------------------------------------------------------- materials

func _mat(key: String) -> Material:
	if _materials.has(key):
		return _materials[key]
	if key == "ground":
		_materials[key] = GROUND_MATERIAL
		return GROUND_MATERIAL
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 0.95
	if key == "ground":
		m.roughness = 1.0
	_materials[key] = m
	return m


func _add_mesh(node_name: String, st: SurfaceTool, mat_key: String, collide: bool) -> void:
	var mesh := st.commit()
	if mesh.get_surface_count() == 0:
		return
	mesh.surface_set_material(0, _mat(mat_key))
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	add_child(mi)
	if collide:
		_add_collision(mi, mesh)


func _add_collision(mi: Node3D, mesh: Mesh) -> void:
	if not build_collision or Engine.is_editor_hint():
		return
	var body := StaticBody3D.new()
	body.name = "Body"
	var shape := CollisionShape3D.new()
	var concave := ConcavePolygonShape3D.new()
	concave.set_faces(mesh.get_faces())
	shape.shape = concave
	body.add_child(shape)
	mi.add_child(body)


## Adds a triangle with a flat normal, fixing the winding so it faces along `n`.
static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, n: Vector3, col: Color) -> void:
	if (b - a).cross(c - a).dot(n) > 0.0:
		var t := b
		b = c
		c = t
	st.set_color(col)
	st.set_normal(n)
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, col: Color) -> void:
	_tri(st, a, b, c, n, col)
	_tri(st, a, c, d, n, col)


static func _pts(flat: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for k in range(0, flat.size(), 2):
		out.append(Vector2(flat[k], flat[k + 1]))
	return out


# ---------------------------------------------------------------- terrain

func _build_terrain() -> void:
	if street_kit:
		# GroundMesher draws the ground and gives its collision too, per chunk, at the drawn
		# height (asphalt sits 14 cm below the sidewalks)
		return
	var w: int = _terrain.w
	var h: int = _terrain.h
	var cell: float = _terrain.cell
	var x0: float = _terrain.x0
	var z0: float = _terrain.z0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(h - 1):
		for j in range(w - 1):
			var p00 := Vector3(x0 + j * cell, _heights[i * w + j], z0 + i * cell)
			var p10 := Vector3(x0 + (j + 1) * cell, _heights[i * w + j + 1], z0 + i * cell)
			var p01 := Vector3(x0 + j * cell, _heights[(i + 1) * w + j], z0 + (i + 1) * cell)
			var p11 := Vector3(x0 + (j + 1) * cell, _heights[(i + 1) * w + j + 1], z0 + (i + 1) * cell)
			var shade := 0.92 + 0.08 * sin(float(i * 7 + j * 13))
			var col := Color(0.33, 0.31, 0.26) * shade
			col.a = GROUND_YARD
			var n1 := (p01 - p00).cross(p10 - p00).normalized()
			var n2 := (p01 - p10).cross(p11 - p10).normalized()
			_tri(st, p00, p10, p01, n1, col)
			_tri(st, p10, p11, p01, n2, col)
	_add_mesh("Terrain", st, "ground", true)


# ---------------------------------------------------------------- roads, lots, rails

static func _edge_key(a: Vector2, b: Vector2) -> String:
	var ka := "%d,%d" % [roundi(a.x * 4.0), roundi(a.y * 4.0)]
	var kb := "%d,%d" % [roundi(b.x * 4.0), roundi(b.y * 4.0)]
	return ka + "|" + kb if ka < kb else kb + "|" + ka

const FENCE_H := 1.2 ## chain-link height; matches the gate model
const CHAIN_LINK := preload("res://assets/textures/chicago/decals/FenceChainLinkTile.webp")


## Chain-link fences around most vacant lots, each with a gate (Garrison's gate model) in the
## middle of its longest side. Fence spans are solid; the gate gap stays open so a lot never
## walls off a route.
func _build_lot_fences() -> void:
	var cols := PropColliders.new()
	# Wire and posts are built per map chunk: one mesh over the whole map is never culled,
	# and its blended wire would be sorted and drawn everywhere.
	var chunks := {} # Vector2i -> [wire SurfaceTool, posts SurfaceTool]
	var st: SurfaceTool
	var posts: SurfaceTool
	var gates := {} # Vector2i chunk -> Array of gate transforms
	var gate_ok := FacadeBuilder.model_mesh("ChainLinkGate") != null
	# neighbouring vacant parcels share edges; those run through the middle of one open lot,
	# so only edges used once get a fence
	var lots: Array[PackedVector2Array] = []
	var edge_use := {}
	for a in data.areas:
		if a.k == "lot" and a.get("c", "") == "vacant":
			var poly := _pts(a.pts)
			lots.append(poly)
			for k in poly.size():
				var ek := _edge_key(poly[k], poly[(k + 1) % poly.size()])
				edge_use[ek] = int(edge_use.get(ek, 0)) + 1
	var post_col := Color(0.42, 0.43, 0.42)
	for poly in lots:
		var c := Vector2.ZERO
		for p in poly:
			c += p
		c /= poly.size()
		if absi(hash(Vector2i(roundi(c.x), roundi(c.y)))) % 5 >= 3:
			continue # leave some lots open
		var blocked := false
		for zone in _clear_zones:
			if not Geometry2D.intersect_polygons(poly, zone).is_empty():
				blocked = true
		if blocked:
			continue
		var ckey := Vector2i(floori(c.x / chunk_size), floori(c.y / chunk_size))
		if not chunks.has(ckey):
			var w := SurfaceTool.new()
			w.begin(Mesh.PRIMITIVE_TRIANGLES)
			var ps := SurfaceTool.new()
			ps.begin(Mesh.PRIMITIVE_TRIANGLES)
			chunks[ckey] = [w, ps]
		st = chunks[ckey][0]
		posts = chunks[ckey][1]
		var n := poly.size()
		var longest := -1
		var longest_l := 0.0
		for k in n:
			var el := poly[k].distance_to(poly[(k + 1) % n])
			if el > longest_l and edge_use[_edge_key(poly[k], poly[(k + 1) % n])] == 1:
				longest_l = el
				longest = k
		for k in n:
			var p0 := poly[k]
			var p1 := poly[(k + 1) % n]
			var L := p0.distance_to(p1)
			if L < 0.5 or edge_use[_edge_key(p0, p1)] > 1:
				continue
			var dir := (p1 - p0) / L
			var spans := [[0.0, L]]
			if k == longest and gate_ok and L > 4.0:
				spans = [[0.0, L * 0.5 - 0.55], [L * 0.5 + 0.55, L]]
				var g := p0 + dir * L * 0.5
				var x3 := Vector3(dir.x, 0, dir.y)
				var gkey := Vector2i(floori(g.x / chunk_size), floori(g.y / chunk_size))
				if not gates.has(gkey):
					gates[gkey] = []
				gates[gkey].append(Transform3D(Basis(x3, Vector3.UP, x3.cross(Vector3.UP)), Vector3(g.x, ground_height(g.x, g.y), g.y)))
			# posts every ~3 m plus a top rail, so the fence reads from a distance
			var np := maxi(1, ceili(L / 3.0))
			for pi in np + 1:
				var pp := p0 + dir * L * float(pi) / np
				FacadeStreamer._box(posts, Vector3(pp.x, ground_height(pp.x, pp.y) - 0.05, pp.y), Vector3(0.06, FENCE_H + 0.1, 0.06), 0.0, post_col)
			for sp in spans:
				var q0: Vector2 = p0 + dir * float(sp[0])
				var q1: Vector2 = p0 + dir * float(sp[1])
				cols.wall(Vector3(q0.x, ground_height(q0.x, q0.y), q0.y), Vector3(q1.x, ground_height(q1.x, q1.y), q1.y), FENCE_H + 0.1)
				var r0 := Vector3(q0.x, ground_height(q0.x, q0.y) + FENCE_H, q0.y)
				var r1 := Vector3(q1.x, ground_height(q1.x, q1.y) + FENCE_H, q1.y)
				var nr := Vector3(-dir.y, 0, dir.x) * 0.025
				_quad(posts, r0 - nr, r1 - nr, r1 + nr, r0 + nr, Vector3.UP, post_col)
				_quad(posts, r0 + nr, r1 + nr, r1 + nr + Vector3.DOWN * 0.05, r0 + nr + Vector3.DOWN * 0.05, nr.normalized(), post_col)
				_quad(posts, r1 - nr, r0 - nr, r0 - nr + Vector3.DOWN * 0.05, r1 - nr + Vector3.DOWN * 0.05, -nr.normalized(), post_col)
				var up := Vector3.UP * FENCE_H
				var a3 := Vector3(q0.x, ground_height(q0.x, q0.y), q0.y)
				var b3 := Vector3(q1.x, ground_height(q1.x, q1.y), q1.y)
				var u0: float = float(sp[0]) / FENCE_H
				var u1: float = float(sp[1]) / FENCE_H
				var nrm := Vector3(-dir.y, 0, dir.x)
				for v in [[a3, u0, 1.0], [b3 + up, u1, 0.0], [b3, u1, 1.0], [a3, u0, 1.0], [a3 + up, u0, 0.0], [b3 + up, u1, 0.0]]:
					st.set_normal(nrm)
					st.set_uv(Vector2(v[1], v[2]))
					st.add_vertex(v[0])
	if build_collision:
		cols.commit(self, "LotFenceColliders")
	_add_lot_gates(gates)
	if chunks.is_empty():
		return
	var m := StandardMaterial3D.new()
	m.albedo_texture = CHAIN_LINK
	# thin wire: alpha scissor loses it in the mipmaps a few metres away, so blend instead
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(1, 1, 1, 1.6)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.metallic = 0.6
	m.roughness = 0.5
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var holder := Node3D.new()
	holder.name = "LotFences"
	add_child(holder)
	for ckey: Vector2i in chunks:
		var mesh := ArrayMesh.new()
		var wire: SurfaceTool = chunks[ckey][0]
		var post_st: SurfaceTool = chunks[ckey][1]
		wire.commit(mesh)
		if mesh.get_surface_count() == 0:
			continue
		mesh.surface_set_material(0, m)
		post_st.commit(mesh)
		if mesh.get_surface_count() > 1:
			mesh.surface_set_material(1, _mat("building"))
		var mi := MeshInstance3D.new()
		mi.name = "LotFences_%d_%d" % [ckey.x, ckey.y]
		mi.mesh = mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# the wire is a haze past ~250 m; the chunk fades out there
		mi.visibility_range_end = 350.0
		mi.visibility_range_end_margin = 40.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		holder.add_child(mi)


## Gates are grouped per map chunk like the fences, so each group fades out with
## the fence chunk around it instead of all at once by distance from the map center.
func _add_lot_gates(gates: Dictionary) -> void:
	if gates.is_empty():
		return
	var holder := Node3D.new()
	holder.name = "LotGates"
	add_child(holder)
	var gate_mesh := FacadeBuilder.model_mesh("ChainLinkGate")
	for ckey: Vector2i in gates:
		var list: Array = gates[ckey]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = gate_mesh
		mm.instance_count = list.size()
		for i in list.size():
			mm.set_instance_transform(i, list[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "LotGates_%d_%d" % [ckey.x, ckey.y]
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = 350.0
		mmi.visibility_range_end_margin = 40.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		holder.add_child(mmi)

const ROAD_COLOR := {
	"secondary": Color(0.17, 0.17, 0.18), "tertiary": Color(0.19, 0.19, 0.2),
	"residential": Color(0.21, 0.21, 0.21), "unclassified": Color(0.21, 0.21, 0.21),
	"alley": Color(0.3, 0.29, 0.27), "unknown": Color(0.22, 0.22, 0.22), "pedestrian": Color(0.45, 0.44, 0.42),
}
const SIDEWALK_COLOR := Color(0.52, 0.51, 0.48)
const AREA_COLOR := {"green": Color(0.27, 0.36, 0.2, 0.7), "lot": Color(0.38, 0.35, 0.3, 0.5)}
const RAIL_COLOR := Color(0.3, 0.26, 0.22, 0.3)
## Lot kinds with their own ground: overgrown weeds on vacant land, truck-lot gravel on
## industrial yards, track ballast on railway land (alpha ids, see map_ground.gdshader).
const LOT_GROUND := {"vacant": 0.4, "brownfield": 0.4, "industrial": 0.2, "railway": 0.3}
## Vertex alpha on the ground tells map_ground.gdshader which texture to use.
const GROUND_YARD := 0.9
const GROUND_MATERIAL := preload("res://assets/materials/map_ground.tres")


func _build_flat_layers() -> void:
	if street_kit:
		var sd := StreetDresser.new(self)
		street_dresser = sd
		var gm := GroundMesher.new(self, sd)
		gm.build()
		ground_stats = gm.stats
		if not Engine.is_editor_hint():
			_build_lot_fences()
			var holder := Node3D.new()
			holder.name = "StreetPieces"
			add_child(holder)
			var lights := StreetLightPool.new()
			lights.name = "StreetLights"
			sd.bulb_material = lights.bulb_material
			sd.lantern_material = lights.lantern_material
			sd.build_pieces()
			sd.commit(holder)
			add_child(lights)
			lights.setup(sd.lamp_heads)
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for a in data.areas:
		var poly := _pts(a.pts)
		var idx := Geometry2D.triangulate_polygon(poly)
		var col: Color = AREA_COLOR.get(a.k, AREA_COLOR.lot)
		if a.k == "lot" and LOT_GROUND.has(a.get("c", "")):
			col.a = LOT_GROUND[a.c]
		for t in range(0, idx.size(), 3):
			var v := []
			for k in 3:
				var p := poly[idx[t + k]]
				v.append(Vector3(p.x, ground_height(p.x, p.y) + 0.03, p.y))
			_tri(st, v[0], v[1], v[2], Vector3.UP, col)
	for r in data.rails:
		_ribbon(st, _pts(r.pts), 4.0, 0.12, RAIL_COLOR, false)
	_add_mesh("Ground", st, "ground", false)
	if not Engine.is_editor_hint():
		_build_lot_fences()
	st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Sidewalks first, then asphalt slightly above so intersections read as road.
	for r in data.roads:
		if r.c != "alley" and r.c != "pedestrian":
			_ribbon(st, _pts(r.pts), float(r.w) + SIDEWALK * 2.0, 0.06, SIDEWALK_COLOR, true)
	for r in data.roads:
		_ribbon(st, _pts(r.pts), float(r.w), 0.1, ROAD_COLOR.get(r.c, ROAD_COLOR.unknown), true)
	_add_mesh("Streets", st, "ground", false)


## Flat strip along a polyline, draped over the terrain. Ends are extended by half the width
## so crossing streets close their corners.
func _ribbon(st: SurfaceTool, line: PackedVector2Array, width: float, lift: float, col: Color, cap: bool) -> void:
	if line.size() < 2:
		return
	var pts := PackedVector2Array()
	for k in range(line.size() - 1):
		var a := line[k]
		var b := line[k + 1]
		var steps := maxi(1, ceili(a.distance_to(b) / SEGMENT_STEP))
		for s in steps:
			pts.append(a.lerp(b, float(s) / steps))
	pts.append(line[line.size() - 1])
	if cap:
		var d0 := (pts[0] - pts[1]).normalized()
		var d1 := (pts[pts.size() - 1] - pts[pts.size() - 2]).normalized()
		pts[0] += d0 * width * 0.5
		pts[pts.size() - 1] += d1 * width * 0.5
	var half := width * 0.5
	var left := []
	var right := []
	for k in pts.size():
		var dir: Vector2
		if k == 0:
			dir = pts[1] - pts[0]
		elif k == pts.size() - 1:
			dir = pts[k] - pts[k - 1]
		else:
			dir = (pts[k + 1] - pts[k - 1])
		dir = dir.normalized()
		var side := Vector2(-dir.y, dir.x) * half
		var l := pts[k] + side
		var r := pts[k] - side
		left.append(Vector3(l.x, ground_height(l.x, l.y) + lift, l.y))
		right.append(Vector3(r.x, ground_height(r.x, r.y) + lift, r.y))
	for k in pts.size() - 1:
		_quad(st, left[k], left[k + 1], right[k + 1], right[k], Vector3.UP, col)


# ---------------------------------------------------------------- buildings

const BRICK := [Color(0.45, 0.22, 0.16), Color(0.5, 0.3, 0.2), Color(0.38, 0.2, 0.15), Color(0.58, 0.46, 0.34),
		Color(0.42, 0.36, 0.3), Color(0.55, 0.52, 0.47), Color(0.33, 0.3, 0.28), Color(0.6, 0.38, 0.26)]
const SIDING := [Color(0.62, 0.6, 0.55), Color(0.5, 0.55, 0.58), Color(0.66, 0.62, 0.5), Color(0.45, 0.47, 0.42)]
const INDUSTRIAL := [Color(0.42, 0.42, 0.4), Color(0.5, 0.48, 0.44), Color(0.36, 0.37, 0.38), Color(0.47, 0.38, 0.3)]
const ROOF_FLAT := Color(0.22, 0.22, 0.23)
const ROOF_SHINGLE := [Color(0.18, 0.18, 0.2), Color(0.26, 0.2, 0.17), Color(0.3, 0.3, 0.3), Color(0.2, 0.24, 0.26)]


const TANK := [Color(0.78, 0.78, 0.75), Color(0.7, 0.71, 0.7), Color(0.62, 0.6, 0.55), Color(0.82, 0.8, 0.74)]


func _wall_color(b: Dictionary, seed_i: int) -> Color:
	var k: String = b.k
	if k == "tank":
		return TANK[seed_i % TANK.size()]
	if k == "stack":
		return BRICK[0]
	if k == "structure":
		return INDUSTRIAL[seed_i % INDUSTRIAL.size()]
	if k == "industrial" or k == "warehouse" or k == "garage":
		return INDUSTRIAL[seed_i % INDUSTRIAL.size()]
	if b.has("roof") and seed_i % 3 == 0:
		return SIDING[seed_i % SIDING.size()]
	return BRICK[seed_i % BRICK.size()]


func _build_buildings() -> void:
	var chunks := {}
	var colliders := {}
	var inset := facade_inset if _use_facades() else 0.0
	var modelled: Dictionary = facade_streamer.model_fits if facade_streamer else {}
	for bi in data.buildings.size():
		var b: Dictionary = data.buildings[bi]
		var poly := _pts(b.pts)
		var c := Vector2.ZERO
		for p in poly:
			c += p
		c /= poly.size()
		var key := Vector2i(floori(c.x / chunk_size), floori(c.y / chunk_size))
		if not chunks.has(key):
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			chunks[key] = st
		var seed_i := absi(hash(Vector2i(roundi(c.x), roundi(c.y))))
		if modelled.has(bi):
			pass # FacadeStreamer shows a whole-building model here; only the collider is built
		elif b.get("roof", "flat") == "gable":
			_gable(chunks[key], b, poly, seed_i, inset)
		else:
			_prism(chunks[key], b, poly, seed_i, inset)
		if inset > 0.0 or modelled.has(bi):
			# Collision keeps the real footprint; only the visible massing is pulled in.
			if not colliders.has(key):
				var cst := SurfaceTool.new()
				cst.begin(Mesh.PRIMITIVE_TRIANGLES)
				colliders[key] = cst
			if modelled.has(bi) and modelled[bi].has("h"):
				# Match the model standing here, not the lidar height (they can differ by 40%).
				var cb := b.duplicate()
				cb.h = float(modelled[bi].h)
				_prism(colliders[key], cb, poly, seed_i)
			elif b.get("roof", "flat") == "gable":
				_gable(colliders[key], b, poly, seed_i)
			else:
				_prism(colliders[key], b, poly, seed_i)
	for key in chunks:
		_add_mesh("Buildings_%d_%d" % [key.x, key.y], chunks[key], "building", inset == 0.0)
	for key in colliders:
		var holder := get_node_or_null("Buildings_%d_%d" % [key.x, key.y]) as Node3D
		if holder == null:
			# every building in this chunk is a whole-building model: no massing mesh, but
			# the colliders still need a home
			holder = Node3D.new()
			holder.name = "Buildings_%d_%d" % [key.x, key.y]
			add_child(holder)
		_add_collision(holder, colliders[key].commit())


func _prism(st: SurfaceTool, b: Dictionary, poly: PackedVector2Array, seed_i: int, inset := 0.0) -> void:
	var y0: float = float(b.b) - 0.4
	var y1: float = float(b.b) + float(b.h)
	if inset > 0.0:
		var shrunk := Geometry2D.offset_polygon(poly, -inset, Geometry2D.JOIN_MITER)
		if shrunk.size() == 1 and shrunk[0].size() >= 3:
			poly = shrunk[0]
		y1 -= inset
	var wall := _wall_color(b, seed_i)
	var n := poly.size()
	var ccw := _signed_area(poly) > 0.0
	for k in n:
		var a := poly[k]
		var c := poly[(k + 1) % n]
		var d := c - a
		var out := Vector3(d.y, 0, -d.x) if ccw else Vector3(-d.y, 0, d.x)
		_quad(st, Vector3(a.x, y0, a.y), Vector3(c.x, y0, c.y), Vector3(c.x, y1, c.y), Vector3(a.x, y1, a.y),
				out.normalized(), wall)
	var idx := Geometry2D.triangulate_polygon(poly)
	if idx.is_empty():
		idx = Geometry2D.triangulate_polygon(Geometry2D.convex_hull(poly))
		poly = Geometry2D.convex_hull(poly)
	var roof := ROOF_FLAT.lerp(wall, 0.15)
	for t in range(0, idx.size(), 3):
		var p0 := poly[idx[t]]
		var p1 := poly[idx[t + 1]]
		var p2 := poly[idx[t + 2]]
		_tri(st, Vector3(p0.x, y1, p0.y), Vector3(p1.x, y1, p1.y), Vector3(p2.x, y1, p2.y), Vector3.UP, roof)


## Rectangle footprint r0..r3 where r0->r1 is the long side; ridge runs along it.
func _gable(st: SurfaceTool, b: Dictionary, r: PackedVector2Array, seed_i: int, inset := 0.0) -> void:
	var y0: float = float(b.b) - 0.4
	var ye: float = float(b.b) + float(b.eave)
	var yr: float = float(b.b) + float(b.h)
	if inset > 0.0:
		r = _shrink_rect(r, inset)
		ye -= inset
		yr -= inset
	var wall := _wall_color(b, seed_i)
	var roof: Color = ROOF_SHINGLE[seed_i % ROOF_SHINGLE.size()]
	var center := (r[0] + r[1] + r[2] + r[3]) * 0.25
	var m0 := (r[3] + r[0]) * 0.5
	var m1 := (r[1] + r[2]) * 0.5
	var R0 := Vector3(m0.x, yr, m0.y)
	var R1 := Vector3(m1.x, yr, m1.y)
	for k in 4:
		var a := r[k]
		var c := r[(k + 1) % 4]
		var mid := (a + c) * 0.5
		var out2 := (mid - center).normalized()
		var out := Vector3(out2.x, 0, out2.y)
		_quad(st, Vector3(a.x, y0, a.y), Vector3(c.x, y0, c.y), Vector3(c.x, ye, c.y), Vector3(a.x, ye, a.y), out, wall)
	# gable ends (short sides r1->r2 and r3->r0)
	_tri(st, Vector3(r[1].x, ye, r[1].y), Vector3(r[2].x, ye, r[2].y), R1,
			Vector3((m1 - center).x, 0, (m1 - center).y).normalized(), wall)
	_tri(st, Vector3(r[3].x, ye, r[3].y), Vector3(r[0].x, ye, r[0].y), R0,
			Vector3((m0 - center).x, 0, (m0 - center).y).normalized(), wall)
	# roof planes
	for side in [[0, 1], [2, 3]]:
		var a: Vector2 = r[side[0]]
		var c: Vector2 = r[side[1]]
		var ea := Vector3(a.x, ye, a.y)
		var ec := Vector3(c.x, ye, c.y)
		var ridge_a: Vector3 = R0 if side[0] == 0 else R1
		var ridge_c: Vector3 = R1 if side[0] == 0 else R0
		var nrm := (ec - ea).cross(ridge_a - ea).normalized()
		if nrm.y < 0.0:
			nrm = -nrm
		_quad(st, ea, ec, ridge_c, ridge_a, nrm, roof)


## Pulls the four corners of a rectangle in by `d` along both of its axes.
static func _shrink_rect(r: PackedVector2Array, d: float) -> PackedVector2Array:
	var c := (r[0] + r[1] + r[2] + r[3]) * 0.25
	var e1 := (r[1] - r[0]).normalized()
	var e2 := (r[3] - r[0]).normalized()
	var out := PackedVector2Array()
	for p in r:
		var v := p - c
		var a := v.dot(e1)
		var b := v.dot(e2)
		a -= signf(a) * minf(d, absf(a) * 0.5)
		b -= signf(b) * minf(d, absf(b) * 0.5)
		out.append(c + e1 * a + e2 * b)
	return out


static func _signed_area(poly: PackedVector2Array) -> float:
	var s := 0.0
	for k in poly.size():
		var a := poly[k]
		var b := poly[(k + 1) % poly.size()]
		s += a.x * b.y - b.x * a.y
	return s * 0.5


# ---------------------------------------------------------------- signs

func _build_signs() -> void:
	var signs := Node3D.new()
	signs.name = "StreetSigns"
	add_child(signs)
	var cols := PropColliders.new()
	var pole_mesh := CylinderMesh.new()
	pole_mesh.top_radius = 0.04
	pole_mesh.bottom_radius = 0.04
	pole_mesh.height = 3.0
	# Poles and plates go in two MultiMeshes (one draw each, not hundreds); the names stay
	# Label3Ds but fade out past the distance where they can be read.
	var plate_mesh := BoxMesh.new()
	plate_mesh.size = Vector3(1.0, 0.26, 0.02)
	plate_mesh.material = _sign_material()
	var pole_xfs: Array[Transform3D] = []
	var plate_xfs: Array[Transform3D] = []
	var seen := {}
	for r in data.roads:
		var nm: String = r.get("name", "")
		if nm.is_empty() or r.c == "alley":
			continue
		var line := _pts(r.pts)
		if line.size() < 2 or line[0].distance_to(line[line.size() - 1]) < 60.0:
			continue
		# one sign per name per ~150 m block
		var p := line[0]
		var key := "%s_%d_%d" % [nm, roundi(p.x / 150.0), roundi(p.y / 150.0)]
		if seen.has(key):
			continue
		seen[key] = true
		var dir := (line[1] - line[0]).normalized()
		var side := Vector2(-dir.y, dir.x) * (float(r.w) * 0.5 + SIDEWALK * 0.6)
		var at := p + dir * (float(r.w) + 4.0) + side
		var y := ground_height(at.x, at.y)
		pole_xfs.append(Transform3D(Basis.IDENTITY, Vector3(at.x, y + 1.5, at.y)))
		cols.post(Vector3(at.x, y, at.y), 0.06, 2.4)
		var rot_y := -atan2(dir.y, dir.x)
		var plate_xf := Transform3D(Basis(Vector3.UP, rot_y), Vector3(at.x, y + 2.85, at.y))
		var width := MapNames.street(nm).length() * 0.105 + 0.2
		plate_xfs.append(plate_xf * Transform3D(Basis.from_scale(Vector3(width, 1, 1)), Vector3.ZERO))
		for face in [0.0, PI]:
			var label := Label3D.new()
			label.text = MapNames.street(nm)
			label.font_size = 48
			label.pixel_size = 0.004
			label.outline_size = 0
			label.modulate = Color(0.95, 0.95, 0.9)
			label.transform = plate_xf * Transform3D(Basis(Vector3.UP, face), Vector3.ZERO) \
					* Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.015))
			label.visibility_range_end = 70.0
			label.visibility_range_end_margin = 10.0
			label.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			signs.add_child(label)
	for pair in [["Poles", pole_mesh, pole_xfs], ["Plates", plate_mesh, plate_xfs]]:
		var xfs: Array[Transform3D] = pair[2]
		if xfs.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = pair[1]
		mm.instance_count = xfs.size()
		for i in xfs.size():
			mm.set_instance_transform(i, xfs[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = pair[0]
		mmi.multimesh = mm
		signs.add_child(mmi)
	if build_collision and not Engine.is_editor_hint():
		cols.commit(signs, "SignColliders")


func _sign_material() -> StandardMaterial3D:
	if not _materials.has("sign"):
		var pm := StandardMaterial3D.new()
		pm.albedo_color = Color(0.08, 0.32, 0.17)
		_materials["sign"] = pm
	return _materials["sign"]
