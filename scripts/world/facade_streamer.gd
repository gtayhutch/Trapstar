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
var _road_segs := [] ## [a, b, half_width, class, name]
var _road_grid := {} ## Vector2i (32 m) -> Array of indices into _road_segs
const ROAD_GRID := 32.0
var _timer := 0.0
var _queue: Array[Vector2i] = []
var _roof_mats := {}
## Roof and prop surfaces per cell: tar (flat roofs), shingle (gable roofs), metal (rooftop
## units, vents), plain (vertex colour only: chimneys, gable ends, stilts), silo (concrete
## silo walls) and iron (wrought-iron front fences, UV mapped).
const ROOF_SURFACES := ["tar", "shingle", "metal", "plain", "silo", "iron"]
var stats := {"cells": 0, "pieces": 0, "built": 0, "build_ms": 0.0, "worst_ms": 0.0, "models": 0, "leftovers": 0}
## Put Garrison's whole-building models (BuildingModels) on footprints they fit.
@export var use_models := true
## Building index -> {"name", "xf"} for buildings shown as a whole-building model. Those are
## built once for the whole map (_place_models), not streamed, and MapBuilder leaves out their
## visible massing.
var model_fits := {}
## Last placement (Transform3D) of each building model, for tests and screenshots.
var model_spots := {}
## Streets (map data names) whose buildings take the models that fit no real footprint.
const MAIN_STREETS := ["W 47th St", "S Ashford Ave"]
## How many lots each leftover model gets on the main streets.
const LEFTOVER_COPIES := 2
## How far away building models are drawn.
var _first := true
## Colliders for the cell being built (front fences, stoops), added to the cell holder.
var _cell_cols: PropColliders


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
			_add_road_seg([line[k], line[k + 1], float(r.w) * 0.5, r.c, r.get("name", "")])
	# Load every piece now (during map load) so streaming never stalls on a first use.
	for st in FacadeBuilder.STYLES.values():
		for v in st.values():
			if v is String:
				FacadeBuilder._piece(v)
			elif v is Array:
				for nm in v:
					FacadeBuilder._piece(nm)
	for nm in ["Floor_BayWindow", "Prop_FireEscape_Bottom", "Prop_FireEscape_Center", "Prop_FireEscape_Top",
			"Proc_GarageDoor", "Model_WaterTank", "Model_StorageTank"]:
		FacadeBuilder._piece(nm)
	# Wall decals and shop signs are pieces too ("Chicago_" + decal name).
	var decals: Array = FacadeBuilder.WALL_DECALS.duplicate()
	for list in FacadeBuilder.BIZ_SIGNS.values():
		decals.append_array(list)
	for dn: String in decals:
		if FacadeBuilder.decal_exists(dn):
			FacadeBuilder._piece("Chicago_" + dn)
	for nm in ROOF_SURFACES:
		_roof_material(nm)
	model_fits.clear()
	if use_models:
		var lots := {}
		for i in map.data.buildings.size():
			var fit := _dress(null, map.data.buildings[i], {}, true)
			if fit.has("lot"):
				lots[i] = fit
			elif not fit.is_empty():
				model_fits[i] = fit
		_place_leftovers(lots)
		_place_models()


## Garrison asked (2026-12-09) for the models that fit no real footprint to go on 47th and
## Ashland. Each gets up to LEFTOVER_COPIES main-street lots, the ones whose frontage is
## closest to its width, never next to another copy of itself. It is sized to the lot's
## frontage and depth, with its height scaled like the width, so it can stand taller than
## the real building.
func _place_leftovers(lots: Dictionary) -> void:
	var used := {}
	for f: Dictionary in model_fits.values():
		used[f.name] = true
	var leftovers := BuildingModels.models().filter(func(m: Array) -> bool:
		return not used.has(m[0]))
	# widest first, so the wide lots go to the wide models
	leftovers.sort_custom(func(a: Array, b: Array) -> bool: return (a[1] as Vector3).x > (b[1] as Vector3).x)
	var spots := {} # model name -> Array of lot centres
	for copy in LEFTOVER_COPIES:
		for m: Array in leftovers:
			var size: Vector3 = m[1]
			var best_i := -1
			var best_score := INF
			for i: int in lots:
				if model_fits.has(i):
					continue
				var lot: Dictionary = lots[i].lot
				var kx: float = lot.w / size.x
				var kz: float = lot.d / size.z
				if kx < 0.6 or kx > 1.6 or kz < 0.4 or kz > 2.0:
					continue
				var corner_ok: bool = (m[0] in BuildingModels.CORNER) == bool(lots[i].corner)
				var score := absf(log(kx)) + absf(log(kz)) * 0.3 + (0.0 if corner_ok else 0.4)
				var c: Vector2 = lot.center
				var near := false
				for o: Vector2 in spots.get(m[0], []):
					near = near or o.distance_to(c) < 60.0
				if not near and score < best_score:
					best_score = score
					best_i = i
			if best_i < 0:
				continue
			var lot: Dictionary = lots[best_i].lot
			model_fits[best_i] = {"name": m[0], "xf": BuildingModels.place(size, lot, float(lots[best_i].y0)),
				"h": size.y * lot.w / size.x}
			if not spots.has(m[0]):
				spots[m[0]] = []
			spots[m[0]].append(lot.center)
			stats.leftovers += 1


## One MeshInstance3D per building model (few of them; each picks its own LOD and casts
## shadows, as there is no massing under it).
func _place_models() -> void:
	var holder := Node3D.new()
	holder.name = "BuildingModels"
	add_child(holder)
	for i: int in model_fits:
		var fit: Dictionary = model_fits[i]
		var mi := MeshInstance3D.new()
		mi.mesh = BuildingModels.mesh(fit.name)
		mi.transform = fit.xf
		# No distance cutoff: there's no massing under a model, so hiding it would leave a
		# hole in the skyline. The mesh LODs keep far ones cheap.
		holder.add_child(mi)
		model_spots[str(fit.name)] = fit.xf
	stats.models = model_fits.size()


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


## Cells waiting to be built.
func queued() -> int:
	return _queue.size()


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
	# Drop queued cells the player has since left behind (fast travel, the metro).
	for i in range(_queue.size() - 1, -1, -1):
		if _cell_distance(_queue[i], p) > radius + margin:
			_queue.remove_at(i)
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
	_cell_cols = PropColliders.new()
	fb.colliders = _cell_cols
	var roofs := {}
	for nm in ROOF_SURFACES:
		roofs[nm] = SurfaceTool.new()
		roofs[nm].begin(Mesh.PRIMITIVE_TRIANGLES)
		roofs[nm].set_meta("n", 0)
	for i in _cells[key]:
		if not model_fits.has(i):
			_dress(fb, map.data.buildings[i], roofs)
	fb.commit(holder)
	if map.build_collision:
		_cell_cols.commit(holder, "FenceColliders")
	_cell_cols = null
	var mesh := ArrayMesh.new()
	for nm in ROOF_SURFACES:
		var stl: SurfaceTool = roofs[nm]
		if int(stl.get_meta("n")) == 0:
			continue
		stl.commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, _roof_material(nm))
	if mesh.get_surface_count() > 0:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		# The massing under the roof already casts the building's shadow.
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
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


const SURF_DIR := "res://assets/textures/chicago/surfaces/"
## surface -> [texture, metres per repeat, tint, roughness, metallic]
const ROOF_TEX := {
	"tar": ["TarRoof", 4.0, Color(1, 1, 1), 0.95, 0.0],
	"shingle": ["ShingleRoof", 3.0, Color(1, 1, 1), 0.9, 0.0],
	"metal": ["HvacMetal", 1.5, Color(1, 1, 1), 0.5, 0.4],
	"silo": ["SiloConcrete", 6.0, Color(1, 1, 1), 0.9, 0.0],
}


## Vertex colours stay on (they tint each roof and unit a little); textures are projected in
## world space, so roofs need no UVs.
func _roof_material(nm: String) -> StandardMaterial3D:
	if _roof_mats.has(nm):
		return _roof_mats[nm]
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 0.9
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if ROOF_TEX.has(nm):
		var t: Array = ROOF_TEX[nm]
		m.albedo_texture = load(SURF_DIR + t[0] + "_BaseColor.webp")
		m.normal_enabled = true
		m.normal_texture = load(SURF_DIR + t[0] + "_Normal.webp")
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE / float(t[1])
		m.albedo_color = t[2]
		m.roughness = t[3]
		m.metallic = t[4]
	elif nm == "iron":
		m.vertex_color_use_as_albedo = false
		m.albedo_texture = load(FacadeBuilder.DECAL_DIR + "FenceIronSpearTile.webp")
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		m.alpha_scissor_threshold = 0.5
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.roughness = 0.6
		m.metallic = 0.5
	_roof_mats[nm] = m
	return m


## Adds to one of the cell's roof surfaces (and counts it, so empty ones are skipped).
static func _rs(roofs: Dictionary, nm: String) -> SurfaceTool:
	var stl: SurfaceTool = roofs[nm]
	stl.set_meta("n", int(stl.get_meta("n")) + 1)
	return stl


# ---------------------------------------------------------------- per building

## Businesses that get a storefront wherever they are (corner stores on side streets too).
const RETAIL := ["bar", "liquor", "taqueria", "bakery", "grocery", "carniceria", "currency", "pawn",
		"phones", "barber", "salon", "laundromat", "clothing", "hardware", "pharmacy", "clinic", "dollar",
		"office", "community"]


func _style(b: Dictionary, area: float, storefront: bool, seed_i: int) -> String:
	var k: String = b.k
	var biz: String = b.get("biz", "")
	var year := int(b.get("y", 0))
	var roll := (seed_i / 7) % 20
	if k == "garage":
		return "garage" if roll < 13 else "garage_block"
	if biz in ["factory", "wholesale", "storage", "auto", "tires", "gas"]:
		return "industrial"
	if k in ["industrial", "warehouse", "structure"] or (area > 4000.0 and not storefront):
		return "industrial"
	if biz == "church":
		return "greystone" if year < 1950 or roll < 10 else "cream"
	if biz == "school":
		return "cream" if year >= 1950 else ("brick" if roll < 14 else "greystone")
	if b.get("v", 0) == 1 or b.get("c", "") == "U":
		return "worn" # vacant or uninhabitable
	if storefront:
		return "store"
	var gable: bool = b.get("roof", "flat") == "gable"
	if b.get("c", "") == "M" and roll < 12:
		return "worn" # needs major repair
	if year > 0:
		# the city's year-built record decides the look of the era
		if year >= 1990:
			return "cream" if roll < 9 else "brick"
		if year >= 1955:
			return "cream" if roll < 13 else ("brick" if roll < 18 else "worn")
		if year >= 1925:
			return "brick" if roll < 13 else "worn"
		if year >= 1895:
			# two-flats and greystones
			if gable:
				return "brick" if roll < 12 else "worn"
			return "brick" if roll < 9 else ("greystone" if roll < 15 else "worn")
		# workers' cottages from the stockyards boom
		return "worn" if roll < 10 else ("brick" if roll < 18 else "cream")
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


## Dresses building `b` with facades and roof. With `probe`, builds nothing and only returns
## the whole-building model that would replace it ({} if none).
func _dress(fb: FacadeBuilder, b: Dictionary, roofs: Dictionary, probe := false) -> Dictionary:
	var k_: String = b.k
	if k_ == "tank" or k_ == "stack":
		if not probe:
			_tank(fb, roofs, b)
		return {}
	var poly := MapBuilder._pts(b.pts)
	var c := _center(b.pts)
	var seed_i := absi(hash(Vector2i(roundi(c.x), roundi(c.y))))
	var area := MapBuilder._signed_area(poly)
	var ccw := area > 0.0
	area = absf(area)
	var n := poly.size()
	var fronts := []
	var dists := []
	var best := -1
	var best_d := INF
	var arterial := false
	var street := ""
	for k in n:
		var a := poly[k]
		var e := poly[(k + 1) % n]
		var d := e - a
		var out := (Vector2(d.y, -d.x) if ccw else Vector2(-d.y, d.x)).normalized()
		var hit := _nearest_road((a + e) * 0.5 + out * 2.0, out)
		dists.append(hit[0])
		fronts.append(hit[0] < 14.0 and d.length() > 3.0)
		if hit[0] < best_d and d.length() > 3.0:
			best_d = hit[0]
			best = k
			arterial = hit[1] in ["secondary", "tertiary"]
			street = hit[2]
	if best >= 0:
		fronts[best] = true
	var biz: String = b.get("biz", "")
	var storefront := (arterial and best_d < 12.0) or (biz in RETAIL and best_d < 14.0)
	var signs := FacadeBuilder.signs_for(biz) if biz != "" else []
	if k_ == "garage" and best >= 0:
		# a garage opens onto the alley: the long side facing away from the street
		var bn := _edge_out(poly, best, ccw)
		var pick := -1
		var score := 0.2
		for k in n:
			var e2 := poly[(k + 1) % n] - poly[k]
			var sc := -_edge_out(poly, k, ccw).dot(bn) * e2.length()
			if sc > score:
				score = sc
				pick = k
		for k in n:
			fronts[k] = k == pick
		storefront = false
		signs = []
	var gable: bool = b.get("roof", "flat") == "gable"
	var y0: float = float(b.b)
	var wall_h: float = maxf(float(b.eave) if gable else float(b.h), 2.6)
	var style := _style(b, area, storefront, seed_i)
	if probe:
		if use_models and best >= 0 and not gable and k_ != "garage" and style != "industrial":
			# Garrison's whole-building models replace the modular facade where one fits
			var sides := 0
			for f in fronts:
				sides += 1 if f else 0
			var fit := {}
			if signs.is_empty():
				# a little taller than the lidar height so it covers the massing's roof edge
				fit = BuildingModels.fit(poly, best, ccw, y0, float(b.h) + 0.15, sides >= 2, seed_i)
			if fit.is_empty() and street in MAIN_STREETS and best_d < 8.0:
				# no close match, but on a main street: a candidate for the leftover models
				var lot := BuildingModels.frame(poly, best, ccw)
				if not lot.is_empty() and lot.rect > 0.7:
					return {"lot": lot, "y0": y0, "corner": sides >= 2}
			return fit
		return {}
	if style == "store" and not storefront:
		storefront = true
	var fire_escape := not gable and style != "industrial" and not k_ == "garage" and seed_i % 3 == 0
	var boarded: bool = b.get("v", 0) == 1 or b.get("c", "") == "U"
	var home: bool = style in ["brick", "worn", "cream", "greystone"] and biz == "" and k_ != "garage"
	var roll := (seed_i / 11) % 12
	var opts := {
		"stoop": home and best_d > 1.5 and best_d < 14.0 and roll < 8,
		"porch": home and not gable and roll % 2 == 0,
		"bars": (home and roll % 3 == 0) or storefront,
		"mural": style != "industrial" and k_ != "garage" and seed_i % 13 == 0,
		"shutters": storefront,
	}
	fb.dress(poly, ccw, y0, wall_h, style, fronts, storefront, seed_i, fire_escape and not opts.porch, signs,
			boarded, opts)
	if home and best >= 0 and roll >= 3 and roll < 9:
		_front_fence(roofs, b, poly, best, ccw, best_d)
	if gable:
		_gable_roof(roofs, b, poly, wall_h, seed_i)
		if seed_i % 3 != 0 and poly.size() == 4:
			# brick chimney poking through the ridge near one gable end
			var m0 := (poly[3] + poly[0]) * 0.5
			var m1 := (poly[1] + poly[2]) * 0.5
			var at := m0.lerp(m1, 0.22 if seed_i % 2 == 0 else 0.78)
			var ye := y0 + wall_h
			var yr := maxf(y0 + float(b.h), ye + 1.0)
			var e := poly[1] - poly[0]
			_box(_rs(roofs, "plain"), Vector3(at.x, ye, at.y), Vector3(0.55, yr - ye + 0.9, 0.55), -atan2(e.y, e.x),
					Color(0.4, 0.23, 0.17))
	else:
		_flat_roof(_rs(roofs, "tar"), b, poly, wall_h)
		if k_ != "garage":
			_roof_clutter(fb, roofs, b, poly, wall_h, seed_i, area, style)
	return {}


static func _edge_out(poly: PackedVector2Array, k: int, ccw: bool) -> Vector2:
	var d := poly[(k + 1) % poly.size()] - poly[k]
	return (Vector2(d.y, -d.x) if ccw else Vector2(-d.y, d.x)).normalized()


func _nearest_road(p: Vector2, out: Vector2) -> Array:
	var best := INF
	var cls := ""
	var nm := ""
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
			nm = s[4]
	return [best, cls, nm]


## Tar roof just under the parapet.
func _flat_roof(st: SurfaceTool, b: Dictionary, poly: PackedVector2Array, wall_h: float) -> void:
	var y := float(b.b) + wall_h + 0.25
	var idx := Geometry2D.triangulate_polygon(poly)
	if idx.is_empty():
		poly = Geometry2D.convex_hull(poly)
		idx = Geometry2D.triangulate_polygon(poly)
	var col := Color(0.85, 0.84, 0.82)
	for t in range(0, idx.size(), 3):
		var p0 := poly[idx[t]]
		var p1 := poly[idx[t + 1]]
		var p2 := poly[idx[t + 2]]
		MapBuilder._tri(st, Vector3(p0.x, y, p0.y), Vector3(p1.x, y, p1.y), Vector3(p2.x, y, p2.y), Vector3.UP, col)


## Gable roof planes with a small overhang, and the brick gable ends.
func _gable_roof(roofs: Dictionary, b: Dictionary, r: PackedVector2Array, wall_h: float, seed_i: int) -> void:
	var st := _rs(roofs, "plain")
	var ye: float = float(b.b) + wall_h
	var yr: float = maxf(float(b.b) + float(b.h), ye + 1.0)
	# the shingle texture carries the colour; vertex colour only varies it a little per house
	var roof: Color = Color(1, 1, 1).lerp(MapBuilder.ROOF_SHINGLE[seed_i % MapBuilder.ROOF_SHINGLE.size()].lightened(0.5), 0.5)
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
		MapBuilder._quad(_rs(roofs, "shingle"), ea, ec, ridge_c, ridge_a, nrm, roof)


## Boxes on a vertex-coloured surface: rooftop units, chimneys, tank rims.
static func _box(st: SurfaceTool, c: Vector3, size: Vector3, ang: float, col: Color) -> void:
	var bx := Basis(Vector3.UP, ang)
	var hx := bx.x * size.x * 0.5
	var hz := bx.z * size.z * 0.5
	var y1 := Vector3.UP * size.y
	var p := [c - hx - hz, c + hx - hz, c + hx + hz, c - hx + hz]
	for k in 4:
		var a: Vector3 = p[k]
		var e: Vector3 = p[(k + 1) % 4]
		var nrm := ((a + e) * 0.5 - c).normalized()
		MapBuilder._quad(st, a, e, e + y1, a + y1, nrm, col.darkened(0.12))
	MapBuilder._quad(st, p[0] + y1, p[1] + y1, p[2] + y1, p[3] + y1, Vector3.UP, col)


## Air handlers, vents and the odd water tank on commercial and apartment roofs.
func _roof_clutter(fb: FacadeBuilder, roofs: Dictionary, b: Dictionary, poly: PackedVector2Array,
		wall_h: float, seed_i: int, area: float, style: String) -> void:
	if area < 110.0:
		return
	var residential := style in ["brick", "worn", "cream", "greystone"] and not b.has("biz")
	var y := float(b.b) + wall_h + 0.25
	var c := Vector2.ZERO
	for p in poly:
		c += p
	c /= poly.size()
	# main axis of the roof, so units line up with the building
	var e := poly[1] - poly[0]
	var ang := -atan2(e.y, e.x)
	var units := 1 + seed_i % 2 if residential else clampi(int(area / 250.0), 1, 6)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_i
	for i in units:
		var off := Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * sqrt(area) * 0.25
		var at := c + off
		if not Geometry2D.is_point_in_polygon(at, poly):
			continue
		if residential:
			# brick chimney stack or a small vent box
			if i == 0:
				_box(_rs(roofs, "plain"), Vector3(at.x, y - 0.3, at.y), Vector3(0.7, 1.6, 0.7), ang, Color(0.42, 0.24, 0.18))
			else:
				_box(_rs(roofs, "metal"), Vector3(at.x, y, at.y), Vector3(0.6, 0.5, 0.6), ang, Color(0.95, 0.95, 0.93))
		else:
			var big := rng.randf() < 0.5
			var sz := Vector3(2.2, 1.3, 1.5) if big else Vector3(1.1, 0.9, 1.1)
			_box(_rs(roofs, "metal"), Vector3(at.x, y, at.y), sz, ang, Color(1, 1, 1) if rng.randf() < 0.7 else Color(0.8, 0.8, 0.76))
	if not residential and area > 600.0 and seed_i % 5 == 0:
		# a rooftop water tank on stilts, Chicago style
		var at2 := c + Vector2(sqrt(area) * 0.2, 0).rotated(float(seed_i % 6))
		if Geometry2D.is_point_in_polygon(at2, poly):
			if FacadeBuilder.model_mesh("WaterTank"):
				fb.place("Model_WaterTank", Transform3D(Basis(Vector3.UP, float(seed_i % 628) * 0.01),
						Vector3(at2.x, y - 0.05, at2.y)))
			else:
				var st := _rs(roofs, "plain")
				for lx in [-0.8, 0.8]:
					for lz in [-0.8, 0.8]:
						_box(st, Vector3(at2.x + lx, y, at2.y + lz), Vector3(0.2, 2.2, 0.2), 0.0, Color(0.25, 0.22, 0.2))
				_box(st, Vector3(at2.x, y + 2.2, at2.y), Vector3(2.6, 2.6, 2.6), 0.4, Color(0.42, 0.33, 0.25))


## Storage tanks get Garrison's tank model stretched over the massing; tall silos and stacks
## keep the massing, with concrete walls on silos. Both get a small rim box on top.
func _tank(fb: FacadeBuilder, roofs: Dictionary, b: Dictionary) -> void:
	var poly := MapBuilder._pts(b.pts)
	var c := _center(b.pts)
	var y0 := float(b.b)
	var h := float(b.h)
	var y := y0 + h
	var r := sqrt(absf(MapBuilder._signed_area(poly)) / PI)
	if b.k == "tank" and h <= 20.0 and FacadeBuilder.model_mesh("StorageTank"):
		# the model is 10 m across and 12.4 m tall; cover the massing (inset 0.3 m) with a bit to spare
		var sxz := (r * 2.0 + 0.5) / 10.0
		var seed_i := absi(hash(Vector2i(roundi(c.x), roundi(c.y))))
		fb.place("Model_StorageTank", Transform3D(Basis(Vector3.UP, float(seed_i % 628) * 0.01)
				.scaled(Vector3(sxz, h / 12.4, sxz)), Vector3(c.x, y0 - 0.1, c.y)))
		return
	if b.k == "tank":
		var ccw := MapBuilder._signed_area(poly) > 0.0
		var st := _rs(roofs, "silo")
		var n := poly.size()
		for k in n:
			var a := poly[k]
			var e := poly[(k + 1) % n]
			var d := e - a
			var o := (Vector2(d.y, -d.x) if ccw else Vector2(-d.y, d.x)).normalized()
			var a2 := a + o * 0.05
			var e2 := e + o * 0.05
			MapBuilder._quad(st, Vector3(a2.x, y0 - 0.3, a2.y), Vector3(e2.x, y0 - 0.3, e2.y), Vector3(e2.x, y + 0.02, e2.y),
					Vector3(a2.x, y + 0.02, a2.y), Vector3(o.x, 0, o.y), Color(0.95, 0.94, 0.9))
	_box(_rs(roofs, "metal"), Vector3(c.x, y - 0.05, c.y), Vector3(1.4, 0.9, 1.4), 0.0, Color(0.9, 0.9, 0.88))


## Wrought-iron fence along the front yard of a house, at the sidewalk edge, with a gap for
## the front walk in the middle.
func _front_fence(roofs: Dictionary, b: Dictionary, poly: PackedVector2Array, k: int, ccw: bool, road_d: float) -> void:
	# road_d is measured from 2 m outside the wall to the curb; the sidewalk is MapBuilder.SIDEWALK wide
	var yard := road_d + 2.0 - MapBuilder.SIDEWALK
	if yard < 2.5 or yard > 9.0:
		return
	var a := poly[k]
	var e := poly[(k + 1) % poly.size()]
	var elen := a.distance_to(e)
	if elen < 4.0:
		return
	var o := _edge_out(poly, k, ccw)
	var dir := (e - a) / elen
	var p0 := a + o * (yard - 0.3)
	var gap := 1.4
	var st := _rs(roofs, "iron")
	var mid := elen * 0.5
	for seg in [[0.0, mid - gap * 0.5], [mid + gap * 0.5, elen]]:
		var s0: float = seg[0]
		var s1: float = seg[1]
		if s1 - s0 < 0.3:
			continue
		var q0 := p0 + dir * s0
		var q1 := p0 + dir * s1
		var g0 := map.ground_height(q0.x, q0.y)
		var g1 := map.ground_height(q1.x, q1.y)
		if _cell_cols:
			_cell_cols.wall(Vector3(q0.x, g0, q0.y), Vector3(q1.x, g1, q1.y), 1.1)
		_fence_quad(st, Vector3(q0.x, g0, q0.y), Vector3(q1.x, g1, q1.y), 1.05, s0 / 1.05, s1 / 1.05, Vector3(o.x, 0, o.y))


## A vertical fence strip from a to b, `h` tall, texture repeating every `h` metres along it.
static func _fence_quad(st: SurfaceTool, a: Vector3, b: Vector3, h: float, u0: float, u1: float, n: Vector3) -> void:
	var up := Vector3.UP * h
	for v in [[a, u0, 1.0], [b + up, u1, 0.0], [b, u1, 1.0], [a, u0, 1.0], [a + up, u0, 0.0], [b + up, u1, 0.0]]:
		st.set_normal(n)
		st.set_uv(Vector2(v[1], v[2]))
		st.add_vertex(v[0])
