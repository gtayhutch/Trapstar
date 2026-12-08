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


## `trees` is the flat array data.trees.v: x, z, ground, height, crown radius per tree.
static func plant(parent: Node3D, trees: Array, collide: bool) -> int:
	var batches := {} ## [chunk x, chunk z, mesh key base] -> Array of [Transform3D, Color]
	var bodies := {} ## Vector2i -> StaticBody3D
	var count := 0
	for i in range(0, trees.size(), 5):
		var x: float = trees[i]
		var z: float = trees[i + 1]
		var g: float = trees[i + 2]
		var h: float = clampf(trees[i + 3], 3.5, 30.0)
		var r: float = trees[i + 4]
		var seed_i := absi(hash(Vector2i(roundi(x * 10.0), roundi(z * 10.0))))
		var block_seed := absi(hash(Vector2i(floori(x / BLOCK), floori(z / BLOCK))))
		var sp := pick_species(h, block_seed if seed_i % 8 != 0 else seed_i)
		var sd := (seed_i / 97) % VARIANTS
		_mesh(sp, sd, 0)
		var s := h / TreeGen.REF_H
		# match the lidar crown width, within reason (lidar crowns read a little narrow)
		var mesh_r: float = _species_r["%s:%d" % [sp, sd]] * s
		var k := clampf(maxf(r * 1.1, 1.5) / maxf(mesh_r, 0.1), 0.8, 1.3)
		var yaw := float(seed_i % 628) * 0.01
		var lean := Basis(Vector3(cos(yaw), 0, sin(yaw)), float((seed_i / 11) % 7 - 3) * 0.008)
		var basis := lean * Basis(Vector3.UP, yaw).scaled(Vector3(s * k, s, s * k))
		var xf := Transform3D(basis, Vector3(x, g - 0.05, z))
		var tint: Color = TreeGen.SPECIES[sp].tint
		var vary := 0.9 + float((seed_i / 13) % 21) * 0.01
		var col := Color(tint.r * vary, tint.g * vary, tint.b * (0.95 + float((seed_i / 7) % 11) * 0.01),
				float(TreeGen.SPECIES[sp].fall))
		var key := [floori(x / CHUNK), floori(z / CHUNK), "%s:%d" % [sp, sd]]
		if not batches.has(key):
			batches[key] = []
		batches[key].append([xf, col])
		if collide:
			var ck := Vector2i(key[0], key[1])
			if not bodies.has(ck):
				var body := StaticBody3D.new()
				body.name = "TreeTrunks_%d_%d" % [ck.x, ck.y]
				parent.add_child(body)
				bodies[ck] = body
			var cs := CollisionShape3D.new()
			var cyl := CylinderShape3D.new()
			cyl.radius = clampf(TreeGen.REF_H * 0.021 * s, 0.1, 0.55)
			cyl.height = 3.0
			cs.shape = cyl
			cs.position = Vector3(x, g + 1.5, z)
			bodies[ck].add_child(cs)
		count += 1
	for key in batches:
		var list: Array = batches[key]
		var center := Vector3((key[0] + 0.5) * CHUNK, 0, (key[1] + 0.5) * CHUNK)
		for lod in 2:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_custom_data = true
			var parts: PackedStringArray = (key[2] as String).split(":")
			mm.mesh = _mesh(parts[0], int(parts[1]), lod)
			mm.instance_count = list.size()
			for j in list.size():
				var xf: Transform3D = list[j][0]
				xf.origin -= center
				mm.set_instance_transform(j, xf)
				mm.set_instance_custom_data(j, list[j][1])
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "Trees_%d_%d_%s_%d" % [key[0], key[1], parts[0], int(parts[1]) * 2 + lod]
			mmi.multimesh = mm
			mmi.position = center # visibility range measures from the node origin
			if lod == 0:
				mmi.visibility_range_end = NEAR_RANGE
			else:
				mmi.visibility_range_begin = NEAR_RANGE
				mmi.visibility_range_end = VISIBLE_RANGE
				mmi.visibility_range_end_margin = 40.0
				mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			# Layer 2 only: leafy crowns let rain and snow through, so they stay out of
			# the weather cover map (WeatherFX skips layer 2).
			mmi.layers = 2
			parent.add_child(mmi)
	return count
