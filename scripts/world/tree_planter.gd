class_name TreePlanter
extends RefCounted
## Plants the street and yard trees found in the lidar canopy (data.trees in the map JSON).
##
## Each tree is one of nine Chicago species grown by TreeGen (bark branches plus leaf-cluster
## cards), scaled to its lidar height and crown width. Instances are batched
## per 150 m chunk and species into MultiMeshInstance3D nodes, full detail near and a light
## far mesh beyond NEAR_RANGE, and
## every trunk gets a cylinder collider so the player can't walk through it.

const VARIANTS := 1 ## geometry seeds per species (more = more draw calls)
const CHUNK := 150.0
## Chicago plants a block's parkway with one species: trees in the same BLOCK cell share a
## species unless their height rules it out, with a few odd ones mixed in.
const BLOCK := 150.0
## Full trees up to NEAR_RANGE from a chunk's centre, the light far mesh after that.
const NEAR_RANGE := 160.0
const VISIBLE_RANGE := 460.0

static var _meshes := {} ## "species:seed:lod" -> Mesh
static var _species_r := {} ## "species:seed" -> crown radius of the lod 0 mesh at TreeGen.REF_H


static func _mesh(sp: String, seed_v: int, lod: int) -> Mesh:
	var key := "%s:%d:%d" % [sp, seed_v, lod]
	if not _meshes.has(key):
		_meshes[key] = TreeGen.build(sp, seed_v, lod)
		if lod == 0:
			_species_r["%s:%d" % [sp, seed_v]] = TreeGen.crown_radius(_meshes[key])
	return _meshes[key]


## A species that fits a tree of height h, picked by weight with a stable per-tree seed.
static func pick_species(h: float, seed_i: int) -> String:
	# first choice ignores height, so a block keeps its species wherever the trees allow it
	var all_total := 0
	for sp in TreeGen.SPECIES:
		all_total += int(TreeGen.SPECIES[sp].weight)
	var first := seed_i % all_total
	for sp in TreeGen.SPECIES:
		first -= int(TreeGen.SPECIES[sp].weight)
		if first < 0:
			var hr0: Array = TreeGen.SPECIES[sp].heights
			if h >= hr0[0] and h <= hr0[1]:
				return sp
			break
	var total := 0
	var fits: Array[String] = []
	for sp in TreeGen.SPECIES:
		var hr: Array = TreeGen.SPECIES[sp].heights
		if h >= hr[0] and h <= hr[1]:
			fits.append(sp)
			total += int(TreeGen.SPECIES[sp].weight)
	if fits.is_empty():
		return "silver_maple" if h > 12.0 else "callery_pear"
	var roll := seed_i % total
	for sp in fits:
		roll -= int(TreeGen.SPECIES[sp].weight)
		if roll < 0:
			return sp
	return fits[0]


## Garrison's models placed with the trees: ash stumps and dead ash (Chicago lost most of its
## ash trees to the emerald ash borer), cast-iron grates over tree pits on commercial streets,
## low hoop guards around some residential parkway trees.
const MODELS := {
	"stump": "res://assets/models/trees/tree_stump_ash.glb",
	"dead_ash": "res://assets/models/trees/tree_dead_ash.glb",
	"grate": "res://assets/models/trees/tree_pit_grate.glb",
	"guard": "res://assets/models/trees/tree_guard_fence.glb",
}
const PIT_DIRT := "res://assets/textures/trees/tree_pit_dirt.webp"
const ARTERIAL := ["secondary", "tertiary"]
## How far trunks and stumps sink into the ground, so no gap shows on slopes.
const SINK := 0.05
## Props this far from a chunk's centre are drawn (dead ash trees use VISIBLE_RANGE).
const PROP_RANGE := 140.0

static var _model_meshes := {}


static func _model(kind: String) -> Mesh:
	if not _model_meshes.has(kind):
		var mesh: Mesh = null
		if kind == "pit":
			var q := QuadMesh.new()
			q.size = Vector2(1.15, 1.15)
			q.orientation = PlaneMesh.FACE_Y
			var m := StandardMaterial3D.new()
			m.albedo_texture = load(PIT_DIRT)
			m.roughness = 0.95
			q.material = m
			mesh = q
		else:
			var sc: PackedScene = load(MODELS[kind])
			if sc:
				var root := sc.instantiate()
				var mi := root.find_children("*", "MeshInstance3D", true, false)
				if not mi.is_empty():
					mesh = (mi[0] as MeshInstance3D).mesh
				root.free()
		_model_meshes[kind] = mesh
	return _model_meshes[kind]


## Road segments near each point, for finding sidewalk trees. Grid cell -> [a, b, half width, arterial]
static func _road_grid(roads: Array) -> Dictionary:
	var grid := {}
	for r in roads:
		if r.c == "alley" or r.c == "pedestrian":
			continue
		var pts: Array = r.pts
		for j in range(0, pts.size() - 2, 2):
			var a := Vector2(pts[j], pts[j + 1])
			var b := Vector2(pts[j + 2], pts[j + 3])
			var seg := [a, b, float(r.w) * 0.5, r.c in ARTERIAL]
			var lo := Vector2i(floori(minf(a.x, b.x) / 32.0) - 1, floori(minf(a.y, b.y) / 32.0) - 1)
			var hi := Vector2i(floori(maxf(a.x, b.x) / 32.0) + 1, floori(maxf(a.y, b.y) / 32.0) + 1)
			for gx in range(lo.x, hi.x + 1):
				for gz in range(lo.y, hi.y + 1):
					var k := Vector2i(gx, gz)
					if not grid.has(k):
						grid[k] = []
					grid[k].append(seg)
	return grid


## [distance from the curb (negative = in the roadway), arterial?] for the nearest street.
static func _curb_offset(grid: Dictionary, p: Vector2) -> Array:
	var best := 1e9
	var art := false
	for seg in grid.get(Vector2i(floori(p.x / 32.0), floori(p.y / 32.0)), []):
		var q := Geometry2D.get_closest_point_to_segment(p, seg[0], seg[1])
		var d: float = p.distance_to(q) - seg[2]
		if d < best:
			best = d
			art = seg[3]
	return [best, art]


## `trees` is the flat array data.trees.v: x, z, ground, height, crown radius per tree.
## `roads` (data.roads) lets street trees stand on the sidewalk with a pit, grate or guard.
## `ground_at(x, z)` gives the height of the visible ground (MapBuilder.ground_height); without
## it the lidar ground stored with each tree is used.
static func plant(parent: Node3D, trees: Array, collide: bool, roads: Array = [], pits := true,
		ground_at := Callable()) -> int:
	var batches := {} ## [chunk x, chunk z, mesh key base] -> Array of [Transform3D, Color]
	var props := {} ## [chunk x, chunk z, model kind] -> Array of Transform3D
	var bodies := {} ## Vector2i -> StaticBody3D
	var shapes := {} ## trunk radius -> CylinderShape3D
	var grid := _road_grid(roads)
	var count := 0
	for i in range(0, trees.size(), 5):
		var x: float = trees[i]
		var z: float = trees[i + 1]
		var g: float = ground_at.call(x, z) if ground_at.is_valid() else float(trees[i + 2])
		var h: float = clampf(trees[i + 3], 3.5, 30.0)
		var r: float = trees[i + 4]
		var seed_i := absi(hash(Vector2i(roundi(x * 10.0), roundi(z * 10.0))))
		var ck := Vector2i(floori(x / CHUNK), floori(z / CHUNK))
		var yaw := float(seed_i % 628) * 0.01
		# street trees stand in a pit in the sidewalk; since the ground mesh (GroundMesher)
		# the sidewalk is flush with the terrain, so every tree stands on the ground
		var curb: Array = _curb_offset(grid, Vector2(x, z)) if not grid.is_empty() else [1e9, false]
		var on_walk: bool = curb[0] > 0.2 and curb[0] < MapBuilder.SIDEWALK
		var base := g - SINK
		var roll := (seed_i / 31) % 100
		var prop := ""
		if roll < 2 and h < 9.0:
			prop = "stump"
		elif roll >= 2 and roll < 5 and h >= 7.0 and h <= 16.0:
			prop = "dead_ash"
		if prop != "":
			var ps := h / 10.0 if prop == "dead_ash" else 1.0 + float(seed_i % 5) * 0.08
			_add(props, [ck.x, ck.y, prop], Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * ps), Vector3(x, base, z)))
		if on_walk and pits:
			var pit := Transform3D(Basis(Vector3.UP, roundf(yaw / (PI * 0.5)) * PI * 0.5), Vector3(x, g + 0.012, z))
			_add(props, [ck.x, ck.y, "pit"], pit)
			if curb[1]:
				_add(props, [ck.x, ck.y, "grate"], pit.translated(Vector3(0, -0.01, 0)))
			elif prop != "dead_ash" and seed_i % 10 < 3:
				_add(props, [ck.x, ck.y, "guard"], pit)
		if prop != "":
			if prop == "stump":
				count += 1
				continue
		else:
			var block_seed := absi(hash(Vector2i(floori(x / BLOCK), floori(z / BLOCK))))
			var sp := pick_species(h, block_seed if seed_i % 8 != 0 else seed_i)
			var sd := (seed_i / 97) % VARIANTS
			_mesh(sp, sd, 0)
			var s := h / TreeGen.REF_H
			# match the lidar crown width, within reason (lidar crowns read a little narrow)
			var mesh_r: float = _species_r["%s:%d" % [sp, sd]] * s
			var k := clampf(maxf(r * 1.1, 1.5) / maxf(mesh_r, 0.1), 0.8, 1.3)
			var lean := Basis(Vector3(cos(yaw), 0, sin(yaw)), float((seed_i / 11) % 7 - 3) * 0.008)
			var basis := lean * Basis(Vector3.UP, yaw).scaled(Vector3(s * k, s, s * k))
			var xf := Transform3D(basis, Vector3(x, base, z))
			var tint: Color = TreeGen.SPECIES[sp].tint
			var vary := 0.92 + float((seed_i / 13) % 17) * 0.01
			var col := Color(tint.r * vary, tint.g * vary, tint.b * (0.95 + float((seed_i / 7) % 11) * 0.01),
					float(TreeGen.SPECIES[sp].fall))
			_add(batches, [ck.x, ck.y, "%s:%d" % [sp, sd]], [xf, col])
		if collide:
			if not bodies.has(ck):
				var body := StaticBody3D.new()
				body.name = "TreeTrunks_%d_%d" % [ck.x, ck.y]
				# thin trunks shouldn't pull the third-person camera in (like other props)
				body.add_to_group(&"camera_ignore")
				parent.add_child(body)
				bodies[ck] = body
			var cs := CollisionShape3D.new()
			# one shape per 5 cm of radius, shared by every trunk that size
			var rad := snappedf(clampf(TreeGen.REF_H * 0.021 * h / TreeGen.REF_H, 0.1, 0.55), 0.05)
			if not shapes.has(rad):
				var cyl := CylinderShape3D.new()
				cyl.radius = rad
				cyl.height = 3.0
				shapes[rad] = cyl
			cs.shape = shapes[rad]
			cs.position = Vector3(x, g + 1.5, z)
			bodies[ck].add_child(cs)
		count += 1
	for key in batches:
		var list: Array = batches[key]
		var center := Vector3((key[0] + 0.5) * CHUNK, 0, (key[1] + 0.5) * CHUNK)
		for lod in 2:
			var parts: PackedStringArray = (key[2] as String).split(":")
			var mmi := _batch(_mesh(parts[0], int(parts[1]), lod), list, center, true)
			mmi.name = "Trees_%d_%d_%s_%d" % [key[0], key[1], parts[0], int(parts[1]) * 2 + lod]
			# The near and far meshes cross-fade over 20 m instead of popping.
			if lod == 0:
				mmi.visibility_range_end = NEAR_RANGE
				mmi.visibility_range_end_margin = 20.0
				mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			else:
				mmi.visibility_range_begin = NEAR_RANGE
				mmi.visibility_range_begin_margin = 20.0
				mmi.visibility_range_end = VISIBLE_RANGE
				mmi.visibility_range_end_margin = 40.0
				mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			# Layer 2 only: leafy crowns let rain and snow through, so they stay out of
			# the weather cover map (WeatherFX skips layer 2).
			mmi.layers = 2
			parent.add_child(mmi)
	for key in props:
		var mesh := _model(key[2])
		if mesh == null:
			continue
		var center := Vector3((key[0] + 0.5) * CHUNK, 0, (key[1] + 0.5) * CHUNK)
		var mmi := _batch(mesh, props[key], center, false)
		mmi.name = "TreeProps_%d_%d_%s" % [key[0], key[1], key[2]]
		mmi.visibility_range_end = VISIBLE_RANGE if key[2] == "dead_ash" else PROP_RANGE
		mmi.visibility_range_end_margin = 20.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		if key[2] == "pit" or key[2] == "grate":
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.layers = 2 if key[2] == "dead_ash" else 1
		parent.add_child(mmi)
	return count


static func _add(d: Dictionary, key: Array, v) -> void:
	if not d.has(key):
		d[key] = []
	d[key].append(v)


## A MultiMeshInstance3D at the chunk centre (visibility range measures from the node origin).
## Entries are Transform3D, or [Transform3D, custom Color] when `custom` is set.
static func _batch(mesh: Mesh, list: Array, center: Vector3, custom: bool) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = custom
	mm.mesh = mesh
	mm.instance_count = list.size()
	for j in list.size():
		var xf: Transform3D = list[j][0] if custom else list[j]
		xf.origin -= center
		mm.set_instance_transform(j, xf)
		if custom:
			mm.set_instance_custom_data(j, list[j][1])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.position = center
	return mmi
