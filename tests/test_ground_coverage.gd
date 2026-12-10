extends "res://tests/_base.gd"
## Headless test: the ground has no holes. Every 8 m terrain triangle of the map must be
## covered exactly once by the ground's walkable (upward facing) collision, so the player can
## never fall through the map and no two surfaces overlap.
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
	finish()
